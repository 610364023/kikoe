/// AI 翻译子系统的基础枚举与常量。
///
/// 设计原则：
/// - 枚举 `value` / `code` 是持久化与接口传输使用的稳定字符串，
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

  /// 台本、说明等长文本（整篇一次请求，哔哩哔哩渠道使用 Nailong 长文档模型）。
  document('document', '台本正文', '台本、说明等长文本，整篇一次翻译'),

  /// 歌词 / 字幕行。
  lyrics('lyrics', '歌词字幕', '字幕与歌词，逐行或批量翻译'),

  /// 作品图片中的文字（视觉翻译，仅哔哩哔哩渠道支持）。
  image('image', '图片翻译', '作品图片中的文字（视觉翻译，需视觉渠道）');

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
    TranslationScene.image => '这是图片中的文字。请识别并翻译图片里的所有文字，保持原有的阅读顺序与换行，不要添加说明。',
  };

  /// 是否为逐行批量场景（歌词）。
  bool get batchFriendly => this == TranslationScene.lyrics;

  /// 是否为图片（视觉）翻译场景。
  bool get isImage => this == TranslationScene.image;

  static TranslationScene fromValue(String? raw) {
    final value = (raw ?? '').trim();
    for (final scene in TranslationScene.values) {
      if (scene.value == value || scene.name == value) return scene;
    }
    return TranslationScene.title;
  }
}

/// 默认思考等级（映射 `reasoning_effort`），等同 DeepSeek 的 `none`。
///
/// 思考等级由用户以自由文本填写（deepseek 官方值：none / low / high / max，
/// 其他 OpenAI 兼容服务也可填自己的取值），这里只保留默认值。
const String defaultThinkingLevel = 'none';

/// 翻译渠道：每个场景可独立选择。
enum TranslationProvider {
  /// LLM：任意 OpenAI Chat Completions 兼容 API（默认 DeepSeek），
  /// 需要 API Key，可调思考等级。
  ///
  /// 持久化的 [value] 保持 `deepseek` 不变，旧配置切换后仍然有效。
  deepseek(
    'deepseek',
    'LLM',
    'OpenAI Chat Completions 兼容 API（默认 DeepSeek），需要 Key',
    requiresApiKey: true,
  ),

  /// Bing 免费通道：微软 Edge 翻译接口，无需 Key。
  bing('bing', 'Bing 免费', '微软 Edge 免费通道，无需 Key，速度快', requiresApiKey: false),

  /// 哔哩哔哩 Index-Translate 免费公开接口：无需 Key，支持文本与图片翻译，
  /// 可选三档模型尺寸（2B / 9B / 35B-A3B）。
  bilibili(
    'bilibili',
    '哔哩哔哩',
    'B站 Index-Translate 免费接口，无需 Key，支持文本与图片',
    requiresApiKey: false,
  );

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

  /// 是否必须配置 API Key（Bing / 哔哩哔哩免费通道不需要）。
  final bool requiresApiKey;

  /// 是否支持图片（视觉）翻译：目前仅哔哩哔哩 Index-Translate。
  bool get supportsImage => this == TranslationProvider.bilibili;

  static TranslationProvider fromValue(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    for (final provider in TranslationProvider.values) {
      if (provider.value == value || provider.name == value) return provider;
    }
    return TranslationProvider.deepseek;
  }
}

/// 哔哩哔哩 Index-Translate 模型尺寸。
///
/// 公开接口无需鉴权，模型标识固定为 `Index-Translate-2B / -9B / -35B-A3B`；
/// 三档能力侧重不同：2B 轻量最快、9B 质量与速度均衡、35B-A3B 旗舰质量最高。
enum BilibiliModelSize {
  small('Index-Translate-2B', '2B', '轻量', '速度最快，适合短标题与批量歌词'),
  medium('Index-Translate-9B', '9B', '均衡', '质量与速度平衡，默认推荐'),
  large('Index-Translate-35B-A3B', '35B-A3B', '旗舰', '译文质量最高，图片翻译推荐');

  const BilibiliModelSize(this.id, this.label, this.tag, this.description);

  /// 请求体中的模型标识（公开接口的稳定写法）。
  final String id;

  /// 设置页展示的短标签（2B / 9B / 35B-A3B）。
  final String label;

  /// 档位说明（轻量 / 均衡 / 旗舰）。
  final String tag;

  /// 档位详细说明。
  final String description;

  /// 默认档位：9B 均衡。
  static const BilibiliModelSize defaultSize = BilibiliModelSize.medium;

  /// 解析已保存的模型标识；未知值回退默认档位。
  static BilibiliModelSize fromId(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return defaultSize;
    for (final size in BilibiliModelSize.values) {
      if (value == size.id ||
          value.toLowerCase() == size.name ||
          value.toLowerCase() == size.label.toLowerCase() ||
          value.toLowerCase() == size.tag.toLowerCase()) {
        return size;
      }
    }
    // 兼容 `IndexTeam/Index-Translate-9B` 之类的本地服务写法：按结尾匹配。
    for (final size in BilibiliModelSize.values) {
      if (value.endsWith('/${size.id}') || value.endsWith(size.id)) {
        return size;
      }
    }
    return defaultSize;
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

  /// BCP-47 语言代码（持久化 / 缓存 key / LLM 提示词使用）。
  final String code;

  /// Bing 翻译接口使用的语言码（zh-Hans / zh-Hant / en / ja）。
  final String bingCode;

  /// 中文展示名。
  final String label;

  /// 英文名（提示词中使用）。
  final String englishName;

  /// 提示词中用于描述目标语言。
  String get promptName => '$label（$englishName）';

  /// 纯中文语言名（哔哩哔哩 Index-Translate 提示词使用）。
  String get chineseName => switch (this) {
    TranslationLanguage.zhCN => '简体中文',
    TranslationLanguage.zhTW => '繁体中文',
    TranslationLanguage.en => '英语',
    TranslationLanguage.ja => '日语',
  };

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
