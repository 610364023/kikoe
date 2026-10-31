# Kikoeru / ASMR.one HTTP API 参考（Flutter 客户端实现用）

> 目标读者：实现 Kikoeru 兼容客户端的 Flutter 开发者。
> 本文以 **公共部署 `https://api.asmr.one`（ASMR One）为第一优先目标**，同时用一章说明**自建 kikoeru-express 服务器**（`kikoeru-project/kikoeru-express` unstable 分支、`Number178/kikoeru-express` alpha 分支）的差异。
> 文中所有端点、参数名、字段名均来自**真实抓包/源码**，2026-10-31 在 `api.asmr.one` 上实测。示例 JSON 为真实响应的裁剪版（保留完整字段名，省略部分数组元素）。

---

## 0. 探测环境与结论摘要

| 项目 | 值 |
|---|---|
| 主 API Host | `https://api.asmr.one`（源码中叫 `original`） |
| 备用 Host（前端可切换） | `https://api.asmr-200.com`（前端默认 `latest`）、`https://api.asmr-100.com`、`https://api.asmr-300.com` |
| API 前缀 | `/api`，例如 `https://api.asmr.one/api/works` |
| 后端版本（`/api/version`） | `current = "0.6.0-rc.5"` |
| 前端站点 | `https://asmr.one`（Vue2 + Quasar，`/js/app.c5f7e7ac.js`） |
| 响应 | `Content-Type: application/json; charset=utf-8`（`/api/health` 为纯文本 `OK`） |
| 启用的认证 | `auth: true`；但**大多数读取接口匿名可用**，账号类接口需要 JWT |
| 媒体文件 | 匿名可播放（`/api/media/stream/...` 无 token 返回 200）；URL 中允许带 `?token=`，服务端不强制 |
| 分页默认 | `page=1&pageSize=20` |
| 站点作品总数（探测时） | `pagination.totalCount = 62976` |

> 注意：不同镜像/部署版本可能存在细微差异；客户端应始终以响应中的字段为准，不要硬编码绝对 URL（服务器会下发 CDN URL）。

---

## 1. 认证（Auth）

### 1.1 端点总览

| 方法 | 路径 | 需要 token | 说明 |
|---|---|---|---|
| `GET` | `/api/auth/me` | 否 | 查询当前会话；匿名返回 `loggedIn:false`，带 token 返回用户信息 |
| `POST` | `/api/auth/me` | 否 | **登录**（body 传用户名/密码），返回 `token` |
| `GET` | `/api/auth/reg` | 否 | 查询是否开放注册：`{"reg":true}` |
| `POST` | `/api/auth/reg` | 否 | **注册**（创建账号并直接返回 token） |
| `GET` | `/api/me` | 否 | 兼容旧 PWA 的 302 重定向到 `/api/auth/me`（HTTP 客户端会自动跟随） |

### 1.2 `GET /api/auth/me`

匿名（无 `Authorization`）：

```json
{
  "user": { "loggedIn": false },
  "auth": true,
  "reg": true
}
```

带合法 token（`Authorization: Bearer <token>` 或 `?token=<token>`）：

```json
{
  "user": {
    "loggedIn": true,
    "name": "guest",
    "group": "user",
    "email": null,
    "recommenderUuid": "441f15dc-a061-4ab3-a5cb-541bf5a75535"
  },
  "auth": true,
  "reg": true
}
```

字段说明：

| 字段 | 类型 | 说明 |
|---|---|---|
| `user.loggedIn` | bool | 是否已登录 |
| `user.name` | string | 用户名（匿名时不出现） |
| `user.group` | string | 用户组，实测 `"user"`，管理员可能为 `"administrator"` |
| `user.email` | string\|null | 绑定邮箱，未绑定为 `null` |
| `user.recommenderUuid` | string | 该账号的推荐 UUID（注册时使用） |
| `auth` | bool | 服务端是否启用了认证（asmr.one 恒为 `true`） |
| `reg` | bool | 是否开放注册 |

### 1.3 `POST /api/auth/me`（登录）

请求头：`Content-Type: application/json`（**必须是 JSON**，表单编码会导致字段校验失败）。

请求体：

```json
{ "name": "guest", "password": "guest" }
```

> 公共 asmr.one 存在公开只读账号 `guest/guest`，可直接登录拿 token（见 1.7 实测）。自建服务器没有这个内置账号。

成功响应 `200`（**登录与注册返回结构相同**）：

```json
{
  "user": {
    "loggedIn": true,
    "name": "guest",
    "group": "user",
    "email": null,
    "recommenderUuid": "441f15dc-a061-4ab3-a5cb-541bf5a75535"
  },
  "token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJodHRwczovL2FzbXIub25lIiwi..."
}
```

错误响应：

| 场景 | HTTP | body |
|---|---|---|
| 用户名/密码长度 < 5 | `422` | `{"errors":[{"msg":"用户名长度至少为 5","param":"name","location":"body"},{"msg":"密码长度至少为 5","param":"password","location":"body"}]}` |
| 用户名或密码错误 | `401` | `{"error":"用户名或密码错误."}` |

### 1.4 `GET /api/auth/reg` 与 `POST /api/auth/reg`（注册）

`GET /api/auth/reg` → `200 {"reg":true}`。

`POST /api/auth/reg` 请求体（`recommenderUuid` **必须是 UUID 字符串**，缺失/为 null 会被拒）：

```json
{
  "name": "my_account_01",
  "password": "my_password_01",
  "recommenderUuid": "766cc58d-7f1e-4958-9a93-913400f378dc"
}
```

成功 `200`，响应结构与登录完全一致（含 `user` 与 `token`）。校验错误示例：

```json
{"errors":[{"value":null,"msg":"Invalid value","param":"recommenderUuid","location":"body"}]}
```

> 实现建议：注册前先 `GET /api/auth/reg` 判断 `reg` 是否为 `true`；`recommenderUuid` 可以用登录用户响应中的 `user.recommenderUuid`，没有就随机生成一个 UUID（仅做格式校验）。

### 1.5 JWT 结构

实测为一个 HS256 JWT，payload：

```json
{
  "iss": "https://asmr.one",
  "sub": "<用户名>",
  "aud": "https://asmr.one/api",
  "name": "<用户名>",
  "group": "user",
  "iat": 1793439359,
  "exp": 1824975359
}
```

`exp - iat = 31536000`（**365 天**）。自建 kikoeru-express 默认 `expiresIn = 2592000`（**30 天**，见 `config.js`）。

### 1.6 Token 的两种传递方式

1. **请求头**（推荐用于 JSON API）：`Authorization: Bearer <token>`
2. **查询参数**（媒体/图片/兼容自建服务器）：`?token=<token>`

服务端 `api.js` 的 `getToken()` 优先读 `Authorization: Bearer`，其次读 `req.query.token`，两种方式对全部 `/api` 路由都有效（实测 `GET /api/review?token=...`、`GET /api/version?token=...` 成功）。

媒体 URL 的约定格式（asmr.one 前端与 Flutter 客户端 KikoFlu 均如此）：

```
{host}/api/media/stream/{workId}/{fileId}?token={token}
{host}/api/media/download/{workId}/{fileId}?token={token}
```

> **重要：** 在 asmr.one 实测 `?token=abc` / 不带 token 的媒体请求同样返回 `200`（媒体路由未强制鉴权）；但自建服务器开启 `auth` 时必须带 token。客户端统一附加 token 最稳妥（URL 已含 `token=` 时不要重复追加）。

401 错误的三种文案（客户端可按 body 区分）：

| 情况 | body |
|---|---|
| 完全没带 token | `{"error":"No authorization token was found"}` |
| Bearer token 非法/过期 | `{"error":"invalid token"}` |
| `?token=` 格式损坏 | `{"error":"jwt malformed"}` |
| 登录失败（密码错） | `{"error":"用户名或密码错误."}` |

`401` 响应还可能带 `WWW-Authenticate: Bearer realm="Authorization Required"`。

### 1.7 匿名 vs 登录：实测矩阵

**不需要 token（匿名可用）**：

`GET /api/works`、`GET/POST /api/search/*`、`GET /api/work/{id}`、`GET /api/workInfo/{id}`、`GET /api/tracks/{id}`、`GET /api/tags/`、`/api/tags/{id}`、`/api/tags/{id}/works`、`/api/circles/*`、`/api/vas/`、`/api/vas/{uuid}/works`、`GET /api/cover/*`、`GET /api/media/stream|download/*`、`/api/auth/me`(GET)、`/api/auth/reg`、`/api/health`、`/api/config/shared`、`POST /api/recommender/popular`、`POST /api/recommender/recommend-for-user`、公开播放列表的 `GET /api/playlist/get-playlist-metadata` 与 `get-playlist-works`。

**需要 token**：

`GET /api/version`、所有 `/api/review*`（收藏/进度/评分）、`GET /api/playlist/get-playlists`、`get-default-mark-target-playlist`、`get-work-exist-status-in-my-playlists`、播放列表的创建/修改/删除/加入作品/点赞、`POST /api/vote/*`、`GET /api/config/admin`（需管理员）。

**一个容易踩的坑**：访问不存在的 `/api/xxx` 时，匿名请求会先被鉴权中间件拦截返回 `401 {"error":"No authorization token was found"}`；带合法 token 才返回 Express 默认的 **HTML 404**（`Cannot GET /api/xxx`）。因此不能把“401”当成“路由存在”的判断依据。

---

## 2. 作品列表 `GET /api/works` / `POST /api/works`

### 2.1 请求

```
GET {host}/api/works?order=create_date&sort=desc&page=1&pageSize=20&subtitle=0
```

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `page` | int ≥1 | 1 | 页码（`page=0` 会 400） |
| `pageSize` | int ≥1 | 20 | 每页数量。asmr.one 实测最大到 200 都正常返回（无硬上限）；自建服务器为固定值（默认 12），见第 12 章 |
| `order` | string | 实测按 `create_date` | 排序字段，枚举见下 |
| `sort` | `asc`\|`desc` | `desc` | 大小写敏感，其他值 400 |
| `seed` | int | 7/随机 | `order=random` 时的洗牌种子（`ORDER BY id % seed`）；`betterRandom` 忽略分页与 seed |
| `subtitle` | `0`\|`1` | 0 | `1` = 只返回有字幕的作品（实测 `totalCount` 62976 → 8058） |
| `nsfw` | int | – | asmr.one **接受但无效果**（0/1/2 均返回 62976）；自建服务器有效（0=不限，1=全年龄，2=仅 R18） |
| `keyword` | string | – | **在 `/api/works` 上无效**，查关键字请用 `/api/search` |
| `withPlaylistStatus[]` | string 可重复 | – | 传播放列表 UUID，返回的每个 work 增加 `playlistStatus` 映射（需要登录） |
| `localSubtitledWorks` | int[] | – | 仅 `POST` 时使用（本地字幕过滤），前端在 `subtitle=1` 且有本地字幕作品时改用 POST |
| `lyric` | string | – | 自建服务器用（`local` 等），asmr.one 无此参数 |

`order` 实测枚举（`api.asmr.one`）：

```
create_date | release | dl_count | price | rate_average_2dp |
review_count | id | nsfw | random | betterRandom
```

- 传其他值（如 `title`、`updated_at`、`trending`）→ `400`：
  `{"errors":[{"value":"title","msg":"Invalid value","param":"order","location":"query"}],"error":"order: Invalid value"}`
- `order=rating` 可通过校验但**返回空列表**（后端近似 bug），不要用。
- 自建 Number178 分支另有 `created_at`、`rating`，并要求 `nsfw`。

`withPlaylistStatus` 的数组写法（关键）：

```
GET /api/works?page=1&pageSize=2&withPlaylistStatus%5B%5D=da16fc35-5e68-4de7-a261-1293a352aa9c
```

返回的 work 会带：

```json
"playlistStatus": { "da16fc35-5e68-4de7-a261-1293a352aa9c": true }
```

若直接传 `withPlaylistStatus=uuid`（不带 `[]`）会 `400`，`param=withPlaylistStatus`。

POST 形式（前端在需要本地字幕过滤时使用）：

```http
POST {host}/api/works
Content-Type: application/json

{
  "order": "create_date",
  "sort": "desc",
  "page": 1,
  "pageSize": 20,
  "seed": 21,
  "subtitle": 0,
  "localSubtitledWorks": [],
  "withPlaylistStatus": []
}
```

响应与 GET 完全一致。

### 2.2 响应结构

```json
{
  "works": [ { /* Work 对象，见 2.3 */ } ],
  "pagination": {
    "currentPage": 1,
    "pageSize": 5,
    "totalCount": 62976
  }
}
```

> **注意**：`/api/works` 的分页对象字段是 `currentPage`；asmr.one 的播放列表接口用的是 `page`（见第 8 章）。两者不要混用。

### 2.3 Work（作品）字段完整树

以下为 `GET /api/works?page=1&pageSize=5` 中一个真实元素（`id=1684485`，省略部分 tags 元素，字段名与类型完全保真）：

```json
{
  "id": 1684485,
  "title": "【简体中文版】【败北狼狈堕落】快感绝顶忍者雪芽～我的孕术怎么可能输给你这杂鱼的肉棒～【哦吼淫叫】",
  "circle_id": 1010235,
  "name": "守铳骑士法科·约尔瑟夫",
  "nsfw": true,
  "release": "2026-10-01",
  "dl_count": 103,
  "price": 924,
  "review_count": 0,
  "rate_count": 0,
  "rate_average_2dp": 0,
  "rate_count_detail": [],
  "rank": null,
  "has_subtitle": true,
  "create_date": "2026-10-31",
  "vas": [
    { "id": "39f9f9b4-9e91-5e4b-8bfc-bc8cef7d1f67", "name": "涼貴涼" }
  ],
  "tags": [
    {
      "id": 70,
      "i18n": {
        "en-us": { "name": "Successive Orgasms", "history": [] },
        "ja-jp": { "name": "連続絶頂" },
        "zh-cn": { "name": "连续高潮", "history": [] }
      },
      "name": "连续高潮",
      "upvote": 0,
      "downvote": 0,
      "voteRank": 15,
      "voteStatus": 1
    }
  ],
  "language_editions": [
    { "lang": "JPN", "label": "日本語", "workno": "RJ01585466", "edition_id": 53774, "edition_type": "language", "display_order": 1 },
    { "lang": "CHI_HANS", "label": "簡体中文", "workno": "RJ01684484", "edition_id": 53774, "edition_type": "language", "display_order": 5 },
    { "lang": "CHI_HANT", "label": "繁体中文", "workno": "RJ01684486", "edition_id": 53774, "edition_type": "language", "display_order": 7 }
  ],
  "original_workno": "RJ01585466",
  "other_language_editions_in_db": [],
  "translation_info": {
    "lang": "CHI_HANS",
    "is_child": true,
    "is_parent": false,
    "is_original": false,
    "is_volunteer": false,
    "child_worknos": [],
    "parent_workno": "RJ01684484",
    "original_workno": "RJ01585466",
    "is_translation_agree": false,
    "translation_bonus_langs": [],
    "is_translation_bonus_child": false,
    "translation_status_for_translator": []
  },
  "work_attributes": "RG01010235,adl,male,SOU,SND,DLP,REV,CHI_HANS,497,070,496,526,448,505,182,114",
  "age_category_string": "adult",
  "duration": 4504,
  "source_type": "DLSITE",
  "source_id": "RJ01684485",
  "source_url": "https://www.dlsite.com/maniax/work/=/product_id/RJ01684485.html",
  "userRating": null,
  "circle": {
    "id": 1010235,
    "name": "守铳骑士法科·约尔瑟夫",
    "source_id": "RG01010235",
    "source_type": "DLSITE"
  },
  "samCoverUrl": "https://api.asmr.one/api/cover/1684485.jpg?type=sam",
  "thumbnailCoverUrl": "https://api.asmr.one/api/cover/1684485.jpg?type=240x240",
  "mainCoverUrl": "https://api.asmr.one/api/cover/1684485.jpg?type=main"
}
```

字段逐项说明：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | int | **asmr.one 内部作品 ID**（自建服务器是数字主键）。所有 `/api/work/{id}`、`/api/tracks/{id}`、`/api/cover/{id}`、`/api/review` 的 `work_id` 都用它，**不是** RJ 号 |
| `title` | string | 作品标题（可能是翻译版标题） |
| `circle_id` | int | 社团 ID（对应 `/api/circles/*`） |
| `name` | string | 社团名（与 `circle.name` 相同的冗余字段） |
| `nsfw` | bool | 是否 R18 |
| `release` | string | 发售日 `YYYY-MM-DD` |
| `dl_count` | int | DLsite 销量 |
| `price` | int | 价格（日元；0 表示免费/未知） |
| `review_count` | int | 评价数 |
| `rate_count` | int | 评分人数 |
| `rate_average_2dp` | number | 平均分（如 `4.72`；0 表示无评分）。名字带 2dp 但 JSON 是数字 |
| `rate_count_detail` | array | 评分分布 `[{review_point:1..5, count:int, ratio:int(百分比)}]`，无评分为 `[]` |
| `rank` | int\|null | 排名，实测多为 `null` |
| `has_subtitle` | bool | 是否有字幕（asmr.one 表示是否有 .vtt/字幕文本；判断字幕仍建议读曲目树，见 5.3） |
| `create_date` | string | 入库日期 `YYYY-MM-DD` |
| `vas` | array | 声优 `[{id:uuid-string, name:string}]`（id 是 UUID，不是数字） |
| `tags` | array | 标签，结构见下 |
| `language_editions` | array | DLsite 语言版本列表（`lang` 如 `JPN`/`CHI_HANS`/`CHI_HANT`） |
| `original_workno` | string\|null | 原版作品号 |
| `other_language_editions_in_db` | array | 本站库中的其他语言版本 `[{id,lang,title,source_id,is_original,source_type}]` |
| `translation_info` | object | 翻译关系，见示例；`lang`、`is_child`、`is_parent`、`parent_workno`、`original_workno` 等 |
| `work_attributes` | string | 逗号分隔属性串，含社团 `RG...`、年龄 `adl`、性别 `male`、语言 `CHI_HANS`、其后为标签 ID |
| `age_category_string` | string | `"adult"` 等 |
| `duration` | int | 总时长（秒），示例 4504 = 75 分钟 |
| `source_type` | string | `"DLSITE"`（部分作品可能为 `"ASMRONE"` 等） |
| `source_id` | string | 作品号，如 `RJ01684485`；**BJ/VJ/自定义 8 位码也在此字段**，客户端应视作不透明字符串 |
| `source_url` | string | DLsite 原始链接 |
| `userRating` | int\|null | 当前登录用户的评分（1-5），未评分/匿名 `null` |
| `review_text` | string\|null | 当前登录用户自己的评语（**仅作品详情 `/api/work/{id}`、`/api/review` 列表返回**；`/api/works` 列表不返回该字段） |
| `progress` | string\|null | 当前用户的收听状态：`marked`/`listening`/`listened`/`replay`/`postponed`（仅详情/复习列表） |
| `updated_at` | string\|null | 用户标记更新时间（详情为 `"YYYY-MM-DD HH:mm:ss"`，列表为 `"YYYY-MM-DD"`） |
| `user_name` | string\|null | 标记所属用户名 |
| `circle` | object | `{id,name,source_id,source_type}` |
| `samCoverUrl` | string | 缩略封面（sam）绝对 URL |
| `thumbnailCoverUrl` | string | 240x240 封面绝对 URL |
| `mainCoverUrl` | string | 主封面绝对 URL |
| `playlistStatus` | object\|null | 仅在请求带 `withPlaylistStatus[]` 时出现：`{ "<playlistUuid>": true/false }` |

`tags` 元素：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | int | 标签 ID |
| `name` | string | 当前显示名（随站点语言） |
| `i18n` | object | 多语言表：`en-us` / `ja-jp` / `zh-cn` → `{name, censored?, history?:[{name, deprecatedAt}]}` |
| `upvote` | int | 用户点赞数 |
| `downvote` | int | 用户点踩数 |
| `voteRank` | int | 投票排名（默认 15） |
| `voteStatus` | int | 1 = 官方默认标签；0 = 用户添加标签 |
| `myVote` | int | 当前用户投票：0 未投 / 1 支持 / 2 反对（**仅作品详情、且需登录**时出现） |

### 2.4 分页字段大小写/命名差异（必读）

| 接口 | pagination 字段 |
|---|---|
| `/api/works`、`/api/search/*`、`/api/tracks` 无、`/api/review`、`/api/{tags,circles,vas}/{id}/works` | `{ currentPage, pageSize, totalCount }` |
| `/api/playlist/*` 列表类 | `{ page, pageSize, totalCount }` |

客户端建议封装两个分页模型，或做字段兼容读取。

---

## 3. 搜索 `GET /api/search/{keyword}` / `POST /api/search/`

### 3.1 请求

```http
GET {host}/api/search/{URL编码后的keyword}?page=1&pageSize=20&order=create_date&sort=desc&subtitle=0&includeTranslationWorks=true
```

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `page` | int ≥1 | 1 | 页码 |
| `pageSize` | int | 20 | 每页数量（同 `/api/works`，无硬上限实测） |
| `order` / `sort` | string | 同 works | 排序，枚举同 2.1 |
| `subtitle` | `0`\|`1` | 0 | 只要带字幕作品 |
| `includeTranslationWorks` | bool | `true` | 是否包含翻译版本作品（asmr.one 上对普通搜索影响不明显） |
| `localSubtitledWorks` | int[] | – | 仅 POST 用 |
| `withPlaylistStatus[]` | uuid 可重复 | – | 需要登录；返回 `playlistStatus` |

POST 形式（关键词很长 > 约 500 字符、或需要 `localSubtitledWorks` 时用）：

```http
POST {host}/api/search/
Content-Type: application/json

{
  "keyword": "ASMR",
  "order": "create_date",
  "sort": "desc",
  "page": 1,
  "pageSize": 20,
  "subtitle": 0,
  "includeTranslationWorks": true,
  "localSubtitledWorks": [],
  "withPlaylistStatus": []
}
```

> `GET /api/search`、`GET /api/search/`（无关键词）返回与 `/api/works` 相同的全量列表，可用于“随便逛逛”。

响应结构与 `/api/works` 完全一致：`{ "works": [...], "pagination": { currentPage, pageSize, totalCount } }`。

### 3.2 关键词语法（高级搜索）

`keyword` 会被 URL 解码后按空格切分；多个条件为 **AND** 关系，前缀 `-` 为排除。特殊条件用 `$类型:值$` 包裹：

| 语法 | 含义 | 实测示例与结果 |
|---|---|---|
| `RJ01707990` | 按作品号精确搜索（大小写不敏感） | `totalCount=1`；`RJ790790`、`RJ1633013`（缺前导零/位数不符）多为 0 条 |
| `1707990` | 纯数字也可按内部 ID 命中 | `totalCount=1` |
| `NTR`、`修女 洗脑` | 标题/关键字，空格分词 AND | `NTR` → 5177 条 |
| `-催眠` | 排除含该词的作品 | `ASMR -催眠` → 17932 条 |
| `$tag:ASMR$` | 按标签名过滤（使用站点语言下的显示名） | 18360 条 |
| `$tag:被寝取/NTR$` | 中文标签名 | 2638 条 |
| `$circle:无糖可乐$` | 按社团名 | 176 条 |
| `$va:恋鈴桃歌$` | 按声优名 | 619 条 |
| `$duration:1h$` | 时长条件（h/m） | 34843 条 |
| `$rate:4.75$` | 评分条件 | 24008 条 |
| `$age:adult$` / `$age:general$` | 年龄分级 | adult → 55927 条 |
| `$sell:700$` | 销量条件（实测有效；具体比较语义未在源码确认） | 27730 条 |
| `$-price:1000$` | 价格条件（`-` 前缀表示反向/排除方向，来自 asmr-downloader 的真实用法） | – |
| `$-lang:JPN$` | 语言排除 | asmr-downloader 用法示例 |

组合示例（多条件 AND）：

```
$tag:ASMR$ $circle:HONEY NOIR$     → totalCount=1
$tag:ASMR$ $va:涼花みなせ$          → totalCount=469
RJ01707990 简体中文版              → totalCount=1
```

**编码要求**：整段 keyword 做一次 `Uri.encodeComponent`，中文直接传原文（不要二次编码）。例如：

```
GET https://api.asmr.one/api/search/$tag%3A%E8%A2%AB%E5%AF%9D%E5%8F%96%2FNTR%24?page=1&pageSize=20
```

客户端实现建议：把 `$tag:名称$`、`$circle:名称$`、`$va:名称$` 作为 UI 里的筛选 chip，拼接后整体编码发给 `/api/search/{keyword}`。

### 3.3 作品号（RJ/BJ/VJ/自定义 6-8 位）处理

- 前端正则（asmr.one `app.c5f7e7ac.js`）：`/^(RJ|VJ|BJ)(\d{6,8})$/`，即 **RJ/BJ/VJ + 6~8 位数字**。
- 8 位新码（如 `RJ01684485`）是当前主流；6 位旧码（如 `RJ123456`）也存在。搜索时保留前导零，`RJ01684485` 不能写成 `RJ1684485`（7 位会搜不到）。
- 自建 `Number178/kikoeru-express` 分支额外支持“自定义 6 或 8 位码”（README 明确写 “support RJ/BJ/VJ/Custom 6 or 8 digits code”），`source_id` 可能是任意自定义前缀。
- **客户端不要自己从 id 推 RJ 号**：显示作品号优先用 `source_id`，空则用 `/api/work/{id}` 的 `source_id`，再空才用 `RJ + 补齐 6 位(id)` 作为兜底。

---

## 4. 作品详情

### 4.1 `GET /api/work/{id}`

最常用的详情接口（`?v=2` 与不带参数**返回完全一致**，实测逐字节相同；前端/KikoFlu 仍习惯带 `v=2`）。

```
GET {host}/api/work/1707990?v=2
```

响应 = 第 2.3 节的完整 Work 对象 + 当前用户字段（下例为节省篇幅省略 `language_editions`、`translation_info` 等与 2.3 相同的字段）：

```json
{
  "id": 1707990,
  "title": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
  "circle_id": 1006034,
  "name": "无糖可乐",
  "nsfw": true,
  "release": "2026-10-01",
  "dl_count": 45,
  "price": 1870,
  "review_count": 0,
  "rate_count": 0,
  "rate_average_2dp": 0,
  "rate_count_detail": [],
  "rank": null,
  "has_subtitle": true,
  "create_date": "2026-10-31",
  "vas": [
    { "id": "89c286a1-b475-5d92-8bdd-c1902511069d", "name": "恋鈴桃歌" },
    { "id": "93064971-e6d3-54f7-b142-54802d56c672", "name": "ありのりあ" }
  ],
  "tags": [
    {
      "id": 48,
      "i18n": {
        "en-us": { "name": "Cuckoldry (Netorare)", "history": [] },
        "ja-jp": { "name": "寝取られ" },
        "zh-cn": { "name": "被NTR(苦主视角)", "history": [ { "name": "被寝取/NTR", "deprecatedAt": 1712218463247 } ] }
      },
      "name": "被寝取/NTR",
      "upvote": 0,
      "downvote": 0,
      "voteRank": 15,
      "voteStatus": 1,
      "myVote": 0
    }
  ],
  "work_attributes": "RG01006034,adl,male,SOU,SND,DLP,CHI_HANS,068,048,529,440,524,222,526",
  "age_category_string": "adult",
  "duration": 8331,
  "source_type": "DLSITE",
  "source_id": "RJ01707990",
  "source_url": "https://www.dlsite.com/maniax/work/=/product_id/RJ01707990.html",
  "userRating": null,
  "review_text": null,
  "progress": null,
  "updated_at": null,
  "user_name": null,
  "circle": {
    "id": 1006034,
    "name": "无糖可乐",
    "source_id": "RG01006034",
    "source_type": "DLSITE"
  },
  "samCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=sam",
  "thumbnailCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=240x240",
  "mainCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=main"
}
```

匿名请求**同样返回** `userRating/review_text/progress/updated_at/user_name`（值为 `null`）以及 `myVote`；登录且有标记后会被填充。实测 PUT 一条 review 后：

```json
"userRating": 5,
"review_text": "api probe review text",
"progress": "listening",
"updated_at": "2026-10-31 09:44:33",
"user_name": "<用户名>"
```

作品不存在时 `404`：`{"error":"未找到该音声"}`。

### 4.2 `GET /api/workInfo/{id}`

轻量元数据接口（匿名可用），与 `/api/work/{id}` 的区别：**不返回** `userRating`、`review_text`、`progress`、`updated_at`、`user_name`，`tags` 中也**没有** `myVote`。其余字段（含 `circle`、封面 URL、`translation_info` 等）相同。适合列表页批量预取或缓存元数据。

### 4.3 不存在的路由（别用）

- `GET /api/works/{id}` → 带 token 时 `404 HTML`，**不是详情接口**。
- `GET /api/work/{id}/tracks` → `404`，曲目请用 `/api/tracks/{id}`。
- `GET /api/review/{workId}` → `404`（asmr.one 没有按作品查公开评价的接口）。

---

## 5. 曲目树与媒体

### 5.1 `GET /api/tracks/{id}`

```
GET {host}/api/tracks/1707990?v=2
```

返回**根节点数组**（不是 `{tracks:[]}`）。`?v=2` 与不带参数实测完全一致（58397 字节相同）。

节点类型：`folder` / `audio` / `text` / `image` / `other`。

`folder` 节点：

```json
{ "type": "folder", "title": "复仇式绿奴play", "children": [ /* 递归 */ ] }
```

`audio` 节点（真实值）：

```json
{
  "type": "audio",
  "hash": "1707990/1965713",
  "title": "Track8 美奈.wav",
  "work": { "id": 1707990, "source_id": "RJ01707990", "source_type": "DLSITE" },
  "workTitle": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
  "mediaStreamUrl": "https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01707990/%E5%A4%8D%E4%BB%87%E5%BC%8F%E7%BB%BF%E5%A5%B4play/wav/Track8%20%E7%BE%8E%E5%A5%88.wav",
  "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01707990/%E5%A4%8D%E4%BB%87%E5%BC%8F%E7%BB%BF%E5%A5%B4play/wav/Track8%20%E7%BE%8E%E5%A5%88.wav",
  "streamLowQualityUrl": "https://fast.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01707990/%E5%A4%8D%E4%BB%87%E5%BC%8F%E7%BB%BF%E5%A5%B4play/wav/Track8%20%E7%BE%8E%E5%A5%88.m4a",
  "duration": 332.1215,
  "size": 63767368
}
```

`text` 节点（字幕/台本，真实值）：

```json
{
  "type": "text",
  "hash": "1707990/1965714",
  "title": "Track8 美奈.wav.vtt",
  "work": { "id": 1707990, "source_id": "RJ01707990", "source_type": "DLSITE" },
  "workTitle": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
  "mediaStreamUrl": "https://api.asmr.one/api/media/stream/1707990/1965714",
  "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01707990/%E5%A4%8D%E4%BB%87%E5%BC%8F%E7%BB%BF%E5%A5%B4play/wav/Track8%20%E7%BE%8E%E5%A5%88.wav.vtt",
  "duration": 329.704,
  "size": 5403
}
```

`image` 节点（真实值）：

```json
{
  "type": "image",
  "hash": "1707990/1965665",
  "title": "剧情介绍.jpg",
  "work": { "id": 1707990, "source_id": "RJ01707990", "source_type": "DLSITE" },
  "workTitle": "【简体中文版】...",
  "mediaStreamUrl": "https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01707990/.../%E5%89%A7%E6%83%85%E4%BB%8B%E7%BB%8D.jpg",
  "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01707990/.../%E5%89%A7%E6%83%85%E4%BB%8B%E7%BB%8D.jpg",
  "size": 1170495
}
```

节点字段表：

| 字段 | 出现于 | 类型 | 说明 |
|---|---|---|---|
| `type` | 全部 | string | `folder` / `audio` / `text` / `image` / `other` |
| `title` | 全部 | string | 文件或文件夹名 |
| `children` | folder | array | 子节点 |
| `hash` | 非 folder | string | `"{workId}/{fileIndex}"`，媒体接口的路径参数 |
| `work` | 非 folder | object | `{id, source_id, source_type}`（asmr.one 扩展字段） |
| `workTitle` | 非 folder | string | 作品标题 |
| `mediaStreamUrl` | 非 folder | string | **播放用绝对 URL**（asmr.one 为 CDN 或 `api.asmr.one/api/media/stream/{hash}`） |
| `mediaDownloadUrl` | 非 folder | string | 下载用绝对 URL（CDN `/download/` 或 `api.asmr.one/api/media/download/{hash}`） |
| `streamLowQualityUrl` | 部分 audio | string | 低码率 `.m4a` 流（`fast.kiko-play-niptan.one`），无则 `""` |
| `duration` | audio / text(vtt) | number | 秒，浮点 |
| `size` | 非 folder | int | 字节数 |

曲目不存在时 `404`：`{"error":"未找到该音声"}`；作品目录未扫描到时可能 `500 {"error":"获取文件列表失败，请检查文件是否存在或重新扫描清理"}`。

### 5.2 媒体：音频流 / 下载

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET`/`HEAD` | `/api/media/stream/{workId}/{fileId}[?token=]` | 在线播放（inline） |
| `GET`/`HEAD` | `/api/media/download/{workId}/{fileId}[?token=][&action=download]` | 下载（`Content-Disposition: attachment`） |

实测（`https://api.asmr.one/api/media/stream/1707990/1965687`）：

```
HTTP/1.1 200 OK
Content-Type: audio/mpeg
Content-Length: 16539840
Accept-Ranges: bytes
```

带 `Range: bytes=0-1023`：

```
HTTP/1.1 206 Partial Content
Content-Range: bytes 0-1023/16539840
Content-Type: audio/mpeg
```

下载端点实测带：

```
Content-Disposition: attachment
Content-Type: audio/mpeg
Accept-Ranges: bytes
```

要点：

- **Range 请求可用**，音频/图片/文本均支持（文本返回整段 `200`）。
- asmr.one 实测**匿名即可**访问 stream/download（`?token=abc` 也返回 200）；但客户端仍建议按统一规则附加 token，以兼容开启认证的自建服务器。
- 文本文件走 stream：`Content-Type: text/plain; charset=UTF-8`；走 download：按扩展名返回 `text/vtt; charset=utf-8` 等，且 `Content-Disposition: attachment`。
- `.flac` 在自建服务器会被显式设为 `audio/flac`（兼容 iOS）。
- asmr.one 的音频/图片 `mediaStreamUrl` 直接指向 CDN，**优先使用节点里下发的 URL**；CDN 实测：`Access-Control-Allow-Origin: *`、`Accept-Ranges: bytes`、`Cache-Control: max-age=14400`，路径形如：

```
https://raw.kiko-play-niptan.one/media/stream/daily/{入库日期}/{RJ号}/{URL编码后的目录}/{文件名}
https://raw.kiko-play-niptan.one/media/download/daily/...
https://fast.kiko-play-niptan.one/media/stream/daily/...   （低码率 m4a）
```

> 这些 CDN 域名/路径属于“服务端下发数据”，不要在客户端硬编码拼接，只做兜底。

### 5.3 字幕 / LRC

asmr.one **没有独立的 `/api/media/subtitle/{id}` 端点**；字幕就是曲目树里的 `text` 节点：

- 支持的扩展名：`.vtt`、`.srt`、`.ass`、`.lrc`、`.txt`（`.txt` 多为台本，不是时间轴字幕）。
- asmr.one 的曲目树里，字幕以**同名 `.vtt` 文本节点**的形式与音频并列（实测带中文字幕的作品每个音频旁都有 `xxx.mp3.vtt` 节点），前端据此把字幕与音频配对。
- 字幕内容获取：
  - 首选节点自带的 `mediaStreamUrl`（绝对 URL，asmr.one 文本节点指向 `https://api.asmr.one/api/media/stream/{hash}`）；
  - 或自行构造 `{host}/api/media/stream/{hash}?token={token}`。
  - **不要用 `.vtt` 节点的 `mediaDownloadUrl` 当播放字幕**（那是 CDN `/download/`，返回附件头）。
- 匹配规则（asmr.one 前端）：取 text 节点中扩展名为 `.lrc/.vtt/.srt/.ass` 的文件，与音频标题比对文件主名（例如去掉 `.mp3`/`.wav` 再比较）。
- 自建 kikoeru-express 另有：
  - `GET /api/media/check-lrc/{id}/{index}` → `{result: boolean, message, hash}`（查找同名 `.lrc` 的 hash）；
  - Number178 分支有 `/api/lyric/translate*` 系列（字幕翻译工作者 API，普通播放客户端不用）。

### 5.4 封面

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET`/`HEAD` | `/api/cover/{workId}.jpg?type=main` | 主封面（约 60KB，`image/jpeg`，`Cache-Control: public, max-age=604800`） |
| `GET`/`HEAD` | `/api/cover/{workId}.jpg?type=sam` | 小图（约 10KB） |
| `GET`/`HEAD` | `/api/cover/{workId}.jpg?type=240x240` | 240x240 缩略图（约 14KB） |
| `GET`/`HEAD` | `/api/cover/{workId}` | 不带扩展名也可（实测 200，服务端默认图） |

- `type` 只接受 `main` / `sam` / `240x240` / `360x360`；非法值返回 `400`：
  `{"errors":[{"value":"thumb","msg":"Invalid value","param":"type","location":"query"}],"error":"type: Invalid value"}`
- `type=360x360` 在 asmr.one 实测返回 **404**（带占位 jpg 内容），客户端不要依赖。
- 封面**匿名可用**，不需要 token；asmr.one 的作品对象里已下发 `mainCoverUrl/samCoverUrl/thumbnailCoverUrl`，优先直接用。
- 自建服务器封面路由是 `/api/cover/:id`（无 `.jpg` 后缀，`type` 同样支持四种），且可能需要 `?token=`。

### 5.5 URL 构造规则（Flutter 实现）

给定 `apiBase`（例如 `https://api.asmr.one`）与 token：

```text
作品列表/详情/搜索：
  {apiBase}/api/works?page=1&pageSize=20&order=create_date&sort=desc&subtitle=0
  {apiBase}/api/search/{Uri.encodeComponent(keyword)}?page=1&pageSize=20
  {apiBase}/api/work/{workId}?v=2
曲目树：
  {apiBase}/api/tracks/{workId}?v=2
音频播放（节点无 mediaStreamUrl 时兜底）：
  {apiBase}/api/media/stream/{node.hash}?token={token}      // hash 形如 "1707990/1965687"
音频下载：
  {apiBase}/api/media/download/{node.hash}?token={token}
字幕文本：
  {apiBase}/api/media/stream/{textNode.hash}?token={token}
封面（作品对象无封面 URL 时兜底）：
  {apiBase}/api/cover/{workId}.jpg?type=main
  {apiBase}/api/cover/{workId}.jpg?type=sam
  {apiBase}/api/cover/{workId}.jpg?type=240x240
```

拼接 token 的规则（来自 KikoFlu + asmr.one 前端）：

1. URL 已含 `token=` → 不追加；
2. URL 已含 `?` → 用 `&token=`；
3. 自建服务器的媒体 URL 可能是相对路径（`/api/media/stream/...`）→ 先拼 `apiBase` 的 origin；
4. asmr.one 下发的绝对 CDN URL 不要改写，也不要强行拼接 `{host}/api/...`。

---

## 6. 标签 / 社团 / 声优

三个“元数据目录”接口结构一致，均可匿名访问。

### 6.1 标签

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/api/tags/` | 全量标签数组（约 65KB），元素 `{id,name,i18n,count}` |
| `GET` | `/api/tags/{id}` | 单个标签（无 `count`） |
| `GET` | `/api/tags/{id}/works` | 该标签下的作品，参数/响应同 `/api/works` |

`GET /api/tags/` 元素示例：

```json
{
  "id": 48,
  "name": "被寝取/NTR",
  "i18n": {
    "en-us": { "name": "Cuckoldry (Netorare)", "history": [] },
    "ja-jp": { "name": "寝取られ" },
    "zh-cn": {
      "name": "被NTR(苦主视角)",
      "history": [
        { "name": "被寝取/NTR", "deprecatedAt": 1712218463247 },
        { "name": "被NTR", "deprecatedAt": 1754969048203 }
      ]
    }
  },
  "count": 2638
}
```

`GET /api/tags/48` → 去掉 `count` 的同结构对象。不存在时 `404 {"error":"标签48不存在"}`。

`GET /api/tags/48/works?page=1&pageSize=20&order=dl_count&sort=desc` → `{works, pagination}`，与 `/api/works` 相同。

> **注意**：`/api/works?tag=48` **不生效**（参数被忽略，返回全站列表）。按标签找作品请用 `/api/tags/{id}/works` 或 `/api/search/$tag:名称$`。

### 6.2 社团（Circle）

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/api/circles/` | 全量社团数组，约 302KB，元素 `{id,name,count,i18n}` |
| `GET` | `/api/circles/{id}` | 单个社团 `{id,name,source_type,source_id,i18n}` |
| `GET` | `/api/circles/{id}/works` | 该社团作品，参数/响应同 `/api/works` |

示例：

```json
{ "id": 1006034, "name": "无糖可乐", "count": 176, "i18n": {} }
```

```json
{ "id": 1006034, "name": "无糖可乐", "source_type": "DLSITE", "source_id": "RG01006034", "i18n": {} }
```

### 6.3 声优（VA）

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/api/vas/` | 全量声优数组，元素 `{id:"UUID字符串",name,count,i18n}` |
| `GET` | `/api/vas/{uuid}/works` | 该声优作品，参数/响应同 `/api/works` |
| `GET` | `/api/vas/{id}` | **asmr.one 实际不可用**：id 校验要求整数，UUID 会 400；数字 ID 又 404（`{"error":"声优1不存在"}`） |

示例：

```json
{ "id": "89c286a1-b475-5d92-8bdd-c1902511069d", "name": "恋鈴桃歌", "count": 619, "i18n": {} }
```

> 客户端如需要声优详情，从 `/api/vas/` 全量列表里按 UUID 查找即可；作品里的 `vas[].id` 就是该 UUID。

### 6.4 i18n 结构

标签/社团/声优的 `i18n` 是语言键映射：`en-us` / `ja-jp` / `zh-cn`（少数还有其他），值可能包含：

```json
{
  "name": "当前语言名称",
  "censored": "和谐/替代显示名（可选）",
  "history": [ { "name": "旧名称", "deprecatedAt": 1712218463247 } ]
}
```

客户端根据 UI 语言取对应键，缺失时回退到顶层 `name`。

---

## 7. 播放列表（ASMR.one 扩展 API）

> 这一整套 `/api/playlist/*` 是 asmr.one 在 Kikoeru 基础上的扩展，**自建 kikoeru-express v0.6.2 没有**（自建见第 12 章）。
> 所有写操作都必须带 `Content-Type: application/json`；不带会被当成表单，导致 `400 Invalid value`。
> 除特别说明外均需要登录 token。

### 7.1 端点一览

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/api/playlist/get-playlists?page=1&pageSize=12&filterBy=all` | 我的播放列表（`filterBy=all` 或 `liked`） |
| `GET` | `/api/playlist/get-playlist-metadata?id={uuid}` | 单个列表元数据（公开列表可匿名） |
| `GET` | `/api/playlist/get-playlist-works?id={uuid}&page=1&pageSize=12` | 列表内作品（公开列表可匿名） |
| `GET` | `/api/playlist/get-default-mark-target-playlist` | 获取“默认快速标记”的列表（系统 `__SYS_PLAYLIST_MARKED`） |
| `GET` | `/api/playlist/get-work-exist-status-in-my-playlists?workID={id}&page=1&pageSize=12&version=2` | 某作品是否已在各列表 |
| `POST` | `/api/playlist/create-playlist` | 创建列表 |
| `POST` | `/api/playlist/edit-playlist-metadata` | 修改列表名称/隐私/描述 |
| `POST` | `/api/playlist/delete-playlist` | 删除自己的列表 |
| `POST` | `/api/playlist/like-playlist` | 收藏别人的列表 |
| `POST` | `/api/playlist/remove-like-playlist` | 取消收藏列表 |
| `POST` | `/api/playlist/add-works-to-playlist` | 向列表添加作品 |
| `POST` | `/api/playlist/remove-works-from-playlist` | 从列表移除作品 |

### 7.2 列表对象（Playlist）

```json
{
  "id": "da16fc35-5e68-4de7-a261-1293a352aa9c",
  "user_name": "guest",
  "privacy": 0,
  "locale": "",
  "playback_count": 0,
  "name": "__SYS_PLAYLIST_MARKED",
  "description": "",
  "created_at": "2026-10-31 09:35:59",
  "updated_at": "2026-10-31 09:44:12",
  "works_count": 1,
  "latestWorkID": null,
  "mainCoverUrl": "/statics/no-image.jpg"
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string(UUID) | 列表 ID |
| `user_name` | string | 所有者 |
| `privacy` | int | **0 = 私享**、1 = 不公开（知道链接可看）、2 = 公开 |
| `locale` | string | 语言（如 `"zh-cn"`，系统列表为 `""`） |
| `playback_count` | int | 播放次数 |
| `name` | string | 名称；系统列表为 `__SYS_PLAYLIST_MARKED`（我标记的）/ `__SYS_PLAYLIST_LIKED`（我喜欢的） |
| `description` | string | 描述 |
| `created_at` / `updated_at` | string | `"YYYY-MM-DD HH:mm:ss"`（服务器本地时间） |
| `works_count` | int | 作品数 |
| `latestWorkID` | int\|null | 最新作品 ID（列表接口返回，创建接口不返回） |
| `mainCoverUrl` | string | 相对路径（如 `/statics/no-image.jpg`）或绝对 URL；需要拼 `apiBase` 并酌情加 token |
| `liked_count` | int | 被收藏数（创建/编辑元数据接口返回） |

### 7.3 `GET /api/playlist/get-playlists`

```
GET {host}/api/playlist/get-playlists?page=1&pageSize=12&filterBy=all
Authorization: Bearer <token>
```

- `filterBy` 枚举：`all`（默认）、`liked`；其他值 400。
- 响应：

```json
{
  "playlists": [ /* Playlist 对象数组 */ ],
  "pagination": { "page": 1, "pageSize": 12, "totalCount": 2 }
}
```

注意这里的 `pagination` 是 `page` 而不是 `currentPage`。账号注册后自动拥有两个系统列表（MARKED、LIKED）。

### 7.4 创建 / 编辑 / 删除

创建：

```http
POST {host}/api/playlist/create-playlist
Content-Type: application/json
Authorization: Bearer <token>

{
  "name": "apiprobe",
  "privacy": 0,
  "locale": "zh-cn",
  "description": "probe",
  "works": [1707990]
}
```

成功 `200`：

```json
{
  "id": "3efcad88-47c4-4971-9a18-c5f049d83941",
  "user_name": "<用户名>",
  "privacy": 0,
  "locale": "zh-cn",
  "playback_count": 0,
  "name": "apiprobe",
  "description": "probe",
  "created_at": "2026-10-31 09:44:11",
  "updated_at": "2026-10-31 09:44:11",
  "works_count": 1,
  "liked_count": 0
}
```

> 字段校验：`name` 必填（最长 100，前端表单限制）、`privacy` 0/1/2、`locale` 建议 BCP-47 小写（`zh-cn`/`ja-jp`/`en-us`）、`works` 为作品 **id（int）** 数组。缺字段/类型错会返回 400：
> `{"errors":[{"msg":"Invalid value","param":"name","location":"body"}],"error":"name: Invalid value"}`。

编辑（body 为嵌套 `data`）：

```http
POST {host}/api/playlist/edit-playlist-metadata
Content-Type: application/json

{
  "id": "3efcad88-47c4-4971-9a18-c5f049d83941",
  "data": { "name": "apiprobe_edit", "privacy": 1, "description": "probe edited" }
}
```

返回更新后的 Playlist 对象。

删除：

```http
POST {host}/api/playlist/delete-playlist
Content-Type: application/json

{ "id": "3efcad88-47c4-4971-9a18-c5f049d83941" }
```

响应：`{"id":"3efcad88-47c4-4971-9a18-c5f049d83941"}`。

### 7.5 收藏 / 取消收藏列表

```http
POST {host}/api/playlist/like-playlist         body: {"id":"<listUuid>"}
POST {host}/api/playlist/remove-like-playlist  body: {"id":"<listUuid>"}
```

收藏自己的列表会返回 400：`{"error":"playlist.canNotLikeOwnPlaylist"}`（注意这是 **i18n key**，客户端需要映射成本地化文案）。
列表不存在：`{"error":"playlist.playlistNotFound"}`。

### 7.6 增删作品

```http
POST {host}/api/playlist/add-works-to-playlist
Content-Type: application/json

{ "id": "da16fc35-5e68-4de7-a261-1293a352aa9c", "works": [1707990] }
```

响应：`{"id":"da16fc35-...","rowCount":1}`。

```http
POST {host}/api/playlist/remove-works-from-playlist
Content-Type: application/json

{ "id": "<listUuid>", "works": [1707990] }
```

> `works` 是**作品 id（int）数组**；KikoFlu 的 comment 里写 `List<String>` 是笔误，实测 int 可用。

### 7.7 查询列表详情 / 列表内作品

```
GET {host}/api/playlist/get-playlist-metadata?id={uuid}
GET {host}/api/playlist/get-playlist-works?id={uuid}&page=1&pageSize=12
```

`get-playlist-metadata` 响应 = Playlist 对象 + `liked_count`（**没有** `latestWorkID`/`mainCoverUrl`，实测）：

```json
{
  "id": "da16fc35-5e68-4de7-a261-1293a352aa9c",
  "user_name": "<用户名>",
  "privacy": 0,
  "locale": "",
  "playback_count": 0,
  "name": "__SYS_PLAYLIST_MARKED",
  "description": "",
  "created_at": "2026-10-31 09:35:59",
  "updated_at": "2026-10-31 09:35:59",
  "works_count": 0,
  "liked_count": 0
}
```

`get-playlist-works` 响应 = `{works, pagination:{page,pageSize,totalCount}}`；其中 work 额外带：

```json
"playlist_rel_created_at": "2026-10-31 09:44:12",
"playlist_rel_updated_at": "2026-10-31 09:44:12"
```

> 权限：`privacy=2` 的公开列表**无需 token 即可读取** metadata 与 works（实测 200）；`privacy=0` 私有列表匿名访问返回 `404 {"error":"playlist.playlistNotFound"}`（不是 401）。客户端处理“分享链接”时按 404 兜底。

### 7.8 默认标记列表 / 作品存在状态

```
GET {host}/api/playlist/get-default-mark-target-playlist
```

返回一个 Playlist 对象（默认是 `__SYS_PLAYLIST_MARKED`）。

```
GET {host}/api/playlist/get-work-exist-status-in-my-playlists?workID=1707990&page=1&pageSize=12&version=2
```

```json
{
  "playlists": [
    {
      "id": "da16fc35-5e68-4de7-a261-1293a352aa9c",
      "user_name": "<用户名>",
      "privacy": 0,
      "locale": "",
      "playback_count": 0,
      "name": "__SYS_PLAYLIST_MARKED",
      "description": "",
      "created_at": "2026-10-31 09:35:59",
      "updated_at": "2026-10-31 09:44:12",
      "works_count": 1,
      "exist": true
    }
  ],
  "pagination": { "page": 1, "pageSize": 12, "totalCount": 2 }
}
```

`exist` 表示该作品是否已在此列表中。配合 `add-works-to-playlist` / `remove-works-from-playlist` 实现 UI 的“加入列表”勾选。

---

## 8. 收藏 / 进度 / 评分 / 评语（`/api/review`）

asmr.one 把“收听状态 + 评分 + 评语”全部建模在 review 上（一个用户对每个作品至多一条），**没有** `/api/works/{id}/play`、`/api/works/{id}/played`、`/api/progress/{id}` 这些端点（实测 404）。Kikoeru 的 5 种进度即 `progress` 字段。

### 8.1 `PUT /api/review` 写入/更新

```http
PUT {host}/api/review
Content-Type: application/json
Authorization: Bearer <token>

{
  "work_id": 1707990,
  "rating": 5,
  "review_text": "api probe review text",
  "progress": "listening"
}
```

- `work_id`：**int**（作品内部 id，不是 RJ 号），必填。
- `rating`：int 1-5，可选。
- `review_text`：string，可选（评语）。
- `progress`：可选，枚举 `marked | listening | listened | replay | postponed`。
  - `marked` 想听 / `listening` 在听 / `listened` 听过 / `replay` 重听 / `postponed` 搁置。

成功 `200`：`{"message":"更新成功"}`。校验失败 `400`：

```json
{"errors":[{"value":"bogus","msg":"Invalid value","param":"progress","location":"body"}],"error":"progress: Invalid value"}
```

### 8.2 `GET /api/review` 查询我的标记列表

```
GET {host}/api/review?page=1&pageSize=20&order=updated_at&sort=desc&filter=listening
Authorization: Bearer <token>
```

| 参数 | 说明 |
|---|---|
| `page` / `pageSize` | 分页（asmr.one 实测 `pageSize=20` 默认） |
| `order` / `sort` | 实测 `updated_at`/`desc` 可用 |
| `filter` | 可选，枚举 `marked` / `listening` / `listened` / `replay` / `postponed`；非法值 400 |

响应（作品列表 + 用户字段）：

```json
{
  "works": [
    {
      "id": 1707990,
      "title": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
      "circle_id": 1006034,
      "name": "无糖可乐",
      "nsfw": true,
      "release": "2026-10-01",
      "dl_count": 45,
      "price": 1870,
      "review_count": 0,
      "rate_count": 0,
      "rate_average_2dp": 0,
      "rate_count_detail": [],
      "rank": null,
      "has_subtitle": true,
      "create_date": "2026-10-31",
      "vas": [],
      "tags": [],
      "language_editions": [],
      "original_workno": null,
      "other_language_editions_in_db": [],
      "translation_info": { "lang": null, "is_child": false, "is_parent": false, "is_original": true, "is_volunteer": false, "child_worknos": [], "parent_workno": null, "original_workno": null, "is_translation_agree": false, "translation_bonus_langs": [], "is_translation_bonus_child": false, "translation_status_for_translator": [] },
      "work_attributes": "RG01006034,adl,male,SOU,SND,DLP,CHI_HANS,048,068,222,440,524,526,529",
      "age_category_string": "adult",
      "duration": 8331,
      "source_type": "DLSITE",
      "source_id": "RJ01707990",
      "source_url": "https://www.dlsite.com/maniax/work/=/product_id/RJ01707990.html",
      "userRating": 5,
      "review_text": "api probe review text",
      "progress": "listening",
      "updated_at": "2026-10-31",
      "user_name": "<用户名>",
      "circle": { "id": 1006034, "name": "无糖可乐", "source_id": "RG01006034", "source_type": "DLSITE" },
      "samCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=sam",
      "thumbnailCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=240x240",
      "mainCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=main"
    }
  ],
  "pagination": { "currentPage": 1, "pageSize": 5, "totalCount": 1 }
}
```

- 列表里 `updated_at` 是 **日期**（`YYYY-MM-DD`），详情里是 **日期时间**（`YYYY-MM-DD HH:mm:ss`）。
- 实测带 `work_id=1707990` 查询参数也会被忽略（仍返回全部我的 review 列表）；asmr.one 没有“单作品公开评价”接口。
- `filter` 不传时返回全部标记。

### 8.3 `DELETE /api/review` 删除标记

```
DELETE {host}/api/review?work_id=1707990
Authorization: Bearer <token>
```

响应：`{"message":"删除标记成功"}`。删除后作品详情里的 `userRating/review_text/progress` 恢复 `null`。

### 8.4 客户端数据流建议

1. 打开作品详情：`GET /api/work/{id}` → 用 `progress`、`userRating`、`review_text` 初始化 UI。
2. 用户点“想听/在听/听过/重听/搁置”或评分：`PUT /api/review`（只传变化的字段也可以，例如 `{"work_id":id,"progress":"listened"}`）。
3. “我的列表”页面：`GET /api/review?filter=...&order=updated_at&sort=desc&page=...`。
4. 取消标记：`DELETE /api/review?work_id=...`。
5. 公开聚合评分展示 `rate_average_2dp`、`rate_count`、`rate_count_detail`（来自 Work 对象），不要在 asmr.one 上调按作品查评价的接口。

> 自建 kikoeru-express 同样有 `/api/review`（语义一致），另外还支持 `?starOnly=true|false`、`?progressOnly=true|false` 两个查询参数（见第 12.6 节）。

---

## 9. 标签投票 / 编辑

### 9.1 `POST /api/vote/vote-work-tag`

```http
POST {host}/api/vote/vote-work-tag
Content-Type: application/json
Authorization: Bearer <token>

{ "workID": 1707990, "tagID": 48, "status": 1 }
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `workID` | int | 作品 id |
| `tagID` | int | 标签 id |
| `status` | int | 0 = 取消投票，1 = 支持（upvote），2 = 反对（downvote） |

成功：`{"success":true}`。作品详情的 `tags[].myVote`、`upvote`、`downvote` 会更新。

### 9.2 `POST /api/vote/attach-tags-to-work`

```http
POST {host}/api/vote/attach-tags-to-work
Content-Type: application/json

{ "workID": 1707990, "tagIDs": [48, 497] }
```

实测当前账号返回：

```json
{"error":"vote.mustBindEmailFirst"}
```

即**需要先绑定邮箱**才能给作品添加标签；asmr.one 没有公开的“绑定邮箱”API（账号 `email` 字段为 null）。客户端应把该错误码映射为“请到网页端绑定邮箱后再试”，或直接隐藏“添加标签”功能。

### 9.3 字段语义回顾

- `tag.voteStatus`：1 = 官方标签；0 = 用户添加的标签。
- `tag.myVote`：0 未投 / 1 支持 / 2 反对（仅详情、需登录）。
- `tag.voteRank`：投票排名，用于展示热门标签。
- `upvote` / `downvote`：全站累计票数。

---

## 10. 推荐（Recommender）

均为 `POST`（`GET` 会 404），`Content-Type: application/json`。asmr.one 实测**匿名可用**。

### 10.1 `POST /api/recommender/popular` —— 热门推荐

```http
POST {host}/api/recommender/popular

{
  "keyword": " ",
  "page": 1,
  "pageSize": 20,
  "subtitle": 0,
  "localSubtitledWorks": [],
  "withPlaylistStatus": []
}
```

响应：`{works:[...], pagination:{currentPage,pageSize,totalCount}}`。返回热门作品（实测首条如 id=1700554）。

### 10.2 `POST /api/recommender/recommend-for-user` —— 个性化推荐

```http
POST {host}/api/recommender/recommend-for-user

{
  "keyword": " ",
  "recommenderUuid": "8df288a7-32a7-4e85-a614-fc617ec5e751",
  "page": 1,
  "pageSize": 20,
  "subtitle": 0,
  "localSubtitledWorks": [],
  "withPlaylistStatus": []
}
```

响应同上。`recommenderUuid` 可省略/可任意 UUID（实测匿名与随机 UUID 都返回同样列表；2026-10-31 实测响应里**没有** `uuid` 字段，旧客户端 KikoFlu 中“未登录调用会返回注册用 uuid”的逻辑已不适用）。

### 10.3 `POST /api/recommender/item-neighbors` —— 相似作品

```http
POST {host}/api/recommender/item-neighbors

{ "keyword": "", "itemId": "1707990", "localSubtitledWorks": [], "withPlaylistStatus": [] }
```

`itemId` 需要**字符串**（传 int 会 400，且校验器会报两次）。实测返回空：`{"works":[],"pagination":{"currentPage":1,"pageSize":20,"totalCount":0}}`，客户端可调用但要做好空列表兜底。

### 10.4 `POST /api/recommender/feedback` —— 推荐反馈

```http
POST {host}/api/recommender/feedback

{ "type": "<枚举>", "recommenderUuid": "<uuid>", "itemId": 1707990 }
```

`type` 的具体枚举未在源码/探测中确定（`like`/`upvote`/数字均 400）。除非有明确需求，建议客户端暂不调用。

---

## 11. 版本 / 配置 / 健康检查

### 11.1 `GET /api/version`（需要 token）

```json
{
  "current": "0.6.0-rc.5",
  "latest_stable": "v0.6.2",
  "latest_release": "v0.6.2",
  "update_available": true,
  "notifyUser": false,
  "lockFileExists": false,
  "lockReason": null
}
```

用于客户端显示服务器版本/升级提示。匿名请求 401。

### 11.2 `GET /api/config/shared`（匿名）

```json
{ "sharedConfig": { "rewindSeekTime": 5, "forwardSeekTime": 30 } }
```

播放器“快退 5 秒 / 快进 30 秒”的服务端共享配置，客户端可读取后作为默认值。

### 11.3 `GET /api/config/admin`（管理员）

非管理员/匿名：`401 {"error":"只有 admin 账号能读取管理配置文件."}`。普通客户端不要调用。

### 11.4 `GET /api/health`（匿名）

返回**纯文本** `OK`（`Content-Type: text/html; charset=utf-8` 或 `text/plain`，不同部署可能不同）。连通性测试请判断 HTTP 200，不要用 `jsonDecode`。

### 11.5 不存在的配置路由

- `GET /api/config` → 带 token 时 404 HTML；匿名 401。**asmr.one 没有公开的“站点名称/版本”配置接口**（版本用 `/api/version`，但需要登录）。
- `GET /api/credentials` → 404。
- `GET /api/me` → 302 到 `/api/auth/me`。

---

## 12. 自建 kikoeru-express 差异（兼容层）

> 面向：用户填 `http://192.168.x.x:8888` 或反向代理域名。源码基线：
> `kikoeru-project/kikoeru-express`（unstable）与 `Number178/kikoeru-express`（alpha，支持 6/8 位 RJ/BJ/VJ/自定义码 + 播放历史 + 字幕翻译）。
> asmr.one 的后端 API 基本是这一系的分支演化（媒体 URL 形如 `/api/media/stream/{id}/{index}`、曲目 `hash = "id/index"`），因此两套 API 高度相似，主要差异如下。

### 12.1 服务与认证

- 默认监听 `http://[::]:8888`（`config.listenPort`），可配置 HTTPS（`httpsPort` 默认 8443）；`behindProxy` 时需反代设置 `X-Forwarded-For`。
- `config.auth`：**生产环境默认 `true`**，开发环境默认 `false`。关闭时所有接口匿名可用且 `req.user.name = 'admin'`；`GET /api/auth/me` 返回 `{user:{name:"admin",group:"administrator"}, auth:false}`（注意：**自建 v0.6.x 没有 `loggedIn`/`reg`/`email`/`recommenderUuid` 字段**）。
- 登录：`POST /api/auth/me`，body `{name,password}` → `{token}`（**只返回 token，不返回 user**）；失败 `401 {"error":"用户名或密码错误."}`；参数校验失败为 `422 {errors:[...]}`。
- JWT 有效期 `expiresIn = 2592000`（30 天），HS256，`jwtsecret` 在 `config.json` 中随机生成。
- Token 传递：`Authorization: Bearer` 或 `?token=`（`api.js` 的 `getToken` 同时支持）；`/api/auth/me`、`/api/health` 在鉴权白名单内。
- 401 文案与 asmr.one 相同：`{"error":"No authorization token was found"}` / `{"error":"invalid token"}`。

### 12.2 作品列表

```
GET {host}/api/works?page=1&order=release&sort=desc&seed=7&nsfw=0&lyric=
```

| 参数 | 说明 |
|---|---|
| `page` | 页码 |
| `order` | `release`（默认）、`rating`、`dl_count`、`review_count`、`price`、`rate_average_2dp`、`id`、`nsfw`、`created_at`、`random`、`betterRandom`（Number178 alpha） |
| `sort` | `desc`（默认）/`asc` |
| `nsfw` | 0=不限、1=全年龄、2=仅 R18 |
| `seed` | random 洗牌种子 |
| `lyric` | 本地字幕过滤（如 `local`），空=不过滤 |

**分页大小由服务端固定**（`config.pageSize`，默认 12）：即使传 `pageSize=40` 也不会变，必须读响应 `pagination.pageSize`。`betterRandom` 只返回 1 条且不支持分页。

### 12.3 详情 / 曲目

- `GET /api/work/{id}`：作品详情（无 `/api/workInfo`；老版本没有该聚合元数据接口）。
- `GET /api/tracks/{id}`：曲目树，节点格式同上（`folder/audio/text/image/other`），但：
  - `mediaStreamUrl` / `mediaDownloadUrl` 为**相对路径**，例如 `/api/media/stream/1234/5`、`/api/media/download/1234/5`，客户端需拼 origin；
  - 没有 `work` 子对象、没有 `size`（老版本）、`streamLowQualityUrl` 可能不存在；
  - `hash` 仍是 `"{id}/{index}"`。
- `GET /api/search`：
  - `Number178/alpha` 分支：`GET /api/search?keyword=...&page=1&order=release&sort=desc&nsfw=0&lyric=`（**query 参数**）；
  - `kikoeru-project/unstable`（v0.6.x）：`GET /api/search/{keyword}?page=1&order=release&sort=desc&seed=7`（**路径参数**，与 asmr.one 相近）。
  - 高级搜索（Number178）：`isAdvance=1` 且 `keyword` 为 JSON 数组字符串，元素 `{"t":类型,"d":值,"name":显示名}`：
    - `t=1` 文本
    - `t=2` 声优/社团（`d` 为 UUID 或社团 id 字符串）
    - `t=3` 标签（`d` 为标签数字 id）
    - `t=5` 作品号（`d` 为 `RJ...`）
  - 兼容做法：客户端先探测 `GET {host}/api/search?keyword=RJ...` 是否 200；若是则用 query 参数版，否则回退 `GET {host}/api/search/{keyword}`。`$tag:...$` 高级语法为 asmr.one 专有，自建服务器不要直接发送（会当作普通文本）。
- `GET /api/{tags|circles|vas}/` 全量列表；`/api/{tags|circles|vas}/{id}`；`/api/{tags|circles|vas}/{id}/works`（与你熟悉的 asmr.one 相同）。注意自建服务器的社团/标签/声优 id 可能是**数字**，声优也可能是 UUID（Number178 迁移后）。

### 12.4 媒体（自建）

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/api/media/stream/{id}/{index}` | 在线播放；`config.offloadMedia=true` 时 302 到反代的 `/media/stream/...` |
| `GET` | `/api/media/download/{id}/{index}` | 下载；offload 时 302 到 `/media/download/...` |
| `GET` | `/api/media/check-lrc/{id}/{index}` | 查找同名 `.lrc`，返回 `{result:boolean,message:string,hash:string}` |
| `GET` | `/api/media/small-img/{id}/{index}` | Number178 分支的小图缩略图 |

- 文本 `.txt/.lrc` 会先 `jschardet` 探测编码再设置 `text/plain; charset=...`（可能是 GBK），Flutter 播放端应按响应 charset 解码，而不是强行 UTF-8。
- `.flac` 显式 `Content-Type: audio/flac`（iOS 兼容）。
- `auth=true` 时媒体请求需要 token（`?token=` 即可，播放器 Range 请求也能携带）。

### 12.5 封面

```
GET {host}/api/cover/{id}?type=main|sam|240x240|360x360[&token=...]
```

- 无 `.jpg` 后缀；`type` 缺省 `main`；找不到时回退 `static/no-image.jpg`。
- 服务端把 id 补零成 6 位并查找 `RJ{6位}_img_{type}.jpg`（`config.coverFolderDir`）。**8 位新码/自定义码作品的封面可能缺失**，客户端必须处理占位图。
- asmr.one 用 `/api/cover/{id}.jpg?type=...`（带 `.jpg`），两者实现时可按服务器类型区分，或统一先请求作品对象里的封面 URL。

### 12.6 Review / 播放历史 / 字幕翻译（Number178 alpha）

- `/api/review`：与 asmr.one 相同（`GET` + `filter`、`PUT`、`DELETE`）；额外支持：
  - `PUT /api/review?starOnly=false&progressOnly=true` 等查询参数，只更新评分或只更新进度；
  - `GET /api/review?order=release&sort=desc&filter=listened`。
- `/api/histroy`（注意源码拼写就是 **histroy**）：
  - `GET /api/histroy?page=1&sort=desc` → `{works, pagination}`（播放历史，按最近播放排序）
  - `PUT /api/histroy` body `{ "work_id": 1234, "state": { ...任意 JSON... } }` → `{"message":"更新历史成功"}`
  - `DELETE /api/histroy` body `{ "work_id": 1234 }` → `{"message":"删除历史记录成功"}`
  - 用于记录“每个作品播放到哪个文件/进度”，与 review 的 `progress` 不同。
- `/api/lyric/translate*`（字幕翻译协作 API）：`GET /api/lyric/translate`、`PUT /api/lyric/translate/{id}/{index}`、`DELETE /api/lyric/translate/{id}`、`GET /api/lyric/translate/get`、`POST /api/lyric/translate/redo/{id}`、`POST /api/lyric/translate/acquire`、`POST /api/lyric/translate/status`、`GET /api/lyric/translate/download`、`POST /api/lyric/translate/finish`、`GET /api/lyric/translate/lrc`。普通播放客户端不需要。
- `/api/config/shared`、`/api/config/admin`、`/api/version` 与 asmr.one 同源（`/api/config/admin` 仅 admin）。
- 不支持 asmr.one 的 `/api/playlist/*`、`/api/recommender/*`、`/api/vote/*`、`/api/workInfo/*`。

### 12.7 两套服务器的客户端判定建议

| 判定方式 | 说明 |
|---|---|
| Host 是否 `api.asmr.one` / `api.asmr-*.com` | 是 → asmr.one 模式；否 → 自建模式 |
| 探测 `GET /api/playlist/get-playlists` | 返回 404 → 自建；401/200 → asmr.one |
| 探测 `GET /api/workInfo/{id}` | 200 → asmr.one；404 → 自建 |
| 读 `GET /api/auth/me` | 含 `loggedIn` → asmr.one；只有 `{name,group}` → 自建 v0.6.x |
| 读 `GET /api/version` | 需要 token；自建与 asmr.one 字段一致 |

> 自建服务器分页固定、封面命名、搜索参数、认证返回均有差异，**不要假定和 asmr.one 完全一致**。

---

## 13. Live-probed 实测记录（2026-10-31，`api.asmr.one`）

> 以下为真实请求/响应（token 用 `<JWT>` 代替，数组有裁剪）。用于对照字段与 HTTP 行为。

### 13.1 作品列表

```http
GET https://api.asmr.one/api/works?page=1&pageSize=2
User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36
Referer: https://asmr.one/
Origin: https://asmr.one
```

```http
HTTP/1.1 200 OK
Content-Type: application/json; charset=utf-8
X-Powered-By: Express
Server: cloudflare
Cache-Control: no-store
Access-Control-Allow-Origin: https://asmr.one
Access-Control-Allow-Credentials: true
Vary: Origin
```

```json
{
  "works": [
    {
      "id": 1707990,
      "title": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
      "circle_id": 1006034,
      "name": "无糖可乐",
      "nsfw": true,
      "release": "2026-10-01",
      "dl_count": 45,
      "price": 1870,
      "review_count": 0,
      "rate_count": 0,
      "rate_average_2dp": 0,
      "rate_count_detail": [],
      "rank": null,
      "has_subtitle": true,
      "create_date": "2026-10-31",
      "vas": [
        { "id": "89c286a1-b475-5d92-8bdd-c1902511069d", "name": "恋鈴桃歌" },
        { "id": "93064971-e6d3-54f7-b142-54802d56c672", "name": "ありのりあ" }
      ],
      "tags": [ { "id": 48, "i18n": { "...": "..." }, "name": "被寝取/NTR", "upvote": 0, "downvote": 0, "voteRank": 15, "voteStatus": 1 } ],
      "language_editions": [
        { "lang": "JPN", "label": "日本語", "workno": "RJ01633013", "edition_id": 54987, "edition_type": "language", "display_order": 1 },
        { "lang": "CHI_HANS", "label": "簡体中文", "workno": "RJ01707989", "edition_id": 54987, "edition_type": "language", "display_order": 5 }
      ],
      "original_workno": "RJ01633013",
      "other_language_editions_in_db": [
        { "id": 1707992, "lang": "繁體中文", "title": "【繁体中文版】...", "source_id": "RJ01707992", "is_original": false, "source_type": "DLSITE" }
      ],
      "translation_info": { "lang": "CHI_HANS", "is_child": true, "is_parent": false, "is_original": false, "is_volunteer": false, "child_worknos": [], "parent_workno": "RJ01707989", "original_workno": "RJ01633013", "is_translation_agree": false, "translation_bonus_langs": [], "is_translation_bonus_child": false, "translation_status_for_translator": [] },
      "work_attributes": "RG01006034,adl,male,SOU,SND,DLP,CHI_HANS,068,048,529,440,524,222,526",
      "age_category_string": "adult",
      "duration": 8331,
      "source_type": "DLSITE",
      "source_id": "RJ01707990",
      "source_url": "https://www.dlsite.com/maniax/work/=/product_id/RJ01707990.html",
      "userRating": null,
      "circle": { "id": 1006034, "name": "无糖可乐", "source_id": "RG01006034", "source_type": "DLSITE" },
      "samCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=sam",
      "thumbnailCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=240x240",
      "mainCoverUrl": "https://api.asmr.one/api/cover/1707990.jpg?type=main"
    }
  ],
  "pagination": { "currentPage": 1, "pageSize": 2, "totalCount": 62976 }
}
```

### 13.2 标签列表（节选）

```http
GET https://api.asmr.one/api/tags/
```

```json
[
  { "id": 509, "name": "3D作品", "i18n": { "en-us": { "name": "3D Works" }, "ja-jp": { "name": "3D作品" }, "zh-cn": { "name": "3D作品" } }, "count": 37 },
  { "id": 497, "name": "ASMR", "i18n": { "en-us": { "name": "ASMR" }, "ja-jp": { "name": "ASMR" }, "zh-cn": { "name": "ASMR" } }, "count": 18479 }
]
```

### 13.3 曲目树（节选）

```http
GET https://api.asmr.one/api/tracks/1707990?v=2
```

```json
[
  {
    "type": "folder",
    "title": "复仇式绿奴play",
    "children": [
      {
        "type": "folder",
        "title": "wav",
        "children": [
          {
            "type": "audio",
            "hash": "1707990/1965713",
            "title": "Track8 美奈.wav",
            "work": { "id": 1707990, "source_id": "RJ01707990", "source_type": "DLSITE" },
            "workTitle": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
            "mediaStreamUrl": "https://raw.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01707990/.../Track8%20%E7%BE%8E%E5%A5%88.wav",
            "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01707990/.../Track8%20%E7%BE%8E%E5%A5%88.wav",
            "streamLowQualityUrl": "https://fast.kiko-play-niptan.one/media/stream/daily/2026-10-31/RJ01707990/.../Track8%20%E7%BE%8E%E5%A5%88.m4a",
            "duration": 332.1215,
            "size": 63767368
          },
          {
            "type": "text",
            "hash": "1707990/1965714",
            "title": "Track8 美奈.wav.vtt",
            "work": { "id": 1707990, "source_id": "RJ01707990", "source_type": "DLSITE" },
            "workTitle": "【简体中文版】...",
            "mediaStreamUrl": "https://api.asmr.one/api/media/stream/1707990/1965714",
            "mediaDownloadUrl": "https://raw.kiko-play-niptan.one/media/download/daily/2026-10-31/RJ01707990/.../Track8%20%E7%BE%8E%E5%A5%88.wav.vtt",
            "duration": 329.704,
            "size": 5403
          }
        ]
      }
    ]
  }
]
```

字幕流请求：

```http
GET https://api.asmr.one/api/media/stream/1707990/1965689
→ 200, Content-Type: text/plain; charset=UTF-8
   WEBVTT

   1
   00:00:00.267 --> 00:00:05.101
   毕竟明显不一样啊
   ...
```

下载字幕：

```http
GET https://api.asmr.one/api/media/download/1707990/1965689
→ 200, Content-Type: text/vtt; charset=utf-8
   Content-Disposition: attachment
```

### 13.4 Range 请求

```http
GET https://api.asmr.one/api/media/stream/1707990/1965687
Range: bytes=0-1023
```

```http
HTTP/1.1 206 Partial Content
Content-Type: audio/mpeg
Content-Range: bytes 0-1023/16539840
Content-Length: 1024
```

`HEAD` 无 Range 返回 `200` + `Accept-Ranges: bytes`；下载端点 `HEAD` 带 `Content-Disposition: attachment`。

### 13.5 review 写入与读取

```http
PUT https://api.asmr.one/api/review
Authorization: Bearer <JWT>
Content-Type: application/json

{"work_id":1707990,"progress":"listening","rating":5,"review_text":"api probe review text"}
```

```json
{"message":"更新成功"}
```

随后 `GET /api/work/1707990` 中：

```json
"userRating": 5,
"review_text": "api probe review text",
"progress": "listening",
"updated_at": "2026-10-31 09:44:33",
"user_name": "<用户名>"
```

`GET /api/review?page=1&pageSize=5&filter=listening&order=updated_at&sort=desc`：

```json
{
  "works": [
    {
      "id": 1707990,
      "title": "【简体中文版】【做爱录像实况】复仇式绿奴play～爱的证明篇～",
      "userRating": 5,
      "review_text": "api probe review text",
      "progress": "listening",
      "updated_at": "2026-10-31",
      "user_name": "<用户名>"
    }
  ],
  "pagination": { "currentPage": 1, "pageSize": 5, "totalCount": 1 }
}
```

删除：`DELETE /api/review?work_id=1707990` → `{"message":"删除标记成功"}`。

### 13.6 播放列表

创建：

```json
POST /api/playlist/create-playlist   (需 token + JSON)
{"name":"apiprobe","privacy":0,"locale":"zh-cn","description":"probe","works":[]}
→
{
  "id": "3efcad88-47c4-4971-9a18-c5f049d83941",
  "user_name": "<用户名>",
  "privacy": 0,
  "locale": "zh-cn",
  "playback_count": 0,
  "name": "apiprobe",
  "description": "probe",
  "created_at": "2026-10-31 09:44:11",
  "updated_at": "2026-10-31 09:44:11",
  "works_count": 0,
  "liked_count": 0
}
```

列表：

```json
GET /api/playlist/get-playlists?page=1&pageSize=1
→
{
  "playlists": [
    { "id": "0fbf7eaf-...", "user_name": "<用户名>", "privacy": 0, "locale": "", "playback_count": 0,
      "name": "__SYS_PLAYLIST_LIKED", "description": "", "created_at": "2026-10-31 09:35:59",
      "updated_at": "2026-10-31 09:35:59", "works_count": 0, "latestWorkID": null,
      "mainCoverUrl": "/statics/no-image.jpg" }
  ],
  "pagination": { "page": 1, "pageSize": 1, "totalCount": 2 }
}
```

### 13.7 版本 / 健康 / 配置

```json
GET /api/version (Bearer <JWT>)
→ {"current":"0.6.0-rc.5","latest_stable":"v0.6.2","latest_release":"v0.6.2","update_available":true,"notifyUser":false,"lockFileExists":false,"lockReason":null}
```

```json
GET /api/config/shared
→ {"sharedConfig":{"rewindSeekTime":5,"forwardSeekTime":30}}
```

```http
GET /api/health
→ 200 "OK"（纯文本）
```

### 13.8 错误响应实测

| 请求 | HTTP | 响应体 |
|---|---|---|
| 任意需鉴权接口不带 token | 401 | `{"error":"No authorization token was found"}` |
| 非法 Bearer token | 401 | `{"error":"invalid token"}` |
| 非法 `?token=` | 401 | `{"error":"jwt malformed"}` |
| 登录用户名/密码太短 | 422 | `{"errors":[{"msg":"用户名长度至少为 5","param":"name","location":"body"},...]}` |
| 登录密码错误 | 401 | `{"error":"用户名或密码错误."}` |
| `order=title` | 400 | `{"errors":[{"value":"title","msg":"Invalid value","param":"order","location":"query"}],"error":"order: Invalid value"}` |
| `sort=ASC` | 400 | `{"errors":[{"value":"ASC","msg":"Invalid value","param":"sort","location":"query"}],"error":"sort: Invalid value"}` |
| `PUT /api/review` 非法 progress | 400 | `{"errors":[{"value":"bogus","msg":"Invalid value","param":"progress","location":"body"}],"error":"progress: Invalid value"}` |
| `GET /api/tracks/9999999` | 404 | `{"error":"未找到该音声"}` |
| `GET /api/cover/1707990.jpg?type=thumb` | 400 | `{"errors":[{"value":"thumb","msg":"Invalid value","param":"type","location":"query"}],"error":"type: Invalid value"}` |
| 播放列表不存在/私有 | 404 | `{"error":"playlist.playlistNotFound"}` |
| 收藏自己的列表 | 400 | `{"error":"playlist.canNotLikeOwnPlaylist"}` |
| 未绑定邮箱加标签 | 400 | `{"error":"vote.mustBindEmailFirst"}` |
| 不存在的 `/api/xxx`（带 token） | 404 | `<!DOCTYPE html>...<pre>Cannot GET /api/xxx</pre>`（Express 默认 HTML） |
| 不存在的 `/api/xxx`（无 token） | 401 | `{"error":"No authorization token was found"}` |

> 所有 `msg`/`error` 均为英文或中文原文，只有少数是 i18n key（`playlist.*`、`vote.*`）。客户端应对已知 key 做本地化映射，未知错误直接展示 body 中的 `error`。

### 13.9 其他实测结论

- `GET /api/work/1707990` 与 `?v=2` 返回**完全相同**；`/api/tracks/1707990` 与 `?v=2` 亦相同。
- `GET /api/works?subtitle=1` → `totalCount` 62976 → **8058**；`GET /api/search/ASMR?subtitle=1` → 18933 → 3272。
- `GET /api/works?keyword=...` 与 `?nsfw=...` 对结果**无影响**（totalCount 不变）。
- `pageSize` 传 20/100/101/200 均正常返回对应条数；`pageSize=abc` 400。
- `order=random&seed=42` 与 `betterRandom` 可用；`order=rating` 返回空数组（bug）。
- 公开播放列表（privacy=2）匿名可读 metadata/works；私有（privacy=0）匿名 404。
- `GET /api/auth/reg` → `{"reg":true}`；`guest/guest` 登录成功并返回 token。
- JWT `exp - iat = 31536000` 秒。
- 封面：`main` 60695B / `sam` 10017B / `240x240` 14753B，均 `image/jpeg`、`Cache-Control: public, max-age=604800`；`360x360` → 404（占位图）；无扩展名 → 200。
- CDN 响应：`Access-Control-Allow-Origin: *`、`Accept-Ranges` 有效（206）、`Cache-Control: max-age=14400`。

---

## 14. 具体 URL 示例（可直接用于安装包/调试）

### 14.1 公共服务器 `https://api.asmr.one`，token = `XYZ`

```text
# 作品列表（默认 20 条/页）
https://api.asmr.one/api/works?order=create_date&sort=desc&page=1&pageSize=20&subtitle=0

# 搜索：RJ 号 / 标签 / 声优 / 社团
https://api.asmr.one/api/search/RJ01707990
https://api.asmr.one/api/search/%24tag%3AASMR%24?page=1&pageSize=20
https://api.asmr.one/api/search/%24va%3A%E6%81%8B%E9%88%B4%E6%A1%83%E6%AD%8C%24
https://api.asmr.one/api/search/%24circle%3A%E6%97%A0%E7%B3%96%E5%8F%AF%E4%B9%90%24

# 作品详情 / 元数据 / 曲目树
https://api.asmr.one/api/work/1707990?v=2
https://api.asmr.one/api/workInfo/1707990
https://api.asmr.one/api/tracks/1707990?v=2

# 音频流（hash = "1707990/1965687"；可带 token）
https://api.asmr.one/api/media/stream/1707990/1965687?token=XYZ
# 音频下载
https://api.asmr.one/api/media/download/1707990/1965687?token=XYZ&action=download
# 字幕/文本（.vtt 节点）
https://api.asmr.one/api/media/stream/1707990/1965689?token=XYZ

# 封面（无需 token）
https://api.asmr.one/api/cover/1707990.jpg?type=main
https://api.asmr.one/api/cover/1707990.jpg?type=sam
https://api.asmr.one/api/cover/1707990.jpg?type=240x240

# 标签 / 社团 / 声优
https://api.asmr.one/api/tags/
https://api.asmr.one/api/tags/48/works?page=1&pageSize=20
https://api.asmr.one/api/circles/1006034/works?page=1&pageSize=20
https://api.asmr.one/api/vas/89c286a1-b475-5d92-8bdd-c1902511069d/works?page=1&pageSize=20

# 账号/进度（Header: Authorization: Bearer XYZ）
GET    https://api.asmr.one/api/auth/me
POST   https://api.asmr.one/api/auth/me          {"name":"guest","password":"guest"}
GET    https://api.asmr.one/api/review?page=1&pageSize=20&filter=listening&order=updated_at&sort=desc
PUT    https://api.asmr.one/api/review           {"work_id":1707990,"progress":"listened","rating":5}
DELETE https://api.asmr.one/api/review?work_id=1707990

# 播放列表
GET  https://api.asmr.one/api/playlist/get-playlists?page=1&pageSize=12&filterBy=all
GET  https://api.asmr.one/api/playlist/get-playlist-works?id=<uuid>&page=1&pageSize=12
POST https://api.asmr.one/api/playlist/create-playlist   {"name":"xxx","privacy":0,"locale":"zh-cn","works":[]}

# 版本 / 配置
GET  https://api.asmr.one/api/version            (需 token)
GET  https://api.asmr.one/api/config/shared
GET  https://api.asmr.one/api/health
```

### 14.2 自建服务器 `http://192.168.1.10:8888`，token = `XYZ`

```text
# 作品列表（服务端固定 12 条/页）
http://192.168.1.10:8888/api/works?page=1&order=release&sort=desc&nsfw=0
# 搜索
http://192.168.1.10:8888/api/search?keyword=RJ01707990&page=1&order=release&sort=desc
# 详情 / 曲目
http://192.168.1.10:8888/api/work/1234
http://192.168.1.10:8888/api/tracks/1234
# 媒体（自建必须带 token；hash = "1234/5"）
http://192.168.1.10:8888/api/media/stream/1234/5?token=XYZ
http://192.168.1.10:8888/api/media/download/1234/5?token=XYZ
# 同名 LRC 探测
http://192.168.1.10:8888/api/media/check-lrc/1234/5?token=XYZ
# 封面
http://192.168.1.10:8888/api/cover/1234?type=main&token=XYZ
# 登录 / 进度
POST http://192.168.1.10:8888/api/auth/me      {"name":"...","password":"..."}
PUT  http://192.168.1.10:8888/api/review       {"work_id":1234,"progress":"listening"}
# Number178 分支：播放历史 / 共享配置
GET  http://192.168.1.10:8888/api/histroy?page=1&sort=desc
PUT  http://192.168.1.10:8888/api/histroy      {"work_id":1234,"state":{...}}
GET  http://192.168.1.10:8888/api/config/shared
```

---

## 15. CORS / User-Agent / 限流 / 缓存

### 15.1 CORS（对 Flutter Web 有意义；移动端不受影响）

asmr.one 的 CORS 头（实测）：

```http
Access-Control-Allow-Origin: https://asmr.one      # 反射请求 Origin
Access-Control-Allow-Credentials: true
Access-Control-Allow-Methods: POST,GET,OPTIONS,DELETE,PUT,PATCH
Access-Control-Allow-Headers: sentry-trace,authorization,Accept,Origin,Content-Type,...,token
Access-Control-Expose-Headers: *
Access-Control-Max-Age: 864000
Vary: Origin
```

- `OPTIONS` 预检返回 `200 OK`（text/plain）。
- Flutter 移动端/桌面端直接用 HTTP 客户端，不涉及 CORS；Flutter Web 若从非 asmr.one 域名访问，`Access-Control-Allow-Origin` 不匹配可能被浏览器拦截——建议 Web 版通过反代/自建服务器，或与 asmr.one 同源部署。

### 15.2 User-Agent / Referer

- asmr.one 前端请求会带浏览器 UA、`Referer: https://www.asmr.one/`、`Origin: https://www.asmr.one`（注意前端用的是 `www.asmr.one`，API 用 `api.asmr.one`）。
- KikoFlu 官方服务器模式实测采用的请求头：

```dart
'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36',
'Referer': 'https://www.asmr.one/',
'Origin': 'https://www.asmr.one',
'Accept-Encoding': 'gzip',
```

- 另一个老下载器（KikoeruDownload）README 明确提到：**UA 会被站点拉黑**（“由于项目中默认配置的 UA 已经被人用黑了”），建议使用正常的浏览器 UA。
- 实测用 PowerShell 发送 Chrome UA + Referer/Origin 全部成功；没有做“无 UA”对照，但客户端应始终设置合法 UA + Referer，避免 Cloudflare 拦截。
- 自建服务器不需要伪装，KikoFlu 自建模式使用 `User-Agent: KikoFlu` 即可。

### 15.3 限流 / 429

- 实测未出现 `429`，响应中也没有 `X-RateLimit-*` 之类的限流头；API 经 Cloudflare（`Server: cloudflare`、`CF-RAY`）。
- 但作品总数 ~6.3 万，全量拉取会触发压力/封禁风险；客户端应：
  - 分页懒加载（`pageSize` 20~50 即可）；
  - 并发请求控制在 2~4；
  - 封面/媒体走 CDN 并做本地缓存（封面 `Cache-Control: max-age=604800`）。
- asmr.one 对“爬站/炼丹”有封禁先例（见 KikoeruDownload README），请勿做全站批量抓取。

### 15.4 缓存

| 资源 | 缓存头 |
|---|---|
| API JSON（`/api/works` 等） | `Cache-Control: no-store`，`cf-cache-status: MISS/DYNAMIC` |
| 封面 | `Cache-Control: public, max-age=604800`（7 天），`cf-cache-status: HIT` 可能出现 |
| CDN 媒体 | `Cache-Control: max-age=14400`（4 小时） |
| 360x360 占位/缺失封面 | `Cache-Control: public, max-age=120` |

---

## 16. 真实社区客户端的端点用法（交叉验证）

### 16.1 KikoFlu（Flutter，最贴近本项目的参考实现）

仓库：[pa-jesusf/KikoFlu](https://github.com/pa-jesusf/KikoFlu)（GPLv3，Flutter 3.x，731★）。
关键文件：`lib/src/services/kikoeru_api_service.dart`、`lib/src/models/work.dart`、`lib/src/models/playlist.dart`、`lib/src/services/audio_file_url_resolver.dart`、`lib/src/utils/server_utils.dart`。

已验证的用法（与本文档一致）：

- 区分官方服务器/自建服务器两套逻辑：官方走 `GET /api/work/{id}?v=2`、`GET /api/tracks/{id}`、`/api/works`、`/api/search/{encoded}`、`/api/tags/`、`/api/circles/`、`/api/vas/`、`/api/playlist/*`；自建走 `GET /api/work/{id}`、`/api/search?keyword=...`、`/api/progress/{id}`、`/api/favourites`（部分为旧版/其他分支兼容）。
- 官方服务器请求头：Chrome UA + `Referer: https://www.asmr.one/` + `Origin: https://www.asmr.one`；`Authorization: Bearer <jwt>`（登录/注册 POST 时显式置空 Authorization）。
- Token 存储：本地 `jwt-token`（Web 前端 Quasar 用 `localStorage['jwt-token']`；KikoFlu 在 Flutter 端通过其 `StorageService` 自行持久化）。
- 音频 URL 解析（`audio_file_url_resolver.dart`）：
  1) 优先用 `file.mediaStreamUrl`（绝对 URL，若以 `/` 开头则拼 host）；
  2) 追加 token：`url.contains('token=') ? url : url + (url.contains('?') ? '&token=' : '?token=')`；
  3) 兜底：`{host}/api/media/stream/{hash}?token={token}`。
- 作品模型字段：`id/title/circle_id/name/vas/tags/age/release/dl_count/price/review_count/rate_count/rate_average_2dp/has_subtitle/duration/progress/userRating/rate_count_detail/source_url/source_id/other_language_editions_in_db`（基本与第 2.3 节一一对应；其中 `age` 是对 `age_category_string` 的兼容别名）。
- 播放列表模型：`id/user_name/privacy/locale/playback_count/name/description/created_at/updated_at/works_count/latestWorkID/mainCoverUrl`，`privacy` 0/1/2、系统列表 `__SYS_PLAYLIST_*` 的处理与本文档一致。
- 注册流程：`POST /api/auth/reg` 需要 `recommenderUuid`（KikoFlu 用默认 UUID `766cc58d-7f1e-4958-9a93-913400f378dc` 兜底）。

### 16.2 asmr-downloader（Go，直接记录了真实抓包）

仓库：[fireinrain/asmr-downloader](https://github.com/fireinrain/asmr-downloader)（230★）。`api.http` 中保存的真实请求（节选）：

```http
GET https://api.asmr.one/api/works?order=create_date&sort=desc&page=1&seed=67&subtitle=0
authorization: replace-with-your-auth-str
origin: https://www.asmr.one
referer: https://www.asmr.one/
user-agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) ... Chrome/108.0.0.0 Safari/537.36

POST https://api.asmr-300.com/api/auth/me
{"name":"guest","password":"guest"}

GET https://api.asmr-300.com/api/workinfo/01426915
authorization: Bearer eyJ...
```

搜索用法（同一文件注释）：

```text
GET /api/search/%20%E4%BF%AE%E5%A5%B3%20%E6%B4%97%E8%84%91%20-%E8%A7%A6%E6%89%8B%20%24tag%3A%E5%86%85%E5%B0%84%2F%E4%B8%AD%E5%87%BA%24%20%24circle%3A%E9%9D%92%E6%98%A5%C3%97%E3%83%95%E3%82%A7%E3%83%86%E3%82%A3%E3%82%B7%E3%82%BA%E3%83%A0%24%20%24va%3A%E9%99%BD%E5%90%91%E8%91%B5%E3%82%85%E3%81%8B%24%20%24duration%3A1h%24%20%24rate%3A4.75%24%20%24-price%3A1000%24%20%24sell%3A700%24%20%24age%3Aadult%24%20%24-lang%3AJPN%24?order=dl_count&sort=desc&page=1&pageSize=20&subtitle=0&includeTranslationWorks=true
```

说明：

- 真实世界确实使用 `guest/guest` 登录公共 asmr.one；
- 搜索高级语法 `$tag/$circle/$va/$duration/$rate/$-price/$sell/$age/$-lang` 与本文档第 3.2 节一致；
- 支持 `pageSize=100` 大页；真实抓包使用 `api.asmr-300.com` 镜像，说明 `api.asmr-100/200/300.com` 与 `api.asmr.one` 可互换；
- 注意 `workinfo`/`tracks` 路径大小写：真实抓包里是 `/api/workinfo/...`（全小写），asmr.one 不区分路由大小写，客户端按 `/api/workInfo/{id}` 或 `/api/workinfo/{id}` 均可。

### 16.3 kmou424/asmrone-api（Kotlin 客户端，枚举值参考）

仓库：[kmou424/asmrone-api](https://github.com/kmou424/asmrone-api)（Kotlin + ktor）。其 `WorkRepoConst.kt` 给出服务端接受的枚举：

```kotlin
OrderBy: create_date, release, rating, dl_count, price,
         rate_average_2dp, review_count, id, nsfw, random
SortMethod: asc, desc
Subtitle: 有字幕 -> "1" / 无限制 -> "0"
Pagination: currentPage, pageSize, totalCount
```

并确认：`GET /api/works` 参数 `order/sort/page/seed/subtitle`；`POST /api/auth/me` 登录；`GET /api/auth/me` 校验；`POST /api/auth/reg` 注册；base URL `api.asmr.one/api`。注意该项目把 `/api/review` 当作收藏列表接口，是较旧版本的用法（当前 asmr.one 的收藏列表仍是 `/api/review`，见第 8 章）。

### 16.4 ChuangSR/KikoeruDownload（旧版下载器，URL/UA 佐证）

仓库：[ChuangSR/KikoeruDownload](https://github.com/ChuangSR/KikoeruDownload)。其 README 的 `config.ini` 使用：

```ini
[api]
WORK_INFO_API=https://api.asmr-200.com/api/workInfo/
TRACKS_API=https://api.asmr-200.com/api/tracks/
[user_agent]
USER_AGENT=User-Agent:Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ... Chrome/120.0.0.0 Safari/537.36
```

并特别提示：**UA 不对会被站点拒绝连接**。再次印证第 15.2 节的 UA 建议。

---

## 17. Flutter 客户端实现清单（踩坑速查）

1. **JSON Content-Type 必带**：所有 `POST/PUT`（登录、注册、review、播放列表、投票）都要 `Content-Type: application/json`；否则 Express 按 urlencoded 解析 → 字段全空 → 400 `Invalid value`。
2. **body 用 JSON 而非 form**：`Content-Type` 与 body 字符串都要正确，建议 `dio` 的 `data: {...}` + `contentType: Headers.jsonContentType`。
3. **token 双通道**：API 用 `Authorization: Bearer`，媒体/图片 URL 加 `?token=`；统一用拦截器注入 Header，媒体 URL 由工具函数拼接。
4. **不要硬编码 CDN 域名**：asmr.one 的音频/图片 URL 由服务端下发（raw/fast.kiko-play-niptan.one），未来可能变更；只对缺失字段做兜底拼接。
5. **`hash` 不是 UUID**：格式 `"{workId}/{fileIndex}"`，直接当 URL path 用；不要 URL 编码 `/`。
6. **搜索编码一次**：`Uri.encodeComponent(keyword)`；不要对 `%` 再编码。`$tag:...$` 里的中文保持原样。
7. **`/api/works` 不支持 tag/circle/va/keyword 过滤**：按标签/社团/声优请用 `/api/{tags,circles,vas}/{id}/works` 或高级搜索语法。
8. **分页字段不统一**：works/search/review 用 `currentPage`，playlist 用 `page`；自建服务器 `pageSize` 固定，必须读响应。
9. **`order` 白名单**：只用已验证的枚举；`rating` 在 asmr.one 会返回空；`sort` 严格 `asc`/`desc` 小写。
10. **`/api/version` 需要 token**；`/api/health` 是纯文本 `OK`，不要当 JSON 解析。
11. **`/api/workInfo/{id}` 匿名可用**；`/api/work/{id}` 匿名也可用（用户字段为 null）；不要假设“必须登录才能看详情”。
12. **404 与 401 语义**：已知资源不存在是 JSON `{"error":...}`；不存在的路由在无 token 时是 401 JSON、有 token 时是 HTML 404。解析错误前先看 Content-Type。
13. **i18n 错误 key**：`playlist.*`、`vote.*` 需要本地化映射（例如 `vote.mustBindEmailFirst`）。
14. **字幕**：从 `type==="text"` 节点筛选 `.vtt/.srt/.lrc/.ass`，用节点 `mediaStreamUrl`（不要用 download URL）；`.txt` 是台本。
15. **文本编码**：asmr.one 文本流为 UTF-8；自建服务器 `.txt/.lrc` 可能是 GBK（服务端按 jschardet 返回 charset），Flutter 需按响应 charset 解码（`utf8.decode(allowMalformed: true)` 兜底）。
16. **Range/seek**：音频流支持 `Range`，播放器可直接 seek；asmr.one 的 `Accept-Ranges: bytes`。注意部分自建服务器反代需要转发 Range 头（Nginx 默认支持）。
17. **封面**：优先 `mainCoverUrl/thumbnailCoverUrl`；`type=360x360` 在 asmr.one 不可用；自建服务器 8 位码作品可能没有封面 → 占位图。
18. **UA/Referer**：官方服务器必须设置正常浏览器 UA（含 Referer/Origin 更稳），否则可能被 Cloudflare/站点拒绝；自建服务器不需要伪装。
19. **限流**：未观测到 429/限流头，但要控制并发、避免全站抓取；媒体/封面走 CDN 缓存。
20. **时间字段**：`release/create_date` 为 `YYYY-MM-DD`；`updated_at` 在详情为 `YYYY-MM-DD HH:mm:ss`、在 review 列表为 `YYYY-MM-DD`；`created_at/updated_at`（播放列表）为 `YYYY-MM-DD HH:mm:ss`。
21. **双服务器适配**：先探测 `GET /api/workInfo/{id}`（200=asmr.one，404=自建）和 `GET /api/auth/me` 的 `loggedIn` 字段；再决定播放列表/推荐/搜索参数分支（见第 12.7 节）。
22. **登录态**：asmr.one 的 `GET /api/auth/me` 匿名也返回 200（`loggedIn:false`），可用于判断 token 是否有效（无效 token 会 401）。
23. **注册**：先 `GET /api/auth/reg` 判断 `reg`；`POST /api/auth/reg` 传 `recommenderUuid`（UUID 字符串）。
24. **token 过期处理**：401 时清理本地 token 并回到登录页；token 有效期 365 天（asmr.one）/30 天（自建）。

---

## 18. 本文使用的来源（URL 列表）

### 服务器源码 / 官方文档

1. kikoeru-project/kikoeru-express 仓库：<https://github.com/kikoeru-project/kikoeru-express>
   - 默认分支 `unstable`；`api.js`（JWT `getToken` 同时支持 Bearer 与 `?token=`）、`app.js`、`config.js`（`auth`、`pageSize`、`expiresIn` 等默认值）
   - 路由：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/routes/auth.js>
   - 路由：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/routes/metadata.js>
   - 路由：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/routes/media.js>
   - 路由：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/routes/config.js>
   - 路由：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/routes/version.js>
   - 路由：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/routes/index.js>
   - 配置：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/config.js>
   - README：<https://raw.githubusercontent.com/kikoeru-project/kikoeru-express/unstable/README.md>
2. Number178/kikoeru-express（支持 RJ/BJ/VJ/自定义 6/8 位码、播放历史、字幕翻译）：
   - 仓库：<https://github.com/Number178/kikoeru-express>（默认分支 `alpha`）
   - README：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/README.md>
   - 播放历史：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/routes/play_histroy.js>
   - review：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/routes/review.js>
   - 元数据/搜索：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/routes/metadata.js>
   - 媒体：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/routes/media.js>
   - 字幕翻译：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/routes/translate.js>
   - 曲目树：<https://raw.githubusercontent.com/Number178/kikoeru-express/alpha/filesystem/utils.js>

### ASMR.one 站点与前端

3. 站点：<https://asmr.one/>
4. 前端主 bundle：<https://asmr.one/js/app.c5f7e7ac.js>（API 路径、`/api/cover`、`/api/media/stream|download`、`/api/playlist/*`、`/api/recommender/*`、`/api/vote/*`、`JWT` 拦截器、api host 列表）
5. 前端 vendor bundle：<https://asmr.one/js/vendor.b6ff9b6a.js>
6. API 主机列表（前端源码 `dd5d` 模块）：
   - `latest` → `https://api.asmr-200.com`
   - `original` → `https://api.asmr.one`
   - `mirror-100/200/300` → `https://api.asmr-100.com` / `-200` / `-300`

### 实时探测

7. 本文所有“实测”均来自 2026-10-31 对 <https://api.asmr.one> 的真实 HTTP 请求：
   - `GET /api/works`、`/api/search/*`、`/api/work/{id}`、`/api/workInfo/{id}`、`/api/tracks/{id}`
   - `GET /api/tags/*`、`/api/circles/*`、`/api/vas/*`
   - `GET/PUT/DELETE /api/review`
   - `GET/POST /api/playlist/*`
   - `POST /api/recommender/*`、`POST /api/vote/*`
   - `GET /api/version`、`/api/config/shared`、`/api/config/admin`、`/api/health`、`/api/auth/me|reg`
   - `GET/HEAD /api/media/stream|download/*`（含 `Range: bytes=0-1023`）、`/api/cover/*`
   - 错误场景：无 token、非法 token、非法参数、私有播放列表等

### 社区客户端

8. KikoFlu（Flutter 客户端，官方/自建双模式）：
   - 仓库：<https://github.com/pa-jesusf/KikoFlu>
   - API service：<https://raw.githubusercontent.com/pa-jesusf/KikoFlu/main/lib/src/services/kikoeru_api_service.dart>
   - 作品模型：<https://raw.githubusercontent.com/pa-jesusf/KikoFlu/main/lib/src/models/work.dart>
   - 播放列表模型：<https://raw.githubusercontent.com/pa-jesusf/KikoFlu/main/lib/src/models/playlist.dart>
   - 音频 URL 解析：<https://raw.githubusercontent.com/pa-jesusf/KikoFlu/main/lib/src/services/audio_file_url_resolver.dart>
9. asmr-downloader（Go，真实抓包记录 + 高级搜索语法）：
   - 仓库：<https://github.com/fireinrain/asmr-downloader>
   - 抓包文件：<https://raw.githubusercontent.com/fireinrain/asmr-downloader/v2/api.http>
   - README：<https://raw.githubusercontent.com/fireinrain/asmr-downloader/v2/README.md>
10. kmou424/asmrone-api（Kotlin，枚举与数据模型）：
    - 仓库：<https://github.com/kmou424/asmrone-api>
    - 枚举：<https://raw.githubusercontent.com/kmou424/asmrone-api/master/src/main/kotlin/moe/kmou424/asmrone/api/constant/WorkRepoConst.kt>
    - 作品模型：<https://raw.githubusercontent.com/kmou424/asmrone-api/master/src/main/kotlin/moe/kmou424/asmrone/api/data/work/WorkInfo.kt>
    - 客户端：<https://raw.githubusercontent.com/kmou424/asmrone-api/master/src/main/kotlin/moe/kmou424/asmrone/api/module/WorkRepoClient.kt>
11. ChuangSR/KikoeruDownload（旧版下载器，UA/URL 佐证）：
    - 仓库：<https://github.com/ChuangSR/KikoeruDownload>
    - README：<https://raw.githubusercontent.com/ChuangSR/KikoeruDownload/master/README.md>
12. Kikoeru 前端（Quasar，中文文档/API 命名参考）：
    - Number178/kikoeru-quasar：<https://github.com/Number178/kikoeru-quasar>
    - 用户文档（Wiki）：<https://github.com/umonaca/kikoeru-express/wiki/%E4%BD%BF%E7%94%A8%E8%AF%B4%E6%98%8E>

---

## 附录 A：端点速查表（asmr.one）

| 功能 | 方法 + 路径 | 鉴权 |
|---|---|---|
| 登录 | `POST /api/auth/me` | 否 |
| 注册 | `POST /api/auth/reg` | 否 |
| 会话信息 | `GET /api/auth/me` | 可选 |
| 是否开放注册 | `GET /api/auth/reg` | 否 |
| 作品列表 | `GET/POST /api/works` | 否 |
| 搜索 | `GET /api/search/{keyword}`、`POST /api/search/` | 否 |
| 作品详情 | `GET /api/work/{id}[?v=2]` | 否 |
| 作品元数据 | `GET /api/workInfo/{id}` | 否 |
| 曲目树 | `GET /api/tracks/{id}[?v=2]` | 否 |
| 标签列表/详情/作品 | `GET /api/tags/`、`/api/tags/{id}`、`/api/tags/{id}/works` | 否 |
| 社团列表/详情/作品 | `GET /api/circles/`、`/api/circles/{id}`、`/api/circles/{id}/works` | 否 |
| 声优列表/作品 | `GET /api/vas/`、`/api/vas/{uuid}/works` | 否 |
| 音频流 | `GET /api/media/stream/{id}/{index}` | 否（可带 token） |
| 音频下载 | `GET /api/media/download/{id}/{index}` | 否（可带 token） |
| 字幕/文本流 | `GET /api/media/stream/{id}/{index}` | 否（可带 token） |
| 封面 | `GET /api/cover/{id}.jpg?type=main\|sam\|240x240` | 否 |
| 我的收藏/进度列表 | `GET /api/review` | 是 |
| 更新进度/评分/评语 | `PUT /api/review` | 是 |
| 删除标记 | `DELETE /api/review?work_id=` | 是 |
| 播放列表列表 | `GET /api/playlist/get-playlists` | 是 |
| 播放列表详情 | `GET /api/playlist/get-playlist-metadata?id=` | 私有需 token |
| 播放列表作品 | `GET /api/playlist/get-playlist-works?id=` | 私有需 token |
| 创建/编辑/删除列表 | `POST /api/playlist/{create-playlist,edit-playlist-metadata,delete-playlist}` | 是 |
| 收藏/取消收藏列表 | `POST /api/playlist/{like-playlist,remove-like-playlist}` | 是 |
| 增删列表作品 | `POST /api/playlist/{add-works-to-playlist,remove-works-from-playlist}` | 是 |
| 默认标记列表 | `GET /api/playlist/get-default-mark-target-playlist` | 是 |
| 作品是否在列表 | `GET /api/playlist/get-work-exist-status-in-my-playlists` | 是 |
| 标签投票 | `POST /api/vote/vote-work-tag` | 是 |
| 添加标签 | `POST /api/vote/attach-tags-to-work` | 是（需绑定邮箱） |
| 热门推荐 | `POST /api/recommender/popular` | 否 |
| 个性化推荐 | `POST /api/recommender/recommend-for-user` | 否 |
| 相似作品 | `POST /api/recommender/item-neighbors` | 否 |
| 推荐反馈 | `POST /api/recommender/feedback` | 否（type 枚举未知） |
| 版本 | `GET /api/version` | 是 |
| 共享配置 | `GET /api/config/shared` | 否 |
| 管理配置 | `GET/PUT /api/config/admin` | 管理员 |
| 健康检查 | `GET /api/health` | 否 |

## 附录 B：自建 kikoeru-express 端点速查

| 功能 | 方法 + 路径 | 说明 |
|---|---|---|
| 登录 | `POST /api/auth/me` | `{name,password}` → `{token}` |
| 会话/是否启用认证 | `GET /api/auth/me` | `{user:{name,group},auth}` |
| 作品列表 | `GET /api/works?page&order&sort&seed&nsfw&lyric` | 每页固定 `config.pageSize`（默认 12） |
| 搜索 | `GET /api/search?keyword&page&order&sort&nsfw&lyric[&isAdvance=1]` | Number178 为 query 参数版 |
| 作品详情 | `GET /api/work/{id}` | 无 workInfo |
| 曲目树 | `GET /api/tracks/{id}` | 相对 media URL |
| 标签/社团/声优 | `/api/{tags,circles,vas}/`、`/{id}`、`/{id}/works` | 与 asmr.one 类似 |
| 音频流 | `GET /api/media/stream/{id}/{index}?token=` | offload 时 302 |
| 音频下载 | `GET /api/media/download/{id}/{index}?token=` | `Content-Disposition: attachment` |
| LRC 探测 | `GET /api/media/check-lrc/{id}/{index}` | `{result,message,hash}` |
| 小图 | `GET /api/media/small-img/{id}/{index}` | Number178 |
| 封面 | `GET /api/cover/{id}?type=main\|sam\|240x240\|360x360` | 无 `.jpg` |
| 我的标记/进度 | `GET/PUT/DELETE /api/review` | 语义同 asmr.one；可带 `starOnly/progressOnly` |
| 播放历史 | `GET/PUT/DELETE /api/histroy` | Number178（拼写 histroy） |
| 字幕翻译 | `/api/lyric/translate*` | Number178，普通客户端不用 |
| 共享配置 | `GET /api/config/shared` | `{sharedConfig:{rewindSeekTime,forwardSeekTime}}` |
| 管理配置 | `GET/PUT /api/config/admin` | 仅 admin |
| 版本 | `GET /api/version` | 需 token |
| 健康检查 | `GET /api/health` | 纯文本 `OK` |
| 扫描（额外） | `POST /api/work/scan/{id}` | Number178 |



