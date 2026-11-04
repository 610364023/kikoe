# 路线图与技术债（Alpha 0.1.0）

> 状态：`[x]` 已完成 · `[ ]` 待办 · 优先级 P0/P1/P2。
> 新任务必须注明验收标准；完成时更新本文件与 CHANGELOG。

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
      已拆至独立文件（3,129 → 2,360 行）；剩余：队列容器/标记/进度，位置/缓冲改用独立
      `ValueNotifier`，消除整页 4.5Hz 重建。
- [x] **P1 图片解码（部分）**：`WorkCover` 按显示宽度传 `memCacheWidth`，比例探测限制 512px；
      仍待：网格/缩略图切换 `thumbnail/sam` 尺寸。
- [ ] **P2 设计系统**：删除死代码（`CoverImage`、`HomeFeedState`、`AppColors.of` 等），
      统一 `AppRadius`/`AppSpacing`，清理 155 处 `Colors.*` 与 68 处硬编码圆角。
      （`cover_image.dart` 已删除；播放器主题已缓存）
- [ ] **P2 无障碍**：图标按钮 `semanticLabel`、封面语义、2× 字体缩放回归、
      对比度 ≥ 4.5:1。（作品封面与播放封面语义已完成）
- [ ] **P2 i18n**：接入 `gen_l10n`，至少抽出 String catalog；`locale` 不再锁死 zh_CN。
- [ ] **P2 导航**：所有 `MaterialPageRoute` 收口 `AppRoutes`；播放页去重 push。
      （播放页 `PopScope` 已补齐：返回先收标记/队列/歌词）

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
| 第三方服务（DeepSeek/百炼/Bing）不可控 | 功能受外部影响 | 降级/错误提示已有；补重试与配额提示 |
| 桌面无音频 | 桌面体验受限 | UI 明示「仅预览」 |
