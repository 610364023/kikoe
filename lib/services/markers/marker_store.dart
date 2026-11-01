import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/constants.dart';
import '../../core/storage/local_store.dart';
import '../../data/models/playback_marker.dart';

/// 播放标记存储：按「作品 + 曲目」纯本地持久化，可导出 JSON。
class MarkerStore extends ChangeNotifier {
  MarkerStore() {
    _store = LocalJsonStore(StorageKeys.markers);
  }

  late final LocalJsonStore _store;
  final List<PlaybackMarker> _markers = <PlaybackMarker>[];
  bool _loaded = false;

  bool get loaded => _loaded;

  List<PlaybackMarker> get all => List.unmodifiable(_markers);

  Future<void> initialize() async {
    if (_loaded) return;
    try {
      final data = await _store.read();
      final list = data['markers'];
      if (list is List) {
        _markers.addAll(list
            .whereType<Map>()
            .map((e) => PlaybackMarker.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.id.isNotEmpty));
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  /// 某曲目的标记（按时间升序）。
  List<PlaybackMarker> forTrack(int workId, String trackKey) {
    final list = _markers
        .where((m) => m.workId == workId && m.trackKey == trackKey)
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    return List.unmodifiable(list);
  }

  /// 某作品的标记（按时间升序）。
  List<PlaybackMarker> forWork(int workId) {
    final list = _markers.where((m) => m.workId == workId).toList()
      ..sort((a, b) {
        final byTrack = a.trackKey.compareTo(b.trackKey);
        if (byTrack != 0) return byTrack;
        return a.start.compareTo(b.start);
      });
    return List.unmodifiable(list);
  }

  PlaybackMarker? byId(String id) {
    for (final marker in _markers) {
      if (marker.id == id) return marker;
    }
    return null;
  }

  Future<PlaybackMarker> add(PlaybackMarker marker) async {
    _markers.add(marker);
    notifyListeners();
    await _save();
    return marker;
  }

  Future<void> update(PlaybackMarker marker) async {
    final index = _markers.indexWhere((m) => m.id == marker.id);
    if (index < 0) return;
    _markers[index] = marker;
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    _markers.removeWhere((m) => m.id == id);
    notifyListeners();
    await _save();
  }

  Future<void> rename(String id, String name) async {
    final marker = byId(id);
    if (marker == null) return;
    await update(marker.copyWith(
      name: name.trim().isEmpty ? marker.name : name.trim(),
    ));
  }

  Future<void> clear([int? workId]) async {
    if (workId == null) {
      _markers.clear();
    } else {
      _markers.removeWhere((m) => m.workId == workId);
    }
    notifyListeners();
    await _save();
  }

  String exportJson({int? workId}) {
    final list = workId == null ? _markers : forWork(workId);
    return const JsonEncoder.withIndent('  ').convert({
      'app': AppInfo.appName,
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'markers': list.map((e) => e.toJson()).toList(),
    });
  }

  /// 导出到应用目录，返回文件绝对路径。
  Future<String> exportToFile({int? workId}) async {
    final dir = AppPaths.root;
    await dir.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File(
      '${dir.path}${Platform.pathSeparator}kikoe_markers_$stamp.json',
    );
    await file.writeAsString(exportJson(workId: workId));
    return file.path;
  }

  Future<void> _save() async {
    try {
      _store.write({
        'markers': _markers.map((e) => e.toJson()).toList(),
      });
      await _store.flush();
    } catch (error) {
      debugPrint('[markers] 保存失败: $error');
    }
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }
}
