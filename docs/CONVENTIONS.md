# 编码规范（Kikoe）

> 与 [AGENTS.md](../AGENTS.md) 的硬性规则配合使用；冲突时以 AGENTS.md 为准。
>
> **每轮改动都必须同步更新文档**：`AGENTS.md` 快照/历史、`README.md`（用户可见）、
> `CHANGELOG.md`、`docs/QA.md`；涉及架构/DB/规范/流程/计划时同步本目录对应文档。
> 文档、版本、测试数、APK 记录与代码在同一提交完成，否则视为本轮未完成。

## 1. Dart / 文件

- 格式：提交前 `dart format lib test`（行宽 80，默认）。
- 命名：文件 `snake_case.dart`；类 `UpperCamelCase`；变量/方法 `lowerCamelCase`；
  常量 `lowerCamelCase`（Dart 风格）；私有成员前缀 `_`。
- 一个文件一个主要公开类型；辅助类可同文件但需 `_` 私有。
- import 顺序：`dart:` → `package:flutter` → 第三方 → 项目内相对路径；相对导入按层
  （`../../data/...`），禁止 `..` 越出 `lib/`（历史遗留的 `../data` 写法不再扩散）。
- 禁止 `print`；调试输出用 `debugPrint('[模块] ...')`，且不得包含 token/Key/URL 查询串。

## 2. 状态与异步

- 状态类继承 `ChangeNotifier`，字段私有 + 只读 getter（`List.unmodifiable`）。
- 页面订阅：高频/局部状态用 `Selector` / `ValueListenableBuilder`；
  整页低频状态才用 `context.watch`。禁止在 `build` 里做 I/O。
- 异步后使用 `context` 前必须判断 `mounted`；跨 `await` 的回调同理。
- 长任务（下载/ASR/翻译）必须支持取消或至少可离开页面；不得阻塞首帧。
- 写操作遵循「内存先行 + 异步落库」；失败打日志并保留内存状态，下一次写入重试。
- **禁止**在 `testWidgets` 内 `await` 真实数据库/网络 I/O；使用 `tester.runAsync`
  或注入 fake。

## 3. 错误处理

- 网络错误统一 `ApiException`；UI 展示 `friendlyMessage`，日志记录原始 `type/uri/status`。
- 领域错误（下载/ASR/翻译）使用各自异常类型；状态层转换为可读中文文案。
- 允许的静默降级必须带注释与 `debugPrint`；禁止空 `catch`。
- 用户可恢复的错误必须提供重试入口；不可恢复错误说明原因与下一步。

## 4. UI 与设计系统

- 颜色：`Theme.of(context).colorScheme`；语义色用 `AppColors`（逐步替代硬编码）；
  分层背景用 `AppSurfaces`。
- **默认主题（淡粉）**：品牌种子色 `AppTheme.seed = #F8BBD0`（Material Pink 100），
  由 MD3 `ColorScheme.fromSeed` 生成完整色调；默认主题额外套用粉色表面层次
  （`AppTheme._brandLightScheme/_brandDarkScheme`），用户自选主题色时保持 MD3 原生表面色。
  品牌块（FilledButton / 选中胶囊 / 底部导航指示器等）统一用
  `AppTheme.brandFill(scheme)` + `AppTheme.onBrandFill(scheme)`（浅色模式为
  `primaryContainer` 淡粉、深色模式为 `primary` 浅粉），禁止在各页面硬编码粉色；
  文字 / 图标等前景强调仍用 `primary`（浅色模式 tone 40 深粉），以保证 ≥ 4.5:1 对比度。
- 圆角：`AppRadius.xs/sm/md/lg/xl/pill`（已移除重复 `AppSpacing.radius*`）；间距：`AppSpacing`；毛玻璃：`AppGlass` token + `GlassContainer` / `GlassContainer.pill` / `glassAppBar` / `showPlayerGlassSheet`（统一判断 `AppEffects.isGlassAvailable`）。
- 文本：优先 `Theme.of(context).textTheme.*`；新增硬编码 `fontSize` 需说明理由；可变文本行用 `ConstrainedBox(minHeight: ...)` 而非固定 `SizedBox(height: ...)`，长副标题禁止用 `FittedBox(scaleDown)`。
- 动画：`AnimationController` 必须 `dispose`；避免整页每帧 `setState`（高帧率位移/进度驱动使用局部 `ValueNotifier` / `ValueListenable` 并对跑马灯/背景/进度条加 `RepaintBoundary`）。
- 列表：> 50 项用 `ListView.builder` / `SliverList`；图片传 `memCacheWidth`。
- **作品卡片**：统一用 `WorkCard`（masonry 场景）；卡片**无阴影**，用 `outlineVariant` α0.55 的
  1px 淡描边；圆角 12、标题 13sp；信息区顺序固定为「编号 + 日期同一行（编号左、日期右）→ 标题 →
  社团灰字（前置组/社团小图标，不用 pill）→ 其它 pill」；不展示评分/销量；封面不叠编号/日期徽章。
  **卡片标签 pill 在暗色模式必须与卡片拉开层次**：统一走 `AppSurfaces.pillTint` 提亮一档并加
  0.8dp `outlineVariant` 细描边（`AppSurfaces.pillBorder`），浅色模式保持无描边；禁止直接使用
  `surfaceContainerHighest` 充当暗色卡片上的标签底色（与卡片同色会融合）。
  **编号 + 日期元信息行必须使用 `_WorkCardMetaLine` 硬约束**：文字缩放封顶 **1.2×**
  （`MediaQuery.withClampedTextScaling`）、两段各占一半可用宽度、超宽时 `FittedBox(scaleDown)`
  等比缩小；**禁止**退回普通 `Row` + 无约束 `Text`（系统超大字号下会相撞 / 省略号截断）。
  该行必须保持单行 `softWrap: false`，号码贴左、日期贴右；回归测试见 `work_card_test.dart`（2.5× / 3.0× 字号 + 120dp 窄卡片 + 暗色标签对比度）。
- **设置页**：单页分组（账号与服务器 / 外观 / 播放 / 歌词 / 翻译 / 下载 / ASR /
  存储 / 关于）；每区 26dp 圆角图标标题 + 18dp 卡片 + 0.6dp 低对比分割线，
  行高统一、尽量无灰字说明。**宽选项（主题模式 / 主题色）必须标题一行、选项另起一行
  并 Wrap**（主题模式 ChoiceChip、主题色色点），禁止塞 `ListTile.trailing` 导致窄屏/大字体
  把标题挤成竖列。分组卡片不加重阴影；长说明优先缩短，不用 ellipsis 截断。
- **播放页结构**：封面页顶栏只保留退出/更多（**无标题**）；歌词页标题区**不含封面缩略图**，
  作品名（完整换行、不跑马灯）与曲目名（16-17sp、完整换行）两行属于歌词页内容，必须随歌词层
  一起左右切换；封面宽度在有无歌词时保持一致。
- **返回键 / 路由层级**：返回键只作用于当前最上层页面。根 Navigator 覆盖层（播放页 /
  全屏图片预览 / 根级弹层）先关闭；AppShell 内部 Navigator 页面逐级 `maybePop`（页面自己的
  `PopScope` 优先，如首页全屏搜索预选框）；非首页标签切回首页；首页再退出应用。**禁止**
  下层 Navigator / 下层页面抢先处理返回；页面内返回按钮只关闭该页面自身（播放页顶栏返回 /
  歌词关闭键显式 `pop` 根 Navigator 上的播放页）。播放页路由必须保持 `opaque: false`：
  否则页内跟手下滑尚未触发路由反向动画时，下层 AppShell 已被 Overlay 移出舞台，下滑
  露出的区域会变成黑屏；不得改回默认不透明路由。Android 预测式（渐进式）返回动画临时禁用：
  清单 `enableOnBackInvokedCallback="false"` 与主题 `ZoomPageTransitionsBuilder` 必须
  同时存在/恢复，禁止只改其中一处；详见 `lib/ui/navigation/app_back.dart`。
- **详情页结构**：只有返回/更多行常驻（浮层随滚动淡入 surface 背景，下方**不画分割线**）；封面、
  标题（16sp）、评分标签、操作行、文件列表都在同一滚动视图内。**点击作品标签必须走首页标准搜索
  结果页**（把标签作为搜索 token 提交，`AppServices.requestTagSearch`），禁止新增独立的「标签作品
  列表页」。
- **详情文件树**：分隔线缩进取相邻两行中**较浅层级**（线长取两行最长、能盖住上下两行）；文件夹行
  复用文件行的行距/对齐（前置文件夹图标垂直居中），**目录标题字重必须大于文件行**（目录 w600 /
  文件 w500，历史「目录更轻」的约定已反转）；文件夹图标与名称间距 **10dp**，每层缩进步长
  **30dp = 图标 20 + 间距 10**，保证子项标题与父文件夹名左对齐；副信息各项统一用 `·`
  分隔（字幕前也要有），合并字幕扩展名写作 `vtt`（不带前导点）；子文件夹概览使用**实心**
  `Icons.folder_rounded` 并排在最后；目录播放键用无外圈 `play_arrow`。目录展开 / 收起必须使用
  `SliverAnimatedList` 对新增 / 移除的连续行区间做 `SizeTransition + FadeTransition` 动画
  （180ms），**禁止**整表重建或瞬间展开（失去动画）；未变化的行不得重建，保留按需构建。
- **跑马灯（`MarqueeText`）**：停靠（停顿在起点）时必须**隐藏左侧渐隐**、仅保留右侧；默认停顿
  `pauseDuration` ≥ 3s；短文本不创建动画/渐隐；**任何状态下文字都必须裁切在控件内**（静态兜底
  同样套 `ClipRect`，动画未就绪时显示起点文本）；父级尺寸后置（首帧 0 宽/offstage）时必须重试
  测量并自动启动滚动，文本/样式/textScaler 变化需重测。因会重建 `AnimationController`，State 用
  `TickerProviderStateMixin`（不能用 SingleTicker 版本）。
- **资料库底部浮动切换**：底部常驻胶囊统一走 `GlassContainer.pill`（`AppGlass.pillSigma = 26` + 半透明着色 + 细描边，无阴影）；启用毛玻璃且未开启系统「减少动态效果」时保持 `BackdropFilter` 透视模糊，降级时回退至 `AppGlass.pillFallbackTint`；列表/网格底部留白与空态内边距由实测胶囊高度动态派生，使正常滚动内容可在不产生硬编码耦合的前提下自然浮现于胶囊之后。
- **图片翻译面板**：翻译结果必须与图片预览**并列同时展示**（`ImageTranslationPanel`）——竖屏
  图片在上 / 译文在下，横屏图片在左 / 译文在右；**禁止使用弹窗、BottomSheet 或任何遮挡图片的
  浮层**。展开 / 收起会改变 PageView 视口高度，需在帧末校准回当前页；切换图片时重建面板自动
  翻译当前页；译文区域独立滚动，图片仍须可缩放 / 拖动 / 翻页。
- **首页信息流**：默认排序固定为 asmr.one 的 **「最新收录」`order=create_date&sort=desc`**；排序选择统一使用
  `WorkSortField` / `WorkSortOption`（**每种字段只出现一行，右侧切换升序 / 降序**），禁止在首页 / 搜索 /
  分类页各造一套「字段下拉 + 升降序」控件，也禁止再同时列出「XX 顺序 / XX 倒序」两个重复项；随机排序
  必须带固定 `seed`（0–99）且不显示方向；「更好随机」只返回单条。
- **首页数据源**：信息流可切换 **最新作品 / 热门作品 / 推荐作品**（热门 = `POST /api/recommender/popular`，
  推荐 = `POST /api/recommender/recommend-for-user`），数据源与排序一起持久化（`AppSettings.homeFeedSource`）；
  **热门 / 推荐不再做成首页横向区块**，也不再有设置页「个性化推荐」开关。首页工具条**不再提供「仅字幕」**
  （搜索筛选面板的「仅中文字幕」保留）。「随心听」= `order=betterRandom` 取第一条作品并打开详情（失败回退 `random`）。
- **收藏 = 账号「我的评价」**：资料库收藏页由 `UserReviewsState` 直接走 `GET /api/review`（我的评价不带
  `filter`，进度范围带 `filter=marked|listening|listened|replay|postponed`）；排序映射为
  `updated_at` / `userRating` / `release` / `review_count` / `dl_count` / `nsfw asc`（全年龄新作）/
  `nsfw desc`（18禁新作），分页使用服务端返回的 `pagination`；UI 不得自行拼 `/api/review` 请求。
- **歌单 = 账号播放列表**：客户端「歌单」必须使用服务端 `/api/playlist/*`（`ServerPlaylistsState`：
  get-playlists / get-playlist-works / create / edit-metadata / delete / add/remove works /
  get-work-exist-status），与账号同步；系统歌单 `__SYS_PLAYLIST_MARKED/LIKED` 必须显示为
  「我标记的 / 我喜欢的」。**歌单是收藏页范围 chips 中的一项**（与我的评价 / 五个进度同一行），
  展示**原收藏页样式**（标题 + 下拉菜单切换 / 新建 / 重命名 / 删除 + 作品卡片流）；禁止把它放进
  资料库「播放列表」Tab。
- **播放列表 = 本地文件顺序表**：资料库「播放列表」Tab 保持原有「专门播放列表」管理样式
  （标题 + 新建按钮 + 可拖拽排序的列表卡片），只允许出现本地 `DedicatedPlaylist`；禁止在该页展示
  账号歌单或任何服务端播放列表。
- **收藏按钮语义**：详情页 / 播放页点击收藏 = **自动标记进度「在听」**（已在听则取消；有评分 / 评价文字时
  只清空进度、保留评价），**长按 = 加入账号播放列表 / 本地歌单**；禁止再把收藏按钮接回本地收藏夹。
- **评价 / 进度写接口**：评价面板保存使用整体覆盖语义（`putReview(..., replaceAll: true)`，评分 0 发送
  `null`）；增量场景保持 `replaceAll: false`，只发送非空字段，避免清掉用户已有评分 / 评论。
  进度枚举只有 `marked` / `listening` / `listened` / `replay` / `postponed`（五个进度 UI 保持原样）。
- **资料库作品列表**：收藏 / 账号播放列表详情 / 历史等**任何作品列表都必须使用 `WorkCard` masonry
  卡片流**（`WorkSliverGrid` / `WorkGrid`），禁止再为某个列表单独做特殊列表行样式。
- **专辑模式**：默认列表**不显示序号**；命名的专门播放列表保留序号；两种行高保持一致。
- 无障碍：图标按钮必须有 `tooltip`/`semanticLabel`；封面图提供语义描述；
  文本缩放 1.3× 不得溢出（用 `Flexible`/`FittedBox`/换行）。
- 国际化：新文案集中在模块顶部常量或 `l10n`（待接入），不得散落重复字符串。
- 图标：**应用内 UI 图标只允许 Flutter 内置 Material Icons**（禁止 SVG 图片/自定义图标字体，
  由 `test/icon_policy_test.dart` 守卫）；**应用启动图标**是例外（系统自适应图标，不是 UI 图标）：
  使用 Material Symbols，统一由 `tool/generate_icons.py` 生成（Android 自适应三层 +
  iOS / Windows / 商店主图），规范由 `test/launcher_icon_test.dart` 守卫；禁止手改生成的
  图标文件，改设计请改生成脚本并重跑。**启动图标配色固定为浅粉色背景 `#F8BBD0` + 白色图形**
  （白色 108dp 前景、66dp safe zone、monochrome 层与 iOS/Windows 同源保持不变）。

## 5. 数据访问

- 结构化数据：新增 DAO 方法，禁止在 state 里拼 SQL。
- **SQLite 打开/PRAGMA**：`AppDatabase` 的 `onConfigure` 必须经 `_applyPragma` 执行 PRAGMA
  （`execute` 失败时 `rawQuery` 兜底，仍失败只记录日志）。Android 14+ 会把
  `PRAGMA journal_mode = WAL` 判定为返回行的查询，直接 `execute` 会抛错并导致数据库打不开。
- 快照数据：`LocalJsonStore(scope)`，scope 全局唯一并在 `docs/DB_SCHEMA.md` 登记。
- 文件缓存：只通过 `AppPaths` 获取目录；临时文件用 `.part` + rename。
- 解析外部 JSON：边界处校验类型，禁止 `as Map` 直接强转（用 `is Map` + `from`）。
- **本地收藏缓存（兼容旧数据）**：`CollectionState` 的本地收藏仅用于历史数据 / 备份导入导出，
  不再作为收藏页数据源；旧的 `filter=marked` 云端同步代码保留为兼容逻辑，**新增收藏功能一律走
  `/api/review` 的进度写入**，禁止再扩展 `CollectionState` 收藏夹 UI。
- **翻译渠道**：文本渠道实现 `TranslationApi`（`translateText` / `translateLines` / `ping`），
  视觉渠道额外实现 `ImageTranslationApi`。免费无鉴权渠道（Bing / Index）不得要求 API Key；
  对接 Index-Translate 这类翻译模型时必须使用官方提示词模板、带 `User-Agent` 并显式关闭思考
  （`chat_template_kwargs.enable_thinking=false`）；失败一律回退原文，不向 UI 抛错。
- **图片翻译**：上传前按最长边 1600px 缩放 / 压缩（BMP/GIF 统一转 PNG），image URL 使用
  `data:<mime>;base64,...`；提示词必须约束「只输出文字译文、不描述画面、无文字输出
  `NO_TEXT`」；无文字标记在 UI 显示友好提示且禁用复制。图片缓存 key = 场景 + 语言 + 渠道模型
  尺寸 + 图片字节 sha256；切换模型尺寸后必须重新请求。
- **第三方 CDN 鉴权**：图片 / 资源与服务器不同源时**禁止携带服务器 token**；`KikoeruApi` 的
  Dio 拦截器通过 `extra['kikoe_skip_auth'] = true` 跳过注入（`fetchBytes` 已自动设置）。
- **ASR 歌词归属用主文件名**：`LyricKey.normalize`（去扩展名 + 小写 + 压缩空白）是 ASR
  LRC / SRT / `.asr.meta.json` / `.asr.raw.json.gz` 的唯一 key，`AsrJob.trackKey` 也保存该 key。
  **只去掉最后一个点之后、且落在 `audioExtensions` / `subtitleExtensions` 中的后缀**
  （`foo.bar.mp3` → `foo.bar`，不能切成 `foo`），且必须**幂等**：播放页按展示名、ASR 按
  文件名算出的 key 必须一致。
  **禁止**再用曲目 hash / `PlayableTrack.key` 作为 ASR 文件名或任务 key；读取旧数据必须走
  `LyricCache.migrateLegacyAsr`（hash 时代旧命名）或 `LyricCache.migrateAsrToken`
  （按磁盘 token 精确迁移，含中文 / 空格）迁移，启动时由 `AsrState` 完成，meta 内路径同步改写。
- **ASR 长句拆分**：生成后必须经过 `AsrLineSplitter`（字级时间戳优先，标点 / 间隔 / 行长兜底）；
  参数来自设置 `asrSplitLongLines` / `asrMaxLineChars`，拆分结果为空时必须回退句级边界。
  重新拆分（编辑页）用 `AsrLineSplitter.splitCues`，不得另写一套拆行逻辑。
- **原始数据保留**：自动保存时同时写 `.asr.raw.json.gz`（gzip，原始 API JSON 原样保留），
  `AsrLyricMeta.hasRaw` 与实际文件一致；编辑页 / 恢复原始必须基于该文件，不得丢弃。
- **导出 / 导入入口**：导出与编辑只在「ASR 任务（已完成列表）」与资料库右上角「字幕文件」
  提供，**播放页 / 生成面板不提供导出**。写文件统一走 `FileTransfer`（Android SAF 通道
  `kikoe/file_transfer`）；LRC / SRT 的 MIME 用 `application/octet-stream`，避免系统给文件名
  追加 `.txt`。桌面等无 SAF 平台导出兜底 `AppPaths.root/exports`，导入提示改用剪贴板。
- **生效音频范围**：`AsrLyricMeta.scopeTrackKeys` 为空 = 全部同主文件名音频生效（默认）；
  非空时只对列出的曲目 hash 生效。生成新的 ASR 不会自动清空已有范围限制；显式生成某音频时
  若范围受限需把该 trackKey 追加进范围。
- **WAV 压缩上传**：ASR 上传前对 `.wav` 走 `WavMp3Encoder.encodeInBackground`（isolate、
  进度、可取消）。压缩失败 / 输出比原文件大时回退上传原文件；不得在主 isolate 同步编码大文件。
- **字幕列表刷新**：`AsrState.refreshSubtitleEntries` 并发时复用同一 Future；导入 / 编辑 /
  删除 / 改范围后只 `_markEntriesDirty()`，由页面按需刷新，禁止在 mutation 里无条件重新扫描
  并覆盖调用方刚拿到的结果。

- **播放页弹层**：睡眠模式 / 播放标记 / 选择字幕统一使用 `lib/ui/player/player_sheet_style.dart` 的
  暗色玻璃底部弹层（透明 modal + 顶部圆角 22 + BackdropFilter 24 + 黑 0.78），不要在播放页再造
  全屏「沉浸式」子页面；用户可见的「定时关闭」一律叫「睡眠模式」。
- **文档翻译**：台本 / 文档整篇一次请求，禁止再做分块、字符截断或分段拼接；Index 渠道的
  `TranslationScene.document` 固定走 `Index-Nailong-2B`（262144 ctx、官方四方向模板、省略
  `max_tokens`），其它语向才回退 `Index-Translate-*` 通用提示词。
- **深目录缩进**：根目录项为 0 层；可见最深 ≤3 层用固定步长（文件夹图标宽 + 间距 30dp）；
  >3 层用相对步长 `3 × 固定步长 / 最深可见层`，最深处绝对缩进恒为 3 级固定缩进，且缩进变化需
  180ms 动画。分隔线缩进与行缩进同源，不得单独硬编码。
- **ASR 字幕翻译**：手动翻译必须整段一次发送（`TranslationController.translateLyricLines`
  → `WholeSegmentTranslationApi`），不要退回 20 行批；Index 方向可判定时用
  `Index-Nailong-2B` + 整段 JSON 提示词，失败才回退通用整段/逐行。结果按原 cue 下标
  回填，时间轴不变。
- **ASR 音频上传**：优先使用服务端公开跨域直链（`mediaDownloadUrl`，host 非 API origin、
  非私网/内网），直接写入百炼 `file_urls`；有同主文件名 MP3 时优先上传 MP3，即使原
  WAV 有直链；同源媒体因需 Authorization 不得直传，仍走下载/压缩/上传。
- **详情文件树副行**：音频行状态小图标（合并字幕、已有 ASR 字幕、已下载/下载中/失败）
  一律内联在副信息 `Wrap` 末尾，跟随文字换行，不单独贴右边缘；ASR 图标按
  `AsrState.hasGeneratedSubtitleFor(track)` 的生效范围显示。
- **ASR 歌词行**：拆分时只用 API 返回的强标点 / 静音间隔 / 长度；逗号、顿号等弱标点
  不能作为断点；每行末尾的 `。，、`（含 ASCII `,` `.`）必须去掉；默认单行最大长度 48
  加权单位，过短行应尽量合并；改动拆分规则时同步更新 `asr_line_splitter_test` 与
  `docs/QA.md`。
- **设置 / 档案 / 欢迎引导排版**：分区 = 图标标题 + 18dp 圆角 `Material` 卡片（`SettingsSectionCard`）+ 细分割线，状态用行尾值/控件表达；禁止再以带背景色的 `Container`/`DecoratedBox` 直接包裹 `ListTile`（会遮挡水波纹并触发框架断言）；卡片与 `StackedSettingRow` 标题文本须包 `Expanded` 防窄屏大字号溢出；删除大段灰色说明文字，不再新增带 `subtitle` 的长句解释。宽选项（主题模式 / 主题色 / 语言 / 渠道）必须标题一行、选项另起一行并允许 Wrap，禁止塞进 ListTile trailing。
- **API Key 与文本编辑弹窗**：LLM / ASR 等 API Key 弹窗使用普通文本输入（不要 `obscureText`），保证可粘贴；只有用户登录密码可以使用密码框。`showDialog` 内的 `TextEditingController` 必须由弹窗内部 `StatefulWidget` 拥有并在 `State.dispose()` 释放，严禁在 `await showDialog` 返回后立即 `dispose()`（退场动画仍会读取控制器）。渠道用户可见名称统一使用「Index」，不再出现「哔哩哔哩 / B站」。
- **版本号**：严格按 `docs/PROJECT_MANAGEMENT.md` 的 `MAJOR.MINOR.PATCH-alpha.N+BUILD`
  同步 `pubspec.yaml` 与 `AppInfo.version`；档案页脚等 UI 使用标准短版本
  `v<version>`，发布包名使用 `kikoe-<version>+<build>.apk`。

## 6. 测试

- 命名：`<模块>_test.dart`；用例描述用中文，说明「行为 + 条件」。
- 单元测试不联网：Dio 用 adapter 桩；数据用 `test/fixtures` 或 `TestData`。
- Widget 测试：`TestHarness` + fake 依赖；断言优先 `ValueKey`/语义，其次文案。
- Widget 测试不得依赖宿主机字体度量：`loadTestFonts()` 默认使用 `flutter_test` 内置字体，
  与 CI（ubuntu-latest）环境一致，无需双跑两套模式（本地截图排查可显式设置
  `KIKOE_TEST_LOAD_FONTS=1` 或 `KIKOE_TEST_FONT=<path>`）。布局断言用相对度量或
  加宽行面，不要按某个字体的绝对像素校准。
- 需要滚动到某个面板内的控件时，给面板滚动容器加 `ValueKey`，用
  `find.descendant` 定位它自己的 `Scrollable`；禁止 `find.byType(Scrollable).first/last`
  猜顺序（页面台下还有搜索框等横向 Scrollable）。
- 存储测试使用临时目录/内存数据库；不得读写用户真实目录。
- 每个修复 bug 的提交必须包含能在修复前失败的回归测试。

## 7. 代码评审检查单

- [ ] 依赖方向正确，无 UI → 数据库/文件系统直连
- [ ] 无新硬编码 Key/token/密码/绝对路径
- [ ] 新增状态有 `dispose`，监听器有 `removeListener`
- [ ] 异步路径处理了错误、取消与 `mounted`
- [ ] 新增表/文档 scope 已登记 schema 文档并考虑迁移
- [ ] `flutter analyze` 0 issue，`flutter test` 全绿
- [ ] CHANGELOG 已更新（用户可见变更）
