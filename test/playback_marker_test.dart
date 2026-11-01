import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/storage/local_store.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/services/markers/marker_store.dart';

import 'helpers/test_env.dart';

PlaybackMarker _marker({
  String id = 'm1',
  int workId = 1,
  String workTitle = '作品',
  String trackKey = 'mp3/01',
  String trackTitle = '第一轨',
  MarkerKind kind = MarkerKind.point,
  String name = '标记',
  Duration start = const Duration(seconds: 10),
  Duration? end,
  DateTime? createdAt,
}) =>
    PlaybackMarker(
      id: id,
      workId: workId,
      workTitle: workTitle,
      trackKey: trackKey,
      trackTitle: trackTitle,
      kind: kind,
      name: name,
      start: start,
      end: end,
      createdAt: createdAt ?? DateTime(2026, 1, 1, 12),
    );

void main() {
  group('PlaybackMarker 模型', () {
    test('JSON 往返保留全部字段', () {
      final marker = _marker(
        id: 'm-1',
        workId: 42,
        workTitle: '雨夜咖啡馆',
        trackKey: 'mp3/02',
        trackTitle: '第二轨',
        kind: MarkerKind.segment,
        name: '重点片段',
        start: const Duration(minutes: 1, seconds: 5),
        end: const Duration(minutes: 2, seconds: 30),
        createdAt: DateTime(2026, 10, 31, 20, 15),
      );
      final restored = PlaybackMarker.fromJson(marker.toJson());
      expect(restored.id, 'm-1');
      expect(restored.workId, 42);
      expect(restored.workTitle, '雨夜咖啡馆');
      expect(restored.trackKey, 'mp3/02');
      expect(restored.trackTitle, '第二轨');
      expect(restored.kind, MarkerKind.segment);
      expect(restored.name, '重点片段');
      expect(restored.start, const Duration(minutes: 1, seconds: 5));
      expect(restored.end, const Duration(minutes: 2, seconds: 30));
      expect(restored.createdAt, DateTime(2026, 10, 31, 20, 15));
      expect(marker.toJsonString(), jsonEncode(marker.toJson()));
    });

    test('缺省字段与未知类型回退', () {
      final marker = PlaybackMarker.fromJson(const {});
      expect(marker.id, '');
      expect(marker.workId, 0);
      expect(marker.kind, MarkerKind.point);
      expect(marker.name, '未命名标记');
      expect(marker.start, Duration.zero);
      expect(marker.end, isNull);

      final unknown = PlaybackMarker.fromJson(const {
        'id': 'x',
        'kind': 'unknown-kind',
        'startMs': '1234',
        'endMs': null,
      });
      expect(unknown.kind, MarkerKind.point);
      expect(unknown.start, const Duration(milliseconds: 1234));
      expect(unknown.end, isNull);
    });

    test('isSegment / duration 判定', () {
      expect(_marker().isSegment, isFalse);
      expect(_marker().duration, Duration.zero);
      // segment 但 end 缺失 / 不大于 start 都不算有效片段。
      expect(_marker(kind: MarkerKind.segment).isSegment, isFalse);
      expect(
        _marker(
          kind: MarkerKind.segment,
          end: const Duration(seconds: 10),
        ).isSegment,
        isFalse,
      );
      final segment = _marker(
        kind: MarkerKind.segment,
        start: const Duration(seconds: 5),
        end: const Duration(seconds: 65),
      );
      expect(segment.isSegment, isTrue);
      expect(segment.duration, const Duration(seconds: 60));
      // point 即使带 end 也不是片段。
      expect(
        _marker(
          kind: MarkerKind.point,
          start: const Duration(seconds: 5),
          end: const Duration(seconds: 65),
        ).isSegment,
        isFalse,
      );
    });

    test('formatTime / timeLabel / subtitleLabel', () {
      expect(PlaybackMarker.formatTime(Duration.zero), '00:00');
      expect(PlaybackMarker.formatTime(const Duration(seconds: 65)), '01:05');
      expect(
        PlaybackMarker.formatTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(
        PlaybackMarker.formatTime(const Duration(seconds: -65)),
        '-01:05',
      );
      expect(MarkerKind.point.label, '标记点');
      expect(MarkerKind.segment.label, '标记时间段');

      final point = _marker(start: const Duration(seconds: 75));
      expect(point.timeLabel, '01:15');
      expect(point.subtitleLabel, '第一轨 · 01:15');

      final segment = _marker(
        kind: MarkerKind.segment,
        start: const Duration(seconds: 75),
        end: const Duration(seconds: 315),
      );
      expect(segment.timeLabel, '01:15 - 05:15');
      expect(segment.subtitleLabel, '第一轨 · 01:15 - 05:15');
    });

    test('copyWith 只覆盖指定字段（end 为 null 时保留原值）', () {
      final segment = _marker(
        kind: MarkerKind.segment,
        start: const Duration(seconds: 5),
        end: const Duration(seconds: 65),
      );
      final renamed = segment.copyWith(
        name: '新名字',
        trackTitle: '新曲目',
        start: const Duration(seconds: 10),
      );
      expect(renamed.name, '新名字');
      expect(renamed.trackTitle, '新曲目');
      expect(renamed.start, const Duration(seconds: 10));
      expect(renamed.end, const Duration(seconds: 65));
      expect(renamed.id, segment.id);
    });
  });

  group('MarkerStore', () {
    late MarkerStore store;

    setUp(() async {
      await setUpTestEnvironment();
      store = MarkerStore();
      await store.initialize();
    });

    tearDown(() {
      store.dispose();
    });

    test('初始化后为空且 loaded', () {
      expect(store.loaded, isTrue);
      expect(store.all, isEmpty);
      expect(store.forTrack(1, 'mp3/01'), isEmpty);
      expect(store.forWork(1), isEmpty);
      expect(store.byId('nope'), isNull);
    });

    test('add / forTrack 按时间升序 / forWork 按曲目分组', () async {
      await store.add(_marker(id: 'b', start: const Duration(seconds: 30)));
      await store.add(_marker(id: 'a', start: const Duration(seconds: 10)));
      await store.add(_marker(
        id: 'c',
        trackKey: 'mp3/02',
        start: const Duration(seconds: 5),
      ));
      await store.add(_marker(
        id: 'd',
        workId: 2,
        start: const Duration(seconds: 1),
      ));

      expect(store.all.length, 4);
      expect(store.forTrack(1, 'mp3/01').map((e) => e.id).toList(), ['a', 'b']);
      expect(store.forTrack(1, 'mp3/02').map((e) => e.id).toList(), ['c']);
      // forWork 先按 trackKey，再按时间。
      expect(store.forWork(1).map((e) => e.id).toList(), ['a', 'b', 'c']);
      expect(store.forWork(2).map((e) => e.id).toList(), ['d']);
      expect(store.byId('a')?.start, const Duration(seconds: 10));
    });

    test('update / rename / remove', () async {
      await store.add(_marker(id: 'a', name: '旧名'));
      await store.update(_marker(id: 'a', name: '更新名', start: const Duration(seconds: 20)));
      expect(store.byId('a')?.name, '更新名');
      expect(store.byId('a')?.start, const Duration(seconds: 20));

      await store.rename('a', '  重命名  ');
      expect(store.byId('a')?.name, '重命名');
      // 空名称保持原名。
      await store.rename('a', '   ');
      expect(store.byId('a')?.name, '重命名');
      // 不存在的 id 静默忽略。
      await store.rename('missing', 'x');

      await store.remove('a');
      expect(store.all, isEmpty);
    });

    test('clear 支持按作品清除与全部清空', () async {
      await store.add(_marker(id: 'a', workId: 1));
      await store.add(_marker(id: 'b', workId: 2));
      await store.clear(1);
      expect(store.all.map((e) => e.id).toList(), ['b']);
      await store.clear();
      expect(store.all, isEmpty);
    });

    test('exportJson 可按作品过滤且包含元数据', () async {
      await store.add(_marker(id: 'a', workId: 1));
      await store.add(_marker(id: 'b', workId: 2));

      final all = jsonDecode(store.exportJson()) as Map<String, dynamic>;
      expect(all['version'], 1);
      expect((all['markers'] as List).length, 2);

      final onlyWork1 =
          jsonDecode(store.exportJson(workId: 1)) as Map<String, dynamic>;
      expect((onlyWork1['markers'] as List).length, 1);
      expect(
        ((onlyWork1['markers'] as List).single as Map)['workId'],
        1,
      );
    });

    test('exportToFile 写入应用目录，内容可解析', () async {
      await store.add(_marker(id: 'a'));
      final path = await store.exportToFile();
      final file = File(path);
      expect(file.existsSync(), isTrue);
      expect(path.startsWith(AppPaths.root.path), isTrue);
      final decoded = jsonDecode(await file.readAsString()) as Map;
      expect((decoded['markers'] as List).length, 1);
      await file.delete();
    });

    test('持久化：新实例能读回先前标记', () async {
      await store.add(_marker(id: 'a', name: '持久化标记'));
      final another = MarkerStore();
      addTearDown(another.dispose);
      await another.initialize();
      expect(another.all.length, 1);
      expect(another.all.single.name, '持久化标记');
    });
  });
}
