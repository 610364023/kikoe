# Kikoe · Kikoeru / ASMR One 移动客户端

Kikoe 是一个非官方的 [Kikoeru](https://github.com/kikoeru-project/kikoeru-express) / [ASMR One](https://asmr.one) 移动客户端，基于 Flutter 3.32 与 Material 3 构建，界面语言为中文（简体 / 繁体，跟随素材与系统 Locale）。

- **平台**：Android（主要目标）、Windows / Linux 桌面端可运行预览（无音频输出，见「已知限制」）
- **服务器**：默认连接 ASMR One 官方后端 `https://api.asmr.one`，也可填写任意自建 Kikoeru 服务器
- **匿名可用**：不登录即可浏览、搜索与在线播放；登录后启用账号相关能力

---

## 功能特性

### 导航与框架
- 底部 **3 Tab**：首页 / 资料库 / 设置；详情、文档等子页压在内部 Navigator 上，**底部导航与迷你播放器全页面常驻**（播放页推到根 Navigator 全屏）

### 浏览与搜索（首页集成搜索）
- 首页 AppBar 即搜索框（`TextInputAction.search`，占位「搜索 RJ号 / 关键词 / 标签 / 声优」）：聚焦时显示**搜索历史**（友好标签名；含 DSL 的历史会自动转成标签 chip）、**热门标签**与实时联想（标签 / 社团 / 声优，TagCatalog 本地缓存 7 天）
- 搜索框右侧可打开**筛选面板**与**高级搜索**（标签 / 声优 / 社团 / 排序方向 / 仅中文字幕 / 隐藏 R18 组合）
- **提交后同一页面切换为搜索结果**：关键词显示为可读标签、显示结果数；右上角「取消搜索」回到原信息流并保留滚动位置；选中标签以 chip 展示（不出现 `$tag:` 原文）
- 首页三段排序信息流：**最新 / 热门 / 推荐**（推荐使用 ASMR One 推荐接口），各自保留滚动位置与分页
- masonry 双列完整卡片：完整封面（按真实比例、加载前 4:3 占位）、**完整标题不截断**、荣誉/普通标签/社团/声优统一为彩色 pill（无 #、无 DLsite/CV 前缀）、评分/销量在标题下方
- 分类列表页复用筛选与排序能力

### 作品详情
- 顶部**封面（124 宽）与完整标题并列**（不截断）：单击标题切换原文/译文（默认语言由设置「详情页标题默认显示原文」决定）
- 信息区：评分 / 销量 / 时长 / 评价数、全部徽章与标签（统一彩色 pill，无 #）、社团 + 声优彩色 pill（不可点击）、语言版本、操作按钮
- 曲目**目录树**：文件夹可折叠；音频行显示序号 / 标题 / 时长 / 字幕徽章 / 下载状态；台本文档行独立展示
- **文件名翻译**：`TranslatedFileName` 以原文（含扩展名）为主，译文（去扩展名）以小灰字显示在下方
- **文档查看器**：右上角仅「翻译 / 编码 / 关闭」图标；编码自动检测 + 手动切换（自动 / UTF-8 / GBK / Shift-JIS / UTF-16LE / BE），已是目标语言时提示跳过
- 一键播放全部 / 随机播放 / 继续播放 / 下载全部 / 收藏 / 加入队列 / 下一首播放
- 长按曲目：立即播放、下一首、加入队列、下载、删除下载、复制曲目名；多版本（mp3 / wav / flac）自动去重；作品图片横向预览

### 收藏与云同步
- 收藏 / 本地歌单 / 播放历史三 Tab；收藏网格与列表布局跟随全局设置
- **云端收藏同步**：登录后自动 + 手动同步（`/api/review` 拉取 / 推送 / 删除），收藏页显示同步状态条（上次同步时间、失败原因与重试）
- 未登录时提示「登录后可同步云端收藏」；云端评分 / 收听进度随同步合并到本地收藏

### 播放
- 基于 `audio_service` + `just_audio` 的后台播放，MediaSession 通知栏 / 锁屏控制；通知栏歌词（可开关）
- **全屏播放页双模式、零滚动**：封面模式 = 按真实比例最大化的完整封面（有字幕时缩小，无 CV 叠字/角标）→ 曲目大字与完整作品名（显示时剔除【】内容）→ **字幕预览默认 5 行（空间足够时 7 行）、更大字号、上下渐隐与纵深滚动过渡** → 次级行（定时 / A-B / 收藏 / 图标式「选择字幕」/「作品详情」）→ 进度条（缓冲、拖动预览、A/B 标记、播放标记）→ 主控件行（队列 / 上一首 / 播放暂停 / 下一首 / 播放模式）
- **播放模式按钮四态循环**（图标变化）：列表单次 → 列表循环 → 单曲循环 → 列表随机；更多菜单仅保留 定时关闭 / 播放速度 / 音量 / 音质与缓存
- **字幕选择**：内嵌字幕 / ASR 歌词 / 关闭歌词（面板中当前来源打勾）
- **标记功能**：A-B 按钮单击三态循环（标记 A → 标记 B 并循环 → 清除）；长按按状态命名保存「标记点 / 标记时间段」或打开「播放标记」管理面板（循环 / 重命名 / 删除 / 清除 / 导出 JSON）；进度条显示标记与 A/B 区间，拖动 seek 靠近标记自动吸附并显示标记名
- **歌词模式**（点击字幕预览进入）：强制跟随滚动、当前行平滑进度条（Ticker）、非当前行字重更高、句内/句间行距区分；自由滑动后停止跟随、显示行末时间与底部「回到跟随滚动」；顶栏可「退出播放页」或「回到封面」，底部播放控件保留
- 全局迷你播放器：左侧贴边封面 + 曲名/歌词 + 播放键 + 播放列表键；左右滑切换上一首/下一首、上滑或点击进入播放页
- 队列管理：临时队列、拖拽排序、删除、清空、另存为本地歌单、下一首播放 / 加入队列
- 定时关闭：倒计时 / 播完当前曲目，支持淡出；封面下滑手势退出播放页
- 播放进度、缓冲进度（播放键环形指示）、错误提示与自动连播；播放历史记录与继续播放
- 歌词：内嵌 VTT / LRC / SRT 字幕自动解析与本地缓存

### 歌词与 ASR
- VTT / LRC / SRT / 纯文本自动识别；LRC ↔ VTT 互相转换
- ASR 双服务提供方：
  - **OpenAI 兼容** `/audio/transcriptions`（可配地址/模型/语言，长音频分段并发转写）
  - **阿里云百炼 DashScope**（默认 `qwen-audio-3.1-asr-flash`，整段识别，Key 存系统安全存储）
- ASR 结果缓存到本地，可删除 / 重新生成；无 Key 时给出明确引导

### AI 多场景翻译
- 双渠道：**DeepSeek**（默认 `deepseek-flash`，可配服务地址 / 模型 / API Key / 思考等级 关闭·低·高·最高）+ **Bing 免费通道**（微软 Edge 翻译接口，无需 Key、速度快）
- **每个场景可单独选择渠道**：作品标题、曲目文件名、台本/文档、歌词（歌词模式逐行译文）
- 已是目标语言的文本自动跳过（对含大量 ASCII 的台本也能识别中文）；无分块拼接问题；翻译结果本地缓存；拒答/失败回退原文
- 文档查看器内置编码自动检测与手动切换（自动 / UTF-8 / GBK / Shift-JIS / UTF-16LE / BE）

### 下载与离线
- 按作品 / 曲目下载音频与字幕，支持并发数限制、暂停 / 恢复 / 取消 / 重试
- **健壮性**：超时 / 连接错误 / 5xx 自动重试（2s / 4s / 8s，最多 3 次），401/403/404 不重试；重启后恢复任务并校验目标文件与 `.part` 续传；Content-Length 完整性校验；开始前磁盘空间预检
- 断点续传（HTTP Range）、实时进度与速度、队列持久化；全部暂停 / 继续 / 清除已完成、失败任务一键重试
- 已下载作品离线播放（manifest 快照，断网可用）、删除与空间统计
- 存储管理：下载 / 音频缓存 / 歌词缓存分别统计与清理，缓存上限
- 边听边缓存（流缓存），优先本地下载文件播放

### 设置
- 账号与服务器：切换服务器、测试连接延迟、登录 / 游客 / 匿名、退出登录
- 外观：浅色 / 深色 / 跟随系统、主题色选择、NSFW 封面模糊、首页隐藏 R18、**详情页标题默认显示原文**
- 播放：音质偏好（默认压缩省流 / 原声）、自动连播、通知栏歌词、屏幕常亮、默认倍速、定时淡出
- 歌词：字号、居中显示
- 翻译：总开关、逐场景启用 + 渠道选择、目标语言、思考等级、DeepSeek 服务地址 / 模型 / Key、Bing 免费通道说明、测试连接、清空缓存
- ASR：服务提供方（OpenAI 兼容 / 阿里云百炼）、服务地址、API Key（掩码）、模型、识别语言、分段/并发（OpenAI 兼容）、自动保存、测试连接
- 下载、存储与关于（版本、项目链接、开源许可）

---

## 截图

> 以下截图来自 Android 模拟器真机运行（1080×2400，真实网络数据；部分封面按隐私设置处理）。

| 首页卡片流（搜索框 + 最新/热门/推荐 + 彩色标签） | 首页聚焦搜索（历史/热门标签/筛选/高级搜索） |
| --- | --- |
| ![首页卡片流](docs/screenshots/real_01_home_cards.png) | ![首页搜索](docs/screenshots/real_02_home_search.png) |

| 同页搜索结果（标签 chip + 取消搜索 + 结果数） | 高级搜索面板 |
| --- | --- |
| ![搜索结果](docs/screenshots/real_03_search_results.png) | ![高级搜索](docs/screenshots/real_04_advanced_search.png) |

| 推荐 Tab | 作品详情（封面与标题并列/单语言标题/彩色标签） |
| --- | --- |
| ![推荐](docs/screenshots/real_05_recommend.png) | ![作品详情](docs/screenshots/real_06_detail.png) |

| 目录树曲目列表（文件夹/音频/文档，原文+译文小灰字） | 台本文档查看器（翻译/编码图标） |
| --- | --- |
| ![目录树](docs/screenshots/real_07_tracks.png) | ![文档查看器](docs/screenshots/real_08_doc_viewer.png) |

| 播放页（封面缩小 + 5~7 行字幕纵深 + 图标按钮） | 歌词模式（跟随滚动/平滑进度条） |
| --- | --- |
| ![播放页](docs/screenshots/real_09_player.png) | ![歌词模式](docs/screenshots/real_10_lyrics.png) |

| 资料库（收藏/歌单/历史 + 下载管理入口） | 翻译设置（逐场景渠道 / Bing 免费） |
| --- | --- |
| ![资料库](docs/screenshots/real_11_library.png) | ![翻译设置](docs/screenshots/real_12_translation_settings.png) |

| ASR 设置（阿里云百炼） | ASR 生成面板（百炼已配置） |
| --- | --- |
| ![ASR 设置](docs/screenshots/real_13_asr_settings.png) | ![ASR 面板](docs/screenshots/real_14_asr_sheet.png) |

| 设置-外观（详情页标题默认显示原文等） |
| --- |
| ![设置外观](docs/screenshots/real_15_settings.png) |

---

## 环境要求

- Flutter **3.32.5**（Dart 3.8.1），启用 Material 3
- Android：Android SDK 34+（`compileSdk` 见 `android/app/build.gradle.kts`），JDK 17
- Windows 桌面预览：Visual Studio 2022（Desktop development with C++）
- 无需额外后端：默认使用 ASMR One 公开服务器

## 构建与运行

```bash
# 1. 安装依赖
flutter pub get

# 2. 运行（Android 真机 / 模拟器）
flutter run

# 3. Windows 桌面预览（无音频输出，UI/网络可用）
flutter run -d windows

# 4. 构建
flutter build apk --debug          # 调试包
flutter build apk --release        # 发布包（需自行配置签名）
flutter build windows --debug      # Windows 桌面版

# 5. 测试与静态检查
flutter analyze
flutter test
```

产物路径：

- Android APK：`build/app/outputs/flutter-apk/app-debug.apk`（release 为 `app-release.apk`）
- Windows：`build/windows/x64/runner/Release/kikoe.exe`（debug 在 `Debug` 目录）

> 本次交付已附带构建好的 Android release APK：`dist/kikoe-1.0.0-release.apk`（66,787,863 bytes / 约 63.7 MB，debug 签名，2026-11-01 16:34 构建；**构建未注入任何 API Key**，可直接 `adb install` 体验）。
> 已在 Android 模拟器（1080×2400）上完成真机级验收：真实网络浏览 / 首页集成搜索 / 推荐 / 通知栏 MediaSession / 下载 / 断网离线播放（含字幕）/ AI 翻译 / ASR 百炼 / 深浅色主题均验证通过。

## 服务器与账号

- 默认服务器：`https://api.asmr.one`（ASMR One 官方 Kikoeru 兼容后端）
- 可在「设置 → 服务器与账号」或首次启动引导页切换：
  - 预设：ASMR One、ASMR 200；
  - 自定义：支持自建 Kikoeru，例如 `http://192.168.1.10:8888`（自动补全协议、去掉误填的 `/api` 后缀，局域网默认 `http`）。
- **匿名可用**：不登录即可浏览、搜索与在线播放。
- **登录**：用户名 / 密码登录后可使用评分、收藏、播放列表等账号功能；ASMR One 提供游客账号入口（公共共享账号，数据与他人混用，仅供临时体验）。
- 账号凭据保存在系统安全存储（Android Keystore / iOS Keychain），不会上传到第三方；切换服务器会清除当前登录凭据。

## 第三方服务与 Key 配置

> **项目仓库与发布包不包含任何个人 API Key / 凭证**；release APK 构建时未使用 `--dart-define` 注入任何 Key。以下 Key 需由用户自行在应用内配置（保存在系统安全存储，仅本机使用）。

### AI 翻译（可选，Bing 免费无需 Key）
1. 「设置 → 翻译」打开「启用 AI 翻译」；
2. 每个场景（作品标题 / 曲目文件名 / 台本 / 歌词）可单独选择渠道：
   - **DeepSeek**（质量更好）：填写服务地址（默认 `https://api.deepseek.com`）、模型（默认 `deepseek-flash`）与 **API Key**；可调思考等级（关闭/低/高/最高）；
   - **Bing 免费通道**：无需 Key，直接选择即可使用（微软 Edge 翻译接口）；
3. 「测试连接」可同时探测 DeepSeek（已配置时）与 Bing；已是目标语言的文本会自动跳过。

### ASR 歌词（可选，二选一）
- **阿里云百炼（DashScope）**：默认模型 `qwen-audio-3.1-asr-flash`，整段识别；在阿里云百炼控制台开通并获取 API Key 后填入「设置 → ASR 歌词 → 百炼 API Key」。
- **OpenAI 兼容**：填写服务地址（默认 `https://api.openai.com/v1`，可填任意兼容实现，如本地 Whisper）、API Key、模型（默认 `whisper-1`）、识别语言、分段时长与并发数。
- 在作品详情长按曲目选择「生成 ASR 歌词」，或在播放页歌词面板触发生成；无 Key / 未配置时不会发起请求。

> 提示：AI 翻译会把文本、ASR 会把音频发送到所配置的第三方服务，上传与计费由该服务决定；请勿在仓库或构建参数中提交个人凭证。

## 目录结构

```
lib/
├── main.dart                 # 入口：初始化存储、音频服务、依赖注入
├── app.dart                  # 根组件：Provider 注入 + MaterialApp/主题
├── app_services.dart         # 应用级依赖容器（settings/auth/api/subtitles/tagCatalog/markerStore）
├── core/
│   ├── constants.dart        # 常量、枚举、存储键、间距
│   ├── storage/              # 本地 JSON 存储、安全存储、AppPaths
│   ├── theme/app_theme.dart  # Material 3 主题与语义色扩展
│   └── utils/                # 字幕解析、格式化、RJ 工具、防抖
├── data/
│   ├── api/                  # KikoeruApi（HTTP 客户端、错误映射）
│   └── models/               # Work / Track / PlaybackTrack / Download / Auth 等
├── services/
│   ├── audio/                # audio_service 后台服务、通知栏控制
│   ├── media/                # 媒体来源解析（本地 → 缓存 → 网络）
│   ├── download/             # 下载引擎、断点续传、manifest
│   ├── cache/                # 音频流缓存与存储统计
│   ├── asr/                  # ASR 客户端、分段、时间轴合并
│   ├── tags/                 # 标签 / 社团 / 声优联想目录（TagCatalog）
│   └── subtitle/             # 字幕仓库与歌词缓存
├── state/                    # AppSettings / Auth / Search / Collection /
│                             # Downloads / Asr / WorkList / Playback / Translation
└── ui/
    ├── shell/                # 3 个标签页 + 迷你播放器的应用框架
    ├── home/ search/         # 首页（集成搜索）、高级搜索、分类列表
    ├── work/ library/        # 作品详情、收藏 / 歌单 / 历史
    ├── player/               # 播放页、队列、定时、A-B 循环
    ├── downloads/            # 下载页与下载设置
    ├── settings/             # 设置页、服务器/登录页
    ├── asr/                  # ASR 设置区块与生成面板
    ├── translation/          # 翻译设置区块 / 译文组件 / 文档翻译面板
    └── common/               # 完整封面 WorkCover、作品卡片/网格（masonry）、空态/错误态等
test/                         # 单元测试 + widget 测试 + 测试基础设施
docs/                         # 接口调研文档、真实响应样例（probe_*）、QA 报告、真机截图
```

## 已知限制

- **桌面端无音频输出**：Windows / Linux 缺少 `just_audio` 原生实现，播放控制器自动降级为「演示模式」（进度/切歌/定时/AB 循环可用，但不出声），主要用于 UI 预览。
- **iOS 未完整验证**：工程已包含后台音频与 ATS 配置，但未在真机验证；上架前需按内容政策自行评估。
- **自建服务器兼容性**：不同 Kikoeru 分叉的接口字段与鉴权行为可能存在差异；搜索 / 字幕 / 媒体地址的兼容回退在客户端完成，但无法覆盖所有自定义部署。
- **ASR / AI 翻译依赖第三方服务**：ASR 需自备 OpenAI 兼容或阿里云百炼 Key；AI 翻译可选 DeepSeek（需 Key）或 Bing 免费通道；上传、计费与内容合规由所配置服务决定，拒答/失败时回退原文。
- **流媒体 / 下载受服务器限制**：部分作品需要登录、限速或禁止下载，客户端会给出对应提示。
- **成人内容**：应用可能展示 R18 内容，默认不模糊封面；未成年人请勿使用。部分地区的法律法规可能限制访问，请自行确认合法性。

## 免责声明

- 本项目为非官方第三方客户端，与 Kikoeru、ASMR One、DLsite 及其关联方无任何隶属关系。
- 本项目不提供、不托管任何音频 / 字幕内容；所有内容均来自用户自行配置的服务器。请遵守所在地区法律法规与内容提供方的服务条款。
- 因使用本软件产生的一切后果由使用者自行承担。
- 本项目仅供学习与个人使用，请勿用于商业用途。

## 相关链接

- Kikoeru 服务端：<https://github.com/kikoeru-project/kikoeru-express>
- ASMR One：<https://asmr.one>
- 接口调研文档：[docs/asmrone-endpoints.md](docs/asmrone-endpoints.md)、[docs/kikoeru-api.md](docs/kikoeru-api.md)
- QA 报告：[docs/QA.md](docs/QA.md)
