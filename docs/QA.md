# QA 验收报告

> 项目：Kikoe（Kikoeru / ASMR One Flutter 客户端）
> 环境：Flutter 3.32.5 · Dart 3.8.1 · Windows 10（主机）· Android 模拟器
> 负责人：qa-verifier · 最后更新：2026-11-01（第三轮 UI / 功能回归）

## 1. 结论摘要

| 项目 | 结果 |
| --- | --- |
| `flutter analyze` | ✅ No issues found（0 error / 0 warning / 0 info） |
| `flutter test` | ✅ 全部通过（376 / 376） |
| 测试文件 | 26 个（单元 / 服务 / 翻译 16 + widget 测试 10） |
| 截图 | ✅ Android 模拟器真机截图 15 张（`real_*.png`，见 §5） |
| 构建产物 | ✅ Release APK `build/app/outputs/flutter-apk/app-release.apk`（63.83 MB，见 §4）；Windows 桌面版（Lead 验证） |
| 已知问题 | 见 §6（均为小问题 / 环境限制，不阻塞发布） |

## 2. 测试矩阵

### 2.1 单元 / 服务 / 翻译测试（16 个文件 / 315 用例）

| 文件 | 用例数 | 覆盖内容 |
| --- | --- | --- |
| `subtitle_parser_test.dart` | 24 | VTT / SRT / LRC / 纯文本解析、BOM/CRLF/HTML 清理、cueAt/indexAt 边界、LRC↔VTT 往返、真实 VTT（105 条）解析、`SubtitleAssembler` ASR 合并（补齐时长、同文本合并、乱序） |
| `models_test.dart` | 42 | Work / Tag / Circle / LanguageEdition / Pagination / WorkPage / TrackNode / PlayableTrack / `TrackTreeParser`（真实文件树 28 音频全部配对字幕；精确词干优先、全局评分兜底、一对一不重复、自然排序、多版本 `dedupeVersions`）/ PlaybackTrack / Download 模型 / 收藏歌单历史模型 / Auth / Review 模型；全部 JSON 往返 |
| `api_test.dart` | 37 | `normalizeBaseUrl`（scheme 补全、尾斜杠、误填 `/api`）；`coverUrl`；`resolveMediaUrl`（相对路径、同源 token 注入、CDN 不注入）；fetchWorks/fetchWork/fetchTracks/fetchPlayableTracks/searchWorks 参数与回退；fetchTags/fetchCircles/fetchVas 原始列表；fetchMyReviews/putReview/deleteReview（`/review`）；登录/游客/错误映射；401 自动重登重试；ApiException 分类与友好文案 |
| `utils_test.dart` | 19 | 时长 / 体积 / 速度 / 剩余时间 / 日期 / 相对时间 / 数量 / 评分 / 价格 / 百分比格式化；RjUtils；常量与枚举 |
| `work_list_controller_test.dart` | 17 | 分页（首屏 / 加载更多 / 去重 / 刷新 / loading 状态）、错误态与友好文案、hideNsfw / subtitleOnly 过滤、查询条件更新、dispose 竞态；HomeFeedState 多轨初始化 |
| `state_test.dart` | 25 | AppSettings 默认值与持久化、AuthState 登录/游客/冷启动 token 校验/切换服务器/401；SearchState 搜索、历史去重限量与持久化、tags 排序；CollectionState 收藏/歌单/历史及持久化；AppPaths |
| `services_test.dart` | 21 | MediaResolver（本地下载优先、清单回退、音质偏好、token headers）；LyricCache；SubtitleRepository（缓存优先、网络解析、forceRefresh、错误静默）；AppServices.bootstrap（含 TagCatalog / MarkerStore 注入） |
| `tag_catalog_test.dart` | 19 | TagCatalog 加载、重复 ensureLoaded 去重、7 天 TTL 过期重拉、本地缓存命中（新实例 0 网络请求）、refresh、失败降级、dispose；`suggest` 排序 / limit / 大小写与空白归一 / displayName·aliases / 类型与 `$tag:`/`$circle:`/`$va:` DSL / 去重；`topTags`；`TagSuggestion` JSON 与 `Tag` 扩展 |
| `playback_marker_test.dart` | 12 | **新增（第三轮）**：PlaybackMarker JSON 往返 / 缺省与未知 kind 回退 / `isSegment`·`duration` / `formatTime`·`timeLabel`·`subtitleLabel` / copyWith；MarkerStore 初始化、add·forTrack·forWork 排序、update·rename·remove、clear 按作品/全部、exportJson 过滤、exportToFile 落盘、新实例持久化 |
| `collection_sync_test.dart` | 12 | **新增（第三轮）**：云端收藏同步 canSync 规则与未登录提示；云端→本地新增/合并（评分/进度/时间/cloudSynced）；本地→云端推送（progress=marked）；云端删除移除本地已同步项；分页 120 条=3 页；并发调用只执行一次；接口失败友好文案；单条推送失败不阻塞且下次重试；收藏/取消收藏联动 putReview/deleteReview；FavoriteEntry 新字段 JSON 与旧数据兼容 |
| `downloads_engine_test.dart` | 7 | **新增（第三轮）**：下载引擎重试（5xx 退避 2s/4s 后成功、4xx 不重试）、任务恢复与续传、并发/去重、4xx 错误文案、暂停/取消；用例间持久化索引隔离 |
| `work_cover_test.dart` | 12 | 无网络/失败回退 4:3、自定义 `fallbackAspectRatio`、`debugSetAspectRatio` 真实比例与缓存命中、缓存清理、宽度自适应、RJ/日期/字幕徽章开关、`coverUrl` / `CoverSize`、NSFW 模糊、渲染无异常 |
| `translation_cache_test.dart` | 9 | **新增（第三轮）**：翻译缓存写入/命中/过期/清理与 key 归一化 |
| `translation_client_test.dart` | 25 | **新增（第三轮）**：DeepSeek 客户端端点拼接、请求体（model/思考等级/目标语言）、4xx/5xx/超时错误、拒答启发式回退原文、并发与批处理 |
| `translation_controller_test.dart` | 19 | **新增（第三轮）**：多场景（标题/文件名/文档/歌词）翻译流程、缓存复用、开关与目标语言、失败降级、批量行翻译 |
| `translation_widgets_test.dart` | 15 | **新增（第三轮）**：翻译设置区块（开关/场景/语言/思考等级/服务地址/Key）、`AutoTranslatedText` 显示/回退、文档翻译面板打开与加载 |

### 2.2 Widget 测试（10 个文件 / 61 用例）

| 文件 | 用例数 | 覆盖页面 / 交互 |
| --- | --- | --- |
| `home_page_test.dart` | 7 | 品牌顶栏 + 最新/热门/高分三排序 + 布局切换 + 搜索入口；masonry 卡片信息流（`work-card-<id>`）；切 Tab 触发对应 order；布局切列表渲染 `work-row-<id>` 并持久化；隐藏 NSFW；点卡片进详情；点搜索进搜索页；错误态 |
| `search_page_test.dart` | 9 | 仅提交搜索、热门标签空态、空目录引导、TagCatalog 实时联想（标签/社团/声优 + 点击填充 DSL）、结果统计/卡片/布局切换、无结果空态、筛选面板（排序/方向/仅字幕/隐藏 R18/应用/重置）、历史复搜与确认清空、种子查询自动提交 |
| `player_page_test.dart` | 20 | 空状态；封面模式单屏（真实比例 `player-cover-box` 4:3 兜底、`player-lyrics-preview-area`、`player-bottom-controls`、无 Scrollable）；360×640/393×852/800×1280 双模式无 overflow；播放/暂停/上下曲/循环；进度条拖动 + **封面左右滑动微调**（标准 5s/格 +25s、精细 1s/格 +5s、落底部控制栏取消恢复原进度）；更多菜单（定时/倍速/音量/随机/选择字幕/音质）；**选择字幕面板**（来源列表/当前选中/切换关闭歌词/关闭/生成 ASR）；A-B 单击 A→B+循环→清除；长按标记管理/保存标记点/保存时间段、进度条标记；歌词模式（进入/点行 seek/收起/系统返回/默认跟随）；无歌词紧凑按钮直接打开 ASR 面板；歌词模式空态；定时/队列/收藏/错误提示 |
| `app_shell_test.dart` | 3 | **新增（第三轮）**：底部导航五个标签常驻、首页默认内容；切换标签时导航栏与迷你播放器常驻（设置/下载/搜索）；再次点击当前标签回到该标签根页面（内部 Navigator） |
| `work_detail_page_test.dart` | 4 | 详情信息内嵌头部、曲目列表（滚动）、播放全部交给播放器、收藏切换、加载失败重试 |
| `collection_page_test.dart` | 4 | 收藏/歌单/历史三 Tab 空态、收藏网格、播放历史、新建歌单 |
| `downloads_page_test.dart` | 3 | 空态、进行中任务与已完成作品、存储统计、暂停/取消按钮 |
| `settings_page_test.dart` | 4 | 分组渲染与账号状态、主题模式切换、存储与关于、下载设置并发数、**AI 翻译分组** |
| `server_setup_page_test.dart` | 4 | 首次启动欢迎页、服务器预设与登录表单、自定义服务器 + 测试连接 + 匿名保存、空用户名校验 |
| `mini_player_test.dart` | 3 | 无播放隐藏、曲目信息与歌词行、播放控制、无歌词回退作品名 |

测试基础设施位于 `test/helpers/`：

- `FakeKikoeruApi`：不联网的 API 假实现（分页/错误/延迟、tags/circles/vas 原始数据、fetchMyReviews/putReview/deleteReview、调用记录）；
- `FakePlaybackController`：内存播放控制器（队列/进度/歌词/歌词来源/定时/AB/标记/错误注入），并实现 `availableLyricSources/selectLyricSource/hasLyric` 等新接口；
- `FakeDownloadsState`、`FakeSearchState`、`FakeTagCatalog`、`FakeMarkerStore`：确定性下载/搜索/标签目录/标记存储（同步、无文件 IO）；
- `TestHarness`：按 `lib/app.dart` 相同 Provider 结构注入依赖（含 `TagCatalog`、`MarkerStore`），并加载真实系统字体做 widget 渲染；
- `TestPathProviderPlatform` + SharedPreferences mock：应用私有目录指向临时目录；
- `Fixtures`：读取 `docs/probe_*.json` 真实接口样例；
- `drainImageCacheTimers()`：推进 flutter_cache_manager 的 10s 清理定时器，避免 widget 测试残留 pending timer；`settleRealAsync` / `flushTimers` 处理真实异步与 300ms 合并写盘。

## 3. 执行记录

```text
$ flutter analyze
No issues found!

$ flutter test
All tests passed!   (376 / 376)
```

| 统计项 | 数值 |
| --- | --- |
| 测试文件 | 26（单元 / 服务 / 翻译 16 + widget 测试 10） |
| 用例总数 | **376**（`flutter test` 统计 +376） |
| 通过率 | **100%**（0 失败 / 0 跳过） |

> 说明：`test/helpers/` 为测试基础设施，不含用例；截图由 Android 模拟器真机运行生成，非 widget 截图。

## 4. 构建与运行验证

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze` | ✅ 0 issue |
| 测试 | `flutter test` | ✅ 376 / 376 |
| Android Release APK | `flutter build apk --release` | ✅ `build/app/outputs/flutter-apk/app-release.apk`（66,935,319 bytes / 63.83 MB，debug 签名；2026-11-01 12:11 构建，Gradle `assembleRelease` 58.8s）；已同步 `dist/kikoe-1.0.0-release.apk` |
| Android 真机运行 | Android 模拟器（1080×2400）+ ASMR One 真实网络 | ✅ 第三轮整体验收：AI 翻译（标题/文件名/文档/歌词）、播放页滑动微调/选择字幕/标记、歌词模式、详情信息内嵌头部、底部导航 + 迷你播放器常驻、云端收藏同步、下载健壮性、设置翻译分组全部通过（截图见 §5） |
| Windows 桌面 | `flutter build windows --debug` / `flutter run -d windows` | ✅ 可运行预览，产物：`build/windows/x64/runner/Debug/kikoe.exe`（桌面无音频输出，见 §6） |

## 5. 截图清单（`docs/screenshots/`）

> 第三轮功能验收后重新真机截图，命名 `real_*.png`（1080×2400 Android 模拟器，共 15 张）。旧 `android_*.png` / 上一轮同名文件已被替换。

| 文件 | 内容 |
| --- | --- |
| `real_01_home_cards.png` | 首页：最新排序卡片信息流（AI 翻译标题、完整封面/标签/布局切换） |
| `real_02_home_list.png` | 首页：列表布局 |
| `real_03_search.png` | 搜索页：初始态（热门标签 / 筛选入口） |
| `real_04_search_suggestions.png` | 搜索页：标签 / 社团联想浮层 |
| `real_05_search_results.png` | 搜索页：结果卡片流与统计 |
| `real_06_detail.png` | 作品详情：全部信息/徽章/标签内嵌头部，操作区与首屏曲目 |
| `real_07_player.png` | 播放页：真实比例封面（无白边）、CV、歌词预览、进度与主控件 |
| `real_08_lyrics_fullscreen.png` | 歌词模式：当前行高亮 + 行进度条 + 底部控制栏 |
| `real_09_queue.png` | 播放队列面板 |
| `real_10_settings.png` | 设置页：AI 翻译分组等 |
| `real_11_collection.png` | 收藏页：云端同步状态条 |
| `real_12_downloads.png` | 下载页：任务进度/速度/剩余时间与存储统计 |
| `real_13_scrub.png` | 播放页封面左右滑动微调（刻度尺 / 相对调整量） |
| `real_14_marker_manage.png` | 播放标记管理面板（点/段标记、循环、重命名、删除、导出） |
| `real_15_lyric_source.png` | 选择字幕面板（内嵌字幕 / ASR / 关闭歌词 + 生成 ASR） |

## 6. 已知问题与限制

| 级别 | 问题 | 说明 / 处理 |
| --- | --- | --- |
| 低 | 登录失败提示偏泛化 | 错误密码时 `AuthState` 采用 `ApiException.friendlyMessage`，显示「登录状态已失效，请重新登录」，而非「账号或密码错误」；不影响登录流程，后续可区分登录场景文案 |
| 低 | 登录输入框的中文 IME 自动化测试限制 | widget 测试通过 `enterText` 注入文本，不模拟真机中文输入法候选与组词过程；真机上可正常输入中文用户名 |
| 低 | 封面真实比例需要一次图片解码 | 首屏在图片解码前使用 4:3 占位（无网络/失败时保持 4:3），解码完成后按真实比例渲染并缓存（上限 800 条）；弱网首屏可能有轻微比例切换 |
| 低 | AI 翻译拒答启发式 | 模型拒答/输出非法时按启发式回退原文（不做二次请求重试）；个别模型措辞可能被误判为拒答，可在后续调整启发式 |
| 中 | 桌面端无音频输出 | Windows/Linux 缺少 `just_audio` 原生实现，播放控制器降级为演示模式（进度/切歌/定时/AB 可用但无声），仅用于 UI 预览 |
| 中 | ASR / AI 翻译需第三方服务 | 分别需要 OpenAI 兼容 ASR 与 DeepSeek 兼容翻译接口与 Key；上传、计费与内容合规由所配置服务决定 |
| 中 | iOS 未真机验证 | 工程已配置后台音频与 ATS，但未在 iOS 真机测试；下载磁盘空间预检在 iOS 上跳过（平台限制），仅做失败提示 |
| 中 | 自建服务器兼容性 | 不同 Kikoeru 分叉接口/鉴权存在差异，客户端已做搜索/字幕/媒体回退，但不能覆盖所有部署 |
| 低 | 移动网络/服务器限流 | 部分作品需登录、限速或禁止下载，UI 给出对应错误提示 |

## 7. 复现方式

```bash
flutter pub get
flutter analyze          # 0 issue
flutter test             # 376 / 376 全绿
flutter run -d windows   # 桌面预览（无音频）
flutter run              # Android 真机 / 模拟器
flutter build apk --release  # 发布包
```
