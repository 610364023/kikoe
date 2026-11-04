import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoe/core/constants.dart';

/// 版本号单一来源守卫：`pubspec.yaml` 与 `AppInfo.version` 必须一致。
///
/// 发布流程见 `docs/PROJECT_MANAGEMENT.md`：修改版本只能同时改这两处。
void main() {
  test('pubspec 版本与 AppInfo.version 一致', () {
    final pubspec = File('pubspec.yaml');
    expect(pubspec.existsSync(), isTrue, reason: '应在项目根目录运行测试');
    final match = RegExp(
      r'^version:\s*([^\s#]+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec.readAsStringSync());
    expect(match, isNotNull, reason: 'pubspec.yaml 缺少 version 字段');
    final declared = match!.group(1)!;
    final versionName = declared.split('+').first;
    expect(versionName, AppInfo.version);
    expect(versionName, matches(RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')));
    expect(declared.contains('+'), isTrue, reason: '必须带 build number');
  });

  test('对外发布名遵循 Alpha X.Y.Z 规范', () {
    expect(AppInfo.releaseName, startsWith('Alpha '));
    expect(
      AppInfo.version,
      startsWith('0.1.0'),
      reason: '首个 Alpha 版本从 0.1.0 开始',
    );
    expect(AppInfo.displayVersion, contains(AppInfo.releaseName));
    expect(AppInfo.displayVersion, contains(AppInfo.version));
  });
}
