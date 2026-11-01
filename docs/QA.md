# QA 验收报告

> 项目：Kikoe（Kikoeru / ASMR One Flutter 客户端）
> 环境：Flutter 3.32.5 · Dart 3.8.1 · Windows 10（主机）· Android 模拟器
> 负责人：qa-verifier · 最后更新：2026-11-01（UI 返工回归）

## 1. 结论摘要

| 项目 | 结果 |
| --- | --- |
| `flutter analyze` | ✅ No issues found（0 error / 0 warning / 0 info） |
| `flutter test` | ✅ 全部通过（267 / 267） |
| 测试文件 | 18 个（单元测试 8 + widget 测试 10） |
| 截图 | ✅ Android 模拟器真机截图 12 张（`real_*.png`，见 §5） |
| 构建产物 | ✅ Release APK `build/app/outputs/flutter-apk/app-release.apk`（62.63 MB，见 §4）；Windows 桌面版（Lead 验证） |
| 已知问题 | 见 §6（均为小问题 / 环境限制，不阻塞发布） |

## 2. 测试矩阵

### 2.1 单元测试（8 个文件 / 204 用例）

| 文件 | 用例数 | 覆盖内容 |
| --- | --- | --- |
| `subtitle_parser_test.dart` | 24 | VTT / SRT / LRC / 纯文本解析、BOM/CRLF/HTML 清理、cueAt/indexAt 边界、LRC↔VTT 往返、真实 VTT（105 条）解析、`SubtitleAssembler` ASR 合并（补齐时长、同文本合并、乱序） |
| `models_test.dart` | 42 | Work / Tag / Circle / LanguageEdition / Pagination / WorkPage / TrackNode / PlayableTrack / `TrackTreeParser`（真实文件树 28 音频全部配对字幕；精确词干优先、全局评分兜底、一对一不重复、自然排序、多版本 `dedupeVersions`）/ PlaybackTrack / Download 模型 / 收藏歌单历史模型 / Auth 模型；全部 JSON 往返 |
| `api_test.dart` | 37 | `normalizeBaseUrl`（scheme 补全、尾斜杠、误填 `/api`）；`coverUrl`（asmrOne / 自建 / 已有地址）；`resolveMediaUrl`（相对路径、同源 token 注入、CDN 不注入、已有 token 不重复）；fetchWorks/fetchWork/fetchTracks/fetchPlayableTracks/searchWorks（调用序：`/search/{kw}` → `/search?keyword=` → `/works?keyword=`）参数与回退；fetchTags/fetchCircles/fetchVas 原始列表；登录/游客/错误映射；401 自动重登重试；ApiException 分类与友好文案 |
| `utils_test.dart` | 19 | 时长 / 体积 / 速度 / 剩余时间 / 日期 / 相对时间 / 数量 / 评分 / 价格 / 百分比格式化；RjUtils 提取/校验/转换；常量与枚举 |
| `work_list_controller_test.dart` | 17 | 分页（首屏 / 加载更多 / 去重 / 刷新 / loading 状态）、错误态与友好文案、hideNsfw / subtitleOnly 过滤、查询条件更新、dispose 竞态；HomeFeedState 多轨初始化 |
| `state_test.dart` | 25 | AppSettings 默认值与持久化、AuthState 登录/游客/冷启动 token 校验/切换服务器/401；SearchState 搜索、历史去重限量与持久化、tags 排序；CollectionState 收藏/歌单/历史及持久化；AppPaths |
| `services_test.dart` | 21 | MediaResolver（本地下载优先、清单回退、音质偏好、token headers）；LyricCache（文件名清洗、VTT/LRC/ASR 缓存读写、删除、统计）；SubtitleRepository（缓存优先、网络解析、forceRefresh、错误静默）；AppServices.bootstrap（含 TagCatalog 注入） |
| `tag_catalog_test.dart` | 19 | **新增**：TagCatalog 加载（tags/circles/vas + ready/loading 状态）、重复 ensureLoaded 不重复请求、本地缓存命中（新实例 0 网络请求）、7 天 TTL 过期重拉、refresh、接口失败静默降级、dispose 安全；`suggest`：空查询/无匹配、精确 > 前缀 > 包含排序、count 次级排序、默认 limit 8 / 自定义 limit、大小写与空白归一化、displayName/aliases 匹配、标签/社团/声优类型与 `$tag:` / `$circle:` / `$va:` DSL、同类型去重跨类型保留；`topTags` 计数降序；`TagSuggestion` JSON 往返、类型 fromName 回退、Tag 扩展转换 |

### 2.2 Widget 测试（10 个文件 / 63 用例）

| 文件 | 用例数 | 覆盖页面 / 交互 |
| --- | --- | --- |
| `home_page_test.dart` | 7 | **重写（新首页）**：品牌顶栏 + 最新/热门/高分三排序分段切换 + 布局切换 + 搜索入口；masonry 卡片信息流（`work-card-<id>`）；切 Tab 触发对应 order 请求（release / dlCount / rate）；布局切列表渲染 `work-row-<id>` 并持久化；首页隐藏 NSFW 过滤；点卡片进详情；点搜索进搜索页；加载失败错误态 |
| `search_page_test.dart` | 9 | **重写（新搜索）**：仅提交搜索模式、热门标签空态、空目录引导文案、TagCatalog 实时联想浮层（标签/社团/声优 + 点击填充 `$tag:耳かき$` DSL）、结果统计/卡片/布局切换、无结果空态、筛选面板（排序字段/方向、仅字幕、隐藏 R18、应用/重置，applyQuery 断言）、搜索历史复搜与确认清空、种子查询自动提交 |
| `player_page_test.dart` | 13 | **重写（新播放页双模式）**：空状态；封面模式单屏固定（封面/歌词预览/进度/主控件等 Key，无 Scrollable）；360×640 / 393×852 / 800×1280 封面+歌词双模式无 overflow；播放/暂停/上下一首/循环；拖动 seek + ±10s；更多菜单（随机/定时/A-B/倍速/音量）；歌词预览点击进入歌词模式（ListView、来源标签、无封面/分享、底部控件可用）、点歌词区/收起按钮/系统返回键退出；无歌词紧凑提示与 ASR 引导；定时关闭面板；播放队列；收藏切换；错误提示 |
| `work_cover_test.dart` | 12 | **新增**：无网络/加载失败回退 4:3、自定义 `fallbackAspectRatio`、`debugSetAspectRatio` 注入真实比例（16:9）与缓存命中、未命中走兜底、缓存清理、宽度自适应、RJ/日期/字幕徽章与分别关闭、无日期、`coverUrl` / `CoverSize`、NSFW 模糊设置与 `blurWhenNsFW` 关闭、渲染无异常 |
| `work_detail_page_test.dart` | 4 | 详情紧凑头部（小封面 + 完整标题/社团/RJ/日期/评分）、曲目列表（滚动）、播放全部交给播放器、收藏切换、加载失败重试 |
| `collection_page_test.dart` | 4 | 收藏/歌单/历史三 Tab 空态、收藏网格、播放历史、新建歌单 |
| `downloads_page_test.dart` | 3 | 空态、进行中任务与已完成作品、存储统计、暂停/取消按钮 |
| `settings_page_test.dart` | 4 | 分组渲染与账号状态、主题模式切换、存储与关于、下载设置并发数 |
| `server_setup_page_test.dart` | 4 | 首次启动欢迎页、服务器预设与登录表单、自定义服务器 + 测试连接 + 匿名保存、空用户名校验 |
| `mini_player_test.dart` | 3 | 无播放隐藏、曲目信息与歌词行、播放控制、无歌词回退作品名 |

测试基础设施位于 `test/helpers/`：

- `FakeKikoeruApi`：不联网的 API 假实现（可注入分页、错误、延迟、tags/circles/vas 原始数据与调用记录）；
- `FakePlaybackController`：内存播放控制器（队列/进度/歌词/定时/AB/错误注入）；
- `FakeDownloadsState`、`FakeSearchState`、`FakeTagCatalog`：确定性下载/搜索/标签目录状态（同步、无文件 IO）；
- `TestHarness`：按 `lib/app.dart` 相同 Provider 结构注入依赖（含 `TagCatalog`），并加载真实系统字体做 widget 渲染；
- `TestPathProviderPlatform` + SharedPreferences mock：应用私有目录指向临时目录；
- `Fixtures`：读取 `docs/probe_*.json` 真实接口样例；
- `drainImageCacheTimers()`：推进 flutter_cache_manager 的 10s 清理定时器，避免 widget 测试残留 pending timer；`settleRealAsync` / `flushTimers` 处理真实异步与 300ms 合并写盘。

## 3. 执行记录

```text
$ flutter analyze
No issues found!

$ flutter test
All tests passed!   (267 / 267)
```

| 统计项 | 数值 |
| --- | --- |
| 测试文件 | 18（单元测试 8 + widget 测试 10） |
| 用例总数 | **267**（`flutter test` 统计 +267） |
| 通过率 | **100%**（0 失败 / 0 跳过） |

> 说明：`test/helpers/` 为测试基础设施，不含用例；截图由 Android 模拟器真机运行生成，非 widget 截图。

## 4. 构建与运行验证

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze` | ✅ 0 issue |
| 测试 | `flutter test` | ✅ 267 / 267 |
| Android Release APK | `flutter build apk --release` | ✅ `build/app/outputs/flutter-apk/app-release.apk`（65,673,547 bytes / 62.63 MB，debug 签名；2026-11-01 09:27 构建，Gradle `assembleRelease` 68.3s）；已同步 `dist/kikoe-1.0.0-release.apk` |
| Android 真机运行 | Android 模拟器（1080×2400）+ ASMR One 真实网络 | ✅ UI 返工后整体验收：首页卡片流/列表、搜索联想与结果、详情紧凑头部、播放页双模式、全屏歌词、队列、设置、收藏、下载全部通过（截图见 §5） |
| Windows 桌面 | `flutter build windows --debug` / `flutter run -d windows` | ✅ 可运行预览，产物：`build/windows/x64/runner/Debug/kikoe.exe`（桌面无音频输出，见 §6） |

## 5. 截图清单（`docs/screenshots/`）

> 本轮 UI 返工后重新真机截图，命名 `real_*.png`（1080×2400 Android 模拟器）。旧 `android_*.png` 已被替换（保留清单以 Lead 最终通知为准）。

| 文件 | 内容 |
| --- | --- |
| `real_01_home_cards.png` | 首页：最新排序卡片信息流（完整封面 / 标题 / 标签 / 布局切换） |
| `real_02_home_list.png` | 首页：列表布局（WorkListRow） |
| `real_03_search.png` | 搜索页：初始态（热门标签 / 筛选入口） |
| `real_04_search_suggestions.png` | 搜索页：标签 / 社团联想浮层 |
| `real_05_search_results.png` | 搜索页：结果卡片流与统计 |
| `real_06_detail.png` | 作品详情：紧凑头部（小封面 + 完整标题/元信息）与操作区 |
| `real_07_player.png` | 播放页：封面模式（单屏固定、CV、歌词预览、进度与主控件） |
| `real_08_lyrics_fullscreen.png` | 歌词模式：全屏歌词（当前行高亮、底部控制栏） |
| `real_09_queue.png` | 播放队列面板 |
| `real_10_settings.png` | 设置页 |
| `real_11_collection.png` | 收藏 / 歌单 / 历史页 |
| `real_12_downloads.png` | 下载页：任务进度与存储统计 |

## 6. 已知问题与限制

| 级别 | 问题 | 说明 / 处理 |
| --- | --- | --- |
| 低 | 登录失败提示偏泛化 | 错误密码时 `AuthState` 采用 `ApiException.friendlyMessage`，显示「登录状态已失效，请重新登录」，而非「账号或密码错误」；不影响登录流程，后续可区分登录场景文案 |
| 低 | 封面真实比例需要一次图片解码 | 首屏在图片解码前使用 4:3 占位（无网络/失败时保持 4:3），解码完成后按图片实际比例渲染并缓存（上限 800 条）；弱网首屏可能有轻微比例切换 |
| 中 | 桌面端无音频输出 | Windows/Linux 缺少 `just_audio` 原生实现，播放控制器降级为演示模式（进度/切歌/定时/AB 可用但无声），仅用于 UI 预览 |
| 中 | ASR 需第三方服务 | 需要自备 OpenAI 兼容接口与 Key；长音频需先下载分段上传 |
| 中 | iOS 未真机验证 | 工程已配置后台音频与 ATS，但未在 iOS 真机测试 |
| 中 | 自建服务器兼容性 | 不同 Kikoeru 分叉接口/鉴权存在差异，客户端已做搜索/字幕/媒体回退，但不能覆盖所有部署 |
| 低 | 移动网络/服务器限流 | 部分作品需登录、限速或禁止下载，UI 给出对应错误提示 |

## 7. 复现方式

```bash
flutter pub get
flutter analyze          # 0 issue
flutter test             # 267 / 267 全绿
flutter run -d windows   # 桌面预览（无音频）
flutter run              # Android 真机 / 模拟器
flutter build apk --release  # 发布包
```
