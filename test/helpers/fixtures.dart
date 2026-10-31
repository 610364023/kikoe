import 'dart:convert';
import 'dart:io';

/// 真实接口样例（docs/probe_*.json）读取工具。
///
/// 单元测试直接基于 ASMR One 的真实响应，避免手写 fixture 与后端漂移。
class Fixtures {
  Fixtures._();

  static Directory? _root;

  /// 项目根目录：从当前目录向上寻找同时包含 pubspec.yaml 与 docs/ 的目录。
  static Directory get root {
    final cached = _root;
    if (cached != null) return cached;
    var dir = Directory.current;
    for (var i = 0; i < 10; i++) {
      final sep = Platform.pathSeparator;
      final hasPubspec =
          File('${dir.path}${sep}pubspec.yaml').existsSync();
      final hasDocs = Directory('${dir.path}${sep}docs').existsSync();
      if (hasPubspec && hasDocs) {
        _root = dir;
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    _root = Directory.current;
    return _root!;
  }

  static File file(String name) =>
      File('${root.path}${Platform.pathSeparator}docs'
          '${Platform.pathSeparator}$name');

  static String text(String name) => file(name).readAsStringSync();

  /// 作品详情响应（ASMR One `/api/work/1707990`）。
  static Map<String, dynamic> workJson() =>
      jsonDecode(text('probe_work.json')) as Map<String, dynamic>;

  /// 另一个更完整的作品详情（含 circle / language_editions / 评分）。
  static Map<String, dynamic> work2Json() =>
      jsonDecode(text('probe_work2.json')) as Map<String, dynamic>;

  /// 作品列表响应（含 works + pagination）。
  static Map<String, dynamic> worksListJson() =>
      jsonDecode(text('probe_works_list.json')) as Map<String, dynamic>;

  /// 文件树响应（`/api/tracks/1707990`，根节点数组）。
  static List<dynamic> tracksJson() =>
      jsonDecode(text('probe_tracks.json')) as List<dynamic>;

  static List<dynamic> tagsJson() =>
      jsonDecode(text('probe_tags.json')) as List<dynamic>;

  static List<dynamic> circlesJson() =>
      jsonDecode(text('probe_circles.json')) as List<dynamic>;

  /// 真实 VTT 字幕（105 条，含中文对白）。
  static String vtt() => text('probe_subtitle_bearer.vtt');
}
