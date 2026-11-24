/// ASR 歌词主文件名 key：音频与歌词文件的对应关系以「主文件名」为准。
///
/// - 去掉扩展名（`.mp3` / `.wav` / `.flac` …）后的文件名即主文件名；
///   只在**最后一个点**之后且后缀落在 [LyricKey.audioExtensions] /
///   [LyricKey.subtitleExtensions] 时才算扩展名，`foo.bar.mp3` 的主文件名
///   是 `foo.bar` 而不是 `foo`；
/// - 归一化（小写、压缩空白）后作为 key：同主文件名、不同后缀的音频共用
///   同一份歌词元数据（LRC/SRT/meta/原始识别数据）；
/// - 归一化是幂等的：对已去扩展名的展示名再调用不会继续截断，播放页与
///   ASR 侧各自计算出的 key 必须一致；
/// - 文件名写入磁盘时再做一次安全化（去掉 Windows/Android 非法字符）。
///
/// 该 key 只用于歌词/字幕的归属与查找，播放器的曲目 key（服务端 hash）
/// 仍然用于播放队列、下载、播放进度等，两者互不替代。
library;

class LyricKey {
  LyricKey._();

  /// 常见音频扩展名（用于去掉后缀）。
  ///
  /// 只有命中这里的后缀才会被当作扩展名去掉；`foo.bar` 这类主文件名里的
  /// 普通点号不受影响。
  static const Set<String> audioExtensions = <String>{
    '.mp3',
    '.mp2',
    '.wav',
    '.flac',
    '.m4a',
    '.m4b',
    '.aac',
    '.ogg',
    '.oga',
    '.opus',
    '.wma',
    '.ape',
    '.alac',
    '.aiff',
    '.aif',
    '.webm',
    '.amr',
    '.mp4',
    '.mka',
    '.mpc',
    '.caf',
    '.dsf',
    '.dff',
    '.wv',
    '.tta',
    '.spx',
  };

  /// 常见字幕扩展名（导入/导出时使用）。
  static const Set<String> subtitleExtensions = <String>{
    '.lrc',
    '.srt',
    '.vtt',
    '.ass',
    '.ssa',
    '.txt',
  };

  /// 取展示用主文件名：去掉扩展名、去首尾空白、压缩连续空白（保留大小写）。
  ///
  /// 只在**最后一个点**之后、且后缀是可识别的音频/字幕扩展名时切分：
  /// - `foo.bar.mp3` → `foo.bar`（不能按第一个点切成 `foo`）；
  /// - `foo.bar` → `foo.bar`（已去扩展名的主文件名再处理保持不变，保证幂等）；
  /// - `01. トラック` / `file.v2` → 原样保留（`. トラック`、`.v2` 不是扩展名）。
  static String stemOf(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return '';
    final index = trimmed.lastIndexOf('.');
    if (index <= 0 || index == trimmed.length - 1) return trimmed;
    final extension = trimmed.substring(index + 1);
    if (extension.contains(RegExp(r'\s'))) return trimmed;
    final dotted = '.${extension.toLowerCase()}';
    if (!audioExtensions.contains(dotted) &&
        !subtitleExtensions.contains(dotted)) {
      return trimmed;
    }
    return trimmed.substring(0, index).trim();
  }

  /// 归一化 key：主文件名 + 小写 + 压缩空白。
  ///
  /// 同主文件名不同后缀（大小写/空白差异）的音频会得到相同 key；
  /// 对已归一化的 key 再次调用结果不变（幂等），因此播放器按展示名、
  /// ASR 按文件名计算出的 key 一定一致。
  static String normalize(String titleOrFileName) {
    final stem = stemOf(titleOrFileName);
    if (stem.isEmpty) return '';
    return stem
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  /// 取扩展名（小写，不含点）；没有扩展名返回空字符串。
  static String extensionOf(String fileName) {
    final trimmed = fileName.trim();
    final index = trimmed.lastIndexOf('.');
    if (index <= 0 || index == trimmed.length - 1) return '';
    final suffix = trimmed.substring(index + 1);
    if (suffix.contains(RegExp(r'\s'))) return '';
    return suffix.toLowerCase();
  }

  /// 是否是可识别的音频扩展名（含点，小写）。
  static bool isAudioFileName(String fileName) =>
      audioExtensions.contains('.${extensionOf(fileName)}');

  /// 是否是可识别的字幕扩展名（含点，小写）。
  static bool isSubtitleFileName(String fileName) =>
      subtitleExtensions.contains('.${extensionOf(fileName)}');

  /// 磁盘文件名安全化：`key` 已归一化，这里只处理文件系统限制。
  ///
  /// - 非法字符 `< > : " / \ | ? *` 与控制字符 → `_`；
  /// - 压缩空白、去掉首尾的点与空格；
  /// - 过长（> 72 字符）时截断并附加 FNV-1a 哈希，避免同名冲突；
  /// - 空 key → `track`。
  static String storageToken(String key) {
    var value = key.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    value = value.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (value.isEmpty) return 'track';
    final runes = value.runes.toList(growable: false);
    if (runes.length > 72) {
      final prefix = String.fromCharCodes(runes.take(64));
      value = '$prefix-${_fnv1a(key)}';
    }
    return value;
  }

  /// 主文件名 + 扩展名的展示名称（用于导出文件）。
  static String fileNameWithExtension(String title, String extension) {
    final stem = stemOf(title);
    final ext = extension.trim().replaceFirst(RegExp(r'^\.+'), '');
    if (ext.isEmpty) return stem.isEmpty ? 'lyrics' : stem;
    return '${stem.isEmpty ? 'lyrics' : stem}.$ext';
  }

  static String _fnv1a(String input) {
    var hash = 0x811C9DC5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
