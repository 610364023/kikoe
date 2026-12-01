# 项目管理与发布规范

> 适用：闭门开发阶段 · 从 **Alpha 0.1.0** 开始。维护者：项目负责人 / 发布 Agent。

## 1. 版本号

格式：`MAJOR.MINOR.PATCH-alpha.N+BUILD`

| 部分 | 规则 |
| --- | --- |
| MAJOR | 正式版前保持 `0` |
| MINOR | 功能里程碑递增（0.1.0 → 0.2.0） |
| PATCH | 修复版本递增 |
| `-alpha.N` | Alpha 阶段发布序号；`N` 从 1 开始 |
| `+BUILD` | 每次构建 +1（CI/本地发布包都递增，用于区分同版本不同产物） |

**唯一来源**：
- `pubspec.yaml` → `version: 0.1.0-alpha.12+12`（当前）
- `lib/core/constants.dart` → `AppInfo.version = '0.1.0-alpha.12'`（当前）
- 展示名：`AppInfo.releaseName = 'Alpha 0.1.0'`（与 `AppInfo.version` 的 `0.1.0` 对应）

`test/version_consistency_test.dart` 会强制校验；改版本必须同时改两处并写 CHANGELOG。
禁止在代码、README、构建脚本中硬编码其它版本号。

### 版本推进示例

| 场景 | 新版本 | 展示 |
| --- | --- | --- |
| 首个内部 Alpha | `0.1.0-alpha.1+1` | Alpha 0.1.0 |
| 同版本第二次构建 | `0.1.0-alpha.1+2` | Alpha 0.1.0 |
| 第一个 Alpha 修复版 | `0.1.0-alpha.2+1` | Alpha 0.1.0（alpha.2） |
| 功能里程碑 | `0.2.0-alpha.1+1` | Alpha 0.2.0 |
| 首个 Beta | `0.2.0-beta.1+1` | Beta 0.2.0 |

## 2. 分支与提交

- 主分支：`master`（闭门阶段允许直接提交，但必须保证基线绿）。
- 功能/修复分支：`feat/<scope>-<short>`、`fix/<scope>-<short>`；完成后合并回 `master`。
- 提交信息：Conventional Commits，如
  `fix(download): validate Content-Range before appending`。
- 禁止提交：构建产物、截图、密钥、`android/key.properties`、本机路径。
- 一个提交只做一件事；重构与功能分开。

## 3. 质量门禁（DoD）

任何合并/发布必须满足：

1. `flutter analyze --no-fatal-infos` → **0 error / 0 warning**（Flutter 3.50+ 迁移提示为 info）
2. `flutter test` → **全部通过**（当前 928 用例）
3. 新增/修改持久化 → 有迁移说明与测试
4. 用户可见变化 → `CHANGELOG.md` 已更新
5. 无新增密钥/token；日志不含敏感信息
6. 关键路径手工冒烟：启动 → 首页 → 搜索 → 详情 → 播放 → 歌词 → 下载 → 资料库 →
   设置 → 备份导入导出（Android 模拟器/真机）
7. **文档已实时更新**：`AGENTS.md` / `README.md` / `CHANGELOG.md` / `docs/QA.md`
   以及受影响的 docs；版本号、测试数、APK 文件名/SHA256 与当前产物一致。
   **文档未更新视为本轮未完成。**

## 4. 发布流程（Alpha）

```bash
# 0) 确认版本与 changelog
#    修改 pubspec.yaml + lib/core/constants.dart + CHANGELOG.md
flutter pub get

# 1) 质量门禁
flutter analyze
flutter test

# 2) 构建（禁止注入任何 API Key）
flutter build apk --release            # 产物：build/app/outputs/flutter-apk/
flutter build windows --release        # 可选桌面预览包

# 3) 归档
#    dist/kikoe-<version>+<build>.apk（dist/ 已 gitignore）
#    记录 SHA256、构建时间、Flutter 版本、对齐的 commit

# 4) 打标签（版本名，不含 build）
git tag -a v0.1.0-alpha.1 -m "Alpha 0.1.0 (build 1)"
```

发布包命名：`kikoe-0.1.0-alpha.12+12.apk`（当前示例；实际以版本表为准）。发布说明必须列出：
版本、构建号、日期、变更摘要、已知问题、签名指纹（正式签名时）。

### 签名

- 正式签名材料放在 `android/key.properties`（模板见 `android/key.properties.example`），
  与 keystore 一起放在仓库外；CI 通过 secrets 注入。
- 未提供 `key.properties` 时构建会退回 debug 签名，**只允许本地验证**，禁止对外分发。
- 更换签名密钥会导致无法覆盖安装，发布前必须固定并备份。

### GitHub Actions 发布

`.github/workflows/release.yml` 提供手动发布流水线（`workflow_dispatch`）：

1. 输入 `version`（不带 build 后缀，如 `0.1.0-alpha.7`）与 `build_number`（如 `7`）；
2. 流水线校验 `pubspec.yaml` 与 `AppInfo.version` 一致，执行 `flutter analyze` / `flutter test`；
3. 若存在 `ANDROID_KEYSTORE_BASE64` 等 secrets，则生成 `android/key.properties` 并正式签名；
   否则退回 debug 签名并在日志中告警（仅内部验证）；
4. 构建 Release APK，输出 SHA256 到 job summary，并上传 artifact（保留 14 天）。

正式发布仍以本地/受控环境构建为准；CI 产物用于验证与内部测试。

### GitHub Actions 自动 CD（APK）

`.github/workflows/cd.yml`：推送到 `master`（忽略 `docs/**` 与 `**.md`）或手动触发时，
自动装配 Flutter 3.50.1 + JDK 17，校验版本单一来源、执行 `flutter analyze --no-fatal-infos`，按可选
secrets 配置签名后 `flutter build apk --release`，并把 APK 与 SHA256 上传为 artifact
（保留 14 天，名称 `kikoe-<version>+<build>`）。测试门禁仍由 `ci.yml` 负责；未配置
签名 secrets 时为 debug 签名，仅限内部验证。

## 5. QA 与缺陷分级

| 级别 | 定义 | 处理时限 |
| --- | --- | --- |
| P0 | 启动失败/崩溃/数据丢失/安全泄漏 | 立即修复，阻塞发布 |
| P1 | 核心功能不可用（播放、下载、同步、搜索） | 当前迭代修复 |
| P2 | 明显体验问题/性能问题/错误文案 | 下个迭代 |
| P3 | 细节优化、文案、样式 | 有空处理 |

QA 记录写入 `docs/QA.md`（追加轮次小节），必须包含：环境、版本、用例、结果、截图路径
（截图仅本地，不入库）、已知问题。

## 6. 文档维护（每轮强制）

**每个会话、每一轮实际修改后必须实时更新文档，不能留到以后补。**
`AGENTS.md` 是 Agent 第一入口与强制契约（见其 §0.1 / §9）。

| 变更 | 必须更新 |
| --- | --- |
| 任何一轮 | `AGENTS.md`（快照/历史/规则）、`CHANGELOG.md`、`docs/QA.md` |
| 用户可见功能/界面/配置 | `README.md` |
| 版本/发布 | `pubspec.yaml` + `lib/core/constants.dart`、`CHANGELOG.md`、`docs/QA.md` |
| 表结构/文档 scope | `docs/DB_SCHEMA.md` |
| 分层/启动/数据流/模块 | `docs/ARCHITECTURE.md` |
| 规范/检查单/设计规则 | `AGENTS.md` / `docs/CONVENTIONS.md` |
| 已知债务/计划 | `docs/ROADMAP.md` |
| 接口/第三方服务行为 | `docs/kikoeru-api.md` / `docs/asmrone-*.md` / `docs/asr-nonrealtime-api.md` |

- 代码、测试、文档、版本、APK 记录必须同一提交完成；历史文档追加不删除。
- 文档与代码不一致时，以代码为准并在同一提交修正文档。
- 每轮在 `docs/QA.md` 追加轮次小节，并同步测试总数、APK 构建信息、设备验收与限制。

## 7. 备份与恢复

- 应用内「导出数据」由 `BackupService` 生成 schema v2 JSON，覆盖：收藏 / 歌单 / 历史 / 标记 / 设置。
- 导入为合并语义（去重、不删除现有数据）；**不导入** `serverUrl` 与任何凭据字段。
- **有意不导出**：下载清单与 ASR 任务。它们引用设备本地绝对路径（音频、字幕），换机后无效；
  需要迁移时重新下载/重新生成，避免产生指向不存在文件的“已完成”记录。
- 数据库文件位置：`<support>/kikoe/kikoe.db`；闭门阶段允许清库，但发布后必须提供迁移。
- 恢复流程：先升级应用（触发迁移），再导入 JSON；禁止手工替换数据库文件跨版本使用。
