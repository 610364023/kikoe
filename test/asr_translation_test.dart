// ASR 歌词语言标注 + 手动翻译测试：源语言标注（[la:]/meta/SRT 命名）、手动
// translateLyrics（成功/目标=源/translator 缺失/异常）、restore 不自动翻译、
// AsrJob JSON round-trip。使用假 AsrFiletransApi 与假 translator，不联网。
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';
import 'package:kikoe/services/asr/asr_filetrans_models.dart';
import 'package:kikoe/services/asr/asr_filetrans_service.dart';
import 'package:kikoe/services/asr/asr_service.dart';
import 'package:kikoe/services/asr/asr_task_store.dart';
import 'package:kikoe/services/markers/marker_store.dart';
import 'package:kikoe/services/playback/persistent_playlist_store.dart';
import 'package:kikoe/services/playlist/dedicated_playlist_store.dart';
import 'package:kikoe/services/subtitle/lyric_cache.dart';
import 'package:kikoe/services/subtitle/subtitle_repository.dart';
import 'package:kikoe/services/tags/tag_catalog.dart';
import 'package:kikoe/state/app_settings.dart';
import 'package:kikoe/state/asr_state.dart';
import 'package:kikoe/state/auth_state.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

SubtitleDocument _document(List<String> texts) => SubtitleDocument(
  cues: <SubtitleCue>[
    for (var i = 0; i < texts.length; i++)
      SubtitleCue(
        start: Duration(seconds: i * 2),
        end: Duration(seconds: i * 2 + 1),
        text: texts[i],
      ),
  ],
  format: SubtitleFormat.lrc,
  sourceLabel: 'ASR 生成',
);

/// 立即完成的假文件转写实现（日语原文 3 句，源语言 ja）。
class _FakeFiletransApi implements AsrFiletransApi {
  int calls = 0;
  final SubtitleDocument document = _document(<String>[
    'こんにちは一',
    'こんにちは二',
    'こんにちは三',
  ]);

  @override
  Future<AsrFiletransResult> transcribeFiletrans({
    required Work work,
    required PlayableTrack track,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
    void Function(String taskId)? onTaskSubmitted,
  }) async {
    calls += 1;
    onTaskSubmitted?.call('task-$calls');
    onProgress?.call(
      AsrProgressUpdate(
        status: AsrJobStatus.finalizing,
        progress: 0.99,
        message: '正在保存字幕文件…',
        taskId: 'task-$calls',
        sentenceCount: document.cues.length,
      ),
    );
    return AsrFiletransResult(
      document: document,
      sentenceCount: document.cues.length,
      sourceLanguageCode: 'ja',
      sourceLanguageLabel: '日语',
      taskId: 'task-$calls',
      elapsed: const Duration(seconds: 2),
    );
  }

  @override
  Future<AsrFiletransResult> resumeFiletrans({
    required int workId,
    required String trackKey,
    required String trackTitle,
    required String modelId,
    required String taskId,
    required int audioDurationMs,
    required AsrFiletransConfig config,
    AsrCancelToken? cancelToken,
    void Function(AsrProgressUpdate update)? onProgress,
  }) => transcribeFiletrans(
    work: Work(id: workId, title: trackTitle),
    track: PlayableTrack(
      work: Work(id: workId, title: trackTitle),
      audio: TrackNode(type: 'audio', title: trackTitle, hash: trackKey),
      index: 0,
    ),
    config: config,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  @override
  Future<bool> cancelRemoteTask({
    required String baseUrl,
    required String apiKey,
    required String modelId,
    required String taskId,
  }) async => true;
}

Work _work(int id) => Work(id: id, title: '作品$id');

PlayableTrack _track(Work work) => PlayableTrack(
  work: work,
  audio: TrackNode(
    type: 'audio',
    hash: '${work.id}/1',
    title: '曲目1',
    workId: work.id,
    workTitle: work.title,
    durationSeconds: 60,
    mediaStreamUrl: 'https://media.example/file',
    mediaDownloadUrl: 'https://media.example/file',
  ),
  index: 0,
);

void main() {
  late Directory root;
  late AppServices services;
  late _FakeFiletransApi fake;
  late AsrState state;
  late LocalJsonStore store;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('kikoe_asr_lang_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
    await AppPaths.init();
  });

  tearDownAll(() async {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    try {
      await SecureStore.instance.deleteAll();
    } catch (_) {}
    final storesDir = Directory(
      '${root.path}${Platform.pathSeparator}support'
      '${Platform.pathSeparator}stores',
    );
    if (!storesDir.existsSync()) storesDir.createSync(recursive: true);
    final storeFile = File(
      '${storesDir.path}${Platform.pathSeparator}asr_tasks_lang_test.json',
    );
    if (storeFile.existsSync()) storeFile.deleteSync();
    store = LocalJsonStore('asr_tasks_lang_test');

    final settings = await AppSettings.load();
    final api = KikoeruApi();
    final cache = LyricCache();
    final persistentPlaylist = PersistentPlaylistStore();
    await persistentPlaylist.initialize();
    final dedicatedPlaylists = DedicatedPlaylistStore();
    await dedicatedPlaylists.initialize();
    services = AppServices(
      settings: settings,
      auth: AuthState(api: api, settings: settings),
      api: api,
      lyricCache: cache,
      subtitles: SubtitleRepository(api: api, cache: cache),
      tagCatalog: TagCatalog(api: api),
      markerStore: MarkerStore(),
      persistentPlaylist: persistentPlaylist,
      dedicatedPlaylists: dedicatedPlaylists,
    );
    fake = _FakeFiletransApi();
    state = AsrState(
      services,
      taskStore: AsrTaskStore(store: store),
      filetransApi: fake,
    );
    await state.initialize();
    await state.setAsrApiKey('sk-test-dashscope-dummy');
    state.translationTargetCode = () => 'zh';
    state.translationTargetLabel = () => '中文';
  });

  tearDown(() async {
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 30));
  });

  Future<AsrJob> generateOne() async {
    final work = _work(100);
    return state.generate(work: work, track: _track(work));
  }

  test('toLrc 语言标注 / SRT 文件命名 / 译文变体写入', () async {
    final document = _document(<String>['一句', '二句']);
    expect(document.toLrc(language: 'ja'), contains('[la:ja]'));
    expect(document.toLrc(language: 'zh'), contains('[la:zh]'));
    expect(document.toLrc().contains('[la:'), isFalse);
    expect(
      LyricCache.asrSrtFileNameFor(3, 'a/b', 'ja'),
      endsWith('.asr.ja.srt'),
    );
    final file = await services.lyricCache.fileForAsrSrt(3, 'a/b', 'ja');
    expect(file.path, endsWith('.asr.ja.srt'));
    final variant = await services.lyricCache.fileForAsrVariant(
      3,
      'a/b',
      'zh',
      extension: 'lrc',
    );
    expect(variant.path, endsWith('.asr.zh.lrc'));

    final written = await services.lyricCache.writeAsrVariant(
      3,
      'a/b',
      document,
      'zh',
    );
    expect(written, isNotNull);
    expect(written!.readAsStringSync(), contains('[la:zh]'));
    final srt = await services.lyricCache.writeAsrSrt(3, 'a/b', document, 'zh');
    expect(srt, isNotNull);
    expect(srt!.readAsStringSync(), contains('-->'));
    final meta = AsrLyricMeta(
      sourceCode: 'ja',
      sourceLabel: '日语',
      model: AsrFiletransModel.defaultId,
      translations: <AsrLyricTranslation>[
        AsrLyricTranslation(
          code: 'zh',
          label: '中文',
          lrcFile: written.path,
          srtFile: srt.path,
        ),
      ],
    );
    await services.lyricCache.writeAsrMeta(3, 'a/b', meta);
    final restoredMeta = await services.lyricCache.readAsrMeta(3, 'a/b');
    expect(restoredMeta?.sourceCode, 'ja');
    expect(restoredMeta?.sourceLabel, '日语');
    expect(restoredMeta?.translations.single.code, 'zh');
    expect(await services.lyricCache.hasAsrTranslation(3, 'a/b'), isTrue);
    expect(
      (await services.lyricCache.readAsrTranslated(3, 'a/b'))?.cues.length,
      2,
    );
  });

  test('ASR 完成：标注源语言并写 meta，不自动翻译', () async {
    var translatorCalls = 0;
    state.lyricsTranslator = (lines) async {
      translatorCalls += 1;
      return lines.map((line) => '译:$line').toList();
    };
    final job = await generateOne();
    expect(job.status, AsrJobStatus.done);
    expect(job.sourceLanguageCode, 'ja');
    expect(job.sourceLanguageLabel, '日语');
    expect(job.translationStatus, AsrTranslationStatus.none);
    expect(job.translatedLanguageCode, isNull);
    expect(job.translatedLrcPath, isNull);
    expect(job.translationError, isNull);
    // 不自动翻译。
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(translatorCalls, 0);

    final meta = await services.lyricCache.readAsrMeta(
      job.workId,
      job.trackKey,
    );
    expect(meta?.sourceCode, 'ja');
    expect(meta?.sourceLabel, '日语');
    expect(meta?.translations, isEmpty);
  });

  test('手动翻译成功：写译文 LRC/SRT（含 [la:zh]）并更新 meta', () async {
    final job = await generateOne();
    final translatorArgs = <List<String>>[];
    state.lyricsTranslator = (lines) async {
      translatorArgs.add(lines);
      return lines.map((line) => '译:$line').toList();
    };
    final ok = await state.translateLyrics(job.trackKey);
    expect(ok, isTrue);
    expect(translatorArgs.single.length, 3);
    expect(job.translationStatus, AsrTranslationStatus.done);
    expect(job.translatedLanguageCode, 'zh');
    expect(job.translatedLanguageLabel, '中文');
    expect(job.translatedCount, 3);
    expect(job.translationError, isNull);
    expect(job.translatedLrcPath, endsWith('.asr.zh.lrc'));
    expect(job.translatedSrtPath, endsWith('.asr.zh.srt'));

    final lrc = File(job.translatedLrcPath!);
    expect(lrc.existsSync(), isTrue);
    final lrcText = lrc.readAsStringSync();
    expect(lrcText, contains('[la:zh]'));
    expect(lrcText, contains('译:こんにちは一'));
    final srt = File(job.translatedSrtPath!);
    expect(srt.existsSync(), isTrue);
    expect(srt.readAsStringSync(), contains('译:こんにちは一'));

    final meta = await services.lyricCache.readAsrMeta(
      job.workId,
      job.trackKey,
    );
    expect(meta?.translations.length, 1);
    expect(meta?.translations.single.code, 'zh');
    expect(meta?.translations.single.label, '中文');
    expect(meta?.translations.single.lrcFile, job.translatedLrcPath);

    // 再次翻译同语言：覆盖 meta 条目而非重复。
    expect(await state.translateLyrics(job.trackKey), isTrue);
    final meta2 = await services.lyricCache.readAsrMeta(
      job.workId,
      job.trackKey,
    );
    expect(meta2?.translations.length, 1);
  });

  test('目标语言 == 源语言：失败且不请求 translator', () async {
    final job = await generateOne();
    var calls = 0;
    state.lyricsTranslator = (lines) async {
      calls += 1;
      return lines;
    };
    state.translationTargetCode = () => 'ja';
    state.translationTargetLabel = () => '日语';
    final ok = await state.translateLyrics(job.trackKey);
    expect(ok, isFalse);
    expect(calls, 0);
    expect(job.translationStatus, AsrTranslationStatus.failed);
    expect(job.translationError, contains('已是目标语言'));
    expect(job.translatedLrcPath, isNull);
  });

  test('translator 缺失 / 返回 null / 全部未变化 → 失败', () async {
    final job = await generateOne();
    state.lyricsTranslator = null;
    expect(await state.translateLyrics(job.trackKey), isFalse);
    expect(job.translationStatus, AsrTranslationStatus.failed);
    expect(job.translationError, contains('翻译不可用'));

    state.lyricsTranslator = (lines) async => null;
    expect(await state.translateLyrics(job.trackKey), isFalse);
    expect(job.translationStatus, AsrTranslationStatus.failed);

    state.lyricsTranslator = (lines) async => List<String>.from(lines);
    expect(await state.translateLyrics(job.trackKey), isFalse);
    expect(job.translationStatus, AsrTranslationStatus.failed);
    expect(job.translatedLrcPath, isNull);
  });

  test('translator 抛异常 → failed 且 error 可读', () async {
    final job = await generateOne();
    state.lyricsTranslator = (lines) async => throw StateError('boom');
    expect(await state.translateLyrics(job.trackKey), isFalse);
    expect(job.translationStatus, AsrTranslationStatus.failed);
    expect(job.translationError, contains('翻译失败'));
    expect(job.translationError, contains('boom'));
    expect(job.status, AsrJobStatus.done);
  });

  test('重启恢复：running 翻译标记中断，不自动重新翻译', () async {
    final job = await generateOne();
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final seededStore = AsrTaskStore(
      store: LocalJsonStore('asr_tasks_lang_test'),
    );
    final stored = await seededStore.load();
    expect(stored, isNotEmpty);
    final target = stored.firstWhere((item) => item.trackKey == job.trackKey);
    target.translationStatus = AsrTranslationStatus.running;
    await seededStore.save(stored);
    await seededStore.flush();

    var calls = 0;
    state = AsrState(
      services,
      taskStore: AsrTaskStore(store: LocalJsonStore('asr_tasks_lang_test')),
      filetransApi: fake,
    );
    state.lyricsTranslator = (lines) async {
      calls += 1;
      return lines.map((line) => '译:$line').toList();
    };
    await state.initialize();
    final restored = state.jobFor(target.trackKey)!;
    expect(restored.translationStatus, AsrTranslationStatus.failed);
    expect(restored.translationError, contains('翻译中断'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(calls, 0);
  });

  test('AsrJob 语言/译文新字段 JSON round-trip', () {
    final job = AsrJob(
      workId: 1,
      workTitle: '作品',
      trackKey: '1/1',
      trackTitle: '曲目',
      model: AsrFiletransModel.defaultId,
      audioDurationMs: 60000,
      createdAt: DateTime(2026, 11, 2),
      sourceLanguageCode: 'ja',
      sourceLanguageLabel: '日语',
      translationStatus: AsrTranslationStatus.done,
      translatedLanguageCode: 'zh',
      translatedLanguageLabel: '中文',
      translatedLrcPath: '/tmp/a.asr.zh.lrc',
      translatedSrtPath: '/tmp/a.asr.zh.srt',
      translatedCount: 3,
    );
    final json = job.toJson();
    expect(json['sourceLanguageCode'], 'ja');
    expect(json['sourceLanguageLabel'], '日语');
    expect(json['translationStatus'], 'done');
    expect(json['translatedLanguageCode'], 'zh');
    expect(json['translatedLrcPath'], '/tmp/a.asr.zh.lrc');
    expect(json['translatedCount'], 3);
    expect(json.containsKey('bilingualSrtPath'), isFalse);
    expect(json.containsKey('translatedLines'), isFalse);

    final restored = AsrJob.fromJson(json);
    expect(restored.sourceLanguageCode, 'ja');
    expect(restored.sourceLanguageLabel, '日语');
    expect(restored.translationStatus, AsrTranslationStatus.done);
    expect(restored.translationStatus.label, '已翻译');
    expect(restored.translatedLanguageCode, 'zh');
    expect(restored.translatedLanguageLabel, '中文');
    expect(restored.translatedLrcPath, '/tmp/a.asr.zh.lrc');
    expect(restored.translatedSrtPath, '/tmp/a.asr.zh.srt');
    expect(restored.translatedCount, 3);
    expect(restored.translationError, isNull);

    final failed = AsrJob.fromJson(<String, dynamic>{
      'workId': 2,
      'trackKey': '2/1',
      'translationStatus': 'failed',
      'translationError': '当前歌词已是目标语言',
    });
    expect(failed.translationStatus, AsrTranslationStatus.failed);
    expect(failed.translationError, contains('已是目标语言'));
    expect(failed.translatedCount, 0);
  });
}
