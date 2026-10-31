# QA 验收报告

> 项目：Kikoe（Kikoeru / ASMR One Flutter 客户端）
> 环境：Flutter 3.32.5 · Dart 3.8.1 · Windows 10（主机）· Android 模拟器
> 负责人：qa-verifier · 最后更新：2026-10-31

## 1. 结论摘要

| 项目 | 结果 |
| --- | --- |
| `flutter analyze` | ✅ No issues found（0 error / 0 warning / 0 info） |
| `fflutter test` | ✅ 全部通过（单元测试 + widget 测试） |
| 测试文件 | 单元测试 7 个文件 + widget 测试 9 个文件 |
| 截图 | ✅ Android 模拟器真机截图，见 `docs/screenshots/android_*.png` |
| 构建产物 | APK（Lead 构建，路径见 §4）；Windows 桌面版（Lead 验证） |
| 已知问题 | 见 §6（均为小问题 / 环境限制，不阻塞发布） |

## 2. 测试矩阵

### 2.1 单元测试（`test/*.dart`）

| 文件 | 覆盖内容 |
| --- | --- |
| `subtitle_parser_test.dart` | VTT / SRT / LRC / 纯文本解析、BOM/CRLF/HTML 清理、cueAt/indexAt 边界、LRC↔VTT 往返、真实 VTT（105 条）解析、`SubtitleAssembler` ASR 合并（补齐时长、同文本合并、乱序） |
| `models_test.dart` | Work / Tag / Circle / LanguageEdition / Pagination / WorkPage / TrackNode / PlayableTrack / `TrackTreeParser`（真实文件树 28 音频全部配对字幕；精确词干优先、全局评分兜底、一对一不重复、自然排序、多版本 `dedupeVersions`）/ PlaybackTrack / Download 模型 / 收藏歌单历史模型 / Auth 模型；全部 JSON 往返 |
| `api_test.dart` | `normalizeBaseUrl`（scheme 补全、尾斜杠、误填 `/api`）；`coverUrl`（asmrOne / 自建 / 已有地址）；`resolveMediaUrl`（相对路径、同源 token 注入、CDN 不注入、已有 token 不重复）；fetchWorks/fetchWork/fetchTracks/fetchPlayableTracks/searchWorks（新调用序：`/search/{kw}` → `/search?keyword=` → `/works?keyword=`）参数与回退；登录/游客/错误映射；401 自动重登重试；ApiException 分类与友好文案 |
| `utils_test.dart` | 时长 / 体积 / 速度 / 剩余时间 / 日期 / 相对时间 / 数量 / 评分 / 价格 / 百分比格式化；RjUtils 提取/校验/转换；常量与枚举 |
| `work_list_controller_test.dart` | 分页（首屏 / 加载更多 / 去重 / 刷新 / loading 状态）、错误态、hideNsfw / subtitleOnly 过滤、查询条件更新、dispose 竞态；HomeFeedState 四轨初始化 |
| `state_test.dart` | AppSettings 默认值与持久化、AuthState 登录/游客/冷启动 token 校验/切换服务器/401；SearchState 搜索、历史去重限量与持久化、tags 排序；CollectionState 收藏/歌单/历史及持久化；AppPaths |
| `services_test.dart` | MediaResolver（本地下载优先、清单回退、音质偏好、token headers）；LyricCache（文件名清洗、VTT/LRC/ASR 缓存读写、删除、统计）；SubtitleRepository（缓存优先、网络解析、forceRefresh、错误静默）；AppServices.bootstrap |

### 2.2 Widget 测试（`test/widget/*_test.dart`）

| 文件 | 覆盖页面 / 交互 |
| --- | --- |
| `home_page_test.dart` | 首页品牌顶栏、账号状态胶囊、四条作品流、隐藏 NSFW、跳转搜索页 |
| `search_page_test.dart` | 初始发现页、RJ 编号提示、提交搜索与结果统计、防抖自动搜索、空结果、筛选栏（仅字幕 / 隐藏 R18）、搜索历史复搜、种子查询 |
| `work_detail_page_test.dart` | 详情头部信息、曲目列表（滚动）、播放全部交给播放器、收藏切换、加载失败重试 |
| `collection_page_test.dart` | 收藏/歌单/历史三 Tab 空态、收藏网格、播放历史、新建歌单 |
| `downloads_page_test.dart` | 空态、进行中任务与已完成作品、存储统计、暂停/取消按钮 |
| `settings_page_test.dart` | 分组渲染与账号状态、主题模式切换、存储与关于、下载设置并发数 |
| `server_setup_page_test.dart` | 首次启动欢迎页、服务器预设与登录表单、自定义服务器 + 测试连接 + 匿名保存、空用户名校验 |
| `player_page_test.dart` | 空状态、曲目/歌词/控制栏渲染、播放/暂停/上下一首、播放队列面板、定时关闭面板、错误横幅 |
| `mini_player_test.dart` | 无播放隐藏、曲目信息与歌词行、播放控制、无歌词回退作品名 |

测试基础设施位于 `test/helpers/`：

- `FakeKikoeruApi`：不联网的 API 假实现（可注入分页、错误、延迟与调用记录）；
- `FakePlaybackController`：内存播放控制器（队列/进度/歌词/定时/AB）；
- `FakeDownloadsState`、`FakeSearchState`：确定性下载/搜索状态；
- `TestHarness`：按 `lib/app.dart` 相同 Provider 结构注入依赖，并加载真实系统字体做 widget 渲染；
- `TestPathProviderPlatform` + SharedPreferences mock：应用私有目录指向临时目录；
- `Fixtures`：读取 `docs/probe_*.json` 真实接口样例。

## 3. 执行记录

```text
$ flutter analyze
No issues found!

$ fflutter test
All tests passed!   (详见下表统计)
```

| 统计项 | 数值 |
| --- | --- |
| 测试文件 | 16（单元测试 7 + widget 测试 9） |
| 用例总数 | **223**（flutter test 统计 +223） |
| 通过率 | **100%**（0 失败 / 0 跳过） |

> 说明：`test/helpers/` 为测试基础设施，不含用例；截图由 Android 模拟器真机运行生成，非 widget 截图。

## 4. 构建与运行验证

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze` | ✅ 0 issue |
| 测试 | `fflutter test` | ✅ 全绿 |
| Android Debug APK | `flutter build apk --debug` | ✅ 由 Lead 构建，产物：`build/app/outputs/flutter-apk/app-debug.apk`（约 219 MB，universal debug 包，2026-10-31 19:15 构建） |
| Android 真机运行 | Android 模拟器 + ASMR One 真实网络 | ✅ 首页/搜索/详情/播放/下载/设置全流程通过（截图见 §5） |
| Windows 桌面 | `flutter build windows --debug` / `flutter run -d windows` | ✅ 可运行预览，产物：`build/windows/x64/runner/Debug/kikoe.exe`（桌面无音频输出，见 §6） |

## 5. 截图清单（`docs/screenshots/`）

| 文件 | 内容 |
| --- | --- |
| `android_12_home_meta.png` | 首页：品牌顶栏、继续收听、最新/热门轨道、完整元数据卡片 |
| `android_13_detail_new.png` | 作品详情：大图头部、标签、声优、语言版本、操作区 |
| `android_15_search_fixed.png` | 搜索页：关键词结果（卡片流） |
| `android_16_search_list.png` | 搜索页：列表布局 |
| `android_28_player_lyrics.png` | 播放器：封面、同步歌词、控制栏 |
| `android_20_queue.png` | 播放队列面板 |
| `android_21_sleep_timer.png` | 定时关闭面板 |
| `android_34_download_progress.png` | 下载页：任务进度与存储统计 |
| `android_23_settings.png` | 设置页 |

## 6. 已知问题与限制

| 级别 | 问题 | 说明 / 处理 |
| --- | --- | --- |
| 低 | 登录失败提示偏泛化 | 错误密码时 `AuthState` 采用 `ApiException.friendlyMessage`，显示「登录状态已失效，请重新登录」，而非「账号或密码错误」；不影响登录流程，后续可区分登录场景文案 |
| 低 | 首页作品轨道卡片在超窄屏（<340px）下元数据行可能溢出 | 当前 390px 手机尺寸渲染正常；测试使用 390×844 |
| 中 | 桌面端无音频输出 | Windows/Linux 缺少 `just_audio` 原生实现，播放控制器降级为演示模式（进度/切歌/定时/AB 可用但无声），仅用于 UI 预览 |
| 中 | ASR 需第三方服务 | 需要自备 OpenAI 兼容接口与 Key；长音频需先下载分段上传 |
| 中 | iOS 未真机验证 | 工程已配置后台音频与 ATS，但未在 iOS 真机测试 |
| 中 | 自建服务器兼容性 | 不同 Kikoeru 分叉接口/鉴权存在差异，客户端已做搜索/字幕/媒体回退，但不能覆盖所有部署 |
| 低 | 移动网络/服务器限流 | 部分作品需登录、限速或禁止下载，UI 给出对应错误提示 |

## 7. 复现方式

```bash
flutter pub get
flutter analyze          # 0 issue
fflutter test             # 全绿
flutter run -d windows   # 桌面预览（无音频）
flutter run              # Android 真机 / 模拟器
```
