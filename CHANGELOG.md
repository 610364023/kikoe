# Changelog

本项目遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 结构，
版本号遵循 [Semantic Versioning](https://semver.org/lang/zh-CN/) 的 Alpha 变体
（见 `docs/PROJECT_MANAGEMENT.md`）。

## [Unreleased] - 2026-12-01（设置登录页迁移与旧版登录页弃用）

### Changed
- **设置登录页迁移**：
  - 将欢迎页（`WelcomePage`）的登录框与服务器选择卡片抽取为共享组件 `LoginFormCard`、`ServerSelectorCard` 与 `confirmLogoutDialog`（位于 `lib/ui/settings/server_account_section.dart`），移除旧版 `ServerSelectionCard` 与 `AccountLoginCard`。
  - 新增 `AccountLoginPage`（`lib/ui/settings/account_login_page.dart`）替代原 `ServerSetupPage`：沿用欢迎页的简洁登录表单（主框优先、无冗余免登录说明、支持账号登录与 ASMR One 游客登录）及下方服务器选择卡片（支持预设/自定义地址、测试连接与「保存服务器」免登录切换）。
  - 弃用并删除 `lib/ui/settings/server_setup_page.dart`（`ServerSetupPage`），更新 `AppRoutes.accountLogin` / `openAccountLogin`、`SettingsPage` 与 `ProfilePage` 入口。

### Testing
- 删除 `test/widget/server_setup_page_test.dart`，新增 `test/widget/account_login_page_test.dart`（4 用例：登录框布局与无冗余说明、空用户名校验与登录状态流转、自定义服务器隐藏游客按钮/测试连接/保存地址、设置页跳转入口）。
- `dart format --output=none --set-exit-if-changed lib test` 0 issue；`flutter analyze --no-fatal-infos` 0 error / 0 warning；`flutter test` **882 / 882 全绿**。

## [Unreleased] - 2026-12-01（测试流程优化与冗余用例精简）

### Changed
- **测试基础设施与 CI 流程优化**：
  - `test/helpers/test_env.dart` 的 `loadTestFonts()` 默认不再加载宿主机中文字体，与 CI（`ubuntu-latest`）环境保持一致，免除本地质量门禁双跑两遍 `flutter test`（需截图排查时可显式设置 `KIKOE_TEST_LOAD_FONTS=1` 或 `KIKOE_TEST_FONT=<path>`）。
  - `DownloadEngine` 新增 `@visibleForTesting debugRetryDelays`，消除下载重试单测的 6 秒真实阻塞等待；`settleRealAsync` 默认等待由 80ms 优化为 20ms；`asr_subtitle_library_test` 改为按条件早退的 `drainUntil`。
  - 合并 8 个碎片化微型测试文件以降低 Isolate 启动开销（测试文件 73 → 65）；新增 `dart_test.yaml`；`.github/workflows/ci.yml` 与 `release.yml` 切换为 `--reporter github`。

### Testing
- 在保留全部核心业务、API、数据库、安全与设计规范守卫的前提下，削减/合并 50 条纯样式微粒、空壳或高度重叠的测试项，全量测试由 932 精简至 **882 / 882**，本地单次与完整门禁耗时显著降低。
- `dart format --output=none --set-exit-if-changed lib test` 0 issue；`flutter analyze --no-fatal-infos` 0 error / 0 warning；`flutter test` **882 / 882 全绿**。

## [Unreleased] - 2026-12-01（播放页合并声道与按文件持久化）

### Added
- **播放页合并声道（单声道混音）**：
  - 播放页右上角三点菜单新增「合并声道 / 关闭合并声道」选项；仅在开启时于次级控件行显示关闭按钮（点击直接关闭，无文字徽标、无底部 SnackBar 提示）。
  - Android 侧通过本地覆写 `packages/just_audio`（`MonoDownmixAudioProcessor` + `MonoChannelConfig`）在 ExoPlayer `AudioSink` 中对 16-bit / Float PCM 立体声实时执行 `(L+R)/2` 等权平均输出，经 `kikoe/audio_channel` `MethodChannel` 即时切换，无需重新加载音频。
  - 新增 `AudioChannelStore`，按文件（`workId/trackKey`）将开关状态持久化到 SQLite `documents` 表的 `audio_channel_preferences` scope；`KikoPlaybackController` 在切歌、恢复队列及清空队列时自动同步对应文件的声道状态。

### Testing
- 新增 `test/audio_channel_store_test.dart`（2 用例：按文件持久化、`KikoPlaybackController` 切歌同步与原生桥接调用）及 `test/widget/player_page_test.dart`（2 用例：菜单开启/次级行关闭与 320px 窄屏无溢出）。
- 合入 `master` 后 `flutter test` 全量 **932 / 932** 通过；`flutter analyze --no-fatal-infos` 0 error / 0 warning；`flutter build apk --debug --no-pub` 编译通过。

## [Unreleased] - 2026-12-01（UI 布局、性能与一致性专项优化）

### Changed
- **播放与页面重建优化**：
  - `PlaybackController` 拆分独立的 `positionListenable` / `bufferedPositionListenable`（`ValueListenable<Duration>`），220ms 进度回调与缓冲更新不再触发整页 `ChangeNotifier.notifyListeners()`；
  - `PlayerPage` 下滑退出改由局部 `ValueNotifier` + `ValueListenableBuilder(child: ...)` 驱动 `AnimatedSlide`，跟手拖动每帧不再重建整棵播放页；移除 `LayoutBuilder` 内写入 `_coverAreaHeight` 的布局期副作用；`AnimatedSwitcher` 切层补充 `RepaintBoundary` 与旧子树的 `IgnorePointer` + `ExcludeFocus`；
  - `MiniPlayer` 移除 `IntrinsicHeight`，固定 `SizedBox(height: 62)` 并使用 `context.select` 精确订阅字段；`MarqueeText`、`PlayerBackground`、`MiniPlayer` 进度条、`PlayerLyricsPreview` 与 `_SmoothLineProgress` 增加 `RepaintBoundary`。
- **玻璃效果统一与性能降级**：
  - 新增 `AppGlass` 设计 token 与 `GlassContainer.pill` 工厂、`AppEffects.glassEnabledNotifier`，统一弹窗/胶囊/AppBar 的模糊半径与降级回退；
  - 新增「设置 → 外观 → 毛玻璃效果」开关（`AppSettings.enableGlassEffects`），关闭或系统开启「减少动态效果」时自动跳过 `BackdropFilter` 创建（含 `glassAppBar`、`GlassContainer`、首页/资料库胶囊与 `showPlayerGlassSheet`）；
  - `AppShell` 底栏在不透明主体场景下移除无效 `BackdropFilter`，改用半透明背景 + 顶边框以减少无内容模糊的 GPU 开销；`LyricSourceSheet` 与队列条目弹层统一改用 `showPlayerGlassSheet`；播放页右上角更多菜单移除半透明全屏遮罩，菜单自身背景改用 `GlassContainer` 毛玻璃（降级回落不透明），并调整为前置小图标左对齐、文字在图标后区域居中对齐；睡眠模式面板时长选择改为分钟数输入框 + 前后 20 分钟粗调与 5 分钟微调步进按钮。
- **响应式与大字号适配**：
  - `WorkSliverGrid` / `WorkGrid` 改用 `SliverLayoutBuilder` / `LayoutBuilder` 依据父约束宽度计算列数，适配分屏、窄窗与嵌套容器；
  - 首页搜索输入行、已选词条行、联想行、通用 pill 与播放页进度时间行改用 `ConstrainedBox(minHeight: ...)` 或合理的 `1.3x` 输入/辅助标签缩放上限；
  - `ProfilePage` 存储占用副标题移除 `FittedBox`，改用自动换行省略；`CollectionPage` 浮动胶囊改由实测高度派生列表底部留白与空态内边距，消除 8 处硬编码耦合；`WorkDetailPage` 顶部返回行加速淡入，消除初期透明重影；
  - 首页词条与联想行 `ValueKey` 补充类型前缀（`home-token-<type>:<name>` / `home-suggest-<type>:<name>`），避免同名标签/声优/社团键冲突，历史回填按完整 `dslQuery` 去重。

### Removed / Cleanup
- 移除死代码 `CategoryListPage`、`WorkLayout` / `AppSettings.workLayout` / `WorkLayoutToggle`、`WorkRail` / `WorkRailSkeleton` 与重复 `AppSpacing.radius*`，统一使用 `AppRadius`；封面左右滑微调实验手势从 `PlayerPage` 主树抽离至 `CoverScrubHost`（`lib/ui/player/player_scrub_overlay.dart`）并保留完整恢复条件说明。

### Fixed
- `AGENTS.md` §7.1 同步修正：详情页返回行使用纯色渐变过渡，不使用 `BackdropFilter`。

### Testing
- 新增 `test/widget/work_grid_test.dart`（2 用例）并扩充 `home_search_test.dart`、`home_page_test.dart`、`app_shell_test.dart`、`collection_page_test.dart`、`mini_player_test.dart`、`player_page_test.dart`、`player_sheets_test.dart`、`profile_page_test.dart`、`settings_page_test.dart`（+13 用例，总计 **928 / 928**）；覆盖父约束分列、`1.8x` 大字号无溢出、同名标签/声优键隔离、毛玻璃降级、无 `IntrinsicHeight`、跟手下滑零整页重建；本轮未重新构建 APK，版本保持 `0.1.0-alpha.12+12`。

## [Unreleased] - 2026-12-01（修复播放页下滑黑屏）

### Fixed
- **播放页下滑过程背景为黑**：`AppRoutes.player` 的 `PageRouteBuilder` 使用默认
  `opaque: true`，播放页入场动画完成后 Overlay 会把下层 AppShell 移出舞台；
  页内跟手下滑（`AnimatedSlide`）期间尚未触发路由反向动画，因此播放页下滑
  露出的区域只能渲染为黑色。路由改为 `opaque: false` 后，下层界面在播放页
  打开期间保持渲染，下滑时正常透出原界面；路由自带的 `ModalBarrier` 继续
  拦截下层交互，`barrierColor` 仍为 null，不额外压暗。
- 新增 `test/widget/player_page_test.dart` 回归「真实播放页路由下滑过程中
  下层界面保持渲染（非黑屏）」：走 `AppRoutes.openPlayer` 真实路由，打开后
  与下划 100dp 时断言下层启动页仍在舞台（opaque 路由时断言失败），松手低于
  阈值回弹。

### Testing
- 在五步欢迎引导页基础上 `flutter test` **915 / 915**（系统字体与
  `KIKOE_TEST_SKIP_FONTS=1` 两种模式均通过）；`flutter analyze --no-fatal-infos`
  0 error / 0 warning。
- 本轮未重新构建 APK，版本保持 `0.1.0-alpha.12+12`；现有 alpha.12 APK 不包含
  本次修复，设备视觉验收待下一版构建。

## [Unreleased] - 2026-12-01（五步欢迎引导页与初步设置）

### Added
- **五步欢迎引导页（`WelcomePage`）**：全新安装冷启动直接进入 5 步向导（删去原介绍页）：
  1. `1 / 5 · 登录`：主登录框占主体、去除冗余免登录说明，支持账号登录与 ASMR One 游客登录
     （成功后自动推进），服务器选择（ASMR One / ASMR 200 / 自定义 + 连接测试）放在登录框下方，
     底部「下一步」与顶部「跳过」均可非阻塞跳过；
  2. `2 / 5 · 外观与隐私`：独立页面配置主题模式、主题色、模糊 NSFW 封面、首页隐藏 R18；
  3. `3 / 5 · 播放与下载`：独立页面配置音质偏好（原声 / 压缩）、边听边缓存、仅 Wi-Fi 下载；
  4. `4 / 5 · AI 翻译`：独立页面配置启用开关、目标语言、默认文本渠道（`Index` / `Bing 免费` / `LLM`）、
     Index 模型尺寸（`2B` / `9B` / `35B-A3B`）、LLM Endpoint 与普通文本 API Key；
  5. `5 / 5 · ASR 歌词`：独立页面配置选填语音识别（阿里云百炼 / OpenAI 兼容 / 服务地址 /
     普通文本 API Key / 识别语言）。
  四个设置独立页均配顶部说明横幅与逐项清晰功能说明。
- **升级用户自动识别与重开入口**：`AppSettings.welcomeCompleted` 配合
  `AppDatabase.hasUserData()` 及 `AppServices.bootstrap()` 检测已有设置、安全存储凭据、
  标记/歌单/数据库记录，老用户升级自动跳过欢迎页；可在「设置 → 关于 → 欢迎引导」随时重开。
- **测试回归**：新增 `test/widget/welcome_page_test.dart`（8 用例，含登录页结构/无冗余说明断言
  及 `320×640 + 1.8×` 五步无溢出），扩充 `state_test.dart`、`app_services_test.dart`、
  `backup_service_test.dart` 与 `settings_page_test.dart`（全仓共 914 用例且双字体全绿）。

### Changed
- **设置与账号组件复用**：抽离 `ServerAccountController`、`AuthStatusBanner`、
  `ServerSelectionCard`、`AccountLoginCard`（`lib/ui/settings/server_account_section.dart`）
  与公共设置卡片/弹窗组件（`lib/ui/settings/settings_widgets.dart`）；`TranslationController`
  新增整组文本渠道同步与 `flush()`；备份导入导出排除 `welcomeCompleted`。
- **交互与布局细节修复**：`WelcomePage` 底栏移入 `Scaffold.bottomNavigationBar`
  避免登录 `SnackBar` 遮挡按钮；修复「自定义服务器」未填地址时 `isAsmrOne` 误显游客登录；
  `SettingsSectionCard` 使用 `Material` 容器以支持 `ListTile` 墨水溅射效果、卡片与堆叠标题
  补充 `Expanded` 修复窄屏大字号下 `Ahem` 字体 `1.0 px` 溢出；`showPlainTextInputDialog`
  改用 `StatefulWidget` 托管控制器以修复退出动画期 `dispose` 竞态。

### Documentation
- 同步更新 `AGENTS.md`、`README.md`、`docs/QA.md`、`docs/ARCHITECTURE.md`、
  `docs/CONVENTIONS.md`、`docs/ROADMAP.md`。

## [Unreleased] - 2026-11-25（升级 Gradle 与 Dart SDK 适配 Flutter 3.50.1）

### Changed
- **Dart SDK 与 CI 环境**：`pubspec.yaml` Dart SDK 约束升级至 `^3.14.0`；
  GitHub Actions（`ci.yml` / `cd.yml` / `release.yml`）升级至 Flutter `3.50.1`，
  分析步骤使用 `flutter analyze --no-fatal-infos`。
- **Android Gradle 工具链**：Gradle Wrapper 升级至 `9.5.0`、Android Gradle
  Plugin 升级至 `9.3.1`、Kotlin Gradle Plugin 升级至 `2.4.20`；
  `android/gradle.properties` 按 Flutter 3.50.1 模板配置 `android.newDsl=false`、
  `android.builtInKotlin=false` 及 `kotlin.incremental=false`（规避 Windows 跨盘符
  Pub Cache 增量路径转换异常）；`android/app/build.gradle.kts` 移除显式
  `kotlin-android` 声明并迁移至 `kotlin { compilerOptions { jvmTarget } }`。
- **Flutter 3.50 / Dart 3.14 适配**：`app_theme.dart` 显式导入
  `CupertinoPageTransitionsBuilder`；`player_page.dart` 对
  `package:flutter/material.dart` 隐藏新增同名符号 `RepeatMode`；修复 4 处
  `unawaited_return_in_try_block`（`return await`）；设置卡片与暗色玻璃弹层补齐
  `Material` 祖先以满足 `ListTile` 断言。

## [Unreleased] - 2026-11-25（自动 CD 构建 APK）

### Added
- **GitHub Actions 自动 CD**：新增 `.github/workflows/cd.yml`，推送到 `master`
  （纯文档改动自动跳过）或手动触发时自动执行版本单一来源校验、`flutter analyze`
  与 `flutter build apk --release`，上传 APK 与 SHA256 为构建产物（保留 14 天）；
  可选签名 secrets 与既有 `release.yml` 一致，未配置时 debug 签名仅限内部验证。

### Documentation
- `docs/PROJECT_MANAGEMENT.md` 补充自动 CD 流水线说明。

## [Unreleased] - 2026-11-25（全量代码格式化）

### Changed
- **代码格式**：使用 Flutter 3.32.5 / Dart 3.8.1 的 `dart format` 统一格式化
  `lib/` 与 `test/`（95 个文件，仅空白 / 换行 / 尾随逗号调整，无行为变化）；
  `dart format --set-exit-if-changed` 现在通过，`flutter analyze` 0 issue。

## [Unreleased] - 2026-11-24（CI 测试可移植性 / 文档弹层错误态）

### Fixed
- **CI `Unit & widget tests` 4 个用例失败**（`home_search_test` ×2、
  `script_document_sheet_test`、`detail_file_tree_test`）：测试辅助 `loadTestFonts()`
  依赖宿主机真实字体，GitHub Runner（ubuntu-latest）没有 CJK 字体时静默退化为
  `flutter_test` 方块字体，按 SimHei 度量校准的像素 / 懒加载断言随之失败。
  修复后测试与字体度量解耦：高级搜索 / 排序面板的 `ListView` 增加稳定 key，
  测试滚动面板自己的 `Scrollable`（不再 `find.byType(Scrollable).first/last`）；
  详情副行「已下载图标内联」用例改用加宽行面。新增 `KIKOE_TEST_SKIP_FONTS=1`
  复现 CI 字体环境、`KIKOE_TEST_FONT=<path>` 指定字体；找不到系统字体时打印告警。
- **台本文档错误态溢出**：读取失败文案较长时，`Center > Column` 在窄屏 / 大字号下
  触发 `RenderFlex overflowed`；错误态改为可滚动 `SingleChildScrollView`。

### Testing
- `flutter test` 在「加载系统字体」与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式下均
  通过（修复时 887 / 887；并入 ASR 回归后 893 / 893）；`flutter analyze` 0 issue。

## [Unreleased] - 2026-11-24（ASR 歌词主文件名点号修复）

### Fixed
- **ASR 歌词主文件名切分**：主文件名只在**最后一个点**之后、且后缀是可识别音频 /
  字幕扩展名时去掉，`foo.bar.mp3` 的歌词 key 为 `foo.bar`（不再被截成 `foo`）；
  归一化改为幂等，播放页与 ASR 侧对同一曲目得到相同 key，播放时能正常找到 ASR 字幕。
- **旧字幕自动迁移**：启动时按 `.asr.meta.json` 的 `trackTitle` 重新规范化旧 key，
  把 `<workId>-<旧 token>.asr.*` 迁移到正确前缀（中文 / 空格 token 同样支持）；
  修复 `foo` → `foo.bar` 迁移时新旧前缀互相包含、文件被叠成 `foo.bar.bar` 的边界。
## [0.1.0-alpha.12] - 2026-11-24

### Fixed
- **页面返回键层级错乱（播放页 / 图片预览）**：根因是 Android 预测式返回手势按
  `WidgetsBindingObserver` 注册顺序派发，AppShell 内部 Navigator 中压在播放页 /
  全屏图片预览下方的详情页会抢先处理手势——表现为「返回先弹播放页下面的页面，
  直到下层退回第一级才关闭播放页；图片预览返回也关不掉图集」。
- 新增 `lib/ui/navigation/app_back.dart` 统一返回键层级：根 Navigator 覆盖层
  （播放页 / 全屏图片预览 / 根级弹层）→ AppShell 内部页面（含页面自己的
  `PopScope`）→ 非首页标签切回首页 → 首页退出应用；下层页面不再抢先消费返回。
- AppShell 的返回拦截改为委托内部 Navigator 的 `maybePop`，首页全屏搜索预选框
  等页面级 `PopScope` 会优先收起，不再依赖 `homeSearchMode` 特判。
- 播放页顶栏返回 / 歌词页关闭键统一显式关闭根 Navigator 上的播放页；图片图集
  显式 `useRootNavigator: true`，返回键只关闭图集本身。

### Changed
- **临时禁用渐进式（预测式）返回动画**：`AndroidManifest.xml` 增加
  `android:enableOnBackInvokedCallback="false"`（Android 16 + targetSdk 36 默认
  开启）；Android 页面过渡从 `PredictiveBackPageTransitionsBuilder` 改回
  `ZoomPageTransitionsBuilder`。两者需同时恢复，恢复前先完成嵌套 Navigator 的
  手势目标路由处理并在 Android 16 设备复验。

### Tests
- 新增 `test/widget/back_navigation_test.dart`（10 用例）：配置守卫（Manifest
  开关 / 过渡构建器）、播放页与图片预览的系统返回、预测式手势消息、播放页内部
  队列收起、顶栏返回、内部页面逐级返回、标签切回首页、首页退出。
- `flutter analyze` 0 issue；`flutter test` **903 / 903** 通过。

### Verified
- **Android 16 / API 36 模拟器**（AVD `Medium_Phone_API_36.1`，1080×2400，手势导航，
  targetSdk 36）：系统返回手势逐级验证通过——详情页上压播放页返回只关播放页、
  播放页队列返回只收队列、播放页再返回留详情、详情返回回首页、首页返回退桌面、
  图集返回留详情；手势中无预测式/渐进式缩放预览。
- A/B 对照：旧包 `0.1.0-alpha.11+11` 在同一设备上可稳定复现原 bug（返回 #1 后
  播放页仍在、下方详情被弹；返回 #2 落到首页跳过详情），修复版同序列行为正确。

## [0.1.0-alpha.11] - 2026-11-19

### Changed
- **API Key 输入**：LLM 与百炼 ASR 的 API Key 弹窗改为普通单行文本（去掉
  `obscureText` 密码模式），支持长按粘贴；登录密码仍保持密码框。
- **设置页外观布局**：「主题模式」「主题色」改为标题一行、选项下一行；
  主题模式用可换行 ChoiceChip，主题色用 Wrap 色点，窄屏 / 大字体下不再把标题
  挤成竖列。
- **Index 通道命名**：用户可见的「哔哩哔哩 / B站」统一改为 **Index**（场景下拉、
  设置分区、测试连接文案）；模型尺寸 chips 只显示 2B / 9B / 35B-A3B，去掉
  「轻量 / 均衡 / 旗舰」说明。
- **首页搜索**：搜索框提示语统一为「搜索」。
- **档案页账号卡**：用户名下不再显示登录状态说明，改为显示当前服务器 Endpoint。
- **版本号规范**：按 Alpha 版本规则推进到 `0.1.0-alpha.11+11`；档案页脚改用
  标准短版本 `v0.1.0-alpha.11`；APK 命名改为 `kikoe-0.1.0-alpha.11+11.apk`。

### Documentation
- 新增根目录 `AGENTS.md`：汇总项目上下文、架构/功能/数据库/界面设计、API/安全、
  工程规范、测试门禁、文档地图与迭代历史。
- README / ARCHITECTURE / DB_SCHEMA / CONVENTIONS / PROJECT_MANAGEMENT /
  ROADMAP / QA 同步到当前版本；补充测试总数、APK 记录与 Index 文案。
- 确立强制文档契约：**每个会话每轮实时更新文档**，文档未更新视为本轮未完成
  （见 AGENTS.md §0.1 / §9、PROJECT_MANAGEMENT §6）。

## [Unreleased] - 2026-11-19（字幕整段翻译 / ASR 直链上传 / 详情状态图标）

### Changed
- **ASR 字幕翻译改为整段一次发送**：LLM 渠道不再按 20 行一批，全部待译行放入一次
  JSON 请求；哔哩哔哩渠道在方向可判定时使用 **Index-Nailong-2B**（262144 上下文、
  10 分钟超时、不限制 max_tokens）并明确要求全段人名 / 称谓 / 术语一致、等长同序、
  不合并/拆分；方向不支持或解析失败回退通用整段请求，再失败才逐行兜底。Bing 也
  支持整段一次请求。翻译结果仍逐行回填并写歌词缓存。
- **ASR 上传支持服务端公开直链**：ASMR One 等返回的 `mediaDownloadUrl` 若为跨域
  公开 CDN（如 `raw.kiko-play-niptan.one`）则直接写入百炼 `file_urls`，跳过手机下载、
  WAV 压缩与 OSS 上传；同源媒体 / 私网 / 相对地址仍走原上传流程。直链提交被立即
  拒绝时本次任务自动回退上传。
- **同主文件名 MP3 优先**：ASR 生成时在作品文件树中找同作品、同归一化主文件名的
  `.mp3`，有则作为上传源（同目录优先）；即使原 WAV 有公开直链也优先上传现成 MP3，
  避免下载/压缩整段 WAV。
- **详情页目录树状态图标**：音频文件有已生成 ASR 字幕时，副信息行在合并字幕后显示
  小波形图标（Tooltip「已有 ASR 字幕」，按生效音频范围判断）；「已下载」图标从行尾
  移入副信息行内联，跟随文字换行，下载中转圈/失败仍保留。

## [Unreleased] - 2026-11-19（ASR 歌词行处理）

### Changed
- **ASR 歌词行尾清理**：每行末尾的句号 / 逗号 / 顿号（含 ASCII `,` / `.`）自动去掉；
  正文内部标点保留。
- **拆分断点**：弱标点（逗号 / 顿号 / 分号 / 冒号）不再作为断行依据；即使超过单行长度
  上限也按长度断，避免为了「踩标点」把长句切成碎片。句末强标点仍只在达到软断阈值后
  才断行。
- **默认行长提高**：单行最大长度默认由 24 提高到 **48** 加权单位（设置可选 32–72；
  旧版默认 24 会在启动时一次性迁移到 48，之后用户设置保留）。
- **短行合并**：拆分后低于最小行长、且间隔允许的行会并入相邻长行，减少「嗯。」这类
  过短歌词行；跨大段静音仍保留分行。
- ASR 译文行同样清理行末标点，避免中文译文每行以句号 / 逗号结尾。

## [Unreleased] - 2026-11-19（设置 / 档案重构、播放菜单与文档 / 文件树打磨）

### Changed
- **设置页重做**：改为单页紧凑分组（账号与服务器 / 外观 / 播放 / 歌词 / 翻译 / 下载 / ASR / 存储 / 关于），
  分区标题带小圆角图标、卡片 18dp 圆角 + 细分割线；**删除几乎所有灰色说明文字**，状态/数值改放行尾；
  账号与服务器合并为一张紧凑卡片（登录状态 / 服务器 / 测试连接 / 退出登录）。
- **档案页重做**：紧凑账号卡 → 一行统计（收听时长 / 播放次数 / 收藏 / 已下载作品）→「我的内容」分组
  （下载管理 / ASR 任务 / 本地内容 / 导出 / 导入，行尾数量）→「数据」（存储占用 + 清理缓存）→
  详细设置入口与版本页脚；移除冗长「云端 / 统计 / 数据」说明与巨型设置卡。
- **图片翻译面板**：删除模型尺寸 chips、目标语言文案与说明性段落；模型/语言统一在「设置 → 翻译」选择。
- **播放页菜单**：
  - 「定时关闭」更名 **睡眠模式**；面板改为与「选择字幕」同款暗色玻璃底部弹层，预设时长改三列胶囊、
    操作精简、去掉冗长说明。
  - 「播放标记」列表不再独占/替换播放页主体，改为同款暗色玻璃底部弹层（最大 72% 高度），
    保留导出 / 清除 / 重命名 / 删除 / 跳转。
  - 队列页 ↔ 播放主体切换增加淡入 + 轻滑入 **AnimatedSwitcher** 过渡；本地播放列表详情页增加
    淡入 + 右侧滑入路由动画。
- **文档查看**：去掉「台本 / 文本文档 · 编码：xxx」副信息行，标题行与正文重新排版（Scrollbar +
  可选中文本、1.75 行高、舒适边距）；台本/文档翻译**整篇一次请求、不再分块或按 30000 字符截断**。
- **详情页**：点击社团 / 声优 pill 也回到首页并以 `$circle:` / `$va:` 展示搜索结果页（标签点击保持）。
- **文件树缩进**：根目录项为 0 层；最深可见层级 ≤3 时保持固定 30dp 缩进；>3 时改为相对缩进
  （每级 = 3×30/最深递归层数，最深处绝对缩进恒 90dp），展开/收起时 180ms 平滑动画。
### Added
- 文档翻译（哔哩哔哩渠道）使用 **Index-Nailong-2B** 长文档模型：262144 token 上下文、整篇生成，
  按官方模板自动选择 ja→zh / en→zh / zh→en / zh→ja；不支持语向自动回退普通模型。
- 详情页社团 / 声优搜索跳转测试；文件树深缩进公式/动画测试；睡眠模式与标记玻璃弹层测试；文档查看器测试。

## [Unreleased] - 2026-11-19（首页随机刷新 + 底部浮动胶囊）

### Fixed
- **随机排序下拉刷新不重新随机**：控制器生命周期内 seed 固定（用于翻页稳定），
  直接 refresh 会拿到同一页，表现为「刷新没反应」。现下拉刷新时**重新生成 seed
  并重载第 1 页**（`random` / `betterRandom`），普通排序仍直接刷新。

### Changed
- 首页信息流「数据源 / 排序」与「随心听」从信息流内部工具条改为**页面底部左右的
  浮动胶囊**：左下选择数据源 / 排序，右下随心听；半透明玻璃底 + 细描边，不随
  信息流滚动；搜索预选框 / 搜索结果打开时自动隐藏；窄屏下文案省略不溢出，列表
  底部留出安全区避免被胶囊压住。点击区域与原来的 `feed-sort-button` /
  `feed-shuffle` key 保持一致。

## [Unreleased] - 2026-11-19（作品卡片编号 / 日期字号一致性修复）

### Fixed
- **作品卡片「编号 + 日期」两段文字大小不一致**：旧实现让两侧各自 `FittedBox`
  缩放，日期较短不缩、编号较长被缩小，导致同一行字号一大一小。现改为：
  - 以「编号最大长度 `RJ00000000`（左对齐）+ 日期最大长度 `0000-00-00`
    （右对齐）」为布局样本，结合实际文本与运行字体测宽；
  - 两侧分配等宽槽位，**共用同一个最终字号**（编号贴左、日期贴右）；
  - 基础辅助字号 11sp，仍受系统字号影响但上限 1.2×；系统字号变大 / 字体变宽
    / 卡片变窄时两侧**一起等比缩小**，不换行、不省略号截断、不互相挤压；
  - 回归：`work_card_test` 新增不同卡片宽度（100–177dp）× 系统字号
    （1.0–3.0×）下两侧最终字号完全一致、样式/颜色/行高一致、不超 1.2× 的断言。

## [Unreleased] - 2026-11-18（第二十五轮：ASR 歌词 / 字幕打磨）

### Changed
- **ASR 歌词按「主文件名」归属**：去掉扩展名并归一化（大小写 / 空白）后的主文件名即歌词
  key，`mp3 / wav / flac` 等同主文件名不同后缀的音频共用同一份 LRC / SRT / 元数据 /
  原始识别数据；旧版按曲目 hash 存的文件在启动时自动迁移到新命名（含 meta 内路径）。
- **ASR 长句自动拆分**：生成后按 API 返回的字/词级时间戳、标点（句末强标点优先、逗号等弱
  标点仅在超长时断）、词间静音间隔（≥600ms）与「单行最大长度」自动拆成多行；拆分器纯
  Dart（`AsrLineSplitter`），开启后 LRC / SRT 行更短、更接近歌词；设置页新增「长句自动
  拆分」「单行最大长度」（16–40 个加权单位，默认 24）与「WAV 上传前压缩为 MP3」开关。
- **WAV 上传前本地压缩**：ASR 上传若源音频是 `.wav`，先在本地流式压缩为 MP3（纯 Dart
  Shine 编码器，后台 isolate，可取消、显示进度），再上传以节省时间与流量；压缩失败或
  压缩后体积不降反增时自动回退上传原文件。
- **ASR 完成统计**：任务卡/完成弹层显示是否保留原始数据；自动保存时同时写入
  `.asr.raw.json.gz`（原始返回 JSON，保留字级时间戳），供之后编辑微调。
- **字幕文件管理入口**：资料库右上角新增「字幕文件」按钮（`subtitles` 图标）；「ASR 任务」
  页已完成任务新增「导出」「编辑」入口。播放页/生成面板不再提供「复制 SRT」，只保留一句
  引导文案（导出与编辑统一放在任务列表 / 字幕文件页），避免播放页出现导出功能。

### Added
- **已生成字幕管理页**（资料库右上角）：进行中任务进度（可取消）+ 已完成字幕列表（来源
  ASR 生成 / 导入、语言、句数、原始数据 / 已编辑标记、生效范围、更新时间）；条目的
  更多菜单支持导出（LRC / SRT / 原始 JSON）、编辑、生效音频范围、导入替换、打开作品、
  删除字幕。
- **导入歌词**：生成面板与字幕管理页均支持从「同作品已有 ASR 字幕（同主文件名变种 /
  其它曲目）」「本地文件（LRC / SRT / VTT / TXT / ASR 原始 JSON）」「剪贴板」导入，
  覆盖前二次确认；导入结果进入任务列表与字幕管理（来源显示「导入 · 文件 xxx」）。
- **字幕编辑页**：逐行编辑文本与起止时间（秒，可带小数）、添加 / 删除 / 与下一行合并、
  按当前文本重新拆分（可选行长）、从原始返回数据恢复、查看与编辑原始 JSON 后重新生成；
  保存写回 LRC / SRT / meta 并标记「已编辑」，原始数据始终保留。
- **生效音频范围**：同一主文件名可能存在多个音频变种（不同后缀 / 目录），默认全部共享；
  管理页可按作品文件树勾选只让部分音频生效（全部勾选 = 不限制，之后新增变种也生效）。
- **文件导入 / 导出通道**：Android 通过 SAF 系统「打开 / 另存为」界面读写（无需存储
  权限，`kikoe/file_transfer` 通道）；桌面等平台导出兜底写入应用 `exports/` 目录。
  LRC/SRT 导出使用 `application/octet-stream`，避免系统改写扩展名（如 `.lrc` → `.lrc.txt`）。
- 测试：主文件名 key / 旧缓存迁移 / 原始数据 gzip / 生效范围、长句拆分器、WAV→MP3
  编码器、导入导出通道、字幕管理页 / 编辑页 / 任务列表导出入口等回归用例。

### Fixed
- 修复旧版 ASR 任务恢复时仍按曲目 hash 查找字幕导致列表不显示的问题（统一迁移后重建
  路径与字幕列表）。
- 修复字幕列表扫描期间重复刷新可能拿到旧结果的问题（变更后标记 dirty，刷新等待在跑
  的任务并重新扫描）。
- 修复导出 LRC / SRT 时被系统文件选择器追加 `.txt` 的问题。

## [Unreleased] - 2026-11-18（资料库 / 收藏与歌单整理）

### Changed
- **首页信息流**：移除「仅字幕」开关；排序的「顺序 / 倒序」合并为单个字段项（每字段一行，选中行右侧
  提供升序 / 降序切换）；**热门作品 / 推荐作品**不再作为横向区块，改为信息流数据源进入首页排序面板
  （最新作品 / 热门作品 / 推荐作品），选中后信息流直接展示对应接口数据并支持分页；删除设置页
  「个性化推荐」分组。
- **收藏页范围 = 我的评价 / 歌单 / 五个进度（同一行 chips）**：**我的评价**走 `GET /api/review`
  （五个进度想听 / 在听 / 听过 / 重听 / 搁置保持原样），统一 masonry 卡片流；**歌单**为账号播放列表，
  **沿用原收藏页样式**（标题 + 下拉菜单切换 / 新建 / 重命名 / 删除 + 作品卡片流），系统歌单显示为
  「我标记的 / 我喜欢的」；移除本地收藏夹入口。
- **「播放列表」Tab 保持原「专门播放列表」样式**：仅包含本地文件顺序表（新建 / 重命名 / 删除 /
  可拖拽排序），账号歌单不进入该页，两者彻底区分。
- **详情页收藏按钮语义**：点击 = 自动把进度标记为「在听」（再次点击取消），长按 = 选择加入账号
  播放列表 / 本地歌单；播放页收藏按钮同步该语义；五个进度选项与评价面板保持原样。
- **作品列表样式统一**：资料库内收藏 / 播放列表详情 / 历史等任何作品列表都使用 `WorkCard`
  masonry 卡片流，不再使用特殊列表行。
- **专辑模式**：默认列表不再显示「1. / 2.」序号（命名播放列表保留序号）；默认列表行高与命名列表一致。
- **详情文件树**：已展开与未展开的文件夹图标使用同一颜色（`onSurfaceVariant`）。
- **应用启动图标**：背景由深粉 `#8A4A64` 改为浅粉 `#F8BBD0`，图形保持白色；继续使用 Material You
  自适应图标（108dp 前景 / 66dp safe zone / monochrome 层），iOS / Windows 同源生成。

### Added
- **账号播放列表 API / 状态**：`get-playlists`、`get-playlist-works`、`create-playlist`、
  `edit-playlist-metadata`、`delete-playlist`、`add/remove-works-to/from-playlist`、
  `get-work-exist-status-in-my-playlists`；新增 `ServerPlaylist`、`ServerPlaylistsState`、
  播放列表详情（卡片流）页与作品「加入播放列表」底部面板。
- 测试：资料库收藏页卡片流 / 账号播放列表新建与详情 / 本地歌单 / 收藏按钮「在听」语义等回归用例。

### Fixed
- 修复账号歌单为空时在「正在加载」与「歌单还是空的」之间反复跳动（不再根据空作品列表重复调度加载）；
  歌单数量小字改为贴右显示，并与歌单名垂直居中对齐。

## [Unreleased] - 2026-11-18（第二十三轮）

对齐 asmr.one 官方前端的「首页排序 / 搜索 / 列表内容获取 / 收藏·评价·进度列表」逻辑。

### Added
- **首页信息流工具条**：排序预设（14 种，把「字段 + 方向」合并为一项，与 asmr.one 作品页一致）、
  **仅字幕**开关、**随心听**按钮；默认排序改为 asmr.one 的 **「最新收录」`create_date desc`**，
  信息流排序会写入设置并持久化。
- **首页「热门作品 / 推荐作品」横向区块**（对应 asmr.one 首页 swiper）：分别走
  `POST /api/recommender/popular` 与 `POST /api/recommender/recommend-for-user`，默认开启；
  推荐前 3 条与热门前 3 条相同则隐藏推荐；设置页新增「个性化推荐」分组（显示热门作品 /
  显示推荐作品）。
- **随心听**：`order=betterRandom` 取一条作品直接打开详情（失败回退 `order=random`）。
- **搜索增强**：筛选面板与高级搜索的排序统一为 14 种预设；高级搜索新增 **评分下限 / 销量下限 /
  价格下限 / 时长下限 / 年龄分级 / 语言** 的 DSL 筛选（`$rate:` `$sell:` `$price:` `$duration:`
  `$age:` `$lang:`，取值与 `20m/30m/…/1.2h` 单位按 asmr.one）；关键词 >500 字符时改用
  `POST /api/search/`；GET 搜索恒带 `includeTranslationWorks=true`；随机排序携带固定 `seed`（0–99）。
- **作品详情「我的评价 / 标记进度」**（对应 asmr.one WriteReview + 进度菜单）：操作行新增评价圆按钮，
  面板可设置 **1–5 星评分**（再次点击当前星级取消）、**五种进度**（想听 / 在听 / 听过 / 重听 / 搁置）、
  **评价文字**（≤500 字），支持**删除评价**（二次确认，同时移除本地收藏）；详情头部显示「我的评分 /
  进度」；未登录时提示先登录。
- **资料库收藏页「范围」切换**：本地收藏 / 收藏夹之外，登录后可直接浏览服务端
  `GET /api/review` 的 **我的评价** 与 **我的进度**（想听 / 在听 / 听过 / 重听 / 搁置）；支持
  7 种排序（标记时间 / 评价 / 发布时间 / 评论数量 / 售出数量 / 全年龄新作 / 18禁新作）、下拉刷新、
  滚动分页与条目内编辑；未登录显示登录提示，空列表按 asmr.one 文案提示。
- **API / 模型**：`fetchPopularWorks`、`fetchRecommendations(subtitleOnly)`、
  `fetchMyReviews(order/sort)`、`putReview(replaceAll)`（整体覆盖语义）、`Work.progress`、
  `ReviewProgress`、`WorkSortOption` / `workSortOptions`、`RemoteReview.copyWith`、
  `UserReviewSnapshot`、`UserReviewsState`；作品列表默认 `pageSize` 由 24 改为 **20**（与 asmr.one 一致）。
- 文档：新增 [docs/asmrone-frontend-logic.md](docs/asmrone-frontend-logic.md)（官方前端页面逻辑：
  路由、首页排序 / 热门推荐、搜索 DSL、收藏页评价与进度、播放列表），并列出与
  `docs/asmrone-endpoints.md` 的增补 / 纠正项。
- **详情文件树目录展开 / 收起动画**：改用 `SliverAnimatedList`，只对展开 / 收起时新增或移除的
  连续行区间做 `SizeTransition + FadeTransition` 动画（180ms，`easeOutCubic`），未变化的行不重建，
  保留按需构建（大树不一次性构建全部行）。
- 测试：新增 `api_reviews`（7）、`user_reviews_state`（10）、`work_review_sheet`（4）、
  `library_review_lists`（6）等用例，首页 / 搜索 / 工具条 / 卡片 / 文件树测试同步更新；全仓
  **745** 用例通过。

### Changed
- 首页信息流默认排序由「发售日期倒序」改为「最新收录」（`create_date desc`）；设置默认值同步。
- 收藏页排序映射与 asmr.one 对齐：`updated_at` / `userRating` / `release` / `review_count` /
  `dl_count` / `nsfw asc`（全年龄新作）/ `nsfw desc`（18禁新作）。
- 作品排序枚举新增「我的评价 / RJ号 / 年龄分级」三种字段，共 11 种 `WorkOrder`。
- **详情文件树目录行**：标题字重 w400 → **w600**（高于文件行 w500，层级更清晰）；
  文件夹图标与名称间距 **4 → 10dp**，每层缩进步长同步 **24 → 30dp**
  （子项标题仍与父文件夹名左对齐，图片行缩略图同样对齐）。

### Fixed
- 首页筛选面板 / 高级搜索不再显示随机排序下无意义的升 / 降序控件（改为排序预设）。
- 收藏同步等增量写入只发送非空字段，避免覆盖用户已有评分 / 评论（评价面板保存才使用整体覆盖）。
- **作品卡片「编号 + 发布日期」行在系统超大字号或窄卡片下相撞 / 截断**：该行改为硬约束
  `_WorkCardMetaLine` —— 辅助小字缩放封顶 **1.2×**（`MediaQuery.withClampedTextScaling`），
  编号与日期各占一半可用宽度、超宽时 `FittedBox(scaleDown)` 等比缩小，保持「编号贴左、
  日期贴右」且**永远单行、不换行、不省略、不重叠**；新增 2.5× / 3.0× 字号与 120dp 窄卡片回归测试。
- **暗色模式下作品卡片标签与卡片背景融合**：`_Pill` 统一通过 `AppSurfaces.pillTint` 提亮一档
  并补 0.8dp `outlineVariant` 细描边（覆盖普通标签 / 全年龄 / R18 / 中文字幕 / 社团 / 声优）；
  浅色模式保持原无描边样式。

## [Unreleased] - 2026-11-18（第二十二轮）

新增哔哩哔哩 Index-Translate 免费翻译渠道与作品图片翻译。

### Added
- **哔哩哔哩 Index-Translate 免费翻译渠道**（`https://index-translate.bilibili.com/v1`，OpenAI Chat
  Completions 兼容、**无需鉴权**）：支持文本 / 歌词批量翻译，请求带官方 `User-Agent` 与
  `chat_template_kwargs: {enable_thinking: false}`（抑制思维链），`temperature=0`，超时 / 429 / 5xx
  自动重试一次；可选 **`Index-Translate-2B` / `9B` / `35B-A3B` 三档模型尺寸**（默认 9B 均衡），
  设置页新增「哔哩哔哩免费通道」与模型尺寸 chips。
- **图片翻译场景与作品图片视觉翻译**：全屏图集右上角新增翻译按钮，在图片预览旁打开**内嵌并列面板**
  （竖屏图片在上 / 译文在下，横屏图片在左 / 译文在右，非弹窗 / 非底部弹层）；图片仍可缩放、拖动、
  左右翻页，译文可独立滚动；切换图片自动翻译当前页、切换模型尺寸立即重译；支持复制 / 重新翻译，
  无文字图片显示「图片中没有检测到可翻译的文字」。图片在本地按最长边 1600px 缩放 / 压缩后以
  base64 data URL 上传，使用官方视觉接口（无外部 OCR）。
- `KikoeruApi.fetchBytes`：二进制媒体下载（图片翻译读取原图；20 MB 上限、401/404 错误映射）；
  第三方 CDN 通过 `kikoe_skip_auth` 标记跳过鉴权头注入，避免 token 泄漏。
- 测试：新增 `translation_bilibili_client_test`（27）、`translation_image_test`（5）、
  `translation_image_panel_test`（5）、`image_gallery_translation_test`（1）；控制器 / 设置 /
  API 测试补充三渠道路由、模型尺寸缓存 key、图片翻译缓存与并列面板断言。

### Changed
- 翻译渠道选择由「LLM / Bing」扩展为「LLM / Bing / B站」；状态行显示 Bing / B站 各自可用场景数；
  「测试连接」同时探测 LLM（已配置时）、Bing 与哔哩哔哩三个渠道。
- 「图片翻译」场景默认使用哔哩哔哩视觉渠道（无需 Key 即可使用）；场景渠道下拉在该场景只提供 B站。
- 文档场景翻译的前置判断改为按场景可用性（避免图片翻译免费渠道让「翻译服务未配置」提示失效）。
- 图片翻译提示词收紧为「只输出文字译文、按阅读顺序逐行、不描述画面、不重复、无文字输出 NO_TEXT」，
  避免视觉模型对插画输出画面描述或拒答。

### Fixed
- 图片翻译面板展开 / 收起会改变图集 PageView 视口高度，部分机型页码与图片会错位到相邻页；
  面板开关后帧末校准回当前页（收起解析图与页码一致）。
- 工作图片为第三方 CDN（如 `raw.kiko-play-niptan.one`）时，图片字节下载不再携带服务器 token。

## [Unreleased] - 2026-11-17（第二十一轮）

细节修复。

### Fixed
- **迷你播放器跑马灯偶发失效、文字越界**：`MarqueeText` 现在无论静态兜底还是动画未就绪都套
  `ClipRect` 裁切；父级首帧尺寸为 0 / 后置为有界宽度时会重试测量并自动启动滚动；文本、样式或
  文字缩放变化会重新测量；动画重建改用 `TickerProviderStateMixin`，避免多次创建 ticker 抛异常。
- 详情页副信息行「子文件夹数量」小图标改回**实心** `Icons.folder_rounded`（仍排在最后）。
- 资料库底部浮动切换胶囊：不再经过 `GlassContainer`（模糊不可用时会回退成接近不透明的硬背景
  卡片），改为**始终 `BackdropFilter` 模糊 + 半透明着色 + 细描边、无阴影**；列表/网格底部留白
  调整为小于胶囊高度，滚动到底时最后一行会部分位于胶囊之后，形成「浮在内容上」的效果。

### Changed
- 歌词页标题区**移除封面缩略图**（作品名/文件名仍完整换行、不跑马灯）。

## [Unreleased] - 2026-11-17（第二十轮）

细节打磨（详情 / 歌词 / 跑马灯 / 搜索跳转 / 资料库）。

### Changed
- 详情页：**只常驻返回/更多行**，滚动时背景从透明平滑淡入（有过渡），下方不再画分割线；
  封面/标题/评分/标签/操作行/文件列表统一随页面滚动；标题字号 17sp → 16sp。
- 详情页点击作品标签改为**回到首页并展示标准搜索结果页**（搜索卡片显示可删除的标签 token，
  不再打开单独的标签作品列表页）。
- 文件树：分隔线长度取相邻两行中**较浅层级**（线更长、能盖住上下两行）；文件夹行复用文件行
  的行距/对齐（前置文件夹图标垂直居中），文字字重更轻；副信息行各项统一 `·` 分隔（字幕前也
  有），合并字幕扩展名由 `.vtt` 改为 `vtt`。
- 歌词页：第一行作品名也不再跑马灯（完整换行），标题区**左侧新增封面缩略图**。
- 跑马灯：**停靠时隐藏左侧渐隐**（避免起始字符变淡），默认停顿时间 2s → 3s。
- 资料库底部浮动切换去掉阴影（保留毛玻璃与描边）。

## [Unreleased] - 2026-11-17（第十九轮）

详情 / 播放 / 资料库 / 搜索页打磨。

### Changed
- 详情页：返回/更多行 + 封面 + 标题改为**顶部固定常驻**，评分/标签/操作行/文件列表在下方滚动；
  图片文件行首增加 40dp 预览缩略图；文件夹开合改用 folder / folder_open 图标（去掉箭头）；
  文件夹副行概览中「子文件夹数量」改用空心文件夹图标并排在最后；主文件名行（大/重/深）与副信息行
  （小/浅）分级；目录行播放键改为无外圈 `play_arrow`；列表行距收紧；分隔线缩进取相邻两行更深层级；
  音频副行顺序改为 时长 → 大小 → `.vtt`；**点击标签跳转到该标签的搜索结果**。
- 播放页：歌词页第二行文件名字号加大到 16-17sp / w600 并完整换行显示（不再单行跑马灯）；播放队列
  移除「长按拖动排序」提示文字（拖动功能保留）。
- 资料库：收藏 / 播放列表 / 历史切换改为**底部浮动常驻胶囊**（毛玻璃 + 阴影，AppBar 不再占用，
  内容底部留白防遮挡）。
- 搜索页：全屏预选框在显示联想内容时**同时展示搜索历史**（历史区位于联想下方，可点击/左滑删除）。

## [Unreleased] - 2026-11-17（第十八轮）

收藏同步修复 + 首页/详情/播放/设置改造。

### Fixed
- **收藏同步 / 资料库下拉刷新恒失败**：Android 14+ SQLite 将 `PRAGMA journal_mode = WAL`
  判定为返回行的查询，经 `execSQL` 执行抛错并导致数据库整体打不开，所有落库失败；
  `AppDatabase.onConfigure` 改为 `execute` 失败时 `rawQuery` 兜底、PRAGMA 失败不阻塞打开。
- 收藏同步只拉取 `filter=marked`（`/api/review` 是「进度 + 评分 + 收藏」混合列表，
  旧逻辑把收听进度也当收藏导入）。

### Changed
- 收藏同步改为**自动、静默**（启动 / 回到前台 / 下拉刷新，成功 5 分钟冷却）；移除档案页
  「立即同步」与资料库同步按钮，失败不再弹 SnackBar，仅右上角显示离线云图标（可点击重试）。
- 首页移除「热门 / 推荐」，只保留「最新」单列流；筛选面板 / 分类页 / 高级搜索新增
  **随机 / 更好随机**排序（随机时隐藏升/降序）。
- 作品卡片：无阴影 + 1px 淡描边、圆角 12、标题 13sp；去掉评分/销量；编号与日期同一行
  （编号左对齐、日期右对齐）；社团改为带组/社团小图标的灰字；封面不再叠加编号/日期徽章；
  网格上下左右间距统一 12dp。
- 详情页：操作行（播放全部/下载/收藏）移到标签下方；取消固定头部，整页一起滚动；
  标题 14sp → 17sp；文件树去掉引导线与文件前置大图标（**副行小图标保留**），图片与普通
  文件同样式；点击任意目录（含根目录）音频时队列 = 该目录全部直接音频。
- 播放页：封面页顶栏去标题；歌词页顶部两行标题（作品名在上/文件名在下）随歌词层切换，
  歌词页无封面；删除「回到跟随」按钮，改为 4 秒无操作自动跟随；有/无歌词封面同宽、
  有歌词时封面-标题留白、无歌词标题行上下留白均衡；更多菜单去除全屏模糊；队列同作品不
  重复作品名、支持长按拖动排序、移除「清空」按钮。
- 迷你播放器：第一行曲名强制单行跑马灯，`MarqueeText` 支持左右边缘淡出淡入。
- 设置页：整体降密度、缩短说明、允许换行；卡片内不再逐行画分割线，ListTile 上下对称且
  标题块垂直居中；翻译渠道「DeepSeek」改名 **LLM**，Endpoint 可自由填写任意 OpenAI Chat
  Completions 兼容地址（默认 DeepSeek），思考等级改为文本框（默认 `none`）；删除阿里云
  百炼 ASR 敏感词开关（内部固定关闭）。

### Tests
- `flutter test` 643 / 643；53 个测试文件。新增 `work_card_test`、
  `cloud_sync_status_icon_test`，并更新详情/播放/首页/设置/同步相关断言。

## [0.1.0-alpha.10] - 2026-11-04

歌词预览拆分与可访问性收尾（build 10，展示名仍为 **Alpha 0.1.0**）。

### Changed
- 歌词预览（纵深滚动、渐变遮罩、当前句高亮）拆至
  `lib/ui/player/player_lyrics_preview.dart`（`PlayerLyricsPreview`）。
- `player_page.dart`：2,559 → 约 2,360 行；累计 3,129 → 2,360（-769）。
- 播放封面增加图片语义标签「播放封面」（`Semantics(image: true)`）。

### Tests
- `player_page_test` 新增封面语义断言（38 → 39 用例）。

## [0.1.0-alpha.9] - 2026-11-04

播放页封面与译名组件拆分（build 9，展示名仍为 **Alpha 0.1.0**）。

### Changed
- 背景模糊层、封面区、封面图拆至 `lib/ui/player/player_cover_area.dart`
  （`PlayerBackground` / `PlayerCoverArea`）。
- 「译文优先」标题文本拆至 `lib/ui/player/player_translated_text.dart`
  （`PlayerTranslatedText`），供播放页与后续队列组件复用。
- `player_page.dart`：2,790 → 约 2,560 行。

## [0.1.0-alpha.8] - 2026-11-04

队列拆分收尾与装配测试（build 8，展示名仍为 **Alpha 0.1.0**）。

### Changed
- 队列列表（空态 / 标题 / 清空 / 曲目行）拆至 `lib/ui/player/player_queue_list.dart`
  （`PlayerQueueList`）；`player_page.dart` 降至约 2,790 行。

### Added
- `test/app_services_test.dart`：真实装配 `AppServices.bootstrap()`（临时目录 + 内存模板），
  验证默认匿名、API 与设置同步、服务器地址恢复、各 store 初始化，不触发网络。

## [0.1.0-alpha.7] - 2026-11-04

播放页继续拆分与发布自动化（build 7，展示名仍为 **Alpha 0.1.0**）。

### Changed
- 播放队列单行拆至 `lib/ui/player/player_queue_item.dart`（`PlayerQueueItem`），
  `player_page.dart` 进一步降至约 2,860 行。
- 新增手动发布流水线 `.github/workflows/release.yml`：版本一致性校验、analyze/test、
  可选签名 secrets、Release APK 构建、SHA256 与 artifact 上传。
- `docs/PROJECT_MANAGEMENT.md` 补充 CI 发布说明；明确备份边界：下载清单与 ASR 任务
  引用设备本地路径，**有意不导出**。

## [0.1.0-alpha.6] - 2026-11-04

网络恢复与播放页拆分（build 6，展示名仍为 **Alpha 0.1.0**）。

### Added
- **Wi-Fi 恢复自动重试**：`DownloadsState` 监听网络变化，Wi-Fi/以太网恢复后仅自动重试
  因「仅 Wi-Fi」失败的任务，不打扰用户手动暂停的下载。
- ASR 结果落盘后校验 SRT 文件存在，`srtPath` 仅在文件真实存在时返回。

### Changed
- 播放页拆分：拖动进度覆盖层与刻度尺 painter 移至
  `lib/ui/player/player_scrub_overlay.dart`（`PlayerScrubOverlay` / `PlayerScrubRulerPainter`），
  `player_page.dart` 由 3,129 行降至 2,947 行。

### Tests
- `downloads_engine_test` 新增 Wi-Fi 恢复自动重试用例。

## [0.1.0-alpha.5] - 2026-11-04

网络策略与任务恢复迭代（build 5，展示名仍为 **Alpha 0.1.0**）。

### Added
- **仅 Wi-Fi 下载**：设置项 `wifiOnlyDownloads`；下载前通过 `connectivity_plus` 检测
  Wi-Fi/以太网，移动网络下任务停止并提示，连接 Wi-Fi 后重试继续。
- **ASR 失败续轮询**：失败/取消但已拿到远端 `taskId` 的任务，再次生成时复用
  `resumeFiletrans` 继续查询，不再重新上传整段音频。
- 封面图片语义标签（`${work.title} 封面`），辅助读屏。

### Changed
- 新增依赖 `connectivity_plus: ^6.1.4`；Windows/Linux/Android/iOS 插件注册自动更新。
- 下载设置新增「仅 Wi-Fi 下载」开关。

### Tests
- `downloads_engine_test` 新增 Wi-Fi 限制用例；`asr_state_test` 新增失败续轮询用例；
  `work_cover_test` 新增语义标签断言。

## [0.1.0-alpha.4] - 2026-11-04

数据与工程规范迭代（build 4，展示名仍为 **Alpha 0.1.0**）。

### Added
- **统一备份服务** `BackupService`（schema v2）：收藏 / 歌单 / 历史 / 标记 / 设置一次导出；
  导入为合并语义，自动去重，跳过服务器地址与凭据字段；非法/过新版本给出可读错误。
- **下载配额**：设置项 `downloadLimitMb`（0 = 不限制），下载前按 `downloads` 目录实际占用
  预检，超限任务失败并提示可操作的清理/调整建议。
- `test/backup_service_test.dart`（导出字段、合并去重、设置过滤、错误处理）。

### Changed
- 档案页导出/导入改用 `BackupService`，文案与文件命名同步（`kikoe-backup-*.json`）。
- 删除死代码：`HomeFeedState`、`JsonFileStore`、`AppTheme.build`、`AppColors.of`、
  已废弃的 `cover_image.dart`。
- 下载设置新增「下载配额」下拉。

## [0.1.0-alpha.3] - 2026-11-04

安全与体验迭代（build 3，展示名仍为 **Alpha 0.1.0**）。

### Security
- **token 退出 URL**：`resolveMediaUrl` 不再拼接 `?token=`；封面、字幕、播放、下载、流缓存
  全部改为 `Authorization` header。
- **同源才带鉴权**：新增 `KikoeruApi.authHeadersFor(url)`，第三方 CDN（封面/媒体直链）绝不
  携带 token，避免凭据泄漏。
- 通知栏封面通过 `MediaItem.artHeaders` 同源附带授权。

### Fixed
- **系统返回键行为**：播放页内层（标记 / 队列 / 歌词）优先关闭，再退出播放页；
  `lyrics-close` 仍直接退出播放页。对应测试同步更新。
- 启动时清理无任务引用的陈旧 `.part` 与过期 manifest `.tmp`（保留近期文件）。

### Changed
- 封面解码按实际显示宽度传 `memCacheWidth`，比例探测限制 `maxWidth: 512`，降低网格
  首屏内存与解码开销。
- 删除未使用的 `cover_image.dart` 组件。

## [Unreleased]

### Planned
- token 退出 URL、媒体鉴权改为 header（需同步改造封面/播放）
- 备份覆盖设置/标记/ASR 任务
- 下载配额与「仅 Wi-Fi」开关
- 播放页按区域拆分，消除整页高频重建

## [0.1.0-alpha.2] - 2026-11-04

可靠性迭代（build 2，展示名仍为 **Alpha 0.1.0**）：集中修复下载/ASR/播放/收藏同步的
数据安全与竞态问题，并补充回归测试。

### Fixed
- **下载 manifest 并发覆盖**：按 workId 串行化「读-改-写」，多曲目同时完成不再丢条目。
- **manifest 写入非原子**：改为临时文件 + `.bak` 备份替换；主文件缺失时自动从 `.bak`/`.tmp`
  恢复并写回。恢复时校验文件大小，截断文件不再被当作“已下载”。
- **重启恢复误删文件**：长度不符的文件改为改名隔离（`.corrupt-<ts>`），不再直接删除；
  `.part` 已满时收尾并补写 manifest，避免孤儿文件。
- **失败任务残留 `.part`**：清除失败记录时同步清理临时文件。
- **ASR 轮询无限等待**：增加 6 小时总超时、连续错误上限 5 次与指数退避（2s→60s）；
  鉴权/参数错误不重试。
- **ASR 取消用错 provider**：按任务模型判断 DashScope，并在中途切换 provider 后仍取消远端任务。
- **ASR 自动保存被忽略**：文件转写路径现在遵守 `asrAutoSave`，关闭时不写字幕文件。
- **播放完成判定依赖 `playing`**：以“完成事件前的播放意图”决定是否连播/循环，避免自动
  连播静默失效。
- **模拟模式播到结尾后无法重播**：再次播放会先归零，不再立即再次 completed。
- **删除当前曲目时历史记错曲目**：先按被删曲目记录历史，再切到下一首。
- **收藏同步分页上限过低**：从 20 页提升到 200 页（约 1 万条），并向云端回传评分。
- **播放页每帧新建 ThemeData**：沉浸式暗色主题按基础 ColorScheme 缓存。

### Added
- `test/db_test.dart`、`test/player_controller_sim_test.dart`；
  下载并发/备份恢复、ASR 退避/错误分类、播放连播/重播/删曲历史等回归用例。

## [0.1.0-alpha.1] - 2026-11-04

首个闭门 Alpha 构建（展示名 **Alpha 0.1.0**，build 1）。
本轮以「可维护的地基」为目标，不新增用户功能。

### Added
- **SQLite 数据层**：`AppDatabase`（schema v1，WAL）与文档表；
  `CollectionDao` / `MarkerDao` / `SearchHistoryDao`；全部原 JSON 文件存储迁移入库。
- **Agent 规范文档**：`AGENTS.md`、`docs/ARCHITECTURE.md`、`docs/CONVENTIONS.md`、
  `docs/DB_SCHEMA.md`、`docs/PROJECT_MANAGEMENT.md`、`docs/ROADMAP.md`。
- **版本与发布管理**：版本单一来源 + `test/version_consistency_test.dart`；
  `CHANGELOG.md`；Android 正式签名脚手架（`key.properties.example`、R8/proguard）。
- **CI**：GitHub Actions 运行 `flutter analyze` 与 `flutter test`。

### Changed
- 启动流程：数据库/本地会话先就绪，网络校验移至首帧后（8s 超时，失败降级匿名）。
- 搜索结果/资料库写操作改为「内存先行 + DAO 异步落库」。
- 进入后台时强制 flush 设置与下载索引。
- Release 构建开启 R8 与资源压缩；无签名材料时仍回退 debug 签名（仅限本地验证）。
- 版本号从 `1.0.0+1` 调整为 `0.1.0-alpha.1+1`。

### Fixed
- 弱网冷启动白屏数十秒（首帧阻塞网络）。
- 加载中切换排序/筛选导致列表永久停在 loading。
- 搜索历史先 flush 后 write 导致不落盘。
- 下载断点续传未校验 `Content-Range.start`，可能静默损坏文件。
- 401 恢复流程可无限重试、并发请求重复登录。
- `LocalJsonStore.dispose()` 取消定时器但不落盘导致退出丢数据。
- 桌面/测试环境的 SQLite 初始化（FFI / 无 isolate 工厂）。

### Known Issues
- Windows/Linux 桌面无音频输出（模拟模式）。
- iOS 未真机验证；ATS 仍允许明文以兼容自建服务器。
- 播放页 3,078 行、播放控制器 2,101 行，重构计划见 ROADMAP 阶段 2。
- 专门播放列表、下载/ASR 任务仍以文档快照存储。
- 全量测试 575 用例通过；`flutter analyze` 0 issue；Release APK 在启用 R8 后构建通过（64.06 MB）。
