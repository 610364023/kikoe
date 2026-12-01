package com.ryanheise.just_audio;

import androidx.media3.common.C;
import androidx.media3.common.audio.AudioProcessor;
import androidx.media3.common.audio.BaseAudioProcessor;
import androidx.media3.common.util.UnstableApi;

import java.nio.ByteBuffer;

/**
 * 立体声合并为单声道（L/R 等权平均后同时输出到左右声道）。
 *
 * 通过 [MonoChannelConfig.isEnabled] 在运行期实时切换，无需重新 prepare 播放器。
 */
@UnstableApi
public final class MonoDownmixAudioProcessor extends BaseAudioProcessor {
    @Override
    protected AudioFormat onConfigure(AudioFormat inputAudioFormat)
            throws UnhandledAudioFormatException {
        if (inputAudioFormat.channelCount != 2) {
            return AudioFormat.NOT_SET;
        }
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT
                && inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT) {
            return AudioFormat.NOT_SET;
        }
        return inputAudioFormat;
    }

    @Override
    public void queueInput(ByteBuffer inputBuffer) {
        int remaining = inputBuffer.remaining();
        if (remaining == 0) {
            return;
        }
        if (!MonoChannelConfig.isEnabled()) {
            ByteBuffer output = replaceOutputBuffer(remaining);
            output.put(inputBuffer);
            output.flip();
            return;
        }

        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT) {
            int frameCount = remaining / 4;
            if (frameCount == 0) {
                return;
            }
            ByteBuffer output = replaceOutputBuffer(frameCount * 4);
            while (inputBuffer.remaining() >= 4) {
                short left = inputBuffer.getShort();
                short right = inputBuffer.getShort();
                short mono = (short) ((left + right) / 2);
                output.putShort(mono);
                output.putShort(mono);
            }
            output.flip();
            return;
        }

        if (inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT) {
            int frameCount = remaining / 8;
            if (frameCount == 0) {
                return;
            }
            ByteBuffer output = replaceOutputBuffer(frameCount * 8);
            while (inputBuffer.remaining() >= 8) {
                float left = inputBuffer.getFloat();
                float right = inputBuffer.getFloat();
                float mono = 0.5f * (left + right);
                output.putFloat(mono);
                output.putFloat(mono);
            }
            output.flip();
            return;
        }

        ByteBuffer output = replaceOutputBuffer(remaining);
        output.put(inputBuffer);
        output.flip();
    }
}
