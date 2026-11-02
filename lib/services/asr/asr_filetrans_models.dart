/// 百炼「非实时语音识别（文件转写）」模型与语言选项。
///
/// API 文档：`docs` 见 CONTRACT；模型列表随官方文档更新，通过 [AsrFiletransModel.all]
/// 暴露给设置页，新增模型只需在此追加常量。
library;

/// 非实时文件转写模型描述。
class AsrFiletransModel {
  const AsrFiletransModel({
    required this.id,
    required this.name,
    required this.summary,
    required this.languages,
    required this.maxAudioHours,
    required this.supportsSensitiveWordFilter,
    required this.supportsDiarization,
    this.speedFactor = 12.0,
  });

  /// 百炼模型 ID（提交任务与 getPolicy 使用）。
  final String id;

  /// 展示名称。
  final String name;

  /// 一句话摘要，如「多语种 · 最长 12 小时 · 句级时间戳」。
  final String summary;

  /// 支持的语言代码（ja/zh/en/ko...）。
  final List<String> languages;

  /// 单文件最长时长（小时）。
  final int maxAudioHours;

  /// 是否支持 `special_word_filter` 敏感词过滤。
  final bool supportsSensitiveWordFilter;

  /// 是否支持说话人分离。
  final bool supportsDiarization;

  /// 预计处理速度（倍实时），用于进度估算。
  ///
  /// 实测（2026-11-02，真实日语 ASMR 516s）：qwen-audio filetrans 约 45× 实时，
  /// 保守取 30；Fun-ASR/Paraformer 取 20。
  final double speedFactor;

  static const AsrFiletransModel qwenAudio31 = AsrFiletransModel(
    id: 'qwen-audio-3.1-asr-flash-filetrans',
    name: 'Qwen-Audio-ASR 3.1',
    summary: '多语种含日语 · 最长 12 小时 · 句级时间戳',
    languages: <String>['ja', 'zh', 'en', 'ko'],
    maxAudioHours: 12,
    supportsSensitiveWordFilter: true,
    supportsDiarization: true,
    speedFactor: 30,
  );

  static const AsrFiletransModel qwenAudio30 = AsrFiletransModel(
    id: 'qwen-audio-3.0-asr-flash-filetrans',
    name: 'Qwen-Audio-ASR 3.0',
    summary: '多语种含日语 · 最长 12 小时 · 句级时间戳',
    languages: <String>['ja', 'zh', 'en', 'ko'],
    maxAudioHours: 12,
    supportsSensitiveWordFilter: true,
    supportsDiarization: true,
    speedFactor: 30,
  );

  static const AsrFiletransModel funAsr = AsrFiletransModel(
    id: 'fun-asr',
    name: 'Fun-ASR',
    summary: '多语种含日语 · 最长 12 小时 · 稳定版',
    languages: <String>['ja', 'zh', 'en', 'ko'],
    maxAudioHours: 12,
    supportsSensitiveWordFilter: true,
    supportsDiarization: true,
    speedFactor: 20,
  );

  /// 已知但暂不可选：通用域名（dashscope.aliyuncs.com）提交会
  /// `FAILED InvalidParameter.MalformedURL`，需要业务空间专属域名；
  /// 保留常量便于将来接入，但 [all] / [isKnown] 不包含它。
  static const AsrFiletransModel qwen3Asr = AsrFiletransModel(
    id: 'qwen3-asr-flash-filetrans',
    name: 'Qwen3-ASR Filetrans',
    summary: '多语种含日语 · 最长 12 小时 · 需业务空间专属域名',
    languages: <String>['ja', 'zh', 'en', 'ko'],
    maxAudioHours: 12,
    supportsSensitiveWordFilter: false,
    supportsDiarization: false,
    speedFactor: 30,
  );

  static const AsrFiletransModel paraformerV2 = AsrFiletransModel(
    id: 'paraformer-v2',
    name: 'Paraformer v2',
    summary: '中英日韩德法俄 · 最长 12 小时 · 较旧 · 日语效果一般',
    languages: <String>['zh', 'en', 'ja', 'ko', 'de', 'fr', 'ru'],
    maxAudioHours: 12,
    supportsSensitiveWordFilter: true,
    supportsDiarization: true,
    speedFactor: 20,
  );

  /// 全部可选模型（设置页展示顺序）。
  ///
  /// 注意：`qwen3-asr-flash-filetrans` 在通用域名不可用，未列入可选。
  static const List<AsrFiletransModel> all = <AsrFiletransModel>[
    qwenAudio31,
    qwenAudio30,
    funAsr,
    paraformerV2,
  ];

  /// 默认模型 ID：`qwen-audio-3.1-asr-flash-filetrans`。
  static String get defaultId => qwenAudio31.id;

  /// 按 ID 查找；未知返回默认模型。
  static AsrFiletransModel byId(String? id) {
    final value = id?.trim() ?? '';
    for (final model in all) {
      if (model.id == value) return model;
    }
    return qwenAudio31;
  }

  /// 是否为已知模型 ID。
  static bool isKnown(String? id) {
    final value = id?.trim() ?? '';
    if (value.isEmpty) return false;
    return all.any((model) => model.id == value);
  }

  @override
  String toString() => 'AsrFiletransModel($id)';
}

/// 识别语言选项（`language_hints`；`auto` 表示不传）。
class AsrLanguageOptions {
  AsrLanguageOptions._();

  static const List<({String code, String label})> all =
      <({String code, String label})>[
        (code: 'ja', label: '日语'),
        (code: 'zh', label: '中文'),
        (code: 'en', label: '英语'),
        (code: 'ko', label: '韩语'),
        (code: 'auto', label: '自动'),
      ];

  /// 默认识别语言：日语（ASMR 场景）。
  static const String defaultCode = 'ja';

  /// 语言代码 → 展示名；未知代码原样返回。
  static String labelFor(String code) {
    final value = code.trim().toLowerCase();
    for (final option in all) {
      if (option.code == value) return option.label;
    }
    return value.isEmpty ? '未设置' : code;
  }

  /// 解析歌词源语言代码：优先 languageHint（非 auto），否则按文本启发式判断。
  static String resolveSourceCode(String languageHint, String text) {
    final hint = languageHint.trim().toLowerCase();
    if (hint.isNotEmpty && hint != 'auto') return hint;
    return detectLanguageCode(text);
  }

  /// 按文本启发式判断语言：假名→ja、韩文→ko、汉字→zh、否则 en。
  static String detectLanguageCode(String text) {
    if (text.isEmpty) return 'ja';
    if (RegExp(r'[\u3040-\u30FF]').hasMatch(text)) return 'ja';
    if (RegExp(r'[\uAC00-\uD7AF]').hasMatch(text)) return 'ko';
    if (RegExp(r'[\u4E00-\u9FFF]').hasMatch(text)) return 'zh';
    return 'en';
  }
}
