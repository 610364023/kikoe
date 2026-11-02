import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/models/collection.dart';
import 'package:kikoe/data/models/download.dart';
import 'package:kikoe/data/models/playback_track.dart';
import 'package:kikoe/data/models/track.dart';
import 'package:kikoe/data/models/work.dart';

/// Widget / 截图测试共用的固定假数据（不联网）。
class TestData {
  TestData._();

  static const List<String> _titles = [
    '【简体中文版】雨夜咖啡馆～温柔的耳语与低语～',
    '【耳かき】治愈系掏耳时光・深夜助眠',
    '青梅竹马的同居日常・甜腻撒娇篇',
    '【繁体中文】夏日祭典的告白练习',
    '白噪音・森林雨声与篝火',
    '秘书的加班补偿・办公室密语',
    '魔法少女与契约之吻',
    '【ASMR】图书馆的悄悄话',
    '冬日暖炉旁的枕边故事',
    '学生会长的秘密辅导',
    '深夜电台・听众来信特辑',
    '猫咪咖啡厅的午后',
  ];

  static const List<String> _circles = [
    '无糖可乐',
    '耳元工作室',
    '月见坂',
    '常世常闇所々',
    '雨音录',
    'ひみつ基地',
  ];

  static const List<String> _vaNames = [
    '恋鈴桃歌',
    '陽向葵ゅか',
    'ありのりあ',
    '水瀬いのり',
    '小鳥遊ここ',
  ];

  /// 构造一个信息完整的作品。
  static Work work(
    int index, {
    int? id,
    String? title,
    bool nsfw = false,
    bool hasSubtitle = true,
    int durationSeconds = 4218,
    double rating = 4.62,
    int dlCount = 12845,
  }) {
    final workId = id ?? 1707990 + index;
    final displayTitle = title ?? _titles[index % _titles.length];
    return Work(
      id: workId,
      title: displayTitle,
      circleId: 1006034 + index,
      circleName: _circles[index % _circles.length],
      nsfw: nsfw,
      release: '2026-10-0${(index % 9) + 1}',
      dlCount: dlCount,
      price: 1320,
      reviewCount: 12,
      rateCount: 88,
      rateAverage2dp: rating,
      hasSubtitle: hasSubtitle,
      createDate: '2026-10-31',
      durationSeconds: durationSeconds,
      ageCategoryString: nsfw ? 'adult' : 'general',
      sourceType: 'DLSITE',
      sourceId: 'RJ0${1707990 + index}',
      vas: [
        Va(id: 'va-$index', name: _vaNames[index % _vaNames.length]),
      ],
      tags: [
        Tag(
          id: 100 + index,
          name: '标签${index % 5}',
          i18n: {
            'zh-cn': {'name': '中文标签${index % 5}'},
            'ja-jp': {'name': 'タグ${index % 5}'},
          },
        ),
        Tag(id: 200 + index, name: 'ASMR'),
      ],
      languageEditions: const [
        LanguageEdition(lang: 'CHI_HANS', label: '简体中文', workno: 'RJ01707990'),
        LanguageEdition(lang: 'JPN', label: '日本語', workno: 'RJ01699648'),
      ],
      thumbnailCoverUrl: 'https://api.asmr.one/api/cover/$workId.jpg?type=240x240',
      samCoverUrl: 'https://api.asmr.one/api/cover/$workId.jpg?type=sam',
      mainCoverUrl: 'https://api.asmr.one/api/cover/$workId.jpg?type=main',
      circle: Circle(
        id: 1006034 + index,
        name: _circles[index % _circles.length],
        sourceId: 'RG${1006034 + index}',
      ),
    );
  }

  /// 首页等列表用的作品集合（含 NSFW 与无字幕条目）。
  static List<Work> works({int count = 12}) => List.generate(
        count,
        (i) => work(
          i,
          nsfw: i % 5 == 1,
          hasSubtitle: i % 4 != 3,
        ),
      );

  /// 列表响应，便于直接交给 FakeKikoeruApi。
  static WorkPage workPage({int count = 12, int page = 1, int pageSize = 24}) {
    final all = works(count: count);
    return WorkPage(
      works: all,
      pagination: Pagination(
        currentPage: page,
        pageSize: pageSize,
        totalCount: all.length,
      ),
    );
  }

  /// 曲目文件树：mp3 / wav 两个版本 + 字幕 + 插画 + 台本。
  static List<TrackNode> trackNodes() => [
        TrackNode(
          type: 'folder',
          title: '音频',
          children: [
            TrackNode(
              type: 'folder',
              title: 'mp3',
              children: [
                for (var i = 1; i <= 3; i++) ...[
                  TrackNode(
                    type: 'audio',
                    hash: '1707990/${1000 + i}',
                    title: 'Track$i 第$i轨.mp3',
                    workId: 1707990,
                    workNo: 'RJ01707990',
                    workTitle: _titles[0],
                    mediaStreamUrl:
                        'https://raw.kiko-play-niptan.one/media/stream/a$i.mp3',
                    mediaDownloadUrl:
                        'https://raw.kiko-play-niptan.one/media/download/a$i.mp3',
                    streamLowQualityUrl:
                        'https://fast.kiko-play-niptan.one/media/stream/a$i.m4a',
                    durationSeconds: 300.0 + i,
                    sizeBytes: 7200000 + i,
                  ),
                  TrackNode(
                    type: 'text',
                    hash: '1707990/${2000 + i}',
                    title: 'Track$i 第$i轨.mp3.vtt',
                    workId: 1707990,
                    workNo: 'RJ01707990',
                    workTitle: _titles[0],
                    mediaStreamUrl:
                        'https://api.asmr.one/api/media/stream/1707990/${2000 + i}',
                    durationSeconds: 300.0 + i,
                    sizeBytes: 8000,
                  ),
                ],
              ],
            ),
            TrackNode(
              type: 'folder',
              title: '插画',
              children: [
                TrackNode(
                  type: 'image',
                  hash: '1707990/3001',
                  title: '封面.jpg',
                  workId: 1707990,
                  mediaStreamUrl:
                      'https://api.asmr.one/api/media/stream/1707990/3001',
                  sizeBytes: 1024000,
                ),
              ],
            ),
          ],
        ),
      ];

  /// 解析后的可播放曲目（3 条，均带字幕）。
  static List<PlayableTrack> playableTracks({Work? forWork}) {
    final work = forWork ?? TestData.work(0);
    return TrackTreeParser.parse(work, trackNodes());
  }

  /// 一条可用于 PlayerPage / MiniPlayer 的播放队列条目。
  static PlaybackTrack playbackTrack({
    int index = 0,
    String? title,
    String? localPath,
  }) =>
      PlaybackTrack(
        workId: 1707990,
        workTitle: _titles[0],
        workNo: 'RJ01707990',
        trackKey: '1707990/${1000 + index}',
        trackTitle: title ?? 'Track${index + 1} 第${index + 1}轨',
        url: 'https://raw.kiko-play-niptan.one/media/stream/a${index + 1}.mp3',
        lowQualityUrl:
            'https://fast.kiko-play-niptan.one/media/stream/a${index + 1}.m4a',
        subtitleUrl: 'https://api.asmr.one/api/media/stream/1707990/${2000 + index}',
        coverUrl: 'https://api.asmr.one/api/cover/1707990.jpg?type=sam',
        localPath: localPath,
        duration: const Duration(minutes: 5, seconds: 13),
        index: index,
        trackCount: 3,
        groupPath: 'mp3',
        quality: 'high',
      );

  /// 队列（3 条）。
  static List<PlaybackTrack> playbackQueue() =>
      List.generate(3, (i) => playbackTrack(index: i));

  /// 同步歌词。
  static SubtitleDocument lyric() => SubtitleDocument.parse('''WEBVTT

00:00:01.000 --> 00:00:04.000
夜里下起了小雨，街道安静得只剩下雨声。

00:00:04.000 --> 00:00:08.000
你推门进来的时候，风铃轻轻响了一下。

00:00:08.000 --> 00:00:13.000
“欢迎光临，今天想喝点什么呢？”

00:00:13.000 --> 00:00:18.000
她笑着把菜单递过来，指尖碰到你的手背。

00:00:18.000 --> 00:00:24.000
窗外的霓虹在雨里晕开，像一场温柔的梦。
''');

  /// 纯文本字幕（无时间轴）。
  static SubtitleDocument plainLyric() =>
      SubtitleDocument.parse('第一句台词\n第二句台词\n第三句台词');

  /// 长歌词（30 句），用于验证歌词页滚动后出现「回到跟随」按钮。
  static SubtitleDocument longLyric({int cues = 30}) {
    final buffer = StringBuffer('WEBVTT\n');
    for (var i = 0; i < cues; i++) {
      final start = _vttTime(Duration(seconds: i * 3));
      final end = _vttTime(Duration(seconds: i * 3 + 2));
      buffer
        ..writeln()
        ..writeln('$start --> $end')
        ..writeln('第 ${i + 1} 句长长的歌词内容，用于让歌词列表可以滚动。');
    }
    return SubtitleDocument.parse(buffer.toString());
  }

  static String _vttTime(Duration value) {
    final hours = value.inHours.toString().padLeft(2, '0');
    final minutes = (value.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
    final millis = (value.inMilliseconds % 1000).toString().padLeft(3, '0');
    return '$hours:$minutes:$seconds.$millis';
  }
  /// 播放历史条目。
  static HistoryEntry historyEntry({Work? forWork, int positionMs = 60000}) {
    final work = forWork ?? TestData.work(0);
    return HistoryEntry(
      work: work,
      trackKey: '1707990/1001',
      trackTitle: 'Track1 第1轨',
      trackIndex: 0,
      trackCount: 3,
      positionMs: positionMs,
      durationMs: 313000,
      updatedAt: DateTime(2026, 10, 30, 21, 30),
    );
  }

  /// 收藏条目。
  static FavoriteEntry favorite({int index = 0}) => FavoriteEntry(
        work: work(index),
        addedAt: DateTime(2026, 10, 29, 20, 0),
      );

  /// 已下载作品（含两首曲目）。
  static DownloadedWork downloadedWork({int index = 2}) {
    final work = TestData.work(index);
    return DownloadedWork(
      work: work,
      tracks: [
        DownloadedTrack(
          key: '1707990/1001',
          title: 'Track1 第1轨',
          localPath: '/tmp/kikoe/1707990/track1.mp3',
          sizeBytes: 7200000,
          durationSeconds: 301,
          subtitlePath: '/tmp/kikoe/1707990/track1.vtt',
          index: 0,
          groupPath: 'mp3',
        ),
        DownloadedTrack(
          key: '1707990/1002',
          title: 'Track2 第2轨',
          localPath: '/tmp/kikoe/1707990/track2.mp3',
          sizeBytes: 7300000,
          durationSeconds: 302,
          subtitlePath: '/tmp/kikoe/1707990/track2.vtt',
          index: 1,
          groupPath: 'mp3',
        ),
      ],
      downloadedAt: DateTime(2026, 10, 31, 12, 0),
      totalBytes: 14500000,
    );
  }

  /// 下载中任务。
  static DownloadTask downloadTask({double progress = 0.42}) {
    const total = 7200000;
    return DownloadTask(
      id: 'task-1',
      workId: 1707990,
      workTitle: _titles[0],
      workNo: 'RJ01707990',
      trackKey: '1707990/1001',
      trackTitle: 'Track1 第1轨',
      url: 'https://raw.kiko-play-niptan.one/media/stream/a1.mp3',
      localPath: '/tmp/kikoe/1707990/track1.mp3',
      totalBytes: total,
      receivedBytes: (total * progress).round(),
      status: DownloadStatus.downloading,
      durationSeconds: 301,
      createdAt: DateTime(2026, 10, 31, 12, 0),
      speedBytesPerSecond: 1024 * 512,
    );
  }
}
