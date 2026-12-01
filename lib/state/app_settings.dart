import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../core/theme/glass.dart';
import '../services/asr/asr_filetrans_models.dart';

import 'package:uuid/uuid.dart';

/// 应用设置：全部持久化在 SharedPreferences 的一个 JSON 中，
/// 并提供 [extra] 扩展点，方便各功能模块新增无需改本文件的键值。
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs, this._values);

  final SharedPreferences _prefs;
  final Map<String, dynamic> _values;
  Timer? _saveTimer;

  static const String _storageKey = StorageKeys.settings;

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> values = {};
    var hasExistingSettings = false;
    try {
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          values = decoded;
          hasExistingSettings = true;
        }
      }
    } catch (_) {}
    var needsSave = false;
    // 已有本地配置的旧版本用户升级后自动跳过欢迎页；全新安装显式写入 false，
    // 避免用户尚未完成引导就退出应用时在下次启动被误判为旧用户。
    if (!values.containsKey('welcomeCompleted')) {
      values['welcomeCompleted'] = hasExistingSettings;
      needsSave = true;
    }
    // 旧版默认单行 24 单位过短，升级后把未改过的旧默认迁移到 48；
    // 用户主动选择的值（非旧默认 24）保持不变。
    const migrationKey = 'asrLineLimitV2Migrated';
    if (values[migrationKey] != true) {
      if (values['asrMaxLineChars'] == 24) {
        values['asrMaxLineChars'] = 48;
      }
      values[migrationKey] = true;
      needsSave = true;
    }
    if (needsSave) {
      try {
        await prefs.setString(_storageKey, jsonEncode(values));
      } catch (_) {}
    }
    final settings = AppSettings._(prefs, values);
    AppEffects.glassEnabled = settings.enableGlassEffects;
    return settings;
  }

  Map<String, dynamic> get raw => Map.unmodifiable(_values);

  /// 从备份恢复设置：跳过服务器地址、设备引导标记与任何疑似凭据字段。
  ///
  /// 备份只在用户主动导出时生成；登录 token / 密码存放在安全存储，不进入备份。
  void applyBackup(Map<String, dynamic> values) {
    var changed = false;
    for (final entry in values.entries) {
      final key = entry.key;
      final lower = key.toLowerCase();
      if (lower == 'serverurl' ||
          lower == 'welcomecompleted' ||
          lower.contains('token') ||
          lower.contains('password') ||
          lower.contains('secret')) {
        continue;
      }
      _values[key] = entry.value;
      changed = true;
    }
    if (!changed) return;
    AppEffects.glassEnabled = enableGlassEffects;
    _scheduleSave();
    notifyListeners();
  }

  /// 任意扩展键（string 存储，便于跨模块协作）。
  T extra<T>(String key, T fallback) {
    final value = _values[key];
    if (value is T) return value;
    if (fallback is int) return (int.tryParse('$value') ?? fallback) as T;
    if (fallback is double) {
      return (double.tryParse('$value') ?? fallback) as T;
    }
    if (fallback is bool) {
      if (value is bool) return value as T;
      if (value == null) return fallback;
      final parsed = value.toString().trim().toLowerCase();
      if (parsed == 'true') return true as T;
      if (parsed == 'false') return false as T;
      return fallback;
    }
    if (value == null) return fallback;
    return value as T;
  }

  void setExtra(String key, Object? value) {
    _values[key] = value;
    _scheduleSave();
    notifyListeners();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _saveNow);
  }

  Future<void> _saveNow() async {
    try {
      await _prefs.setString(_storageKey, jsonEncode(_values));
    } catch (_) {}
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    await _saveNow();
  }

  // ---------------------------------------------------------------------------
  // 外观
  // ---------------------------------------------------------------------------

  ThemeMode get themeMode {
    switch (_values['themeMode']) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  set themeMode(ThemeMode mode) {
    _values['themeMode'] = mode.name;
    _scheduleSave();
    notifyListeners();
  }

  bool get useDynamicColor => _values['useDynamicColor'] != false;

  set useDynamicColor(bool value) {
    _values['useDynamicColor'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 自定义主题色（null 表示使用品牌色）。
  int? get seedColorValue {
    final value = _values['seedColor'];
    if (value is int) return value;
    return int.tryParse('${value ?? ''}');
  }

  set seedColorValue(int? value) {
    if (value == null) {
      _values.remove('seedColor');
    } else {
      _values['seedColor'] = value;
    }
    _scheduleSave();
    notifyListeners();
  }

  Color? get seedColor =>
      seedColorValue == null ? null : Color(seedColorValue!);

  /// 隐私模式：模糊成人作品封面（默认开启，避免尴尬）。
  bool get blurNsfwCovers => _values['blurNsfw'] == true;

  set blurNsfwCovers(bool value) {
    _values['blurNsfw'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 是否启用毛玻璃模糊效果（关闭后降级为纯色背景以降低 GPU 合成开销）。
  bool get enableGlassEffects => _values['enableGlassEffects'] != false;

  set enableGlassEffects(bool value) {
    _values['enableGlassEffects'] = value;
    AppEffects.glassEnabled = value;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 浏览 / 列表
  // ---------------------------------------------------------------------------

  int get pageSize => extra<int>('pageSize', ApiDefaults.pageSize);

  set pageSize(int value) {
    _values['pageSize'] = value;
    _scheduleSave();
    notifyListeners();
  }

  WorkOrder get defaultOrder {
    final raw = _values['defaultOrder']?.toString();
    return WorkOrder.values.firstWhere(
      (e) => e.value == raw,
      // 与 asmr.one 作品页默认排序一致：`create_date desc`（最新收录）。
      orElse: () => WorkOrder.createDate,
    );
  }

  set defaultOrder(WorkOrder value) {
    _values['defaultOrder'] = value.value;
    _scheduleSave();
    notifyListeners();
  }

  SortDirection get defaultSort {
    final raw = _values['defaultSort']?.toString();
    return SortDirection.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => SortDirection.desc,
    );
  }

  set defaultSort(SortDirection value) {
    _values['defaultSort'] = value.value;
    _scheduleSave();
    notifyListeners();
  }

  /// 首页是否隐藏 NSFW 作品（仅显示全年龄）。
  bool get hideNsfwInHome => _values['hideNsfwInHome'] == true;

  set hideNsfwInHome(bool value) {
    _values['hideNsfwInHome'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 推荐算法 UUID（首次访问时生成并持久化，匿名也可用推荐接口）。
  String get recommenderUuid {
    final existing = _values['recommenderUuid']?.toString();
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = const Uuid().v4();
    _values['recommenderUuid'] = generated;
    _scheduleSave();
    return generated;
  }

  /// 首页信息流数据源：最新作品 / 热门作品 / 推荐作品（排序面板顶部选择）。
  HomeFeedSource get homeFeedSource =>
      HomeFeedSource.fromValue(_values['homeFeedSource']?.toString());

  set homeFeedSource(HomeFeedSource value) {
    _values['homeFeedSource'] = value.value;
    _scheduleSave();
    notifyListeners();
  }

  /// 一次性保存首页信息流的数据源与排序（只通知一次，避免列表重复重建）。
  void updateHomeFeed({
    required HomeFeedSource source,
    required WorkOrder order,
    required SortDirection sort,
  }) {
    if (homeFeedSource == source &&
        defaultOrder == order &&
        defaultSort == sort) {
      return;
    }
    _values['homeFeedSource'] = source.value;
    _values['defaultOrder'] = order.value;
    _values['defaultSort'] = sort.value;
    _scheduleSave();
    notifyListeners();
  }

  /// 播放页标题/名称是否优先显示译文（false = 原文）。
  bool get playerTitleTranslation => _values['playerTitleTranslation'] != false;

  set playerTitleTranslation(bool value) {
    _values['playerTitleTranslation'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 详情页标题默认显示原文（false = 默认显示译文）。
  bool get detailTitleShowOriginal =>
      _values['detailTitleShowOriginal'] == true;

  set detailTitleShowOriginal(bool value) {
    _values['detailTitleShowOriginal'] = value;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 播放
  // ---------------------------------------------------------------------------

  /// 优先使用压缩音质（节省流量）。
  /// 默认使用压缩音质（节省流量；可在设置中切换为原声）。
  bool get preferLowQuality => _values['preferLowQuality'] != false;

  set preferLowQuality(bool value) {
    _values['preferLowQuality'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 自动连播下一首。
  bool get autoPlayNext => _values['autoPlayNext'] != false;

  set autoPlayNext(bool value) {
    _values['autoPlayNext'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 播放时保持屏幕常亮。
  bool get keepScreenOn => _values['keepScreenOn'] != false;

  set keepScreenOn(bool value) {
    _values['keepScreenOn'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 定时关闭时淡出。
  bool get sleepFadeOut => _values['sleepFadeOut'] != false;

  set sleepFadeOut(bool value) {
    _values['sleepFadeOut'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 默认播放倍速。
  double get playbackSpeed => extra<double>('playbackSpeed', 1.0);

  set playbackSpeed(double value) {
    _values['playbackSpeed'] = value;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 歌词
  // ---------------------------------------------------------------------------

  double get lyricFontSize => extra<double>('lyricFontSize', 17.0);

  set lyricFontSize(double value) {
    _values['lyricFontSize'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 歌词是否居中显示。
  bool get lyricCenter => _values['lyricCenter'] != false;

  set lyricCenter(bool value) {
    _values['lyricCenter'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 是否在通知栏显示当前歌词。
  bool get showLyricInNotification => _values['lyricInNotification'] != false;

  set showLyricInNotification(bool value) {
    _values['lyricInNotification'] = value;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 下载 / 缓存
  // ---------------------------------------------------------------------------

  int get maxConcurrentDownloads => extra<int>('maxConcurrentDownloads', 3);

  set maxConcurrentDownloads(int value) {
    _values['maxConcurrentDownloads'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 下载字幕文件。
  bool get downloadSubtitles => _values['downloadSubtitles'] != false;

  set downloadSubtitles(bool value) {
    _values['downloadSubtitles'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 音频缓存上限（MB）。
  int get audioCacheLimitMb => extra<int>('audioCacheLimitMb', 2048);

  set audioCacheLimitMb(int value) {
    _values['audioCacheLimitMb'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 下载总配额（MB）；0 表示不限制。达到后新的下载任务直接失败并提示。
  int get downloadLimitMb => extra<int>('downloadLimitMb', 0);

  set downloadLimitMb(int value) {
    _values['downloadLimitMb'] = value < 0 ? 0 : value;
    _scheduleSave();
    notifyListeners();
  }

  /// 仅在 Wi-Fi / 以太网下开始下载（移动网络时任务失败并提示）。
  bool get wifiOnlyDownloads => _values['wifiOnlyDownloads'] == true;

  set wifiOnlyDownloads(bool value) {
    _values['wifiOnlyDownloads'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 是否启用边听边缓存。
  bool get enableStreamCache => _values['enableStreamCache'] != false;

  set enableStreamCache(bool value) {
    _values['enableStreamCache'] = value;
    _scheduleSave();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 服务器 / 账号
  // ---------------------------------------------------------------------------

  String get serverUrl =>
      _values['serverUrl']?.toString() ?? ApiDefaults.defaultBaseUrl;

  set serverUrl(String value) {
    _values['serverUrl'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 未登录时自动使用游客账号（ASMR One）。
  bool get autoGuestLogin => _values['autoGuestLogin'] == true;

  set autoGuestLogin(bool value) {
    _values['autoGuestLogin'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 是否已完成首次启动欢迎引导。
  bool get welcomeCompleted => _values['welcomeCompleted'] == true;

  set welcomeCompleted(bool value) {
    if (_values['welcomeCompleted'] == value) return;
    _values['welcomeCompleted'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 搜索历史保留条数。
  int get searchHistoryLimit => extra<int>('searchHistoryLimit', 20);

  // ---------------------------------------------------------------------------
  // ASR 歌词
  // ---------------------------------------------------------------------------

  /// ASR 服务地址（OpenAI 兼容的 /v1 基址）。
  String get asrBaseUrl =>
      _values['asrBaseUrl']?.toString() ?? 'https://api.openai.com/v1';

  set asrBaseUrl(String value) {
    _values['asrBaseUrl'] = value;
    _scheduleSave();
    notifyListeners();
  }

  String get asrModel => _values['asrModel']?.toString() ?? 'whisper-1';

  set asrModel(String value) {
    _values['asrModel'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// ASR 识别语言，例如 ja / zh / auto。
  String get asrLanguage => _values['asrLanguage']?.toString() ?? 'ja';

  set asrLanguage(String value) {
    _values['asrLanguage'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 单段切分时长（秒）。
  int get asrChunkSeconds => extra<int>('asrChunkSeconds', 600);

  set asrChunkSeconds(int value) {
    _values['asrChunkSeconds'] = value;
    _scheduleSave();
    notifyListeners();
  }

  int get asrConcurrency => extra<int>('asrConcurrency', 2);

  set asrConcurrency(int value) {
    _values['asrConcurrency'] = value;
    _scheduleSave();
    notifyListeners();
  }

  bool get asrAutoSave => _values['asrAutoSave'] != false;

  set asrAutoSave(bool value) {
    _values['asrAutoSave'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// ASR API Key 单独存放在安全存储中（见 AsrState）。
  bool get hasAsrApiKey => _values['asrHasApiKey'] == true;

  set hasAsrApiKey(bool value) {
    _values['asrHasApiKey'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 百炼非实时文件转写模型 ID（默认 qwen-audio-3.1-asr-flash-filetrans）。
  String get asrFiletransModel =>
      extra<String>('asrFiletransModel', AsrFiletransModel.defaultId);

  set asrFiletransModel(String value) {
    _values['asrFiletransModel'] = AsrFiletransModel.isKnown(value)
        ? value.trim()
        : AsrFiletransModel.defaultId;
    _scheduleSave();
    notifyListeners();
  }

  /// 百炼识别语言提示（language_hints），默认日语；`auto` 表示不传。
  String get asrLanguageHint =>
      extra<String>('asrLanguageHint', AsrLanguageOptions.defaultCode);

  set asrLanguageHint(String value) {
    final code = value.trim().toLowerCase();
    _values['asrLanguageHint'] = code.isEmpty
        ? AsrLanguageOptions.defaultCode
        : code;
    _scheduleSave();
    notifyListeners();
  }

  /// 是否把 ASR 长句按标点/字级时间戳/间隔/最大行长自动拆成多行。
  bool get asrSplitLongLines => _values['asrSplitLongLines'] != false;

  set asrSplitLongLines(bool value) {
    _values['asrSplitLongLines'] = value;
    _scheduleSave();
    notifyListeners();
  }

  /// 单行最大长度（加权字符单位：中日文 1 字 = 1，拉丁字母 = 0.5）。
  int get asrMaxLineChars => extra<int>('asrMaxLineChars', 48);

  set asrMaxLineChars(int value) {
    _values['asrMaxLineChars'] = value.clamp(8, 80);
    _scheduleSave();
    notifyListeners();
  }

  /// WAV 音频上传前是否本地压缩为 MP3（减少上传时间与流量）。
  bool get asrCompressWavToMp3 => _values['asrCompressWavToMp3'] != false;

  set asrCompressWavToMp3(bool value) {
    _values['asrCompressWavToMp3'] = value;
    _scheduleSave();
    notifyListeners();
  }

  // 注：旧版本曾有 `asrUseSystemSensitiveWordFilter` 敏感词开关，现已固定关闭并
  // 从设置页移除；旧存储键不做迁移，读取时直接忽略（存在也不影响运行）。

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}
