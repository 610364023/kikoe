/// AI 翻译子系统的基础枚举与常量。
///
/// 设计原则：
/// - 枚举 `value` / `apiValue` / `code` 是持久化与接口传输使用的稳定字符串，
///   修改枚举名不会破坏已保存的设置与缓存 key；
/// - 所有 label / description 为中文 UI 文案，可直接用于设置页与提示。
library;

/// 翻译场景：决定提示词风格、缓存隔离与设置页开关。
enum TranslationScene {
  /// 作品标题（含社团名等短标题）。
  title('title', '作品标题', '作品标题、社团名等短文本'),

  /// 曲目 / 文件名。
  fileName('fileName', '曲目文件名', '音轨、文件名（保留编号与扩展名）'),

  /// 专辑模式播放列表中的曲目名（只保留主名称）。
  playlistTrack('playlistTrack', '曲目列表名', '专辑模式播放列表中的曲目名（只保留主名称）'),

  /// 台本、说明等长文本。
  document('document', '台本正文', '台本、说明等长文本，分块翻译'),

  /// 歌词 / 字幕行。
  lyrics('lyrics', '歌词字幕', '字幕与歌词，逐行或批量翻译');

  const TranslationScene(this.value, this.label, this.description);

  /// 持久化 / 缓存使用的稳定字符串。
  final String value;

  /// 设置页展示名称。
  final String label;

  /// 设置页说明。
  final String description;

  /// 提示词中的场景约束。
  String get promptHint => switch (this) {
    TranslationScene.title => '这是作品标题或社团名，请完整翻译、不要省略或概括（不要用省略号），不要添加说明或书名号。',
    TranslationScene.fileName =>
      '这是音轨/文件名，可能包含编号、扩展名、括号或连字符信息；保留编号、扩展名、结构与符号，只翻译其中可读的文字部分。',
    TranslationScene.playlistTrack =>
      '这是专辑模式播放列表中的曲目名，只翻译主名称：去掉文件名中的编号（01、#2、Track 03、[03] 等）、'
          '类型前缀或后缀（SE有/无SE/効果音/ボイス/台本/おまけ 等）、扩展名（.mp3/.wav/.flac 等）、'
          '多余符号与括号内的类型标注；不要输出编号；保持简短，不要解释。',
    TranslationScene.document => '这是台本或说明正文，逐句翻译并保留原有换行与段落结构，不要合并或省略段落。',
    TranslationScene.lyrics => '这是歌词或字幕中的一行/多行文本，只翻译内容本身，保持口语化、简短，保留语气词与拟声词。',
  };

  /// 是否为逐行批量场景（歌词）。
  bool get batchFriendly => this == TranslationScene.lyrics;

  static TranslationScene fromValue(String? raw) {
    final value = (raw ?? '').trim();
    for (final scene in TranslationScene.values) {
      if (scene.value == value || scene.name == value) return scene;
    }
    return TranslationScene.title;
  }
}

/// 思考等级：映射 DeepSeek `reasoning_effort` 参数。
///
/// 官方实测有效值：`none` / `low` / `high` / `max`；
/// `none` 时响应 usage 中不会出现 reasoning_tokens，速度最快。
enum TranslationThinking {
  off('none', '关闭', '不产生思考过程，速度最快，适合标题与字幕'),
  low('low', '低', '轻度思考，兼顾速度与质量'),
  high('high', '高', '充分思考，翻译质量更好但更慢、更贵'),
  max('max', '最高', '最充分的思考，耗时最长，仅建议用于台本长文');

  const TranslationThinking(this.apiValue, this.label, this.description);

  /// `reasoning_effort` 取值的稳定字符串。
  final String apiValue;
  final String label;
  final String description;

  /// 是否会产生 reasoning tokens（用于设置页费用提示）。
  bool get usesReasoning => this != TranslationThinking.off;

  static TranslationThinking fromValue(String? raw) {
    final value = (raw ?? '').trim();
    for (final thinking in TranslationThinking.values) {
      if (thinking.apiValue == value || thinking.name == value) return thinking;
    }
    return TranslationThinking.off;
  }
}

/// 翻译渠道：每个场景可独立选择。
enum TranslationProvider {
  /// DeepSeek：需要 API Key，质量更好，可调思考等级。
  deepseek(
    'deepseek',
    'DeepSeek',
    '需要 API Key，质量更好，可调节思考等级',
    requiresApiKey: true,
  ),

  /// Bing 免费通道：微软 Edge 翻译接口，无需 Key。
  bing('bing', 'Bing 免费', '微软 Edge 免费通道，无需 Key，速度快', requiresApiKey: false);

  const TranslationProvider(
    this.value,
    this.label,
    this.description, {
    required this.requiresApiKey,
  });

  /// 持久化使用的稳定字符串。
  final String value;
  final String label;
  final String description;

  /// 是否必须配置 API Key（Bing 免费通道不需要）。
  final bool requiresApiKey;

  static TranslationProvider fromValue(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    for (final provider in TranslationProvider.values) {
      if (provider.value == value || provider.name == value) return provider;
    }
    return TranslationProvider.deepseek;
  }
}

/// 目标语言。
enum TranslationLanguage {
  zhCN('zh-CN', 'zh-Hans', '简体中文', 'Simplified Chinese'),
  zhTW('zh-TW', 'zh-Hant', '繁體中文', 'Traditional Chinese'),
  en('en', 'en', 'English', 'English'),
  ja('ja', 'ja', '日本語', 'Japanese');

  const TranslationLanguage(
    this.code,
    this.bingCode,
    this.label,
    this.englishName,
  );

  /// BCP-47 语言代码（持久化 / 缓存 key / DeepSeek 提示词使用）。
  final String code;

  /// Bing 翻译接口使用的语言码（zh-Hans / zh-Hant / en / ja）。
  final String bingCode;

  /// 中文展示名。
  final String label;

  /// 英文名（提示词中使用）。
  final String englishName;

  /// 提示词中用于描述目标语言。
  String get promptName => '$label（$englishName）';

  /// 「已是目标语言」提示文案，例如 `已是简体中文，无需翻译`。
  String get alreadyTargetMessage => '已是$label，无需翻译';

  static TranslationLanguage fromCode(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    for (final language in TranslationLanguage.values) {
      if (language.code.toLowerCase() == value ||
          language.name.toLowerCase() == value) {
        return language;
      }
    }
    return TranslationLanguage.zhCN;
  }
}
