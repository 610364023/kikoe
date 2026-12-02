# 架构说明（Kikoe Alpha 0.1.0-alpha.12）

> 配套文档：[AGENTS](../AGENTS.md) · [CONVENTIONS](CONVENTIONS.md) ·
> [DB_SCHEMA](DB_SCHEMA.md) · [PROJECT_MANAGEMENT](PROJECT_MANAGEMENT.md) ·
> [ROADMAP](ROADMAP.md) · [QA](QA.md)
>
> 本文描述**当前实现**；若与代码不一致，以代码为准，并在同一提交修正本文
> （文档更新契约见 [AGENTS](../AGENTS.md) §0.1 / §9）。

## 1. 总览

Kikoe 是一个 Flutter 客户端，连接 Kikoeru / ASMR One 兼容服务端。它不提供内容，
只做浏览、搜索、播放、下载、歌词（含 ASR）与翻译。

```
┌────────────────────────────── UI (lib/ui) ──────────────────────────────┐
│ AppShell: 内部 Navigator + 3 Tab + MiniPlayer（首次安装先进入 WelcomePage）│
│ 页面：home / work / library / player / downloads / profile / settings    │
│       welcome / asr / translation / search                               │
└───────────────▲──────────────────────────────────────────────────────────┘
                │ context.watch/read（Provider）
┌───────────────┴──────────────── State（lib/state）──────────────────────┐
│ AppSettings AuthState SearchState CollectionState DownloadsState         │
│ AsrState PlaylistState PlaybackListState PlaybackSourceState             │
│ PlaybackController(abstract) ← KikoPlaybackController                     │
│ WorkListController / WorkQuery / HomeFeedState                           │
└───────────────▲──────────────────────────────────────────────────────────┘
                │ 直接依赖（构造注入 / AppServices）
┌───────────────┴──────────── Services & Data（lib/services, lib/data）────┐
│ KikoeruApi（Dio 门面 + 错误映射）                                         │
│ DownloadEngine / DownloadManifestStore / CacheManager / MediaCache       │
│ MediaResolver（本地 → 流缓存 → 网络）                                     │
│ SubtitleRepository / LyricCache / TranslationController / ASR 客户端     │
│ TagCatalog / MarkerStore / PersistentPlaylistStore / DedicatedPlaylistStore│
└───────────────▲──────────────────────────────────────────────────────────┘
                │
┌───────────────┴──────────────── Core（lib/core）────────────────────────┐
│ AppDatabase(SQLite) / DAOs / LocalJsonStore / AppPaths / SecureStore     │
│ 主题与设计 token / 字幕解析 / 格式化 / 常量                                │
└──────────────────────────────────────────────────────────────────────────┘
```

**依赖方向**：`ui → state → services/data → core`，禁止反向依赖。

## 2. 启动序列

```
main()
 ├─ WidgetsFlutterBinding.ensureInitialized()
 ├─ AppPaths.init()                 # 私有目录：lyrics / audio_cache / downloads / tmp
 ├─ AppDatabase.open()              # SQLite 打开 + schema 迁移（失败即崩溃，尽早暴露）
 ├─ AudioServiceBootstrap.init()    # audio_service 初始化（失败降级为本地 handler）
 ├─ AppServices.bootstrap()         # 构造单例：settings/api/auth/caches/stores
 │    └─ auth.restoreLocal()        # 只读安全存储，不发网络请求
 ├─ runApp(KikoeApp(services))
 └─ unawaited(auth.initialize())    # 首帧后网络校验 token / 游客登录，8s 超时降级
```

**为什么这样拆**：弱网下 `validateToken()` 可能耗时数十秒。首帧必须在本地初始化后
立即出现；账户态变化通过 `notifyListeners` 渐进刷新。

## 3. 状态管理与依赖注入

- 根组件 `_KikoeAppState` 一次性构造所有长生命周期对象，用 `MultiProvider.value` 注入。
- `AppServices` 是构造期依赖容器（settings/auth/api/cache/subtitles/tagCatalog/
  markerStore/persistentPlaylist/dedicatedPlaylists/homeSearchMode）。
- 页面通过 `context.watch<T>()` 订阅、`context.read<T>()` 触发动作。
- 生命周期：`KikoeApp.dispose` 释放 playback/downloads/asr/search/translation/
  playbackList/playlists/playbackSource；进入后台时 flush 设置与下载索引。
- **新增状态**：优先 `ChangeNotifier` + 显式注入；不得新增全局单例（数据库 DAO 除外）。

## 4. 数据流

### 4.1 浏览 / 搜索
`WorkListController`（分页 + 过滤 + 请求 token 防竞态）→ `KikoeruApi.fetchWorks/
searchWorks` → `WorkPage`。`SearchState` 包一层结果页与搜索历史（SQLite）。

### 4.2 播放
```
UI → PlaybackController.playWork/playQueue
   → MediaResolver.resolve(track)   # 本地下载 → 流缓存 → 网络 URL
   → just_audio(AudioSource)        # 缓存文件或网络流
   → 位置/缓冲回调 → positionListenable / bufferedPositionListenable（ValueListenable）
   → 状态/队列变化 → notifyListeners → UI（MiniPlayer Selector / PlayerPage 局部监听）
音频服务：audio_service 后台 + MediaSession；通知栏歌词由控制器写入 PlaybackState。
```
- 队列、索引、循环/随机、A-B、睡眠定时、标记均在控制器内。
- 播放进度与缓冲通过 `positionListenable` / `bufferedPositionListenable` 独立广播，进度条与歌词高亮不再引发播放页与 `MiniPlayer` 全树高频重建；`PlayerPage` 下滑退出也使用局部 `ValueNotifier` 驱动 `AnimatedSlide`。
- 桌面（Windows/Linux）无音频输出：控制器进入模拟模式（计时推进），不得假设有声。

### 4.3 下载
`DownloadsState`（队列/恢复/索引）→ `DownloadEngine`（并发、Range 续传、重试、
磁盘预检、manifest 落盘）。播放优先取 `DownloadManifestStore` 的本地文件。

### 4.4 ASR / 翻译
`AsrState` 编排任务（provider → 上传来源解析 → 提交 → 轮询 → 落盘
LRC/SRT/meta/raw）。上传来源由 `AsrUploadSourceResolver` 决定：

1. 同作品同主文件名 MP3 优先（同一文件树、同目录优先）；
2. 否则服务端公开跨域 CDN 直链，直接写 DashScope `file_urls`，跳过下载/压缩/上传；
3. 否则下载 → 必要时本地 WAV→MP3 → OSS 上传。

`TranslationController` 负责多场景渠道（LLM / Bing / Index）。ASR 字幕手动翻译
通过注入回调走 `translateLyricLines`：整段一次请求；Index 方向可判定时使用
`Index-Nailong-2B` + 整段 JSON 提示词，Bing/LLM 也支持整段；失败回退通用整段，
再失败逐行。文档场景整篇一次请求（Index 文档走 Nailong 固定方向模板）。

### 4.5 设置 / 档案 / 欢迎引导 / 导航
- 设置由 `AppSettings` + `SettingsPage` 分组卡片构成；外观等宽选项采用
  “标题一行、选项另起一行”的堆叠布局，公共设置卡片与账号区由 `settings_widgets.dart`
  / `server_account_section.dart` 复用给 `WelcomePage` 与 `AccountLoginPage`。
- 欢迎引导 `WelcomePage`（`lib/ui/welcome/`）按 `AppSettings.welcomeCompleted` 控制冷启动入口：
  `AppServices.bootstrap()` 检测既有设置、`SecureStore` 与 `AppDatabase.hasUserData()`
  为升级老用户补标完成；全新安装完成引导或点击「跳过」后落盘并进入主框架，此后亦可由
  「设置 → 关于 → 欢迎引导」以根路由重开。
- 档案页聚合账号（Endpoint/统计）、我的内容、数据与详细设置；详细设置从
  档案页二级进入。
- AppShell 内部 Navigator + 3 Tab + 迷你播放器；播放页与重开的欢迎页走根 Navigator；
  所有路由集中在 `lib/ui/navigation/app_routes.dart`；返回键层级与调度集中在
  `lib/ui/navigation/app_back.dart`（见 §7）。

## 5. 存储

| 类型 | 实现 | 位置 |
| --- | --- | --- |
| 结构化用户数据 | SQLite 关系表 + DAO | `<support>/kikoe/kikoe.db` |
| 不透明快照 | SQLite `documents` 表 | 同上 |
| 设置 | SharedPreferences（单 JSON） | 平台偏好存储 |
| 凭据 | flutter_secure_storage | Keystore / Keychain |
| 媒体缓存 | 文件 | `AppPaths.audioCache` / `downloads` / `lyrics` |
| 译文 / 标签目录 / 文件树缓存 | SQLite `documents` 快照 | 同上 |

详见 [DB_SCHEMA](DB_SCHEMA.md)。

## 6. 错误模型

- 网络：`KikoeruApi` 统一把 `DioException` / 非 2xx 映射为 `ApiException`
  （`network/timeout/unauthorized/forbidden/notFound/rateLimited/server/parse/canceled`），
  UI 使用 `friendlyMessage`。
- 鉴权：token 只走 `Authorization: Bearer` header，**不拼接 URL**；使用
  `authHeadersFor(url)` 确保第三方 CDN 不会收到凭据（封面/字幕/媒体/通知栏一致）。
- 401：拦截器触发一次静默恢复，同一请求最多重试一次；并发 401 共享一次刷新。
- 业务：ASR/下载/翻译各自定义领域异常（`AsrException`、`_TransferError`、
  `TranslationException`），由状态层转成可读文案。
- 降级：离线可读缓存、播放失败可重试、翻译失败回退原文。

## 7. 导航

- `buildKikoeInitialHome(settings)` 依据 `settings.welcomeCompleted` 决定冷启动首页：
  已完成为 `AppShell`（AppShell 内部 `Navigator` 承载详情/搜索/资料库子页，底部导航与
  迷你播放器常驻），未完成（全新安装）为 `WelcomePage(firstRun: true)`，完成后切换或弹出进入 `AppShell`。
- 播放页通过根 Navigator 全屏打开（`AppRoutes.openPlayer`），退出带下滑手势。
  路由必须显式 `opaque: false`：页内跟手下滑期间尚未进入路由反向动画，不透明
  路由会让 Overlay 提前把下层 AppShell 移出舞台，下滑露出的区域变成黑屏；
  非不透明路由保持下层渲染，并由路由自带的 `ModalBarrier` 拦截下层交互。
- 路由工厂集中在 `lib/ui/navigation/app_routes.dart`；新增页面必须走该文件。
- **返回键层级**（`lib/ui/navigation/app_back.dart`）：
  1. 根 Navigator 覆盖路由（播放页 / 全屏图片预览 / 根级弹层）由根 Navigator 直接弹出；
  2. AppShell 内部 Navigator 页面用 `maybePop()` 逐级返回，页面自己的 `PopScope`
     （如首页全屏搜索预选框）优先消费；
  3. 非首页标签切回首页；
  4. 首页根页面退出应用。
  规则：下层页面不得抢先处理返回；页面自己的返回按钮只关闭自身。Android 预测式
  返回动画临时禁用（`AndroidManifest` 的 `enableOnBackInvokedCallback="false"` +
  Android 过渡 `ZoomPageTransitionsBuilder`）——预测式手势按 observer 注册顺序派发，
  嵌套 Navigator 中下层页面会抢走手势；恢复前必须先完成手势目标路由处理。

## 8. 平台

| 平台 | 状态 | 说明 |
| --- | --- | --- |
| Android | 主要目标 | audio_service 前台服务、通知栏、下载 |
| iOS | 工程完整、未真机验证 | 后台音频 + ATS 局部放行 + 本地网络说明 |
| Windows/Linux | UI 预览 | 无音频；桌面使用 `sqflite_common_ffi` |

## 9. 测试策略

- 单元测试：模型/解析/API/状态/存储 DAO，全部离线（fake Dio adapter / 临时目录 / 内存 DB）。
- Widget 测试：`TestHarness` 注入 fake API、fake 播放控制器、可注入 store。
- 约束：widget 测试运行在 fake async 中，**禁止在 testWidgets 里 await 真实数据库 I/O**；
  DAO 操作在 `setUp` 或 `tester.runAsync` 中完成，UI 写操作保持 fire-and-forget。
- 当前总量：**932 个用例**（2026-12-01，73 测试文件；含欢迎引导 8 用例、返回键层级 10 用例、播放页下滑透出下层回归、UI 布局/性能专项回归 13 用例与声道合并 4 用例）；门禁 `flutter analyze --no-fatal-infos` 0 error/warning + `flutter test`（默认字体与 `KIKOE_TEST_SKIP_FONTS=1` 均全绿，见 `QA.md`）。
- 新增行为必须有回归测试；布局修复补窄屏/大字体场景；widget 测试禁止真实网络/DB。
- 详见 [QA](QA.md) 的测试矩阵与轮次验收记录。

## 10. 扩展点

| 需求 | 推荐位置 |
| --- | --- |
| 新 API | `lib/data/api/kikoeru_api.dart` + 模型 |
| 新持久化实体 | `AppDatabase` schema + `lib/core/db/daos/` |
| 新页面 | `lib/ui/<模块>/` + `AppRoutes` |
| 新上传来源 | `AsrUploadSourceResolver` / `AsrDirectUrlRules` + 测试 |
| 新播放能力 | `PlaybackController` 抽象 + 实现 + fake |
| 新翻译/ASR 渠道 | 现有接口（`TranslationApi`、`WholeSegmentTranslationApi`、`AsrFiletransApi`）实现 |
| 新文档 scope | `LocalJsonStore(scope)` + `docs/DB_SCHEMA.md` 登记 |
