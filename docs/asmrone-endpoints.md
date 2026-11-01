# ASMR One API 端点调研（Flutter 客户端实现参考）

> 调研时间：2026-10-31（Asia/Shanghai）
> 验证主机：`https://api.asmr.one`（另有 `api.asmr-200.com` 等镜像）
> 证据标记：
> - **[实测]**：本次用 curl / PowerShell 对线上 API 实际请求验证（匿名或 guest JWT）
> - **[客户端源码验证]**：来自官方前端 bundle 或真实开源客户端源码
> - **[推测]**：基于代码/响应推断，未直接验证
>
> 说明：本文不包含任何真实账号密码或完整 Token；guest JWT 仅用于临时探测，值未写入。

---

## 0. 结论速览（TL;DR）

1. **音轨列表端点就是 `GET /api/tracks/{workId}?v=2`**，返回一个**树形数组**（不是对象），节点 `type` 为 `folder` / `audio` / `image` / `text`。[实测]
2. **每个文件节点自带 `mediaStreamUrl` 与 `mediaDownloadUrl` 绝对 URL**；音频节点的 `mediaStreamUrl` 直接指向 CDN（`raw.kiko-play-niptan.one`），**匿名可播、支持 Range/206**；`mediaDownloadUrl` 为 CDN 直链。[实测]
3. **兜底流地址可用 `$base/api/media/stream/{hash}?token=$token`**，`hash` 形如 `"{workId}/{fileId}"`；该端点返回 `302` 跳到带 `verify=` 签名的 CDN URL。下载同理：`/api/media/download/{hash}`。[实测 + 客户端源码验证]
4. **字幕没有独立的"字幕 API"**：字幕是轨迹树里 `type == "text"` 的节点（扩展名 `.vtt` / `.lrc` / `.srt` / `.ass`，asmr.one 线上实测还有 `.txt`），内容通过该节点的 `mediaDownloadUrl`（CDN）或 `mediaStreamUrl`（`api.asmr.one/api/media/stream/{workId}/{fileId}`）取回，返回的是**纯文本**（VTT/LRC 原文），**匿名可取**。[实测]
5. **没有"秒级播放进度/续播位置"接口**。进度只有 `PUT /api/review` 里的 `progress` 状态枚举：`marked | listening | listened | replay | postponed`；续播位置只能客户端本地存。[实测 + 客户端源码验证]
6. **浏览、搜索、详情、播放、取字幕全部可匿名完成**；需要 Token 的只有 review / playlist / recommender 等个性化读写（review、playlist 实测 401）。[实测]
7. 官方前端默认 API 主机是 **`https://api.asmr-200.com`**（代码里 `latest`），并内置 `api.asmr.one`(original)、`api.asmr-100.com`、`api.asmr-300.com` 镜像切换；本调研默认用 `https://api.asmr.one`。建议客户端做成**可配置 Base URL + 镜像回退**。[客户端源码验证]

---

## 1. 信息来源与方法

### 1.1 官方前端 bundle（最重要）

- 线上站点 `https://www.asmr.one/` 是 Quasar（Vue2）+ Kikoeru 后端风格的应用，页面入口：
  - `/js/app.c5f7e7ac.js`（292 KB，主 bundle：路由、axios 封装、API 路径）
  - `/js/vendor.b6ff9b6a.js`（2.0 MB，依赖）
  - `/js/chunk-common.4dfcadbf.js`（播放列表等公共 API）
  - `/js/23.31a3dca2.js`（播放列表页 API：get-playlist-works 等）
  - `/js/24.628077f2.js`（播放列表列表页）
  - `/js/1.41f6f8cc.js`（收藏/评论页，导出到播放列表 API）
  - `/js/3.ed0c4ba9.js`（字幕解码相关依赖）
  - `/js/16.53716216.js`（字幕搜索页，纯浏览器端 IndexedDB，不是服务端 API）
- 抓取日期：2026-10-31；文件指纹以文件名中的 hash 为准（站点重新发版后文件名会变）。

> **关于 npm 包 `asmr-one-dist-alt@0.6.0-rc.4-1208-g7fc0f47`**：
> 该版本在 `registry.npmjs.org`、`registry.npmmirror.com`、unpkg、jsdelivr 上均 404；registry 上该包最新版为 `0.6.0-rc.4-1198-g87ec621`（2025-11 之后未再发布）。因此改为直接分析**线上生产 bundle**（同一套 Quasar 应用，版本更新），结论等价且更新。

### 1.2 真实开源客户端源码

| 项目 | 语言 | 关键文件 | 主要佐证内容 |
|---|---|---|---|
| `kmou424/asmrone-api` | Kotlin/ktor | `module/AuthClient.kt`、`module/WorkRepoClient.kt`、`constant/WorkRepoConst.kt`、`util/RequestUtil.kt`、`data/work/WorkInfo.kt` | Bearer 认证、`/api/works` 参数、收藏(=review)参数、progress 枚举、work 字段 |
| `slqy123/ASMRManager` | Python | `spider/asmrapi.py`、`spider/auth.py`、`spider/downloader.py`、`common/types.py`、`spider/interface.py` | `tracks/{id}?v=2`、Bearer、track 字段、`mediaDownloadUrl`、播放列表/评论/校验接口、PROGRESS/PRIVACY 枚举 |
| `tkgs0/asmr-spider` | Python | `asmr_spider/spider.py` | `tracks/{id}`（不带 v）、`mediaDownloadUrl`、`duration`/`size` 字段 |
| `takoyune/asmr.one-downloader` | Python | `main/network.py`、`main/models.py`、`main/constants.py` | `/api/workInfo/{id}` 旧接口、`/api/tracks/{id}?v=2`、镜像列表 |
| `fireinrain/asmr-downloader` | Go | `spider/spider.go`、`model/model.go`、`config/config.go` | track JSON struct（含 `hash`/`workTitle`/`mediaStreamUrl`/`mediaDownloadUrl`）、Bearer、域名发现逻辑 |
| `nortonandrews/kikoeru`（上游历史项目） | JS | `src/server/routes.js`、`src/server/filesystem/utils.js` | `hash = "{id}/{index}"` 的来源；track/subtitle 概念的出处（**仅作血统参考，非 asmr.one 当前实现**） |

### 1.3 线上实测

- 匿名 curl；以及 guest JWT（`POST /api/auth/me`，body `{"name":"guest","password":"guest"}`）。
- guest Token：JWT（HS256），payload 形如
  `{"iss":"https://asmr.one","sub":"guest","aud":"https://asmr.one/api","name":"guest","group":"user","iat":...,"exp":...}`，
  长度 259 字符，`exp - iat = 31536000`（365 天）。[实测]
- **注意**：`guest` 是公共共享账号（其收藏/播放列表里已有数千条他人数据，`guest` 的 `__SYS_PLAYLIST_MARKED` 有 2316 项）。生产客户端不要自动登录 guest，也不要依赖 guest 的个性化数据。

---

## 2. 基础约定

### 2.1 Base URL 与镜像

- API 根：`https://api.asmr.one`，所有 REST 路径都以 **`/api/`** 开头。
- 官方前端内置候选（`app.c5f7e7ac.js` 中 `dd5d` 模块）[客户端源码验证]：

| key | URL | 前端默认 |
|---|---|---|
| `latest` | `https://api.asmr-200.com` | 是（未手动选择时） |
| `original` | `https://api.asmr.one` | 否 |
| `mirror-100` | `https://api.asmr-100.com` | 否 |
| `mirror-200` | `https://api.asmr-200.com` | 否 |
| `mirror-300` | `https://api.asmr-300.com` | 否 |

- 前端/客户端用 `GET /api/health`（或 `/api/health?cache=false`）做延迟探测选镜像。[实测：返回 `OK`，200] [客户端源码验证：延迟测试路径]

### 2.2 认证

| 操作 | 请求 | 说明 |
|---|---|---|
| 登录 | `POST /api/auth/me`，JSON `{"name":"...","password":"..."}` | 返回 `{"token":"<JWT>","user":{...}}`；密码错误 `401 {"error":"用户名或密码错误."}` [实测] |
| 校验 Token | `GET /api/auth/me` + `Authorization: Bearer <token>` | 返回 `{"user":{...},"auth":true,"reg":true}`；无 Token 返回 `{"user":{"loggedIn":false},"auth":true,"reg":true}`（200，不报错）[实测] |
| 注册 | `POST /api/auth/reg`，JSON `{"name","password"}` | 返回 `{"token","user"}` [客户端源码验证，未实测] |

**Token 传递方式：**

1. 默认：请求头 `Authorization: Bearer <token>`（官方前端 axios 拦截器、ASMRManager、Go 客户端均如此）。[客户端源码验证]
2. 媒体 URL 额外允许 query：`?token=<token>`（官方前端生成 media URL 时固定拼接）；[客户端源码验证]
3. 媒体端点**实际上不校验 Token**：匿名、`?token=`、`Authorization`、甚至伪造 token 都返回相同的 302/200。[实测]
4. 服务端 CORS 允许的请求头里包含 `authorization` 和 `token`，说明也接受 `token:` 头，但无需使用。[实测]

**Token 生命周期：**

- 解析 JWT payload 的 `exp`（base64url 解码第二段）即可判断过期；guest 为 365 天，正式账号以服务端返回为准。[实测]
- 建议提前 1 天刷新：重新 `POST /api/auth/me`。
- 401 响应体：`{"error":"No authorization token was found"}`（无 token）、`{"error":"jwt malformed"}`（token 非法）。[实测]

**认证矩阵（哪些端点必须 Token）：**

| 端点类别 | 匿名结果 |
|---|---|
| `/api/works`、`/api/work/{id}`、`/api/workInfo/{id}`、`/api/tracks/{id}`、`/api/search/*`、`/api/tags/`、`/api/circles/`、`/api/vas/`、`/api/cover/*`、`/api/media/*`、`/api/health` | **200，可匿名** [实测] |
| `/api/review`（GET/PUT/DELETE） | **401** `{"error":"No authorization token was found"}` [实测] |
| `/api/playlist/*`（全部） | **401** [实测] |
| `/api/auth/me` GET | 200，返回 `loggedIn:false` [实测] |
| `/api/oembed.json`、`/api/player.js` | **401**（视频播放器嵌入用，非核心）[实测] |
| `/api/recommender/popular`、`/api/recommender/recommend-for-user` | **200，可匿名**（但推荐质量依赖 `recommenderUuid`）[实测] |

### 2.3 响应与错误约定

- JSON 响应 `Content-Type: application/json; charset=utf-8`；封面/媒体为二进制。
- 错误体两种形式 [实测]：
  ```json
  {"error": "No authorization token was found"}
  {"errors":[{"value":"RJ01707990","msg":"Invalid value","param":"id","location":"params"}],"error":"id: Invalid value"}
  ```
- 常见状态码 [实测]：
  - `400`：路径 id 非数字（例如传 `RJ01707990` 给 `/api/work/`、`/api/tracks/` 都是 400）
  - `401`：无/错 Token、密码错误
  - `404`：作品不存在时 `{"error":"未找到该音声"}`；封面不存在时仍返回 404 + 默认占位 JPEG（约 20 KB）
  - `429`：限流（客户端源码中有退避重试逻辑；服务端未实测触发）
- **分页字段不统一（重要）** [实测]：
  - works / search / review 列表：`pagination = {"currentPage":1,"pageSize":20,"totalCount":N}`
  - playlist 列表 / playlist 内作品：`pagination = {"page":1,"pageSize":12,"totalCount":N}`
- 热门列表等响应可能与查询参数名不同，解析模型要宽容、忽略未知字段。

---

## 3. 端点总表

> 下表路径均相对 `https://api.asmr.one`。认证列：`无`=匿名可用；`Bearer`=必须登录 Token；`可选`=带不带 Token 都可用（带 token 时个性化字段会填充）。

### 3.1 认证

| 方法 | 路径 | 参数 / 请求体 | 认证 | 用途 | 证据 |
|---|---|---|---|---|---|
| POST | `/api/auth/me` | body `{name,password}` | 无 | 登录，返回 `{token,user}`；`user` 含 `recommenderUuid` | [实测] |
| GET | `/api/auth/me` | — | 可选 | 校验 Token / 获取当前用户 | [实测] |
| POST | `/api/auth/reg` | body `{name,password}` | 无 | 注册，返回 `{token,user}` | [客户端源码验证] |

`user` 对象形如：`{"loggedIn":true,"name":"guest","group":"user","email":null,"recommenderUuid":"<uuid>"}`。[实测]

### 3.2 作品列表 / 搜索 / 详情

| 方法 | 路径 | 参数 / 请求体 | 认证 | 用途 | 证据 |
|---|---|---|---|---|---|
| GET | `/api/works` | query：`order`、`sort`、`page`、`pageSize`、`seed`、`subtitle`(0/1)、`withPlaylistStatus[]` | 无 | 作品列表/排行/随机 | [实测] |
| POST | `/api/works` | body：同上 + `localSubtitledWorks[]`、`withPlaylistStatus[]` | 无 | 复杂列表（筛选/本地字幕过滤） | [实测] |
| GET | `/api/search/{keyword}` | query：`order`、`sort`、`page`、`pageSize`、`seed`、`subtitle`、`includeTranslationWorks`、`withPlaylistStatus[]` | 无 | 关键词/标签 DSL 搜索，`keyword` 需整段 URL 编码 | [实测] |
| POST | `/api/search/` | body `{keyword,order,sort,page,pageSize,seed,subtitle,localSubtitledWorks,includeTranslationWorks,withPlaylistStatus}` | 无 | 长关键词/复杂过滤时使用 | [实测] |
| GET | `/api/work/{id}` | 可选 query `withPlaylistStatus[]` | 无 | 作品详情（数字 id） | [实测] |
| GET | `/api/workInfo/{id}` | — | 无 | **旧版详情**，字段 = 详情去掉 `userRating/review_text/progress/updated_at/user_name` | [实测] |

**`/api/works` 重要参数：**

- `order` 取值（来自前端 + kmou424 常量）[客户端源码验证]：
  `create_date`、`release`、`rating`、`dl_count`、`price`、`rate_average_2dp`、`review_count`、`id`、`nsfw`、`random`、`betterRandom`（首页"更好的随机"）。
- `sort`：`asc` / `desc`。
- `page`：从 1 开始；`pageSize`：服务端不强制小值（实测 100、500 都返回，但建议 20~50；500 条约 2.3 MB）。
- `seed`：`order=random/betterRandom` 时用于固定随机种子。
- `subtitle`：`0`=不限，`1`=只看有字幕（前端 `Subtitle.YES/NO`）。
- `withPlaylistStatus[]`：可重复 query 参数，传播放列表 UUID；返回的每个 work 会多一个 `playlistStatus: {"<playlistId>": bool}` 字段。[实测：必须用 `withPlaylistStatus[]=` 数组格式，直接 `withPlaylistStatus=` 会 400]

**搜索 DSL（关键词内嵌过滤器，空格分隔）** [客户端源码验证]：

```
$tag:耳かき$  $-tag:睡眠$  $va:恋鈴桃歌$  $circle:无糖可乐$  $age:adult$
$lang:JPN$  $-lang:CHI_HANS$  $rate:3$  $-rate:4$  $sell:100$  $-sell:1000$
$price:0$  $duration:10$  ...
```

- `$-xxx:` 前缀表示排除。
- 纯文本部分即普通关键词。
- 中文/日文与 `$`、`:` 都要编码；前端在关键词长度 > 500 或带本地字幕过滤时改用 POST。

**列表排序注意**：`order=rating` 是"我的评分"，匿名时无意义。[推测]

### 3.3 音轨 / 媒体 / 封面

| 方法 | 路径 | 参数 | 认证 | 用途 | 证据 |
|---|---|---|---|---|---|
| GET | `/api/tracks/{id}` | query `v=2`（服务端实测忽略该参数） | 无 | **音轨树**（核心端点） | [实测] |
| GET | `/api/cover/{workId}.jpg` | query `type=main` / `sam` / `240x240` | 无 | 封面图；`main`≈60KB、`sam`≈4KB、`240x240`≈15KB | [实测] |
| GET | `/api/media/stream/{workId}/{fileId}` | 可选 `?token=`；可选 `action=download` | 可选 | 音频/文本流，302 → CDN 签名 URL | [实测] |
| GET | `/api/media/download/{workId}/{fileId}` | 可选 `?token=`；前端会加 `action=download` | 可选 | 下载（302 → CDN，`Content-Disposition: attachment`） | [实测] |
| POST | `/api/media/verify-workfile-hash` | body `{fileId, hash: xxh128hex, UA, processorName:"Native"}` | Bearer | 校验本地已下载文件完整性，返回 `{result: bool}` | [客户端源码验证] |

### 3.4 播放进度 / 评分 / 评论（review）

| 方法 | 路径 | 参数 / 请求体 | 认证 | 用途 | 证据 |
|---|---|---|---|---|---|
| GET | `/api/review` | query `order`、`sort`、`page`、`pageSize`、`filter` | Bearer | 我的评论/进度列表（收藏页"我的进度"） | [实测] |
| PUT | `/api/review` | body `{work_id, rating, review_text, progress}` | Bearer | 写评分(0~5 或 null)/评论/进度状态 | [客户端源码验证 ×2] |
| DELETE | `/api/review?work_id={id}` | query `work_id` | Bearer | 删除我的评论/评分/进度 | [客户端源码验证] |
| POST | `/api/review/export-review-works-to-playlist` | body `{type, playlistID}` | Bearer | 把收藏导出到播放列表 | [客户端源码验证] |

- `progress` 枚举（ASMRManager `PROGRESS_VALUES` 与前端按钮一致）[客户端源码验证]：
  `marked`（想听/标记）、`listening`（在听）、`listened`（听过）、`replay`（再听）、`postponed`（搁置）
- `rating`：整数 0~5，或 `null`；`review_text`：字符串或 `null`。[客户端源码验证]
- `GET /api/review` 返回的每个 work 额外带：`userRating`、`review_text`、`progress`、`updated_at`、`user_name`、`playlistStatus`。[实测]
- 排序参数示例：`order=updated_at&sort=desc`；`order=id&sort=asc` 也可用；`filter=listening` 可过滤。[实测]

### 3.5 播放列表

| 方法 | 路径 | 参数 / 请求体 | 用途 | 证据 |
|---|---|---|---|---|
| GET | `/api/playlist/get-playlists` | query `page`、`pageSize`、`filterBy`（`all`/`owned`/`liked`） | 我的播放列表 | [实测] |
| GET | `/api/playlist/get-playlist-metadata` | query `id` | 单个列表元信息 | [实测] |
| GET | `/api/playlist/get-playlist-works` | query `id`、`page`、`pageSize` | 列表内作品 | [实测] |
| POST | `/api/playlist/get-playlist-works-by-keyword` | body `{id,keyword,page,pageSize,orderBy,sort,subtitlesOnly,localSubtitledWorks,includeTranslationWorks}` | 列表内搜索 | [客户端源码验证] |
| POST | `/api/playlist/create-playlist` | body `{name,privacy,locale,description,works}` | 新建列表 | [客户端源码验证] |
| POST | `/api/playlist/edit-playlist-metadata` | body `{id, data:{name,privacy,description}}` | 修改列表 | [客户端源码验证] |
| POST | `/api/playlist/delete-playlist` | body `{id}` | 删除列表 | [客户端源码验证] |
| POST | `/api/playlist/add-works-to-playlist` | body `{id, works:[workId,...]}` | 收藏/加作品 | [客户端源码验证] |
| POST | `/api/playlist/remove-works-from-playlist` | body `{id, works:[...]}` | 移除作品 | [客户端源码验证] |
| GET | `/api/playlist/get-default-mark-target-playlist` | — | "快速收藏"目标列表 | [实测] |
| GET | `/api/playlist/get-work-exist-status-in-my-playlists` | query `workID`、`page`、`pageSize`、`version=2` | 某作品在哪些列表里 | [实测] |
| GET | `/api/playlist/get-liked-status` | query `id` | 是否喜欢该列表 → `{id,liked}` | [实测] |
| POST | `/api/playlist/like-playlist` | body `{id}` | 喜欢列表 | [客户端源码验证] |
| POST | `/api/playlist/remove-like-playlist` | body `{id}` | 取消喜欢 | [客户端源码验证] |

- `privacy` 枚举：`0`=私密、`1`=不公开、`2`=公开（ASMRManager `PRIVACY`）。[客户端源码验证]
- 播放列表对象字段（实测样例）：
  `id`(uuid)、`user_name`、`privacy`、`locale`、`playback_count`、`name`、`description`、`created_at`、`updated_at`、`works_count`、`latestWorkID`、`mainCoverUrl`；详情/喜欢状态还含 `liked_count`。[实测]
- **系统播放列表**：`__SYS_PLAYLIST_MARKED`（收藏/标记）、`__SYS_PLAYLIST_LIKED`（喜欢）。`get-default-mark-target-playlist` 返回的默认就是 `__SYS_PLAYLIST_MARKED`。[实测]
- `get-playlists` 的 `filterBy=liked` 在 guest 上返回空列表（`{"playlists":[],"pagination":{...}}`，69 字节）。[实测]

### 3.6 推荐 / 标签 / 投票

| 方法 | 路径 | 参数 / 请求体 | 认证 | 证据 |
|---|---|---|---|---|
| POST | `/api/recommender/recommend-for-user` | body `{keyword,recommenderUuid,page,pageSize,subtitle,localSubtitledWorks,withPlaylistStatus}` | 可选（`recommenderUuid` 来自登录 user） | [实测] |
| POST | `/api/recommender/popular` | body `{keyword,page,pageSize,subtitle,localSubtitledWorks,withPlaylistStatus}` | 可选 | [实测] |
| POST | `/api/recommender/item-neighbors` | body `{keyword,itemId,localSubtitledWorks,withPlaylistStatus}` | 可选 | [客户端源码验证] |
| POST | `/api/recommender/feedback` | body 结构未细查 | Bearer | [客户端源码验证]（仅路径） |
| GET | `/api/tags/`、`/api/circles/`、`/api/vas/` | — | 无 | [实测] |
| GET | `/api/tags/{id}`、`/api/circles/{id}`、`/api/vas/{id}` | — | 无 | [客户端源码验证] |
| POST | `/api/vote/vote-work-tag` | body `{workID,tagID,status}`（1=赞，2=踩） | Bearer | [客户端源码验证] |
| POST | `/api/vote/attach-tags-to-work` | body `{tagIDs:[...],workID}` | Bearer | [客户端源码验证] |

### 3.7 其他

| 方法 | 路径 | 认证 | 用途 | 证据 |
|---|---|---|---|---|
| GET | `/api/health` | 无 | 健康检查/选镜像；返回纯文本 `OK` | [实测] |
| GET | `/api/oembed.json?url=...` | Bearer | 视频 oEmbed（嵌入播放器用） | [实测 401] |
| GET | `/api/player.js` | Bearer | 视频播放器脚本（plyr） | [实测 401] |
| POST | `/api/adserver6/vast/?...` | 无/Bearer 未知 | 广告 VAST（非核心） | [客户端源码验证]（仅路径） |
| POST | `/submit-subtitle`（**无 `/api` 前缀**） | 未知 | 社区字幕上传：body `{workID,productId,audioFileName,subtitleFileName,subtitleContent}` | [客户端源码验证，未实测；非核心] |

---

## 4. 数据模型

### 4.1 Work（作品详情 / 列表项）

`GET /api/work/{id}` 与 `GET /api/workInfo/{id}` 实测返回字段（按出现顺序）：

```
id, title, circle_id, name, nsfw, release, dl_count, price, review_count,
rate_count, rate_average_2dp, rate_count_detail, rank, has_subtitle,
create_date, vas, tags, language_editions, original_workno,
other_language_editions_in_db, translation_info, work_attributes,
age_category_string, duration, source_type, source_id, source_url,
userRating, review_text, progress, updated_at, user_name, circle,
samCoverUrl, thumbnailCoverUrl, mainCoverUrl
```

字段说明：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | int | **API 主键**（用于 detail/tracks/media 路径） |
| `title` | string | 作品标题 |
| `name` | string | **社团/作者名**（不是作品名，易踩坑） |
| `circle_id` / `circle` | int / `{id,name}` | 社团 |
| `source_id` | string | `RJ01707990` 形式，用于文件名/展示 |
| `source_type` | string | `DLSITE`（其他值未观测） |
| `source_url` | string | DLsite 商品页 |
| `nsfw` | bool | R18 |
| `release` / `create_date` | string|日期 | 发售日 / 入库日（`YYYY-MM-DD`） |
| `dl_count` | int | DLsite 销量 |
| `price` | int | DLsite 价格（日元） |
| `review_count`、`rate_count`、`rate_average_2dp` | int/int/double | 评论数、评分人数、平均分 |
| `rate_count_detail` | array | `[{review_point,count,ratio}]` |
| `rank` | array\|null | `[{term,category,rank,rank_date}]`，可为 null |
| `has_subtitle` | bool | 是否有（翻译）字幕 |
| `vas` | array | `[{id,name}]` 声优 |
| `tags` | array | `{id,name,i18n{en-us/ja-jp/zh-cn:{name,history?,censored?}},upvote,downvote,voteRank,voteStatus,myVote?}` |
| `language_editions` | array | `[{lang,label,workno,edition_id,edition_type,display_order}]`，同一作品的多语言版 |
| `translation_info` | object | `{lang,is_child,...,parent_workno,original_workno,...}` 翻译版本关系 |
| `duration` | int | 作品总时长（秒） |
| `age_category_string` | string | `adult` 等 |
| `work_attributes` | string | DLsite 属性串 |
| `userRating` / `review_text` / `progress` / `updated_at` / `user_name` | 登录后个人字段 | 匿名时 `null`/缺省；`progress` 见 §7 |
| `samCoverUrl` / `thumbnailCoverUrl` / `mainCoverUrl` | string | **后端直接给的封面绝对 URL**，优先使用 |
| `playlistStatus` | object\|null | 仅请求带 `withPlaylistStatus[]` 时出现，`{"<playlistId>": bool}` |

- **列表项**（`/api/works`、`/api/search/*`）字段 = 详情**去掉** `review_text/progress/updated_at/user_name`，**保留** `userRating`（匿名时为 null）。[实测]
- 匿名访问 `GET /api/search/...` 返回的列表同样含完整 tags/vas（响应体积偏大，100 条约 460 KB），解析要流式/限制页大小。[实测]

### 4.2 Track 树（`GET /api/tracks/{id}`）——核心

- 顶层是 **JSON 数组**（不是 `{tracks:[]}`）。
- 节点 `type` 取值（实测 + 前端逻辑）：`folder`、`audio`、`image`、`text`；前端代码还处理过 `other`（视频/其他文件），但本次样本未出现。[实测 + 客户端源码验证]
- 节点字段表：

| 字段 | 类型 | 出现节点 | 说明 |
|---|---|---|---|
| `type` | string | 全部 | `folder` / `audio` / `image` / `text`（可能 `other`） |
| `title` | string | 全部 | 文件名（含扩展名）或文件夹名 |
| `children` | array | 仅 `folder` | 子节点，递归 |
| `hash` | string | 文件节点 | **`"{workId}/{fileId}"`**，`split("/")` 得 `[workId, fileId]` |
| `work` | object | 文件节点 | `{id:int, source_id:string, source_type:string}` |
| `workTitle` | string | 文件节点 | 所属作品标题 |
| `mediaStreamUrl` | string | 文件节点 | 绝对 URL。音频/图片=CDN 直链；文本(字幕)=`https://api.asmr.one/api/media/stream/{workId}/{fileId}`（实测样本如此，可直接 GET） |
| `mediaDownloadUrl` | string | 文件节点 | 绝对 URL，CDN `/media/download/...` 直链 |
| `size` | int | 文件节点 | 字节数 |
| `duration` | double | `audio` 必填；`.vtt` 文本节点也有 | 秒（浮点）。`image`、`.txt` 文本节点无此字段 |
| `streamLowQualityUrl` | string | `audio` 节点 | 低音质流 URL；无则为 `""`。前端在 `qualityBehavior=="fluentFirst"` 时优先用它 |

- 实测一个作品共 102 个节点：`folder` 12、`audio` 28、`text` 56、`image` 6；`audio` 全部带 `streamLowQualityUrl`；56 个 `text` 中 **28 个 `.vtt` 带 `duration`、28 个 `.txt` 不带**，且这些文本节点的 `mediaStreamUrl` 均指向 `api.asmr.one`（API 代理），而非 CDN。[实测]
- 结构样例（**标题/URL 已改写为示例占位，字段与类型保持真实**）：

```json
[
  {
    "type": "folder",
    "title": "mp3",
    "children": [
      {
        "type": "folder",
        "title": "示例文件夹",
        "children": [
          {
            "type": "audio",
            "hash": "1234567/2345678",
            "title": "Track1 示例音轨.mp3",
            "work": { "id": 1234567, "source_id": "RJ01234567", "source_type": "DLSITE" },
            "workTitle": "示例作品标题",
            "mediaStreamUrl": "https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01234567/…/Track1%20%E7%A4%BA%E4%BE%8B%E9%9F%B3%E8%BD%A8.mp3",
            "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01234567/…/Track1%20%E7%A4%BA%E4%BE%8B%E9%9F%B3%E8%BD%A8.mp3",
            "streamLowQualityUrl": "",
            "duration": 571.92,
            "size": 22877760
          },
          {
            "type": "text",
            "hash": "1234567/2345679",
            "title": "Track1 示例音轨.mp3.vtt",
            "work": { "id": 1234567, "source_id": "RJ01234567", "source_type": "DLSITE" },
            "workTitle": "示例作品标题",
            "mediaStreamUrl": "https://api.asmr.one/api/media/stream/1234567/2345679",
            "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01234567/…/Track1%20%E7%A4%BA%E4%BE%8B%E9%9F%B3%E8%BD%A8.mp3.vtt",
            "duration": 565.435,
            "size": 8066
          }
        ]
      }
    ]
  },
  {
    "type": "audio",
    "hash": "1234567/2345680",
    "title": "封面朗读.mp3",
    "work": { "id": 1234567, "source_id": "RJ01234567", "source_type": "DLSITE" },
    "workTitle": "示例作品标题",
    "mediaStreamUrl": "https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01234567/…",
    "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01234567/…",
    "streamLowQualityUrl": "",
    "duration": 98.4,
    "size": 3932160
  },
  {
    "type": "image",
    "hash": "1234567/2345681",
    "title": "封面.jpg",
    "work": { "id": 1234567, "source_id": "RJ01234567", "source_type": "DLSITE" },
    "workTitle": "示例作品标题",
    "mediaStreamUrl": "https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01234567/…/cover.jpg",
    "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01234567/…/cover.jpg",
    "size": 1170495
  }
]
```

> URL 中间的 `…` 为本文省略的路径片段，真实响应中为完整百分号编码路径。

**关键语义：**

1. 顶层数组可能有**多个根文件夹**（实测该作品同时有 `mp3/` 和 `wav/` 两套同名音轨）。播放器需要按"同名去重 + 音质偏好"选一套，避免队列里出现重复曲目。官方前端音质偏好默认 `["mp3","flac","wav","opus","m4a","aac"]`。[客户端源码验证]
2. 铺平后的 `audio` 节点即播放队列；文件夹标题用于 UI 路径。前端播放队列 = 当前文件夹下的 audio 列表。[客户端源码验证]
3. `hash` 第二段 `fileId` 是媒体端点/完整性校验用的文件 ID；第一段是 workId。
4. `duration` 单位为**秒（浮点）**，`size` 单位为**字节**。
5. `v=2` 实测与 `v=1`/不传 `v` 返回完全一致（当前服务端忽略该参数）；但所有现役客户端都带 `v=2`，建议保持。[实测 + 客户端源码验证]
6. `/api/tracks/{id}`、`/api/work/{id}` 的 `{id}` **必须是纯数字**；传 `RJ...` 会 400 `{"error":"id: Invalid value"}`。客户端需自行把 `RJ01707990` 解析为 `1707990`（去掉 `RJ` 前缀和多余前导零；注意有的客户端会 `re.sub(r'^(?:RJ|VJ)0*','', code)`）。[实测 + 客户端源码验证]

---

## 5. 音频流与下载

### 5.1 URL 构造（按优先级）

```
# 1) 首选：直接用 track 节点里后端给的绝对 URL
node.mediaStreamUrl        # 播放
node.mediaDownloadUrl      # 下载

# 2) 兜底：自己拼（hash = "workId/fileId"）
$base/api/media/stream/{hash}?token={token}
$base/api/media/download/{hash}?token={token}
# 例：https://api.asmr.one/api/media/stream/1707990/1965687?token=<JWT>
```

官方前端实现（`app.c5f7e7ac.js` 中 `c221` 模块）[客户端源码验证]：

```js
o = (hash, token) => base + `/api/media/stream/${hash}?token=${token}`
l = (hash, token) => base + `/api/media/download/${hash}?token=${token}`
// 播放时优先 mediaStreamUrl，没有才用 o(hash, token)
```

**建议**：优先使用 `node.mediaStreamUrl`；为空或播放失败时，用 `$base/api/media/stream/{node.hash}?token=$token` 兜底，并在失败后**重新拉一次 `/api/tracks/{id}`**（URL 里的存储分片目录可能随服务端迁移变化）。同理下载。

### 5.2 实测行为

| 场景 | 结果 |
|---|---|
| `GET /api/media/stream/{work}/{file}`（音频） | `302 Found`，`Location: https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/...?verify=<签名>`；跟随重定向后 `200 audio/mpeg`，`Accept-Ranges: bytes`；`Range: bytes=0-1023` → `206 Partial Content` + `Content-Range` [实测] |
| 不带 Token / 带假 Token / 只带 `?token=` / 只带 `Authorization` | 全部返回同样的 302（**媒体端点不校验 token**）[实测] |
| CDN 直链 `node.mediaStreamUrl` | 直接 `200`（无需 `verify`），支持 Range；匿名可取 [实测] |
| `GET /api/media/download/...` | 302 → CDN，`Content-Disposition: attachment`；匿名可下 [实测] |
| 文本字幕文件 `mediaStreamUrl` | `200 text/plain; charset=UTF-8`（VTT 原文）[实测] |
| 文本字幕文件 `mediaDownloadUrl` | CDN `200 text/vtt;charset=utf-8`，`Content-Disposition: attachment` [实测] |

**给 Flutter 的结论：**

- 播放器直接吃 `mediaStreamUrl` 即可，**不需要带 Authorization 头**；CDN 直链支持 Range，可拖进度条（`just_audio` 的原生 ExoPlayer/AVPlayer 会自动发 Range）。
- 不要缓存 `mediaStreamUrl` 到数据库长期使用；每次进入作品页以 `/api/tracks` 返回为准。
- 若 CDN 直链 403/超时，再走 `/api/media/stream/{hash}?token=` 的 302 端点（ExoPlayer 默认跟随重定向；注意某些平台/代理对跨域 302 支持不佳，可先发 HEAD 解析 Location 后播放最终 URL）。
- `?token=` 对媒体并非必需，但官方前端一直拼接，建议保留，便于服务端做统计/限流时不被误伤。

### 5.3 下载实现建议

- 用 `node.mediaDownloadUrl`（CDN）作为下载地址；请求头不需要 Authorization。
- 支持断点续传：`Range: bytes={已下载}-`，检查 `206 Content-Range`；失败重试 3 次指数退避。
- 文件名取 `node.title`，按 Windows 非法字符清洗：`/\:*?"<>|` → `_`（官方前端/ASMRManager 均如此处理）。[客户端源码验证]
- 目录结构：`{下载根}/{work.source_id}/{folder.title...}/{node.title}`（folder 嵌套可保留）。
- 下载后可用 `POST /api/media/verify-workfile-hash` 校验 xxh128（可选，`processorName:"Native"`）。[客户端源码验证]
- 并发建议 ≤ 4（ASMRManager 默认 `max_rps=4`），并对 429 退避。

---

## 6. 字幕 / LRC

### 6.1 机制结论

- **没有 `/api/subtitle/...` 这类独立端点**（官方前端、6 个客户端源码中均未出现；`/api` 路径清单里也没有）。
- 字幕就是音轨树里 `type == "text"` 的节点。官方前端认可的字幕扩展名：[客户端源码验证]

```js
[".lrc", ".vtt", ".srt", ".ass"]
```

- **线上 asmr.one 实测到的文本节点扩展名是 `.vtt` 和 `.txt`**（中文翻译字幕为 `.vtt`；`.txt` 为纯文本台本，官方前端不把它当同步字幕加载）。[实测 + 客户端源码验证]
- 内容获取（两种都行，均为纯文本、非 JSON）：
  1. `GET {node.mediaStreamUrl}` → `200 text/plain; charset=UTF-8`（API 代理；匿名可用）[实测]
  2. `GET {node.mediaDownloadUrl}` → CDN 上的原始文件（`.vtt` → `text/vtt;charset=utf-8`；匿名可用）[实测]
- 官方前端取字幕内容走的是 **`mediaDownloadUrl`**，且会 `delete Authorization` 头（跨域 CORS 规避），以 `arraybuffer` 读取后自动识别编码再解析。[客户端源码验证]
- 字幕内容不需要 Token；`?token=` 也不拼（直接 CDN URL）。[实测]

### 6.2 VTT 响应示例

`GET https://api.asmr.one/api/media/stream/1707990/1965689`（匿名）实测返回 `text/plain`，内容（文字已替换为示例）：

```text
WEBVTT

1
00:00:00.267 --> 00:00:05.101
示例字幕第一行

2
00:00:05.101 --> 00:00:06.983
示例字幕第二行

3
00:00:07.464 --> 00:00:18.610
示例字幕第三行
```

- 时间格式 `HH:MM:SS.mmm --> HH:MM:SS.mmm`，cue 前有数字序号行。
- 文件为 UTF-8（可能带 BOM），需去掉 BOM；官方前端还有 `autoDecode`（BOM 检测 + 编码自动识别，`chunk 3` 内是解码库），说明历史数据里可能有非 UTF-8（如 GBK）字幕。Flutter 侧建议：先 `utf8.decode(bytes, allowMalformed: true)`，失败/乱码再尝试 GBK（`charset`/`gbk_codec` 包）。[客户端源码验证 + 推测]

### 6.3 LRC

- LRC 同样是 `type=="text"` 节点（`title` 以 `.lrc` 结尾），内容为 LRC 文本，如：

```text
[00:00.00]示例歌词行
[00:12.34]示例歌词第二行
```

- asmr.one 官方线上样本未出现 `.lrc`（其自有字幕是 VTT）；Kikoeru 自托管库中较常见 LRC。[推测/实测结合]
- 官方前端支持 `.lrc/.srt/.ass/.vtt` 四种解析，且播放器支持**字幕/歌词偏移**（`subtitleOffset`，可 ±0.3s 调整）。[客户端源码验证]

### 6.4 字幕与音轨的配对算法（可直接移植）

官方前端 `f8d8`/`f025` 模块 [客户端源码验证]：

1. 只有 `type=="text"` 且 title 以 `.lrc/.vtt/.srt/.ass` 结尾的节点参与配对。
2. 标题相似度：若 `subtitleTitle === audioTitle + ".vtt"` 直接 1.0；否则对两侧文件名做归一化（去路径、去扩展名、去掉 `wav/flac/mp3/m4a/mp4/ogg/aac`、只保留字母数字），计算 Levenshtein 距离相似度 `1 - distance/len`。
3. 时长相似度：`abs(min(audioDur, subDur) / max(...))`；若 `audioDur - subDur > 5` 秒则记为 0。
4. 置信度 = `0.3 * 标题相似度 + 0.7 * 时长相似度`，降序取最佳。
5. 若文本节点没有 `duration`，则解析 VTT 取最后一个 cue 的结束时间作为时长（`lastCue.end/1000`）。

**Flutter 建议**：优先按基名精确匹配 `音频文件名 + 扩展名`，其次用上述 confidence 算法；单作品通常只有一个语言版本的字幕，直接取第一个 `.vtt` 也可接受。

### 6.5 其他字幕相关（非核心）

- `/submit-subtitle`（无 `/api` 前缀，POST `{workID,productId,audioFileName,subtitleFileName,subtitleContent}`）是社区字幕上传功能；`localSubtitledWorks` 是"本地/自建字幕"特性，前端把字幕存 IndexedDB，不依赖 asmr.one API。[客户端源码验证，未实测] Flutter 客户端可忽略。
- 前端 `settings/subtitle-search` 页面是**浏览器本地扫描**（Web Worker + IndexedDB），不是服务端搜索接口。[客户端源码验证]

---

## 7. 播放进度 / 历史 / 播放列表 / 评分

### 7.1 播放进度（重点）

- **没有秒级播放位置接口**：review / playlist / media 全部端点里都没有 `position/seek/currentTime` 字段（客户端源码与线上响应均未发现）。[实测 + 客户端源码验证]
- 只有"作品级状态"：
  - `progress` ∈ `marked` / `listening` / `listened` / `replay` / `postponed`
  - 通过 `PUT /api/review` 与评分、评论一起提交：

```http
PUT /api/review
Authorization: Bearer <token>
Content-Type: application/json

{"work_id": 1707990, "rating": null, "review_text": null, "progress": "listening"}
```

- ⚠️ PUT 是**整体覆盖**语义：必须把已有 `rating` / `review_text` 一起回传（前端就是这么做的），否则可能清掉用户原有评分/评论。建议先读 `GET /api/work/{id}` 的 `userRating`/`review_text`/`progress`（或 `GET /api/review`）再合并提交。[客户端源码验证 + 推测]
- 续播位置（秒）需客户端本地保存（如 `workId + hash → position` 存 sqflite/shared_preferences），进入作品时恢复。[推测：API 不提供]
- 历史列表：`GET /api/review?order=updated_at&sort=desc&page=1&pageSize=20` 即"最近更新过进度/评分的作品"，可作为播放历史。[实测]

### 7.2 评分 / 评论

- `rating`：0~5 整数或 null；`review_text`：字符串或 null；与 `progress` 同属 `PUT /api/review`。[客户端源码验证 ×2]
- 删除：`DELETE /api/review?work_id={id}`。[客户端源码验证]
- 收藏页导出：`POST /api/review/export-review-works-to-playlist` body `{type, playlistID}`，`type` 取值见前端（`rated` / `progress` 等来源），返回 `{rowCount}`。[客户端源码验证]

### 7.3 播放列表

见 §3.5。要点：

- 收藏行为 = 把 workId 加入某个 playlist（默认 `__SYS_PLAYLIST_MARKED`）。
- "快速收藏"流程：`GET /api/playlist/get-default-mark-target-playlist` → `POST /api/playlist/add-works-to-playlist {id, works:[workId]}`。[客户端源码验证]
- 判断作品是否已收藏：`GET /api/playlist/get-work-exist-status-in-my-playlists?workID=...&page=1&pageSize=20&version=2` → `{playlists:[{...,exist:bool}],pagination}`。[实测]
- 列表页是否已收藏：`GET /api/playlist/get-liked-status?id=` → `{id,liked}`。[实测]

### 7.4 推荐

- `POST /api/recommender/recommend-for-user` 需要登录 user 里的 `recommenderUuid`；`POST /api/recommender/popular` 匿名可用。[实测]
- 返回结构同 works 列表：`{works:[], pagination:{...}}`。[实测]

---

## 8. Flutter 实现建议

### 8.1 URL 模板

```dart
const base = 'https://api.asmr.one';           // 可配置 + 镜像回退

// 列表
'$base/api/works?order=$order&sort=$sort&page=$page&pageSize=$pageSize&subtitle=${hasSub?1:0}'
'$base/api/search/${Uri.encodeComponent(keyword)}?order=$order&sort=$sort&page=$page&pageSize=$pageSize&subtitle=${hasSub?1:0}'
// 详情 / 音轨
'$base/api/work/$workId'
'$base/api/workInfo/$workId'                    // 旧接口，可不用
'$base/api/tracks/$workId?v=2'
// 封面
'$base/api/cover/$workId.jpg?type=main'         // 或 sam / 240x240；优先用 JSON 里的 mainCoverUrl 等字段
// 流 / 下载（优先用节点自带 URL）
'$base/api/media/stream/${node.hash}?token=$token'
'$base/api/media/download/${node.hash}?token=$token'
// 认证
'$base/api/auth/me'                              // POST 登录 / GET 校验
// 健康检查
'$base/api/health?cache=false'
```

### 8.2 Token 管理

- 用 `flutter_secure_storage` 存 token + 用户名（如做自动重登还需保存凭据，建议仅存 token）。
- 解析 JWT `exp`：`base64Url.decode(token.split('.')[1])` → `jsonDecode`；`exp - now < 86400` 时后台刷新。
- 所有请求统一拦截器：有 token 就加 `Authorization: Bearer $token`；收到 401（`No authorization token was found` / `jwt malformed`）→ 清 token、重新登录一次、重放原请求一次。
- **匿名优先**：浏览/搜索/详情/播放/字幕都不需要登录。登录只影响 review、playlist、recommender 个性化、进度记忆。产品上可以不强制登录（官方前端也可匿名浏览）。
- 不要在发布版内置 guest 自动登录（公共账号、数据污染、易被风控）；若确实需要个性化，让用户注册/登录。

### 8.3 请求头与客户端标识

- `Content-Type: application/json`（POST/PUT）。
- `Authorization: Bearer <token>`（有则带）。
- `User-Agent`：建议带上自己的产品标识（ASMRManager 用 `ASMRManager (https://github.com/...)` 长期可用）；不要空/默认 OkHttp 头。
- `Referer`/`Origin` 非必需（实测不带也 200），建议带 `https://www.asmr.one/` 以贴合官方前端行为。

### 8.4 缓存与解析

- 响应头实测：`/api/tracks/{id}` → `Cache-Control: public, max-age=14400` + 弱 ETag；`/api/work/{id}`、`/api/works` → 弱 ETag（无 Cache-Control）。[实测]
- 建议：作品详情/音轨按 `workId` 缓存，存 ETag，请求带 `If-None-Match`（304 复用）；音轨 URL 缓存时间不要超过 4 小时，且在播放失败时强制刷新。
- 封面：优先用 JSON 里的 `mainCoverUrl/samCoverUrl/thumbnailCoverUrl`，回退 `/api/cover/{id}.jpg?type=`；可长期磁盘缓存（按 workId+type 做 key）。
- JSON 解析务必宽容：`rank` 可为 null、`duration` 可缺省、`children` 仅 folder 有、`streamLowQualityUrl` 可为空串、列表项无 `review_text` 等个人字段；忽略未知字段。
- 分页：works/search/review 用 `pagination.currentPage`；playlist 用 `pagination.page`（见 §2.3）。

### 8.5 播放器

- 推荐 `just_audio`（Android ExoPlayer / iOS AVPlayer 原生支持 Range、302）。
- 队列：铺平当前文件夹的 `audio` 节点；按音质偏好去重（同名 `.mp3`/`.wav` 只留一个）。
- 音质切换：`streamLowQualityUrl` 非空时可作为"省流"选项。
- 视频/`other` 节点：官方前端用 `video` 标签打开 `mediaStreamUrl`（mp4/avi/mkv）；Flutter 可选 `video_player`（仅 mp4），非核心。[客户端源码验证]
- 字幕：按 §6.4 选中文本节点 → 下载内容 → 解析 VTT/LRC → 按播放位置同步；支持用户偏移（±秒）。
- 播放进度：本地存 `workId/hash → position`；在开始播放/暂停/切换时去抖写本地；可选地在开始播放时 `PUT /api/review` 置 `progress=listening`，听完置 `listened`（注意合并已有 rating/review）。

### 8.6 下载

- 用 `mediaDownloadUrl` + `Range` 续传；文件名清洗；保留目录层级；并发 ≤ 4；429/5xx 指数退避（参考：`retry 3~5 次，1s 起`）。
- 可选：下载完成后 `POST /api/media/verify-workfile-hash`（xxh128）校验。

### 8.7 搜索输入处理

- 把 UI 筛选转成 DSL 字符串（空格分隔），CJK 与 `$`、`:` 全部 URL 编码后放在 `/api/search/{encoded}` 路径里。
- 若 DSL 总长 > 500 字符（官方前端阈值）→ 改用 `POST /api/search/`，`keyword` 放 body。
- `subtitle=1` 过滤有字幕作品；`order=create_date&sort=desc` 是最常用的新作排序。

### 8.8 错误处理速查

| 现象 | 处理 |
|---|---|
| 401 `No authorization token was found` / `jwt malformed` | 重新登录/清 token；匿名功能照常 |
| 400 `id: Invalid value` | 检查路径 id 是否为纯数字（RJ 字符串要先解析） |
| 404 `{"error":"未找到该音声"}` | 作品不存在/下架 |
| 429 | 指数退避 + 降低并发（建议 4 rps 上限） |
| 媒体 302 到 CDN 失败 | 重新拉取 `/api/tracks` 换新 URL，或换镜像 Base URL |
| 镜像超时 | 用 `/api/health?cache=false` 轮询选最快主机（官方前端做法） |

---

## 9. 最小端到端播放链路

以 `workId = 1707990` 为例（实际值请自行获取）：

```
① （可选）登录
   POST {base}/api/auth/me
   body: {"name":"<user>","password":"<pass>"}
   → {token, user{recommenderUuid,...}}；保存 token（匿名可跳过）

② 列表 / 搜索（匿名）
   GET {base}/api/works?order=create_date&sort=desc&page=1&pageSize=20&subtitle=0
   或 GET {base}/api/search/{Uri.encodeComponent("耳かき")}?order=create_date&sort=desc&page=1&pageSize=20&subtitle=0
   → {works:[{id,title,name,mainCoverUrl,...}], pagination:{currentPage,pageSize,totalCount}}

③ 详情 + 音轨树
   GET {base}/api/work/1707990
   GET {base}/api/tracks/1707990?v=2
   → work 元数据（title/name/duration/has_subtitle/mainCoverUrl/...）
   → 数组树：folder/audio/image/text 节点

④ 选曲
   递归铺平树，过滤 type=="audio"，按音质偏好去重（如优先 mp3），得到播放队列
   显示：优先用 node.mediaStreamUrl；为空则 {base}/api/media/stream/{node.hash}?token={token}

⑤ 播放
   播放器直接加载 mediaStreamUrl（CDN 直链，无需 Header；Range 可拖拽）
   播放失败：重拉 ③ 的 tracks 取新 URL；仍失败则用 /api/media/stream/{hash}?token= 302 端点

⑥ 字幕
   在树中选 type=="text" 且扩展名 ∈ {.vtt,.lrc,.srt,.ass} 的节点
   GET {node.mediaDownloadUrl}（或 {node.mediaStreamUrl}）→ 纯文本
   → 去 BOM → UTF-8 解码 → 解析 VTT/LRC
   → 用 §6.4 标题+时长算法配对到当前音轨；按播放位置高亮

⑦ 进度 / 评分（需登录）
   播放开始/结束：PUT {base}/api/review
     {"work_id":1707990,"rating":null,"review_text":null,"progress":"listening"}
   ⚠️ 覆盖语义：先读 work 的 userRating/review_text/progress 合并后再提交
   本地另存秒级续播位置（API 无此功能）

⑧ 收藏（需登录）
   GET {base}/api/playlist/get-default-mark-target-playlist → {id: "<uuid>"}
   POST {base}/api/playlist/add-works-to-playlist
     {"id":"<uuid>","works":[1707990]}
```

---

## 10. 未决问题 / 风险提示

| 项 | 状态 |
|---|---|
| npm 包 `asmr-one-dist-alt@0.6.0-rc.4-1208-g7fc0f47` | **不存在**（npm/npmmirror/unpkg/jsdelivr 均 404）；已改用线上生产 bundle（更新） |
| `.lrc` 字幕真实样本 | 未在 asmr.one 线上找到（线上为 `.vtt` + `.txt`）；LRC 解析逻辑来自前端源码，Kikoeru 自托管库更常见 |
| 媒体端点匿名可用的持久性 | 当前实测匿名可播/可下；若服务端未来加严，需回退带 token query / Header 的方案（代码已兼容） |
| `mediaStreamUrl` 有效期 | 未观测到过期；但 URL 含 `daily/<日期>` 存储分片，建议视为**短期有效**，每次进作品重取 |
| 播放位置（秒） | API 无接口，必须本地存储 |
| `/submit-subtitle` | 路径来自前端源码，未实测；非核心 |
| `/api/oembed.json`、`/api/player.js` | 匿名 401，需 Token；仅视频嵌入播放器使用，非核心 |
| guest 账号 | 公共共享账号，生产环境不要自动使用 |
| 429 阈值 | 未实测触发；参考客户端 4 rps + 指数退避 |
| `withPlaylistStatus` 参数格式 | 必须 `withPlaylistStatus[]=uuid`（数组格式），否则 400；JSON POST body 中为数组 |
| 字体/编码 | VTT 为 UTF-8；历史数据可能有 GBK，需容错解码 |

---

## 附录 A. 实测命令（可复现，不含 token 值）

```bash
# guest 登录（仅测试；生产勿内置 guest）
curl -s -X POST https://api.asmr.one/api/auth/me \
  -H 'Content-Type: application/json' \
  -d '{"name":"guest","password":"guest"}'
# → {"token":"<JWT>","user":{...}}

# 列表
curl -s 'https://api.asmr.one/api/works?order=create_date&sort=desc&page=1&pageSize=5&subtitle=0'

# 搜索（keyword 整段编码；下面等价于 $tag:耳かき$）
curl -s 'https://api.asmr.one/api/search/%24tag%3A%E8%80%B3%E3%81%8B%E3%81%8D%24?order=create_date&sort=desc&page=1&pageSize=30&subtitle=0'

# 详情 / 音轨
curl -s 'https://api.asmr.one/api/work/1707990'
curl -s 'https://api.asmr.one/api/tracks/1707990?v=2'

# 媒体（跟随 302，Range 测试）
curl -sIL 'https://api.asmr.one/api/media/stream/1707990/1965687'
curl -s -D - -o /dev/null -r 0-1023 'https://api.asmr.one/api/media/stream/1707990/1965687'

# 字幕（返回 text/plain 的 VTT）
curl -s 'https://api.asmr.one/api/media/stream/1707990/1965689'

# 封面
curl -sI 'https://api.asmr.one/api/cover/1707990.jpg?type=main'

# 健康检查
curl -s 'https://api.asmr.one/api/health?cache=false'   # → OK
```

## 附录 B. 客户端源码索引

```
# 官方前端 bundle（线上，非 npm 包）
https://www.asmr.one/js/app.c5f7e7ac.js
https://www.asmr.one/js/chunk-common.4dfcadbf.js
https://www.asmr.one/js/23.31a3dca2.js
https://www.asmr.one/js/24.628077f2.js
https://www.asmr.one/js/1.41f6f8cc.js
# 关键模块（app.c5f7e7ac.js 内）：
#   c221  → base URL 列表 + cover/media URL 构造
#   f8d8  → 字幕/音轨匹配 + VTT 时长解析
#   f025  → 字幕文本自动解码（BOM/编码探测）
#   0d5e  → axios 实例（Bearer 拦截器、getWithRetry）
#   2a5b  → /api/review 的 GET/PUT/DELETE 封装

# kmou424/asmrone-api
https://github.com/kmou424/asmrone-api (main)
  src/main/kotlin/moe/kmou424/asmrone/api/{ASMROneClient.kt,
    module/{AuthClient,WorkRepoClient}.kt,
    constant/WorkRepoConst.kt, util/RequestUtil.kt,
    data/work/WorkInfo.kt}

# slqy123/ASMRManager
https://github.com/slqy123/ASMRManager (master)
  asmrmanager/spider/{asmrapi,auth,downloader}.py
  asmrmanager/common/types.py

# tkgs0/asmr-spider
https://github.com/tkgs0/asmr-spider (main) / asmr_spider/spider.py

# takoyune/asmr.one-downloader
https://github.com/takoyune/asmr.one-downloader (main) / main/network.py

# fireinrain/asmr-downloader
https://github.com/fireinrain/asmr-downloader (master) / spider/spider.go

# 上游历史项目（仅血统参考）
https://github.com/nortonandrews/kikoeru / src/server/{routes.js,filesystem/utils.js}
```

