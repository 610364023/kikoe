package com.kikoe.kikoe

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.just_audio.MonoChannelConfig
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * 主 Activity：在 AudioServiceActivity 基础上提供字幕文件的系统导入/导出通道
 * （Storage Access Framework，无需存储权限）。
 *
 * 通道：`kikoe/file_transfer`
 * - `saveText`：ACTION_CREATE_DOCUMENT 保存文本，返回 `{name, path}`；取消返回 null；
 * - `pickText`：ACTION_OPEN_DOCUMENT 选择文本，返回 `{name, content, size}`；取消返回 null。
 */
class MainActivity : AudioServiceActivity() {
    companion object {
        private const val CHANNEL = "kikoe/file_transfer"
        private const val CHANNEL_AUDIO = "kikoe/audio_channel"
        private const val REQUEST_SAVE = 43001
        private const val REQUEST_PICK = 43002
        private const val MAX_IMPORT_BYTES = 32 * 1024 * 1024
    }

    private var pendingSave: MethodChannel.Result? = null
    private var pendingSaveContent: ByteArray? = null
    private var pendingPick: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveText" -> handleSave(call, result)
                    "pickText" -> handlePick(call, result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_AUDIO)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setMonoEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        MonoChannelConfig.setEnabled(enabled)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleSave(call: MethodCall, result: MethodChannel.Result) {
        if (pendingSave != null || pendingPick != null) {
            result.error("busy", "已有文件选择正在进行，请稍后再试", null)
            return
        }
        val name = call.argument<String>("name")?.trim()
            ?.takeIf { it.isNotEmpty() } ?: "lyrics.txt"
        val content = call.argument<String>("content") ?: ""
        val mime = call.argument<String>("mimeType")?.trim()
            ?.takeIf { it.isNotEmpty() } ?: "text/plain"
        pendingSaveContent = content.toByteArray(Charsets.UTF_8)
        pendingSave = result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            putExtra(Intent.EXTRA_TITLE, name)
        }
        try {
            startActivityForResult(intent, REQUEST_SAVE)
        } catch (error: Exception) {
            pendingSave = null
            pendingSaveContent = null
            result.error("launch_failed", "无法打开系统保存界面", null)
        }
    }

    private fun handlePick(call: MethodCall, result: MethodChannel.Result) {
        if (pendingSave != null || pendingPick != null) {
            result.error("busy", "已有文件选择正在进行，请稍后再试", null)
            return
        }
        val mimeTypes = call.argument<List<String>>("mimeTypes")
            ?.filter { it.isNotBlank() }
            ?.toTypedArray()
            ?.takeIf { it.isNotEmpty() }
            ?: arrayOf("text/*", "application/json", "application/octet-stream")
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes)
        }
        try {
            startActivityForResult(intent, REQUEST_PICK)
        } catch (error: Exception) {
            pendingPick = null
            result.error("launch_failed", "无法打开系统文件选择界面", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_SAVE) {
            finishSave(resultCode, data)
            return
        }
        if (requestCode == REQUEST_PICK) {
            finishPick(resultCode, data)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun finishSave(resultCode: Int, data: Intent?) {
        val result = pendingSave ?: return
        pendingSave = null
        val content = pendingSaveContent
        pendingSaveContent = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        if (content == null) {
            result.error("write_failed", "写入内容已丢失，请重试", null)
            return
        }
        try {
            contentResolver.openOutputStream(uri)?.use { stream ->
                stream.write(content)
                stream.flush()
            } ?: run {
                result.error("write_failed", "无法写入所选文件", null)
                return
            }
            result.success(
                mapOf(
                    "name" to (displayName(uri) ?: uri.lastPathSegment ?: "lyrics.txt"),
                    "path" to uri.toString(),
                ),
            )
        } catch (error: Exception) {
            result.error("write_failed", "保存文件失败：${error.message ?: "未知错误"}", null)
        }
    }

    private fun finishPick(resultCode: Int, data: Intent?) {
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val bytes = readBytes(uri)
            if (bytes.isEmpty()) {
                result.error("read_failed", "文件内容为空", null)
                return
            }
            result.success(
                mapOf(
                    "name" to (displayName(uri) ?: "import.txt"),
                    "content" to decodeText(bytes),
                    "size" to bytes.size,
                ),
            )
        } catch (error: Exception) {
            result.error("read_failed", error.message ?: "读取文件失败", null)
        }
    }

    private fun readBytes(uri: Uri): ByteArray {
        val output = ByteArrayOutputStream()
        contentResolver.openInputStream(uri)?.use { input ->
            val buffer = ByteArray(64 * 1024)
            var total = 0
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                total += read
                if (total > MAX_IMPORT_BYTES) {
                    throw IllegalArgumentException("文件过大（超过 8MB），请改用本地字幕文件")
                }
                output.write(buffer, 0, read)
            }
        } ?: throw IllegalArgumentException("无法读取所选文件")
        return output.toByteArray()
    }

    private fun displayName(uri: Uri): String? {
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (index >= 0) {
                            val name = cursor.getString(index)
                            if (!name.isNullOrBlank()) return name
                        }
                    }
                }
        } catch (_: Exception) {
            // 忽略：回退到 lastPathSegment。
        }
        return null
    }

    private fun decodeText(bytes: ByteArray): String {
        var data = bytes
        if (data.size >= 3 &&
            data[0] == 0xEF.toByte() &&
            data[1] == 0xBB.toByte() &&
            data[2] == 0xBF.toByte()
        ) {
            data = data.copyOfRange(3, data.size)
        }
        try {
            val decoder = Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            return decoder.decode(ByteBuffer.wrap(data)).toString()
        } catch (_: CharacterCodingException) {
            // 回退到中文常见编码。
        }
        return try {
            String(data, Charset.forName("GB18030"))
        } catch (_: Exception) {
            String(data, Charsets.UTF_8)
        }
    }
}
