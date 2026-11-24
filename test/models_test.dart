import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/data/models/auth.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/download.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';

import 'helpers/fixtures.dart';

String _makeJwt(Map<String, dynamic> payload) {
  String enc(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${enc({'alg': 'HS256', 'typ': 'JWT'})}.${enc(payload)}.signature';
}

WorkPage _page(int page, int pageSize, int total, List<Work> works) => WorkPage(
  works: works,
  pagination: Pagination(
    currentPage: page,
    pageSize: pageSize,
    totalCount: total,
  ),
);

void main() {
  group('Work.fromJson / toJson', () {
    test('解析真实详情（docs/probe_work2.json）', () {
      final json = Fixtures.work2Json();
      final work = Work.fromJson(json);
      expect(work.id, 1699648);
      expect(work.title, contains('魔性'));
      expect(work.nsfw, isTrue);
      expect(work.release, '2026-10-02');
      expect(work.dlCount, 1462);
      expect(work.price, 1232);
      expect(work.reviewCount, 2);
      expect(work.rateCount, 75);
      expect(work.rateAverage2dp, 4.81);
      expect(work.rating, 4.81);
      expect(work.hasSubtitle, isFalse);
      expect(work.durationSeconds, 8791);
      expect(work.workNo, 'RJ01699648');
      expect(work.circleId, 42470);
      expect(work.displayCircle, '悪女名鑑(常世常闇所々)');
      expect(work.circle?.id, 42470);
      expect(work.circle?.name, '悪女名鑑(常世常闇所々)');
      expect(work.circle?.sourceId, 'RG42470');
      expect(work.vaNames, '陽向葵ゅか');
      expect(work.vas.single.id, '71b7f585-7117-55a8-b9c2-736852a83a73');
      expect(work.tagNames('zh-cn'), contains('无逆转'));
      expect(work.tagNames('ja-jp'), contains('逆転無し'));
      expect(work.tags.length, 10);
      expect(work.hasChineseEdition, isTrue);
      expect(work.languageEditions.length, 3);
      expect(work.languageEditions.first.label, '日本語');
      expect(work.languageEditions.first.workno, 'RJ01699648');
      expect(work.languageEditions.first.isChinese, isFalse);
      expect(work.languageEditions[1].isChinese, isTrue);
      expect(work.releaseDate, '2026-10-02');
      expect(work.durationLabel, '2 小时 26 分钟');
      expect(work.coverUrl, json['mainCoverUrl']);
      expect(work.ageCategoryString, 'adult');
      expect(work.sourceType, 'DLSITE');
      expect(work.sourceId, 'RJ01699648');
    });

    test('解析另一条真实详情（docs/probe_work.json）', () {
      final work = Work.fromJson(Fixtures.workJson());
      expect(work.id, 1707990);
      expect(work.nsfw, isTrue);
      expect(work.hasSubtitle, isTrue);
      expect(work.workNo, 'RJ01707990');
      expect(work.dlCount, 45);
      expect(work.price, 1870);
      expect(work.vas.length, 2);
      expect(work.tags, isNotEmpty);
      expect(work.circleName, '无糖可乐');
      expect(work.release, '2026-10-01');
      expect(work.durationLabel, isNotEmpty);
    });

    test('toJson → fromJson 往返保持关键字段', () {
      final original = Work.fromJson(Fixtures.work2Json());
      final restored = Work.fromJson(original.toJson());
      expect(restored.id, original.id);
      expect(restored.title, original.title);
      expect(restored.nsfw, original.nsfw);
      expect(restored.release, original.release);
      expect(restored.dlCount, original.dlCount);
      expect(restored.price, original.price);
      expect(restored.reviewCount, original.reviewCount);
      expect(restored.rateCount, original.rateCount);
      expect(restored.rateAverage2dp, original.rateAverage2dp);
      expect(restored.hasSubtitle, original.hasSubtitle);
      expect(restored.durationSeconds, original.durationSeconds);
      expect(restored.sourceId, original.sourceId);
      expect(restored.workNo, original.workNo);
      expect(restored.displayCircle, original.displayCircle);
      expect(restored.vas.length, original.vas.length);
      expect(restored.tags.length, original.tags.length);
      expect(
        restored.languageEditions.length,
        original.languageEditions.length,
      );
      expect(restored.thumbnailCoverUrl, original.thumbnailCoverUrl);
      expect(restored.samCoverUrl, original.samCoverUrl);
      expect(restored.mainCoverUrl, original.mainCoverUrl);
      expect(restored.ageCategoryString, original.ageCategoryString);
      expect(restored.durationLabel, original.durationLabel);
    });

    test('缺省字段与派生属性', () {
      const work = Work(id: 1707990, title: '无编号作品');
      expect(work.workNo, 'RJ01707990');
      expect(work.coverUrl, isNull);
      expect(work.displayCircle, '');
      expect(work.releaseDate, '');
      expect(work.durationLabel, '');
      expect(work.vaNames, '');
      expect(work.tagNames('zh-cn'), isEmpty);
      expect(work.hasChineseEdition, isFalse);
      expect(work.rating, 0);
    });

    test('durationLabel 分档', () {
      expect(
        const Work(id: 1, title: 'x', durationSeconds: 30).durationLabel,
        '30 秒',
      );
      expect(
        const Work(id: 1, title: 'x', durationSeconds: 90).durationLabel,
        '1 分钟',
      );
      expect(
        const Work(id: 1, title: 'x', durationSeconds: 3660).durationLabel,
        '1 小时 1 分钟',
      );
    });

    test('copyWith', () {
      final work = Work.fromJson(Fixtures.work2Json());
      final copy = work.copyWith(
        title: '新标题',
        nsfw: false,
        tags: const [Tag(id: 1, name: '标签')],
        durationSeconds: 600,
      );
      expect(copy.title, '新标题');
      expect(copy.nsfw, isFalse);
      expect(copy.tags.single.name, '标签');
      expect(copy.durationSeconds, 600);
      expect(copy.id, work.id);
      expect(copy.dlCount, work.dlCount);
      expect(copy.languageEditions.length, work.languageEditions.length);
    });
  });

  group('Tag / Circle / LanguageEdition', () {
    test('Tag.localizedName 多语言与回退', () {
      const tag = Tag(
        id: 48,
        name: 'fallback',
        i18n: {
          'zh-cn': {'name': '简中名'},
          'zh-tw': {'name': '繁中名'},
          'ja-jp': {'name': '日本語名'},
          'en-us': {'name': 'English'},
        },
      );
      expect(tag.localizedName('zh-CN'), '简中名');
      expect(tag.localizedName('zh-Hant'), '繁中名');
      expect(tag.localizedName('zh-TW'), '繁中名');
      expect(tag.localizedName('ja'), '日本語名');
      expect(tag.localizedName('en-US'), 'English');
      expect(tag.localizedName('ko-KR'), '简中名', reason: '回退到第一个可用语言');
      const empty = Tag(id: 1, name: '原名');
      expect(empty.localizedName('zh-cn'), '原名');
    });

    test('Tag.fromJson 解析真实标签', () {
      final work = Work.fromJson(Fixtures.workJson());
      final tag = work.tags.first;
      expect(tag.id, 48);
      expect(tag.name, '被寝取/NTR');
      expect(tag.localizedName('zh-cn'), '被NTR(苦主视角)');
      expect(tag.upvote, isNotNull);
      final roundTrip = Tag.fromJson(tag.toJson());
      expect(roundTrip.id, tag.id);
      expect(roundTrip.localizedName('ja-jp'), tag.localizedName('ja-jp'));
    });

    test('Circle.fromJson', () {
      final circle = Circle.fromJson(
        Fixtures.work2Json()['circle'] as Map<String, dynamic>,
      );
      expect(circle.id, 42470);
      expect(circle.name, '悪女名鑑(常世常闇所々)');
      expect(circle.sourceId, 'RG42470');
    });

    test('LanguageEdition 往返与 isChinese', () {
      final edition = LanguageEdition.fromJson(const {
        'lang': 'CHI_HANS',
        'label': '簡体中文',
        'workno': 'RJ01735045',
        'edition_id': 56313,
        'display_order': 5,
      });
      expect(edition.isChinese, isTrue);
      expect(edition.editionId, 56313);
      expect(edition.displayOrder, 5);
      final restored = LanguageEdition.fromJson(edition.toJson());
      expect(restored.lang, edition.lang);
      expect(restored.workno, edition.workno);
      expect(
        const LanguageEdition(
          lang: 'JPN',
          label: '日本語',
          workno: 'RJ1',
        ).isChinese,
        isFalse,
      );
    });
  });

  group('Pagination / WorkPage', () {
    test('hasMore / totalPages', () {
      const first = Pagination(currentPage: 1, pageSize: 24, totalCount: 100);
      expect(first.hasMore, isTrue);
      expect(first.totalPages, 5);
      const last = Pagination(currentPage: 5, pageSize: 20, totalCount: 100);
      expect(last.hasMore, isFalse);
      expect(last.totalPages, 5);
      expect(
        const Pagination(
          currentPage: 1,
          pageSize: 0,
          totalCount: 100,
        ).totalPages,
        0,
      );
      expect(Pagination.empty.hasMore, isFalse);
    });

    test('fromJson 缺省', () {
      final p = Pagination.fromJson(null);
      expect(p.currentPage, 1);
      expect(p.pageSize, 0);
      expect(p.totalCount, 0);
      expect(Pagination.fromJson({'currentPage': 2}).currentPage, 2);
    });

    test('WorkPage.fromJson 解析真实列表响应', () {
      final page = WorkPage.fromJson(Fixtures.worksListJson());
      expect(page.works.length, 1);
      expect(page.works.single.id, 1707990);
      expect(page.works.single.hasSubtitle, isTrue);
      expect(page.pagination.currentPage, 1);
      expect(page.pagination.pageSize, 1);
      expect(page.pagination.totalCount, 62976);
      expect(page.pagination.hasMore, isTrue);
      expect(WorkPage.fromJson({}).works, isEmpty);
      expect(WorkPage.empty.works, isEmpty);
    });
  });

  group('TrackNode.fromJson', () {
    late List<TrackNode> nodes;

    setUp(() {
      nodes = Fixtures.tracksJson()
          .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    });

    test('树结构与节点类型', () {
      expect(nodes.length, 2);
      expect(nodes.first.isFolder, isTrue);
      expect(nodes.first.title, '复仇式绿奴play');
      final flat = nodes.first.flatten();
      expect(flat.length, greaterThan(20));
      final audios = nodes.expand((n) => n.audioTracks()).toList();
      final texts = nodes.expand((n) => n.textTracks()).toList();
      final images = nodes.expand((n) => n.images()).toList();
      expect(audios.length, 28);
      expect(texts.length, 56);
      expect(images.length, 6);
      expect(texts.where((t) => t.isSubtitleFile).length, 28);
      expect(texts.where((t) => t.isScriptFile).length, 28);
      expect(audios.every((a) => a.isAudio), isTrue);
      expect(images.every((i) => i.isImage), isTrue);
      expect(flat.first, nodes.first);
    });

    test('音频节点字段与派生属性', () {
      final audio = nodes.expand((n) => n.audioTracks()).first;
      expect(audio.title, '视频1 第一次做爱.mp3');
      expect(audio.hash, '1707990/1965687');
      expect(audio.workId, 1707990);
      expect(audio.workNo, 'RJ01707990');
      expect(audio.workTitle, contains('复仇式绿奴play'));
      expect(audio.durationSeconds, 413.472);
      expect(audio.sizeBytes, 16539840);
      expect(audio.extension, 'mp3');
      expect(audio.displayTitle, '视频1 第一次做爱');
      expect(audio.key, '1707990/1965687');
      expect(audio.playableUrl, contains('/media/stream/'));
      expect(
        audio.lowQualityUrl,
        audio.playableUrl,
        reason: 'streamLowQualityUrl 为空时回退原始地址',
      );
    });

    test('toJson → fromJson 往返', () {
      final audio = nodes.expand((n) => n.audioTracks()).first;
      final restored = TrackNode.fromJson(audio.toJson());
      expect(restored.type, audio.type);
      expect(restored.hash, audio.hash);
      expect(restored.title, audio.title);
      expect(restored.workId, audio.workId);
      expect(restored.workNo, audio.workNo);
      expect(restored.durationSeconds, audio.durationSeconds);
      expect(restored.sizeBytes, audio.sizeBytes);
      expect(restored.mediaStreamUrl, audio.mediaStreamUrl);
      expect(restored.children, isEmpty);
      final folder = TrackNode.fromJson(nodes.first.toJson());
      expect(folder.children.length, nodes.first.children.length);
      expect(folder.isFolder, isTrue);
    });

    test('缺省 hash 的 key 与字幕类型判断', () {
      const node = TrackNode(type: 'audio', title: 'track.mp3', workId: 12);
      expect(node.key, '12/track.mp3');
      const vtt = TrackNode(type: 'text', title: 'track.mp3.vtt');
      expect(vtt.isSubtitleFile, isTrue);
      expect(vtt.isScriptFile, isFalse);
      const lrc = TrackNode(type: 'text', title: 'A.LRC');
      expect(lrc.isSubtitleFile, isTrue);
      const srt = TrackNode(type: 'text', title: 'a.srt');
      expect(srt.isSubtitleFile, isTrue);
      const txt = TrackNode(type: 'text', title: '台本.txt');
      expect(txt.isSubtitleFile, isFalse);
      expect(txt.isScriptFile, isTrue);
      const noExt = TrackNode(type: 'text', title: '台本');
      expect(noExt.extension, '');
      expect(noExt.displayTitle, '台本');
    });
  });

  group('TrackTreeParser', () {
    late Work work;
    late List<TrackNode> nodes;

    setUp(() {
      work = Work.fromJson(Fixtures.workJson());
      nodes = Fixtures.tracksJson()
          .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    });

    test('解析真实文件树：每个音频都配对字幕并按目录分组', () {
      final tracks = TrackTreeParser.parse(work, nodes);
      expect(tracks.length, 28);
      expect(tracks.every((t) => t.hasSubtitle), isTrue);
      expect(tracks.first.title, 'Track1 青梅竹马与女友');
      expect(tracks.first.rawTitle, 'Track1 青梅竹马与女友.mp3');
      expect(tracks.first.groupPath, ['复仇式绿奴play', 'mp3']);
      expect(tracks.first.groupLabel, '复仇式绿奴play / mp3');
      expect(
        tracks.first.subtitleUrl,
        startsWith('https://api.asmr.one/api/media/stream/1707990/'),
      );
      expect(tracks.first.url, contains('raw.kiko-play-niptan.one'));
      expect(tracks.first.durationSeconds, 571.92);
      expect(
        tracks.first.duration,
        const Duration(seconds: 571, milliseconds: 920),
      );
      expect(tracks.first.work, same(work));
      for (var i = 0; i < tracks.length; i++) {
        expect(tracks[i].index, i);
      }
      expect(tracks.map((t) => t.key).toSet().length, tracks.length);
      // 自然排序后 mp3 / wav 同编号曲目相邻，均配对各自格式的字幕。
      expect(tracks.first.rawTitle.endsWith('.mp3'), isTrue);
      expect(tracks[1].rawTitle, 'Track1 青梅竹马与女友.wav');
      expect(tracks[1].groupPath, ['复仇式绿奴play', 'wav']);
      expect(tracks.where((t) => t.rawTitle.endsWith('.wav')).length, 14);
    });

    test('精确词干优先 + 全局评分兜底（_zh 后缀 / .mp3.vtt）', () {
      final tracks = TrackTreeParser.parse(work, const [
        TrackNode(type: 'audio', title: '01.mp3', durationSeconds: 100),
        TrackNode(type: 'text', title: '01.vtt', durationSeconds: 100),
        TrackNode(type: 'audio', title: '02.mp3', durationSeconds: 200),
        TrackNode(type: 'text', title: '02_zh.vtt', durationSeconds: 200),
        TrackNode(type: 'audio', title: '03.mp3', durationSeconds: 300),
        TrackNode(type: 'text', title: '03.mp3.vtt', durationSeconds: 300),
        TrackNode(type: 'audio', title: '04.mp3', durationSeconds: 400),
        TrackNode(type: 'text', title: 'other.vtt', durationSeconds: 900),
      ]);
      expect(tracks.length, 4);
      expect(tracks[0].subtitle?.title, '01.vtt');
      expect(
        tracks[1].subtitle?.title,
        '02_zh.vtt',
        reason: '标题不完全一致时按标题+时长相似度匹配',
      );
      expect(tracks[2].subtitle?.title, '03.mp3.vtt');
      expect(tracks[3].hasSubtitle, isFalse, reason: '相似度不足不强行配对');
    });

    test('时长相似度可跨文件名匹配；.txt 台本不参与字幕配对', () {
      final tracks = TrackTreeParser.parse(work, const [
        TrackNode(type: 'audio', title: 'A 第一段.mp3', durationSeconds: 100),
        TrackNode(type: 'text', title: 'b.vtt', durationSeconds: 100),
        TrackNode(type: 'audio', title: 'B 第二段.mp3', durationSeconds: 200),
        TrackNode(type: 'text', title: '台本.txt'),
      ]);
      expect(tracks.length, 2);
      expect(tracks[0].subtitle?.title, 'b.vtt');
      expect(tracks[1].hasSubtitle, isFalse);
    });

    test('字幕一对一配对，不重复使用', () {
      final tracks = TrackTreeParser.parse(work, const [
        TrackNode(type: 'audio', title: '01.mp3', durationSeconds: 10),
        TrackNode(type: 'audio', title: '01.wav', durationSeconds: 10),
        TrackNode(type: 'text', title: '01.vtt', durationSeconds: 10),
      ]);
      expect(tracks.length, 2);
      expect(tracks.where((t) => t.hasSubtitle).length, 1);
      expect(tracks[0].subtitle?.title, '01.vtt');
      expect(tracks[1].hasSubtitle, isFalse);
    });

    test('自然排序：Track2 在 Track10 之前', () {
      final tracks = TrackTreeParser.parse(work, const [
        TrackNode(type: 'audio', title: 'Track10.mp3'),
        TrackNode(type: 'audio', title: 'Track2.mp3'),
        TrackNode(type: 'audio', title: 'Track1.mp3'),
      ]);
      expect(tracks.map((t) => t.rawTitle).toList(), [
        'Track1.mp3',
        'Track2.mp3',
        'Track10.mp3',
      ]);
      expect(tracks.map((t) => t.index), [0, 1, 2]);
    });

    test('dedupeVersions：默认保留压缩版，preferLossless 保留无损版', () {
      final tracks = TrackTreeParser.parse(work, const [
        TrackNode(type: 'audio', title: 'Track1 A.mp3', durationSeconds: 100),
        TrackNode(
          type: 'text',
          title: 'Track1 A.mp3.vtt',
          durationSeconds: 100,
        ),
        TrackNode(type: 'audio', title: 'Track1 A.wav', durationSeconds: 100),
        TrackNode(
          type: 'text',
          title: 'Track1 A.wav.vtt',
          durationSeconds: 100,
        ),
        TrackNode(type: 'audio', title: 'Track2 B.mp3', durationSeconds: 200),
        TrackNode(type: 'audio', title: 'Track2 B.wav', durationSeconds: 200),
      ]);
      expect(tracks.length, 4);
      final deduped = TrackTreeParser.dedupeVersions(tracks);
      expect(deduped.length, 2);
      expect(deduped.map((t) => t.rawTitle).toList(), [
        'Track1 A.mp3',
        'Track2 B.mp3',
      ]);
      expect(deduped.every((t) => t.rawTitle.endsWith('.mp3')), isTrue);
      expect(deduped.map((t) => t.index).toList(), [0, 1]);
      expect(deduped.first.hasSubtitle, isTrue);
      final lossless = TrackTreeParser.dedupeVersions(
        tracks,
        preferLossless: true,
      );
      expect(lossless.length, 2);
      expect(lossless.every((t) => t.rawTitle.endsWith('.wav')), isTrue);
      expect(lossless.first.index, 0);
      // 无重复版本时原样返回。
      expect(
        identical(TrackTreeParser.dedupeVersions(deduped), deduped),
        isTrue,
      );
      expect(TrackTreeParser.dedupeVersions(const []), isEmpty);
    });

    test('文件夹递归与空树', () {
      final tracks = TrackTreeParser.parse(work, const [
        TrackNode(
          type: 'folder',
          title: 'A',
          children: [TrackNode(type: 'audio', title: 'a1.mp3')],
        ),
        TrackNode(
          type: 'folder',
          title: 'B',
          children: [
            TrackNode(
              type: 'folder',
              title: 'C',
              children: [TrackNode(type: 'audio', title: 'c1.mp3')],
            ),
          ],
        ),
      ]);
      expect(tracks.length, 2);
      expect(tracks[0].groupLabel, 'A');
      expect(tracks[1].groupLabel, 'B / C');
      expect(TrackTreeParser.parse(work, const []), isEmpty);
      expect(
        TrackTreeParser.parse(work, const [
          TrackNode(type: 'image', title: 'x.jpg'),
        ]),
        isEmpty,
      );
    });
  });

  group('PlaybackTrack', () {
    test('fromJson / toJson 往返', () {
      const track = PlaybackTrack(
        workId: 1,
        workTitle: '作品',
        workNo: 'RJ00000001',
        trackKey: '1/2',
        trackTitle: '曲目',
        url: 'https://cdn.test/a.mp3',
        lowQualityUrl: 'https://cdn.test/a.m4a',
        subtitleUrl: 'https://cdn.test/a.vtt',
        coverUrl: 'https://cdn.test/c.jpg',
        localPath: '/tmp/a.mp3',
        duration: Duration(seconds: 90),
        index: 2,
        trackCount: 5,
        groupPath: 'mp3',
        quality: 'low',
      );
      final json = track.toJson();
      final restored = PlaybackTrack.fromJson(json);
      expect(restored.workId, 1);
      expect(restored.workTitle, '作品');
      expect(restored.workNo, 'RJ00000001');
      expect(restored.trackKey, '1/2');
      expect(restored.trackTitle, '曲目');
      expect(restored.url, track.url);
      expect(restored.lowQualityUrl, track.lowQualityUrl);
      expect(restored.subtitleUrl, track.subtitleUrl);
      expect(restored.coverUrl, track.coverUrl);
      expect(restored.localPath, track.localPath);
      expect(restored.duration, track.duration);
      expect(restored.index, 2);
      expect(restored.trackCount, 5);
      expect(restored.groupPath, 'mp3');
      expect(restored.quality, 'low');
      expect(json['durationMs'], 90000);
    });

    test('缺省值与派生属性', () {
      final track = PlaybackTrack.fromJson(const {});
      expect(track.workId, 0);
      expect(track.duration, Duration.zero);
      expect(track.quality, 'high');
      expect(track.effectiveDuration, const Duration(minutes: 10));
      expect(track.displayTitle, '');
      expect(track.subtitle, '');
      final withGroup = PlaybackTrack.fromJson(const {
        'workTitle': '作品',
        'trackTitle': '曲',
        'groupPath': 'wav',
        'durationMs': 120000,
        'quality': 'high',
      });
      expect(withGroup.displayTitle, '曲');
      expect(withGroup.subtitle, '作品 · wav');
      expect(withGroup.effectiveDuration, const Duration(minutes: 2));
    });

    test('copyWith 保留分组并覆盖字段', () {
      const track = PlaybackTrack(
        workId: 1,
        workTitle: '作品',
        workNo: 'RJ1',
        trackKey: 'k',
        trackTitle: 't',
        url: 'u',
        duration: Duration(seconds: 10),
        groupPath: 'mp3',
      );
      final copy = track.copyWith(
        url: 'u2',
        localPath: '/tmp/a',
        duration: const Duration(seconds: 20),
        quality: 'low',
        trackCount: 3,
      );
      expect(copy.url, 'u2');
      expect(copy.localPath, '/tmp/a');
      expect(copy.duration, const Duration(seconds: 20));
      expect(copy.quality, 'low');
      expect(copy.trackCount, 3);
      expect(copy.groupPath, 'mp3');
      expect(copy.workNo, 'RJ1');
    });

    test('buildPlaybackTrack 从 PlayableTrack 构建', () {
      final work = Work.fromJson(Fixtures.workJson());
      final nodes = Fixtures.tracksJson()
          .map((e) => TrackNode.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      final playables = TrackTreeParser.parse(work, nodes);
      final playable = playables.first;
      final track = buildPlaybackTrack(
        work: work,
        playableTrack: playable,
        resolvedUrl: 'https://cdn.test/resolved.mp3',
        localPath: '/tmp/x.mp3',
        quality: 'low',
        trackCount: playables.length,
      );
      expect(track.workId, work.id);
      expect(track.workTitle, work.title);
      expect(track.workNo, work.workNo);
      expect(track.trackKey, playable.key);
      expect(track.trackTitle, playable.title);
      expect(track.url, 'https://cdn.test/resolved.mp3');
      expect(track.localPath, '/tmp/x.mp3');
      expect(track.subtitleUrl, playable.subtitleUrl);
      expect(track.lowQualityUrl, playable.lowQualityUrl);
      expect(track.duration, playable.duration);
      expect(track.index, playable.index);
      expect(track.trackCount, playables.length);
      expect(track.groupPath, playable.groupLabel);
      expect(track.quality, 'low');
      expect(track.coverUrl, work.coverUrl);
      final defaulted = buildPlaybackTrack(work: work, playableTrack: playable);
      expect(defaulted.url, playable.url);
      expect(defaulted.quality, 'high');
      expect(defaulted.trackCount, 0);
    });
  });

  group('DownloadTask / DownloadedWork', () {
    test('DownloadTask 往返与进度', () {
      final created = DateTime.parse('2026-01-02T03:04:05');
      final task = DownloadTask(
        id: 'task-1',
        workId: 1,
        workTitle: '作品',
        workNo: 'RJ1',
        trackKey: 'k',
        trackTitle: '曲',
        url: 'https://cdn/a.mp3',
        localPath: '/tmp/a.mp3',
        kind: DownloadKind.audio,
        totalBytes: 1000,
        receivedBytes: 500,
        status: DownloadStatus.downloading,
        durationSeconds: 12.5,
        createdAt: created,
        speedBytesPerSecond: 1234,
      );
      expect(task.progress, closeTo(0.5, 0.0001));
      expect(task.isAudio, isTrue);
      final restored = DownloadTask.fromJson(task.toJson());
      expect(restored.id, 'task-1');
      expect(restored.workId, 1);
      expect(restored.workNo, 'RJ1');
      expect(restored.kind, DownloadKind.audio);
      expect(restored.totalBytes, 1000);
      expect(restored.receivedBytes, 500);
      expect(restored.status, DownloadStatus.downloading);
      expect(restored.durationSeconds, 12.5);
      expect(restored.createdAt, created);
      expect(restored.speedBytesPerSecond, 0, reason: '瞬时速度不持久化');

      final copy = task.copyWith(
        receivedBytes: 1000,
        status: DownloadStatus.completed,
      );
      expect(copy.progress, 1.0);
      expect(copy.status, DownloadStatus.completed);
      expect(copy.trackKey, task.trackKey);
      expect(copy.createdAt, created);
    });

    test('DownloadTask 进度边界与未知枚举回退', () {
      const empty = DownloadTask(
        id: 'x',
        workId: 1,
        workTitle: 'w',
        trackKey: 'k',
        trackTitle: 't',
        url: '',
        localPath: '',
      );
      expect(empty.progress, 0);
      final restored = DownloadTask.fromJson(const {
        'totalBytes': 10,
        'receivedBytes': 999,
        'kind': 'unknown-kind',
        'status': 'unknown-status',
      });
      expect(restored.progress, 1.0);
      expect(restored.kind, DownloadKind.audio);
      expect(restored.status, DownloadStatus.queued);
      expect(restored.error, isNull);
    });

    test('DownloadStatus 标签与状态判断', () {
      expect(DownloadStatus.queued.label, '排队中');
      expect(DownloadStatus.downloading.label, '下载中');
      expect(DownloadStatus.paused.label, '已暂停');
      expect(DownloadStatus.completed.label, '已完成');
      expect(DownloadStatus.failed.label, '失败');
      expect(DownloadStatus.canceled.label, '已取消');
      expect(DownloadStatus.queued.isActive, isTrue);
      expect(DownloadStatus.downloading.isActive, isTrue);
      expect(DownloadStatus.paused.isActive, isFalse);
      expect(DownloadStatus.paused.isFinished, isFalse);
      expect(DownloadStatus.completed.isFinished, isTrue);
      expect(DownloadStatus.failed.isFinished, isTrue);
      expect(DownloadStatus.canceled.isFinished, isTrue);
      expect(DownloadStatus.completed.isActive, isFalse);
    });

    test('DownloadedTrack / DownloadedWork 往返', () {
      final work = Work.fromJson(Fixtures.workJson());
      final track = DownloadedTrack(
        key: '1707990/1965671',
        title: 'Track1',
        localPath: '/tmp/1707990/1.mp3',
        sizeBytes: 1024,
        durationSeconds: 571.92,
        subtitlePath: '/tmp/1707990/1.vtt',
        subtitleUrl: 'https://api.asmr.one/api/media/stream/1707990/1965673',
        index: 0,
        groupPath: 'mp3',
      );
      expect(track.hasLocalFile, isTrue);
      expect(track.duration, const Duration(seconds: 571, milliseconds: 920));
      final restoredTrack = DownloadedTrack.fromJson(track.toJson());
      expect(restoredTrack.key, track.key);
      expect(restoredTrack.title, track.title);
      expect(restoredTrack.localPath, track.localPath);
      expect(restoredTrack.sizeBytes, 1024);
      expect(restoredTrack.durationSeconds, 571.92);
      expect(restoredTrack.subtitlePath, track.subtitlePath);
      expect(restoredTrack.subtitleUrl, track.subtitleUrl);
      expect(restoredTrack.index, 0);
      expect(restoredTrack.groupPath, 'mp3');
      expect(
        const DownloadedTrack(key: '', title: '', localPath: '').hasLocalFile,
        isFalse,
      );

      final downloadedAt = DateTime.parse('2026-02-03T04:05:06');
      final work2 = DownloadedWork(
        work: work,
        tracks: [track],
        downloadedAt: downloadedAt,
        totalBytes: 1024,
        pendingTrackKeys: const {'k'},
      );
      expect(work2.completedCount, 1);
      expect(work2.isEmpty, isFalse);
      final restoredWork = DownloadedWork.fromJson(work2.toJson());
      expect(restoredWork.work.id, work.id);
      expect(restoredWork.work.title, work.title);
      expect(restoredWork.tracks.length, 1);
      expect(restoredWork.tracks.single.key, track.key);
      expect(restoredWork.downloadedAt, downloadedAt);
      expect(restoredWork.totalBytes, 1024);
      final empty = DownloadedWork.fromJson(const {});
      expect(empty.work.id, 0);
      expect(empty.tracks, isEmpty);
      expect(empty.isEmpty, isTrue);
      expect(empty.completedCount, 0);
      final copy = work2.copyWith(totalBytes: 2048);
      expect(copy.totalBytes, 2048);
      expect(copy.tracks.length, 1);
      expect(copy.pendingTrackKeys, {'k'});
    });
  });

  group('CollectionState 数据模型', () {
    test('FavoriteEntry 往返', () {
      final work = Work.fromJson(Fixtures.workJson());
      final entry = FavoriteEntry(
        work: work,
        addedAt: DateTime.parse('2026-01-01T00:00:00'),
      );
      final restored = FavoriteEntry.fromJson(entry.toJson());
      expect(restored.work.id, work.id);
      expect(restored.work.title, work.title);
      expect(restored.addedAt, entry.addedAt);
      final empty = FavoriteEntry.fromJson(const {});
      expect(empty.work.id, 0);
    });

    test('LocalPlaylist 往返、缺省名与 copyWith', () {
      final work = Work.fromJson(Fixtures.workJson());
      final playlist = LocalPlaylist(
        id: 'pl_1',
        name: '我的歌单',
        works: [work],
        createdAt: DateTime.parse('2026-01-01T00:00:00'),
        updatedAt: DateTime.parse('2026-01-02T00:00:00'),
      );
      expect(playlist.length, 1);
      final restored = LocalPlaylist.fromJson(playlist.toJson());
      expect(restored.id, playlist.id);
      expect(restored.name, playlist.name);
      expect(restored.works.single.id, work.id);
      expect(restored.createdAt, playlist.createdAt);
      expect(restored.updatedAt, playlist.updatedAt);
      expect(LocalPlaylist.fromJson(const {}).name, '未命名歌单');
      final copy = playlist.copyWith(
        name: '改',
        description: '说明',
        works: const [],
      );
      expect(copy.name, '改');
      expect(copy.description, '说明');
      expect(copy.length, 0);
      expect(copy.id, playlist.id);
    });

    test('HistoryEntry 往返与进度', () {
      final work = Work.fromJson(Fixtures.workJson());
      final entry = HistoryEntry(
        work: work,
        trackKey: 'k',
        trackTitle: '曲',
        trackIndex: 1,
        trackCount: 3,
        positionMs: 60000,
        durationMs: 120000,
        updatedAt: DateTime.parse('2026-01-01T00:00:00'),
      );
      expect(entry.progressRatio, 0.5);
      expect(entry.isFinished, isFalse);
      final restored = HistoryEntry.fromJson(entry.toJson());
      expect(restored.work.id, work.id);
      expect(restored.trackKey, 'k');
      expect(restored.trackTitle, '曲');
      expect(restored.trackIndex, 1);
      expect(restored.trackCount, 3);
      expect(restored.positionMs, 60000);
      expect(restored.durationMs, 120000);
      expect(restored.updatedAt, entry.updatedAt);
      final finished = HistoryEntry.fromJson({
        ...entry.toJson(),
        'positionMs': 120000,
      });
      expect(finished.isFinished, isTrue);
      final zero = HistoryEntry.fromJson({'durationMs': 0, 'positionMs': 10});
      expect(zero.progressRatio, 0);
      expect(zero.isFinished, isFalse);
      expect(zero.trackKey, '');
    });

    test('SearchHistoryEntry 往返', () {
      final entry = SearchHistoryEntry(
        keyword: '复仇',
        createdAt: DateTime.parse('2026-01-01T00:00:00'),
        resultCount: 3,
      );
      final restored = SearchHistoryEntry.fromJson(entry.toJson());
      expect(restored.keyword, '复仇');
      expect(restored.createdAt, entry.createdAt);
      expect(restored.resultCount, 3);
      final bare = SearchHistoryEntry.fromJson(const {});
      expect(bare.keyword, '');
      expect(bare.resultCount, isNull);
    });
  });

  group('Auth 模型', () {
    test('AuthSession 解析 JWT 过期时间与用户', () {
      final exp =
          DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/
          1000;
      final token = _makeJwt({'exp': exp, 'name': 'alice'});
      final session = AuthSession.fromJson({
        'token': token,
        'user': {'name': 'alice', 'group': 'admin'},
      });
      expect(session.token, token);
      expect(session.user.name, 'alice');
      expect(session.user.isAdmin, isTrue);
      expect(session.user.loggedIn, isTrue);
      expect(session.expiresAt, isNotNull);
      expect(session.expiresAt!.toUtc().millisecondsSinceEpoch ~/ 1000, exp);
      expect(session.isExpired, isFalse);
      expect(session.loginAt, isNotNull);
    });

    test('过期 token 与无 JWT 的纯 token', () {
      final past =
          DateTime.now()
              .subtract(const Duration(hours: 1))
              .millisecondsSinceEpoch ~/
          1000;
      final expired = AuthSession.fromJson({
        'token': _makeJwt({'exp': past}),
      });
      expect(expired.isExpired, isTrue);
      final plain = AuthSession.fromJson({'token': 'plain-token'});
      expect(plain.expiresAt, isNull);
      expect(plain.isExpired, isFalse);
      expect(plain.user.name, '未登录');
      expect(plain.user.loggedIn, isFalse);
    });

    test('toJson / fromStored 往返与非法输入', () {
      final exp =
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
      final session = AuthSession.fromJson({
        'token': _makeJwt({'exp': exp}),
        'user': {'name': 'bob', 'group': 'user', 'email': 'b@x.test'},
      });
      final stored = jsonEncode(session.toJson());
      final restored = AuthSession.fromStored(stored);
      expect(restored, isNotNull);
      expect(restored!.token, session.token);
      expect(restored.user.name, 'bob');
      expect(restored.user.email, 'b@x.test');
      expect(restored.expiresAt, session.expiresAt);
      expect(AuthSession.fromStored(null), isNull);
      expect(AuthSession.fromStored(''), isNull);
      expect(AuthSession.fromStored('not-json'), isNull);
      expect(AuthSession.fromStored('{"token":""}'), isNull);
      expect(
        AuthSession.fromStored('{"token":"t","user":{"name":"c"}}'),
        isNotNull,
      );
      expect(AuthSession.fromStored('[]'), isNull);
    });

    test('AuthUser 派生属性', () {
      expect(const AuthUser(name: 'Guest').isGuest, isTrue);
      expect(const AuthUser(name: 'guest').isGuest, isTrue);
      expect(const AuthUser(name: 'alice').isGuest, isFalse);
      expect(AuthUser.anonymous.isGuest, isFalse);
      expect(AuthUser.anonymous.loggedIn, isFalse);
      expect(const AuthUser(name: 'a', group: 'owner').isAdmin, isTrue);
      expect(const AuthUser(name: 'a', group: 'admin').isAdmin, isTrue);
      expect(const AuthUser(name: 'a', group: 'user').isAdmin, isFalse);
      final user = AuthUser.fromJson(const {
        'name': 'x',
        'group': 'user',
        'email': 'e',
        'recommenderUuid': 'u1',
        'loggedIn': false,
      });
      expect(user.email, 'e');
      expect(user.recommenderUuid, 'u1');
      expect(user.loggedIn, isFalse);
      final restored = AuthUser.fromJson(user.toJson());
      expect(restored.name, user.name);
      expect(restored.email, user.email);
      expect(restored.loggedIn, user.loggedIn);
    });

    test('ServerConfig copyWith', () {
      const config = ServerConfig(baseUrl: 'https://api.asmr.one');
      expect(config.name, isNull);
      expect(config.isDefault, isFalse);
      final copy = config.copyWith(name: 'ASMR One', isDefault: true);
      expect(copy.baseUrl, config.baseUrl);
      expect(copy.name, 'ASMR One');
      expect(copy.isDefault, isTrue);
    });
  });

  // 保持对分页辅助方法的编译期引用，避免未使用告警。
  test('分页辅助函数自检', () {
    final page = _page(2, 3, 10, const []);
    expect(page.pagination.currentPage, 2);
  });
}
