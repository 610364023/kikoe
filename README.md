<div align="center">

<img src="assets/icon/app_icon.png" width="112" height="112" alt="Kikoe Icon" />

# Kikoe

**非官方 [Kikoeru](https://github.com/kikoeru-project/kikoeru-express) / [ASMR One](https://asmr.one) 移动客户端**

基于 Flutter 与 Material 3 构建，界面语言为中文

[![Version](https://img.shields.io/badge/Version-0.1.0--alpha.12-F8BBD0?style=flat-square&labelColor=333333)](CHANGELOG.md)
[![Status](https://img.shields.io/badge/Status-Alpha%20%E7%A7%AF%E6%9E%81%E5%BC%80%E5%8F%91%E4%B8%AD-EC407A?style=flat-square&labelColor=333333)](docs/ROADMAP.md)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.1-02569B?style=flat-square&logo=flutter&logoColor=white&labelColor=333333)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14.0-0175C2?style=flat-square&logo=dart&logoColor=white&labelColor=333333)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows%20Preview-3DDC84?style=flat-square&logo=android&logoColor=white&labelColor=333333)](CONTRIBUTING.md)
[![UI](https://img.shields.io/badge/UI-Material%203-757575?style=flat-square&logo=materialdesign&logoColor=white&labelColor=333333)](https://m3.material.io)

</div>

> **免责声明**：Kikoe 仅提供音声作品的浏览、搜索、播放、下载、字幕/ASR 转写、翻译与本地资料管理能力，**不提供、不存储、不分发任何音声内容**，与 Kikoeru / ASMR One 官方无隶属关系。

- **支持平台**：Android（主要目标）；Windows / Linux 桌面端可运行用于 UI 预览（无音频输出）
- **默认服务器**：`https://api.asmr.one`，支持切换或连接任意自建 Kikoeru 服务器
- **匿名可用**：无需登录即可浏览、搜索与在线播放；登录后可同步评分、收藏、收听进度与账号歌单

---

## 核心功能

### 浏览与搜索
- **多数据源信息流**：支持切换「最新作品 / 热门作品 / 推荐作品」，按字段与升降序排序，并提供「随心听」随机推荐。
- **首页集成搜索**：聚焦展开全屏搜索面板，支持搜索历史、标签 / 社团 / 声优联想（按用户语言展示）以及评分、销量、时长、年龄分级、仅中文字幕等高级筛选。
- **底部 3 Tab 导航**：首页 / 资料库 / 档案；详情、文档、设置等子页保留底部导航与全局迷你播放器，播放页全屏展示。

### 作品详情与文档
- **文件列表双模式**：
  - **原始树**：无引导线自适应缩进文件树，同名前缀音频与字幕自动合并，音频副行内联显示 ASR 字幕与下载状态，图片带缩略图预览。
  - **专辑模式**：默认曲目列表与本地专门播放列表分组展示，支持条目译文名。
- **多选与评价**：长按文件树可多选下载、新建/加入播放列表或生成 ASR 歌词；支持 1–5 星评分、五档收听进度（想听 / 在听 / 听过 / 重听 / 搁置）与评价文字。
- **文档查看器**：内置 UTF-8 / GBK / Shift-JIS / UTF-16 编码自动检测与手动切换，支持整篇文档翻译。

### 播放与歌词
- **后台播放**：基于 `audio_service` 与 `just_audio`，支持通知栏 / 锁屏媒体控制与通知栏歌词。
- **全屏播放页**：
  - **封面模式 / 歌词模式**：左右滑动切换，支持下滑手势退出；歌词模式支持跟随滚动、自动恢复跟随与字幕来源切换。
  - **实用工具**：睡眠模式（自定义时长 / 播完当前 / 淡出）、A-B 区间循环、播放标记点（进度条吸附与导出）、队列拖拽排序、**合并声道（实时单声道混音，按文件记忆）**。
- **全局迷你播放器**：贴边封面、双行跑马灯标题、左右滑切歌、上滑或点击进入播放页。

### 字幕与 ASR 语音转写
- **多格式字幕**：自动识别并解析 VTT / LRC / SRT，支持 LRC 与 VTT 互转及本地缓存。
- **双 ASR 服务**：支持**阿里云百炼非实时文件转写**（默认，单文件最长 12 小时 / 2GB）与 **OpenAI 兼容接口**；后台任务支持查看进度、取消与历史管理。
- **智能优化与管理**：优先使用公开 CDN 直链或同主文件名 MP3 省流上传，WAV 支持本地压缩；提供长句自动拆分、原始识别数据保留、字幕编辑器（导出 / 导入替换 / 生效范围）以及手动整段翻译为译文歌词。

### AI 多场景翻译与图片翻译
- **三渠道可选**：支持 **LLM**（任意 OpenAI Chat Completions 兼容接口）、**Bing 免费通道**与 **Index 免费通道**（无需 Key，提供 2B / 9B / 35B-A3B 模型）。
- **分场景配置**：作品标题、曲目文件名、曲目列表名、台本/文档、歌词与图片翻译均可独立启用并选择渠道；已是目标语言的内容自动跳过，结果本地缓存。
- **并列图片翻译**：全屏图集内置与图片并列的译文面板（竖屏上下 / 横屏左右），不遮挡画面，翻页自动翻译当前图片。

### 下载、离线与资料库
- **可靠下载**：按作品或曲目下载音频与字幕，支持并发限制、断点续传、超时重试、磁盘空间预检与离线播放（manifest 快照）。
- **资料库**：整合账号「我的评价 / 歌单 / 收听进度」、本地「专门播放列表」与「播放历史」，并支持收藏、歌单、历史、标记与设置的 JSON 备份导入导出。

### 外观与引导
- **Material 3 设计**：默认淡粉主题色（`#F8BBD0`），支持跟随系统 / 浅色 / 深色模式、自定义主题色、毛玻璃效果开关、NSFW 封面模糊与首页隐藏 R18。
- **首次启动引导**：全新安装自动进入 5 步欢迎引导（登录与服务器 → 外观与隐私 → 播放与下载 → AI 翻译 → ASR 歌词），也可在「设置 → 关于 → 欢迎引导」随时重开。

---

## 快速上手

### 1. 连接服务器与登录
- 应用默认连接 `https://api.asmr.one`，无需登录即可直接浏览、搜索与播放。
- 可在首次启动引导第 1 步或「设置 → 账号与服务器」切换预设服务器（ASMR One / ASMR 200）或填写自建 Kikoeru 地址。
- 登录后可同步评价、收藏进度与账号歌单；账号凭据仅保存在本机系统安全存储（Android Keystore / iOS Keychain）。

### 2. 配置可选第三方服务

> **安全说明**：项目仓库与构建产物不包含任何个人 API Key。所有 Key 均由用户在应用内自行配置，仅保存在本机安全存储中。

- **AI 翻译 / 图片翻译**（「设置 → 翻译」）：
  - 打开总开关后，可为每个场景选择渠道。
  - **Bing** 与 **Index** 免费通道开箱即用，无需 Key（图片翻译默认使用 Index 视觉通道）。
  - **LLM** 通道支持任意 OpenAI Chat Completions 兼容接口（填写 Endpoint、模型与 API Key 即可）。
- **ASR 语音转写**（「设置 → ASR」）：
  - **阿里云百炼**：在百炼控制台获取 API Key 后填入，选择模型与识别语言（日语默认）。
  - **OpenAI 兼容**：填写服务地址、API Key、模型及分段并发参数。
  - 配置完成后，可在作品详情长按音频或播放页字幕面板触发生成。

---

## 构建与贡献

本地运行与验证的最小命令：

```bash
flutter pub get
flutter run                # Android 真机 / 模拟器
flutter run -d windows     # Windows 桌面预览（无音频）
flutter analyze --no-fatal-infos
flutter test
```

完整的开发环境要求、Release 签名打包、测试门禁、分支与提交规范以及 PR 清单，请阅读 **[构建与贡献指南 (CONTRIBUTING.md)](CONTRIBUTING.md)**。

---

## 已知限制

- **桌面端无音频输出**：Windows / Linux 缺少 `just_audio` 原生后端，播放控制器会自动降级为演示模式（界面与状态可交互，但无声音），仅用于 UI 预览。
- **iOS 尚未真机验证**：工程包含基础配置，但未完成真机全链路验收。
- **自建服务器差异**：不同 Kikoeru 分叉的接口字段与鉴权方式可能存在差异，客户端已做常见兼容回退，但无法保证覆盖全部自定义部署。
- **第三方服务依赖**：AI 翻译与 ASR 依赖用户配置的第三方接口；Index 公开服务为免费无 SLA 接口，可能出现限流或排队，请勿上传敏感/私密内容。

---

## TODO

- [ ] 适配 `桌面端` / `Pad端`
- [ ] 添加 `iOS` 支持
- [ ] 添加 `HarmonyOS` 支持
- [ ] 添加 `SenseVoiceSmall` 本地模型 ASR
- [ ] 使用 LLM Agent 流程优化 ASR 结果后处理流程
- [ ] 添加时长统计系统
- [ ] 播放页手势便捷微调进度功能
- [ ] 适配预见式返回手势
- [ ] TTS 翻配功能

---

## 相关文档

| 文档 | 说明 |
| --- | --- |
| [CONTRIBUTING.md](CONTRIBUTING.md) | 环境搭建、构建签名、测试门禁与贡献规范 |
| [AGENTS.md](AGENTS.md) | 项目全景手册、设计决策与 Agent 工作规范 |
| [CHANGELOG.md](CHANGELOG.md) | 版本变更记录 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 系统架构与模块分层 |
| [docs/CONVENTIONS.md](docs/CONVENTIONS.md) | Dart 编码、状态管理与 UI 细则 |
| [docs/DB_SCHEMA.md](docs/DB_SCHEMA.md) | SQLite 表结构与文档 scope 登记 |
| [docs/PROJECT_MANAGEMENT.md](docs/PROJECT_MANAGEMENT.md) | 版本号规则、发布流程与 CI/CD |
| [docs/QA.md](docs/QA.md) | 测试矩阵、验收记录与构建校验 |
| [docs/ROADMAP.md](docs/ROADMAP.md) | 功能规划与路线图 |

---

## 贡献

欢迎通过 Issue 和 Pull Requests 向我们提供漏洞信息和功能建议，更欢迎直接的代码贡献，参考 [贡献指南](CONTRIBUTING.md)！

## 致谢

感谢以下项目与开源仓库为 Kikoe 提供的生态、协议与核心基础设施支持：

- [kikoeru-project/kikoeru-express](https://github.com/kikoeru-project/kikoeru-express) — Kikoeru 开源音声服务端实现
- [ASMR One](https://asmr.one) — 默认兼容的音声服务平台
- [flutter/flutter](https://github.com/flutter/flutter) — 跨平台应用框架与 Material 3 组件库
- [ryanheise/just_audio](https://github.com/ryanheise/just_audio) & [ryanheise/audio_service](https://github.com/ryanheise/audio_service) — 音频播放引擎与后台媒体控制支持
- [google/material-design-icons](https://github.com/google/material-design-icons) — UI 图标与 Material Symbols 启动图标来源