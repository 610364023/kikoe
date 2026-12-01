import 'dart:convert';

import '../../core/constants.dart';
import '../../data/models/collection.dart';
import '../../data/models/playback_marker.dart';
import '../../state/app_settings.dart';
import '../../state/search_state.dart';
import '../markers/marker_store.dart';

/// 备份导入失败（可直接展示给用户）。
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 备份导入结果（用于 UI 提示）。
class BackupImportResult {
  const BackupImportResult({
    required this.favorites,
    required this.playlists,
    required this.history,
    required this.markers,
    required this.settingsApplied,
  });

  final int favorites;
  final int playlists;
  final int history;
  final int markers;
  final bool settingsApplied;

  int get total => favorites + playlists + history + markers;
}

/// 数据备份：收藏 / 歌单 / 历史 / 标记 / 设置。
///
/// - 不包含登录凭据（token、密码在安全存储，永不导出）；
/// - 不导入 `serverUrl`，避免备份把用户指向另一台服务器；
/// - 导入为**合并**语义：只新增缺失项，不删除现有数据。
class BackupService {
  BackupService({
    required this.collection,
    required this.markers,
    required this.settings,
  });

  final CollectionState collection;
  final MarkerStore markers;
  final AppSettings settings;

  /// 备份格式版本。新增字段时递增，导入端对旧版本保持兼容。
  static const int schemaVersion = 2;

  Future<String> exportJson({
    bool includeMarkers = true,
    bool includeSettings = true,
  }) async {
    await collection.ensureLoaded();
    final payload = <String, dynamic>{
      'app': AppInfo.appName,
      'schema': schemaVersion,
      'version': AppInfo.version,
      'exportedAt': DateTime.now().toIso8601String(),
      'favorites': [for (final entry in collection.favorites) entry.toJson()],
      'playlists': [
        for (final playlist in collection.playlists) playlist.toJson(),
      ],
      'history': [for (final entry in collection.history) entry.toJson()],
      if (includeMarkers)
        'markers': [for (final marker in markers.all) marker.toJson()],
      if (includeSettings) 'settings': _exportableSettings(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<BackupImportResult> importJson(
    String raw, {
    bool includeSettings = true,
  }) async {
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const BackupException('备份内容不是有效的 JSON 对象');
      }
      data = Map<String, dynamic>.from(decoded);
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('备份内容不是有效的 JSON');
    }
    final schema = int.tryParse('${data['schema'] ?? 1}') ?? 1;
    if (schema > schemaVersion) {
      throw BackupException('备份版本过新（schema $schema），请先升级应用后再导入');
    }
    final favorites = _parseList(data['favorites'], FavoriteEntry.fromJson);
    final playlists = _parseList(data['playlists'], LocalPlaylist.fromJson);
    final history = _parseList(data['history'], HistoryEntry.fromJson);
    final markerList = _parseList(data['markers'], PlaybackMarker.fromJson);
    final merged = await collection.importBackup(
      favorites: favorites,
      playlists: playlists,
      history: history,
    );
    final addedMarkers = markerList.isEmpty
        ? 0
        : await markers.importBackup(markerList);
    var settingsApplied = false;
    final rawSettings = data['settings'];
    if (includeSettings && rawSettings is Map) {
      final values = <String, dynamic>{
        for (final entry in rawSettings.entries)
          if (entry.key is String) entry.key as String: entry.value,
      };
      if (values.isNotEmpty) {
        settings.applyBackup(values);
        settingsApplied = true;
      }
    }
    return BackupImportResult(
      favorites: merged.favorites,
      playlists: merged.playlists,
      history: merged.history,
      markers: addedMarkers,
      settingsApplied: settingsApplied,
    );
  }

  /// 导出设置时剔除服务器地址与疑似凭据键。
  Map<String, dynamic> _exportableSettings() {
    return <String, dynamic>{
      for (final entry in settings.raw.entries)
        if (_isExportable(entry.key)) entry.key: entry.value,
    };
  }

  static bool _isExportable(String key) {
    final lower = key.toLowerCase();
    if (lower == 'serverurl' || lower == 'welcomecompleted') return false;
    if (lower.contains('token') ||
        lower.contains('password') ||
        lower.contains('secret') ||
        lower.contains('apikey')) {
      return false;
    }
    return true;
  }

  static List<T> _parseList<T>(
    dynamic raw,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    if (raw is! List) return const [];
    final result = <T>[];
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        result.add(fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        // 单条损坏不影响整体导入。
      }
    }
    return result;
  }
}
