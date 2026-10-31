// 真实 API 冒烟测试（纯 Dart，可脱离 Flutter/UI 运行）：
//   dart run tool/api_smoke.dart
//
// 作用：对默认服务器（api.asmr.one）走一遍 真实网络 流程，
// 验证数据模型解析、曲目树配对、字幕解析、音频 Range 支持是否正常。
import 'dart:io';

import 'package:kikoe/core/constants.dart';
import 'package:kikoe/core/utils/format_utils.dart';
import 'package:kikoe/core/utils/subtitle_parser.dart';
import 'package:kikoe/data/api/kikoeru_api.dart';
import 'package:kikoe/data/models/work.dart';

Future<void> main(List<String> args) async {
  final baseUrl = args.isNotEmpty ? args.first : 'https://api.asmr.one';
  final api = KikoeruApi(baseUrl: baseUrl);
  var failures = 0;

  void check(String name, bool ok, [String detail = '']) {
    if (!ok) failures++;
    stdout.writeln('${ok ? '✅' : '❌'} $name${detail.isEmpty ? '' : '  →  $detail'}');
  }

  Future<T?> attempt<T>(String name, Future<T> Function() action) async {
    try {
      final value = await action();
      return value;
    } catch (e) {
      failures++;
      stdout.writeln('❌ $name  →  $e');
      return null;
    }
  }

  stdout.writeln('== Kikoe API smoke test @ $baseUrl ==\n');

  // 1. 连接
  final healthy = await attempt('healthCheck', () => api.healthCheck());
  check('GET /api/health', healthy == true);

  // 2. 匿名作品列表
  final page = await attempt(
    'fetchWorks',
    () => api.fetchWorks(page: 1, pageSize: 5, order: WorkOrder.release),
  );
  if (page != null) {
    check('works list 非空', page.works.isNotEmpty,
        'total=${page.pagination.totalCount}');
    if (page.works.isNotEmpty) {
      final w = page.works.first;
      check('work 解析', w.id > 0 && w.title.isNotEmpty,
          '${w.workNo} ${w.title}');
      check('封面 URL', w.coverUrl != null && w.coverUrl!.isNotEmpty,
          w.coverUrl ?? '');
    }
  }

  // 3. 排序参数
  final popular = await attempt(
    'fetchWorks(dl_count)',
    () => api.fetchWorks(page: 1, pageSize: 3, order: WorkOrder.dlCount),
  );
  if (popular != null) {
    check('热门排序返回', popular.works.isNotEmpty,
        'first=${popular.works.first.dlCount} dl');
  }

  // 4. RJ 号搜索
  final sampleNo = page?.works.isNotEmpty == true ? page!.works.first.workNo : 'RJ01000000';
  final search = await attempt(
    'searchWorks($sampleNo)',
    () => api.searchWorks(keyword: sampleNo, pageSize: 5),
  );
  if (search != null) {
    check('RJ 搜索有结果', search.works.isNotEmpty, '${search.works.length} 条');
  }

  // 5. 详情 + 曲目（挑选一个带字幕的作品）
  Work? picked = page?.works.isNotEmpty == true ? page!.works.first : null;
  if (picked != null) {
    try {
      final probe = await api.fetchWorks(
          page: 1, pageSize: 30, order: WorkOrder.release);
      final withSub = probe.works.where((w) => w.hasSubtitle).toList();
      if (withSub.isNotEmpty) picked = withSub.first;
    } catch (_) {}
    final summary = picked!;
    final detail = await attempt(
        'fetchWork(${summary.id})', () => api.fetchWork(summary.id));
    if (detail != null) {
      check('详情解析', detail.id == summary.id,
          'tags=${detail.tags.length} vas=${detail.vas.length} lang=${detail.languageEditions.length}');
    }

    final tracks = await attempt(
      'fetchPlayableTracks(${summary.id})',
      () => api.fetchPlayableTracks(summary),
    );
    if (tracks != null) {
      check('音轨解析', tracks.isNotEmpty, '${tracks.length} 首');
      final withSubtitle = tracks.where((t) => t.hasSubtitle).length;
      check('字幕配对', withSubtitle > 0, '$withSubtitle 首带字幕');
      if (tracks.isNotEmpty) {
        final first = tracks.first;
        check('时长解析', first.durationSeconds > 0,
            '${first.title} ${FormatUtils.duration(first.duration)}');

        // 6. 音频 Range（真实流式播放能力）
        final url = api.resolveMediaUrl(first.url);
        try {
          final client = HttpClient();
          final request = await client.getUrl(Uri.parse(url));
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-2047');
          final response = await request.close();
          final length = await response.fold<int>(0, (sum, chunk) => sum + chunk.length);
          client.close();
          check('音频 Range 206', response.statusCode == 206 && length > 0,
              'status=${response.statusCode} bytes=$length');
        } catch (e) {
          failures++;
          stdout.writeln('❌ 音频 Range  →  $e');
        }

        // 7. 字幕文本 + 解析
        if (first.subtitleUrl != null) {
          final raw = await attempt('fetchText(subtitle)', () => api.fetchText(first.subtitleUrl!));
          if (raw != null) {
            final doc = SubtitleDocument.parse(raw);
            check('字幕解析', doc.cues.isNotEmpty,
                '${doc.format.label} ${doc.cues.length} 条，首条=${doc.cues.first.text}');
          }
        }
      }
    }
  }

  // 8. 登录/匿名行为（不记录凭据）
  final guest = await attempt('guestLogin', () => api.login('guest', 'guest'));
  if (guest != null) {
    final session = guest;
    check('游客登录', session.token.isNotEmpty,
        'user=${session.user.name} expires=${session.expiresAt}');
    api.setToken(session.token);
    final tags = await attempt('fetchTags', () => api.fetchTags());
    if (tags != null) {
      check('标签接口', tags.isNotEmpty, '${tags.length} 个标签');
    }
  }

  stdout.writeln('\n== 结果：${failures == 0 ? '全部通过 ✅' : '$failures 项失败 ❌'} ==');
  exitCode = failures == 0 ? 0 : 1;
}



