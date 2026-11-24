// 阿里云百炼（DashScope）ASR 单元测试：请求体构造 / 响应解析 / 错误映射 /
// provider 选择。全部不联网；测试中的 Key 均为假字符串。
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/services/asr/asr_filetrans_models.dart';
import 'package:kikoe/services/asr/asr_provider.dart';
import 'package:kikoe/services/asr/asr_service.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// path_provider 测试替身：把应用目录指向临时目录。
class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.rootPath);

  final String rootPath;

  String _ensure(String name) {
    final dir = Directory('$rootPath${Platform.pathSeparator}$name');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  @override
  Future<String?> getApplicationSupportPath() async => _ensure('support');

  @override
  Future<String?> getTemporaryPath() async => _ensure('tmp');

  @override
  Future<String?> getApplicationCachePath() async => _ensure('cache');

  @override
  Future<String?> getApplicationDocumentsPath() async => _ensure('documents');
}

SubtitleDocument _document(List<String> lines) {
  return SubtitleDocument(
    cues: <SubtitleCue>[
      for (var i = 0; i < lines.length; i++)
        SubtitleCue(
          start: Duration(seconds: i * 2),
          end: Duration(seconds: i * 2 + 1),
          text: lines[i],
        ),
    ],
    format: SubtitleFormat.lrc,
    sourceLabel: 'ASR 生成',
  );
}

void main() {
  group('AsrProvider', () {
    test('fromId：未知/空回退 OpenAI，dashscope 正确识别', () {
      expect(AsrProvider.fromId(null), AsrProvider.openai);
      expect(AsrProvider.fromId(''), AsrProvider.openai);
      expect(AsrProvider.fromId('openai'), AsrProvider.openai);
      expect(AsrProvider.fromId('dashscope'), AsrProvider.dashscope);
      expect(AsrProvider.fromId('DASHSCOPE'), AsrProvider.dashscope);
      expect(AsrProvider.fromId('unknown'), AsrProvider.openai);
    });

    test('默认值与安全存储键按 provider 分离', () {
      expect(
        AsrProviderDefaults.defaultBaseUrlFor(AsrProvider.openai),
        AsrProviderDefaults.openaiBaseUrl,
      );
      expect(
        AsrProviderDefaults.defaultBaseUrlFor(AsrProvider.dashscope),
        AsrProviderDefaults.dashscopeBaseUrl,
      );
      expect(
        AsrProviderDefaults.defaultModelFor(AsrProvider.dashscope),
        'qwen-audio-3.1-asr-flash',
      );
      expect(
        AsrProviderDefaults.secureKeyFor(AsrProvider.dashscope),
        isNot(AsrProviderDefaults.secureKeyFor(AsrProvider.openai)),
      );
      expect(
        AsrProviderDefaults.dashscopeEndpointPath,
        '/api/v1/services/aigc/multimodal-generation/generation',
      );
    });
  });

  group('AsrAudioFormat', () {
    test('扩展名 → format / mime', () {
      expect(AsrAudioFormat.formatForPath('a/b/Track.MP3'), 'mp3');
      expect(AsrAudioFormat.formatForPath('track.m4a'), 'm4a');
      expect(AsrAudioFormat.formatForPath('track.wav'), 'wav');
      expect(AsrAudioFormat.formatForPath('track.flac'), 'flac');
      expect(AsrAudioFormat.formatForPath('noext'), 'mp3');
      expect(AsrAudioFormat.formatForPath('weird.xyz'), 'mp3');
      expect(AsrAudioFormat.formatForPath(null), 'mp3');
      expect(AsrAudioFormat.mimeForFormat('mp3'), 'audio/mp3');
      expect(AsrAudioFormat.mimeForFormat('m4a'), 'audio/mp4');
      expect(AsrAudioFormat.mimeForFormat('unknown'), 'audio/mp3');
      expect(AsrAudioFormat.mimeForPath('track.wav'), 'audio/wav');
    });
  });

  // ---------------------------------------------------------------------------
  // DashScope 客户端（纯函数部分）
  // ---------------------------------------------------------------------------

  group('AsrConfig', () {
    test('默认 provider 为 OpenAI，copyWith 可切换 provider', () {
      const config = AsrConfig(
        baseUrl: 'https://example.com/v1',
        apiKey: 'sk-test-dummy',
        model: 'whisper-1',
        language: 'ja',
        chunkSeconds: 600,
        concurrency: 2,
      );
      expect(config.provider, AsrProvider.openai);
      expect(config.isConfigured, isTrue);
      final dashscope = config.copyWith(
        provider: AsrProvider.dashscope,
        baseUrl: AsrProviderDefaults.dashscopeBaseUrl,
        model: AsrProviderDefaults.dashscopeModel,
      );
      expect(dashscope.provider, AsrProvider.dashscope);
      expect(dashscope.baseUrl, AsrProviderDefaults.dashscopeBaseUrl);
      expect(dashscope.model, 'qwen-audio-3.1-asr-flash');
      expect(dashscope.apiKey, 'sk-test-dummy');
    });
  });

  group('AsrState provider 与 Key', () {
    late Directory root;
    late AppServices services;
    late AsrState state;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      root = Directory.systemTemp.createTempSync('kikoe_asr_dash_');
      PathProviderPlatform.instance = _TestPathProvider(root.path);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AppPaths.init();
    });

    tearDownAll(() async {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    setUp(() async {
      await SecureStore.instance.deleteAll();
      final settings = await AppSettings.load();
      final api = KikoeruApi();
      final cache = LyricCache();
      services = AppServices(
        settings: settings,
        auth: AuthState(api: api, settings: settings),
        api: api,
        lyricCache: cache,
        subtitles: SubtitleRepository(api: api, cache: cache),
        tagCatalog: TagCatalog(api: api),
        markerStore: MarkerStore(),
        persistentPlaylist: PersistentPlaylistStore(),
        dedicatedPlaylists: DedicatedPlaylistStore(),
      );
      state = AsrState(services);
      await state.initialize();
    });

    tearDown(() {
      state.dispose();
    });

    test('默认百炼（文件转写模型）；切到 OpenAI 兼容使用预设 baseUrl/model', () {
      expect(state.provider, AsrProvider.dashscope);
      expect(state.baseUrl, AsrProviderDefaults.dashscopeBaseUrl);
      expect(state.model, AsrFiletransModel.defaultId);
      expect(state.isDashscope, isTrue);
      expect(state.configured, isFalse);

      state.setProvider(AsrProvider.openai);
      expect(state.provider, AsrProvider.openai);
      expect(state.isDashscope, isFalse);
      expect(state.baseUrl, AsrProviderDefaults.openaiBaseUrl);
      expect(state.model, AsrProviderDefaults.openaiModel);
      expect(state.config.provider, AsrProvider.openai);
    });

    test('两个 provider 的 Key 独立保存、切换不互相覆盖', () async {
      // 默认 provider 为百炼，因此首个 Key 写入百炼槽位。
      await state.setAsrApiKey('sk-test-dashscope-dummy');
      expect(state.configured, isTrue);
      expect(state.maskedApiKey, contains('••••'));
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.dashscopeSecureKey),
        'sk-test-dashscope-dummy',
      );

      state.setProvider(AsrProvider.openai);
      expect(state.configured, isFalse, reason: 'OpenAI Key 尚未设置');
      await state.setAsrApiKey('sk-test-openai-dummy');
      expect(state.configured, isTrue);
      expect(services.settings.hasAsrApiKey, isTrue);
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.openaiSecureKey),
        'sk-test-openai-dummy',
      );

      state.setProvider(AsrProvider.dashscope);
      expect(state.configured, isTrue, reason: '百炼 Key 应保留');
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.dashscopeSecureKey),
        'sk-test-dashscope-dummy',
      );

      // 清除当前（百炼）Key 不影响 OpenAI Key。
      await state.clearAsrApiKey();
      expect(state.configured, isFalse);
      state.setProvider(AsrProvider.openai);
      expect(state.configured, isTrue, reason: 'OpenAI Key 应保留');
      expect(
        await SecureStore.instance.read(AsrProviderDefaults.openaiSecureKey),
        'sk-test-openai-dummy',
      );
    });

    test('provider 的 baseUrl/model 分别保存', () {
      // 百炼：baseUrl 存 extra，model 映射到 filetransModel。
      state.setBaseUrl('https://dashscope-intl.aliyuncs.com');
      state.setModel('fun-asr');
      expect(state.baseUrl, 'https://dashscope-intl.aliyuncs.com');
      expect(state.model, 'fun-asr');
      expect(state.filetransModel, 'fun-asr');

      state.setProvider(AsrProvider.openai);
      expect(state.baseUrl, AsrProviderDefaults.openaiBaseUrl);
      expect(state.model, AsrProviderDefaults.openaiModel);

      state.setProvider(AsrProvider.dashscope);
      expect(state.baseUrl, 'https://dashscope-intl.aliyuncs.com');
      expect(state.model, 'fun-asr');
    });

    test('翻译预热回调：传入歌词行，失败被忽略', () async {
      final captured = <List<String>>[];
      state.lyricsTranslationWarmer = (lines) async {
        captured.add(lines);
      };
      await state.warmLyricsTranslation(_document(['第一行', '第二行']));
      expect(captured.single, <String>['第一行', '第二行']);

      state.lyricsTranslationWarmer = (lines) async {
        throw StateError('translation unavailable');
      };
      // 不应抛出。
      await state.warmLyricsTranslation(_document(['第三行']));

      // 未注入回调时直接返回。
      state.lyricsTranslationWarmer = null;
      await state.warmLyricsTranslation(_document(['第四行']));
    });
  });
}
