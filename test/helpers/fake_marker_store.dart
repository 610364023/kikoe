import 'dart:convert';

import 'package:kikoe/core/constants.dart';
import 'package:kikoe/data/models/playback_marker.dart';
import 'package:kikoe/services/markers/marker_store.dart';

/// 同步、无文件 IO 的 MarkerStore 假实现，供 widget 测试与控制器测试使用。
///
/// 真实 [MarkerStore] 的持久化路径由 `test/playback_marker_test.dart`
/// 使用真实临时目录覆盖；widget 测试只需要确定性的内存行为。
class FakeMarkerStore extends MarkerStore {
  FakeMarkerStore({List<PlaybackMarker>? markers}) {
    if (markers != null) {
      _markers.addAll(markers);
    }
  }

  final List<PlaybackMarker> _markers = [];
  bool _loaded = false;

  /// 发生变更的次数，便于断言控制器确实写入了存储。
  int saveCalls = 0;

  @override
  bool get loaded => _loaded;

  @override
  List<PlaybackMarker> get all => List.unmodifiable(_markers);

  @override
  Future<void> initialize() async {
    _loaded = true;
    notifyListeners();
  }

  @override
  List<PlaybackMarker> forTrack(int workId, String trackKey) {
    final list =
        _markers
            .where((m) => m.workId == workId && m.trackKey == trackKey)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    return List.unmodifiable(list);
  }

  @override
  List<PlaybackMarker> forWork(int workId) {
    final list = _markers.where((m) => m.workId == workId).toList()
      ..sort((a, b) {
        final byTrack = a.trackKey.compareTo(b.trackKey);
        if (byTrack != 0) return byTrack;
        return a.start.compareTo(b.start);
      });
    return List.unmodifiable(list);
  }

  @override
  PlaybackMarker? byId(String id) {
    for (final marker in _markers) {
      if (marker.id == id) return marker;
    }
    return null;
  }

  @override
  Future<PlaybackMarker> add(PlaybackMarker marker) async {
    _markers.add(marker);
    saveCalls++;
    notifyListeners();
    return marker;
  }

  @override
  Future<void> update(PlaybackMarker marker) async {
    final index = _markers.indexWhere((m) => m.id == marker.id);
    if (index < 0) return;
    _markers[index] = marker;
    saveCalls++;
    notifyListeners();
  }

  @override
  Future<void> remove(String id) async {
    _markers.removeWhere((m) => m.id == id);
    saveCalls++;
    notifyListeners();
  }

  @override
  Future<void> rename(String id, String name) async {
    final marker = byId(id);
    if (marker == null) return;
    await update(
      marker.copyWith(name: name.trim().isEmpty ? marker.name : name.trim()),
    );
  }

  @override
  Future<void> clear([int? workId]) async {
    if (workId == null) {
      _markers.clear();
    } else {
      _markers.removeWhere((m) => m.workId == workId);
    }
    saveCalls++;
    notifyListeners();
  }

  @override
  String exportJson({int? workId}) {
    final list = workId == null ? all : forWork(workId);
    return const JsonEncoder.withIndent('  ').convert({
      'app': AppInfo.appName,
      'version': 1,
      'exportedAt': DateTime(2026, 1, 1).toIso8601String(),
      'markers': list.map((e) => e.toJson()).toList(),
    });
  }

  @override
  Future<String> exportToFile({int? workId}) async =>
      '/fake/markers-${workId ?? 'all'}.json';
}
