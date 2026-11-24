// 已生成字幕管理：主文件名 key 导入/导出/编辑/重新拆分/生效范围/迁移。
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/app_services.dart';
import 'package:kikoe/core/db/app_database.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/core/storage/secure_store.dart';
import 'package:kikoe/core/utils/lyric_key.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/services/asr/asr_line_splitter.dart';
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

SubtitleDocument _document(List<String> texts, {int seconds = 3}) {
  return SubtitleDocument(
    cues: <SubtitleCue>[
      for (var i = 0; i < texts.length; i++)
        SubtitleCue(
          start: Duration(seconds: i * seconds),
          end: Duration(seconds: i * seconds + seconds),
          text: texts[i],
        ),
    ],
    format: SubtitleFormat.lrc,
  );
}

/// 带字级时间戳的 ASR 原始返回：一句包含标点与多个词。
Map<String, dynamic> _rawJson() => <String, dynamic>{
  'properties': <String, dynamic>{
    'original_duration_in_milliseconds': 9000,
    'audio_format': 'mp3',
  },
  'transcripts': <dynamic>[
    <String, dynamic>{
      'channel_id': 0,
      'text': '嗯，今天的雨很大，我们要不要一起听点什么。如果明天还是这样，我们就在家待着吧。',
      'sentences': <dynamic>[
        <String, dynamic>{
          'begin_time': 0,
          'end_time': 12000,
          'text': '嗯，今天的雨很大，我们要不要一起听点什么。如果明天还是这样，我们就在家待着吧。',
          'words': <dynamic>[
            <String, dynamic>{'begin_time': 0, 'end_time': 300, 'text': '嗯'},
            <String, dynamic>{'begin_time': 500, 'end_time': 900, 'text': '今天'},
            <String, dynamic>{
              'begin_time': 1000,
              'end_time': 1300,
              'text': '的',
            },
            <String, dynamic>{
              'begin_time': 1400,
              'end_time': 1900,
              'text': '雨',
            },
            <String, dynamic>{
              'begin_time': 2000,
              'end_time': 2500,
              'text': '很',
            },
            <String, dynamic>{
              'begin_time': 2600,
              'end_time': 3100,
              'text': '大',
            },
            <String, dynamic>{
              'begin_time': 3500,
              'end_time': 4000,
              'text': '我们',
            },
            <String, dynamic>{
              'begin_time': 4100,
              'end_time': 4500,
              'text': '要不要',
            },
            <String, dynamic>{
              'begin_time': 4600,
              'end_time': 5100,
              'text': '一起',
            },
            <String, dynamic>{
              'begin_time': 5200,
              'end_time': 5800,
              'text': '听',
            },
            <String, dynamic>{
              'begin_time': 5900,
              'end_time': 6500,
              'text': '点什么',
            },
            <String, dynamic>{
              'begin_time': 7000,
              'end_time': 7400,
              'text': '如果',
            },
            <String, dynamic>{
              'begin_time': 7500,
              'end_time': 7900,
              'text': '明天',
            },
            <String, dynamic>{
              'begin_time': 8000,
              'end_time': 8400,
              'text': '还是',
            },
            <String, dynamic>{
              'begin_time': 8500,
              'end_time': 8900,
              'text': '这样',
            },
            <String, dynamic>{
              'begin_time': 9000,
              'end_time': 9400,
              'text': '我们',
            },
            <String, dynamic>{
              'begin_time': 9500,
              'end_time': 9900,
              'text': '就在家',
            },
            <String, dynamic>{
              'begin_time': 10000,
              'end_time': 10400,
              'text': '待着',
            },
            <String, dynamic>{
              'begin_time': 10500,
              'end_time': 11000,
              'text': '吧',
            },
          ],
        },
      ],
    },
  ],
};

void main() {
  late Directory root;
  late AppServices services;
  late AsrState state;
  late LocalJsonStore store;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('kikoe_asr_manage_');
    PathProviderPlatform.instance = _TestPathProvider(root.path);
    await AppPaths.init();
  });

  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> createState() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    try {
      await SecureStore.instance.deleteAll();
    } catch (_) {}
    await AppDatabase.instance.deleteDocument('asr_manage_test');
    store = LocalJsonStore('asr_manage_test');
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
    state = AsrState(services, taskStore: AsrTaskStore(store: store));
    await state.initialize();
  }

  setUp(createState);

  tearDown(() async {
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test('导入歌词：写 LRC/SRT/meta，进入字幕列表并可导出 LRC/SRT', () async {
    final job = await state.importLyrics(
      workId: 501,
      workTitle: '管理测试作品',
      trackTitle: '01 导入测试',
      document: _document(<String>['第一句', '第二句']),
      importedFrom: '本地文件 test.lrc',
      modelName: '导入文件',
    );
    expect(job, isNotNull);
    expect(job!.status, AsrJobStatus.done);
    expect(job.saved, isTrue);
    expect(job.origin, AsrJobOrigin.imported);
    expect(job.sourceLanguageCode, 'zh');
    final key = LyricKey.normalize('01 导入测试');
    expect(job.trackKey, key);

    final entries = await state.refreshSubtitleEntries();
    final entry = entries.singleWhere((item) => item.workId == 501);
    expect(entry.trackTitle, '01 导入测试');
    expect(entry.workTitle, '管理测试作品');
    expect(entry.sentenceCount, 2);
    expect(entry.origin, AsrLyricOrigin.imported);
    expect(entry.hasRaw, isFalse);
    expect(entry.edited, isFalse);
    expect(entry.originLabel, contains('导入'));

    final lrc = await state.buildExportData(
      workId: 501,
      lyricKey: key,
      trackTitle: '01 导入测试',
      format: AsrExportFormat.lrc,
    );
    expect(lrc, isNotNull);
    expect(lrc!.fileName, '01 导入测试.lrc');
    expect(lrc.content, contains('第一句'));
    final srt = await state.buildExportData(
      workId: 501,
      lyricKey: key,
      trackTitle: '01 导入测试',
      format: AsrExportFormat.srt,
    );
    expect(srt!.content, contains('-->'));
    expect(
      await state.buildExportData(
        workId: 501,
        lyricKey: key,
        trackTitle: '01 导入测试',
        format: AsrExportFormat.raw,
      ),
      isNull,
    );
  });

  test('导入原始 JSON：保留原始数据，可按字级时间戳重新拆分并导出', () async {
    final raw = _rawJson();
    final document = state.buildDocumentFromRaw(
      raw,
      trackTitle: '02 原始数据曲目',
      options: const AsrSplitOptions(maxLineUnits: 20),
    );
    expect(document.cues, isNotEmpty);
    // 原始一句长句会被自动拆成多行。
    expect(document.cues.length, greaterThan(1));
    expect(document.cues.map((cue) => cue.text).join(), contains('今天的雨很大'));

    final job = await state.importLyrics(
      workId: 502,
      workTitle: '管理测试作品',
      trackTitle: '02 原始数据曲目',
      document: document,
      importedFrom: '文件 raw.json（ASR 原始数据）',
      rawJson: raw,
      modelName: 'ASR 原始数据',
    );
    expect(job?.rawSaved, isTrue);
    final key = LyricKey.normalize('02 原始数据曲目');
    expect(await state.readRawData(502, key), isNotNull);
    expect(await state.readRawDataText(502, key), contains('transcripts'));

    final rawExport = await state.buildExportData(
      workId: 502,
      lyricKey: key,
      trackTitle: '02 原始数据曲目',
      format: AsrExportFormat.raw,
    );
    expect(rawExport, isNotNull);
    final decoded = jsonDecode(rawExport!.content) as Map<String, dynamic>;
    expect(decoded['transcripts'], isA<List>());

    // 从原始数据重新拆分（结果应与首次一致或至少非空）。
    final resplit = await state.resplitFromRaw(502, key);
    expect(resplit, isNotNull);
    expect(resplit!.cues, isNotEmpty);
    final ok = await state.saveEditedLyrics(
      workId: 502,
      workTitle: '管理测试作品',
      trackTitle: '02 原始数据曲目',
      document: resplit,
    );
    expect(ok, isTrue);
    final entries = await state.refreshSubtitleEntries();
    final entry = entries.singleWhere((item) => item.workId == 502);
    expect(entry.hasRaw, isTrue);
    expect(entry.edited, isTrue);
  });

  test('编辑保存：更新行数/文本与 edited 标记，原始数据保留', () async {
    final raw = _rawJson();
    final document = state.buildDocumentFromRaw(raw, trackTitle: '03 编辑曲目');
    await state.importLyrics(
      workId: 503,
      workTitle: '管理测试作品',
      trackTitle: '03 编辑曲目',
      document: document,
      importedFrom: '文件 raw.json',
      rawJson: raw,
    );
    final key = LyricKey.normalize('03 编辑曲目');
    final edited = SubtitleDocument(
      cues: <SubtitleCue>[
        SubtitleCue(
          start: Duration.zero,
          end: const Duration(seconds: 2),
          text: '手动修改第一行',
        ),
        SubtitleCue(
          start: const Duration(seconds: 3),
          end: const Duration(seconds: 5),
          text: '手动修改第二行',
        ),
      ],
      format: SubtitleFormat.lrc,
    );
    expect(
      await state.saveEditedLyrics(
        workId: 503,
        workTitle: '管理测试作品',
        trackTitle: '03 编辑曲目',
        document: edited,
      ),
      isTrue,
    );
    final loaded = await state.loadSubtitleDocument(503, key);
    expect(loaded?.cues.length, 2);
    expect(loaded?.cues.first.text, '手动修改第一行');
    final entries = await state.refreshSubtitleEntries();
    final entry = entries.singleWhere((item) => item.workId == 503);
    expect(entry.edited, isTrue);
    expect(entry.sentenceCount, 2);
    expect(entry.hasRaw, isTrue);
  });

  test('重新拆分当前字幕：长行拆成多行且文本保留', () async {
    final longText = 'あいうえおかきくけこさしすせそたちつてとなにぬねの';
    await state.importLyrics(
      workId: 504,
      workTitle: '管理测试作品',
      trackTitle: '04 拆分曲目',
      document: _document(<String>[longText], seconds: 12),
    );
    final key = LyricKey.normalize('04 拆分曲目');
    final split = await state.resplitCurrent(
      504,
      key,
      options: const AsrSplitOptions(maxLineUnits: 20),
    );
    expect(split, isNotNull);
    expect(split!.cues.length, greaterThan(1));
    expect(split.cues.map((cue) => cue.text).join(), longText);
  });

  test('生效音频范围：默认全部同名音频生效，可手动限制', () async {
    await state.importLyrics(
      workId: 505,
      workTitle: '管理测试作品',
      trackTitle: '05 范围曲目',
      document: _document(<String>['范围歌词']),
      sourceTrackKey: '505/1',
    );
    final key = LyricKey.normalize('05 范围曲目');
    // 默认全部同名音频共享（同主文件名不同后缀共用元数据）。
    expect(await state.loadCachedAsr(505, key, trackKey: '505/1'), isNotNull);
    expect(await state.loadCachedAsr(505, key, trackKey: '505/2'), isNotNull);

    expect(
      await state.updateScope(
        workId: 505,
        lyricKey: key,
        includedTrackKeys: const <String>['505/2'],
      ),
      isTrue,
    );
    expect(await state.loadCachedAsr(505, key, trackKey: '505/1'), isNull);
    expect(await state.loadCachedAsr(505, key, trackKey: '505/2'), isNotNull);
    // 全部生效 = 空列表。
    await state.updateScope(
      workId: 505,
      lyricKey: key,
      includedTrackKeys: const <String>[],
    );
    expect(await state.loadCachedAsr(505, key, trackKey: '505/1'), isNotNull);
  });

  test('同作品导入候选排除自身，删除字幕清理文件与记录', () async {
    await state.importLyrics(
      workId: 506,
      workTitle: '管理测试作品',
      trackTitle: '06 候选 A',
      document: _document(<String>['A 歌词']),
    );
    await state.importLyrics(
      workId: 506,
      workTitle: '管理测试作品',
      trackTitle: '06 候选 B',
      document: _document(<String>['B 歌词', '第二句']),
    );
    final candidates = await state.importCandidates(
      506,
      excludeKey: LyricKey.normalize('06 候选 B'),
    );
    expect(candidates.map((item) => item.lyricKey), contains('06 候选 a'));
    final document = await state.loadImportCandidate(506, '06 候选 a');
    expect(document?.cues.single.text, 'A 歌词');

    await state.deleteAsr(506, LyricKey.normalize('06 候选 A'));
    final entries = await state.refreshSubtitleEntries();
    expect(
      entries
          .where((item) => item.workId == 506)
          .map((item) => item.trackTitle),
      isNot(contains('06 候选 A')),
    );
    expect(
      await state.loadSubtitleDocument(506, LyricKey.normalize('06 候选 A')),
      isNull,
    );
  });

  test('重启迁移：旧 hash key 任务与缓存迁移到主文件名 key', () async {
    // 先结束当前 state，写入一条旧版任务记录与旧命名缓存文件。
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    const workId = 507;
    const legacyKey = '507/9';
    const legacyTitle = '07 旧版迁移曲目';
    final dir = Directory(
      '${AppPaths.lyrics.path}${Platform.pathSeparator}$workId',
    );
    await dir.create(recursive: true);
    final sep = Platform.pathSeparator;
    final legacyBase = LyricCache.legacyAsrBaseNameFor(workId, legacyKey);
    final oldLrc = File('${dir.path}$sep$legacyBase.asr.lrc');
    await oldLrc.writeAsString('[00:01.00]旧版歌词\n');
    await File(
      '${dir.path}$sep$legacyBase.asr.ja.srt',
    ).writeAsString('1\n00:00:01,000 --> 00:00:02,000\n旧版歌词\n');
    await File('${dir.path}$sep$legacyBase.asr.meta.json').writeAsString(
      '{"version":1,"source":{"code":"ja","label":"日语"},'
      '"translations":[]}',
    );

    final stored = AsrJob(
      workId: workId,
      workTitle: '迁移作品',
      trackKey: legacyKey,
      trackTitle: legacyTitle,
      model: 'qwen-audio-3.1-asr-flash-filetrans',
      audioDurationMs: 60000,
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      status: AsrJobStatus.done,
      progress: 1,
      sentenceCount: 1,
      saved: true,
      lrcPath: oldLrc.path,
      sourceLanguageCode: 'ja',
      sourceLanguageLabel: '日语',
    );
    final restoredStore = AsrTaskStore(
      store: LocalJsonStore('asr_manage_test'),
    );
    await restoredStore.save(<AsrJob>[stored]);
    await restoredStore.flush();

    // 重新创建 AsrState，模拟应用重启。
    final restarted = AsrState(
      services,
      taskStore: AsrTaskStore(store: LocalJsonStore('asr_manage_test')),
    );
    await restarted.initialize();
    try {
      final key = LyricKey.normalize(legacyTitle);
      final job = restarted.jobFor(key);
      expect(job, isNotNull);
      expect(job!.trackKey, key);
      expect(job.document, isNotNull);
      expect(job.document!.cues.single.text, '旧版歌词');
      expect(job.lrcPath, contains(LyricCache.asrBaseNameFor(workId, key)));
      expect(await oldLrc.exists(), isFalse);
      expect(await restarted.loadCachedAsr(workId, key), isNotNull);
      final meta = await services.lyricCache.readAsrMeta(workId, key);
      expect(meta?.sourceCode, 'ja');
      // 迁移后的任务继续出现在已完成列表。
      final entries = await restarted.refreshSubtitleEntries();
      expect(entries.map((item) => item.trackTitle), contains(legacyTitle));
    } finally {
      await restarted.flushPersistence();
      restarted.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // 让 tearDown 的 state 操作安全：重建一个空 state。
      await createState();
    }
  });

  test('点号主文件名：foo.bar.mp3 的歌词按 foo.bar 保存与读取', () async {
    const workId = 508;
    final job = await state.importLyrics(
      workId: workId,
      workTitle: '点号作品',
      trackTitle: 'foo.bar.mp3',
      document: _document(<String>['点号主文件名歌词']),
      importedFrom: '本地文件 foo.bar.lrc',
      modelName: '导入文件',
    );
    expect(job, isNotNull);
    expect(job!.trackKey, 'foo.bar');
    // 播放页按展示名（已去扩展名）计算 key，必须命中同一份歌词。
    final key = LyricKey.normalize('foo.bar');
    expect(key, 'foo.bar');
    expect(state.jobFor(key), isNotNull);
    final document = await state.loadCachedAsr(workId, key);
    expect(document, isNotNull);
    expect(document!.cues.single.text, '点号主文件名歌词');
    expect(LyricCache.asrBaseNameFor(workId, key), '$workId-foo.bar');
    expect(LyricCache.asrBaseNameFor(workId, key), isNot('$workId-foo'));
  });

  test('重启迁移：旧版截断 key（foo → foo.bar）迁移并同步任务', () async {
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    const workId = 509;
    const title = 'foo.bar.mp3';
    final dir = Directory(
      '${AppPaths.lyrics.path}${Platform.pathSeparator}$workId',
    );
    await dir.create(recursive: true);
    final sep = Platform.pathSeparator;
    // 旧版 normalize 会把 foo.bar 再截成 foo。
    final oldLrc = File('${dir.path}$sep$workId-foo.asr.lrc');
    await oldLrc.writeAsString('[00:01.00]点号迁移歌词\n');
    await File('${dir.path}$sep$workId-foo.asr.meta.json').writeAsString(
      '{"version":2,"source":{"code":"ja","label":"日语"},'
      '"trackTitle":"$title","translations":[]}',
    );

    final stored = AsrJob(
      workId: workId,
      workTitle: '点号迁移作品',
      trackKey: 'foo',
      trackTitle: title,
      model: '导入文件',
      audioDurationMs: 60000,
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      status: AsrJobStatus.done,
      progress: 1,
      sentenceCount: 1,
      saved: true,
      lrcPath: oldLrc.path,
      sourceLanguageCode: 'ja',
      sourceLanguageLabel: '日语',
    );
    final restoredStore = AsrTaskStore(
      store: LocalJsonStore('asr_manage_test'),
    );
    await restoredStore.save(<AsrJob>[stored]);
    await restoredStore.flush();

    final restarted = AsrState(
      services,
      taskStore: AsrTaskStore(store: LocalJsonStore('asr_manage_test')),
    );
    await restarted.initialize();
    try {
      const key = 'foo.bar';
      final job = restarted.jobFor(key);
      expect(job, isNotNull);
      expect(job!.trackKey, key);
      expect(await oldLrc.exists(), isFalse);
      final newLrc = await services.lyricCache.fileForAsr(workId, key);
      expect(await newLrc.exists(), isTrue);
      expect(newLrc.path, contains('$workId-foo.bar.asr.lrc'));
      expect(await restarted.loadCachedAsr(workId, key), isNotNull);
      // 播放页按展示名计算的 key 同样能读到。
      expect(
        await restarted.loadCachedAsr(workId, LyricKey.normalize('foo.bar')),
        isNotNull,
      );
    } finally {
      await restarted.flushPersistence();
      restarted.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await createState();
    }
  });

  test('重启迁移：无任务记录的旧 key 按 meta.trackTitle 迁移', () async {
    await state.flushPersistence();
    state.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    const workId = 510;
    final dir = Directory(
      '${AppPaths.lyrics.path}${Platform.pathSeparator}$workId',
    );
    await dir.create(recursive: true);
    final sep = Platform.pathSeparator;
    final oldLrc = File('${dir.path}$sep$workId-foo.asr.lrc');
    await oldLrc.writeAsString('[00:02.00]无任务迁移歌词\n');
    await File('${dir.path}$sep$workId-foo.asr.meta.json').writeAsString(
      '{"version":2,"source":{"code":"ja","label":"日语"},'
      '"trackTitle":"foo.bar.mp3","translations":[]}',
    );

    final restarted = AsrState(
      services,
      taskStore: AsrTaskStore(store: LocalJsonStore('asr_manage_test')),
    );
    await restarted.initialize();
    try {
      const key = 'foo.bar';
      final newLrc = await services.lyricCache.fileForAsr(workId, key);
      expect(await newLrc.exists(), isTrue);
      expect(await oldLrc.exists(), isFalse);
      final document = await restarted.loadCachedAsr(workId, key);
      expect(document, isNotNull);
      expect(document!.cues.single.text, '无任务迁移歌词');
    } finally {
      await restarted.flushPersistence();
      restarted.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await createState();
    }
  });
}
