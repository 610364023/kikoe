# 构建与贡献指南（Kikoe）

欢迎参与 Kikoe 的开发与维护。本文档说明如何搭建本地环境、构建应用、运行质量门禁以及提交符合项目规范的变更。

> 更详细的架构约束与 UI 细则请配合阅读 [AGENTS.md](AGENTS.md)、[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 与 [docs/CONVENTIONS.md](docs/CONVENTIONS.md)。

---

## 1. 开发环境要求

| 工具 | 要求 |
| --- | --- |
| Flutter | **3.50.1**（Dart **3.14.0**） |
| Android 构建 | Android SDK（`compileSdk` / `targetSdk` **36**，`minSdk` **24**）、JDK **17** |
| Windows 桌面预览（可选） | Visual Studio 2022（勾选 *Desktop development with C++*） |

无需部署后端：应用默认连接 `https://api.asmr.one`，也可指向本地或自建 Kikoeru 实例。

---

## 2. 本地运行与构建

### 2.1 安装依赖与运行

```bash
# 安装依赖
flutter pub get

# 在 Android 真机或模拟器运行
flutter run

# 在 Windows 桌面运行 UI 预览（无音频输出，用于界面与交互调试）
flutter run -d windows
```

### 2.2 构建安装包

```bash
# Android Debug APK
flutter build apk --debug

# Android Release APK
flutter build apk --release

# Windows 桌面版（可选）
flutter build windows --debug
flutter build windows --release
```

产物默认位置：
- Android：`build/app/outputs/flutter-apk/app-debug.apk` 或 `app-release.apk`
- Windows：`build/windows/x64/runner/Release/kikoe.exe`（Debug 在 `Debug/` 目录）

### 2.3 Release 签名与归档规则

- **签名配置**：正式签名参数放在 `android/key.properties`（参考 `android/key.properties.example`），该文件与 keystore 均已加入 `.gitignore`，**严禁提交到仓库**。
- **未配置签名时**：`flutter build apk --release` 会自动回退为 debug 签名，**仅限本地验证，禁止对外分发**。
- **禁止注入凭证**：构建命令不得通过 `--dart-define` 或代码硬编码注入任何个人 API Key、token 或服务器凭据。
- **本地归档**：本地验证或发布归档包统一放入 `dist/kikoe-<version>+<build>.apk`（`dist/` 已 gitignore，不提交）。

---

## 3. 质量门禁与测试

在提交代码或发起 Pull Request 前，必须确保以下命令全部通过：

```bash
# 1. 代码格式化检查（0 issue）
dart format --output=none --set-exit-if-changed lib test

# 2. 静态分析（0 error / 0 warning）
flutter analyze --no-fatal-infos

# 3. 单元测试与 Widget 测试（常规模式）
flutter test

# 4. 跳过系统字体加载模式（CI / 无中文字体环境兼容验证）
# PowerShell:
$env:KIKOE_TEST_SKIP_FONTS="1"; flutter test; Remove-Item Env:KIKOE_TEST_SKIP_FONTS
# Bash / Zsh:
KIKOE_TEST_SKIP_FONTS=1 flutter test
```

> 说明：修改版本号时，`test/version_consistency_test.dart` 会校验 `pubspec.yaml` 与 `lib/core/constants.dart`（`AppInfo.version`）的一致性；修改启动图标资源时，`test/launcher_icon_test.dart` 会校验图标规范。

---

## 4. 架构与编码规范

### 4.1 目录与单向依赖

项目依赖方向严格单向，禁止反向依赖：

```text
lib/ui  →  lib/state  →  lib/services + lib/data  →  lib/core
```

- 禁止在 UI 层直接发起 HTTP 请求或在 `build()` 中执行 I/O。
- 异步回调使用 `BuildContext` 前必须检查 `mounted`。
- 禁止使用 `print()`；调试日志统一使用 `debugPrint('[模块] ...')`，且必须脱敏（不得输出 token、API Key 或敏感 URL 查询串）。

### 4.2 命名与格式

- 文件名使用 `snake_case.dart`；类使用 `UpperCamelCase`；变量与方法使用 `lowerCamelCase`；私有成员加 `_` 前缀。
- import 顺序：`dart:` → `package:flutter` → 第三方包 → 项目内相对路径。
- 提交前运行 `dart format lib test`（默认行宽 80）。

### 4.3 UI 与设计约束

- 全部 UI 图标统一使用 Flutter 内置 **Material Icons**，不混用 SVG 或 `CupertinoIcons`。
- 颜色、圆角、间距与毛玻璃效果优先复用 `Theme.of(context).colorScheme`、`AppTheme`、`AppSurfaces`、`AppRadius`、`AppSpacing` 与 `AppGlass`，避免硬编码颜色或破坏已确认的设计决策（见 [AGENTS.md](AGENTS.md) §1.1）。

更多细则见 [docs/CONVENTIONS.md](docs/CONVENTIONS.md)。

---

## 5. 分支、提交与版本管理

### 5.1 分支策略

- 主分支：`master`，始终保持构建与测试全绿。
- 开发分支：`feat/<scope>-<short>`（新功能）、`fix/<scope>-<short>`（缺陷修复）、`docs/<scope>-<short>`（文档更新）。

### 5.2 提交信息（Conventional Commits）

采用 `<type>(<scope>): <summary>` 格式，一次提交只做一件事：

- `feat(player): add mono downmix channel toggle`
- `fix(download): validate Content-Range before appending`
- `docs(readme): rewrite feature overview and usage guide`
- `refactor(work): extract file tree indent calculator`
- `test(asr): add long sentence split regression cases`

### 5.3 禁止提交的文件

- 构建产物（`.apk`、`.exe`、`build/`、`dist/`）
- 本地截图（`docs/screenshots/`）
- 签名与密钥文件（`android/key.properties`、`*.jks`、`*.keystore`）
- 任何个人 API Key、账号凭据或本机绝对路径

### 5.4 版本号与数据库迁移

- **版本号**：格式为 `MAJOR.MINOR.PATCH-alpha.N+BUILD`，仅修改 `pubspec.yaml` 与 `lib/core/constants.dart` 两处，详见 [docs/PROJECT_MANAGEMENT.md](docs/PROJECT_MANAGEMENT.md)。
- **数据库变更**：修改 SQLite 表结构时需递增 `AppDatabase.schemaVersion`、编写 `_upgrade()` 迁移逻辑、补充迁移测试，并同步更新 [docs/DB_SCHEMA.md](docs/DB_SCHEMA.md)。

---

## 6. 文档同步与 PR 核对清单

本项目要求**代码、测试与文档在同一轮变更中同步完成**。提交 PR 前请逐项确认：

- [ ] `dart format --output=none --set-exit-if-changed lib test` 通过
- [ ] `flutter analyze --no-fatal-infos` 0 error / 0 warning
- [ ] `flutter test` 在常规模式与 `KIKOE_TEST_SKIP_FONTS=1` 下均全部通过
- [ ] 新增功能或修复 Bug 已补充对应的单元测试 / Widget 测试
- [ ] 无敏感信息、密钥、截图或构建产物混入变更
- [ ] 已同步更新受影响的文档：
  - 用户可见功能或使用方式变化 → 更新 [README.md](README.md) 与 [CHANGELOG.md](CHANGELOG.md)
  - 架构 / 数据库 / 规范变化 → 更新 `docs/` 下对应文档
  - 项目快照、测试数或规范变化 → 更新 [AGENTS.md](AGENTS.md) 与 [docs/QA.md](docs/QA.md)
