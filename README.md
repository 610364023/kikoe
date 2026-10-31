# Kikoe · Kikoeru / ASMR One 移动客户端

Kikoe 是一个非官方的 [Kikoeru](https://github.com/kikoeru-project/kikoeru-express) / [ASMR One](https://asmr.one) 移动客户端，基于 Flutter 3.32 与 Material 3 构建，界面语言为中文（简体 / 繁体，跟随素材与系统 Locale）。

- **平台**：Android（主要目标）、Windows / Linux 桌面端可运行预览（无音频输出，见「已知限制」）
- **服务器**：默认连接 ASMR One 官方后端 `https://api.asmr.one`，也可填写任意自建 Kikoeru 服务器
- **匿名可用**：不登录即可浏览、搜索与在线播放；登录后启用账号相关能力

---

## 功能特性

### 浏览与搜索
- 首页四条作品流：最新发布 / 热门作品 / 高评分 / 有中文字幕，支持下拉刷新与「查看全部」分类列表
- 「继续收听」横向轨道，显示上次播放进度，点击回到详情继续
- 搜索：关键词 / 声优 / 标签 / RJ・BJ・VJ 作品编号；350ms 防抖自动搜索 + 手动提交
- 排序与筛选：发售日 / 收录时间 / 销量 / 评分 / 评价数、升降序、仅字幕、隐藏 R18
- 搜索历史（本地持久化、可删除 / 清空）与热门标签
- 卡片流 / 列表两种作品布局可切换；卡片 4:3 封面 + 社团 / 声优 / 发售日 / 评分 / 销量等完整元数据

### 作品详情
- 大图头部：封面、社团、声优、标签、语言版本、R18 / 字幕徽章、销量与评分
- 曲目树按文件夹分组、可折叠；每行显示时长、字幕徽章、下载状态
- 一键播放全部 / 随机播放 / 继续播放 / 下载全部 / 收藏 / 加入队列 / 下一首播放
- 长按曲目：立即播放、下一首、加入队列、下载、删除下载、生成 ASR 歌词、复制曲目名
- 多版本（mp3 / wav / flac）自动去重，避免同一曲目播放两遍（可配置偏好无损）
- 作品图片横向预览与全屏查看

### 播放
- 基于 `audio_service` + `just_audio` 的后台播放，MediaSession 通知栏 / 锁屏控制
- 通知栏歌词（可开关，节流写入当前歌词行）
- 全局迷你播放器与全屏播放页：模糊封面背景、可滚动歌词、点击歌词跳转
- 队列管理：临时队列、拖拽排序、删除、清空、另存为本地歌单、下一首播放 / 加入队列
- 循环模式（不循环 / 单曲 / 列表循环）、随机播放、倍速、音量
- 定时关闭：倒计时 / 播完当前曲目，支持淡出
- A-B 循环：标记 A / B 点并区间循环
- 播放进度、缓冲进度、错误提示与自动连播；播放历史记录与继续播放
- 歌词：内嵌 VTT / LRC / SRT 字幕自动解析与本地缓存

### 歌词与 ASR
- VTT / LRC / SRT / 纯文本自动识别；LRC ↔ VTT 互相转换
- ASR 歌词生成：调用 OpenAI 兼容的 `/audio/transcriptions` 接口，按分段转写并合成时间轴（需自备 API Key）
- ASR 结果缓存到本地，可删除 / 重新生成；无 Key 时给出引导

### 下载与离线
- 按作品 / 曲目下载音频与字幕，支持并发数限制、暂停 / 恢复 / 取消 / 重试
- 断点续传（HTTP Range）、实时进度与速度、队列持久化
- 已下载作品离线播放（manifest 快照，断网可用）、删除与空间统计
- 存储管理：下载 / 音频缓存 / 歌词缓存分别统计与清理，缓存上限
- 边听边缓存（流缓存），优先本地下载文件播放

### 设置
- 账号与服务器：切换服务器、测试连接延迟、登录 / 游客 / 匿名、退出登录
- 外观：浅色 / 深色 / 跟随系统、主题色选择、NSFW 封面模糊、首页隐藏 R18
- 播放：音质偏好（默认压缩省流 / 原声）、自动连播、通知栏歌词、屏幕常亮、默认倍速、定时淡出
- 歌词：字号、居中显示
- 下载、ASR、存储与关于（版本、项目链接、开源许可）

---

## 截图

> 以下截图来自 Android 模拟器真机运行（真实网络数据；部分封面按隐私设置处理）。

| 首页 | 作品详情 |
| --- | --- |
| ![首页](docs/screenshots/android_12_home_meta.png) | ![作品详情](docs/screenshots/android_13_detail_new.png) |

| 搜索（卡片流） | 搜索（列表布局） |
| --- | --- |
| ![搜索](docs/screenshots/android_15_search_fixed.png) | ![搜索列表](docs/screenshots/android_16_search_list.png) |

| 播放器（同步歌词） | 播放队列 |
| --- | --- |
| ![播放器歌词](docs/screenshots/android_28_player_lyrics.png) | ![播放队列](docs/screenshots/android_20_queue.png) |

| 定时关闭 | 下载 |
| --- | --- |
| ![定时关闭](docs/screenshots/android_21_sleep_timer.png) | ![下载](docs/screenshots/android_34_download_progress.png) |

| 设置 |
| --- |
| ![设置](docs/screenshots/android_23_settings.png) |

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

> 本次交付已附带构建好的 Android release APK：`dist/kikoe-1.0.0-release.apk`（约 62.6 MB，debug 签名，可直接 `adb install` 体验）。
> 已在 Android 模拟器（API 36.1）上完成真机级验收：真实网络浏览 / 搜索 / 播放 / 同步歌词 / 通知栏 MediaSession / 下载 / 断网离线播放（含字幕）/ 深浅色主题均验证通过。

## 服务器与账号

- 默认服务器：`https://api.asmr.one`（ASMR One 官方 Kikoeru 兼容后端）
- 可在「设置 → 服务器与账号」或首次启动引导页切换：
  - 预设：ASMR One、ASMR 200；
  - 自定义：支持自建 Kikoeru，例如 `http://192.168.1.10:8888`（自动补全协议、去掉误填的 `/api` 后缀，局域网默认 `http`）。
- **匿名可用**：不登录即可浏览、搜索与在线播放。
- **登录**：用户名 / 密码登录后可使用评分、收藏、播放列表等账号功能；ASMR One 提供游客账号入口（公共共享账号，数据与他人混用，仅供临时体验）。
- 账号凭据保存在系统安全存储（Android Keystore / iOS Keychain），不会上传到第三方；切换服务器会清除当前登录凭据。

## ASR 歌词配置

ASR 歌词使用 **OpenAI 兼容** 的语音转写接口，需要自备 Key：

1. 打开「设置 → ASR 歌词」；
2. 填写服务地址（默认 `https://api.openai.com/v1`，可填任意兼容实现，例如本地 Whisper 服务）；
3. 填写 API Key（加密保存在系统安全存储，界面仅显示掩码）；
4. 选择模型（默认 `whisper-1`）、识别语言（默认 `ja`）、分段时长与并发数；
5. 在作品详情长按曲目选择「生成 ASR 歌词」，或在播放页歌词空态中触发生成。

> 提示：ASR 会把音频分段上传到所配置的服务；音频较长时会先下载到临时目录再切段。无 Key / 未配置时不会发起请求。

## 目录结构

```
lib/
├── main.dart                 # 入口：初始化存储、音频服务、依赖注入
├── app.dart                  # 根组件：Provider 注入 + MaterialApp/主题
├── app_services.dart         # 应用级依赖容器（settings/auth/api/subtitles）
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
│   └── subtitle/             # 字幕仓库与歌词缓存
├── state/                    # AppSettings / Auth / Search / Collection /
│                             # Downloads / Asr / WorkList / Playback
└── ui/
    ├── shell/                # 5 个标签页 + 迷你播放器的应用框架
    ├── home/ search/         # 首页、搜索、分类列表
    ├── work/ library/        # 作品详情、收藏 / 歌单 / 历史
    ├── player/               # 播放页、队列、定时、A-B 循环
    ├── downloads/            # 下载页与下载设置
    ├── settings/             # 设置页、服务器/登录页
    ├── asr/                  # ASR 设置区块与生成面板
    └── common/               # 封面、作品卡片/网格、空态/错误态等
test/                         # 单元测试 + widget 测试 + 测试基础设施
docs/                         # 接口文档、真实响应样例、QA 报告、截图
```

## 已知限制

- **桌面端无音频输出**：Windows / Linux 缺少 `just_audio` 原生实现，播放控制器自动降级为「演示模式」（进度/切歌/定时/AB 循环可用，但不出声），主要用于 UI 预览。
- **iOS 未完整验证**：工程已包含后台音频与 ATS 配置，但未在真机验证；上架前需按内容政策自行评估。
- **自建服务器兼容性**：不同 Kikoeru 分叉的接口字段与鉴权行为可能存在差异；搜索 / 字幕 / 媒体地址的兼容回退在客户端完成，但无法覆盖所有自定义部署。
- **ASR 依赖第三方服务**：需要自备 OpenAI 兼容接口与 Key，上传与计费由所配置服务决定。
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
