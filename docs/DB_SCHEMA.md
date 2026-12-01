# 数据库 Schema（SQLite · v1）

> 当前应用版本：`0.1.0-alpha.12+12`（2026-11-24 核对；schemaVersion 仍为 **1**）。
> 实现：`lib/core/db/app_database.dart`；访问层：`lib/core/db/daos/`。
> 路径：`<应用支持目录>/kikoe/kikoe.db`（WAL 模式）。
> 文档更新契约见 [AGENTS.md](../AGENTS.md) §0.1；表/文档 scope 变更必须与代码同一提交更新本文。

## 1. 设计原则

1. **结构化数据用关系表**：收藏、历史、歌单、播放标记、搜索历史。
2. **不透明快照用 `documents` 表**：下载队列、ASR 任务、播放状态、文件树缓存、
   标签目录、翻译缓存等内部结构可能频繁变化的数据，避免把实现细节固化进 schema。
3. **只允许通过 DAO / `LocalJsonStore` 访问**：业务层不得持有 `Database` 做长事务。
4. **schema 只增不改**：任何变更 `schemaVersion + 1`，在 `_upgrade()` 中逐版本迁移；
   禁止直接改已发布版本的表定义。
5. **写操作必须可重入**：DAO 使用 `INSERT OR REPLACE` / 事务，保证重复调用幂等。

## 2. 关系表

### `favorites` — 收藏（本地 + 云端同步状态）
| 列 | 类型 | 说明 |
| --- | --- | --- |
| work_id | INTEGER PK | 作品 ID |
| work_json | TEXT | `Work.toJson()` 快照 |
| added_at | INTEGER | 收藏时间（ms） |
| cloud_rating | INTEGER? | 云端评分 |
| cloud_progress | TEXT? | marked / listening / listened / replay / postponed |
| cloud_updated_at | INTEGER? | 云端更新时间（ms） |
| cloud_synced | INTEGER | 0/1 |

### `history` — 播放历史（继续播放）
| 列 | 类型 | 说明 |
| --- | --- | --- |
| work_id | INTEGER PK | 每个作品仅保留最近一条 |
| work_json | TEXT | 作品快照 |
| track_key | TEXT | 曲目标识（`workId/fileId`） |
| track_title | TEXT | 曲目标题 |
| track_index / track_count | INTEGER | 队列位置 |
| position_ms / duration_ms | INTEGER | 进度与时长 |
| updated_at | INTEGER | 最后播放时间（ms），索引降序 |

### `playlists` / `playlist_items` — 本地歌单（收藏合集）
- `playlists(id PK, name, description, created_at, updated_at)`
- `playlist_items(playlist_id, work_id, position, work_json, PK(playlist_id, work_id))`
- 外键级联删除；`savePlaylist()` 在事务内替换整组条目。

### `dedicated_playlists` / `dedicated_playlist_items` — 专门播放列表（预留）
- 目前专门播放列表仍以 `documents` 快照存储（见第 3 节），表结构已就绪，
  迁移计划见 [ROADMAP](ROADMAP.md) 阶段 3。

### `markers` — 播放标记
| 列 | 说明 |
| --- | --- |
| id TEXT PK | UUID |
| work_id / work_title | 作品 |
| track_key / track_title | 曲目 |
| kind | point / segment |
| name | 用户命名 |
| start_ms / end_ms | 时间点/区间 |
| created_at | 创建时间 |

索引：`(work_id, track_key, start_ms)`。

### `search_history` — 搜索历史
`keyword TEXT PK, created_at INTEGER, result_count INTEGER?`，最多保留设置项
`searchHistoryLimit`（默认 20）条；写入时整表替换。

## 3. 文档表 `documents`

`scope TEXT PRIMARY KEY, json TEXT, updated_at INTEGER`。

| scope | 写入方 | 内容 |
| --- | --- | --- |
| `downloads_index` | `DownloadsState` | 下载任务队列快照 |
| `download.manifest.<workId>` | `DownloadManifestStore` | 作品已下载文件清单 |
| `asr_tasks` | `AsrTaskStore` | ASR 任务列表（不含音频/字幕正文） |
| `playback_state` | `KikoPlaybackController` | 队列、索引、位置、模式 |
| `audio_channel_preferences` | `AudioChannelStore` | 按文件（`workId/trackKey`）记录声道合并开关 |
| `persistent_playlist` | `PersistentPlaylistStore` | 播放过的文件记录 |
| `dedicated_playlists` | `DedicatedPlaylistStore` | 专门播放列表（待关系化） |
| `work_track_cache` | `WorkTrackCache` | 作品文件树缓存（7 天 TTL） |
| `tag_catalog` | `TagCatalog` | 标签/社团/声优联想目录（7 天 TTL；文档内 `v: 2` 表示展示名按用户语言解析，旧版本自动失效重拉） |
| `translation_cache` | `TranslationCache` | 翻译结果缓存 |
| `translation_settings` | `TranslationSettings` | 逐场景渠道与参数 |
| `collection_meta` | `CollectionState` | 云端同步时间等元信息 |
| `search_history` 旧数据 | 已迁移 | 仅兼容读取（v1 起写入关系表） |

新增 document scope 时必须：
1. 在本表登记；
2. 在 `LocalJsonStore(scope)` 使用**全局唯一**字符串；
3. 需要跨版本兼容时在文档内自带 `version` 字段并在读取处做迁移。

## 4. DAO 约定

| DAO | 职责 |
| --- | --- |
| `CollectionDao` | 收藏 / 历史 / 歌单的读写 |
| `MarkerDao` | 标记的读写 |
| `SearchHistoryDao` | 搜索历史整表替换 |

- 所有方法 `Future`，不得在 UI 线程做长事务；批量写入用 `batch`。
- 读取失败由 DAO 抛异常，状态层降级为空数据并打日志；**不得**返回半成品对象。
- 写失败由状态层捕获并 `debugPrint`，内存状态保持（下次写入自然重试）。

## 5. 迁移流程（必须遵守）

1. 修改 `AppDatabase.schemaVersion`。
2. 在 `_createSchema` 之外新增 `_upgrade` 分支（`if (oldVersion < N) { ... }`）。
3. 更新本文件与 `CHANGELOG.md`。
4. 增加迁移测试（使用临时目录构造旧版本数据库 → 打开 → 断言数据）。

Alpha 阶段允许清库重建，但**发布后的正式版本禁止**丢失用户数据；如确需重置，
必须提供导出/导入路径并在发布说明中声明。

## 6. 已知限制 / 后续

- `documents` 中的下载队列仍是整表 JSON，完成度高但增量更新不足；
- 专门播放列表、下载任务、ASR 任务计划迁移为关系表（ROADMAP 阶段 3）；
- 无全文索引；标签联想仍为内存扫描（14k 条上限）。
