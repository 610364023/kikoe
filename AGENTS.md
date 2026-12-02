# AGENTS.md — Kikoe 项目手册与 Agent 工作规范

> **本文件是仓库内 Agent / 贡献者的第一入口。**
> 适用：所有参与 Kikoe 开发的 AI Agent 与人类维护者。
> 权威顺序：**代码与测试 > AGENTS.md > docs/** > 旧注释 / 历史文档。
> 发现文档与代码不一致时，以代码为准，并**在同一轮提交中修正文档**。

---

## 0. 本轮快照（每轮必须更新）

| 项目 | 当前值 |
| --- | --- |
| 应用名 | Kikoe（Kikoeru / ASMR One 非官方 Flutter 客户端） |
| 版本 | **Alpha 0.1.0** · `0.1.0-alpha.12+12` |
| UI 语言 | 中文 |
| 主要平台 | Android；Windows / Linux 桌面可运行预览（无音频输出） |
| 技术栈 | Flutter 3.50.1 / Dart 3.14.0 / Material 3 / Provider / SQLite |
| 默认服务器 | `https://api.asmr.one`（可自建 Kikoeru） |
| 质量门禁 | `dart format --output=none --set-exit-if-changed lib test` 0 issue；`flutter analyze --no-fatal-infos` 0 error / 0 warning；`flutter test` **882 / 882 通过**（65 个测试文件；默认使用 `flutter_test` 内置字体，与 CI 环境一致，无需双跑） |
| 最近验证版本 | `dist/kikoe-0.1.0-alpha.12+12.apk`（本地，gitignored；未包含 2026-12-01 播放页下滑修复、UI/布局性能优化与合并声道功能，待下一版重新打包验证） |
| APK 校验 | 69,211,954 bytes · SHA256 `7D5F4FFCAA9C7954C64029CDC06AC1738FA4C90FB7DD0C5912533E030E51F395`（alpha.12 旧包） |
| 文档更新时间 | 2026-12-01（将欢迎页登录界面迁移至设置登录页 `AccountLoginPage` 并弃用删除原 `ServerSetupPage`，`flutter test` 882 / 882 通过） |

### 0.1 文档更新契约（强制）

**每个会话、每一轮实际修改后，必须实时更新文档，不得留到“以后”或单独补文档。**
代码、测试、文档、版本、APK 记录属于同一个交付物。做不到时不得宣称本轮完成。

本轮必须检查并更新：

- `AGENTS.md`：本轮快照、架构/功能变化、规范变化、迭代历史。
- `README.md`：用户可见功能/配置/界面变化。
- `CHANGELOG.md`：该版本或 Unreleased 小节，写清行为变化与兼容性。
- `docs/QA.md`：验证项、测试用例数、APK 构建信息、设备验收、已知限制。
- 按改动类型同步：`docs/ARCHITECTURE.md`、`docs/DB_SCHEMA.md`、
  `docs/CONVENTIONS.md`、`docs/PROJECT_MANAGEMENT.md`、`docs/ROADMAP.md`。
- 文档中的版本号、测试总数、APK 文件名 / SHA256 / 构建时间必须与当前产物一致。
- 历史数据不要删，用追加轮次的方式保留可追溯性。

**DoD 增加一条：文档未更新 = 本轮未完成。**

---

## 1. 项目定位与边界

Kikoe 是 [Kikoeru](https://github.com/kikoeru-project/kikoeru-express) /
[ASMR One](https://asmr.one) 的**非官方移动客户端**：

- 只做浏览、搜索、详情、播放、下载、歌词/ASR、翻译与本地资料管理；
- 不提供、不存储、不分发任何音声内容；
- 与 Kikoeru / ASMR One 官方无隶属关系；
- 默认匿名可用；登录后才启用评分、收藏、账号歌单等能力；
- 不把 API Key / token / 服务器凭据写入仓库、日志、URL 或发布说明。

**产品语言**：中文；文案优先短、直接、无冗余灰字说明。
**设计语言**：Material 3 + 淡粉品牌色；大圆角卡片、轻描边、无重阴影。

### 1.1 已确认的设计决策（不可擅自回退）

| 决策 | 当前实现 | 原因 / 禁止事项 |
| --- | --- | --- |
| 品牌色 | 种子色 `#F8BBD0`，MD3 淡粉表面 + 深粉前景 | 曾尝试提高图标/主色饱和度，用户明确要求回退；不要再次全局提饱和 |
| API Key 输入 | 普通单行文本（可粘贴），登录密码才是密码框 | 密码框无法粘贴、体验差 |
| 文案密度 | 删除大面积灰字说明，状态放行尾 | 用户多次要求精简 |
| 渠道名称 | 用户可见统一 **Index** | 不再出现「哔哩哔哩 / B站」 |
| 模型尺寸 | chips 只显示 2B / 9B / 35B-A3B | 不显示「轻量 / 均衡 / 旗舰」营销词 |
| 首页搜索提示 | 仅「搜索」 | 不写长提示语 |
| 档案账号卡 | 用户名下显示服务器 Endpoint | 不显示「已登录 · 评分/收藏同步可用」 |
| 主题外观 | 标题一行、选项下一行，可换行 | 窄屏/大字体不得把标题挤成竖列 |
| 版本号 | SemVer Alpha：`0.1.0-alpha.N+BUILD`；UI `v<version>` | 不硬编码其它版本，不在 UI 显示重复/不规则版本串 |
| ASR 字幕 | 手动翻译整段一次；默认行长 48 单位 | 不退回 20 行一批；旧字幕不自动重排 |
| 图片翻译 | 与图片并列面板 | 不用遮挡图片的弹窗/BottomSheet |
| 界面图标 | Material Icons | 不引入 SVG/CupertinoIcons 混用 |

---

## 2. 快速开始与命令

```bash
flutter pub get
flutter analyze          # 必须 0 issue
flutter test             # 必须全绿
flutter run              # Android 模拟器/真机
flutter run -d windows   # 桌面 UI 预览（无音频）
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
# 本地归档：dist/kikoe-<version>+<build>.apk（dist/ 已 gitignore）
```

- Flutter **3.50.1** / Dart 3.14.0；Android compileSdk/targetSdk **36**、minSdk 24；JDK 17。
- 修改版本只允许改 `pubspec.yaml` + `lib/core/constants.dart` 两处；
  `test/version_consistency_test.dart` 会校验。
- 不提交：APK、截图、`android/key.properties`、本机路径、任何 Key。
- 调试日志用 `debugPrint('[模块] ...')`，禁止 `print`。

---

## 3. 架构总览

依赖方向严格单向：

```
lib/ui  →  lib/state  →  lib/services + lib/data  →  lib/core
```

禁止反向依赖；禁止 UI 直接发 HTTP；禁止新增全局单例（DAO / 基础存储除外）。

### 3.1 目录职责

| 目录 | 职责 |
| --- | --- |
| `lib/core` | 常量、SQLite/DAO、本地 JSON store、安全存储、主题、字幕解析、格式化 |
| `lib/data` | API 门面 `KikoeruApi`、数据模型 `Work/Track/…` |
| `lib/services` | 下载、缓存、播放媒体解析、ASR、翻译、字幕、标签、标记、文件树 |
| `lib/state` | Provider 状态：设置/账号/搜索/下载/ASR/播放/歌单/评价 |
| `lib/ui` | 页面与组件；按 home / work / library / player / downloads / profile / settings / welcome / asr / translation 分模块 |
| `lib/app.dart` | 根组件：Provider 注入、主题、AppShell/播放页路由 |
| `lib/app_services.dart` | 构造期依赖容器（settings/auth/api/cache/stores） |

### 3.2 启动序列

```
main()
 ├─ WidgetsFlutterBinding.ensureInitialized()
 ├─ AppPaths.init()
 ├─ AppDatabase.open()            # SQLite v1 + 迁移；失败尽早暴露
 ├─ AudioServiceBootstrap.init()  # 失败降级为本地 handler
 ├─ AppServices.bootstrap()       # 设置/API/Auth/缓存/Store，只读本地
 ├─ runApp(KikoeApp)
 └─ auth.initialize() 异步网络校验；8s 超时降级匿名
```

首帧不得被网络/大文件阻塞。账户态变化通过 `notifyListeners` 渐进刷新。

### 3.3 状态与依赖注入

- 根组件一次性构造长生命周期对象，`MultiProvider.value` 注入。
- 页面用 `context.watch` / `Selector` 订阅；禁止在 build 内做 I/O。
- 异步后使用 `context` 必须 `mounted` 检查。
- 长任务（下载、ASR、翻译）必须可取消或允许离页；不得阻塞 UI 线程。
- 内存先行 + 异步落库；失败保留内存状态并重试。

### 3.4 关键状态

- `AppSettings`：所有设置（SharedPreferences 单 JSON）。
- `AuthState`：服务器、登录、token（安全存储）。
- `SearchState` / `WorkListController`：搜索、分页、请求竞态。
- `DownloadsState` + `DownloadEngine`：下载队列、manifest、续传。
- `AsrState` + `AsrFiletransService`：ASR 任务编排、LRC/SRT/meta/raw。
- `TranslationController`：多场景渠道、缓存、整段字幕翻译。
- `PlaybackController` 抽象 + `KikoPlaybackController`：播放、队列、A-B、睡眠模式；桌面模拟模式。
- `PlaybackListState` / `PlaylistState` / `ServerPlaylistsState`：本地文件顺序表 / 专门播放列表 / 账号歌单。
- `UserReviewsState`：账号评价 / 五档进度列表（收藏页数据源）。
- `MarkerStore`、`PersistentPlaylistStore`、`DedicatedPlaylistStore`。

---

## 4. 功能地图（当前版本）

### 4.1 首页 / 搜索
- 3 Tab：首页 / 资料库 / 档案；详情/设置/文档压在内部 Navigator，底栏 + 迷你播放器常驻；播放页根 Navigator 全屏。
- **返回键层级统一由 `lib/ui/navigation/app_back.dart` 定义**：根 Navigator 覆盖层（播放页 / 全屏图片预览 / 根级弹层）→ AppShell 内部页面（含页面自己的 PopScope）→ 非首页标签切回首页 → 首页退出；下层页面不得抢先处理返回。
- 首页单页集成搜索：提示语仅「搜索」；聚焦进入全屏预选；历史/标签/社团/声优联想、DSL 高级搜索、筛选面板。
- 信息流默认最新收录；数据源最新 / 热门 / 推荐可切换；排序字段合并升降序；随机排序固定 seed，下拉刷新重新随机；「随心听」= betterRandom 单条。
- 底部左右浮动玻璃胶囊（数据源/排序、随心听），不随滚动；搜索态隐藏。
- 卡片：无阴影、淡描边、12 圆角；编号+日期同一行共享最终字号、超大字号硬约束；社团灰字带图标；不展示评分/销量。

### 4.2 作品详情
- 常驻返回/更多浮层（滚动淡入），封面/标题/标签/操作行/文件列表同一滚动视图。
- 标签、社团、声优 pill 点击均回首页并以 `$tag:` / `$circle:` / `$va:` DSL 展示标准搜索结果页。
- 文件列表双模式：原始缩进树 / 专辑列表。
- 原始树：无引导线；≤3 层固定 30dp 缩进，>3 层相对缩进（每级 3×30/最深可见层，最深处恒 90dp），180ms 动画；音频副行显示合并字幕、**已有 ASR 字幕**、**已下载/下载中/失败**内联图标。
- 目录音频播放队列 = 所在目录全部直接音频；长按多选：建歌单/加入歌单/下载/生成 ASR。
- 文档查看器：干净标题行 + Scrollbar + 可选中正文；编码自动检测/手动切换；无「台本/文本文档·编码」副信息行。

### 4.3 资料库
- 收藏页范围 chips 同一行：我的评价 / 歌单 / 想听 / 在听 / 听过 / 重听 / 搁置。
- 收藏页 = 账号评价卡片流；歌单 = 服务端 `/api/playlist/*`，沿用收藏页样式；本地播放列表页只含本地专门播放列表。
- 历史 = 作品卡片流；底部浮动切换玻璃胶囊常驻。
- 字幕文件管理：进行中/已完成字幕、导出 LRC/SRT/JSON、编辑、导入替换、生效音频范围、删除。

### 4.4 播放
- audio_service + just_audio；通知栏/锁屏控制、通知栏歌词。
- 全屏播放页：封面模式 / 歌词模式；次级行：睡眠模式、A-B、收藏、合并声道、选择字幕、作品详情；队列页与播放主体 AnimatedSwitcher 过渡。
- **合并声道（单声道）**：播放页右上角三点菜单提供「合并声道 / 关闭合并声道」选项，仅在开启时于次级控件行显示关闭按钮（无文字徽标、无底部 SnackBar 提示）；Android 侧通过本地覆写 `packages/just_audio` 中的 `MonoDownmixAudioProcessor` 在 ExoPlayer `AudioSink` 中实时对立体声做 `(L+R)/2` 等权平均，经 `kikoe/audio_channel` 通道即时切换；开关状态由 `AudioChannelStore` 按文件（`workId/trackKey`）持久化到 `audio_channel_preferences`，切歌/恢复队列时自动同步。
- **返回键**：播放页压在根 Navigator 上，系统返回只作用于播放页（先收起队列 → 歌词内部视图，再关闭播放页），绝不会把下面的 AppShell 页面弹出；顶栏返回 / 歌词页关闭按钮始终直接退出播放页。
- **下滑退出**：`AppRoutes.player` 使用 `opaque: false` 的非不透明路由；页内跟手下滑（尚未触发路由反向动画）时下层 AppShell 保持渲染，透出原界面而不是黑屏；下层交互由路由 `ModalBarrier` 拦截。**不得改回默认不透明路由**。
- 队列：长按拖动排序、更多菜单、左滑删除；无清空按钮；同作品不重复作品名。
- 标记：A-B 单击三态；长按保存或打开暗色玻璃标记列表弹层；进度条标记吸附。
- 睡眠模式：暗色玻璃底部弹层，分钟数框 + 左右双箭头粗调（20 分钟）+ 加减号微调（5 分钟）/ 播完当前 / 关闭 / 淡出。
- 歌词：内嵌 VTT/LRC/SRT；ASR 歌词/译文切换；4 秒自动跟随；左右滑返回封面。

### 4.5 ASR 歌词
- 双提供方：DashScope 非实时文件转写（默认）/ OpenAI 兼容。
- 上传来源：**同主文件名 MP3 优先**；**公开跨域 CDN 直链**直接交给 DashScope `file_urls`，跳过下载/压缩/OSS 上传；同源/私网不直传；直链立即失败可回退上传。
- 长句拆分：只用 API 强标点 / 静音 / 长度；逗号顿号不断行；行末 `。，、`（含 ASCII）去掉；默认 48 单位，短行合并。
- 保存 LRC/SRT/meta/raw gzip；主文件名共享；原始数据保留；字幕管理编辑/重拆分/范围。
- 手动翻译整段一次发送：LLM 整段 JSON；Index 方向可判定时 `Index-Nailong-2B` 整段 JSON；失败回退通用整段/逐行；Bing 也支持整段。
- 旧字幕不会自动重排；需重新拆分/重新翻译。

### 4.6 翻译
- 场景：标题、文件名、曲目列表名、台本/文档、歌词/字幕、图片。
- 渠道：LLM（OpenAI Chat Completions 兼容）、Bing 免费、Index 免费。
- 用户可见渠道名统一 **Index**；模型尺寸 chips 只显示 **2B / 9B / 35B-A3B**。
- 文档：整篇一次请求，不截断/不分块；Index 文档用 `Index-Nailong-2B`（262144 ctx；ja↔zh / en↔zh / zh↔ja / zh↔en 固定方向模板；其他语向回退普通模型）。
- 图片：内嵌并列面板，不是弹窗/底部弹层；模型尺寸统一在设置；无文字提示。
- 缓存按 场景+目标语言+模型+原文；失败回退原文。

### 4.7 下载 / 离线
- 按作品/曲目下载，并发限制、暂停/恢复/取消/重试、断点续传、磁盘预检、manifest 快照。
- 离线播放本地文件；存储管理（下载/音频缓存/歌词缓存分开统计与清理）。
- 导出/导入 JSON 备份：收藏/歌单/历史/标记/设置；不导出下载清单与 ASR 任务（本地绝对路径无意义）。

### 4.8 档案 / 设置 / 欢迎引导
- **欢迎引导（`WelcomePage`）**：全新安装（本地设置为空、安全存储无账号/服务器、SQLite 与本地 store 无历史数据）冷启动直接进入 5 步引导（`1 / 5 · 登录` → `2 / 5 · 外观与隐私` → `3 / 5 · 播放与下载` → `4 / 5 · AI 翻译` → `5 / 5 · ASR 歌词`）；升级老用户自动跳过。首屏以登录框为主体、不堆砌“免登录”小字说明、服务器选择置于登录框下方；支持账号登录或 ASMR One 游客登录（自动推进）及直接点「下一步」或「跳过」继续；四个设置分类各自独立成页，配顶部说明卡片与逐项功能介绍（所有 API Key 均为普通单行文本框）；底栏置于 `Scaffold.bottomNavigationBar`；支持从「设置 → 关于 → 欢迎引导」随时重开。
- 档案：紧凑账号卡（用户名 + **服务器 Endpoint** + 登录/退出）、四项统计、我的内容、数据、详细设置、版本页脚。
- 设置单页分组：账号与服务器 / 外观 / 播放 / 歌词 / 翻译 / 下载 / ASR / 存储 / 关于（含「欢迎引导」重开入口）；卡片 + 图标标题 + 细分割线；无大面积灰字。
- 外观：主题模式 / 主题色采用**标题一行、选项下一行**；主题模式 ChoiceChip 可换行，主题色 Wrap 色点；支持「毛玻璃效果」开关（同步 `AppEffects.glassEnabledNotifier`）。
- API Key 输入：普通单行文本（可粘贴），不得用密码框；登录密码仍密码框。
- 版本：档案页脚 `v<version>`；关于页版本行 `v<version>`；APK 命名 `kikoe-<version>+<build>.apk`。

---

## 5. 数据、数据库与存储

### 5.1 SQLite（schema v1）

路径：`<应用支持目录>/kikoe/kikoe.db`，WAL。实现 `lib/core/db/app_database.dart`。

关系表：

| 表 | 用途 |
| --- | --- |
| `favorites` | 本地收藏 + 云端评分/进度同步状态 |
| `history` | 每作品最近播放进度 |
| `playlists` / `playlist_items` | 本地歌单 |
| `dedicated_playlists` / `dedicated_playlist_items` | 专门播放列表（关系表已建；部分仍走文档快照） |
| `markers` | 播放标记 |
| `search_history` | 搜索历史 |

文档表 `documents(scope TEXT PK, json TEXT, updated_at INTEGER)`，登记在
`docs/DB_SCHEMA.md`；新增 scope 必须同步文档并保证字符串全局唯一。
常见 scope：`downloads_index`、`download.manifest.<workId>`、`asr_tasks`、
`playback_state`、`persistent_playlist`、`dedicated_playlists`、`work_track_cache`、
`tag_catalog`、`translation_cache`、`translation_settings`、`collection_meta`、
`audio_channel_preferences`。

### 5.2 其他存储

| 类型 | 实现 |
| --- | --- |
| 设置 | SharedPreferences（单 JSON，`AppSettings`） |
| 凭据 | flutter_secure_storage（Keystore / Keychain） |
| 歌词/ASR | `AppPaths.lyrics`：LRC/SRT/meta/raw gzip |
| 音频缓存 / 下载 | `AppPaths.audioCache` / `downloads` + manifest |
| 临时文件 | `AppPaths.tmp/asr` 等，启动清理陈旧 `.part` |

### 5.3 迁移规则

1. `AppDatabase.schemaVersion` +1；
2. `_upgrade()` 增加 `if (oldVersion < N)` 迁移；
3. 更新 `docs/DB_SCHEMA.md` 与 `CHANGELOG.md`；
4. 增加旧库 → 新库迁移测试；
5. 发布后禁止丢用户数据；Alpha 允许清库但需说明。

### 5.4 文件与 key

- 歌词 key = 主文件名归一化（`LyricKey.normalize`）：只在**最后一个点**之后、
  且后缀是可识别音频/字幕扩展名（`audioExtensions` / `subtitleExtensions`）时去掉；
  `foo.bar.mp3` → `foo.bar`，`foo.bar` 再归一化仍为 `foo.bar`（幂等，播放页与 ASR
  两侧算出的 key 必须一致）；同主文件名不同后缀共享；
- 旧版按 track hash / 错误截断 key（`foo.bar` 被记成 `foo`）存储的歌词，
  启动时由 `AsrState` 迁移（`LyricCache.migrateLegacyAsr` / `migrateAsrToken`）；
- 缓存 TTL：文件树 / 标签目录 7 天；
- 备份 schema v2 只含用户数据，不导入服务器地址/凭据。

---

## 6. API 与第三方服务

### 6.1 服务器

- 默认 `https://api.asmr.one`；支持自建 Kikoeru。
- 服务器类型：ASMR One（`/api/work/{id}`、`/api/tracks/{id}`）与通用 Kikoeru
  （`/api/works/{id}`、`/api/works/{id}/tracks`）。
- token 只走 `Authorization: Bearer`；**绝不拼 URL**。仅同源请求带 token
  （`authHeadersFor`），第三方 CDN 不带。
- 媒体地址用 `resolveMediaUrl`；播放/下载/封面/字幕统一鉴权策略。
- 详细端点见 `docs/kikoeru-api.md`、`docs/asmrone-endpoints.md`、
  `docs/asmrone-frontend-logic.md`。

### 6.2 翻译 Index

- Base：`https://index-translate.bilibili.com/v1`，OpenAI Chat Completions 兼容。
- 文本模型：`Index-Translate-2B / 9B / 35B-A3B`；默认 9B。
- 文档模型：`Index-Nailong-2B`（262144 ctx；固定方向模板；省略 max_tokens）。
- 字幕整段翻译：LLM/Index 整段一次；Index 方向可判定时 Nailong + JSON 数组提示词；
  失败回退通用整段 → 逐行。
- 用户可见名称统一 **Index**，不要写“哔哩哔哩 / B站”；模型选择不显示“轻量/均衡/旗舰”。

### 6.3 ASR

- DashScope 文件转写：getPolicy → 流式 multipart 上传 OSS → submit → poll → 下载结果；
  也可直接把公开 CDN URL 放入 `input.file_urls`（同源/私网不直传）。
- 上传源：同作品同主文件名 MP3 优先（即使 WAV 有直链）；否则原曲目公开直链；
  否则下载 → WAV 本地压缩 → 上传。
- 文件上限 2GB / 模型时长上限；轮询 6h 总超时、指数退避、连续错误上限。
- OpenAI 兼容 `/audio/transcriptions` 仍保留分段/并发。
- 详见 `docs/asr-nonrealtime-api.md`。

### 6.4 安全

- 仓库/构建产物不得含任何个人 Key；不提交 key.properties/keystore。
- 日志脱敏；不打印 token/Key/完整敏感 URL。
- 第三方服务无 SLA：失败必须可回退（原文/重试/提示），不得让 UI 崩溃。

---

## 7. UI / 界面设计

### 7.1 设计 token

- 主题：Material 3；品牌种子色 `#F8BBD0`（淡粉）；品牌填充用
  `AppTheme.brandFill` / `onBrandFill`，禁止页面硬编码粉色。
- 卡片大圆角 16 / 控件 12 / 小标签 6–8；设置卡片 18；档案/设置/服务器 AppBar 高斯模糊（详情返回行使用纯色渐变过渡，不使用 `BackdropFilter`）；玻璃参数统一收口 `AppGlass`（`lib/core/theme/glass.dart`），并受「设置 → 外观 → 毛玻璃效果」与系统「减少动态效果」降级控制。
- 表面：`AppSurfaces`；文字：`textTheme`；圆角：`AppRadius`；间距：`AppSpacing`。
- UI 图标：Material Icons（无 SVG / CupertinoIcons / 自绘图标字体）。
- 启动图标：Material Symbols earbuds，白色图形 + `#F8BBD0` 纯色背景，生成脚本
  `tool/generate_icons.py`，`launcher_icon_test` 守卫。

### 7.2 关键界面规范

- **首页卡片**：无阴影、淡描边、圆角 12；元信息同一行、超大字号硬约束；
  标签暗色模式提亮 + 细描边。
- **详情树**：无引导线；缩进/动画/分隔线规则见 §4.2；ASR/下载状态内联在副行，
  不贴右边缘；目录标题字重 w600 > 文件行 w500。
- **播放页**：封面页顶栏无标题；歌词页标题区无封面；opaque 控件不整页重建。
  播放页路由保持 `opaque: false`（见 §4.4），下滑时下层界面必须可见。
- **返回键层级**：只作用于当前最上层页面（见 `lib/ui/navigation/app_back.dart` 与
  §4.1 / §4.4）；根 Navigator 覆盖层（播放页 / 全屏图片预览）先关闭，AppShell
  内部页面逐级返回，最后才切标签 / 退出。预测式返回动画已临时禁用：
  `AndroidManifest` 的 `android:enableOnBackInvokedCallback="false"` +
  Android 过渡使用 `ZoomPageTransitionsBuilder`，不得单独恢复其一。
- **弹层**：睡眠模式/标记/选择字幕统一暗色玻璃底部弹层（BackdropFilter 24、
  黑 0.78、顶部圆角 22），标记不再占满播放页。
- **设置**：主题模式/主题色等宽选项必须标题一行、选项另起一行并 Wrap；
  禁止塞 `ListTile.trailing` 导致窄屏竖排。
- **档案**：账号卡显示服务器 Endpoint，不显示“已登录 balabala”状态文案。
- **搜索**：首页搜索框提示仅「搜索」。
- **图片翻译**：并列面板，禁止遮挡图片的弹窗/BottomSheet。
- **无障碍**：图标按钮 tooltip/semanticLabel；文本缩放 1.3× 不溢出；对比度 ≥4.5:1。

---

## 8. 工程规范（必须遵守）

### 8.1 Dart / 文件

- 文件 snake_case；类 UpperCamelCase；变量 lowerCamelCase；私有 `_`。
- import：dart → flutter → 第三方 → 项目内相对路径；不得越出 `lib/`。
- 提交前 `dart format lib test`；禁止 `print`。
- 新增依赖需说明用途与许可证；图标只用 Material Icons。

### 8.2 状态/异步

- `ChangeNotifier` + 显式注入；高频局部用 Selector。
- 异步后 `mounted`；禁止 build 内 I/O。
- 写操作内存先行；失败日志 + 重试；禁止空 catch。
- 长任务支持取消/离页，不阻塞首帧。

### 8.3 错误

- 网络统一 `ApiException`；ASR/下载/翻译各自领域异常。
- UI 显示可读中文；可恢复错误提供重试；不可恢复说明原因与下一步。

### 8.4 测试

- 所有新增行为必须有测试；单元测试不联网，widget 测试用 `TestHarness`。
- widget 测试禁止真实数据库/网络 I/O；用 fake / `tester.runAsync`。
- 修 bug 先加回归测试；布局修复补窄屏/大字体场景。
- **测试不得依赖宿主机字体度量**：`loadTestFonts()` 默认使用 `flutter_test` 内置字体，与 CI（ubuntu-latest）环境完全一致，本地与 CI 只需单次 `flutter test`（截图排查等场景可显式设置 `KIKOE_TEST_LOAD_FONTS=1` 或 `KIKOE_TEST_FONT=<path>`）；布局断言用相对度量或加宽行面，不要按某字体的绝对像素校准。
- 滚动到面板内控件时，给面板滚动容器加 `ValueKey` 并用 `find.descendant`
  定位它自己的 `Scrollable`；禁止 `find.byType(Scrollable).first/last` 猜顺序。
- 全量门禁：`flutter analyze` 0 issue；`flutter test` 全绿。
- 测试文件命名 `<module>_test.dart`；用例描述中文。

### 8.5 版本/发布

- 版本 `MAJOR.MINOR.PATCH-alpha.N+BUILD`；只改 `pubspec.yaml` 与
  `AppInfo.version`；UI 展示 `v<version>`。
- 发布 APK 命名 `kikoe-<version>+<build>.apk`，记录 SHA256/构建时间/Gradle 耗时。
- 未配置正式签名时 release 仅本地验证，禁止分发。

### 8.6 变更纪律

- 一个提交一件事；重构与功能分开。
- 不提交构建产物/截图/密钥/本机路径。
- 不反弹已确认的设计决策；用户要求回退时保留历史记录并同步文档。
- 第三方 API 变更先查官方文档/实测，再写兼容与回退。

---

## 9. 每轮工作流（Agent 必须执行）

1. **读上下文**：`AGENTS.md` → `docs/ARCHITECTURE.md` → 相关模块 →
   `docs/CONVENTIONS.md` / `docs/QA.md` 最新节。
2. **改代码**：小步提交；修改持久化先看 DB 文档；修改 UI 先看设计规范。
3. **补测试**：新增行为/修复必须有回归；运行目标测试。
4. **跑门禁**：`flutter analyze`、`flutter test`；必要时设备冒烟。
5. **实时更新文档（强制）**：
   - `README.md` / `CHANGELOG.md` / `docs/QA.md` 必须更新；
   - `AGENTS.md` 快照与历史必须更新；
   - 架构/DB/规范/版本变化同步对应 docs；
   - 测试数、版本、APK hash、截图路径与当前一致。
6. **构建/验证**：需要交付时构建 release，安装到模拟器冒烟并截图到
   `docs/screenshots/`（gitignored，不提交）。
7. **提交**：文档与代码同一提交；提交信息 `feat(scope): ...` /
   `fix(scope): ...` / `docs: ...`。
8. **收尾检查**：`git status` 干净；`flutter analyze`/`flutter test` 绿；
   文档与版本一致。

> 如果本轮只改文档，也必须更新 `AGENTS.md` 快照时间与 `CHANGELOG.md` 的
> Documentation 小节，并核对版本/测试数。

---

## 10. 文档地图

| 文档 | 内容 | 更新触发 |
| --- | --- | --- |
| `AGENTS.md` | Agent 手册、架构/功能/规范/历史/文档契约 | 每轮 |
| `README.md` | 面向用户的功能、构建、Key 配置 | 用户可见变化 |
| `CHANGELOG.md` | 版本变更、兼容性 | 每轮 |
| `docs/QA.md` | 验收项、测试数量、APK/设备/截图/限制 | 每轮 |
| `docs/ARCHITECTURE.md` | 分层、启动、数据流、扩展点 | 架构/数据流变化 |
| `docs/DB_SCHEMA.md` | SQLite 表/文档 scope/迁移 | schema/scope 变化 |
| `docs/CONVENTIONS.md` | 编码/UI/测试规范 | 规范变化 |
| `docs/PROJECT_MANAGEMENT.md` | 版本/分支/发布/文档流程 | 流程/版本变化 |
| `docs/ROADMAP.md` | 技术债与计划 | 计划/债务变化 |
| `docs/kikoeru-api.md` 等 | 服务端接口调研 | 对接变化 |
| `docs/screenshots/` | 本地验收截图（gitignored） | 每轮设备验收 |

调研/API 文档（`kikoeru-api.md`、`asmrone-endpoints.md`、
`asmrone-frontend-logic.md`、`asr-nonrealtime-api.md`）保留原始实测数据；
若接口行为改变，同一提交更新对应文档，不删除历史 probe 文件。

---

## 11. 迭代历史（摘要，详细见 CHANGELOG / QA）

### 2026-11-04 · 工程地基（alpha.1–alpha.10）
- 从初版 Flutter 客户端到 SQLite 迁移、下载/ASR/播放可靠性、token 安全、
  备份、测试与发布流水线；版本 0.1.0-alpha.1 → alpha.10。
- 关键提交：`113da43` baseline → `8c1223f` 1.0.0 → `7c8ee74` alpha.2–10 工程重构。

### 2026-11-17～11-19 · 体验与功能迭代（build 10 阶段）
- `8e2d6e2` 详情双模式/设置重构/沉浸式队列/歌词动画。
- `22a05d1` ASR 改百炼非实时转写 + 语言标注/手动翻译。
- `f22dfe4` 对齐 ASMR One 首页排序 / 搜索 / 收藏评价进度。
- `5b5ec36` 首页热门推荐入流、收藏歌单语义、卡片流统一。
- `98ed7eb` ASR 主文件名归属、长句拆分、WAV 压缩、字幕管理。
- `250edb0` 首页随机刷新、底部浮动胶囊。
- `84dfa35` 设置/档案重做、播放睡眠/标记玻璃弹层、文档 Nailong、
  社团/声优搜索、深树自适应缩进。
- `cfc3c47` 回退图标/主色提饱和（保持淡粉）。
- `20f0378` ASR 行末标点/弱标点断行/默认 48/短行合并。
- `c5cf185` 字幕整段翻译、ASR 直链 + 同主文件名 MP3、详情 ASR/下载图标。

### 2026-11-19 · Alpha 0.1.0-alpha.11+11
- `e592aa7` API Key 普通文本框、主题选项上下布局、Index 通道命名、
  搜索提示「搜索」、档案 Endpoint、版本号规范、APK 规范命名。
- 当前质量：887 tests / 0 analyzer issue；APK
  `kikoe-0.1.0-alpha.11+11.apk`。

### 2026-11-24 · 文档整理
- 新增本 `AGENTS.md`；同步 README / ARCHITECTURE / DB_SCHEMA / CONVENTIONS /
  PROJECT_MANAGEMENT / ROADMAP / QA / CHANGELOG。
- 确立“每轮实时更新文档”的强制契约。

### 2026-11-24 · CI 测试可移植性修复
- 首次 CI（run `45416726600`）在 Unit & widget tests 失败 4 / 887：测试辅助
  `loadTestFonts()` 依赖宿主机 SimHei / Noto CJK 字体，Runner 无 CJK 字体后
  退化为方块测试字体，按具体字体度量校准的断言随之失败。
- 高级搜索 / 排序面板增加滚动 key、详情副行断言改用加宽行面、台本文档错误态
  改为可滚动；新增 `KIKOE_TEST_SKIP_FONTS` / `KIKOE_TEST_FONT`。
- 加载系统字体与无字体两种模式均通过（当时 887 / 887；并入 ASR 与返回键回归后 903 / 903）。

### 2026-11-24 · 修复 ASR 歌词主文件名点号切分
- `LyricKey.stemOf` 只在**最后一个点**之后、且后缀是可识别音频/字幕扩展名时去掉：
  `foo.bar.mp3` 的主文件名是 `foo.bar` 而不是 `foo`；归一化改为幂等，播放页与
  ASR 侧不再算出不同 key。
- 启动时按 `.asr.meta.json` 里的 `trackTitle` 重新规范化旧 key，并用
  `LyricCache.migrateAsrToken`（前缀精确匹配，含中文/空格 token）迁移
  `<workId>-<旧token>.asr.*`；修复 `foo` → `foo.bar` 迁移时前缀互相包含导致
  `foo.bar.bar` 的问题。
- 新增回归：`lyric_key_test`（点号主文件名 / 幂等）、`asr_subtitle_management_test`
  （点号保存读取 / 有任务与无任务两种重启迁移）、`player_page_test`
  （PlayerController 按展示名找到 `foo.bar` 的 ASR 歌词）。

### 2026-11-24 · Alpha 0.1.0-alpha.12+12（返回键层级 + 临时禁用预测式返回）
- 新增 `lib/ui/navigation/app_back.dart`：统一返回键层级（根 Navigator 覆盖层 →
  AppShell 内部 Navigator 页面 → 标签切回首页 → 退出应用）；AppShell 改为
  `maybePop` 委托，内部页面 / 首页搜索预选框的 PopScope 优先消费返回。
- 修复「从播放页 / 图片预览返回时先弹出下面页面」：根因是 Android 预测式返回
  手势按 observer 注册顺序派发，嵌套 Navigator 中压在顶层的详情页抢到手势。
- 临时禁用预测式（渐进式）返回动画：`AndroidManifest` 显式
  `enableOnBackInvokedCallback="false"`，主题 Android 过渡改回
  `ZoomPageTransitionsBuilder`。
- 播放页顶栏返回 / 歌词关闭键统一显式关闭根 Navigator 上的播放页；图片图集
  显式 `useRootNavigator: true`。
- 新增 `test/widget/back_navigation_test.dart`（10 用例）覆盖上述层级与配置守卫。
- **Android 16 / API 36 模拟器设备验收**（AVD `Medium_Phone_API_36.1`，1080×2400，
  手势导航）：系统返回手势逐级验证通过——详情上压播放页返回只关播放页、播放页
  队列返回只收队列、播放页返回留详情、详情返回回首页、首页返回退桌面、图集返回
  留详情；手势中无预测式缩放预览。并用 alpha.11 旧包复现原 bug（返回 #1 播放页
  仍在、下方详情被弹；返回 #2 落到首页跳过详情），A/B 对照成立。
- 当前质量：903 tests / 0 analyzer issue；APK
  `dist/kikoe-0.1.0-alpha.12+12.apk`（69,211,954 bytes，SHA256
  `7D5F4FFCAA9C7954C64029CDC06AC1738FA4C90FB7DD0C5912533E030E51F395`，
  2026-11-24 13:01:59 构建，Gradle 178.6s；合并清单已确认
  `enableOnBackInvokedCallback="false"`）。

### 2026-12-01 · 五步欢迎引导页（登录前置重构 + 四页独立设置）
- 新增 `lib/ui/welcome/welcome_page.dart` 与 `AppRoutes.welcome` / `openWelcome`：
  冷启动由 `buildKikoeInitialHome` 依据 `AppSettings.welcomeCompleted` 决定首页；
  「设置 → 关于 → 欢迎引导」走根 Navigator 重开。
  引导流转重构为 5 步（删去原介绍页）：
  1. `1 / 5 · 登录`：主登录框居中占主体，去除冗余“免登录”说明文案，服务器选择卡片
     置于登录框下方；
  2. `2 / 5 · 外观与隐私`、`3 / 5 · 播放与下载`、`4 / 5 · AI 翻译`、`5 / 5 · ASR 歌词`：
     每个设置分类独立一页，配顶部 `_StepHeroBanner` 与各设置项功能说明，所有 API Key
     保持普通单行文本输入与 `Index` / `2B`·`9B`·`35B-A3B` 规范。
- 新增老用户升级识别：`AppSettings.load()` 区分全新空设置（写 `welcomeCompleted = false`
  以防中途退出下次被跳过）与已有配置；`AppServices.bootstrap()` 额外检查 `AuthState` /
  `SecureStore` / `MarkerStore` / 歌单 store / `AppDatabase.hasUserData()` 避免老用户
  重装/无 prefs 时误弹欢迎页；备份导出/恢复排除 `welcomeCompleted`。
- 抽取共享组件与状态：`lib/ui/settings/server_account_section.dart`（`ServerAccountController`、
  `AuthStatusBanner`、`ServerSelectionCard`、`AccountLoginCard`，并修正空自定义地址下
  `isAsmrOne` 误判）；`lib/ui/settings/settings_widgets.dart`（`SettingsSectionCard`
  使用 `Material` 容器、`StackedSettingRow` 支持可选 `subtitle` 与 `Expanded` 标题、
  `_PlainTextInputDialog` 托管控制器生命周期）；`TranslationController`
  增加 `uniformTextProvider` / `setTextScenesProvider` / `flush`。
- 同步主分支 `332f913` 后全量验证（Flutter 3.50.1 / Dart 3.14.0）：`dart format`
  0 变更、`flutter analyze --no-fatal-infos --no-pub` 0 error / 0 warning、
  `flutter test --no-pub` 在默认字体与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式下均 **914 / 914 全绿**
  （含 `welcome_page_test.dart` 8 用例与 `320×640 + 1.8×` 五步无溢出）。

### 2026-12-01 · 修复播放页下滑时黑屏（alpha.12 代码线，未重新打包）
- 现象：全屏播放页向下拖动时，播放页下方露出**纯黑背景**，看不到原本的首页 /
  详情页；松手回弹或路由关闭后才恢复。
- 根因：`AppRoutes.player` 的 `PageRouteBuilder` 默认 `opaque: true`，路由入场动画
  完成后 Overlay 会把下层 AppShell 移出舞台；页内跟手下滑（`AnimatedSlide`）期间
  还没有触发路由反向动画，所以下层根本没有被渲染，空白处即黑屏。
- 修复：播放页路由显式 `opaque: false`；下层 AppShell 在播放页打开期间保持渲染，
  下滑时透出原界面。路由自带 `ModalBarrier` 继续拦截下层点击/手势，
  `barrierColor` 仍为 null，不额外压暗。
- 回归：`test/widget/player_page_test.dart` 新增「真实播放页路由下滑过程中下层界面
  保持渲染（非黑屏）」：走 `AppRoutes.openPlayer` 真实路由，打开后与下划 100dp 时
  断言下层启动页仍在舞台（opaque 路由时该断言会失败），松手低于阈值回弹。
- 质量：在欢迎引导页主分支基础上 `flutter test` **915 / 915**（系统字体与
  `KIKOE_TEST_SKIP_FONTS=1` 两种模式均通过）；`flutter analyze --no-fatal-infos`
  0 error / 0 warning。版本保持 `0.1.0-alpha.12+12`，本轮未重新构建 APK；
  现有 alpha.12 APK 不包含本修复。

### 2026-12-01 · UI 布局、性能与一致性专项优化（alpha.12 代码线，未重新打包）
- **播放与重建隔离**：`PlaybackController` 拆分 `positionListenable` /
  `bufferedPositionListenable`（220ms 进度与缓冲不再触发整控制器通知）；
  `PlayerPage` 下滑退出改由局部 `_pageDrag` `ValueNotifier` + `ValueListenableBuilder`
  驱动，移除 `LayoutBuilder` 写 `_coverAreaHeight` 副作用，补充 `RepaintBoundary` 与切层
  `IgnorePointer`/`ExcludeFocus`；`MiniPlayer` 移除 `IntrinsicHeight`，改用固定高度与
  `Selector` + 跑马灯/进度条 `RepaintBoundary`。
- **玻璃效果与性能降级**：新增 `AppGlass` 设计 token 与 `GlassContainer.pill`，
  `AppEffects.glassEnabled` 升级为 `glassEnabledNotifier`，设置页外观分区新增
  「毛玻璃效果」开关（`AppSettings.enableGlassEffects`），与系统「减少动态效果」共同控制
  `BackdropFilter`；`AppShell` 底栏在不透明主体下移除无效模糊，改用半透明填充 + 顶边框；
  `LyricSourceSheet` 与队列菜单统一复用 `showPlayerGlassSheet`；播放页右上角更多菜单
  移除半透明全屏遮罩，菜单自身改用 `GlassContainer` 毛玻璃（降级回落不透明），
  前置小图标左对齐、文字居中对齐。
- **自适应布局与设计收敛**：`WorkSliverGrid` / `WorkGrid` 依据父约束宽度计算列数；
  首页搜索/词条/联想行、通用 pill 与播放进度时间行改用可变最小高度与 `1.8×` 无溢出；
  `CollectionPage` 浮动胶囊改由实测高度派生列表留白；`ProfilePage` 副标题移除 `FittedBox`
  改自然换行；详情顶栏加速淡入；首页词条与联想键增加类型前缀防止同名冲突。
- **清理与文档同步**：移除 `CategoryListPage`、`WorkLayout` / `WorkLayoutToggle` /
  `WorkRail`、`AppSpacing.radius*`；封面左右滑实验手势抽离为 `CoverScrubHost`；
  同步修正 §7.1 详情 AppBar 描述与各 docs 文档。
- **质量**：新增 `test/widget/work_grid_test.dart` 并扩充 9 份 widget 测试（+13 用例）；
  `dart format`、`flutter analyze --no-fatal-infos` 0 error/warning，
  `flutter test` 在系统字体与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式下均 **928 / 928 全绿**。
  本轮未重新构建 APK，版本保持 `0.1.0-alpha.12+12`。

### 2026-12-01 · 测试流程优化与冗余用例精简
- **统一默认测试字体与 CI 一致**：`test/helpers/test_env.dart` 的 `loadTestFonts()` 默认不再加载宿主机大体积中文字体（仅在显式设置 `KIKOE_TEST_LOAD_FONTS=1` 或 `KIKOE_TEST_FONT=<path>` 时加载），消除本地与 CI 字体差异以及门禁双跑两遍 `flutter test` 的冗余。
- **消除测试真实阻塞等待**：`DownloadEngine` 增加 `@visibleForTesting debugRetryDelays`，`downloads_engine_test` 自动重试用例从 ~6.7s 降至 <0.1s；`settleRealAsync` 默认等待由 80ms 降至 20ms；`asr_subtitle_library_test` 将固定 30 轮 1050ms 空转改为按条件早退的 `drainUntil`。
- **合并碎片化测试文件与 CI 优化**：合并 8 个 1–5 用例的碎片化测试文件（`playback_source_state_test`、`audio_channel_store_test`、`app_services_test` → `state_test`；`asr_task_store_test` → `asr_state_test`；`translation_image_test` → `translation_image_panel_test`；`work_grid_test` → `work_card_test`；`detail_meta_search_test` → `work_detail_page_test`；`library_review_lists_test` → `collection_page_test`），测试文件从 73 精简至 **65**；新增 `dart_test.yaml`；CI/Release 工作流切换 `--reporter github`。
- **削减不必要/高度重叠测试项**：在保持全部核心业务与设计守卫覆盖的前提下，精简 `app_shell_test`、`settings_page_test`、`profile_page_test`、`work_card_test`、`work_cover_test`、`pill_segmented_test`、`home_search_test`、`player_page_test`、`detail_file_tree_test` 中的纯样式常量断言、空壳测试与重复多尺寸循环（932 → **882** 用例）。
- **质量**：`dart format --output=none --set-exit-if-changed lib test` 0 变更、`flutter analyze --no-fatal-infos` 0 error / 0 warning、`flutter test` **882 / 882 全绿**。

---

## 12. 已知限制 / 技术债（不要误判为 bug）

- 桌面无音频输出，仅 UI/网络预览；播放控制器走模拟计时。
- iOS 工程完整但未真机验证后台音频/ATS/通知。
- 无 `integration_test` 端到端链路；回归以单元 + widget + 手工冒烟为主。
- 文档快照与关系表并存（下载队列/ASR 任务/专门播放列表部分仍是 JSON）。
- 第三方翻译/ASR 无 SLA；Index Nailong 仅部分语向；长字幕受输出 token 限制。
- ASR 直链提交成功后若 CDN 对阿里云不可达，任务会失败，当前不自动二次上传。
- 旧 ASR 字幕不会自动重排，需重新拆分/重新翻译。
- 未配置正式签名时 release APK 为 debug 签名，仅限本地验证。
- **预测式（渐进式）返回动画临时禁用**（Android 16 + targetSdk 36 默认开启）：
  根因是 Flutter 预测式返回手势按 observer 注册顺序派发，嵌套 Navigator 中
  压在播放页 / 全屏图片预览下方的页面会抢到手势。恢复条件：完成嵌套 Navigator
  的手势目标路由处理（手势只作用于根 Navigator 顶层路由），并同步移除
  `AndroidManifest` 开关与恢复 `PredictiveBackPageTransitionsBuilder`；
  恢复前需在 Android 16 真机复核（当前已在 API 36 模拟器完成 opt-out 与返回层级
  验收，并用 alpha.11 旧包复现原 bug 作 A/B 对照）。
- 截图仅本地 `docs/screenshots/`，不入库（可能含 R-18 封面）。

---

## 13. 快速定位

| 想改… | 看这里 |
| --- | --- |
| 首页/搜索 | `lib/ui/home/`、`lib/state/search_state.dart`、`work_list_controller.dart` |
| 详情/文件树 | `lib/ui/work/`、`lib/services/work/` |
| 播放/队列/歌词 | `lib/ui/player/`、`lib/state/playback/`、`lib/services/media/` |
| 返回键 / 路由层级 | `lib/ui/navigation/app_back.dart`、`app_routes.dart`、`lib/ui/shell/app_shell.dart` |
| ASR | `lib/state/asr_state.dart`、`lib/services/asr/`、`lib/ui/asr/` |
| 翻译 | `lib/services/translation/`、`lib/ui/translation/` |
| 下载/缓存 | `lib/services/download/`、`cache/`、`lib/state/downloads_state.dart` |
| 设置/主题/欢迎 | `lib/state/app_settings.dart`、`lib/ui/settings/`、`lib/ui/welcome/`、`lib/core/theme/` |
| 档案 | `lib/ui/profile/profile_page.dart` |
| DB | `lib/core/db/`、`docs/DB_SCHEMA.md` |
| 测试 harness | `test/helpers/test_app.dart`、`test/helpers/test_data.dart` |

> 最后核对：与本文件同提交的代码版本；任何不一致先修文档再继续开发。
