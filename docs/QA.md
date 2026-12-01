# QA 验收报告

> 项目：Kikoe（Kikoeru / ASMR One Flutter 客户端）
> 环境：Flutter 3.50.1 · Dart 3.14.0 · Windows 10（主机）· Android 模拟器 1080×2400
> 负责人：qa-verifier · 最后更新：2026-12-01（UI 布局、性能与一致性专项优化：位置/缓冲与下拉手势拆分 ValueNotifier、MiniPlayer 去 IntrinsicHeight、底栏去无效模糊、AppGlass 与毛玻璃降级开关、RepaintBoundary 隔离、父约束分列、1.8x 大字号无溢出、Typed Key 防冲突、死代码清理；全量 928 / 928）

## 1. 结论摘要

| 项目 | 结果 |
| --- | --- |
| 发布版本 | **Alpha 0.1.0**（`0.1.0-alpha.12+12`，展示名由 `AppInfo.displayVersion` 统一） |
| `flutter analyze --no-fatal-infos` | ✅ 0 error / 0 warning（Flutter 3.50+ 标记 `flutter/material.dart` 迁移提示为 info） |
| `dart format` | ✅ `dart format --output=none --set-exit-if-changed lib test` 通过 |
| `flutter test` | ✅ 全部通过（**928 / 928**，含欢迎引导 8 用例、返回键层级 10 用例、ASR 主文件名点号切分与旧字幕迁移、播放页下滑透出下层回归、UI 布局与性能专项回归 13 用例；**加载系统字体与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式均全绿**） |
| 数据层 | ✅ JSON 文件存储 → SQLite schema v1（文档表 + 关系表 + DAO + `AppDatabase.hasUserData()` 老用户升级识别） |
| 测试文件 | **72 个测试文件 + 11 个 helper**（本轮新增 `test/widget/work_grid_test.dart` 2 用例，扩充 9 份既有 widget 测试文件共 +11 用例） |
| 截图 | 📌 仅本地参考：`docs/screenshots/` 已在 `.gitignore`，不随仓库分发（见 §5） |
| 构建产物 | ✅ 最近 Release APK：`build/app/outputs/flutter-apk/app-release.apk` → 本地 `dist/kikoe-0.1.0-alpha.12+12.apk`（**69,211,954 bytes / 66.0 MB**，**2026-11-24 13:01:59** 构建，Gradle 178.6s，SHA256 `7D5F4FFCAA9C7954C64029CDC06AC1738FA4C90FB7DD0C5912533E030E51F395`）；**该包不包含欢迎引导页、播放页下滑修复与本次 UI 布局/性能优化，本轮未重新构建**；合并清单已确认 `android:enableOnBackInvokedCallback="false"`；此前 alpha.1–alpha.11 归档保留用于回滚 |
| API Key / 凭证 | ✅ 仓库与 release 包不含任何个人凭证；构建未使用 `--dart-define` 注入 Key（用户自行在设置中配置） |
| 文档同步 | ✅ AGENTS.md / README / CHANGELOG / QA / ARCHITECTURE / CONVENTIONS / PROJECT_MANAGEMENT / ROADMAP 本轮已同步；`DB_SCHEMA.md` 无 schema/scope 变化；每轮实时更新为硬性 DoD |
| 已知问题 | 见 §6（预测式返回动画临时禁用及恢复条件；欢迎引导页、播放页下滑修复与 UI 优化未重新打包，现有 alpha.12 APK 不含这些改动）；Android 16 模拟器设备验收与 alpha.11 A/B 对照见 §1.20 / §4 |

### 1.1 第十四轮：Alpha 0.1.0 地基改造（2026-11-04）

本轮不新增用户功能，目标是让后续迭代有可靠地基。

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 存储 | JSON 文件 → SQLite schema v1：`documents` + `favorites/history/playlists/markers/search_history`；启动时打开数据库 | `db_test.dart`（建表 / 文档往返 / 关闭重开 / DAO 幂等）；ASR/资料库/标记/下载测试全绿 |
| 启动 | `auth.initialize()` 移到首帧后；本地会话先恢复；8s 超时降级匿名 | 代码审查 + `AppServices.bootstrap` 测试 |
| 列表 | `updateQuery` 放弃在途请求并复位 `_loading` | `work_list_controller_test` 新增并发回归 |
| 搜索历史 | 改为 DAO 整表替换，修复「先 flush 后 write」 | `state_test` 搜索历史用例全绿 |
| 退出 | store `dispose` 先 flush；后台时 flush 设置与下载索引 | 代码审查 |
| 下载 | 206 校验 `Content-Range.start`；不一致清理 `.part` 重下 | `utils_test` 新增续传校验用例 |
| 401 | 单请求最多重试一次；并发 401 共享一次刷新 | `api_test` 新增「刷新后仍 401」用例 |
| 版本 | `0.1.0-alpha.1+1`（展示 Alpha 0.1.0），版本单一来源 | `version_consistency_test` |
| 发布 | Release 启用 R8/shrink、ProGuard 规则、`key.properties` 签名脚手架 | Release 构建（见 §4） |
| 文档 | `AGENTS.md`、`ARCHITECTURE`、`CONVENTIONS`、`DB_SCHEMA`、`PROJECT_MANAGEMENT`、`ROADMAP`、`CHANGELOG` | 代码评审 |

### 1.2 第十五轮：下载 / ASR / 播放可靠性（2026-11-04，build 2）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 下载 | manifest 按 workId 串行「读-改-写」；临时文件 + `.bak` 原子替换；主文件缺失自动恢复；大小不一致文件不再视为已下载；重启恢复改为隔离 `.corrupt-<ts>`；失败记录清除时清理 `.part` | `downloads_engine_test` 新增并发完成、`.bak` 恢复用例 |
| ASR | 轮询 6h 总超时、连续错误上限 5、指数退避 2s→60s；鉴权/参数错误不重试；取消按任务模型判断；文件转写遵守 `asrAutoSave` | `asr_filetrans_client_test` 新增退避/错误分类/配置默认值 |
| 播放 | 完成判定使用事件前播放意图；模拟模式结尾重播先归零；删当前曲目历史归属修复 | 新增 `player_controller_sim_test`（连播/重播/删曲） |
| 收藏 | 同步分页上限 1 万条；回传评分 | `collection_sync_test` 全绿 |
| 性能 | 播放页沉浸式主题按 ColorScheme 缓存，避免每帧重建 | `player_page_test` 38 用例全绿 |

### 1.3 第十六轮：token 安全与体验（2026-11-04，build 3）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 安全 | token 退出媒体 URL；封面/字幕/播放/下载/流缓存/通知栏封面统一走 `Authorization`；`authHeadersFor` 仅对同源发送 | `api_test` 新增 authHeadersFor、resolveMediaUrl 不再带 token；`services_test` 断言 header |
| 体验 | 播放页系统返回优先收起标记/队列/歌词；`lyrics-close` 仍直接退出 | `player_page_test`「先退出歌词，再退出播放页」 |
| 下载 | 启动清理陈旧孤立 `.part` 与过期 manifest `.tmp`，保留近期/有引用文件 | `downloads_engine_test` 新增清理用例 |
| 性能 | 封面按显示宽度 `memCacheWidth` 解码；比例探测 `maxWidth: 512` | `work_cover_test` 全绿 |
| 清理 | 删除未使用的 `cover_image.dart` | `flutter analyze` |

### 1.4 第十七轮：统一备份与下载配额（2026-11-04，build 4）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 备份 | 新增 `BackupService`（schema v2）：收藏/歌单/历史/标记/设置统一导出；合并导入、去重、跳过 `serverUrl` 与凭据 | `backup_service_test` 4 用例；档案页弹窗测试 |
| 下载 | 新增 `downloadLimitMb` 配额；下载前按 `downloads` 实际占用预检，超限任务失败并提示 | `downloads_engine_test` 配额用例 |
| 清理 | 删除 `HomeFeedState`、`JsonFileStore`、`AppTheme.build`、`AppColors.of` | `flutter analyze` + 全量测试 |
| 设置 | 下载设置新增「下载配额」下拉（0 = 不限制） | `downloads_page_test` 冒烟 |

### 1.5 第十八轮：网络策略与任务恢复（2026-11-04，build 5）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 下载 | 「仅 Wi-Fi 下载」开关；`connectivity_plus` 检测 Wi-Fi/以太网，移动网络下任务停止并提示 | `downloads_engine_test` 新增移动网络用例 |
| ASR | 失败/取消且已有 `taskId` 时，再次生成复用 `resumeFiletrans`，不重新上传 | `asr_state_test` 新增续轮询用例 |
| 无障碍 | 封面增加图片语义标签（作品标题 + 封面） | `work_cover_test` 语义断言 |
| 依赖 | 新增 `connectivity_plus ^6.1.4`（7.x 需要 AGP 8.9.1，当前 8.7.3 不兼容），插件注册更新 | `flutter analyze` / Release 构建 |

### 1.6 第十九轮：网络恢复与播放页拆分（2026-11-04，build 6）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 下载 | Wi-Fi/以太网恢复后，仅自动重试因「仅 Wi-Fi」失败的任务 | `downloads_engine_test` 新增恢复用例 |
| ASR | LRC/SRT 写盘后校验文件真实存在，`saved` 与路径可信 | `asr_state_test` / `asr_filetrans_client_test` |
| 重构 | 拖动覆盖层 + 刻度尺 painter 拆至 `player_scrub_overlay.dart`；`player_page.dart` 3,129 → 2,947 行 | `player_page_test` 38 用例全绿 |
| 版本 | `0.1.0-alpha.6+6`，展示名 Alpha 0.1.0 | `version_consistency_test` |

### 1.7 第二十轮：队列拆分与发布流水线（2026-11-04，build 7）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 重构 | 队列单行提取为 `PlayerQueueItem`（`player_queue_item.dart`），保留原 key 与交互 | `player_page_test` 38 用例全绿 |
| CI | 新增 `.github/workflows/release.yml`：版本一致性、analyze/test、可选签名、APK artifact + SHA256 | 工作流静态评审 |
| 文档 | `PROJECT_MANAGEMENT` 补充 CI 发布步骤；明确下载清单/ASR 任务不纳入备份的理由 | 文档评审 |
| 版本 | `0.1.0-alpha.7+7`，展示名 Alpha 0.1.0 | `version_consistency_test` |

### 1.8 第二十一轮：队列列表拆分与装配测试（2026-11-04，build 8）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 重构 | 队列列表/空态/标题/清空拆至 `PlayerQueueList`；`player_page.dart` 2,861 → 2,790 行 | `player_page_test` 38 用例全绿 |
| 测试 | 新增 `app_services_test`：真实 `AppServices.bootstrap()` 装配、默认匿名、服务器地址恢复、不触发网络 | 2 用例通过 |
| 版本 | `0.1.0-alpha.8+8`，展示名 Alpha 0.1.0 | `version_consistency_test` |

### 1.9 第二十二轮：封面 / 译名组件拆分（2026-11-04，build 9）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 重构 | 背景/封面区拆至 `player_cover_area.dart`（`PlayerBackground` / `PlayerCoverArea`） | `player_page_test` 38 用例全绿 |
| 重构 | 译文优先标题拆至 `player_translated_text.dart`（`PlayerTranslatedText`），供后续队列组件复用 | 同上 |
| 行数 | `player_page.dart` 2,790 → 2,560 行（累计 3,129 → 2,560，-569） | `flutter analyze` |
| 版本 | `0.1.0-alpha.9+9`，展示名 Alpha 0.1.0 | `version_consistency_test` |

### 1.10 第二十三轮：歌词预览拆分与封面语义（2026-11-04，build 10）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 重构 | 歌词预览拆至 `player_lyrics_preview.dart`（`PlayerLyricsPreview`） | `player_page_test` 39 用例全绿 |
| 行数 | `player_page.dart` 2,559 → 2,360 行（累计 3,129 → 2,360，-769） | `flutter analyze` |
| 无障碍 | 播放封面增加图片语义「播放封面」 | 新增语义断言 |
| 版本 | `0.1.0-alpha.10+10`，展示名 Alpha 0.1.0 | `version_consistency_test` |

### 1.11 第二十三轮：asmr.one 首页 / 搜索 / 收藏页逻辑对齐（2026-11-18）

| 类别 | 变更 | 验证 |
| --- | --- | --- |
| 首页排序 | 默认排序改为 asmr.one 的「最新收录」`create_date desc`；信息流工具条支持 14 种排序预设 + 仅字幕，排序持久化；随机排序固定 `seed` | `home_page_test`（8 用例）、`home_search_test`、`utils_test`（`WorkSortOption` / `workSortOptions` 映射） |
| 热门 / 推荐 | 首页「热门作品 / 推荐作品」横向区块，`POST recommender/popular` 与 `recommend-for-user`；设置「个性化推荐」两个开关（默认开启）；推荐前 3 与热门前 3 相同隐藏推荐；「随心听」`betterRandom` 打开随机作品 | `home_page_test`（区块展示 / 关闭后不请求 / 仅字幕重建信息流）、`api_test`（POST body） |
| 搜索 | 筛选 / 高级搜索统一排序预设；新增评分 / 销量 / 价格 / 时长 / 年龄 / 语言 DSL（`$rate:` `$sell:` `$price:` `$duration:` `$age:` `$lang:`）；GET 恒带 `includeTranslationWorks=true`；关键词 >500 改 POST `/api/search/`；随机 `seed` | `home_search_test`（排序选择、DSL 拼接提交）、`api_test`（POST 阈值 / includeTranslationWorks / seed） |
| 评价 / 进度 | 详情页评价面板（1–5 星、5 种进度、≤500 字评价、删除二次确认并移除本地收藏）；详情头部显示「我的评分 / 进度」；未登录提示 | `work_review_sheet_test`（4 用例）、`user_reviews_state_test`（10 用例）、`work_detail_page_test` |
| 收藏页 | 收藏 Tab 新增范围 chips：本地收藏 / 我的评价 / 想听 / 在听 / 听过 / 重听 / 搁置；服务端列表 7 种排序、下拉刷新、滚动分页、条目编辑；未登录 / 空态文案 | `library_review_lists_test`（6 用例）、`collection_page_test`（原有 6 用例无退化） |
| 数据 / 模型 | `Work.progress`、`UserReviewSnapshot`、`RemoteReview.copyWith`；`fetchMyReviews(order/sort)`、`putReview(replaceAll)`；作品列表默认 `pageSize` 24 → 20 | `api_test`（51 用例）、`user_reviews_state_test`、`models_test` |
| 文档 | 新增 `docs/asmrone-frontend-logic.md`（官方前端页面逻辑与端点文档增补项） | 代码评审 |
| 卡片元信息 | 作品卡片「编号 + 发布日期」行硬约束：辅助小字缩放封顶 1.2×、两段各占半宽 + `FittedBox(scaleDown)`，系统超大字号 / 窄卡片下不重叠、不截断 | `work_card_test` 新增 2.5× / 3.0× 字号 + 120dp 窄卡片回归（7 用例） |
| 暗色标签 | 作品卡片 / 列表行标签 pill 暗色下提亮一档 + 0.8dp 细描边（`AppSurfaces.pillTint` / `pillBorder`），浅色模式不变 | `work_card_test`（暗色标签底色亮度 > 卡片、描边存在） |
| 详情文件树 | 目录行标题 w400→w600（高于文件行 w500）、图标与名称间距 4→10dp、缩进步长 24→30dp（子项标题仍与父文件夹名左对齐）；展开 / 收起改用 `SliverAnimatedList` + `SizeTransition/FadeTransition` 180ms 动画 | `detail_file_tree_test`（14 用例，含动画中途高度断言） |
| 版本 | 保持 `0.1.0-alpha.10+10`（本轮不改版本号） | `version_consistency_test` |

### 1.12 资料库 / 收藏与歌单整理（2026-11-18，build 10）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 首页信息流 | 移除「仅字幕」；排序按 `WorkSortField` 每字段一行，右侧升序 / 降序切换（选中行显示方向按钮，随机字段无方向）；数据源 chips：最新作品 / 热门作品 / 推荐作品，选择后信息流走对应接口并分页；删除首页热门 / 推荐横向区块与设置「个性化推荐」分组 | `home_page_test`、`home_search_test`、`utils_test`、`state_test`；设备截图 `round24_04_sort_direction.png` / `round24_05_popular_feed.png` |
| 收藏页范围（我的评价 / 歌单 / 五个进度） | 范围 chips 与「我的评价 / 想听 / 在听 / 听过 / 重听 / 搁置」**同一行**，另含「歌单」；我的评价走 `GET /api/review` 卡片流；歌单 = 账号播放列表，**沿用原收藏页样式**（标题 + 下拉菜单切换 / 新建 / 重命名 / 删除 + 作品卡片流），系统歌单显示为「我标记的 / 我喜欢的」 | `library_review_lists_test`、`collection_page_test`；设备截图 `round24_06_library_favorites.png`、`round24_10_account_playlists.png` |
| 播放列表 Tab（本地文件顺序表） | 恢复原「专门播放列表」管理样式（标题 + 新建按钮 + 可拖拽排序的列表卡片 + 详情播放），**只包含本地文件顺序表**，不再出现账号歌单 | `collection_page_test`；设备截图 `round24_07_library_playlists.png` |
| 歌单空态 / 头部 | 账号歌单为空时稳定显示「歌单还是空的」（修复「正在加载 → 空态」反复跳动）；「N 个作品」小字贴右并与歌单名垂直居中 | `collection_page_test`（空态多帧稳定 + 居中对齐断言）；设备截图 `round24_10_account_playlists.png` |
| 收藏按钮语义 | 详情页 / 播放页点击收藏 = 自动标记进度「在听」（再次点击取消；有评分 / 文字时只清进度），长按 = 加入账号播放列表 / 本地歌单；五个进度与评价面板不变 | `work_detail_page_test`、`player_page_test`、`user_reviews_state` |
| 资料库作品列表统一 | 收藏 / 账号播放列表详情 / 历史均使用 `WorkCard` masonry 卡片流，无特殊列表行 | `collection_page_test`、`library_review_lists_test` |
| 详情文件树 | 已展开与未展开文件夹图标同色（`onSurfaceVariant`）；图标与名称间距 10dp、缩进 30dp、目录字重 w600；展开 / 收起 180ms 动画（上一轮特性保持） | `detail_file_tree_test`（14 用例）；设备截图 `round24_09_detail_tree.png` |
| 专辑模式 | 默认列表不显示序号，命名播放列表保留序号；两种行高一致 | `detail_album_test` |
| 启动图标 | 背景 `#F8BBD0`（浅粉）+ 白色图形；自适应 108dp / 66dp safe zone / monochrome / iOS / Windows 同源保留 | `launcher_icon_test`（含真实 PNG 像素守卫）；设备截图 `round24_08_launcher_icon.png` |
| 版本 | 保持 `0.1.0-alpha.10+10`（本轮不改版本号） | `version_consistency_test` |

### 1.13 ASR 歌词 / 字幕打磨（2026-11-18，build 10）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 主文件名归属 | 歌词 / LRC / SRT / meta / 原始 JSON 以 `LyricKey.normalize`（去扩展名 + 小写 + 压缩空白）为 key：只在**最后一个点**之后且后缀是可识别扩展名时去掉（`foo.bar.mp3` → `foo.bar`），归一化幂等；`01 Track.mp3 / .wav / .flac` 共用一份；任务恢复时把旧版 `<workId>-<hash>.asr.*` 与旧版截断 key（`foo`）分别迁移到 `<workId>-<主文件名>.asr.*` 并改写 meta 内路径/任务路径 | `lyric_key_test`（7）、`services_test`（ASR key / gzip / 范围 / 迁移 / list 6 用例）、`asr_subtitle_management_test`（10，含点号保存读取与两种重启迁移）、`player_page_test`（PlayerController 点号字幕加载） |
| 长句自动拆分 | API 字/词级时间戳 + 句末强标点 + 词间 ≥600ms 间隔 + 最大行长（默认 **48** 单位，可设 32–72）；**弱标点（逗号/顿号）永不作断点**，硬上限只按长度断；**行末句号/逗号/顿号去掉**；过短行在间隔允许时合并；无 words 时按字符权重插值；拆分结果为空回退句级；`splitCues` 重新拆分保持内容完整 | `asr_line_splitter_test`（21）、`asr_filetrans_client_test`（words 解析 + buildSplitDocument）、`asr_subtitle_management_test`（从原始数据拆分 / 重新拆分） |
| WAV 本地压缩 | ASR 上传前对 `.wav` 流式压缩为 MP3（纯 Dart Shine、isolate、进度、取消、8/16/24/32-bit PCM 与 float、8k–192k 重采样、5.1 下混）；压缩失败或体积不划算回退原文件；设置项可关闭 | `wav_mp3_encoder_test`（27）、`asr_settings_section_test`（开关/行长 chips） |
| 原始数据保留 | 自动保存同时写 `.asr.raw.json.gz`；任务卡显示「已保留 ASR 原始数据」；管理页可查看/编辑原始 JSON 并重新拆分、恢复识别结果 | `services_test`（gzip 往返）、`asr_subtitle_management_test`（导入 raw / 恢复 / 导出 raw）、`widget/asr_subtitle_library_test` |
| 导入 / 导出 | 导出 LRC / SRT / 原始 JSON（SAF 另存为，MIME `application/octet-stream` 保证扩展名不被改写）；导入同作品已有 ASR 字幕 / 本地文件 / 剪贴板（覆盖二次确认），导入后进入任务列表与字幕管理 | `file_transfer_test`（8：通道协议/取消/错误/桌面兜底/解析）、`widget/asr_sheet_test`（导入面板）、`widget/asr_subtitle_library_test`（导出菜单）；设备实测 `1.srt` 保存无 `.txt` 后缀 |
| 字幕管理页 / 编辑 | 资料库右上角新增 `subtitles` 按钮；进行中任务进度 + 已完成列表（来源 / 语言 / 句数 / 原始数据 / 已编辑 / 生效范围）；菜单导出、编辑、生效范围、导入替换、打开作品、删除；编辑页支持改文本/起止时间/增删合并/重新拆分/恢复原始/原始 JSON | `widget/asr_subtitle_library_test`（5）、`widget/asr_tasks_page_test`（导出/编辑入口）、`widget/asr_sheet_test`（播放页无导出，仅引导文案） |
| 播放页约束 | 生成面板不再有「复制 SRT」，仅提示「导出/编辑在资料库右上角字幕文件」；播放器按主文件名 + 生效范围读取 ASR 原文/译文 | `widget/asr_sheet_test`（`asr-sheet-copy-srt` findsNothing）、`player_page_test`（ASR 歌词/译文读取） |
| 版本 | 保持 `0.1.0-alpha.10+10`（本轮不改版本号） | `version_consistency_test` |

### 1.14 作品卡片编号 / 日期字号一致性（2026-11-19，build 10）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 字号一致 | 卡片「编号 + 日期」改为以固定最大长度样本（`RJ00000000` / `0000-00-00`）＋实际文本＋运行字体测宽，两侧等宽槽位并**共用同一个最终字号**；不再分别 `FittedBox` 缩放导致一大一小。编号贴左、日期贴右，不换行/省略号 | `work_card_test`（新增 5 组「宽度 100–177dp × 系统字号 1.0–3.0×」下两侧最终字号/行高/颜色完全一致断言；原 2.5× / 3.0× 窄卡片用例补充字号相等与 ≤1.2× 上限断言） |
| 字体变宽 / 大字号 | 字号先按系统缩放（上限 1.2×）取目标值，再按两侧最大测宽整体等比缩小；实际文本也纳入测宽，极宽字体/异常长编号也不会碰撞或越界 | `work_card_test`（3.0× + 120dp、100dp 用例；`RenderParagraph.didExceedMaxLines == false`、两侧 rect 不重叠、不超出卡片） |
| 真机验证 | 模拟器（411dp）安装 release 包，系统字号 1.5× 与 1.0× 分别截图：同一卡片内编号/日期目视字号一致、无碰撞 | 设备截图 `round25_13_card_meta_font150.png` / `round25_14_card_meta_default.png` |

### 1.15 首页随机刷新 + 底部浮动胶囊（2026-11-19，build 10）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 随机排序刷新 | 下拉刷新时重新生成随机 seed 并重载第 1 页（`random` / `betterRandom` 均生效），普通排序直接刷新；翻页仍固定 seed 不重复/跳变 | `home_page_test` 新增「随机排序下拉刷新」用例：`RefreshIndicator.show()` 后断言新请求 `page=1` 且 seed 与刷新前不同 |
| 底部浮动胶囊 | 「数据源 / 排序」从左下浮动胶囊打开，「随心听」固定在右下；半透明玻璃 + 细描边、不随信息流滚动；搜索预选框 / 搜索结果打开时隐藏；窄屏文案省略不溢出；列表底部留安全区 | `home_page_test`（新增位置断言：排序胶囊贴左、随心听贴右、均在页面底部且不在 `CustomScrollView` 内）；设备截图 `round25_15_home_floating_pills.png` |
| 真机验证 | 选择「随机排序」后首屏为 RJ01065109 / RJ01259013；下拉刷新后首屏变为 RJ121288 / RJ119047（重新随机且回到第 1 页）；底部胶囊位置/点击正常（坐标由 debug 测量确认） | 截图 `round25_24_random_1.png` / `round25_25_random_2.png` |

### 1.16 设置 / 档案重构、播放菜单与文档 / 文件树打磨（2026-11-19，build 10）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 设置页重做 | 单页紧凑分组：账号与服务器（状态/服务器/测试连接/退出）、外观、播放、歌词、翻译、下载、ASR、存储、关于；分区标题 = 小圆角图标 + 13.5sp w700，18dp 圆角卡片 + 0.6dp 细线，行尾状态值；**删除几乎所有灰色说明文字**；账号行、主题分段、色板、开关、滑块、模型/语言 chips、缓存清理等行为保留 | `widget/settings_page_test`（6）、`widget/asr_settings_section_test`（7）、`translation_widgets_test`（21）；360dp 窄屏无 overflow 守卫；设备截图 `round25_31/32/33` |
| 档案页重做 | 紧凑账号卡 → 一行 4 项统计（收听时长 / 播放次数 / 收藏 / 已下载作品）→ 我的内容（下载管理 / ASR 任务 / 本地内容 / 导出 / 导入）→ 数据（存储占用 + 清理缓存）→ 详细设置入口 + 版本页脚；移除「云端」「统计/数据」冗长说明与巨型设置卡片 | `widget/profile_page_test`（7，含登录/退出、ASR 入口、导入导出、清理确认、360×640）；设备截图 `round25_30` |
| 图片翻译面板 | 删除模型尺寸 chips、目标语言文案、免费通道说明与错误页长提示；仅保留标题、译文/空态/错误、复制和重新翻译；目标语言与 B站模型尺寸统一在「设置 → 翻译」 | `translation_image_panel_test`（5：不再出现模型 chips/说明文字、无文字不可复制、场景关闭、错误重试、复制状态） |
| 播放页菜单 | 「定时关闭」→「睡眠模式」，面板改为暗色玻璃底部弹层（预设胶囊 3 列、播完当前/关闭睡眠、淡出开关、活动状态），无长说明；「播放标记」不再是替换主体的沉浸页，改为同款弹层（最大 72% 屏高、导出/清除/重命名/删除/跳转保留）；队列页 ↔ 播放主体 260ms 淡入+滑入过渡；本地播放列表详情页路由淡入+滑入 | `widget/player_sheets_test`（7：玻璃结构/预设应用/END/关闭/淡出/标记空态与列表/长按菜单）、`widget/player_page_test`（50，含睡眠模式标签、标记弹层关闭、队列 AnimatedSwitcher） |
| 文档查看 | 删除「台本 / 文本文档 · 编码：xxx」副信息行；干净标题行 + `Scrollbar` + 可选中文本（1.75 行高、20/28 边距）；翻译/编码/关闭保留，编码菜单 tooltip 显示当前编码 | `widget/script_document_sheet_test`（4） |
| 文档翻译 | 整篇一次请求，移除 30000 字符截断与分块逻辑；哔哩哔哩渠道文档场景自动改用 `Index-Nailong-2B`（262144 ctx，官方 ja→zh / en→zh / zh→en / zh→ja 固定模板，省略 max_tokens，10 分钟超时）；其他语向回退普通模型；缓存 key 区分 Nailong | `translation_bilibili_client_test`（34，含 Nailong 请求体/四方向模板/方向选择/回退/缓存 key）、`translation_widgets_test`（21，整篇不截断） |
| 社团 / 声优搜索 | 详情页社团、声优 pill 与标签一样可点击：回首页并以 `$circle:` / `$va:` DSL 展示标准搜索结果页 | `widget/detail_meta_search_test`（2）；设备截图 `round25_39_deep_tree`（详情页） |
| 深目录树缩进 | 根目录项为 0 层；最深可见层级 ≤3 保持每级 30dp 固定缩进；>3 时每级 = 3×30 / 最深可见层（最深处绝对缩进恒 90dp）；展开/收起缩进 180ms 平滑动画，分隔线同步动画；无深度截断/溢出 | `widget/detail_file_tree_test`（20：公式单测 + 6 层深树逐级 15dp + 动画中途值断言 + 浅树仍 30dp） |


### 1.17 ASR 歌词行处理：行末标点 / 弱标点断行 / 默认行长 / 短行合并（2026-11-19）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 行末标点清理 | 每行末尾不再出现 `。，、`（同时覆盖 ASCII `,` `.`）；行内标点保留；纯标点行被跳过 | `asr_line_splitter_test` 新增/改写用例：强标点、逗号、顿号、引用收尾、百炼文本、日文长句；`AsrLineSplitter.trimLineEndPunctuation` 单测覆盖 |
| 弱标点不断行 | 逗号 / 顿号 / 分号 / 冒号不再作为断点；即使超出单行上限也只按长度断，不再为踩逗号回退到很早的短行 | `asr_line_splitter_test`「弱标点永远不作为断点」用例：40+ 单位全逗号文本默认单行、窄上限按长度切；Q 系列 API 文本用例 |
| 单行长度上限 | 默认 24 → **48** 加权单位；设置可选 **32/40/48/56/64/72**；旧默认 24 启动时一次性迁移到 48（之后用户设置保留） | `AsrSplitOptions` 默认值测试；`widget/asr_settings_section_test` 选择 56 持久化；`AppSettings.load` 迁移逻辑 |
| 短行合并 | 拆分后短于 `minLineUnits` 且间隔 ≤600ms 的相邻行合并；跨大段静音保留分行；默认上限内长句尽量保持单行 | `asr_line_splitter_test` 默认长句单行、窄上限分行、短句跨句合并用例 |
| ASR 译文行 | 手动翻译写入的译文 LRC/SRT 同样清理行末 `。，、`，不改变内部标点与行数 | `asr_translation_test`（8）、`asr_subtitle_management_test`（7，按窄上限重新拆分后文本保留） |

### 1.18 字幕整段翻译 / ASR 直链与 MP3 优先 / 详情副行状态图标（2026-11-19）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 字幕整段翻译（LLM） | ASR 字幕手动翻译不再按 20 行一批：所有待译行放进**一次**请求（JSON 数组）；`WholeSegmentTranslationApi` 可选接口，整段上下文保持人名 / 称谓一致；整段解析失败才逐行兜底 | `translation_client_test`（30：25 行 1 次请求、空行保留、整段失败逐行兜底）、`translation_controller_test`（36：25 行 1 次整段调用、映射/缓存/回退） |
| 字幕整段翻译（B 站 Nailong） | 方向可判定时整段用 **Index-Nailong-2B**（262144 ctx、10 分钟超时、不传 max_tokens）发送 `buildWholeSegmentPrompt`，要求等长同序 JSON 数组、全段人名/术语一致、不合并/拆分；方向不支持或解析失败回退一次通用 Index-Translate 整段请求；再失败逐行兜底 | `translation_bilibili_client_test`（38：Nailong 请求体、提示词 JSON、25 行一次请求、方向回退、非法 JSON 回退）、`translation_bing_client_test`（18：整段一次 POST） |
| ASR 公开直链 | `mediaDownloadUrl` 等候选仅接受绝对 http(s)、非 localhost/私网、host 与当前 API origin 不同的公开 CDN；命中时直接提交给 DashScope `input.file_urls`，跳过下载 / WAV 压缩 / OSS 上传；同源媒体因需要 Bearer 鉴权永不直传；直链提交被服务端立即拒绝时本次任务回退常规上传 | `asr_filetrans_client_test`（37：公开/同源/私网规则、`buildSubmitBody` 直链、直链路径 0 下载/0 压缩/0 上传、取消、直链拒绝回退） |
| 同主文件名 MP3 优先 | 文件树中查找同作品、同归一化主文件名、`.mp3` 的音频节点（同目录优先）；存在即作为上传源，避免下载/压缩整段 WAV；**即使原 WAV 有公开直链，也优先上传现成 MP3**；只有找不到 MP3 时才使用原曲目直链 | `asr_filetrans_client_test`（37：同词干 MP3 选择、同目录优先、mp3 无直链时不上传原 WAV 直链、服务级上传源为 mp3 且压缩 0 次、文件树失败回退原曲目） |
| 详情树 ASR 字幕图标 | 音频文件有已生成 ASR 字幕时，副信息行在合并字幕后显示 `graphic_eq` 小图标（Tooltip「已有 ASR 字幕」）；按主文件名共享；生效范围限制时只对包含的 trackKey 显示；字幕条目已加载时范围优先于 jobs 回退 | `detail_file_tree_test`（24：done job 显示、同作品其它曲目/其它作品不显示、scope 限制排除、条目删除后 job 回退） |
| 详情树已下载图标 | 「已下载」`download_done` 小图标从行尾移入副信息行内联（字幕/ASR 图标之后，跟随文字换行，不贴右边缘）；下载中转圈、失败红叹号仍保留 | `detail_file_tree_test`（24：已下载图标 key、位于 meta Wrap 内、`vtt` 之后、不再贴行尾；未下载不显示） |

### 1.19 设置 / 档案 / 搜索文案与版本号规范（2026-11-19，Alpha 0.1.0-alpha.11+11）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| API Key 可粘贴 | LLM API Key / 百炼 ASR API Key 输入框不再使用 `obscureText` 密码模式，改为普通单行文本框（保留关闭自动纠错/建议），可正常长按粘贴；服务端登录密码仍保持密码框 | 代码审查；`translation_widgets_test` / `widget/asr_settings_section_test` 编辑入口回归 |
| 主题设置窄屏布局 | 「主题模式 / 主题色」改为**标题一行、选项下一行**：主题模式用可换行的 ChoiceChip（跟随系统 / 浅色 / 深色），主题色用 Wrap 色点；不再放在 ListTile trailing 被挤成竖列 | `widget/settings_page_test` 新增 320×640、1.8× 字体用例（选项齐全、无布局异常）；设备截图 `round26_02_settings_theme_stacked.png` |
| Index 通道命名 | 用户可见渠道名「哔哩哔哩 / B站」统一改为 **Index**：场景渠道下拉、设置分区「Index 免费通道」、测试连接文案；模型尺寸 chips 只显示 **2B / 9B / 35B-A3B**，不再带「轻量 / 均衡 / 旗舰」说明 | `translation_widgets_test`、`translation_controller_test` 断言更新；截图 `round26_03_settings_index.png` |
| 首页搜索提示 | 搜索框提示语统一为「搜索」，不再写「搜索 RJ号 / 关键词 / 标签 / 声优」或搜索态长句 | `widget/home_page_test`、`widget/app_shell_test` 断言；截图 `round26` 系列 |
| 档案页账号卡 | 用户名下方不再显示「已登录 · 评分 / 收藏同步可用」等状态，改为显示当前服务器 **Endpoint**（`auth.serverUrl`） | `widget/profile_page_test` 改为断言 `harness.auth.serverUrl`；截图 `round26_01_profile_endpoint_version.png` |
| 版本号规范 | 按 `docs/PROJECT_MANAGEMENT.md` 推进为 **`0.1.0-alpha.11+11`**（`pubspec` / `AppInfo.version` 同步）；档案页脚改为标准短版本 `v0.1.0-alpha.11`；APK 命名改为 `kikoe-0.1.0-alpha.11+11.apk` | `version_consistency_test`、`utils_test` 版本断言；构建记录 |

### 1.20 CI 首次运行失败定位：测试字体环境依赖（2026-11-24）

GitHub Actions 首次 CI（run `45416726600`，提交 `21a8e1c`）在 **Unit & widget tests**
步骤失败（**4 / 887**）；依赖安装、格式检查（advisory）与 `flutter analyze` 均通过。
结论：**非 CI 基础设施故障、非应用代码回归**，而是测试辅助依赖宿主机字体。

| 项目 | 内容 |
| --- | --- |
| 失败用例 | `home_search_test`（高级搜索面板 ×2）、`script_document_sheet_test`（读取失败重试）、`detail_file_tree_test`（已下载图标内联） |
| 根因 | `test/helpers/test_env.dart` 的 `loadTestFonts()` 依赖宿主机真实字体（Windows SimHei / macOS PingFang / Linux Noto CJK）。`ubuntu-latest` 镜像只有 `fonts-noto-color-emoji`，两个 Noto CJK 路径都不存在，函数静默退化为 `flutter_test` 方块测试字体（更宽 / 更高），按 SimHei 度量校准的像素与懒加载断言随之失败 |
| 复现 | 本地执行 `KIKOE_TEST_SKIP_FONTS=1 flutter test test/widget/home_search_test.dart test/widget/script_document_sheet_test.dart test/widget/detail_file_tree_test.dart`，复现完全相同的 4 个失败与数值（`RenderFlex overflowed by 8.2 pixels`、`361.0` vs `< 298.0`、`Bad state: No element`） |
| 修复 | 高级搜索 / 排序面板 `ListView` 增加稳定 key，测试改用面板自带 `Scrollable`（不再 `find.byType(Scrollable).first/last` 猜顺序）；详情副行用例改用 1000×844 加宽行面，断言与字体度量无关；台本文档错误态改为可滚动 `SingleChildScrollView`（长错误文案不再 overflow）；`loadTestFonts` 支持 `KIKOE_TEST_SKIP_FONTS=1` / `KIKOE_TEST_FONT=<path>`，找不到系统字体时打印告警 |
| 门禁 | `flutter analyze` 0 issue；`flutter test` 在**加载系统字体**与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式下均通过（修复时 887 / 887；并入下方 ASR 回归后 893 / 893） |

### 1.21 ASR 歌词主文件名点号切分修复（2026-11-24）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 主文件名切分 | `LyricKey.stemOf` 只在**最后一个点**之后且后缀是可识别音频/字幕扩展名时去掉：`foo.bar.mp3` → `foo.bar`，`foo.bar` 再归一化仍为 `foo.bar`；`01. トラック`、`file.v2`、`第1話.2` 原样保留 | `lyric_key_test`（7：点号主文件名、同主文件名多后缀、幂等） |
| 播放页与 ASR key 一致 | 播放按展示名（已去扩展名）、ASR 按文件名计算的 key 相同；`asrBaseNameFor` 不再二次截断；PlayerController 能加载 `foo.bar` 的 ASR 歌词 | `asr_subtitle_management_test`（点号保存读取）、`player_page_test`（PlayerController 按展示名找到 ASR 歌词） |
| 旧字幕迁移 | 启动时按 `.asr.meta.json` 的 `trackTitle` 重新规范化旧 key，`<workId>-<旧 token>.asr.*` 迁移到正确前缀；有任务记录与无任务记录两种场景都覆盖；中文/空格 token 走 `migrateAsrToken` 精确前缀匹配；`foo` → `foo.bar` 迁移不会叠成 `foo.bar.bar` | `asr_subtitle_management_test`（3：点号保存读取、旧截断 key 迁移并同步任务、无任务记录迁移） |
| 构建说明 | 本轮只改代码/测试/文档，版本保持 `0.1.0-alpha.11+11`，未重新构建 APK；§4 仍为 alpha.11 构建记录 | `flutter analyze` 0 issue；`flutter test` 893 / 893 |

### 1.22 返回键层级修正 + 临时禁用预测式返回动画（2026-11-24，Alpha 0.1.0-alpha.12+12）

**问题**：Android 16 + targetSdk 36 默认启用预测式（渐进式）返回。Flutter 的
预测式返回手势按 `WidgetsBindingObserver` **注册顺序**派发，本项目的 AppShell
内部 Navigator 中，压在播放页 / 全屏图片预览下方的详情页会抢先处理手势：
表现为「从播放页返回先弹下面的页面，直到下层退回第一级才关播放页」「图片预览
返回时图集关不掉、下面详情页被弹出」。

**根因验证**：widget 测试注入 `flutter/backgesture` 平台消息（start → update →
commit）后，手势期间 `rootNavigator.userGestureInProgress == false`、
`shellNavigator.userGestureInProgress == true`，且提交后 `shellNavigator.canPop()
== false`（详情页被弹出）而播放页仍在——即手势被内部 Navigator 的详情路由抢走。

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 返回键层级统一 | 新增 `lib/ui/navigation/app_back.dart`：根 Navigator 覆盖层（播放页 / 全屏图片预览 / 根级弹层）→ AppShell 内部 Navigator 页面（页面自身 PopScope 优先）→ 非首页标签切回首页 → 首页退出应用；AppShell 的返回拦截改为 `maybePop` 委托 | `test/widget/back_navigation_test.dart`（10）：播放页压在详情页上返回只关播放页 / 图片预览压在详情页上返回只关图集 / 内部页面逐级返回 / 标签回首页 / 首页退出 |
| 播放页返回语义 | 系统返回先收起队列 → 歌词内部视图，再关闭播放页；顶栏返回 / 歌词关闭键显式关闭根 Navigator 上的播放页；播放页下的 AppShell 页面不受影响 | `back_navigation_test` 队列收起 + 顶栏返回用例；`player_page_test`「系统返回键先退出歌词模式，再退出播放页」「歌词模式 lyrics-close 直接退出播放页」回归 |
| 图片预览层级 | `showWorkImageGallery` 显式 `useRootNavigator: true`，图集是根级全屏覆盖层：返回键只关图集，不弹出下方详情页 | `back_navigation_test` 图集用例；`image_gallery_translation_test` 并列翻译面板回归 |
| 预测式返回动画临时禁用 | `AndroidManifest.xml` 显式 `android:enableOnBackInvokedCallback="false"`；`AppTheme` Android 过渡由 `PredictiveBackPageTransitionsBuilder` 改回 `ZoomPageTransitionsBuilder`；两者需同时恢复 | `back_navigation_test` 配置守卫 2 用例（清单开关 + 过渡构建器）；release 合并清单 `merged_manifests/release/processReleaseManifest/AndroidManifest.xml` 已确认包含该属性 |
| 手势事件兜底 | 即使框架收到预测式返回手势事件（start / update / commit），也只会关闭根 Navigator 顶层页面（播放页），不会弹出下方详情页 | `back_navigation_test`「即使收到预测式返回手势事件，也只关闭根 Navigator 顶层页面」 |
| 版本 / 构建 | 版本推进为 **`0.1.0-alpha.12+12`**；`flutter analyze` 0 issue；`flutter test` **903 / 903**；Release APK 69,211,954 bytes，SHA256 `7D5F4FFCAA9C7954C64029CDC06AC1738FA4C90FB7DD0C5912533E030E51F395` | `version_consistency_test`、全量门禁、§4 构建记录 |
| **Android 16 设备验收（模拟器）** | AVD `Medium_Phone_API_36.1`（Android 16 / API 36，1080×2400，density 420，手势导航 mode=2，targetSdk 36）。在**真实系统返回手势**（`input swipe` 左缘滑动）下逐级验证：① 详情页 → 播放页 → 返回：**播放页关闭、详情页保留**；② 播放页队列页 → 返回：收起队列、播放页保留；③ 播放页封面 → 返回：播放页关闭、详情页保留；④ 详情页 → 返回：回首页；⑤ 首页根 → 返回：退出到桌面（launcher 前台）；⑥ 详情 → 插画图集 → 返回：**图集关闭、详情页保留**。手势进行中只有系统返回箭头，**无预测式/渐进式页面缩放预览** | 截图 `round27_01~16`（本地 gitignored）；`dumpsys activity` 确认首页返回后 launcher 前台；semantics dump 确认页面层级 |
| **alpha.11 A/B 对照（bug 复现）** | 在同一 Android 16 模拟器安装旧版 `kikoe-0.1.0-alpha.11+11.apk`（无 Manifest opt-out、Android 预测式过渡）：详情页 → 播放页 → 手势返回 #1 后**播放页仍在**（下方详情页被弹出）；返回 #2 落到**首页**（跳过详情页）——完整复现用户报告的「先处理播放页下面页面、最后才关播放页」。重新安装 alpha.12 后同一操作序列表现正确 | 截图 `round27_21~23`（旧版）、`round27_14`（新版同位置对照）；旧版返回 #2 后首页可见、详情页不再存在 |

**结论**：Android 16（API 36）系统返回手势在 alpha.12 上只作用于当前最上层页面，
预测式返回动画已禁用；alpha.11 可稳定复现原问题，A/B 对照成立。后续恢复预测式
动画仍需实现嵌套 Navigator 的手势目标路由处理（见 §6 / ROADMAP）。

### 1.23 五步欢迎引导页（2026-12-01 重构验证）

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 五步引导与返回层级 | 删去原介绍页，改为 `1 / 5 · 登录` → `2 / 5 · 外观与隐私` → `3 / 5 · 播放与下载` → `4 / 5 · AI 翻译` → `5 / 5 · ASR 歌词`；每类设置各自独立一页并配顶部说明横幅与逐项功能介绍；系统返回与「上一步」逐级回退；任一步「跳过」不被空自定义服务器阻塞 | `test/widget/welcome_page_test.dart`（8 用例） |
| 重做登录首屏 | 登录框居中占主体，去除冗余“免登录”小字说明；服务器选择置于登录框下方；账号/ASMR One 游客登录成功自动推进到第 2 步，失败展示明确错误；切换未填地址的自定义服务器隐藏游客按钮，填后保存地址生效 | `welcome_page_test.dart`、`server_setup_page_test.dart`（4 用例） |
| 四页独立设置与规范 | 外观与隐私、播放与下载、AI 翻译（`Index` / `Bing 免费` / `LLM`、`2B`·`9B`·`35B-A3B`、普通文本 API Key）、ASR 歌词（百炼 / OpenAI 兼容、普通文本 Key）全部配置生效且符合设计规范 | `welcome_page_test.dart`、`translation_widgets_test.dart`、`asr_settings_section_test.dart` |
| 全新安装 vs 升级识别 | 全新安装无本地设置时写 `welcomeCompleted = false`，冷启动进入 `WelcomePage`；已有本地设置、`SecureStore` 凭据、本地 store 或 `AppDatabase.hasUserData()` 的老用户自动补标 `welcomeCompleted = true` 并跳过；备份导出/导入排除 `welcomeCompleted` | `state_test.dart`（27 用例）、`app_services_test.dart`（3 用例）、`backup_service_test.dart`（4 用例） |
| 设置页重开与共享组件修复 | 「设置 → 关于 → 欢迎引导」走根 Navigator 重开后进入 `1 / 5 · 登录` 且可关闭返回；`WelcomePage` 底栏置于 `Scaffold.bottomNavigationBar`；`SettingsSectionCard` 改 `Material`、堆叠行支持可选 `subtitle` 与 `Expanded` 标题、`showPlainTextInputDialog` 托管控制器；`320×640 + 1.8×` 五步均无溢出 | `settings_page_test.dart`（8 用例）、`welcome_page_test.dart` 双字体全绿 |

### 1.24 播放页下滑黑屏修复（2026-12-01，alpha.12 代码线未重新打包）

**问题**：全屏播放页向下拖动时，播放页下方露出**纯黑背景**，看不到原本的首页 /
详情页；松手回弹或路由关闭后才恢复。预期是播放页在上层，下滑过程中透出原界面。

**根因**：`AppRoutes.player` 的 `PageRouteBuilder` 使用默认 `opaque: true`。
播放页入场动画完成后，路由 Overlay entry 标记为不透明，`Overlay` 会把下层
AppShell 移出舞台（`_Theater.skipCount`）；页内跟手下滑由 `AnimatedSlide` 驱动，
此时还未触发路由反向动画，下层没有任何内容可绘制，露出的区域即窗口黑底。

**修复**：播放页路由显式 `opaque: false`。下层 AppShell 在播放页打开期间保持
渲染，下滑时透出原界面；`ModalRoute` 自带的 `ModalBarrier` 继续拦截下层点击/手势，
`barrierColor` 仍为 null，不额外压暗。未改动进入/退出动画、返回键层级与手势阈值。

| 项目 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 真实路由打开 | 通过 `AppRoutes.openPlayer` 打开播放页（非测试里的 `MaterialPageRoute`），下层启动页仍处于舞台；opaque 路由时该下层页面会被 `Overlay` 跳过，finder 找不到 | `player_page_test`「真实播放页路由下滑过程中下层界面保持渲染（非黑屏）」打开后断言 |
| 下划过程 | 在封面区拖动 100dp（低于 16% 屏高退出阈值），播放页仍在、下层启动页仍在舞台；松手回弹后仍保持 | 同上，拖动中 + 回弹后断言 |
| 退出回归 | 原「封面模式下滑手势退出播放页」继续通过：下滑 260dp 松手关闭播放页并回到入口页 | `player_page_test` 原用例；本轮一并跑过 `player_sheets_test` / `mini_player_test` / `back_navigation_test` |
| 门禁 | `flutter analyze --no-fatal-infos` 0 error / 0 warning；`flutter test` **915 / 915**（系统字体与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式均通过） | §3 / §4 |
| 构建说明 | 本轮只改路由透明度 + 测试/文档，版本保持 `0.1.0-alpha.12+12`，未重新构建 APK；现有 alpha.12 APK 不包含欢迎页与本修复，设备视觉验收待下一版构建 | §4 |

**结论**：黑屏根因与修复均在真实路由的 widget 回归中可复现/验证（修复前用例
失败，修复后通过）；由于未重新打包，未在 Android 模拟器上做本次视觉验收。

### 1.25 UI 布局、性能与一致性专项优化（2026-12-01，alpha.12 代码线未重新打包）

| 类别 | 验证内容 | 测试 / 证据 |
| --- | --- | --- |
| 播放重建与边界 | `PlaybackController` 拆出 `positionListenable` / `bufferedPositionListenable`；`PlayerPage` 下滑改局部 `_pageDrag` `ValueNotifier`（验证下滑中 `PlayerBackground` 未重建）、切层补充 `IgnorePointer`/`ExcludeFocus` 与 `RepaintBoundary`；`MiniPlayer` 移除 `IntrinsicHeight` 改固定 62dp 高度并仅订阅必要字段 | `player_page_test`「下滑手势只更新位移通知器，不重建整页与 PlayerBackground」；`mini_player_test`「MiniPlayer 固定高度无 IntrinsicHeight、独立进度监听且 1.8x 不溢出」 |
| 毛玻璃统一与降级 | 抽离 `AppGlass`、`GlassContainer.pill` 与 `AppEffects.glassEnabledNotifier`；新增设置页「毛玻璃效果」开关，与系统「减少动态效果」共同控制首页胶囊、资料库胶囊、`glassAppBar` 与 `showPlayerGlassSheet`；`AppShell` 底栏移除无效 `BackdropFilter` | `settings_page_test`「毛玻璃效果开关写入设置…」；`home_page_test` 胶囊降级用例；`collection_page_test` 浮动切换降级用例；`player_sheets_test` 弹层降级用例；`app_shell_test` 底栏无 `BackdropFilter` |
| 自适应布局与 Key | `WorkGrid`/`WorkSliverGrid` 改按父约束宽度分列；首页搜索/词条/联想行与 `ProfilePage` 副标题支持 1.8× 字体无溢出且移除副标题 `FittedBox`；`CollectionPage` 浮动胶囊留白由实测高度派生；首页标签/声优词条键改 `type:name` 防同名冲突；清理 `CategoryListPage`/`WorkLayout`/`CoverScrubHost` | `work_grid_test`（2 用例）；`home_search_test`（1.8x 与同名标签/声优冲突 2 用例）；`profile_page_test`（1.8x 无溢出且无 `FittedBox`）；`home_page_test`（无死布局切换） |
| 门禁 | `dart format` 0 变更；`flutter analyze --no-fatal-infos` 0 error / 0 warning；`flutter test` **928 / 928**（系统字体与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式均全绿） | §3 / §4 |

## 2. 测试矩阵

### 2.1 单元 / 服务 / 翻译 / 主题测试（42 个文件 / 660 用例）

| 文件 | 用例数 | 覆盖内容 |
| --- | --- | --- |
| `subtitle_parser_test.dart` | 24 | VTT / SRT / LRC / 纯文本解析、BOM/CRLF/HTML 清理、cueAt/indexAt 边界、LRC↔VTT 往返、真实 VTT（105 条）解析、`SubtitleAssembler` ASR 合并 |
| `models_test.dart` | 42 | Work / Tag / Circle / LanguageEdition / Pagination / WorkPage / TrackNode / PlayableTrack / `TrackTreeParser`（真实文件树 28 音频全部配对字幕；精确词干优先、全局评分兜底、一对一不重复、自然排序、多版本去重）/ PlaybackTrack / Download 模型 / 收藏歌单历史模型 / Auth / Review 模型；全部 JSON 往返 |
| `api_test.dart` | 51 | URL 归一化、封面/媒体地址与 token 注入、fetchWorks/fetchWork/fetchTracks/fetchPlayableTracks/searchWorks（`/search` → `/search?keyword=` → `/works?keyword=` 回退）、fetchRecommendations、fetchTags/fetchCircles/fetchVas、fetchMyReviews/putReview/deleteReview、登录/游客/错误映射、401 自动重登重试、ApiException 分类；**fetchBytes 图片字节下载（同源带鉴权 / 第三方 CDN 跳过 token / 401·404·空内容·超过上限错误）**；**热门 / 推荐 POST body、随机 seed、搜索 `includeTranslationWorks` 与 >500 字符改 POST、fetchMyReviews order/sort/filter、putReview 整体覆盖 / 增量语义** |
| `utils_test.dart` | 21 | 时长 / 体积 / 速度 / 日期 / 数量 / 评分 / 价格 / 百分比格式化；RjUtils；常量与枚举（**`WorkOrder` 11 种、`workSortOptions` 14 项映射与默认值**） |
| `work_list_controller_test.dart` | 17 | 分页、错误态、hideNsfw / subtitleOnly 过滤、查询更新、dispose 竞态；`fetcher` 自定义数据源（推荐流） |
| `state_test.dart` | 27 | AppSettings（含 `welcomeCompleted` 首次安装与升级识别、`detailTitleShowOriginal` 等）默认值与持久化、AuthState、SearchState、CollectionState、AppPaths |
| `user_reviews_state_test.dart` | 10 | **新增**：未登录不请求 / 保存提示、默认 `filter=marked` 与服务端列表回填、范围 / 排序切换参数（`userRating` / `nsfw asc` 等）、分页去重、保存评价整体覆盖与本地列表同步（移出当前进度范围）、保存失败不污染快照、删除评价、退出登录清空、`rememberSnapshot` |
| `services_test.dart` | 27 | MediaResolver、LyricCache（**ASR 主文件名 key / 同后缀共享 / gzip 原始数据 / 生效范围 / 旧 hash 迁移 / listAsrKeys & listWorkIds**）、SubtitleRepository、AppServices.bootstrap（TagCatalog / MarkerStore 注入） |
| `lyric_key_test.dart` | 7 | 主文件名去扩展名（**最后一个点 + 可识别扩展名**，`foo.bar.mp3` → `foo.bar`）、归一化（大小写/空白/后缀）、**幂等**、扩展名识别、磁盘安全化（非法字符/中文/超长哈希）、导出文件名 |
| `asr_line_splitter_test.dart` | 21 | **本轮改写**：默认 48 单位长句单行 / 窄上限按长度断行、句末强标点软断、**弱标点（逗号顿号）永不断行**、**行末 `。，、`（含 ASCII）清理**、短行合并、无 words 原子插值、英文/日文、时长上限、时间重叠规范化、`splitCues`、幂等、`unitsOf`、2.4 万词性能冒烟 |
| `wav_mp3_encoder_test.dart` | 27 | **新增**：WAV 头解析（PCM/float/EXTENSIBLE、24/32-bit）、流式编码 MP3 帧结构、8k/96k 重采样、5.1 下混、取消删除输出、isolate 进度/取消、ADPCM/非法文件异常、目标采样率映射 |
| `asr_subtitle_management_test.dart` | 10 | 导入歌词写 LRC/SRT/meta、字幕列表与导出、原始 JSON 导入/按字级拆分、编辑保存 edited 标记、重新拆分、生效音频范围、同作品候选/删除、重启旧 hash 迁移；**点号主文件名保存读取、旧截断 key（foo → foo.bar）迁移并同步任务、无任务记录按 meta.trackTitle 迁移** |
| `file_transfer_test.dart` | 8 | **新增**：SAF 保存/取消/平台错误、文件选择与内容解析、不支持平台提示剪贴板、桌面 exports 兜底、导入内容解析（字幕/原始 JSON） |
| `tag_catalog_test.dart` | 19 | TagCatalog 加载 / 7 天缓存 TTL / 联想排序 / DSL / topTags / JSON 往返 |
| `playback_marker_test.dart` | 12 | PlaybackMarker JSON / 片段判定 / 时间格式化 / copyWith；MarkerStore 排序、导出、持久化、清除 |
| `playback_source_state_test.dart` | 2 | **新增**：PlaybackSourceState 设置 / 清空 / 空白归一化 / 通知次数 |
| `services/dedicated_playlist_store_test.dart` | 16 | **新增**：专门播放列表 store（创建/重命名/删除/加条目去重/移除/排序/移动/清空/列表排序/按作品查询/持久化重载） |
| `collection_sync_test.dart` | 14 | 云端收藏同步：只拉取 `filter=marked`（收听进度不导入）、云端→本地合并、本地→云端推送、删除移除、分页、并发保护、失败降级、`favoritesSyncUnavailable`、自动同步冷却与强制刷新、收藏联动、FavoriteEntry JSON 兼容 |
| `downloads_engine_test.dart` | 7 | 下载自动重试（5xx 2s/4s、4xx 不重试）、恢复续传、去重、错误文案、取消 |
| `work_cover_test.dart` | 12 | 4:3 兜底、真实比例注入与缓存、徽章开关、`coverUrl`/`CoverSize`、NSFW 模糊 |
| `translation_client_test.dart` | 30 | DeepSeek 客户端：端点拼接、请求体（模型/思考等级/目标语言）、错误与拒答启发式回退原文；**整段 `translateWholeLines` 一次请求（25 行不按 20 行分批）、整段解析失败逐行兜底** |
| `translation_bing_client_test.dart` | 18 | **新增**：Bing 免费通道端点/语言映射/响应解析/错误回退 |
| `translation_detector_test.dart` | 15 | **新增**：目标语言检测（中/日/英、含大量 ASCII 的台本识别中文、已是目标语言跳过） |
| `translation_controller_test.dart` | 36 | 多场景渠道选择（DeepSeek / Bing / 哔哩哔哩）、缓存、批量行翻译、测试连接三渠道；**ASR 字幕整段 `translateLyricLines`（25 行一次整段、缓存/空行/目标语言跳过、渠道不支持与异常回退）、哔哩哔哩模型尺寸缓存 key、图片翻译缓存/forceRefresh** |
| `translation_bilibili_client_test.dart` | 38 | **新增**：哔哩哔哩 Index-Translate 端点/三档模型标识、官方提示词（文本 / 文件名约束 / JSON 数组批量 / 图片严格只译文字 + `NO_TEXT`）、无鉴权 + 官方 UA + `enable_thinking=false`、重试、图片 `image_url` base64 data URL、思维链清理与无文字标记；**整段字幕 `translateWholeLines` 用 `Index-Nailong-2B` + `buildWholeSegmentPrompt`（同段人名一致、等长 JSON 数组），方向不支持/解析失败回退通用整段** |
| `translation_image_test.dart` | 5 | **新增**：图片 MIME 文件头识别、空/未知字节报错、小图原样返回、超大图按最长边 1600 缩小并重编码 PNG、自定义 maxEdge |
| `translation_image_panel_test.dart` | 5 | **新增**：图片翻译并列面板（加载→译文、模型尺寸切换重译、无文字提示且不可复制、场景关闭提示、读取失败可重试、复制状态） |
| `translation_cache_test.dart` | 9 | 翻译缓存写入/命中/过期/清理与 key 归一化 |
| `translation_widgets_test.dart` | 21 | 翻译设置区块（逐场景开关+渠道）、`AutoTranslatedText`、文档翻译面板；**哔哩哔哩模型尺寸 chips 切换、图片翻译场景渠道固定 B站** |
| `asr_filetrans_client_test.dart` | 37 | **新增**：百炼非实时文件转写客户端（getPolicy / OSS 上传 / 提交 / 轮询 / 结果 JSON / 句级时间戳 / 错误映射 / LRC+SRT 生成）；**字/词级 `words[]` 解析、`buildSplitDocument` 自动拆行与关闭拆分**；**公开直链规则（跨域 CDN 直传 / 同源私网拒绝）、`buildSubmitBody` 直链原样写入、直链路径跳过下载/压缩/上传、同主文件名 MP3 优先、直链提交失败回退 OSS 上传** |
| `asr_provider_state_test.dart` | 8 | **新增**：AsrProvider 默认/fromId/存储键、AsrAudioFormat、AsrConfig、AsrState 默认百炼 + 双 Key 独立 + baseUrl/model 分离 + 翻译预热 |
| `asr_state_test.dart` | 10 | **新增**：AsrJob/任务状态、语言标注、手动翻译 pipeline、`translateLyrics` 成功/失败/目标=源、restore 不自动翻译 |
| `asr_task_store_test.dart` | 5 | **新增**：ASR 任务持久化 round-trip、恢复、清理 |
| `asr_translation_test.dart` | 8 | **新增**：ASR 后手动翻译（译文 LRC/SRT/meta 写入、running/done/failed、无自动翻译） |
| `theme_test.dart` | 6 | **新增（淡粉主题守卫）**：默认种子色 `#F8BBD0` 且浅色 `primary`/`primaryContainer` 对比度达标、默认主题表面层次带粉色倾向、用户自选主题色不套用淡粉表面、品牌填充（浅色 `primaryContainer` / 深色 `primary`）对比度 > 7:1、FilledButton / 底部导航 / 分段胶囊使用品牌淡粉 |

### 2.2 Widget 测试（30 个文件 / 268 用例）

| 文件 | 用例数 | 覆盖页面 / 交互 |
| --- | --- | --- |
| `app_shell_test.dart` | 6 | 3 Tab（首页/资料库/**档案**）、无 AppShell 顶部搜索栏、搜索框仅首页、切 Tab 导航+迷你播放器常驻、同 Tab 回根、**首页全屏搜索隐藏底栏/迷你播放器并可由返回键恢复**、**底栏不再创建无透出 BackdropFilter** |
| `home_page_test.dart` | 10 | 首页默认「最新收录」信息流、热门 / 推荐区块与去重、关闭个性化推荐后不请求、仅字幕重建信息流、搜索卡片、masonry 卡片（无死布局切换）、`WorkMetaPills` 标签、隐藏 NSFW、进详情、错误态；**底部左右浮动胶囊位置/不随滚动及 `enableGlassEffects` / `disableAnimations` 降级** |
| `home_search_test.dart` | 21 | **重写**：搜索卡片、全屏预选框、失焦不收起、历史左滑删除、联想 token、DSL 提交、排序预设选择、筛选/高级搜索、**评分 / 年龄 / 语言 DSL 拼接提交**、联想态下方历史区；**`1.8x` 字体缩放无溢出、同名标签与声优 `type:name` ValueKey 防冲突** |
| `player_page_test.dart` | 54 | 封面模式单屏、**歌词页标题区无封面 + 作品名/文件名完整换行**、4 秒自动跟随、**更多菜单无全屏遮罩/自身毛玻璃（降级不透明）/小图标左对齐文字居中**、队列同作品不重复作品名、长按拖动排序、无「清空」、播放/字幕/A-B/标记/歌词/错误、无 overflow；**睡眠/标记暗色玻璃底部弹层、队列切层过渡**；**真实 `AppRoutes.player` 路由下滑下层保持渲染、下滑局部 `ValueNotifier` 零整页重建与 `RepaintBoundary`、进度时间行 `1.8x` 无溢出** |
| `marquee_text_test.dart` | 9 | 短文本静态不滚动、超宽文本创建循环动画（手动 pump，不 settle）、边缘渐隐 ShaderMask、**停靠时隐藏左过渡（仅右侧渐隐）+ 默认停靠时间 ≥3s**、横向位移、文本变化重测、**长文本始终被裁切在控件内（不越界）、父级宽度从 0 变为有界后仍能启动滚动** |
| `mini_player_test.dart` | 9 | 无播放隐藏、曲目 + 作品标题跑马灯（**停靠时隐藏左过渡** + `RepaintBoundary`）、播放键、播放列表键、左右滑切歌、点击进播放页、播放来源列表名优先 + 长标题不截断；**固定高度无 `IntrinsicHeight`、`positionListenable` 独立更新进度且 `1.8x` 不溢出** |
| `work_detail_page_test.dart` | 15 | **只有返回/更多行常驻浮层（随滚动背景淡入过渡，无分割线）**，封面/标题/评分/标签/操作行/文件列表在同一滚动视图；标题 16sp；**点击标签：回到首页并以该标签展示标准搜索结果页（搜索卡片出现可删除标签 token，无单独标签列表页）**；目录音频点击队列=所在目录全部直接音频；专辑/原始双模式、播放全部、收藏、长标题不 overflow、失败重试 |
| `detail_file_tree_test.dart` | 24 | **缩进式文件树**：图片行 40dp 前置预览图、文件夹开合 folder/folder_open 图标、子文件夹概览空心图标排最后、主副行字号字重颜色分级、**文件夹行复用文件行行距/对齐（图标垂直居中、目录标题字重更重 w600 > 文件 w500）、图标与名称间距 10dp / 缩进步长 30dp、子项标题与父文件夹名左对齐、目录展开/收起 180ms 高度动画**、目录播放键无外圈、**分隔线缩进取相邻两行较浅层（能盖住两行）**、**副行中点分隔统一（字幕前也有 `·`）**、**字幕扩展名不带点 `vtt`**、时长在大小前、字幕合并、图片行点击开图集；**深树相对缩进：最深可见层 ≤3 时每级 30dp，>3 时每级 = 90dp / 最深可见层（最深处绝对缩进恒 90dp），展开/收起缩进 180ms 平滑动画，含公式单测与动画中途断言**；**音频副行内联 ASR 字幕小图标（生效范围判定）与已下载状态图标（跟随文字换行、不再贴行尾）** |
| `detail_meta_search_test.dart` | 2 | **新增**：详情页社团 / 声优 pill 点击后回首页，分别以 `$circle:` / `$va:` DSL 搜索结果，搜索卡片显示可删除 token，不出现独立列表页 |
| `icon_policy_test.dart` | 2 | **新增（第十一轮设计规范守卫）**：扫描 `lib/` 禁止 `flutter_svg`/`SvgPicture`/`AppSvg`/`AppSvgIcon`/`CupertinoIcons`/自定义 `fontFamily`/`Image.asset`/`AssetImage`；`pubspec.yaml` 不得依赖 `flutter_svg`/`cupertino_icons`/`font_awesome_flutter`/`flutter_icons`，且 `uses-material-design: true` |
| `detail_album_test.dart` | 4 | **新增**：无命名列表时默认列表（编号条目、无标题/播放全部/菜单、点击播放默认列表）、有命名列表时默认列表置顶+卡片在下、默认/命名编号字号 15 灰色基线对齐、双空态保留 |
| `collection_page_test.dart` | 6 | 资料库标题、下载管理二级入口、无布局切换、收藏/播放列表/历史三 Tab 空态、新建收藏夹、专门播放列表卡片→详情→播放全部；**底部浮动切换走 `GlassContainer.pill` 并随毛玻璃开关降级、由实测高度派生留白、`1.8x` 不溢出** |
| `downloads_page_test.dart` | 3 | 空态、进行中任务与已完成作品、存储统计、暂停/取消 |
| `settings_page_test.dart` | 9 | **重做后**：紧凑分组（账号与服务器 / 外观 / 播放 / 歌词 / 翻译 / 下载 / ASR / 存储 / 关于）、主题模式/详情页标题与**毛玻璃效果开关（同步 `AppEffects.glassEnabled`）**、存储与关于（**含「欢迎引导」重开并返回**）、下载并发数；**删除分区灰字说明、行尾状态值、360dp 窄屏无 overflow** |
| `work_card_test.dart` | 8 | **新增**：卡片无阴影/淡描边 1px/圆角 12、封面无编号/日期徽章、**编号与日期同一行（编号左对齐、日期右对齐）**、标题 13sp、**社团灰字带组/社团小图标（非 pill）**、无评分/销量、日期缺失隐藏；**编号 + 日期元信息硬约束（2.5× / 3.0× 系统字号、120dp 窄卡片下不重叠 / 不截断 / 缩放封顶 1.2×）**；**暗色模式标签提亮 + 细描边、底色亮度高于卡片** |
| `work_grid_test.dart` | 2 | **本轮新增**：宽屏（1200dp）窄父容器（400dp）下 `WorkGrid` 与 `WorkSliverGrid` 均按父约束宽度而非屏幕宽度排成 2 列 |
| `cloud_sync_status_icon_test.dart` | 2 | **新增**：未登录/同步成功不显示图标；已登录同步失败显示 `cloud_off` 离线图标（error 色），点击触发重试且失败后图标保留 |
| `profile_page_test.dart` | 8 | **重做后**：紧凑账号卡（未登录/已登录 + 退出确认）、一行统计 4 项、我的内容（下载 / ASR 任务 / 本地内容 / 导出 / 导入）、数据（存储 / 清理缓存确认）、详细设置二级入口、**360×640 与 `1.8x` 无 overflow 且副标题不用 `FittedBox`** |
| `asr_sheet_test.dart` | 8 | **新增**：ASR 弹窗已配置/未配置/进行中/失败重试/关闭/生成入口三态 |
| `asr_settings_section_test.dart` | 7 | **新增**：百炼模型/语言 chips/自动保存、模型选择弹层、OpenAI 兼容旧设置、**已删除敏感词开关（旧存储键忽略、内部固定关闭）** |
| `asr_tasks_page_test.dart` | 7 | **新增**：空态、进行中任务卡（进度/取消）、终态卡（句数/错误/打开作品/删除记录）、**歌词语言与译文状态行**、清除历史 |
| `asr_subtitle_library_test.dart` | 5 | **新增**：字幕文件页列表/来源/句数/生效范围、导出菜单三格式、生效范围空列表提示与重试、资料库右上角入口、编辑页改文本保存并标记已编辑 |
| `player_sheets_test.dart` | 8 | **新增**：睡眠模式暗色玻璃弹层（分钟数框 + 20 分粗调 / 5 分微调步进按钮联动 / 播完当前 / 关闭睡眠 / 淡出 / 状态）、播放标记列表弹层（空态/列表/导出/清除/重命名/长按菜单，最大 72% 高度不占满页面）、**`AppEffects.glassEnabled = false` 降级移除 `BackdropFilter` 并保留暗色兜底遮罩** |
| `script_document_sheet_test.dart` | 4 | **新增**：文档查看器无「台本 / 文本文档 · 编码」副信息行、Scrollbar 正文、翻译切换、错误重试、编码菜单 |
| `server_setup_page_test.dart` | 4 | 首次启动欢迎页、服务器预设与登录表单、自定义服务器 + 测试连接 + 匿名保存、空用户名校验 |
| `welcome_page_test.dart` | 8 | **本轮新增**：五步引导流转与系统返回逐级回退、登录页主框优先/无冗余免登录说明/服务器位于下方、账号登录自动推进与失败提示、ASMR One 游客登录与自定义服务器隐藏/保存、四页独立设置配置生效（含普通文本 API Key、Index 命名与 `2B`/`9B`/`35B-A3B`）、「进入 Kikoe」冷启动入口切换、跳过不被空自定义地址阻塞、`320×640 + 1.8×` 五步无溢出 |
| `image_gallery_translation_test.dart` | 1 | **新增**：图集翻译面板与图片预览**并列同时存在**（非弹窗 / 非底栏弹层），收起面板后 PageView 仍在；图片字节下载走 fake adapter，不联网 |
| `back_navigation_test.dart` | 10 | **本轮新增（返回键层级守卫）**：配置守卫（Manifest `enableOnBackInvokedCallback="false"`、Android 过渡为 `ZoomPageTransitionsBuilder` 且不含预测式构建器）；系统返回只作用于最上层页面（播放页 / 图片预览压在详情页上时只关覆盖层）；播放页队列内部视图先收起；顶栏返回关闭播放页；预测式返回手势事件兜底；AppShell 内部页面逐级返回、非首页标签回首页、首页根页面请求退出应用 |
| `library_review_lists_test.dart` | 6 | **新增**：收藏 Tab 范围 chips、未登录登录提示、登录后「想听」按 `filter=marked` 请求、列表项评分 / 进度 / 评价文字、切换排序触发 `order` 变化、条目编辑打开评价面板 |
| `work_review_sheet_test.dart` | 4 | **新增**：评价面板回填与整体保存（评分 / 进度 / 评论，`replaceAll=true`）、再次点击当前星级取消评分、删除评价二次确认并调用 DELETE、未登录时详情评价按钮提示先登录 |

测试基础设施位于 `test/helpers/`：

- `FakeKikoeruApi`：不联网 API 假实现（分页/错误/延迟、tags/circles/vas raw、fetchRecommendations、/review 三方法、调用记录）；
- `FakePlaybackController`：内存播放控制器（队列/进度/歌词/歌词来源/标记/定时/AB/错误注入），实现 `availableLyricSources/selectLyricSource/hasLyric` 等接口；
- `FakeDownloadsState`、`FakeSearchState`（可注入历史）、`FakeTagCatalog`、`FakeMarkerStore`：确定性状态；
- `TestHarness`：按 `lib/app.dart` 相同 Provider 结构注入依赖（含 `TagCatalog`、`MarkerStore`），加载真实系统字体渲染；
- `Fixtures`：读取 `docs/probe_*.json` / `probe_*.vtt` 真实接口样例；
- `drainImageCacheTimers()` / `settleRealAsync` / `flushTimers`：处理 cache manager 10s 定时器、真实异步与 300ms 合并写盘。

## 3. 执行记录

```text
$ dart format --output=none --set-exit-if-changed lib test
Formatted 240 files (0 changed)

$ flutter analyze --no-fatal-infos --no-pub
0 error / 0 warning (Flutter 3.50.1)

$ flutter test --no-pub
All tests passed!   (928 / 928)

$ KIKOE_TEST_SKIP_FONTS=1 flutter test --no-pub   # 模拟 CI（无系统 CJK 字体）
All tests passed!   (928 / 928)
```

| 统计项 | 数值 |
| --- | --- |
| 测试文件 | 72（单元 / 服务 / 翻译 / 主题 / widget 全量测试文件） |
| 用例总数 | **928**（单元测试 660；widget 测试 268） |
| 通过率 | **100%**（默认字体与 `KIKOE_TEST_SKIP_FONTS=1` 均 928 / 928，0 失败 / 0 跳过） |

> 说明：`test/helpers/` 为测试基础设施，不含用例；2026-12-01 UI 布局、性能与一致性专项优化新增 `test/widget/work_grid_test.dart`（2 用例）并扩充 9 份既有 widget 测试（共 +13 用例，总计 928）。

## 4. 构建与运行验证

| 项目 | 命令 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze --no-fatal-infos` | ✅ 0 error / 0 warning |
| 测试 | `flutter test` | ✅ 928 / 928（系统字体与 `KIKOE_TEST_SKIP_FONTS=1` 两种模式） |
| Android Release APK（工具链升级验证） | `flutter build apk --release`（Flutter 3.50.1 / Gradle 9.5.0 / AGP 9.3.1 / KGP 2.4.20） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**70,837,167 bytes / 67.6 MB**，**2026-11-25** 构建，Gradle 182.8s，SHA256 `0A82576BA6E3383F5CFD44981FB2716A9173D417C874A35257EDE2E47EC131D6`）；R8/shrink 开启；本机无 `android/key.properties`，为 debug 签名（仅本地验证） |
| Android Release APK（第二十三轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，**2026-11-04 20:26:42** 构建，Gradle 127.1s，SHA256 `E3ED90FE203807A5483DA0D50264CD0F05DE4020589750D22C998D8B0AD417DA`）；归档 `dist/kikoe-0.1.0-alpha.10+10.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第二十二轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，**2026-11-04 20:18:39** 构建，Gradle 116.2s，SHA256 `9B805DA0C49774E074172B29CCDE206784E989AF56AB9B696C71D963AE761CB7`）；归档 `dist/kikoe-0.1.0-alpha.9+9.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第二十一轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，**2026-11-04 20:10:10** 构建，Gradle 274.6s，SHA256 `EDA6166187CAD26DD6DA09C6857614DA1040597C5BE1571A040B46FB671A634E`）；归档 `dist/kikoe-0.1.0-alpha.8+8.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第二十轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，**2026-11-04 19:54:07** 构建，Gradle 186.0s，SHA256 `B145A5E758ADD3BB35B31531B0769B05774253975B64F36501097D8505689CAE`）；归档 `dist/kikoe-0.1.0-alpha.7+7.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第十九轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，**2026-11-04 19:43:41** 构建，Gradle 200.3s，SHA256 `7532EA6F0CC2E1030E895F8CDA7177D650329F4123376FE53D3F9BF665BDA60C`）；归档 `dist/kikoe-0.1.0-alpha.6+6.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第十八轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,374,894 bytes / 64.25 MB**，**2026-11-04 19:28:26** 构建，Gradle 224.6s，SHA256 `224C72BE270D77592F53060562FA7E6F6141EE8E49FE2960246324677C3B2AFF`）；归档 `dist/kikoe-0.1.0-alpha.5+5.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证）。注：`connectivity_plus 7.x` 依赖 androidx.core 1.18（要求 AGP ≥ 8.9.1），已固定 6.1.4 以匹配当前 AGP 8.7.3 |
| Android Release APK（第十七轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,304,102 bytes / 64.19 MB**，**2026-11-04 19:09:06** 构建，Gradle 202.2s，SHA256 `FC0A9B0DC0B51B7B029961FE187C743E4EA09159CC3D880B0ADBA7B38F2552A5`）；归档 `dist/kikoe-0.1.0-alpha.4+4.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第十六轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,303,966 bytes / 64.19 MB**，**2026-11-04 18:51:40** 构建，Gradle 183.9s，SHA256 `8764EEC4248D5FCFFD0ED7DB56ACFD74976AF12A729CCC8799C179A468684A19`）；归档 `dist/kikoe-0.1.0-alpha.3+3.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第十五轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,254,810 bytes / 64.14 MB**，**2026-11-04 18:29:27** 构建，Gradle `assembleRelease` 194.1s，SHA256 `91CCF8207A8B3785A8C65D8D822688F295BCB89DAEA7D6C53BC59BE406B9925D`）；已归档 `dist/kikoe-0.1.0-alpha.2+2.apk`；R8/shrink 开启；本机无 `android/key.properties`，仍为 debug 签名（仅本地验证） |
| Android Release APK（第十四轮） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,172,890 bytes / 64.06 MB**，**2026-11-04 17:59:33** 构建，SHA256 `A09C3CCB4B8F1917C80AB22872FDA23B9A0553A3DBB2BE7460B0A50D0A943858`）；已归档本地 `dist/kikoe-0.1.0-alpha.1+1.apk`（dist 被 `.gitignore` 排除）；**首次启用 R8 + resource shrink**，ProGuard 规则见 `android/app/proguard-rules.pro`（补充 Play Core `-dontwarn`）；因本机无 `android/key.properties`，产物仍为 debug 签名，**仅本地验证**，对外发布需按 `docs/PROJECT_MANAGEMENT.md` 配置正式签名 |
| Android 真机运行 | Android 模拟器（1080×2400）+ ASMR One 真实网络 | ✅ **第九轮 ASR release 验收通过**：ASR 弹窗「百炼文件转写已配置 / Qwen-Audio-ASR 3.1 · 语言：日语」+「ASR 歌词已生成 · 共 54 句」+「歌词语言：日语」+「已生成简体中文译文歌词（可在播放页 选择字幕 切换）」+ 复制 SRT / 重新翻译 / 重新生成；播放页 选择字幕 =「ASR 歌词（日语）」「ASR 译文（简体中文）」「关闭歌词」，切换后分别单语言日语/中文显示、无混排、无文字阴影；档案 → ASR 任务页显示「歌词语言：日语」「已生成中文译文歌词」；设置 → ASR：模型选择弹层 4 个模型（Qwen-Audio-ASR 3.1 / 3.0 / Fun-ASR / Paraformer v2）、语言 chips 日语/中文/英语/韩语/自动（默认日语）、敏感词开关、自动保存，**无双语字幕开关**；档案页入口「进行中 0 个 · 已完成 1 个」。真实 API 生成/翻译链路由 Lead 用 debug 包端到端验证（8:36 日语 → 54 句时间戳 + 手动翻译），QA release 复用同机数据验证 UI/切换；模拟器安全存储保留已配置 Key，故 release 包未出现“未配置”禁用态 |
| Android 真机运行（第十轮） | 模拟器 emulator-5554（1080×2400）+ debug 包（User 级 `DEEPSEEK_API_KEY` / `DASHSCOPE_API_KEY` 注入，仅本地验收） | ✅ **第十轮 release/debug E2E 通过**：① 首页搜索：聚焦预选面板与搜索框无缝衔接（同色填角、无圆角缝隙）、面板行紧凑+分割线、点历史成功提交且不因失焦消失、点面板外不收起、历史行左滑删除（右侧无 X）、面板/搜索结果时左侧图标变 X 且点击清空回首页、面板与键盘/底部迷你播放器无遮挡；② 详情固定头部：标签位于封面标题与播放全部之间，上滑后评分/标签/播放全部平滑折叠仅留返回行+封面标题，回顶展开，标题字号明显减小；③ 原始目录树：圆滑引导线、Material 文件夹图标展开/收起、副行图标+数量概览、WAV 目录行尾播放按钮（播放直接音频）、音频+字幕合并（`.vtt` 后缀、无独立字幕行）、目录内文件→图片卡片→子目录顺序、图片卡片完整比例居中不裁剪、深层目录缩进封顶、底部无「作品图片」横条；④ 专辑模式：无命名列表作品切专辑显示默认编号列表（无标题行）、有命名列表时默认列表置顶+命名卡片在下、编号更大灰色基线对齐；⑤ 冒烟：档案/设置/播放页/歌词全屏正常。截图见 §5 |
| Android 真机运行（第十一轮） | 模拟器 emulator-5554（1080×2400）+ debug 包（User 级 Key 注入，仅本地验收） | ✅ **第十一轮 Material Icons 统一验收通过**：`lib/` 无 flutter_svg/SvgPicture/AppSvg/自定义图标字体/Image.asset 图标残留，pubspec/lock 无 flutter_svg/cupertino_icons；详情原始模式模式切换 `account_tree_rounded`/`queue_music_rounded`、文件夹 `folder_rounded`（收起）/`folder_open_rounded`（展开）、音频 `music_note_rounded`、字幕 `subtitles_rounded`、图片 `image_rounded`、文本 `description_rounded`、目录行尾 `play_circle_outline_rounded`、译文 `translate_rounded` 全部为 Material Icons 且无 tofu/缺字/溢出；首页卡片评分行 = Material `star_rounded` + 数字 + 销量（无 ★ 文本）、资料库空态心形为 Material 图标；专辑模式编号行/图片卡片/目录概览正常；冒烟：首页搜索面板、播放页/歌词、档案、设置均正常，无图标替换导致的布局溢出。云端评分星标因未登录/无云端数据显示，跳过（代码已用 Material 图标）。截图见 §5 |
| Android 真机运行（第十二轮） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 注入，仅本地验收） | ✅ **第十二轮搜索展开样式按草图验收通过**（离屏像素测量）：搜索框 **完整胶囊**（底部圆角恢复，`BorderRadius` 全圆）；预选面板左右各收窄 **37 px = 14.1 dp**（搜索框 x 32–1047 / 面板 x 69–1010；面板宽 942 px，搜索框宽 1016 px）；面板顶边与胶囊底边**贴合无缝隙**（x=540 列自胶囊到面板同色连续，搜索框底 y≈197、面板顶 y≈198）；上圆角 **10 dp**（≈26 px）/ 下圆角 **24 dp**（≈63 px）（`BorderRadius.vertical(top:10,bottom:24)`，放大截图 q12_crop_join_left/right、q12_crop_bottom 确认）；**取色一致**：搜索框与面板均为 **RGB(245,228,229)**（surfaceContainerHigh），与上一轮 q10/q11 截图同点取色完全相同，非白色卡片；交互回归通过：历史行点击→结果态、历史左滑删除（无右侧 X）、面板外点击不收起、左侧 X 清空并回首页、输入 `ASMR` 后联想面板（键盘态）+ 键盘弹出无遮挡、筛选/高级搜索面板正常打开、提交结果正常；冒烟：详情页/播放页/档案/设置正常（q12_11~14），无布局溢出。截图见 §5 |
| Android 真机运行（第十三轮） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug/release 包（User 级 Key 注入，仅本地验收） | ✅ **第十三轮首页搜索重做 + 全屏预选框验收通过**：① 搜索卡片改为 **16dp 圆角白色高对比卡片**（细描边 + 轻阴影，替代原胶囊；筛选按钮常驻，提交按钮为 34–38dp 主色圆形、无查询时置灰）；② 聚焦后**全屏预选模式**生效：**底部导航与迷你播放器隐藏**，历史/联想列表从搜索卡片下方铺满整屏（左右到边、底部到屏幕底部，无浮层圆角/最大高度），面板顶部与卡片留 8dp 且带细分隔线；③ **系统返回键**关闭全屏预选并恢复底栏/迷你播放器（HomePage + AppShell 双层处理），左侧 X 清空并回首页；④ 已选标签从输入行移到**卡片底部独立标签行**（横向滚动、点胶囊删除），输入行保持单行、卡片高度约 95dp，不再出现旧版多行大胶囊；⑤ 历史行点击→结果态、历史左滑删除（无右侧 X）、筛选/高级搜索面板、空历史全屏空态、结果页与 token 并行显示均正常；⑥ 冒烟：信息流/详情/播放页/档案/设置正常，无布局溢出。截图见 §5 |
| Android Release APK（第十四轮 UI 打磨） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，debug 签名；**2026-11-04 22:27:56** 构建，Gradle **160.4s**，SHA256 `6DB6A563F7B9A9CA2FF966F0D4FE832C56ED1148B6B8D0065167035BAAAA7FAE`）；已复制本地 `dist/kikoe-1.0.0-release.apk`（dist 被 `.gitignore` 排除）；解包 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key 或其前缀**；APK 时间晚于最新 lib（21:40 `player_page.dart`） |
| Android 真机运行（第十四轮 UI 打磨） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 仅本地注入） | ✅ **第十四轮 UI 打磨验收通过**（离屏像素/dump 测量）：① 详情头部顺序（dump y）：封面/标题 **189–433** → 播放全部 **465–596** → 评分·销量 **622–732** → 标签 **761–864**（信息/标签在播放全部下方）；上滑文件列表后上述 y 坐标完全不变、头部高度不变（不折叠，播放全部/标签仍可点）；封面圆角 **6dp**、**无阴影**（放大截图确认）、标题 **14sp/w600**、封面标题 padding 收紧（顶部 12→0、封面与标题间距 14→10）；② 点击「播放全部」250ms 与 1.2s 截图/dump 均无「开始播放/随机播放/继续播放」SnackBar，迷你播放器正常出现；③ **播放页→作品详情回归通过**：player-work-detail 后播放页关闭、详情在 AppShell 内打开，dump 同时存在底部 3 Tab（y=2164–2337）与迷你播放器（y=1996–2164，51% Tr1），返回键回到信息流且迷你播放器保留；④ 首页卡片轻阴影（blur 12 / offset (0,4) / 浅色 alpha .10、深色 .35）可见；卡片左右边距 32px/31px ≈ **12.2dp/11.8dp**（grid `EdgeInsets.fromLTRB(12,12,12,12)`），上下 padding 同 12dp、骨架屏同步；⑤ 「全年龄」pill 为 surfaceContainerHighest 填充（无描边，放大截图），与普通标签一致；⑥ 中文字幕作品封面仅 RJ+日期徽章，**无「字幕」徽章**（卡片/详情/列表/下载全局移除）；⑦ 底栏标签 theme `fontSize: 10`，实测文字墨迹行高 **2288–2313 = 26px ≈ 10sp×2.625**；⑧ 冒烟：详情树/专辑、播放页/歌词、档案、设置正常；全屏搜索空态正常（本模拟器 IME 文本注入受限，联想/提交由 `home_search_test` 覆盖）。截图见 §5 |
| Android Release APK（第十五轮 联想词本地化） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,391,278 bytes / 64.27 MB**，debug 签名；**2026-11-05 12:21:11** 构建，Gradle **135.4s**，SHA256 `BE5DD1605C94B2A3D37C762F89DC04AFDC1136FFC88ED47293979D6A121CA1B5`）；已复制本地 `dist/kikoe-1.0.0-release.apk`（dist 被 `.gitignore` 排除）；解包 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key 或其前缀**；APK 时间晚于最新 lib（12:10 搜索本地化改动） |
| Android 真机运行（第十五轮 联想词本地化） | 模拟器 emulator-5554（1080×2400）+ debug 包（User 级 Key 注入，仅本地验收）+ ASMR One 真实网络 | ✅ **联想词展示用户语言验收通过**：① 搜索框输入 `ABO` 后联想列表首项为中文 **ABO世界观**（`i18n.zh-cn`），不是日语原文 オメガバース（`q15_01_abo_panel.png` + uiautomator dump 双重确认）；② 修复根因：ASMR One `/api/tags/` 的 `i18n` 键顺序为 `en-us → ja-jp → zh-cn`，旧逻辑按出现顺序取第一个非空名称导致优先日语；现按 `zh-cn > zh-tw > en-us > ja-jp` 选展示名，无中文时回退英文、最后回退原名；③ 联想目录缓存文档新增 `v: 2`，旧缓存（含日语 displayName）读取时自动失效重拉，避免升级后仍显示日语；④ 历史行与结果头部同样经联想目录本地化，点击历史 DSL 转出的 token 显示中文（`home_search_test` 断言）；日语原名仍可作为搜索关键词命中（`tag_catalog_test` 覆盖）；⑤ 社团/声优名称为专有名词，ASMR One 接口 `i18n` 为空，保持原文；⑥ 回归：搜索提交/结果、历史左滑删除、筛选/高级搜索、信息流/详情/播放页正常。截图见 §5 |
| Android Release APK（第十六轮 启动图标） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,356,990 bytes / 64.24 MB**，debug 签名；**2026-11-05 13:12:05** 构建，Gradle **57.1s**，SHA256 `3AB92BD6A87F86A676F398DB5D0F59D7C4F465ECB0C25AEB49E61129AA83CB43`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key 或其前缀**；aapt2 校验 release 资源名混淆后仍保留 `color/ic_launcher_background` / `drawable/ic_launcher_foreground` / `drawable/ic_launcher_monochrome` / `mipmap/ic_launcher`；体积较上轮减少 **34,288 bytes**（移除自适应图标位图前景） |
| Android 真机运行（第十六轮 启动图标） | 模拟器 emulator-5554（1080×2400）+ debug 包（User 级 Key 注入，仅本地验收） | ✅ **Material You 启动图标验收通过**：① 图形：Google **Material Symbols Outlined「earbuds」**（FILL 0 / wght 400 / GRAD 0 / opsz 24；原始 SVG 存 `tool/icon_source/earbuds_material_symbols_outlined.svg`），顺时针旋转 **45°**（矩阵正向旋转，屏幕坐标即顺时针），白色图形置于 Material 3 `primary` **#8E4957** 扁平纯色背景，无渐变/阴影；② Android 自适应图标：`mipmap-anydpi-v26/ic_launcher.xml` = `background=@color/ic_launcher_background`（#FF8E4957）+ `foreground=@drawable/ic_launcher_foreground`（108dp 矢量，48dp 视觉尺寸位于 66dp 安全区）+ `monochrome=@drawable/ic_launcher_monochrome`（Android 13+ 主题图标）；旧渐变 background drawable 与 `mipmap-*/ic_launcher_foreground.png` 已删除；③ aapt2 dump xmltree：adaptive-icon 三层引用正确、`color/ic_launcher_background = #ff8e4957`；④ 真机：应用抽屉图标为 **#8E4957 + 白色旋转 earbuds**（`q16_24_drawer_themed.png`、`q16_17_drawer3.png`）；Pixel Launcher 对「预测的应用」dock 图标会加取色底板（accessibility 标注「预测的应用：Kikoe」），属启动器行为，非应用图标问题；⑤ 生成器 `tool/generate_icons.py` 一次生成 Android 自适应/旧版、iOS 全尺寸、Windows ICO、1024 主图；`test/launcher_icon_test.dart` 守卫尺寸/三层/纯色/无渐变；⑥ 回归：应用启动、首页、详情、播放、设置正常。截图见 §5 |
| Android Release APK（第十七轮 默认淡粉主题） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,357,334 bytes / 64.24 MB**，debug 签名；**2026-11-05 21:50:07** 构建，Gradle **148.4s**，SHA256 `124187D14B771436E6EC1E8848DBFAE4CC8537FE5901A03BF7B49293E480578A`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key 或其前缀**；aapt2 校验：`color/ic_launcher_background = #ff8a4a64`、`color/brand_splash = #fff8bbd0`、`brand_splash_dark = #ff191114`、adaptive-icon 三层引用完整；体积较上轮 +344 bytes |
| Android 真机运行（第十七轮 默认淡粉主题） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 注入，仅本地验收） | ✅ **默认淡粉主题验收通过**：① 配色：默认主题种子色 `#F8BBD0`（设置 → 外观 → 主题色第一项为淡粉圆点，选中勾按底色明暗自适应：淡粉上为深色勾）；浅色模式表面层次改为粉色系（surface `#FFF6F9` / 卡片 `#FFEDF4` / 标签 `#F0D5E1`），深色模式为梅子粉暗面（surface `#191114` / 卡片 `#3F3238`）；② 品牌块统一淡粉：详情「播放全部」= `primaryContainer` `#FFD9E4` + `onPrimaryContainer` 深色文字，首页选中胶囊「最新」同为淡粉填充 + 深色文字，底部导航选中指示器淡粉（深色模式为浅粉 `primary #FFB0CD` + 深色图标），设置页主题模式/音质分段按钮、搜索提交按钮同为淡粉；③ 深色模式：主色即浅粉 tone 80，FilledButton / Switch / 导航指示器均为浅粉填充 + 深色 on 色；④ 用户自选主题色（蓝色）时表面恢复 MD3 原生非粉色层次、品牌块取该色 `primaryContainer`，淡粉仅作用于默认主题（`theme_test` 断言）；⑤ 对比度：浅色 `primary` 对 surface **6.2:1**、`onPrimaryContainer` 对 `primaryContainer` **13.3:1**、淡粉填充块前景 **> 7:1**（`theme_test` 守卫）；⑥ 启动图标背景同步新 `primary #8A4A64`、Android 12+ 启动画面底色淡粉 `#F8BBD0`（release 资源 aapt2 校验）；⑦ 冒烟：首页 / 详情 / 播放页（沉浸式）/ 资料库 / 档案 / 设置 / 全屏搜索 浅色 + 深色均正常，无布局溢出；放大截图确认选中胶囊内部文字为深色（对比度正常）。截图见 §5 |
| Android Release APK（第十八轮 同步修复与改造） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,357,130 bytes / 64.24 MB**，debug 签名；**2026-11-17 17:39:23** 构建，Gradle **125.8s**，SHA256 `7BE122AB92F9DB659C28665E6BF59AD2C64100FC7A213CEBCFFDBD64B3D5C128`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 3 个 ABI 的 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key 或其前缀**；aapt2 校验保留 `color/ic_launcher_background` / `color/brand_splash(_dark)` 与 adaptive-icon 三层；体积较上轮 -204 bytes |
| Android 真机运行（第十八轮 同步修复 + 首页/详情/播放/设置改造） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 注入，仅本地验收）+ ASMR One 真实网络 | ✅ **第十八轮验收通过**：① **收藏同步失败根因修复**：Android 14+ SQLite 对 `PRAGMA journal_mode = WAL` 经 `execSQL` 抛 `Queries can be performed...`，导致数据库整体打不开、所有落库失败（收藏同步/资料库下拉刷新因此恒失败）；改为 `execute` 失败时 `rawQuery` 兜底且 PRAGMA 失败不阻塞打开。真机 logcat `[db] opened ... (v1)`、收藏后强杀重启仍存在（DB 校验 `favorites` 行）、收藏内容持久化正常；② **同步 UX**：去掉档案页「立即同步」与资料库同步按钮，登录后自动同步（启动/回前台/下拉刷新 + 5 分钟冷却），只拉 `filter=marked`（不再把收听进度当收藏）；失败不弹 SnackBar，仅在档案页/资料库右上角显示 `cloud_off` 离线图标（widget 测试覆盖点击重试）；③ **首页/卡片**：只剩「最新」单列流（无热门/推荐）；卡片无阴影、1px 淡描边、圆角 12、标题 13sp；**编号与日期同一行（编号左对齐、日期右对齐）**、标题、**社团灰字前带组/社团小图标**、标签 pill；无评分/销量；④ **详情页**：操作行移至标签下方、整页单滚动（无固定头部，上滑头部整体离开）、标题 17sp、文件树无引导线/无前置大图标（**副行保留 12px 小图标**）、图片普通行、点击根目录/子目录音频均按所在目录全部直接音频入队（widget 测试覆盖）；⑤ **播放页**：封面页顶栏无标题、歌词页顶部两行标题（作品名在上/文件名在下）随歌词层移动、歌词无恢复按钮且 4 秒无操作自动跟随、有/无歌词封面同宽、更多菜单无全屏模糊；迷你播放器第一行单行跑马灯（左右渐隐）；队列页同作品不重复作品名、**长按拖动排序**实测（Track01 拖到队尾，播放曲目不变）且**无「清空」按钮**；⑥ **设置页**：字号/间距收紧、长文案换行、**卡片内不再逐行画分割线、行内容上下对称垂直居中**；翻译渠道改名 LLM、可自由设置 Endpoint（默认 DeepSeek Chat Completions）、思考等级改为文本框默认 none；删除 ASR 百炼敏感词开关（内部固定关闭）；⑦ 随机/更好随机排序在首页筛选、分类页、高级搜索可选（随机时隐藏升降序）；⑧ 冒烟：首页/详情/播放/歌词/资料库/档案/设置 浅色下正常，无布局溢出。截图见 §5 |
| Android Release APK（第十九轮 详情/播放/资料库/搜索打磨） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,520,978 bytes / 64.39 MB**，debug 签名；**2026-11-17 18:23:11** 构建，Gradle **184.0s**，SHA256 `EACDF6DFCEDAFACC6DCCA6475728B0AFCB80A55DAB74CAD64772C3001F2673E2`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 3 个 ABI 的 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key**；体积较上轮 +163,848 bytes（新增图片预览/固定区/浮动切换等） |
| Android 真机运行（第十九轮 详情/播放/资料库/搜索打磨） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 注入，仅本地验收）+ ASMR One 真实网络 | ✅ **第十九轮验收通过**：① **详情页**：返回/更多 + 封面 + 标题固定常驻（滚动文件列表时位置不变），评分/标签/操作行/文件列表在下方独立滚动；图片文件行首 40dp 预览缩略图并可点击开图集；文件夹行改为 folder/folder_open 图标（无箭头）；文件夹副行概览顺序为音频→字幕→视频→图片→文本→空心文件夹（最后）；主文件名行与副行层次区分；目录行播放键无外圈；行距收紧；音频副行时长在大小前；点击标签跳转对应搜索页；② **播放页**：歌词页第二行文件名 16-17sp/w600 完整换行；队列页无「长按拖动排序」提示；③ **资料库**：三 Tab 切换改为底部浮动常驻毛玻璃胶囊（AppBar 无切换、内容底部留白）；④ **搜索页**：联想态下同时展示「搜索历史」；⑤ 冒烟正常，无溢出。截图见 §5 |
| Android Release APK（第二十轮 细节打磨） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,373,522 bytes / 64.25 MB**，debug 签名；**2026-11-17 22:08:13** 构建，Gradle **213.5s**，SHA256 `FB2959951DCBA71904332F0A52E596265EDE24551AC3FFAB28B3DDB85BE4B1E8`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 3 个 ABI 的 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key**；aapt2 校验保留 `color/ic_launcher_background` / `color/brand_splash(_dark)` |
| Android 真机运行（第二十轮 细节打磨） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 注入，仅本地验收）+ ASMR One 真实网络 | ✅ **第二十轮验收通过**：① **详情页**：首屏只有返回/三点行，封面+16sp 标题与评分/标签/操作行/文件列表同属滚动内容；上滑后返回行仍在原位，背景由透明淡入 surface（过渡，无分割线），封面/标题随内容滚出；② **标签跳搜索**：点击「亲热/甜蜜」标签后详情关闭、切回首页，出现标准搜索结果页（搜索卡片含可删除标签 token「亲热/甜蜜 ×」、结果头部「共 15416 个结果」），不再是单独的标签列表页；③ **文件树**：文件夹行与文件行行距/对齐一致、前置文件夹图标垂直居中、文件夹文字字重更轻；副行显示「05:57 · 98.6 MB · [字幕图标] vtt」（字幕前有 `·`、扩展名不带点）；分隔线按相邻较浅层缩进；④ **歌词页**：标题区左侧封面缩略图，第一行作品名完整换行（长名两行、无跑马灯），第二行文件名 16-17sp 完整换行；⑤ **跑马灯**：停靠时左侧不再渐隐、停顿延长到 3s（widget/单元测试覆盖）；⑥ **资料库**：底部浮动切换无阴影（保留毛玻璃/描边）；⑦ 冒烟：首页/详情/播放/歌词/队列/资料库/档案/设置正常，无溢出。截图见 §5 |
| Android Release APK（第二十一轮 细节修复） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,373,470 bytes / 64.25 MB**，debug 签名；**2026-11-17 22:50:52** 构建，Gradle **96.3s**，SHA256 `26F839CC1A35A75768FF315BF88EE5B136B9A1CE7F0B93589483AE15DB8A7AC9`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 3 个 ABI 的 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key** |
| Android 真机运行（第二十一轮 细节修复） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ debug 包（User 级 Key 注入，仅本地验收）+ ASMR One 真实网络 | ✅ **第二十一轮验收通过**：① **歌词页**：标题区无封面缩略图，作品名（多行完整换行、不跑马灯）与文件名（16-17sp 换行）正常；② **详情页**：WAV 目录副信息行「子文件夹数量」图标为实心（♪5 🎬5 ■1），仍排最后；③ **迷你播放器**：第一行/第二行跑马灯正常，文字裁切在控件内、不再越界（长标题下与右侧播放/队列按钮不重叠）；④ **资料库**：底部浮动切换改为**始终模糊的半透明玻璃胶囊**（不再走 `GlassContainer` 的降级实心背景），列表/网格底部留白小于胶囊高度——滚动到底时最后一行会部分位于胶囊之后，可透过玻璃看到模糊内容，形成真正的「浮在内容上」效果，且无阴影；⑤ 冒烟：首页/详情/播放/歌词/队列/资料库/档案/设置正常，无溢出。截图见 §5 |
| Android Release APK（第二十二轮 Bilibili 翻译 + 图片翻译） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,635,834 bytes / 64.50 MB**，debug 签名；**2026-11-18 12:36:47** 构建，Gradle **113.4s**，SHA256 `5748C4980ADB2751E8D413416AA32A6038E1F27ABFCF69A2F81C7AF9B816647C`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 3 个 ABI 的 `libapp.so` 校验**不含 DEEPSEEK/DASHSCOPE Key**（`sk-...` 仅为设置页 API Key 输入框占位提示）；体积较上轮 +262,364 bytes（新增 Bilibili 客户端 / 图片压缩 / 并列面板） |
| Android 真机运行（第二十二轮 Bilibili 翻译 + 图片翻译） | 模拟器 emulator-5554（1080×2400，411dp，density 420/dpr 2.625）+ release 包 + ASMR One 真实网络 + 哔哩哔哩 Index-Translate 真实免费接口 | ✅ **第二十二轮验收通过**：① **设置 → 翻译**：场景渠道下拉为「LLM / Bing / B站」，新增「图片翻译」场景（固定 B站 视觉渠道）；「哔哩哔哩免费通道」说明为「B站 Index-Translate · 无需 Key · 支持文本与图片翻译」，模型尺寸 chips = **2B 轻量 / 9B 均衡（默认）/ 35B-A3B 旗舰**；「测试连接」同时返回三行：`LLM 未配置 API Key`、`Bing 免费通道正常 · 1119 ms`、`哔哩哔哩免费通道正常 · 127 ms`；② **文本翻译**：作品标题场景切到 B站 后，首页/详情标题被翻译为中文（如「魔性继女的反向NTR造人性爱…」「由你的小弟弟决定预算的学生会」）；③ **图片翻译（并列不弹窗）**：RJ01699648「02 【愛里】.png」（1750×1313 / 2.28 MB，第三方 CDN）→ 图集右上角翻译按钮 → 图片下方出现内嵌译文面板，图片仍可缩放/翻页；9B 结果出现重复行，切 **35B-A3B** chips 后立即重译出逐行译文（CHARACTER / cv. 日向葵ゆか様 / 黑崎爱里 / 年龄 15 岁 职业 继女JK / …）；④ **翻页联动**：面板开启时左滑到 3/8「03 ストーリー.png」自动重建面板并翻译（❤️ 故事 / STORY / 逆NTR×财产榨取 / …），图片与译文同时可见；⑤ **收起同步**：收起面板后回到 3/8 全屏图（页码与图片一致；修复了收起后错位到相邻页的问题）；⑥ **无文字图片**：8/8 纯插画翻译结果为「图片中没有检测到可翻译的文字」，复制禁用；⑦ 冒烟：首页/详情/播放/资料库/档案/设置正常，无 overflow。截图见 §5 |
| Android Release APK（资料库 / 收藏与歌单整理） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**67,891,450 bytes / 64.74 MB**，debug 签名；**2026-11-18 20:39:59** 构建，Gradle **151.2s**，SHA256 `DF328E4A0CE8BDE8F80121C94D73D98E111A837A4C5F884795C40A21B7E2E9D4`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；解包 3 个 ABI 的 `libapp.so` 校验**无真实 API Key**（`sk-` 仅设置页占位提示、`api.deepseek.com` 为默认 Endpoint 常量，无 `sk-`+长随机串）；体积较上轮 +42,064 bytes（首页信息流数据源与排序方向、账号播放列表、收藏=我的评价卡片流、启动图标与专辑序号调整） |
| Android 真机运行（第二十三轮 asmr.one 页面逻辑对齐） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 + ASMR One 真实网络 | ✅ **第二十三轮验收通过**：① **首页**：信息流工具条显示「最新收录」+ 仅字幕 + 随心听；顶部「热门作品」横向区块（`recommender/popular` 真实数据，推荐与热门前 3 相同按规则隐藏）；② **排序**：打开排序面板可见 14 项（发售日期倒序 / 最新收录（勾选）/ 我的评价倒序 / … / RJ号倒序 / RJ号顺序 / 全年龄顺序 / 随机排序 / 更好随机）；选「随机排序」后标签与信息流立即切换、筛选入口出现条件角标（1）；③ **筛选 / 高级搜索**：筛选面板「排序方式 → 最新收录」+ 仅中文字幕 / 隐藏 R18 开关；高级搜索含标签 / 社团 / 声优 + 排序预设 + **评分下限 4.7+/4.75+/4.8+/4.85+/4.9+/4.95+**、销量 / 价格 / 时长（20m+…1.2h+）/ 年龄分级 / 语言 chips + DSL 提示；④ **详情评价入口**：详情操作行新增评价圆按钮，匿名点击提示「请先登录后再评价或标记进度」；详情元信息行显示服务器返回的「进度：在听」；⑤ **资料库**：收藏 Tab 顶部范围 chips（收藏 / 我的评价 / 想听 / 在听 / 听过 / 重听 / 搁置），本地收藏正常（1 个作品）；切「想听」显示「登录后可查看我的评价与进度」登录提示；⑥ **系统超大字号（font_scale=2.0）**：卡片「编号 + 日期」行仍单行左右对齐、无重叠 / 无截断（辅助小字限幅 1.2×），其余 UI 按系统字号放大；恢复 1.0 后布局正常；⑦ **暗色模式**：卡片标签（普通 tag / 全年龄 / R18 / 社团 / 声优）提亮并有细描边、不再与卡片融合；**详情文件树**：目录标题字重明显重于文件行、文件夹图标与名称间距加大且子项标题与父文件夹名左对齐、展开 / 收起动画自然；⑧ 冒烟：首页 / 搜索 / 详情 / 播放 / 资料库 / 档案 / 设置正常，无 overflow。截图见 §5 |
| Android 真机运行（资料库 / 收藏与歌单整理） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 + 真实账号 / ASMR One 网络 | ✅ **本整理轮验收通过**：① 首页工具条**无「仅字幕」**，排序面板每字段一行 + 选中行右侧升序 / 降序（随机字段无方向），数据源 chips 最新 / 热门 / 推荐可选（切「最新收录 · 降序」生效）；② **收藏页**（真实账号 109 个作品）为「我的评价」卡片流 + 五个进度 chips + 排序下拉，无本地收藏夹入口；③ **收藏页范围 chips 同一行**含「歌单」：进入后为账号播放列表（「我喜欢的 / 我标记的」两条系统歌单正常显示，沿用原收藏页标题下拉 + 卡片流样式）；资料库**「播放列表」Tab 恢复原专门播放列表管理样式**，只含本地文件顺序表；④ **详情**：账号已有「进度：在听」时收藏按钮为实心；已展开目录（mp3）与收起目录（插图）的文件夹图标**同色**，目录图标与名称间距加大、子项标题与父文件夹名左对齐；⑤ **启动图标**为浅粉 `#F8BBD0` 底 + 白色图形；⑥ 冒烟：首页 / 搜索 / 详情 / 播放 / 资料库 / 档案 / 设置正常。写操作（新建播放列表 / 加入 / 移出 / 收藏标记「在听」）由 widget 测试 + fake API 验证（未在真实账号创建测试数据），截图见 §5 |
| Android Release APK（第二十五轮 ASR 歌词 / 字幕打磨） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,113,626 bytes / 65.90 MB**，debug 签名；**2026-11-18 23:27:16** 构建，Gradle **213.9s**，SHA256 `A1187676E46EC4245625A89DB9AA1660265A30153757715625459D08C3593746`）；已复制本地 `dist/kikoe-1.0.0-release.apk`；体积较上轮 +1,222,176 bytes（shine_dart 纯 Dart MP3 编码器 + 字幕管理/编辑/导入导出 SAF 通道 + 长句拆分器 + 原始数据 gzip） |
| Android 真机运行（第二十五轮 ASR 歌词 / 字幕打磨） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 + 真实账号 / ASMR One 网络 + 系统文件选择器 | ✅ **第二十五轮验收通过**：① **资料库右上角**新增「字幕文件」图标，进入后显示已生成字幕（旧版 ASR 数据自动从 hash 命名迁移，列表可见「ASR 生成 / 日语 / 99 句 / 生效范围：全部同名音频」）；② 条目菜单 = 导出歌词 / 编辑字幕 / 生效音频范围 / 导入替换 / 打开作品 / 删除字幕；③ **导出**：LRC/SRT 弹层 + 系统「另存为」→ 保存为 `1.srt`（13,851 bytes，**扩展名不再被追加 `.txt`**；旧包曾保存为 `1.srt.txt`）；原始数据选项在无 raw 的旧字幕上正确置灰；④ **导入替换**：本地文件 → SAF 选择 `sample.lrc` / 导出的 SRT → 「覆盖现有歌词」二次确认 → 列表来源变为「导入 · 文件 1.srt.txt」、语言/句数/更新时间同步；⑤ **编辑页**：99 行逐条显示起止时间与文本框，顶部保存、菜单含重新拆分 / 恢复原始（无 raw 时禁用）/ 原始数据；⑥ **设置 → ASR**：新增「长句自动拆分」（开）、「单行最大长度 24 个单位」、「WAV 上传前压缩为 MP3」（开）；⑦ 旧任务恢复后播放器仍能读到 ASR 歌词（主文件名 key 生效）；⑧ 冒烟：首页 / 搜索 / 详情 / 播放 / 资料库 / 档案 / 设置正常。真实 ASR 生成与 WAV 压缩链路由单测覆盖（设备端未重新跑真实百炼任务），写操作仅替换本地测试字幕，未修改服务器数据。截图见 §5 |
| Android Release APK（作品卡片编号 / 日期字号一致性修复） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,130,010 bytes / 65.91 MB**，debug 签名；**2026-11-19 11:08:00** 构建，Gradle **141.5s**，SHA256 `E340111B172C65FF6674332FB5C474ADAFBF599CF5C8E32581A628DBB821E6D9`）；已复制本地 `dist/kikoe-1.0.0-release.apk` |
| Android 真机运行（作品卡片编号 / 日期字号一致性修复） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 | ✅ 系统字号 **1.5×** 与 **1.0×** 分别启动首页截图：同一卡片内「RJ01714306 / 2026-10-02」等编号与日期**目视字号一致**、基线齐平、左右贴边且无碰撞；另有 `work_card_test` 在 100–177dp 宽 × 1.0–3.0× 系统字号下断言两侧最终字号/行高/颜色完全一致、不换行、不超 1.2×。截图 `round25_13_card_meta_font150.png` / `round25_14_card_meta_default.png` |
| Android Release APK（首页随机刷新 + 底部浮动胶囊） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,130,010 bytes / 65.91 MB**，debug 签名；**2026-11-19 12:03:01** 构建，Gradle **13.4s**（增量），SHA256 `2EB1F95B89630BA88FE6E49D583B1859F30976DCC5857E45625DF44C968E880E`）；已复制本地 `dist/kikoe-1.0.0-release.apk` |
| Android 真机运行（首页随机刷新 + 底部浮动胶囊） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release/debug 包 | ✅ 底部左右浮动胶囊显示、点击打开信息流面板；选择随机排序后下拉刷新，首屏由 RJ01065109 / RJ01259013 变为 RJ121288 / RJ119047（重新随机、回到第 1 页）；坐标经 debug 打印 `pill rect` / `hitTestInView` 确认（非 UI 缺陷）。截图见 §5 |
| Android Release APK（设置 / 档案重构 + 播放菜单 / 文档 / 文件树 / 图标 + ASR 歌词行处理） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,195,538 bytes / 66.0 MB**，debug 签名；**2026-11-19 16:10:11** 构建，Gradle **63.5s**（增量），SHA256 `8E30702288638F319F154545A53CBF9F324F4845A8D8FC0D757AE649D7C94A85`）；已复制本地 `dist/kikoe-1.0.0-release.apk` |
| Android 真机运行（设置 / 档案重构 + 播放菜单 / 文档 / 文件树 / 图标 + ASR 歌词行处理） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 + 真实登录账号 / ASMR One 网络 | ✅ 设置页 / 档案页新布局目视通过（白色玻璃 AppBar、分区卡片、行尾值、无灰字段落）；睡眠模式与播放标记均为暗色玻璃底部弹层（标记不占满页面）；文档查看器无副信息行；详情页社团 / 声优 pill 点击跳搜索；RJ01606925 深目录展开 4 层时改相对缩进（每级 22.5dp，最深处仍约 90dp）。截图 `round25_30`~`round25_39`，见 §5 |
| Android 真机运行（ASR 歌词行处理） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包（覆盖安装保留旧设置） | ✅ 升级后「设置 → ASR 歌词 → 单行最大长度」由旧默认 24 自动迁移为 **48 个单位**；弱标点断行/行末标点/短行合并/译文行清理由 `asr_line_splitter_test`（21）、`asr_translation_test`（8）、`asr_subtitle_management_test`（7）、`widget/asr_settings_section_test`（7）覆盖；旧字幕需在字幕管理页重新拆分后才应用新规则。截图 `round25_41_asr_line_settings.png` |
| Android Release APK（字幕整段翻译 + ASR 直链上传 / 同主文件名 MP3 + 详情状态图标） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,244,690 bytes / 66.0 MB**，debug 签名；**2026-11-19 18:05:34** 构建，Gradle **97.9s**，SHA256 `62B960976E3507681CA8EEDCC8A40163AED77E05664BDD244B0264BCE047C4A0`）；已复制本地 `dist/kikoe-1.0.0-release.apk` |
| Android Release APK（Alpha 0.1.0-alpha.11：设置 / 档案 / 搜索 / Index 文案 / 版本规范） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,244,690 bytes / 66.0 MB**，debug 签名；**2026-11-19 23:12:21** 构建，Gradle **247.7s**，SHA256 `419C769B77FEA9091D7BFE5A032E2DA025F58449912FB9831C91F317933EC091`）；复制为本地 `dist/kikoe-0.1.0-alpha.11+11.apk` |
| Android 真机运行（Alpha 0.1.0-alpha.11 设置 / 档案 / Index / 搜索） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 | ✅ 设置页主题模式/主题色改为标题一行 + 选项下一行，窄屏不再把标题挤成竖列；渠道名显示 Index、模型 chips 仅 2B/9B/35B-A3B；首页搜索框提示为「搜索」；档案账号卡显示 `https://api.asmr.one` 服务器 Endpoint；版本号 `0.1.0-alpha.11+11`。截图 `round26_01`~`round26_03` |
| Android 真机运行（字幕整段翻译 / ASR 直链 / 详情状态图标） | 模拟器 emulator-5554（1080×2400，411dp，density 420）+ release 包 | ✅ 升级安装后应用正常；ASR 设置/详情页无回归；公开直链实测 ASMR One `mediaDownloadUrl`（`raw.kiko-play-niptan.one`）无鉴权 HEAD 200，已作为百炼 `file_urls` 直传候选；Nailong 公开接口实测 200 返回等长 JSON 译文数组；详情树副行状态图标与下载图标由 `detail_file_tree_test`（24）覆盖（图标位置/生效范围/已下载内联） |
| Android Release APK（Alpha 0.1.0-alpha.12：返回键层级修正 + 临时禁用预测式返回） | `flutter build apk --release`（**未带任何 `--dart-define`**） | ✅ `build/app/outputs/flutter-apk/app-release.apk`（**69,211,954 bytes / 66.0 MB**，debug 签名；**2026-11-24 13:01:59** 构建，Gradle **178.6s**（首次增量含 Kotlin 缓存迁移告警，构建 0 退出码），SHA256 `7D5F4FFCAA9C7954C64029CDC06AC1738FA4C90FB7DD0C5912533E030E51F395`）；复制为本地 `dist/kikoe-0.1.0-alpha.12+12.apk`；**合并清单校验** `merged_manifests/release/processReleaseManifest/AndroidManifest.xml` 含 `android:enableOnBackInvokedCallback="false"` |
| Android 16 模拟器设备验收（Alpha 0.1.0-alpha.12 返回键层级） | AVD `Medium_Phone_API_36.1`（Android 16 / API 36，1080×2400，density 420，手势导航 mode=2）+ release 包 `dist/kikoe-0.1.0-alpha.12+12.apk`（targetSdk 36）+ ASMR One 真实网络 | ✅ 系统返回手势逐级验证：详情页上压播放页 → 返回关闭播放页、详情保留；播放页队列页 → 返回收起队列、播放页保留；播放页 → 返回详情保留；详情 → 返回首页；首页 → 返回退出到桌面；图集 → 返回图集关闭、详情保留。手势中无预测式页面缩放预览（仅系统返回箭头）。截图 `round27_00~16`（本地 gitignored） |
| Android 16 模拟器 A/B 对照（alpha.11 旧版复现 bug） | 同一 AVD + `kikoe-0.1.0-alpha.11+11.apk`（`adb uninstall` 后安装；targetSdk 36、无 Manifest opt-out） | ✅ 详情页 → 播放页 → 手势返回 #1：播放页仍在（下方详情页被弹出）；返回 #2：落到首页（详情页被跳过）——复现「先处理播放页下页面、最后才关播放页」。安装 alpha.12 后同序列正确。截图 `round27_21~23`（本地 gitignored） |
| 播放页下滑黑屏修复（本轮） | `flutter test test/widget/player_page_test.dart --plain-name "真实播放页路由下滑过程中下层界面保持渲染（非黑屏）"` | ✅ 修复前失败（下层启动页被 Overlay 跳过，finder 0 个）；加 `opaque: false` 后通过；下划 100dp 与回弹后下层均保持渲染。未重新构建 APK，未做设备视觉验收 |
| Windows 桌面 | `flutter build windows --debug` / `flutter run -d windows` | ✅ 可运行预览，产物：`build/windows/x64/runner/Debug/kikoe.exe`（桌面无音频输出，见 §6） |

## 5. 截图说明

> 真机截图（1080×2400 Android 模拟器）仅保存在本地 `docs/screenshots/`，**不随仓库分发**（可能含 R-18 封面，目录已加入 `.gitignore`，也不进入 git 历史）；截图可能对应上一轮界面，最终视觉以模拟器实机验收为准。第十轮 UI 验收截图（本地、gitignored，不提交）：`q10_01_search_focus.png`（面板无缝）、`q10_02_outside_tap.png`、`q10_03_history_swipe.png`（左滑删除）、`q10_04_history_select.png`（搜索态左侧 X）、`q10_05_clear_home.png`、`q10_10_detail_initial.png`（标签在标题与播放全部之间）、`q10_11_detail_collapsed.png`（上滑折叠头部）、`q10_13_image_cards.png`（图片卡片/树线）、`q10_15_album_default.png`（默认列表编号）、`q10_18/19_album_named*.png`（默认列表+命名列表）、`q10_22_folder_collapsed.png`、`q10_21_folder_play_result.png`（目录播放）、`q10_30_profile.png`/`q10_31_player.png`/`q10_32_lyrics.png`（冒烟）。

第十一轮 Material Icons 验收截图（本地、gitignored，不提交）：`q11_00_home.png`（卡片 Material 星标评分行）、`q11_01_detail_original.png`/`q11_02_detail_tree.png`（模式切换/文件夹/音频/字幕/播放按钮/译文图标）、`q11_crop_mode.png`/`q11_crop_folders.png`/`q11_crop_tracks.png`/`q11_crop_translate.png`（图标放大校验）、`q11_03_image_and_text.png`（图片/文本类型图标与树线）、`q11_crop_card_rating.png`（星标+数字+销量）、`q11_04_album_mode.png`、`q11_05_library.png`（空态 Material 心形）、`q11_06_search_panel.png`、`q11_07_profile.png`、`q11_08_player.png`、`q11_09_lyrics.png`、`q11_10_settings.png`（冒烟）。

第十二轮搜索展开样式验收截图（本地、gitignored，不提交）：`q12_00_home.png`、`q12_01_history_panel.png`（空查询历史态）、`q12_03_suggestions_keyboard.png`（输入联想态+键盘）、`q12_crop_join_left.png`/`q12_crop_join_right.png`（胶囊底边与面板顶角连接/上圆角）、`q12_crop_bottom.png`（下圆角）、`q12_02_typing.png`、`q12_04_suggestion_selected.png`（联想选中）、`q12_05_filter_panel.png`/`q12_06_advanced_panel.png`（筛选/高级搜索）、`q12_07_outside_tap.png`（点外不收起）、`q12_08_history_swipe.png`（左滑删历史）、`q12_09_results.png`（结果态）、`q12_10_cleared_home.png`（左侧 X 清空回首页）、`q12_11_detail.png`/`q12_12_player.png`/`q12_13_profile.png`/`q12_14_settings.png`（冒烟）。

第十三轮首页搜索重做验收截图（本地、gitignored，不提交）：`q13_00_idle.png`（16dp 圆角白色搜索卡片 + 常驻筛选 + 完整提示语）、`q13_01_fullscreen_history.png`（聚焦后底栏/迷你播放器隐藏，历史铺满整屏，卡片与预选框间距 8dp + 分隔线）、`q13_02_back_home.png`（系统返回关闭预选、恢复底栏/迷你播放器与信息流）、`q13_03_results_token.png`（标签独立行 + 文本查询并行，结果页回到常规底栏布局）、`q13_04_empty.png`（无历史时的全屏空态）。联想态、左滑删除、筛选/高级搜索由 `home_search_test.dart` 覆盖。

第十四轮 UI 打磨验收截图（本地、gitignored，不提交）：`q14_00_home.png`（卡片轻阴影/12dp 边距）、`q14_01_home_allage.png` + `q14_crop_allage_pill.png`（全年龄填充 pill）、`q14_02_detail_initial.png` + `q14_crop_detail_header.png`（新头部顺序/6dp 封面/无阴影/14sp 标题）、`q14_08_detail_long_initial.png` + `q14_09_detail_scrolled.png`（长列表滚动前后头部坐标不变）、`q14_04_playall_no_snackbar_250ms.png`/`q14_05_playall_after.png`（播放全部无 SnackBar + 迷你播放器）、`q14_06_from_player_detail.png`（播放页→详情保留底栏+迷你播放器）、`q14_07_back_to_shell.png`（返回信息流）、`q14_crop_bottomnav.png`（底栏 10sp）、`q14_crop_subtitle_cover.png`（封面无字幕徽章）、`q14_10_search_fullscreen.png`（全屏搜索空态冒烟）。

第十五轮联想词本地化验收截图（本地、gitignored，不提交）：`q15_00_home.png`（首页）、`q15_01_abo_panel.png`（输入 `ABO` 后联想首项为中文「ABO世界观」而非日语原文 オメガバース）、`q15_02_results.png`（提交后结果态）、`q15_04_panel.png`（历史面板）。

第十六轮启动图标验收截图（本地、gitignored，不提交）：`q16_00_launcher.png`/`q16_04_home_again.png`（桌面 dock）、`q16_17_drawer3.png`/`q16_24_drawer_themed.png`（应用抽屉：`#8E4957` 底 + 白色旋转 45° earbuds 自适应图标）、`q16_02_icon_zoom.png`/`q16_05_dock_icon_zoom.png`/`q16_07_drawer_icon_zoom.png`（图标放大校验）、`q16_12_themed_on.png`/`q16_23_themed_on2.png`（系统主题图标开关对比）、`q16_14_icon_settings.png`（Pixel Launcher 图标/主题设置）；主图与各平台产物见 `assets/icon/app_icon.png`、`android/.../mipmap-*`、`ios/.../AppIcon.appiconset`、`windows/runner/resources/app_icon.ico`。

第十七轮默认淡粉主题验收截图（本地、gitignored，不提交）：`q17_01_baseline_light.png`/`q17_00b_home.png`（改版前旧莓红主题对比）、`q17_02_new_light_home.png`/`q17_18_home_light_final.png`/`q17_21_home_light_mini.png`（浅色首页：粉色表面/标签、淡粉选中胶囊、淡粉迷你播放器）、`q17_04_detail2_light.png`/`q17_19b_search_light.png`（详情：淡粉「播放全部」+ 深色文字、粉色标签与圆形操作钮）、`q17_05_player_light.png`（详情 + 淡粉迷你播放器）、`q17_06b_player_light.png`（沉浸式播放页）、`q17_07_profile_light.png`（档案页粉色卡片）、`q17_16_settings_light_final.png`（设置：淡粉分段按钮 / 开关 / 主题色淡粉圆点）、`q17_14_settings_swatch_dark.png`（深色模式下淡粉圆点选中勾为深色）、`q17_10_settings_dark.png`/`q17_11_home_dark.png`（深色模式梅子粉暗面 + 浅粉品牌块）、`q17_17_settings_blue_custom.png`（自选蓝色主题恢复 MD3 原生表面）、`q17_20_search_light.png`（全屏搜索粉色底）、`q17_crop_pill_light3.png`（选中胶囊放大取色）。

第十八轮（收藏同步修复 + 首页/详情/播放/设置改造）验收截图（本地、gitignored，不提交）：`q18_31b_home_final.png`（首页单列最新流；卡片无阴影/淡描边、编号与日期同行左右对齐、社团灰字带小图标、无评分销量）、`q18_32_detail_final.png`/`q18_11_detail_new.png`（详情操作行在标签下方、17sp 标题、副行保留小图标、图片普通行）、`q18_14_detail_scrolled_long.png`（整页滚动/缩进式文件树无引导线无前置图标）、`q18_17_detail_playing.png`（迷你播放器第一行单行跑马灯 + 淡粉迷你播放器）、`q18_18_player_cover3.png`/`q18_27_player_cover3.png`（封面页顶栏无标题）、`q18_19_player_more_menu.png`（更多菜单无全屏模糊）、`q18_28_lyrics_mode.png`（歌词页无封面、作品名在文件名上方）、`q18_38_queue_multi.png`（队列页无「清空」、同作品不重复作品名、长按拖动提示）、`q18_41_queue_dragged3.png`（长按拖动后 Track01 到队尾、当前播放曲目不变）、`q18_37_settings_polish.png`/`q18_29_settings_top.png`（设置页紧凑、无碎分割线、上下对称）、`q18_09_persist_check.png`（收藏持久化验证）；DB 校验：`docs/screenshots/q18_kikoe2.db` 中 `favorites` 含 `work_id 1714306`。

第十九轮（详情/播放/资料库/搜索打磨）验收截图（本地、gitignored，不提交）：`q19_01_detail_fixed.png`/`q19_02_detail_scrolled.png`（顶部返回/封面/标题固定常驻、文件列表滚动、文件夹图标、副行时长在大小前）、`q19_04_image_row.png`（图片行前置预览缩略图）、`q19_07_tag_search.png`（点击标签跳转对应搜索分类页）、`q19_08_library_float.png`（资料库三 Tab 底部浮动常驻）、`q19_10_lyrics_wrap.png`（歌词页文件名大字号多行完整换行）、`q19_11_queue.png`（队列页无「长按拖动排序」提示）。

第二十轮（细节打磨）验收截图（本地、gitignored，不提交）：`q20_01_detail_top.png`（只有返回/三点行常驻，16sp 标题与封面属于滚动内容、无分割线）、`q20_02_detail_scrolled.png`（上滑后返回行固定且背景淡入、封面/标题滚出、文件夹行与文件行对齐、副行 `·` 分隔且字幕 `vtt` 不带点）、`q20_03_tag_search_page.png`（点击标签回到首页标准搜索结果页，搜索卡片含「亲热/甜蜜 ×」标签 token）、`q20_05_lyrics_heading.png`（歌词页标题左侧封面缩略图、作品名与文件名完整换行不跑马灯）、`q20_06_library.png`（资料库底部浮动切换无阴影）。

第二十一轮（细节修复）验收截图（本地、gitignored，不提交）：`q21_01_detail_folder_icons.png`（详情副信息行子文件夹图标为实心、迷你播放器跑马灯正常裁切）、`q21_03_lyrics_no_cover.png`（歌词页标题区无封面、作品名/文件名完整换行）、`q21_pill_float_final.png`（紧凑历史页滚动到底：内容位于半透明胶囊之后，胶囊可见模糊内容、无实心背景）、`q21_04_library_glass.png`（资料库底部浮动切换（空页对照））。

第二十二轮（Bilibili 翻译 + 图片翻译）验收截图（本地、gitignored，不提交）：`r22_02_translation_top.png`（翻译场景区：图片翻译场景渠道固定 B站）、`r22_03_translation_bottom.png`（哔哩哔哩免费通道 + 2B/9B/35B-A3B 模型尺寸 chips + 测试连接）、`r22_04_test_connection.png`（LLM 未配置 / Bing 1119ms / 哔哩哔哩 127ms 三行结果）、`r22_05_home_bilibili_translate.png`（标题场景切 B站 后首页日文标题显示中文译文）、`r22_13_panel_inline_35b.png`（图片与 35B 译文**并列**：竖屏图片在上、译文在下，图片仍可见）、`r22_14_panel_swipe_next.png`（面板开启时翻到 3/8 自动翻译新图）、`r22_15_panel_collapsed.png`（收起面板后图片与页码同步为 3/8）、`r22_16_panel_no_text.png`（纯插画显示「图片中没有检测到可翻译的文字」且复制禁用）。

第二十三轮（asmr.one 首页 / 搜索 / 收藏页逻辑对齐）验收截图（本地、gitignored，不提交）：`r23_01_home.png`（首页工具条「最新收录 / 仅字幕 / 随心听」+ 热门作品横向区块）、`r23_02_sort_picker.png`（14 种排序预设，最新收录勾选）、`r23_03_home_random_sort.png`（切换随机排序后标签与条件角标）、`r23_05_detail_progress.png`（详情操作行新增评价按钮 + 元信息「进度：在听」）、`r23_06_review_login_gate.png`（匿名点评价提示「请先登录后再评价或标记进度」）、`r23_07_filter_sheet.png`（筛选面板「排序方式 → 最新收录」+ 仅中文字幕 / 隐藏 R18）、`r23_08_advanced_top.png` / `r23_09_advanced_filters.png`（高级搜索：评分下限 4.7+~4.95+、销量 / 价格 / 时长 20m+~1.2h+ / 年龄分级 / 语言 chips）、`r23_11_library_scopes.png`（资料库收藏 Tab 范围 chips：收藏 / 我的评价 / 想听 / 在听 / 听过 / 重听 / 搁置）、`r23_12_library_login_required.png`（服务端范围未登录提示「登录后可查看我的评价与进度」）。

卡片元信息硬约束验收截图（本地、gitignored，不提交）：`r24_01_card_fontscale1.png`（系统字号 1.0：编号左 / 日期右，正常小灰字）、`r24_02_card_fontscale2.png`（系统字号 **2.0×**：其余文字明显放大，卡片「编号 + 日期」行仍完整单行、左右对齐、无重叠无截断，验证限幅 + 等比缩小生效）。

本整理轮验收截图（本地、gitignored，不提交）：`round24_02_sort_panel.png`（首页信息流面板：数据源 最新 / 热门 / 推荐 + 排序字段，无「仅字幕」）、`round24_04_sort_direction.png`（「最新收录」选中行右侧的升序 / 降序按钮）、`round24_05_popular_feed.png`（首页信息流切换后的卡片流与工具条）、`round24_06_library_favorites.png`（收藏页 = 真实账号「我的评价」卡片流 + 五个进度 chips）、`round24_10_account_playlists.png`（收藏页范围「歌单」= 账号播放列表，系统歌单显示「我喜欢的 / 我标记的」，原收藏页标题下拉样式）、`round24_07_library_playlists.png`（「播放列表」Tab 恢复原专门播放列表管理样式，只含本地文件顺序表）、`round24_08_launcher_icon.png`（启动器中的浅粉底白色图标）、`round24_09_detail_tree.png`（详情：进度在听 / 收藏实心，展开与收起文件夹图标同色、目录与子项左对齐）。

第二十三轮细节修复验收截图（本地、gitignored，不提交）：`r25_01_card_dark.png`（**暗色模式**首页卡片：普通标签 / R18 / 声优标签底色明显亮于卡片并带细描边，不再与背景融合）、`r25_02_folder_tree_light.png`（详情文件树：目录「mp3 / 无音效版」标题字重高于文件行、文件夹图标与名称间距加大，子项音频标题与父文件夹名左对齐）。

第二十五轮 ASR 歌词 / 字幕打磨验收截图（本地、gitignored，不提交）：`round25_01_library.png`（资料库右上角新增「字幕文件」图标）、`round25_02_subtitles_empty.png`（字幕文件页：旧 ASR 数据迁移后显示在已完成列表，来源/语言/句数/生效范围/时间）、`round25_03_subtitle_menu.png`（条目菜单：导出 / 编辑 / 生效音频范围 / 导入替换 / 打开作品 / 删除）、`round25_04_export_sheet.png`（导出弹层：LRC / SRT / ASR 原始数据，旧数据无 raw 时置灰）、`round25_05_saf_save.png`（系统另存为，文件名 `1.srt` 不再被追加 `.txt`）、`round25_06_export_done.png`（保存后回到字幕页）、`round25_07_import_sheet.png`（导入面板：本地文件 / 剪贴板 / 同作品已有字幕 + 覆盖提示）、`round25_08_saf_pick.png`（SAF 文件选择）、`round25_09_import_confirm.png`（覆盖现有歌词二次确认）、`round25_10_import_done.png`（导入后来源变为「导入 · 文件 …」）、`round25_11_editor.png`（字幕编辑页：逐行时间 + 文本编辑、添加一行、保存/菜单）、`round25_12_settings_asr.png`（设置 → ASR：长句自动拆分 / 单行最大长度 / WAV 上传前压缩为 MP3）。

作品卡片编号 / 日期字号一致性修复验收截图（本地、gitignored，不提交）：`round25_13_card_meta_font150.png`（系统字号 1.5×：卡片「RJ… / 日期」两段字号一致、左右贴边、无碰撞）、`round25_14_card_meta_default.png`（系统字号 1.0×：同样式同字号，与标题/社团层级保持原视觉）。

首页随机刷新 + 底部浮动胶囊验收截图（本地、gitignored，不提交）：`round25_15_home_floating_pills.png`（首页底部左侧「发售日期 · 降序」、右侧「随心听」两个浮动玻璃胶囊）、`round25_24_random_1.png`（选择「随机排序」后的首屏）、`round25_25_random_2.png`（下拉刷新后的首屏，随机作品已变化）。

设置 / 档案重构与播放 / 文档 / 文件树 / 图标验收截图（本地、gitignored，不提交）：`round25_30_profile_redesign.png`（档案页：紧凑账号卡 + 一行统计 + 我的内容 + 数据 + 详细设置）；`round25_31_settings_redesign.png`（设置页顶部：账号与服务器 / 外观，卡片 + 图标标题 + 无灰字说明）；`round25_32_settings_translation.png`（翻译分区：目标语言 chips、LLM 配置、B站模型尺寸 chips，均在设置中）；`round25_33_settings_storage.png`（ASR / 存储分区：开关与行尾值、刷新/清理按钮）；`round25_36_sleep_mode.png`（「睡眠模式」暗色玻璃弹层：预设时长 3 列 + 播完当前/关闭睡眠/淡出）；`round25_37_marker_sheet.png`（「播放标记」暗色玻璃底部弹层，不再独占页面）；`round25_39_deep_tree.png`（RJ01606925 深目录：4 层时改为相对缩进，每级 22.5dp，最深处绝对缩进仍约 90dp）、`round25_41_asr_line_settings.png`（ASR 设置：单行最大长度已迁移为 48 个单位）。

Alpha 0.1.0-alpha.11 设置 / 档案 / Index 文案截图（本地、gitignored，不提交）：ound26_01_profile_endpoint_version.png（档案账号卡用户名下显示 https://api.asmr.one Endpoint，统计/内容布局保持）、ound26_02_settings_theme_stacked.png（主题模式 / 主题色：标题一行、选项下一行；ChoiceChip 与色点均不再挤竖列）、ound26_03_settings_index.png（Index 免费通道 + 模型尺寸仅 2B/9B/35B-A3B，无轻量/均衡/旗舰说明）。

Alpha 0.1.0-alpha.12 返回键层级设备验收截图（本地、gitignored，不提交；
Android 16 / API 36 模拟器 `Medium_Phone_API_36.1`，1080×2400）：
`round27_00_home.png`（首页）、`round27_01_detail.png`（详情页）、
`round27_02_player.png`（详情页上压播放页）、`round27_03_back_gesture_during.png`
（系统返回手势进行中：仅返回箭头、无预测式缩放预览）、
`round27_04_after_gesture_back.png`（返回后关闭播放页、详情保留）、
`round27_05/06/07_images_*.png`（详情插画目录与图片行）、
`round27_08_image_gallery.png`（全屏图集）、`round27_10_after_gallery_back.png`
（返回后图集关闭、详情保留）、`round27_12_player_queue.png`（播放页队列）、
`round27_13_after_back_queue.png`（返回收起队列、播放页保留）、
`round27_14_after_back_player.png`（再返回关闭播放页、详情保留）、
`round27_15_after_back_detail.png`（详情返回首页）、
`round27_16_after_back_home_exit.png`（首页返回退出到桌面）、
`round27_24_fixed_restored.png`（重装修复版后正常运行）。
A/B 对照（旧版 alpha.11）：`round27_17_old_home.png`、`round27_19_old_detail_playing.png`、
`round27_20_old_player.png`、`round27_21_old_back1_during.png`、
`round27_22_old_back1_after.png`（手势返回 #1 后播放页仍在 = bug 复现）、
`round27_23_old_back2_after.png`（返回 #2 落到首页，详情页被跳过）。
Dart 侧返回层级与配置守卫仍由 `test/widget/back_navigation_test.dart`（10 用例）覆盖。

ASR 验收截图（本地、gitignored，不提交）：`v1_02/…`、`v1_11_lyric_source_sheet.png`（字幕来源语言标注）、`v1_04_asr_japanese.png` / `v1_05_asr_chinese.png`（单语言日语/中文）、`v1_06_asr_tasks_translated.png`（任务页语言+译文）、`v1_07_asr_settings.png` / `v1_08_asr_model_picker.png`（模型与语言）、`v1_10_asr_sheet.png`（ASR 弹窗语言/翻译）；早期过程记录 `asr_e2e_*`、`r9_*` 亦保留本地。

## 6. 已知问题与限制

| 级别 | 问题 | 说明 / 处理 |
| --- | --- | --- |
| 低 | 登录失败提示偏泛化 | 错误密码时显示「登录状态已失效，请重新登录」而非「账号或密码错误」；不影响登录流程 |
| 低 | 游客账号不参与云端收藏同步 | ASMR One 游客为公共共享账号（数据与他人混用），`canSyncFavorites` 仅对真实登录账号为 true；游客收藏只保存在本地，不显示离线图标 |
| 低 | 随机排序分页可能跨页重复 | `order=random` 服务端逐页洗牌，翻页可能出现已展示作品（客户端按 id 去重）；`betterRandom` 仅返回单条、不触发加载更多 |
| 低 | 超长队列跨屏拖动未手工验证 | 队列长按拖动在 5 首队列上真机验证通过；超长队列（需自动滚动跨屏）仅由 widget 测试覆盖排序回调 |
| 低 | 详情返回行过渡 | 常驻行背景随滚动距离淡入；首屏为透明背景（图标位于 surface 留白上），不存在遮挡问题 |
| 低 | 点击标签会关闭详情页 | 标签跳转按「搜索结果页」语义切回首页 Tab 并关闭详情；返回需重新进入作品，属预期交互 |
| 低 | 跑马灯停靠左过渡 | 停靠时隐藏左侧渐隐由单元测试覆盖（渐变 stops/colors 断言），真机为循环动画，静态截图不易体现 |
| 低 | 跑马灯滚动效果需手动 pump 验证 | 跑马灯为循环动画，静态截图无法体现滚动/停靠渐隐；文字裁切、尺寸后置自动启动、停靠左过渡隐藏均由 `marquee_text_test` 单元/widget 测试覆盖 |
| 低 | 浮动胶囊与列表末尾重叠 | 列表/网格底部留白小于胶囊高度，滚动到最底时最后一行可能部分位于半透明胶囊之后（可透过玻璃看到模糊内容）；这是「浮在内容上」的视觉取舍，继续滚动/切换 Tab 即可完整查看 |
| 低 | 详情图片预览依赖网络 | 图片行 40dp 预览使用鉴权 URL；离线且未缓存时显示失败占位图标，不影响点击打开图集 |
| 低 | 详情标签 pill 为专用副本 | 公共 `WorkMetaPills` 未提供点击回调，详情页新增 `detail_meta_pills.dart` 保持视觉一致；后续公共组件支持 `onTagTap` 后可合并 |
| 低 | 资料库浮动切换胶囊与 SnackBar | 浮动胶囊常驻页面底部，SnackBar 出现时可能短暂与其重叠（SnackBar 在最上层，不阻塞操作） |
| 低 | 歌词页文件名不限行数 | 文件名完整换行显示；极端超长文件名（数百字）可能使标题区过高挤压歌词区，正常曲目名不会触发 |
| 低 | 登录输入框中文 IME 自动化测试限制 | widget 测试用 `enterText` 注入文本，不模拟真机中文输入法候选过程；真机可正常输入 |
| 低 | 封面真实比例需要一次图片解码 | 首屏 4:3 占位，解码后按真实比例渲染并缓存（上限 800 条）；弱网首屏可能有轻微比例切换 |
| 低 | 毛玻璃 AppBar 覆盖范围 | 已统一采用 `AppGlass` 接入档案 / 设置 / 服务器页 AppBar（受设置「毛玻璃效果」与减少动态效果控制）；AppShell 底栏因主体不透明已改半透明填充无模糊，详情返回行采用纯色渐变过渡，首页 / 资料库 / 播放仍为常规顶栏 |
| 低 | 首页搜索 backspace 删标签 | 输入框聚焦时按退格删除卡片底部标签行的最后一个标签为 best-effort（依赖焦点与键盘事件），点击胶囊删除始终可靠 |
| 低 | 跑马灯动画不可 pumpAndSettle | 播放页顶栏与迷你播放器作品标题为循环跑马灯，自动化测试需手动 pump 帧（已按此编写，不阻塞用户） |
| 中 | ASR 模型可用性 | `qwen3-asr-flash-filetrans` 需百炼业务空间专属域名，通用域名暂不可用（设置页不列出）；`paraformer-v2` 较旧、日语效果一般 |
| 中 | ASR 手动翻译需翻译渠道 | 生成原文歌词后手动翻译需先在「设置 → 翻译」配置 LLM Key 或选择 Bing / 哔哩哔哩免费通道；未配置时原文歌词可用，无自动翻译/双语字幕 |
| 低 | 旧版 ASR 任务语言标注 | 升级前任务无源语言字段，恢复时按歌词文本推断语言并补写 `[la:]` / 带语言 SRT 文件名 / `.asr.meta.json`；本次验收旧任务已迁移显示「歌词语言：日语」 |
| 低 | AI 翻译拒答启发式 | 拒答/非法输出按启发式回退原文，个别模型措辞可能误判；可在后续调整启发式 |
| 中 | AI 翻译 / ASR 需要用户自备 Key | 翻译：LLM（默认 DeepSeek）需 Key，Bing 与哔哩哔哩（B站 Index-Translate）免费无需 Key；ASR：OpenAI 兼容或阿里云百炼需 Key。项目不内置任何凭证（release 未用 dart-define 注入）；文本/图片/音频会发送到所配置服务，费用与合规由用户确认 |
| 中 | 图片翻译会上传作品图片 | 图片翻译需把原图（缩放压缩后）发送到 B站 Index-Translate 免费公开接口；私密/敏感图片请勿使用该功能。图片不写入日志，仅作一次性翻译请求 |
| 中 | 哔哩哔哩免费接口无 SLA | B站 Index-Translate 为免费公开服务，可能排队、限流、调整模型标识或不可用；失败时显示重试提示并回退（不影响图片浏览），不提供付费兜底 |
| 低 | 哔哩哔哩模型尺寸质量差异 | 2B 最快但长图/密集文字可能漏行或重复，9B 均衡（默认），35B-A3B 旗舰（图片翻译推荐）；可在设置或图片翻译面板随时切换，切换后缓存按模型尺寸隔离 |
| 低 | 图片翻译面板占用屏幕 | 竖屏图片区会被译文面板压缩（译文面板约占 46% 高度，长译文需面板内滚动），横屏改为左右并列；收起面板可恢复全屏看图 |
| 低 | 图片翻译首次较慢 | 需先下载原图（大图数 MB）再缩放上传，首次翻译通常数秒；同一图片再次打开命中本地缓存，切换模型/语言会重新请求 |
| 低 | 服务端「我的评价 / 我的进度」需登录且依赖后端 | `GET /api/review` 需要登录；asmr.one 官方后端可用，自建 Kikoeru 分叉若未实现 review/filter 时列表为空或报错（有重试与登录提示），不影响本地收藏 / 历史 |
| 低 | 收藏页服务端列表分页大小 | 客户端请求 `pageSize=20`（asmr.one 收藏页不传 pageSize、由服务端默认 20）；分页以响应 `pagination` 为准，兼容自建服务器返回不同大小 |
| 低 | 收藏页排序方向固定 | 与 asmr.one 一致使用固定方向预设（标记时间 / 评价 / 发布时间 / 评论数量 / 售出数量为 desc，全年龄新作为 `nsfw asc`、18禁新作为 `nsfw desc`），未提供单独升 / 降序开关 |
| 低 | 首页热门 / 推荐依赖 recommender 扩展端点 | `POST /api/recommender/popular` 与 `recommend-for-user` 为 asmr.one 扩展接口；自建 Kikoeru 未实现时静默隐藏区块（不弹错），首页主信息流不受影响 |
| 低 | 评价保存为整体覆盖语义 | 评价面板保存会整体覆盖评分 / 评价文字 / 进度（与 asmr.one 一致，未填写项发送 null）；收藏同步等增量写入保持只发非空字段，不会误清用户评价 |
| 低 | 首页随机排序跨页重复 | `order=random` 由服务端按页洗牌，客户端带固定 `seed` 降低跨页跳变，但极端情况下仍可能出现重复作品（按 id 去重）；「更好随机」仅返回单条 |
| 中 | 桌面端无音频输出 | Windows/Linux 缺少 `just_audio` 原生实现，播放降级为演示模式，仅用于 UI 预览 |
| 中 | iOS 未真机验证 | 已配置后台音频与 ATS，但未在 iOS 真机测试；下载磁盘空间预检在 iOS 跳过 |
| 中 | 自建服务器兼容性 | 不同 Kikoeru 分叉接口/鉴权存在差异，客户端已做搜索/字幕/媒体回退，不能覆盖所有部署 |
| 低 | 卡片编号 / 日期为固定窄卡设计 | 两段按最大长度 `RJ00000000` / `0000-00-00` 与运行字体测宽，极宽系统字体或超窄卡片（<100dp）下会整体等比缩小；正常手机网格宽度下保持 11sp |
| 低 | 随机排序刷新会回到第 1 页 | 为得到一批新的随机作品，下拉刷新会重新生成 seed 并重载第 1 页（滚动位置回到顶部）；继续上拉分页仍沿用刷新后的 seed，不会重复/跳变。普通排序刷新保持当前查询条件不变 |
| 低 | 浮动胶囊覆盖列表底部 | 首页数据源/排序与随心听为常驻浮层，滚动到底时最后一行可能短暂位于胶囊之后；列表底部已预留 56dp 安全区，继续滚动即可完整查看 |
| 低 | Nailong 文档翻译仅四种语向 | `Index-Nailong-2B` 官方模板只有 ja→zh / en→zh / zh→en / zh→ja；其他语向自动回退普通 `Index-Translate-*` 模型 + 整篇通用提示词，仍不分块/不截断 |
| 低 | 深目录相对缩进单级变小 | 最深可见层 >3 时每级 = 90dp / 最深可见层；极端深层（>20）单级步长很小，但最深处绝对缩进恒 90dp、无负值/溢出，层级靠目录图标与文字区分 |
| 低 | 设置 / 档案不再直出服务器 URL | 档案页移除服务器/切换服务器行：匿名用户从「登录」进入服务器设置，已登录用户从 设置 → 账号与服务器 修改；右上角云端图标仍显示同步状态 |
| 低 | 图片翻译模型只在设置选择 | 面板只保留译文/复制/重新翻译；切换 B站 2B/9B/35B-A3B 需到 设置 → 翻译 → 模型尺寸，切换后新图片请求使用新模型（已缓存译文按模型隔离） |
| 低 | 已生成字幕不会自动重排 | 新规则只影响新生成 / 重新拆分的 ASR 字幕；旧字幕仍保留原行，需在字幕管理页「重新拆分当前字幕」或重新生成才会应用 48 单位、行末去标点与短行合并 |
| 低 | 移动网络/服务器限流 | 部分作品需登录、限速或禁止下载，UI 给出对应错误提示 |
| 低 | ASR 生效范围按曲目 hash 记录 | 生效范围保存的是曲目 hash；需要重新拉取作品文件树才能勾选（本地无缓存且离线时范围面板给出重试）。默认空列表 = 全部同主文件名音频，不影响正常播放 |
| 低 | 字幕文件列表刷新时机 | 列表在进入页面、刷新按钮、导入/编辑/删除/改范围后刷新；后台任务完成时列表不会实时推送，重新进入或点刷新即可（进行中任务有进度区实时更新） |
| 中 | 原始数据编辑限百炼结构 | 「查看/编辑原始数据」按百炼文件转写返回结构（`transcripts[].sentences[].words[]`）解析；导入其它服务商的 JSON 或手改成别的结构会提示无法解析 |
| 低 | WAV 压缩仅覆盖 `.wav` | 仅 `.wav` 在本地压缩为 MP3；flac/opus 等仍按原格式上传。极小或低采样率 WAV 压缩后体积不划算时会自动回退上传原文件 |
| 低 | 文件导入导出依赖系统选择器 | Android 走 SAF（无需权限）；部分定制 ROM / 桌面平台没有 SAF 时，导出退化为应用 `exports/` 目录、导入改用剪贴板 |
| 中 | 预测式（渐进式）返回动画临时禁用 | Android 16 + targetSdk 36 默认开启预测式返回；Flutter 嵌套 Navigator 下预测式手势按 observer 注册顺序派发，内部 Navigator 页面会抢走根 Navigator 顶层页面的手势（已在 Android 16 / API 36 模拟器用 alpha.11 复现、alpha.12 修复）。临时方案：清单 `enableOnBackInvokedCallback="false"` + Android 过渡 `ZoomPageTransitionsBuilder`（两者需同时恢复）。恢复条件：完成嵌套 Navigator 手势目标路由处理并复验后，同时移除开关与恢复预测式过渡；仍建议正式发布前在 Android 16 真机复核一次 |
| 低 | 返回键层级依赖根 / 内部 Navigator 约定 | 新增页面若压在根 Navigator（全屏覆盖层）必须在 `AppBack` 文档中登记其层级，并保证页面内返回按钮只关闭自身；压在 AppShell 内部 Navigator 的页面由 `maybePop` 逐级返回即可 |

## 7. 复现方式

```bash
flutter pub get
flutter analyze --no-fatal-infos  # 0 error / 0 warning
flutter test                      # 928 / 928 全绿
flutter run -d windows   # 桌面预览（无音频）
flutter run              # Android 真机 / 模拟器
flutter build apk --release  # 发布包（不要注入任何 API Key）
```

### 7.1 Android 返回键 / 预测式返回复验（模拟器）

```bash
flutter emulators --launch Medium_Phone_API_36.1     # Android 16 / API 36
adb install -r dist/kikoe-0.1.0-alpha.12+12.apk
adb shell settings get secure navigation_mode        # 2 = 手势导航
# 左缘返回手势（等价系统返回；opt-out 后无预测式缩放预览）
adb shell input swipe 5 1200 700 1200 800
# 逐级验证：详情上压播放页 → 返回只关播放页；播放页队列 → 返回只收队列；
# 详情 → 返回回首页；首页 → 返回退出到桌面；图集 → 返回留详情。
# A/B 复现旧 bug：卸载后安装 alpha.11 旧包，同一手势序列观察播放页是否残留。
adb shell dumpsys activity activities | Select-String topResumedActivity
```

### 7.2 每轮文档同步检查（强制）

- 本轮已同步：`AGENTS.md`、`README.md`、`CHANGELOG.md`、`docs/ARCHITECTURE.md`、
  `docs/CONVENTIONS.md`、`docs/PROJECT_MANAGEMENT.md`、`docs/ROADMAP.md`、`docs/QA.md`；
  `docs/DB_SCHEMA.md` 无 schema/scope 变化，无需改动。
- 提交前核对：版本号（`pubspec` / `AppInfo`）、用例总数、APK 文件名/SHA256/构建时间、
  设备验收与已知限制是否与本文件 §0/§3/§4/§6 一致。
- 文档未实时更新或与代码不一致时，本轮不得标记完成；详见 [AGENTS.md](../AGENTS.md)
  §0.1 与 §9。
