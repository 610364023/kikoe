# 路线图与技术债（Alpha 0.1.0-alpha.12）

> 状态：`[x]` 已完成 · `[ ]` 待办 · 优先级 P0/P1/P2。
> 新任务必须注明验收标准；完成时更新本文件、`AGENTS.md`、`CHANGELOG.md` 与
> `docs/QA.md`（每轮实时更新，不能后补）。

## 当前版本状态（2026-12-01）

- [x] 新增 5 步欢迎引导页（`WelcomePage`：登录主框前置+服务器置于下方 / 外观与隐私 / 播放与下载 / AI 翻译 / ASR 歌词独立分页与功能说明），升级老用户自动跳过，「设置 → 关于 → 欢迎引导」支持重开。
- [x] 首页搜索/排序/收藏歌单/卡片流对齐 asmr.one。
- [x] 详情原始树自适应缩进、ASR/下载副行状态图标、社团/声优搜索。
- [x] 设置/档案重做，睡眠模式/播放标记玻璃弹层，队列切换动画。
- [x] ASR 长句拆分新规则、整段字幕翻译、ASR 直链/同主文件名 MP3 上传。
- [x] 文档翻译 Nailong、图片翻译面板清理。
- [x] API Key 可粘贴、Index 文案、主题选项换行、搜索提示、档案 Endpoint。
- [x] 版本规范到 `0.1.0-alpha.12+12`；返回键层级统一（`app_back.dart`）+ 临时禁用预测式返回动画；Android 16 / API 36 模拟器手势返回逐级验收 + alpha.11 A/B 复现对照通过（当时 71 文件 / 915 用例，见 `QA.md`）。
- [x] UI 布局、性能与一致性专项优化：播放进度/缓冲/下拉位移拆分 `ValueNotifier`、`MiniPlayer` 移除 `IntrinsicHeight`、底栏移除无效模糊、统一 `AppGlass` 与「毛玻璃效果」降级开关、`RepaintBoundary` 隔离、`WorkGrid` 父约束分列、可变高度与 1.8× 适配、`CollectionPage` 实测胶囊留白与死代码清理；当前 72 文件 / 928 用例双字体全绿（见 `QA.md`）。
- [x] 播放页下滑黑屏修复：`AppRoutes.player` 路由 `opaque: false`，页内跟手下滑时下层 AppShell 保持渲染；未重新打包 APK。
- [ ] 仍缺：`integration_test` 端到端、iOS 真机、播放器巨型文件继续拆分；
      **恢复 Android 预测式返回动画**（需先完成嵌套 Navigator 手势目标路由处理，
      并在 Android 16 设备复验）。


## 阶段 0 — 基线与存储（本次迭代，Alpha 0.1.0-alpha.1）

- [x] **P0 启动阻塞**：`auth.initialize()` 移到首帧后，8s 超时降级匿名。
- [x] **P0 列表卡 loading**：`WorkListController.updateQuery` 放弃在途请求并复位状态。
- [x] **P0 存储迁移**：全部 JSON 文件存储 → SQLite（文档表 + 关系表 + DAO）。
- [x] **P0 退出丢数据**：`LocalJsonStore.dispose()` 先 flush；后台时 flush 设置/下载索引。
- [x] **P0 搜索历史写反**：改为 DAO 整表替换。
- [x] **P0 续传损坏**：206 校验 `Content-Range.start`，不一致清理重下。
- [x] **P0 401 重试无上限**：单请求最多重试一次，并发 401 共享一次刷新。
- [x] **P0 版本管理**：`0.1.0-alpha.1+1`，单一来源 + 一致性测试。
- [x] **P0 Release 签名**：key.properties 注入 + R8/shrink + proguard 规则。
- [x] **P0 Agent 规范**：AGENTS.md / ARCHITECTURE / CONVENTIONS / DB_SCHEMA /
      PROJECT_MANAGEMENT / ROADMAP。
- [x] **P1 CI**：GitHub Actions（analyze + test）。

## 阶段 1 — 可靠性（Alpha 0.1.0-alpha.2）

- [x] **P0 下载 manifest 并发**：按 workId 串行「读-改-写」；并发完成合并条目。
      验收：3 曲目并发完成的回归用例通过（`downloads_engine_test`）。
- [x] **P0 重启恢复删除文件**：尺寸不符改为隔离为 `.corrupt-<ts>`；`.part` 满时收尾并补写 manifest。
- [x] **P1 下载清理（部分）**：失败任务删除记录时清理 `.part`；启动扫描 `.part/.tmp` 仍待做。
- [x] **P1 下载配额**：`downloadLimitMb` 设置 + 下载前按目录占用预检，超限任务失败并提示。
- [x] **P1 仅 Wi-Fi 下载**：`wifiOnlyDownloads` + `connectivity_plus` 检测；移动网络下任务停止并提示；
      Wi-Fi/以太网恢复后仅自动重试被网络限制的任务。
- [x] **P1 启动临时文件清理**：清理无任务引用的陈旧 `.part` 与过期 manifest `.tmp`。
- [x] **P1 ASR 轮询**：6h 总超时、连续错误上限 5、指数退避 2s→60s；取消按 job 模型判断；
      **失败/取消后复用 taskId 续轮询**；落盘后校验 LRC/SRT 文件存在。
- [x] **P1 播放完成判定**：用完成事件前的播放意图；模拟模式重播先归零；删曲历史归属修复；
      新增 `player_controller_sim_test`（连播/重播/删曲）。
- [x] **P1 token 泄漏面**：token 退出 URL；同源才带 `Authorization`（`authHeadersFor`）；
      封面/字幕/播放/下载/通知栏统一改造。
- [x] **P1 收藏同步**：分页上限 200 页（约 1 万条）；本地→云端回传评分。


## 阶段 2 — 体验与规范（Alpha 0.2.0）

- [ ] **P1 播放页拆分（进行中）**：拖动覆盖层、队列单行、队列列表、封面区、译名文本、歌词预览
      已拆至独立文件（3,129 → 2,288 行）；位置 / 缓冲已改用独立 `ValueListenable`，下滑
      手势改用独立 `ValueNotifier`，`MiniPlayer` 已移除 `IntrinsicHeight`，消除了 4.5Hz 与
      逐帧拖动全树重建；剩余：队列容器 / 标记 / 进度条继续拆分为独立组件文件。
- [x] **P1 图片解码（部分）**：`WorkCover` 按显示宽度传 `memCacheWidth`，比例探测限制 512px；
      仍待：网格/缩略图切换 `thumbnail/sam` 尺寸。
- [ ] **P2 设计系统**：删除死代码（`CoverImage`、`HomeFeedState`、`AppColors.of`、
      `CategoryListPage`、`WorkLayout`/`WorkLayoutToggle`/`WorkRail`、`AppSpacing.radius*`
      等已清理），统一 `AppRadius`/`AppGlass`/`AppSpacing`，继续收敛剩余硬编码圆角与 `Colors.*`。
      （`cover_image.dart` 已删除；播放器主题已缓存；封面左右滑实验手势已移入 `CoverScrubHost`）
- [ ] **P2 无障碍**：图标按钮 `semanticLabel`、封面语义、2× 字体缩放回归、
      对比度 ≥ 4.5:1。（作品封面与播放封面语义已完成）
- [ ] **P2 i18n**：接入 `gen_l10n`，至少抽出 String catalog；`locale` 不再锁死 zh_CN。
- [ ] **P2 导航**：所有 `MaterialPageRoute` 收口 `AppRoutes`；播放页去重 push。
      （播放页 `PopScope` 已补齐：返回先收队列/歌词；返回键层级已统一到 `app_back.dart`）
- [ ] **P1 恢复预测式返回动画**：完成嵌套 Navigator 的预测式手势目标路由处理后，
      移除 `AndroidManifest` 的 `enableOnBackInvokedCallback="false"` 并恢复
      `PredictiveBackPageTransitionsBuilder`；验收：Android 16 设备上播放页 /
      图片预览 / 内部页面返回均只作用于顶层页面，预测动画正确预览下层页面。

## 阶段 3 — 数据与测试（Beta 前）

- [ ] **P1 文档表关系化**：专门播放列表、下载任务、ASR 任务迁移为关系表；
      `documents` 仅保留真正不透明的快照。
- [x] **P1 备份完整**：收藏/歌单/历史/标记/设置纳入 schema v2；导入合并去重、跳过凭据。
- [x] **P2 备份边界（决策）**：下载清单与 ASR 任务**有意不导出**（引用设备本地绝对路径，
      换机无效），已在 `docs/PROJECT_MANAGEMENT.md` §7 记录理由。
- [ ] **P1 测试盲区（大部分已补）**：下载引擎/ASR 轮询/播放控制器/DB 迁移/`AppServices`
      真实装配均有回归；剩余：`integration_test`（登录 → 播放 → 后台 → 下载）。
- [ ] **P2 性能基线**：启动到首帧、列表滚动、播放页帧率；建立可回归的指标。
- [x] **P2 发布自动化**：`.github/workflows/release.yml` 手动触发；版本一致性、analyze/test、
      可选签名 secrets、APK + SHA256 artifact。正式分发仍需配置签名密钥。

## 阶段 4 — 正式化

- [ ] iOS 真机验证（后台音频、ATS、本地网络权限、通知）。
- [ ] 崩溃上报与隐私说明（可选，需遵守闭门阶段约束）。
- [ ] 更新检查与强制升级策略。
- [ ] 首个 Beta / 正式版（退出 alpha 后缀）。

## 已知风险登记

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| 无集成测试 | 回归靠手工 | 阶段 3 引入 integration_test |
| 播放器/控制器巨型文件 | 改动风险高、评审困难 | 阶段 2 拆分，新增逻辑禁止写入 |
| 文档快照与关系表并存 | 查询/迁移复杂 | 阶段 3 收敛 |
| 第三方服务（LLM/百炼/Bing/Index）不可控 | 功能受外部影响 | 降级/回退已有；补重试、配额与状态提示 |
| Index Nailong 仅支持部分语向、长字幕受输出 token 限制 | 长字幕/其他语向翻译质量受限 | 方向检测 + 通用整段/逐行回退；后续按需分块上下文策略 |
| ASR 公开直链 CDN 对阿里云出口不可达 | 直链任务提交后失败，不自动二次上传 | 识别失败提示重试；后续可加提交后失败自动转上传 |
| 桌面无音频 | 桌面体验受限 | UI 明示「仅预览」 |
