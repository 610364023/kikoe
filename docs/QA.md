# QA 验收报告

> 项目：Kikoe（Kikoeru / ASMR One Flutter 客户端）
> 环境：Flutter 3.32.5 · Dart 3.8.1 · Windows 10（主机）· Android 模拟器 1080×2400
> 负责人：qa-verifier · 最后更新：2026-11-01（第五轮功能回归）

## 1. 结论摘要

| 项目 | 结果 |
| --- | --- |
| `flutter analyze` | ✅ No issues found（0 error / 0 warning / 0 info） |
| `flutter test` | ✅ 全部通过（455 / 455） |
| 测试文件 | 30 个（单元 / 服务 / 翻译 19 + widget 测试 11） |
| 截图 | ✅ Android 模拟器真机截图 15 张（`real_*.png`，见 §5） |
| 构建产物 | ✅ Release APK `build/app/outputs/flutter-apk/app-release.apk`（63.68 MB，见 §4）；Windows 桌面版可预览（无音频，见 §6） |
| API Key / 凭证 | ✅ 仓库与 release 包不含任何个人凭证；构建未使用 `--dart-define` 注入 Key（用户自行在设置中配置） |
| 已知问题 | 见 §6（均为小问题 / 环境限制，不阻塞发布） |

## 2. 测试矩阵

### 2.1 单元 / 服务 / 翻译测试（19 个文件 / 381 用例）

| 文件 | 用例数 | 覆盖内容 |
| --- | --- | --- |
| `subtitle_parser_test.dart` | 24 | VTT / SRT / LRC / 纯文本解析、BOM/CRLF/HTML 清理、cueAt/indexAt 边界、LRC↔VTT 往返、真实 VTT（105 条）解析、`SubtitleAssembler` ASR 合并 |
| `models_test.dart` | 42 | Work / Tag / Circle / LanguageEdition / Pagination / WorkPage / TrackNode / PlayableTrack / `TrackTreeParser`（真实文件树 28 音频全部配对字幕；精确词干优先、全局评分兜底、一对一不重复、自然排序、多版本去重）/ PlaybackTrack / Download 模型 / 收藏歌单历史模型 / Auth / Review 模型；全部 JSON 往返 |
| `api_test.dart` | 37 | URL 归一化、封面/媒体地址与 token 注入、fetchWorks/fetchWork/fetchTracks/fetchPlayableTracks/searchWorks（`/search` → `/search?keyword=` → `/works?keyword=` 回退）、fetchRecommendations、fetchTags/fetchCircles/fetchVas、fetchMyReviews/putReview/deleteReview、登录/游客/错误映射、401 自动重登重试、ApiException 分类 |
| `utils_test.dart` | 19 | 时长 / 体积 / 速度 / 日期 / 数量 / 评分 / 价格 / 百分比格式化；RjUtils；常量与枚举 |
| `work_list_controller_test.dart` | 17 | 分页、错误态、hideNsfw / subtitleOnly 过滤、查询更新、dispose 竞态；`fetcher` 自定义数据源（推荐流） |
| `state_test.dart` | 25 | AppSettings（含 `detailTitleShowOriginal` 等）默认值与持久化、AuthState、SearchState、CollectionState、AppPaths |
| `services_test.dart` | 21 | MediaResolver、LyricCache、SubtitleRepository、AppServices.bootstrap（TagCatalog / MarkerStore 注入） |
| `tag_catalog_test.dart` | 19 | TagCatalog 加载 / 7 天缓存 TTL / 联想排序 / DSL / topTags / JSON 往返 |
| `playback_marker_test.dart` | 12 | PlaybackMarker JSON / 片段判定 / 时间格式化 / copyWith；MarkerStore 排序、导出、持久化、清除 |
| `collection_sync_test.dart` | 12 | 云端收藏同步：云端→本地合并、本地→云端推送、删除移除、分页、并发保护、失败降级重试、收藏联动、FavoriteEntry JSON 兼容 |
| `downloads_engine_test.dart` | 7 | 下载自动重试（5xx 2s/4s、4xx 不重试）、恢复续传、去重、错误文案、取消 |
| `work_cover_test.dart` | 12 | 4:3 兜底、真实比例注入与缓存、徽章开关、`coverUrl`/`CoverSize`、NSFW 模糊 |
| `translation_client_test.dart` | 25 | DeepSeek 客户端：端点拼接、请求体（模型/思考等级/目标语言）、错误与拒答启发式回退原文 |
| `translation_bing_client_test.dart` | 16 | **新增**：Bing 免费通道端点/语言映射/响应解析/错误回退 |
| `translation_detector_test.dart` | 15 | **新增**：目标语言检测（中/日/英、含大量 ASCII 的台本识别中文、已是目标语言跳过） |
| `translation_controller_test.dart` | 26 | **新增**：多场景渠道选择（DeepSeek / Bing）、缓存、无分块、批量行翻译、测试连接双渠道 |
| `translation_cache_test.dart` | 9 | 翻译缓存写入/命中/过期/清理与 key 归一化 |
| `translation_widgets_test.dart` | 19 | 翻译设置区块（逐场景开关+渠道）、`AutoTranslatedText`、文档翻译面板 |
| `asr_dashscope_test.dart` | 24 | **新增**：阿里云百炼 ASR 客户端（qwen-audio-3.1-asr-flash）：请求构造、响应解析、错误与取消、Key 优先级 |

### 2.2 Widget 测试（11 个文件 / 74 用例）

| 文件 | 用例数 | 覆盖页面 / 交互 |
| --- | --- | --- |
| `app_shell_test.dart` | 3 | 3 Tab（首页/资料库/**档案**）、无 AppShell 顶部搜索栏、搜索框仅首页、切 Tab 导航+迷你播放器常驻、同 Tab 回根 |
| `home_page_test.dart` | 6 | 首页 AppBar 搜索框、最新/热门/推荐（推荐走 `fetchRecommendations`）、仅 masonry 卡片、`WorkMetaPills` 彩色标签、无布局切换、隐藏 NSFW、进详情、错误态 |
| `home_search_test.dart` | 5 | **新增（替代已删除的独立搜索页测试）**：聚焦预选词（历史/热门标签/筛选/高级搜索）、联想 `home-suggest-*` → token chip、DSL 提交、文本搜索结果、取消回信息流、筛选面板、高级搜索面板 |
| `player_page_test.dart` | 25 | 封面模式单屏（真实比例封面、字幕纵深预览、三行标题、图标字幕/作品详情按钮、无分享/CV/角标）、三尺寸双模式无 overflow、播放控制、进度 seek、播放模式四态图标、选择字幕面板（含生成 ASR → AsrSheet）、A-B 三态与进度标记、**沉浸式标记列表**（marker-panel）、**沉浸式播放列表**（player-queue-list / 当前播放队列 / 最近播放 / 关闭返回封面）、歌词模式（进入/跟随/点行 seek/lyrics-close 退出）、下滑退出、缓冲环、定时/收藏/错误 |
| `mini_player_test.dart` | 6 | 无播放隐藏、曲目/歌词、播放键、播放列表键、左右滑切歌、点击进播放页、无歌词回退 |
| `work_detail_page_test.dart` | 7 | 封面+标题并列与 `detail-title-toggle`、信息内嵌头部（标签无 #/DLsite、社团+声优统一彩色 pill）、**专辑/原始双模式**与目录树（原始模式文件夹折叠/`.vtt` 隐藏/`.txt` 文档行）、播放全部、收藏、失败重试 |
| `collection_page_test.dart` | 5 | 资料库标题、下载管理二级入口、无布局切换、**收藏/播放列表/历史**三 Tab 空态、**新建收藏夹**（标题菜单→创建→切换）、**播放列表 Tab 展示持久化播放记录**（PersistentPlaylistStore） |
| `downloads_page_test.dart` | 3 | 空态、进行中任务与已完成作品、存储统计、暂停/取消 |
| `settings_page_test.dart` | 4 | 分组渲染与账号状态、主题模式、存储与关于、下载并发数、翻译分组、详情页标题默认原文开关（设置页第五轮重设计后仍全绿） |
| `profile_page_test.dart` | 6 | **新增**：档案页账号卡片（未登录/已登录+退出确认）、云端同步区、统计 4 项、数据区（存储占用/清理缓存确认/下载管理/导出弹窗/导入弹窗）、详细设置二级入口、360×640 无 overflow |
| `server_setup_page_test.dart` | 4 | 首次启动欢迎页、服务器预设与登录表单、自定义服务器 + 测试连接 + 匿名保存、空用户名校验 |

测试基础设施位于 `test/helpers/`：

- `FakeKikoeruApi`：不联网 API 假实现（分页/错误/延迟、tags/circles/vas raw、fetchRecommendations、/review 三方法、调用记录）；
- `FakePlaybackController`：内存播放控制器（队列/进度/歌词/歌词来源/标记/定时/AB/错误注入），实现 `availableLyricSources/selectLyricSource/hasLyric` 等接口；
- `FakeDownloadsState`、`FakeSearchState`（可注入历史）、`FakeTagCatalog`、`FakeMarkerStore`：确定性状态；
- `TestHarness`：按 `lib/app.dart` 相同 Provider 结构注入依赖（含 `TagCatalog`、`MarkerStore`），加载真实系统字体渲染；
- `Fixtures`：读取 `docs/probe_*.json` / `probe_*.vtt` 真实接口样例；
- `drainImageCacheTimers()` / `settleRealAsync` / `flushTimers`：处理 cache manager 10s 定时器、真实异步与 300ms 合并写盘。

## 3. 执行记录

```text
$ flutter analyze
No issues found!

$ flutter test
All tests passed!   (455 / 455)
```

| 统计项 | 数值 |
| --- | --- |
| 测试文件 | 30（单元 / 服务 / 翻译 19 + widget 测试 11） |
| 用例总数 | **455**（`flutter test` 统计 +455） |
| 通过率 | **100%**（0 失败 / 0 跳过） |

> 说明：`test/helpers/` 为测试基础设施，不含用例；独立搜索页已合并进首页，原 `search_page_test.dart` 已删除，由 `home_search_test.dart` 覆盖集成搜索；第五轮新增 `profile_page_test.dart`（档案页）并覆盖资料库持久播放列表、播放页沉浸式队列/标记面板等；截图由 Android 模拟器真机运行生成。

## 4. 构建与运行验证

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze` | ✅ 0 issue |
| 测试 | `flutter test` | ✅ 447 / 447 |
| Android Release APK | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（66,771,911 bytes / 63.68 MB，debug 签名；2026-11-01 21:13 构建，Gradle `assembleRelease` 65.0s）；已同步 `dist/kikoe-1.0.0-release.apk` |
| Android 真机运行 | Android 模拟器（1080×2400）+ ASMR One 真实网络 | ✅ 第五轮验收：3 Tab（首页/资料库/档案）、档案页与设置页重设计（毛玻璃 AppBar/统一圆角）、首页集成搜索/推荐/彩色 pill 卡片、详情专辑·原始双模式/缓存秒开/长按多选、沉浸式播放列表与标记面板、歌词动画与滑动回封面、资料库收藏夹与持久播放列表、翻译（DeepSeek/Bing）、ASR（百炼）全部通过 |
| Windows 桌面 | `flutter build windows --debug` / `flutter run -d windows` | ✅ 可运行预览，产物：`build/windows/x64/runner/Debug/kikoe.exe`（桌面无音频输出，见 §6） |

## 5. 截图清单（`docs/screenshots/`）

> 第五轮功能验收后真机截图，命名 `real_*.png`（1080×2400 Android 模拟器，共 15 张；旧图已清理）。

| 文件 | 内容 |
| --- | --- |
| `real_01_home_cards.png` | 首页卡片流：小阴影边框 + 淡灰标签 + 社团在前彩色 pill + 底栏 首页/资料库/档案 |
| `real_02_home_search.png` | 首页内联搜索：历史 / 热门标签 / 筛选 / 高级搜索 |
| `real_03_search_results.png` | 同页搜索结果 + 取消搜索 |
| `real_04_recommend.png` | 推荐 Tab |
| `real_05_detail_album.png` | 详情-专辑模式：主列表路径 WAV/无SE、平铺无序号、下载全部/收藏、多语言 pill |
| `real_06_detail_original.png` | 详情-原始模式：完整目录树、显示扩展名与字幕文件 |
| `real_07_detail_multiselect.png` | 长按多选：全选 / 加入播放队列 / 下载 / 退出 |
| `real_08_player.png` | 播放页：译文标题三行、字幕纵深、图标字幕/作品详情 |
| `real_09_player_queue.png` | 沉浸式播放列表：主体替换、模糊背景、当前队列、按钮高亮 |
| `real_10_lyrics.png` | 歌词页：边缘渐隐、平滑进度条、右下角图标跟随按钮、行末时间 |
| `real_11_lyric_source.png` | 选择字幕菜单：内嵌 / 关闭 / 生成 ASR 歌词，暗色模糊 |
| `real_12_library.png` | 资料库：收藏 / 播放列表 / 历史 + 收藏夹倒三角菜单 |
| `real_13_library_playlist.png` | 持久化播放列表：跨作品记录 / 清空 / 下载状态 |
| `real_14_profile.png` | 档案页：账号 / 云端 / 统计 / 数据 / 设置入口 |
| `real_15_settings.png` | 设置页重设计：分区卡片、统一圆角/对齐、毛玻璃 AppBar |
## 6. 已知问题与限制

| 级别 | 问题 | 说明 / 处理 |
| --- | --- | --- |
| 低 | 登录失败提示偏泛化 | 错误密码时显示「登录状态已失效，请重新登录」而非「账号或密码错误」；不影响登录流程 |
| 低 | 登录输入框中文 IME 自动化测试限制 | widget 测试用 `enterText` 注入文本，不模拟真机中文输入法候选过程；真机可正常输入 |
| 低 | 封面真实比例需要一次图片解码 | 首屏 4:3 占位，解码后按真实比例渲染并缓存（上限 800 条）；弱网首屏可能有轻微比例切换 |
| 低 | 毛玻璃 AppBar 覆盖范围 | 第五轮已用于档案/设置/服务器页与底部导航；其余页面（首页/资料库/详情/播放）仍为不透明 AppBar，后续可按 `glassAppBar()` 逐步接入 |\n| 低 | AI 翻译拒答启发式 | 拒答/非法输出按启发式回退原文，个别模型措辞可能误判；可在后续调整启发式 |
| 中 | AI 翻译 / ASR 需要用户自备 Key | 翻译：DeepSeek 需 Key，Bing 免费无需 Key；ASR：OpenAI 兼容或阿里云百炼需 Key。项目不内置任何凭证（release 未用 dart-define 注入）；文本/音频会发送到所配置服务，费用与合规由用户确认 |
| 中 | 桌面端无音频输出 | Windows/Linux 缺少 `just_audio` 原生实现，播放降级为演示模式，仅用于 UI 预览 |
| 中 | iOS 未真机验证 | 已配置后台音频与 ATS，但未在 iOS 真机测试；下载磁盘空间预检在 iOS 跳过 |
| 中 | 自建服务器兼容性 | 不同 Kikoeru 分叉接口/鉴权存在差异，客户端已做搜索/字幕/媒体回退，不能覆盖所有部署 |
| 低 | 移动网络/服务器限流 | 部分作品需登录、限速或禁止下载，UI 给出对应错误提示 |

## 7. 复现方式

```bash
flutter pub get
flutter analyze          # 0 issue
flutter test             # 455 / 455 全绿
flutter run -d windows   # 桌面预览（无音频）
flutter run              # Android 真机 / 模拟器
flutter build apk --release  # 发布包（不要注入任何 API Key）
```
