import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/utils/format_utils.dart';
import 'package:kikoe/core/utils/rj_utils.dart';
import 'package:kikoe/services/download/download_utils.dart';

void main() {
  group('FormatUtils.duration', () {
    test('分:秒 与 时:分:秒', () {
      expect(
        FormatUtils.duration(const Duration(seconds: 413, milliseconds: 472)),
        '06:53',
      );
      expect(FormatUtils.duration(const Duration(seconds: 90)), '01:30');
      expect(FormatUtils.duration(const Duration(seconds: 3661)), '1:01:01');
      expect(
        FormatUtils.duration(const Duration(minutes: 59, seconds: 59)),
        '59:59',
      );
    });

    test('showHours=false 时折叠为超大分钟数', () {
      expect(
        FormatUtils.duration(const Duration(seconds: 3661), showHours: false),
        '61:01',
      );
    });

    test('负数与亚秒', () {
      expect(FormatUtils.duration(const Duration(seconds: -5)), '00:00');
      expect(FormatUtils.duration(const Duration(milliseconds: 999)), '00:00');
      expect(FormatUtils.duration(const Duration(milliseconds: 1500)), '00:01');
    });
  });

  group('FormatUtils.durationSeconds / durationShort', () {
    test('durationSeconds 空值与格式化', () {
      expect(FormatUtils.durationSeconds(null), '--:--');
      expect(FormatUtils.durationSeconds(0), '--:--');
      expect(FormatUtils.durationSeconds(-1), '--:--');
      expect(FormatUtils.durationSeconds(413.472), '06:53');
      expect(FormatUtils.durationSeconds(3661), '1:01:01');
    });

    test('durationShort', () {
      expect(FormatUtils.durationShort(null), '');
      expect(FormatUtils.durationShort(0), '');
      expect(FormatUtils.durationShort(42), '42秒');
      expect(FormatUtils.durationShort(90), '1分30秒');
      expect(FormatUtils.durationShort(3720), '1小时2分');
    });
  });

  group('FormatUtils.bytes / speed / remaining', () {
    test('bytes 单位与精度', () {
      expect(FormatUtils.bytes(null), '0 B');
      expect(FormatUtils.bytes(0), '0 B');
      expect(FormatUtils.bytes(500), '500 B');
      expect(FormatUtils.bytes(1024), '1.00 KB');
      expect(FormatUtils.bytes(1536), '1.50 KB');
      expect(FormatUtils.bytes(10240), '10.0 KB');
      expect(FormatUtils.bytes(1024 * 1024), '1.00 MB');
      expect(FormatUtils.bytes(1536 * 1024), '1.50 MB');
      expect(FormatUtils.bytes(1024 * 1024 * 1024), '1.00 GB');
      expect(FormatUtils.bytes(-5), '0 B');
    });

    test('speed', () {
      expect(FormatUtils.speed(0), '');
      expect(FormatUtils.speed(-1), '');
      expect(FormatUtils.speed(2048), '2.00 KB/s');
    });

    test('remaining', () {
      expect(FormatUtils.remaining(Duration.zero), '即将完成');
      expect(FormatUtils.remaining(const Duration(seconds: 65)), '1分钟5秒');
      expect(FormatUtils.remaining(const Duration(seconds: 3700)), '1小时1分钟');
      expect(FormatUtils.remaining(const Duration(seconds: 30)), '30秒');
    });
  });

  group('FormatUtils 日期与数字', () {
    test('parseDate / date', () {
      expect(FormatUtils.parseDate(null), isNull);
      expect(FormatUtils.parseDate(''), isNull);
      expect(FormatUtils.parseDate('not-a-date'), isNull);
      expect(FormatUtils.parseDate('2024-05-01'), DateTime(2024, 5, 1));
      expect(FormatUtils.parseDate('2024-05-01T10:30:00Z'), isNotNull);
      expect(FormatUtils.date('2024-05-01'), '2024-05-01');
      expect(FormatUtils.date(null), '');
      expect(FormatUtils.date('bad'), 'bad');
      expect(
        FormatUtils.date('2024-05-01T10:30:00Z', pattern: 'yyyy/MM/dd'),
        matches(RegExp(r'^\d{4}/\d{2}/\d{2}$')),
      );
    });

    test('relative', () {
      final now = DateTime.now();
      final justNow = now
          .subtract(const Duration(seconds: 5))
          .toIso8601String();
      expect(FormatUtils.relative(justNow), '刚刚');
      final minutes = now
          .subtract(const Duration(minutes: 5))
          .toIso8601String();
      expect(FormatUtils.relative(minutes), '5 分钟前');
      final hours = now.subtract(const Duration(hours: 3)).toIso8601String();
      expect(FormatUtils.relative(hours), '3 小时前');
      final days = now.subtract(const Duration(days: 2)).toIso8601String();
      expect(FormatUtils.relative(days), '2 天前');
      expect(FormatUtils.relative(null), '');
      expect(FormatUtils.relative('bad'), 'bad');
    });

    test('count / rating / price', () {
      expect(FormatUtils.count(null), '0');
      expect(FormatUtils.count(999), '999');
      expect(FormatUtils.count(12345), '1.2万');
      expect(FormatUtils.rating(null), '--');
      expect(FormatUtils.rating(0), '--');
      expect(FormatUtils.rating(4.806), '4.81');
      expect(FormatUtils.price(null), '免费');
      expect(FormatUtils.price(0), '免费');
      expect(FormatUtils.price(1234), '¥1,234');
    });

    test('percent / floorSeconds', () {
      expect(FormatUtils.percent(0.456), 46);
      expect(FormatUtils.percent(-1), 0);
      expect(FormatUtils.percent(2), 100);
      expect(FormatUtils.percentText(0.5), '50%');
      expect(FormatUtils.floorSeconds(5.9), 5);
      expect(FormatUtils.floorSeconds(-3), 0);
    });
  });

  group('RjUtils', () {
    test('extract', () {
      expect(RjUtils.extract(null), isNull);
      expect(RjUtils.extract(''), isNull);
      expect(RjUtils.extract('没有编号'), isNull);
      expect(RjUtils.extract('RJ01707990 复仇'), 'RJ01707990');
      expect(RjUtils.extract('【rj01707990】'), 'RJ01707990');
      expect(RjUtils.extract('BJ123456 作品'), 'BJ123456');
      expect(RjUtils.extract('VJ1234567'), 'VJ1234567');
      expect(RjUtils.extract('RE123456'), 'RE123456');
    });

    test('isWorkCode', () {
      expect(RjUtils.isWorkCode(null), isFalse);
      expect(RjUtils.isWorkCode(''), isFalse);
      expect(RjUtils.isWorkCode('RJ01707990'), isTrue);
      expect(RjUtils.isWorkCode('  RJ01707990  '), isTrue);
      expect(RjUtils.isWorkCode('rj01707990'), isTrue);
      expect(RjUtils.isWorkCode('RJ12345'), isFalse, reason: '至少 6 位数字');
      expect(RjUtils.isWorkCode('RJ017079901'), isFalse, reason: '最多 8 位数字');
      expect(RjUtils.isWorkCode('XX01707990'), isFalse);
      expect(RjUtils.isWorkCode('RJ0170799A'), isFalse);
    });

    test('codeToId / idToCode', () {
      expect(RjUtils.codeToId(null), isNull);
      expect(RjUtils.codeToId('没有数字'), isNull);
      expect(RjUtils.codeToId('RJ01707990'), 1707990);
      expect(RjUtils.idToCode(1707990), 'RJ01707990');
      expect(RjUtils.idToCode(123456), 'RJ00123456');
      expect(RjUtils.idToCode(1707990, prefix: 'BJ'), 'BJ01707990');
      expect(RjUtils.idToCode(123456789), 'RJ123456789');
    });

    test('normalize', () {
      expect(RjUtils.normalize(' rj 0170 7990 '), 'RJ01707990');
      expect(RjUtils.normalize('bj123456'), 'BJ123456');
    });
  });

  group('常量与枚举', () {
    test('ServerKind.detect', () {
      expect(ServerKind.detect('https://api.asmr.one'), ServerKind.asmrOne);
      expect(ServerKind.detect('https://api.ASMR.one'), ServerKind.asmrOne);
      expect(ServerKind.detect('https://api.asmr-200.com'), ServerKind.asmrOne);
      expect(ServerKind.detect('http://192.168.1.5:8888'), ServerKind.kikoeru);
      expect(
        ServerKind.detect('https://kikoeru.example.com'),
        ServerKind.kikoeru,
      );
    });

    test(
      'WorkOrder / WorkSortField / SortDirection / CoverSize / AudioQuality',
      () {
        expect(WorkOrder.release.value, 'release');
        expect(WorkOrder.release.label, '发售日期');
        expect(WorkOrder.dlCount.value, 'dl_count');
        expect(WorkOrder.rate.value, 'rate_average_2dp');
        // asmr.one 作品页排序：新增「我的评价 / RJ号 / 年龄分级」三种字段。
        expect(WorkOrder.userRating.value, 'rating');
        expect(WorkOrder.id.value, 'id');
        expect(WorkOrder.nsfw.value, 'nsfw');
        expect(WorkOrder.values.length, 11);
        // 随机排序：random / betterRandom 不是列排序，且与升降序无关。
        expect(WorkOrder.random.value, 'random');
        expect(WorkOrder.random.label, '随机');
        expect(WorkOrder.betterRandom.value, 'betterRandom');
        expect(WorkOrder.betterRandom.label, '更好随机');
        expect(WorkOrder.random.isRandom, isTrue);
        expect(WorkOrder.betterRandom.isRandom, isTrue);
        expect(WorkOrder.release.isRandom, isFalse);
        expect(WorkOrder.random.supportsDirection, isFalse);
        expect(WorkOrder.betterRandom.supportsDirection, isFalse);
        expect(WorkOrder.release.supportsDirection, isTrue);

        // 排序面板按「字段」逐行展示，每种字段只出现一行，方向由右侧控件切换。
        expect(WorkSortField.values.length, 11);
        expect(WorkSortField.release.label, '发售日期');
        expect(WorkSortField.createDate.label, '最新收录');
        expect(WorkSortField.release.defaultSort, SortDirection.desc);
        expect(WorkSortField.nsfw.defaultSort, SortDirection.asc);
        expect(WorkSortField.release.supportsDirection, isTrue);
        expect(WorkSortField.random.supportsDirection, isFalse);
        expect(WorkSortField.betterRandom.supportsDirection, isFalse);
        // 字段 + 方向组合的展示文案，例如「最新收录 · 降序」。
        expect(workSortOptions.length, 20);
        expect(
          workSortOptionFor(WorkOrder.createDate, SortDirection.desc).label,
          '最新收录 · 降序',
        );
        expect(
          workSortOptionFor(WorkOrder.release, SortDirection.asc).label,
          '发售日期 · 升序',
        );
        // 随机字段忽略方向，文案只展示字段名。
        expect(
          workSortOptionFor(WorkOrder.random, SortDirection.asc).label,
          '随机排序',
        );
        expect(
          workSortOptionFor(WorkOrder.nsfw, SortDirection.asc).label,
          '年龄分级 · 升序',
        );
        expect(workSortOptionFromKey('id:asc')?.order, WorkOrder.id);
        expect(workSortOptionFromKey('id:asc')?.sort, SortDirection.asc);
        expect(workSortOptionFromKey('missing:asc'), isNull);
        expect(workSortOptionFromKey(null), isNull);
        expect(SortDirection.desc.value, 'desc');
        expect(SortDirection.asc.label, '升序');

        // 首页信息流数据源：最新 / 热门 / 推荐。
        expect(HomeFeedSource.values.length, 3);
        expect(HomeFeedSource.latest.label, '最新作品');
        expect(HomeFeedSource.popular.label, '热门作品');
        expect(HomeFeedSource.recommend.label, '推荐作品');
        expect(HomeFeedSource.fromValue('popular'), HomeFeedSource.popular);
        expect(HomeFeedSource.fromValue('recommend'), HomeFeedSource.recommend);
        expect(HomeFeedSource.fromValue('missing'), HomeFeedSource.latest);
        expect(HomeFeedSource.fromValue(null), HomeFeedSource.latest);
        expect(HomeFeedSource.latest.usesWorksApi, isTrue);
        expect(HomeFeedSource.popular.usesWorksApi, isFalse);
        expect(HomeFeedSource.recommend.usesWorksApi, isFalse);

        expect(CoverSize.thumbnail.queryValue, '240x240');
        expect(CoverSize.sam.queryValue, 'sam');
        expect(AudioQuality.lossless.value, 'high');
        expect(AudioQuality.compressed.value, 'low');
      },
    );

    test('默认配置', () {
      expect(ApiDefaults.defaultBaseUrl, 'https://api.asmr.one');
      expect(ApiDefaults.pageSize, 20);
      expect(ApiDefaults.reviewPageSize, 20);
      expect(ApiDefaults.guestName, 'guest');
      expect(AppInfo.appName, 'Kikoe');
      expect(AppInfo.version, '0.1.0-alpha.10');
    });
  });

  group('断点续传响应校验', () {
    test('parseContentRange 解析起点/终点/总数', () {
      final range = parseContentRange('bytes 100-199/2000');
      expect(range?.start, 100);
      expect(range?.end, 199);
      expect(range?.total, 2000);
      expect(range?.length, 100);
      expect(parseContentRange('bytes */2000')?.total, 2000);
      expect(parseContentRange('invalid'), isNull);
      expect(parseContentRange(null), isNull);
    });

    test('isResumeRangeValid：起点必须等于已下载字节数', () {
      expect(isResumeRangeValid(0, null), isTrue, reason: '全量下载无需校验');
      expect(
        isResumeRangeValid(100, parseContentRange('bytes 100-199/2000')),
        isTrue,
      );
      expect(
        isResumeRangeValid(100, parseContentRange('bytes 0-99/2000')),
        isFalse,
        reason: '服务端返回了不同偏移，必须重下',
      );
      expect(isResumeRangeValid(100, null), isFalse, reason: '缺少校验信息');
    });
  });
}
