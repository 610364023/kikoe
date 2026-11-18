# ASMR One 官方前端页面逻辑调研（Flutter 客户端实现参考）

> 调研时间：2026-11-18（Asia/Shanghai）
> 调研对象：`https://www.asmr.one` 线上 Quasar(Vue2) 生产 bundle，已抓取到 `D:\Work\kikoe\.asmr-probe\`（与 2026-11-18 线上一致）。
> 本文只读解析 bundle，**不修改任何代码**；文中引用 bundle 时只写文件名。
> 与 `docs/asmrone-endpoints.md`（2026-10-31）的关系：那篇偏 **端点 / 数据模型 / 播放 / 字幕**；本篇补 **页面逻辑**——页面用哪些端点、传什么参数、默认值、排序映射、分页与交互。
>
> 证据标记：
> - **[B]**：直接读自 bundle 代码（函数/模块名附后，便于复核）
> - **[D]**：沿用 `docs/asmrone-endpoints.md` 的线上实测结论
> - **[P]**：推测/未确认（本文末尾汇总）

### 涉及文件

| 文件 | 作用（本篇用到） |
|---|---|
| `app.c5f7e7ac.js` | 路由表、`Works`（组件 `Kt`）/`Popular`/`Recommend` 页、作品详情、`WriteReview`（模块 `c16d`）、review API（模块 `2a5b`）、搜索 DSL 解析器（模块 `1882`）、搜索框组件（模块 `c106`）、设置 store、mixin `4acd`(keyword)/`9bf4`(localStorage)/`1334`(query) |
| `chunk-common.4dfcadbf.js` | 公共 mixin：`7c53`（page/pageSize 走 URL query，默认 20）、get-playlists 等 |
| `1.41f6f8cc.js`（chunk 1，模块 `ddf4`） | 收藏页 `/favourites`（我的评价/我的进度/分类整理 + 导出） |
| `23.31a3dca2.js` / `24.628077f2.js` | 播放列表详情页 / 播放列表列表页 |
| `5.926b45ac.js` | 社团/标签/声优列表页（`/circles` `/tags` `/vas` 共用 `List` 组件） |
| `16.53716216.js` | 本地字幕内容搜索页（IndexedDB，纯浏览器端；本文不展开） |

---

## 0. 结论速览（TL;DR）

1. **`/works` 默认排序不是「发售日期倒序」而是「最新收录」**：`order=create_date&sort=desc`（`sortOption` 初值）；排序选择会存 `localStorage.sortOption`，下次访问沿用。发售日期倒序只是下拉框第一项。
2. **`/works` 的 `pageSize` 默认 20**，存 `localStorage.pageSize`（下拉 20/40/60/80/100）；`page` 走 URL query（默认 1）。列表**没有无限滚动**，底部是 antd 分页器；换页会清空列表重新请求。
3. `/works` 只有在 **page=1 且 keyword 为空** 时才显示顶部「🔥 热门作品 / 🌟 推荐作品」横向区块；两个开关 `Settings.showPopularAtHome` / `showRecommendAtHome` **默认都是 true**（匿名也显示；推荐用客户端本地随机 UUID）。
4. 首页区块、`/popular`、`/recommend` 用的是 **POST recommender 接口**（`recommender/popular`、`recommender/recommend-for-user`），`pageSize:20`，**不是** `/api/works?order=...`。
5. **侧边栏「随心听」= `GET /api/works?order=betterRandom` 取 `works[0]` 跳详情**（不是随机列表），其余参数全部不传。
6. **没有 `/search` 路由**：搜索框就是「输入即搜」，把关键词写到 `/works?keyword=...`，由 `Works` 页调 `/api/search/...`。搜索无历史记录（仅 sessionStorage 暂存离开时的关键词）。
7. 搜索请求方式：`keyword.length > 500` **或**（勾了「带字幕」且`localSubtitledWorks`非空）→ `POST /api/search/`；否则 `GET /api/search/{encodeURIComponent(keyword)}`。**GET 也总带 `includeTranslationWorks:true`**。
8. 搜索 DSL 是纯客户端拼字符串（服务端只收 `keyword`）：`$tag:xxx$`、`$-tag:xxx$`、`$tagw:`、`$circle:`、`$va:`、`$rate:`、`$price:`、`$sell:`、`$age:`、`$duration:`、`$lang:`；多项用空格/换行分隔。
9. **收藏页 `/favourites` 的「我的评价」和「我的进度」是同一个端点** `GET /api/review`：review 模式传 `order/sort/page`，progress 模式额外传 `filter=<marked|listening|listened|replay|postponed>`；**请求不带 pageSize**，每页数量由服务端默认（实测 20）决定。
10. 收藏页排序映射：`标记时间→order=updated_at`、`评价→order=userRating`、`发布时间→order=release`、`评论数量→order=review_count`、`售出数量→order=dl_count`、`全年龄新作→order=nsfw&sort=asc`、`18禁新作→order=nsfw&sort=desc`；方向按钮 asc/desc，后两项禁用。默认 `updated_at + desc`。
11. **收藏页「分类整理 /folder」尚未实现**：直接显示 i18n `common.comingSoon`「尚未实现，敬请期待」；不存在本地文件夹/localStorage 分组逻辑。
12. 导出的来源枚举是 7 个：`rated/reviewed/marked/listening/listened/replay/postponed`；`POST /api/review/export-review-works-to-playlist {type, playlistID}`，目标列表用 `GET /api/playlist/get-playlists?filterBy=owned&pageSize=100`。
13. **星标（快速收藏）不是 review 接口**：默认目标是 `GET /api/playlist/get-default-mark-target-playlist`（通常是 `__SYS_PLAYLIST_MARKED`），点击星标 = `POST /api/playlist/add-works-to-playlist {id,works:[workId]}` / 取消 = `remove-works-from-playlist`；列表页通过 `withPlaylistStatus[]=[目标列表id]` 回填 `playlistStatus` 决定星标状态。
14. 写评价 `PUT /api/review`：`{work_id, rating(0→null), review_text, progress}`；删除 `DELETE /api/review?work_id=`。列表卡片内联评分只发 `{work_id,rating}`、进度只发 `{work_id,progress}`——说明服务端允许**部分字段更新**（与旧文档「必须整体回传」的强断言有出入，见 §8）。
15. 默认排序、首页开关、相似作品开关等**都是前端本地设置**（`localStorage.settings`），没有服务端同步；换设备不会跟随。

---

## 1. 全局：路由、持久化、设置默认值

### 1.1 路由表（`app.c5f7e7ac.js`，`const fi`）

| path | name | 组件来源 | 说明 |
|---|---|---|---|
| `/` | — | `Ue`（MainLayout） | 子路由；`path:""` 重定向到 `works` |
| `/works` | `works` | `Kt`（Works，app.js 内） | **首页/列表/搜索页** |
| `/popular` | `popular` | 动态 chunk（`extends Works`） | 热门作品页 |
| `/recommend` | `recommend` | 动态 chunk（`extends Works`） | 个性化推荐页 |
| `/work/:id(\d+)` | `work-legacy` | `ri`（Work 页） | 数字 id |
| `/work/RJ:id(\d+)` | `work` | `ri` | RJ 号 |
| `/work/:id/:sourceType/:sourceID` | `work-1` | `ri` | VJ/BJ 等 |
| `/circles` `/tags` `/vas` | — | chunk 5 `List`（props `restrict`） | 列表页 |
| `/playlists` | `playlists` | chunk 24 | 播放列表列表页 |
| `/playlist?id=` | `playlist` | chunk 23 | 播放列表详情页 |
| `/favourites` | — | chunk 1 `ddf4` | 重定向 props `mode:review`，`meta.auth:true` |
| `/favourites/review` | — | 同上 | 我的评价 |
| `/favourites/progress` | — | 同上 | 我的进度（默认 marked） |
| `/favourites/progress/{marked\|listening\|listened\|replay\|postponed}` | — | 同上 | 进度筛选 |
| `/favourites/folder` | — | 同上 | 分类整理（未实现） |
| `/settings` `/settings/subtitle-search` | — | chunk 10 / 16 | 设置 / 本地字幕搜索 |
| `/login` `/404` `*` | — | 重定向 works / chunk 6 | — |

> 注意：**没有 `/search` 路由**；`/login` 只是重定向到 `/works`（登录是全局弹窗，不是独立页）。

### 1.2 前端持久化（localStorage / sessionStorage）

| key | 写入方 | 内容 | 说明 |
|---|---|---|---|
| `jwt-token` | 登录 | JWT 字符串 | axios 拦截器加 `Authorization: Bearer` |
| `settings` | Settings store `dumpSetting` | JSON（除 `localSubtitledWorks`） | `showPopularAtHome` / `showRecommendAtHome` / `showSimilarWorksAtWorkDetail` / `sortBy`? 等 |
| `pageSize` | Works 页 mixin `9bf4` | number | `/works` 每页条数，默认 20 |
| `sortOption` | Works 页 mixin `9bf4` | `{label,order,sort}` | `/works` 排序，默认 `{label:"works.new",order:"create_date",sort:"desc"}` |
| `displayMode` | Works 页 mixin `9bf4` | `"compact-card"\|"detail"\|"list"` | 默认手机 compact-card、桌面 detail |
| `sortBy` | 收藏页 mixin `9bf4` | `{label,order}` | 收藏页排序，默认 `{label:"favourites.sortOptions.markedTime",order:"updated_at"}` |
| `page` / `pageSize` | URL query mixin `7c53`/`1334` | URL 参数 | 非 localStorage；`/favourites` 用 7c53（默认 20），`/playlist` 用 1334（默认 12） |
| `lastKeywordBeforeLeave` | 搜索 keyword mixin（模块 `4acd`） | sessionStorage | 离开 `/works` 后保留关键词；回首页不清空 |
| `dark` / `userPreferredLang` / `tagVoteRules` / `localVersion` | 其他 | — | 与本次调研无关 |

### 1.3 Settings 默认值（`app.c5f7e7ac.js` 里 Settings store 的 `state` 工厂）

| 设置项 | 默认值 | UI 文案（zh-CN） |
|---|---|---|
| `showPopularAtHome` | **true** | 显示热门作品（在首页显示本周全站热门作品） |
| `showRecommendAtHome` | **true** | 显示推荐作品（根据日常收听偏好） |
| `showSimilarWorksAtWorkDetail` | **true** | 显示相似作品（作品详情页） |
| `quickMarkTargetPlaylist` | `null`（登录后 `checkQuickMarkTargetPlaylistStatus` 拉取） | 默认播放列表 |
| `globalFilter` | `""` | 全局筛选（语法与搜索关键字相同） |
| `recommenderUuid` | 本地随机 UUID；登录后替换为用户 `recommenderUuid`，登出/游客恢复随机 | 个性化推荐用 |
| `enableSubtitle` | `zh-CN` 界面为 true | 启用字幕 |
| `localSubtitledWorks` | `[]`（来自 IndexedDB 字幕库） | 本地字幕作品 source_id 列表 |

### 1.4 401 / 未登录行为（axios 响应拦截器，`app.c5f7e7ac.js`）

- 服务端错误码 `jwt expired` → 提示 `auth.loginExpired`；`No authorization token was found` → 提示 `auth.needLogin`「请先登录」。
- 两种都会：清 `jwt-token`、`User/INIT {loggedIn:false}`、弹通知（带「登录」按钮打开登录弹窗），**不做路由跳转**。
- 路由 `meta.auth:true`（收藏页）在 bundle 中**未发现被任何守卫读取**（`beforeEach` 只处理移动端播放器隐藏）→ 匿名访问收藏页的表现是：请求 401 + 全局「请先登录」通知 + 空列表。**[B]**（是否在未抓取的 boot 文件中另有处理：**未确认**）

---

## 2. 首页 / 作品列表页（`/works`，组件 `Kt`）

### 2.1 页面默认值

| 项 | 值 | 备注 |
|---|---|---|
| 路由 | `/works`（`/` 重定向到此） | `keyword` 走 URL query |
| 默认排序 | `order=create_date&sort=desc`（「最新收录」） | 来自 `sortOption` localStorage 初值，**可被用户上次选择覆盖** |
| `page` | URL query，默认 1 | `parseInt(query.page)\|\|1` |
| `pageSize` | **20**（localStorage）；选项 20/40/60/80/100 | 请求一定带上 |
| `subtitleOnly` | `false`（仅本页内存，不持久化） | 复选框**只在 zh-CN 界面渲染**（`v-if locale==='zh-CN'`，标签 `common.translated`「带字幕」） |
| `displayMode` | 手机 `compact-card`、桌面 `detail`；另有 `list` | 持久化；`thumbnail` 已废弃→自动改 compact-card |
| `seed` | `Math.floor(100*Math.random())`（0–99） | 仅当 `order==="random"` 时随请求发送；切换排序会重新取随机 seed |
| `globalFilter` | `""` | 拼在 keyword 前面，参与搜索 |

### 2.2 排序下拉完整映射（数组顺序即 UI 顺序）

| i18n key | zh-CN 文案 | 请求 `order` | 请求 `sort` | 备注 |
|---|---|---|---|---|
| `works.releaseDesc` | 发售日期倒序 | `release` | `desc` | |
| `works.new` | 最新收录 | `create_date` | `desc` | **默认** |
| `works.ratingDesc` | 我的评价倒序 | `rating` | `desc` | 登录后才有意义 |
| `works.releaseAsc` | 发售日期顺序 | `release` | `asc` | |
| `works.dlCountDesc` | 销量倒序 | `dl_count` | `desc` | |
| `works.priceAsc` | 价格顺序 | `price` | `asc` | |
| `works.priceDesc` | 价格倒序 | `price` | `desc` | |
| `works.rateAverage2dpDesc` | 评价倒序 | `rate_average_2dp` | `desc` | 全站平均分 |
| `works.reviewCountDesc` | 评论数量倒序 | `review_count` | `desc` | |
| `works.idDesc` | RJ号倒序 | `id` | `desc` | |
| `works.idAsc` | RJ号顺序 | `id` | `asc` | |
| `works.sfwOnly` | 全年龄顺序 | `nsfw` | `asc` | 后端 `nsfw` 字段升序=全年龄在前 |
| `works.random` | 随机排序 | `random` | `desc` | **带 seed（0–99）** |

### 2.3 列表请求（`function te()` / `makeMainRequest()`）

| 场景 | 方法/路径 | 参数 |
|---|---|---|
| 普通列表 | `GET /api/works` | query：`order`、`sort`、`page`、`pageSize`、`seed`(仅 random)、`subtitle`(0/1)、`withPlaylistStatus[]`(登录且已绑定默认收藏列表时=`[targetPlaylistId]`) |
| 勾「带字幕」且本地字幕库非空 | `POST /api/works` | body：`{order,sort,page,pageSize,seed,subtitle,localSubtitledWorks,withPlaylistStatus}`（**POST 才会带 `localSubtitledWorks`**，用于端上字幕过滤） |
| 有 keyword 或 globalFilter | `GET/POST /api/search/...`（见 §3） | **不会调用 `/api/works`** |

要点：
- `/api/works` 请求**不带 keyword / recommenderUuid / includeTranslationWorks**（代码里 requestParams 有这两个字段，但 `te()` 只挑固定字段，keyword 被丢弃）。
- `withPlaylistStatus` 是数组；axios 默认序列化为 `withPlaylistStatus[]=uuid`（[D] 服务端要求这种格式）。
- 请求总数从响应 `data.pagination = {currentPage,pageSize,totalCount}` 取；页面标题旁显示 `(totalCount)`。
- 分页是底部 antd 分页器（页码跳转/每页条数），**没有 infinite scroll**；换页/换 pageSize 会清空 `works` 并重新请求（`requestWorksQueue`）。
- 空结果：当 `!loading && totalCount===0` 时页面底部显示字面量 **`END`**（未本地化）。guest 账号底部另显示 `works.guestLoginRateLimitTips`。
- R18：列表没有「隐藏 R18」开关；`nsfw` 封面在桌面端由 `CoverSFW` 组件模糊（hover 切换），移动端不模糊；`works.sfwOnly` 只是把全年龄排到前面。**[B]**

### 2.4 首页顶部横向区块：热门 / 推荐

| 项 | 热门（🔥） | 推荐（🌟） |
|---|---|---|
| 开关 | `Settings.showPopularAtHome`（默认 **开**） | `Settings.showRecommendAtHome`（默认 **开**） |
| 显示条件 | `page===1 && !keyword && showPopularAtHome` | 同上 + `showRecommendAtHome` + **且 recommend 前 3 个与 popular 前 3 个不全相同**（`!(isEqual(slice(0,3),slice(0,3)))`）+ 区块 `v-show="recommendWorks.length>0"` |
| 请求函数 | `function At()` → `POST /api/recommender/popular` | `function Ct()` → `POST /api/recommender/recommend-for-user` |
| body | `{keyword:"<globalFilter> <keyword>", page, pageSize:20, subtitle:0/1, localSubtitledWorks, withPlaylistStatus}` | 同上 + `recommenderUuid` |
| 触发时机 | mounted；globalFilter 变化；开关变 true；从第 2 页回到第 1 页（watcher `shouldShow*`） | 同左 |
| 展示 | `WorksSwiper`：swiper 轮播（2/3/4/6 列断点，`slidesPerView:6`，`autoplay 4s`），最多展示请求返回的全部 20 条 | 同左 |
| 标题点击 | 跳 `/popular` | 跳 `/recommend` |
| 卡片点击 | 作品详情（`getWorkDetailUrl`：DLSITE 且 RJ→`/work/RJxxxxxx`；VJ/BJ→`/work/{id}/DLSITE/{source_id}`；其他→`/work/{id}/{source_type}/{source_id}`） | 同左 |
| 卡片星标 | 有 `playlistStatus` 时显示；点击 emit mark → `onMarkBtnClicked`（见 §4.7） | 同左 |

> 注意排序/翻页并**不会**重新请求这两个区块（watcher 只监听 globalFilter、开关、`shouldShow*`）。

### 2.5 `/popular` 与 `/recommend` 页

- 两个页面都 `extends Works`（复用 data/methods/分页/URL query），但：
  - `sortOptions: []`（无排序下拉，模板显示占位）；
  - `shouldShowPopularSwiper / shouldShowRecommendSwiper` 恒 `false`（页内不再嵌套首页区块）；
  - `makeMainRequest()` 分别改为 `At(this.requestParams)` / `Ct(this.requestParams)`；
  - `bodyTitle` 为 `works.popular`「热门作品」/ `works.recommend`「推荐作品」。
- 因此：分页仍走 URL query `page`、pageSize 仍取 localStorage（默认 20），但请求体里 `order/sort/seed` 会被 At/Ct 丢弃，只有 `keyword/page/pageSize/subtitle/localSubtitledWorks/withPlaylistStatus`（+推荐页 `recommenderUuid`）。

### 2.6 侧边栏「随心听 / `sidebar.randomPlay`」

- 点击 → `requestRandomWork()`：调用 `function ae()` = `te({order:"betterRandom", sort:null, page:null, seed:null, subtitle:null})`
  → 实际就是 **`GET /api/works?order=betterRandom`**（null 参数被 axios 省略）。
- 取 `data.works[0]` → `$router.push(作品详情)`；无作品则什么都不做。
- 即「随机抽一条作品」，不是生成随机列表，也不传 seed。

---

## 3. 搜索

### 3.1 入口与提交行为

- 搜索框是全局顶栏 `Search` 组件（`app.c5f7e7ac.js` 模块 `c106`），**不在独立页面**；除 `/playlist` 页外都显示。
- 组件是一个 `q-select multiple use-chips`：
  - 输入过程**不发请求**，只在「选项/术语」变化时 emit `input`；
  - `selectedTerms` 变化 → 用 `SearchKeywordService.parseSingle(term).toString()` 用空格 join → emit；
  - App 侧 `keyword` setter（模块 `4acd`）→ `$router.push({name:"works", query:{keyword}})`（**不带 page → 回到第 1 页**）。
  - 因此搜索是**按术语（chip）触发的即时搜索**，不是按 Enter 才搜；输入框里未成 chip 的文本在 blur 时会被 `onNewValue` 收进 chip。
- 搜索历史：**没有**（无 localStorage 搜索历史）。仅 `sessionStorage["lastKeywordBeforeLeave"]`：在非 `/works` 页面 keyword 读这个值，回到首页时顶栏仍保留上次关键词。
- RJ 号判断：搜索框**没有**「识别 RJ/纯数字直接跳作品页」逻辑；`formatProductID`（`RJ`+6~8 位数字 ↔ 数字 id 互转）只用于列表卡 DOM id / 链接。`/work/RJ:id(\d+)` 路由由作品卡链接生成。**[B]**

### 3.2 GET / POST 选择（`function bt()`）

```
POST /api/search/           当 (subtitle===1 && localSubtitledWorks.length>0) || keyword.length > 500
GET  /api/search/{keyword}  其他情况（keyword 整段 encodeURIComponent）
```

| 方法 | 参数集合 |
|---|---|
| `GET /api/search/{keyword}` | query：`order`、`sort`、`page`、`pageSize`、`seed`(仅 random)、`subtitle`(0/1)、`includeTranslationWorks`(**恒 true**)、`withPlaylistStatus[]` |
| `POST /api/search/` | body：`keyword`、`order`、`sort`、`page`、`pageSize`、`seed`、`subtitle`、`localSubtitledWorks`、`includeTranslationWorks:true`、`withPlaylistStatus` |

- 关键：传给搜索接口的 keyword 是 `(globalFilter||"") + " " + keyword`，**无 globalFilter 时会多一个前导空格**（服务端实测能正常处理；Flutter 端不要照抄这个前导空格）。
- 搜索结果的**排序下拉与 `/works` 完全一致**（同一组件 `Ft` 13 项），分页方式也一致（`page` URL query、`pageSize` localStorage 默认 20）。
- 空结果同样显示字面量 `END`；搜索页与首页共用列表 UI（卡片/列表/紧凑三视图）。

### 3.3 搜索 DSL（`SearchKeywordService`，模块 `1882`）

语法（客户端解析，服务端只收字符串）：

| 形式 | 含义 |
|---|---|
| `纯文字` | 普通关键词；含空格时前端会加引号 `"a b"` |
| `-纯文字` / `-"a b"` | 排除该关键词 |
| `$ns:value$` | 完整特殊词（**必须首尾 `$`**，多项之间用空格或换行分隔） |
| `$-ns:value$` | 排除 |
| `$ns:` / `$-ns:` | 只输入命名空间（未闭合）→ 前端只用于自动补全，最终采用闭合形式 |

> 解析器 `parseMulti` 的正则只匹配 `$...$` 完整形式 + 引号词 + 普通词，所以**真正发给服务端的 keyword 里特殊词都带尾部 `$`**。

命名空间与取值（数值语义以 zh-CN 文案为准）：

| namespace | 别名 | 含义（zh-CN i18n） | 前端给出的候选值 | 示例 |
|---|---|---|---|---|
| `tag` | `t` | 搜索标签 | 本地标签名（按当前界面语言 `getLocaleTagName`，按标签 count 排序，GET `/api/tags/` 缓存） | `$tag:耳かき$` |
| `tagw` | `tw` | 包含低愿力标签（低票标签也纳入） | 同上 | `$tagw:睡眠$` |
| `circle` | `c` | 搜索社团 | GET `/api/circles/`，按 count 倒序 | `$circle:〇〇$` |
| `va` | `v` | 搜索声优 | GET `/api/vas/` | `$va:恋鈴桃歌$` |
| `rate` | — | 筛选评分（**大于**） | `4.7` `4.75` `4.8` `4.85` `4.9` `4.95` | `$rate:4.8$` |
| `price` | — | 筛选价格（**大于**） | `100` `300` `500` `700` `1000` `2000` | `$price:500$` |
| `sell` | — | 筛选销量（**大于**） | 同 price | `$sell:1000$` |
| `age` | — | 筛选年龄分级 | `general`（全年龄）/ `r15` / `adult` | `$age:general$` |
| `duration` | `d` | 筛选作品时长（**大于**） | `20m` `30m` `40m` `50m` `1h` `1.2h` | `$duration:1h$` |
| `lang` | — | 筛选语言 | `JPN` `ENG` `CHI_HANS` `CHI_HANT` `CHI` `KO_KR` `SPA` `ITA` `GER` `FRE` | `$lang:CHI_HANS$` |
| `-tag` | — | 排除标签 | 同 tag | `$-tag:睡眠$` |
| `-tagw` | — | 排除低愿力标签 | 同 tagw | `$-tagw:xxx$` |
| `-circle` / `-va` | — | 排除社团/声优 | 同上 | `$-va:xxx$` |
| `-age` | — | 排除年龄分级 | 例如 `$-age:adult$` = 全年龄 & R-15（i18n 演示值） | `$-age:adult$` |
| `-duration` | — | **作品时长（小于）**（i18n 明确「小于」，不是单纯排除） | 同 duration | `$-duration:30m$` |
| `-lang` | — | 排除语言 | 同 lang | `$-lang:ENG$` |

补充：
- `$` 单独输入时，自动补全会列出 17 个命名空间：`tag tagw circle va duration rate price sell age lang -tag -tagw -duration -circle -va -age -lang`（**没有 `-rate` / `-price` / `-sell` 的补全项**）。
- 选中某个候选时还会追加一个「反向」候选（同样的值但加/去 `-`，文案 `search.reverse`）。
- `$age:` 的显示文案映射：`general`=⚪仅全年龄、`r15`=🟠仅R-15、`adult`=🔞仅R-18、`$-age:adult`=🟡全年龄&R-15。
- 值过滤：先按当前已输入 value 做模糊匹配（阈值 0.3），再把「当前精确值」排在第一位。
- 图标/标签点击行为（`AdvanceSearchMenu`）：**单击标签 chip = 以该标签重新发起搜索**（keyword 替换为 `$tag:名称$`）；右键菜单=「🔍 过滤（追加到当前搜索）」「🚫 排除」「⛔ 永久排除（写入 globalFilter 设置）」「📋 复制文本」。追加时用 `\n` 分隔。
- 标签/社团/声优建议值使用**当前界面语言的本地化名称**（服务端按名称匹配，是否支持跨语言名称 **未确认**）。

### 3.4 其他搜索相关

| 项 | 行为 |
|---|---|
| 排序 | 与 `/works` 同一 13 项 |
| 分页 | 同 `/works`（page 在 URL、pageSize 在 localStorage） |
| 无结果文案 | 字面量 `END`（仅总数=0 时） |
| 搜索历史 | 无 |
| `globalFilter` | 设置页「全局筛选」，语法同 DSL；所有搜索/首页推荐请求都会把它拼在 keyword 前 |
| 高级搜索 UI | 没有独立筛选面板；全部通过 DSL 文本/自动补全/chip 菜单完成 |

---

## 4. 收藏页 `/favourites`（chunk `1.41f6f8cc.js` 模块 `ddf4`，组件 `Favourites`）

### 4.1 路由与 tab

| URL | `mode` | `progress` | 说明 |
|---|---|---|---|
| `/favourites` | review | — | 等价 `/favourites/review` |
| `/favourites/review` | review | — | 「我的评价」 |
| `/favourites/progress` | progress | `marked` | 「我的进度」默认 tab |
| `/favourites/progress/marked` | progress | marked | 想听 |
| `/favourites/progress/listening` | progress | listening | 在听 |
| `/favourites/progress/listened` | progress | listened | 听过 |
| `/favourites/progress/replay` | progress | replay | 重听 |
| `/favourites/progress/postponed` | progress | postponed | 搁置 |
| `/favourites/folder` | folder | — | **未实现**（显示 `common.comingSoon`） |

- 页面顶部 `q-btn-toggle`：我的评价 / 我的进度（`mode` setter 直接 push `/favourites/{mode}`）。
- progress 模式下再显示第二个 `q-btn-toggle`（5 个状态），setter push `/favourites/progress/{status}`。
- 全部路由 `meta.auth:true`（但未发现守卫使用，见 §1.4）。

### 4.2 请求（`requestWorksQueue` → 模块 `2a5b` 的 `GET /api/review`）

| 模式 | 端点 | 实际参数 |
|---|---|---|
| review（我的评价） | `GET /api/review` | `order=<sortBy.order>`、`sort=<sortMode>`、`page=<page>` |
| progress（我的进度） | `GET /api/review` | 同上 + `filter=<progress>`（marked/listening/listened/replay/postponed） |
| folder | **不发请求** | 直接 `common.comingSoon` |

- `sortMode` 是组件内 data，默认 `"desc"`，**不持久化**；顶部箭头按钮在 desc/asc 间切换。
- 请求**不带 `pageSize`**（`function o({order,sort,page,filter}={})` 只有这 4 个字段）；每页数量由服务端默认值决定（[D] 实测 `pagination.pageSize=20`）。
- 响应：`data.works` + `data.pagination`（`{currentPage,pageSize,totalCount}`）；Pagination 组件的 `pageSize` 用响应值、`total` 用 totalCount，**没有 show-size-changer**（每页数量不可改）。
- `page` 来自 URL query（mixin `7c53`，默认 1；`pageSize` query 默认 20 但**未参与请求**）。
- 初次 `data.pagination` 占位 `{currentPage:0,pageSize:12,totalCount:0}`（仅是渲染前占位，不是请求值）。
- 监听：排序/方向/mode/progress 变化 → `reset()`（清列表、重置分页、重拉当前页）；`page` 变化 → `reset(false)`；登录状态变化 → 重拉。

### 4.3 收藏页排序映射（`data.sortOptions`，顺序即 UI 顺序）

| i18n key | zh-CN 文案 | 请求 `order` | 方向来源 | 备注 |
|---|---|---|---|---|
| `favourites.sortOptions.markedTime` | 标记时间 | `updated_at` | 箭头 asc/desc | **默认**（desc） |
| `favourites.sortOptions.rating` | 评价 | `userRating` | 箭头 | 注意是 `userRating` 不是 `rating` |
| `favourites.sortOptions.releaseDate` | 发布时间 | `release` | 箭头 | |
| `favourites.sortOptions.reviewCount` | 评论数量 | `review_count` | 箭头 | |
| `favourites.sortOptions.dlCount` | 售出数量 | `dl_count` | 箭头 | |
| `favourites.sortOptions.sfw` | 全年龄新作 | `nsfw`（**sort 强制 asc**） | 禁用 | 代码：order=allage 时改 `{order:"nsfw",sort:"asc"}` |
| `favourites.sortOptions.nsfw` | 18禁新作 | `nsfw`（**sort 强制 desc**） | 禁用 | 代码：order=nsfw 时改 `{order:"nsfw",sort:"desc"}` |

- 排序对象整体存 localStorage `sortBy`；旧 key `sortByFavourites` 会**主动删除**（mounted 时）。
- 方向按钮：`sortButtonDisabled = order==="allage" || order==="nsfw"`。

### 4.4 列表项展示差异（`FavListItem`）

| 内容 | review 模式 | progress 模式 |
|---|---|---|
| 封面(160×120)/标题/社团/发售日/声优 | ✔ | ✔ |
| 个人评分 | `q-rating`（可点，`metadata.userRating` 存在才显示；点星=PUT review 只传 `{work_id,rating}`，成功后 refetch；0 星不会提交） | 同左（还是显示评分，也可点） |
| `metadata.updated_at` | 显示（原始字符串） | 显示 |
| 评价文字 | `q-card` 显示 `metadata.review_text`（空则隐藏），点击打开编辑弹窗 | 不显示 |
| 进度切换 | 不显示 | `q-btn-toggle` 5 状态，切换即 PUT review `{work_id,progress}`，成功后 refetch |
| 编辑按钮 | 「编辑」→ 打开 `WriteReview` 弹窗 | 同左 |
| 点击条目空白处 | 打开 `WriteReview` 弹窗 | 同左 |
| 空态 | `favourites.favouriteEmptyTips`「在作品界面上点击星标、标记进度，标记的音声就会出现在这里啦」 | 同左 |

### 4.5 「导出到播放列表」

- 图标按钮（右上角，SVG 导出图标）→ 对话框 `FavoriteExportDialog`：

| 字段 | 内容 |
|---|---|
| 导出来源 `source` | 选项 = `["rated","reviewed","marked","listening","listened","replay","postponed"]`，文案 = `favourites.export.source.<x>`（`rated` 打分过的、`reviewed` 评论过的，其余复用 `common.progressEnum`）；默认：review 模式 `rated`，progress 模式 = 当前 `progress` |
| 目标播放列表 | `GET /api/playlist/get-playlists?filterBy=owned&pageSize=100` 返回 `playlists`，显示 `名称 (works_count)`；必填 |
| 提交 | `POST /api/review/export-review-works-to-playlist` body `{type:<source>, playlistID:<id>}`；成功后通知 `favourites.export.exportSuccess + "(" + data.rowCount + ")"` |

### 4.6 「分类整理 / `folder`」

- **不是**本地分组，也不读写任何 storage/IndexedDB：模板里 `"folder"===mode → <div>{{ $t("common.comingSoon") }}</div>`，即「尚未实现，敬请期待」。**[B]**
- 与 `/api/playlist` 系统歌单也没有关系（该 tab 无任何请求）。**[B]**

### 4.7 星标 / 「加入收藏」到底调什么

结论：**星标 = 加入「默认标记目标播放列表」，不是 review 接口**。

1. 初始化：App 启动后 dispatch `Settings/checkQuickMarkTargetPlaylistStatus`（`app.c5f7e7ac.js`）：
   - 若本地已有 `quickMarkTargetPlaylist`：`GET /api/playlist/get-playlist-metadata?id=` 校验 `user_name` 是否本人，不是则重置；
   - 若没有：`GET /api/playlist/get-default-mark-target-playlist` → 写入设置（服务端默认返回 `__SYS_PLAYLIST_MARKED`，[D]）；
   - 重置/更换时弹通知 `settings.quickMarkTargetPlaylistReset`。
2. 列表/详情请求带 `withPlaylistStatus[]=[quickMarkTargetPlaylist.id]`（仅登录且已有目标列表），响应每项多 `playlistStatus: {<playlistId>: bool}`。
3. 卡片右上角星标 `show-mark-btn = !!metadata.playlistStatus`，`isMarked = playlistStatus[quickMark.id]`；点击 `emit("mark", !isMarked)`：
   - 加入：`POST /api/playlist/add-works-to-playlist` body `{id:<targetPlaylistId>, works:[workId]}`（模块 `3070`）
   - 取消：`POST /api/playlist/remove-works-from-playlist` body `{id, works:[workId]}`（模块 `7f32`）
   - 先本地乐观改 `playlistStatus[id]`，失败回滚并 `dispatch("Settings/checkQuickMarkTargetPlaylistStatus")` 重新校准；成功通知 `common.notify.addSuccess/deleteSuccess`。
- 未登录：`withPlaylistStatus` 为空 → `show-mark-btn=false`，**列表页根本不显示星标按钮**。**[B]**
- 详情页还有 `AddToPlaylistBtnDropdown`（添加到任意播放列表，见 §6）。

---

## 5. 评价 / 进度交互（`WriteReview` 模块 `c16d` + 内联交互）

### 5.1 弹窗字段

| 字段 | 控件/默认 | 说明 |
|---|---|---|
| 星级 `rating` | `q-rating`（`max` 默认 5；`icon=star_border`、`icon-selected=star`、`icon-half=star_half`） | 打开时取 `metadata.userRating`；点击产生 1–5 整数；0=未评分；**提交时 0 → null**。半星仅能展示（服务端若返回 .5），点击不产生半星 **[P]** |
| 进度 `progress` | 5 个 `q-btn-toggle` 选项（`common.progressEnum`）：`marked`想听 / `listening`在听 / `listened`听过 / `replay`重听 / `postponed`搁置 | 打开时取 `metadata.progress`；每项图标在详情页下拉里统一用 material icon `headset`（无独立颜色） |
| 评论文字 `reviewText` | `q-input type=textarea filled` | 打开时取 `metadata.review_text`；**前端无长度限制/无 maxlength**（服务端限制未确认） |
| 按钮 | 「删除标记」（红，二次确认） / 「确定」（提交） | 删除确认弹窗：`writeReview.secondConfirmDeleteMarker`「确定要删除标记吗？」+ 确定/取消 |

### 5.2 保存 / 删除（`app.c5f7e7ac.js` 模块 `2a5b`）

```
PUT /api/review
body: { work_id, rating: (rating===0 ? null : rating), review_text, progress }
DELETE /api/review?work_id={workId}
```

- 成功后 `showSuccNotif(data.message)`、`modified=true`、关闭弹窗并 `$emit("closed", modified)`，父组件据此 refetch 列表/`resetMeta`。
- 删除同样发 DELETE，成功后 refetch。
- 非乐观更新（评价/删除均为「请求成功→通知→重置→父组件重拉」）；详情页的内联评分/进度是**先改本地 metadata 再 PUT，最后 `resetMeta` 重拉**。
- 未登录：无本地判断，靠 401 拦截器弹「请先登录」+ 登录按钮（**不会**跳登录页）。

### 5.3 作品详情页（组件 `WorkDetails` / `Work` 页）

| 交互 | 行为 |
|---|---|
| 平均分 | 红色大字 `metadata.rate_average_2dp`；星级显示 `userRating ?? rate_average_2dp`（有个人评分时蓝色，否则琥珀色）；tooltip 显示 `rate_count_detail` 各星级占比 |
| 点星评分 | `setRating(e)`：`metadata.userRating = (e===0?null:e)`，然后 PUT review `{work_id,rating,review_text,progress}`（带已有评论/进度）→ 成功通知 + `resetMeta` 重拉 |
| 进度 | 「标记进度」`q-btn-dropdown`，5 项（icon `headset`，当前项才显示 icon）→ `setProgress` 先改本地再 PUT 全字段 |
| 写评论 | 「写评论」按钮打开 `WriteReview` 弹窗（`workid`+`metadata`） |
| 添加到播放列表 | `AddToPlaylistBtnDropdown` |
| 详情数据 | 匿名：`GET /api/workInfo/{id}`（旧接口）+ `GET /api/tracks/{id}?v=2`；**登录后追加 `GET /api/work/{id}` 并以其结果覆盖 metadata**（为了拿 `userRating/review_text/progress` 等个人字段）；`globalFilter` 变化会重取相似作品。**[B]** |
| 相似作品 | `settings.showSimilarWorksAtWorkDetail`（默认 true）且 `neighbors.length>0` 时，在文件树下方显示 `WorksSwiper`；请求 `POST /api/recommender/item-neighbors` body `{keyword:<globalFilter>, itemId:<路由 id 字符串>, localSubtitledWorks, withPlaylistStatus}`（**无 page/pageSize**）→ `data.works`。**[B]** |

### 5.4 列表卡片上的评分/星标

- `WorkCard` 显示可点 `q-rating`：值 = `metadata.userRating ?? metadata.rate_average_2dp`；点击：
  `PUT /api/review {work_id, rating}`（**只传这两个字段**，乐观改本地，失败回滚）→ 说明服务端允许部分字段更新。
- 卡片不显示进度徽章（进度只在收藏页/详情页操作）。
- 星标按钮见 §4.7。

---

## 6. 播放列表（简要）

### 6.1 页面与端点

| 页面 | 端点 | 参数 |
|---|---|---|
| `/playlists` | `GET /api/playlist/get-playlists` | `page`、`pageSize`、`filterBy`（`all` 默认 / `owned` / `liked`）；pageSize 来自 URL query（mixin `7c53` 默认 **20**），下拉选项 12/24/48/96；分页字段 `{currentPage,pageSize,totalCount}` |
| `/playlist?id=` | `GET /api/playlist/get-playlist-metadata` | `id` |
| 同上 | `GET /api/playlist/get-playlist-works` | `id`、`page`、`pageSize`（URL query，mixin `1334` 默认 **12**；选项 12/24/48/96）；**无 orderBy/sort 参数** |
| 同上 + 关键词 | `POST /api/playlist/get-playlist-works-by-keyword` | `{id, keyword, page, pageSize, orderBy:"create_date"(默认), sort:"desc"(默认), subtitlesOnly:false, localSubtitledWorks, includeTranslationWorks:true}`；组件只传 `id/keyword/page/pageSize/localSubtitledWorks`，其余走默认 |
| 同上 | `GET /api/playlist/get-liked-status?id=` → `{id,liked}`；`POST like-playlist` / `remove-like-playlist` `{id}` | |
| 同上（作者） | `POST edit-playlist-metadata` `{id, data:{name,privacy,description}}`；`POST delete-playlist` `{id}`；`POST add-works-to-playlist` / `remove-works-from-playlist` `{id,works:[...]}` | |
| 创建列表 | `POST /api/playlist/create-playlist` | `{name, privacy, locale, description, works:[RJ号...]}`（创建时 works 用 `source_id` 字符串） |

### 6.2 添加到播放列表 / 已存在状态

- 详情页「添加到播放列表」下拉（`PlaylistDropdownItems`）：
  `GET /api/playlist/get-work-exist-status-in-my-playlists?workID=&page=&version=2`
  - 代码 helper 有 `pageSize` 形参，但**调用只传 workID/page（pageSize 省略）**；响应含 `playlists[]`（每项带 `exist`、`works_count`）+ `pagination`（初值 pageSize 12 仅占位）。
  - 勾选/取消：`add-works-to-playlist` / `remove-works-from-playlist`，本地乐观 ±1 `works_count`，失败回滚。
  - 未登录时列表显示 `auth.needLogin`；「新建播放列表」按钮打开创建弹窗，创建时 works=`[当前作品 source_id, ...导入的作品]`。
- 播放列表页内可删除作品（remove-works）、编辑、删除整个列表；删除列表后 dispatch `checkQuickMarkTargetPlaylistStatus`。

### 6.3 系统保留播放列表

- `__SYS_PLAYLIST_MARKED` → 显示「我标记的」；`__SYS_PLAYLIST_LIKED` → 显示「我喜欢的」（i18n `playlist.preservedPlaylistName.*`）。
- 游客不能创建歌单；不能创建/删除系统保留歌单；不能喜欢自己的歌单（`playlist.cannot*` 文案）。

---

## 7. 页面 ↔ 端点对照表

| 客户端功能 | 页面逻辑（asmr.one） | 端点 / 关键参数 |
|---|---|---|
| 首页作品列表 | `/works`，默认「最新收录」；分页器换页 | `GET /api/works?order&sort&page&pageSize&subtitle&withPlaylistStatus[]`；`order=random` 时带 `seed` |
| 首页列表（本地字幕筛选） | 勾「带字幕」且本地字幕库非空 | `POST /api/works`（+`localSubtitledWorks`） |
| 首页热门横条 | page1 且无 keyword；开关默认开 | `POST /api/recommender/popular` `{keyword,page,pageSize:20,subtitle,localSubtitledWorks,withPlaylistStatus}` |
| 首页推荐横条 | 同上 + 开关默认开；与前 3 个相同则隐藏 | `POST /api/recommender/recommend-for-user`（+`recommenderUuid`） |
| 热门页 `/popular` | 复用 Works，无排序；分页器 | `POST /api/recommender/popular`（page/pageSize/subtitle…） |
| 推荐页 `/recommend` | 同上 | `POST /api/recommender/recommend-for-user`（+`recommenderUuid`） |
| 搜索 | 顶栏 Search → `/works?keyword=`；即时搜索 | `GET /api/search/{keyword}` 或 `POST /api/search/`（>500 或带字幕+本地字幕） |
| 搜索建议 | 输入 `$`/`$tag:` 等 | 纯客户端；tag/circle/va 建议源：`GET /api/tags/` `/api/circles/` `/api/vas/` |
| 作品详情 | `/work/RJxxxxxx` | 匿名 `GET /api/workInfo/{id}`；登录后 `GET /api/work/{id}` 覆盖；`GET /api/tracks/{id}?v=2` |
| 相似作品 | 详情页底部 | `POST /api/recommender/item-neighbors` `{keyword,itemId,localSubtitledWorks,withPlaylistStatus}` |
| 收藏-我的评价 | `/favourites/review` | `GET /api/review?order&sort&page` |
| 收藏-我的进度 | `/favourites/progress/<status>` | `GET /api/review?order&sort&page&filter=<status>` |
| 收藏排序/方向 | 下拉 + 箭头 | 见 §4.3；`rating→userRating`、`sfw/nsfw→order=nsfw` |
| 收藏分页 | 分页器（不可改每页数量） | 请求不带 pageSize；响应 `pagination` |
| 导出收藏 | 导出弹窗 | `POST /api/review/export-review-works-to-playlist` `{type,playlistID}` |
| 写 / 改评价 | 卡片编辑、详情「写评论」 | `PUT /api/review` `{work_id,rating(0→null),review_text,progress}` |
| 删评价/标记 | 弹窗「删除标记」 | `DELETE /api/review?work_id=` |
| 内联评分 | 列表卡/详情星级 | `PUT /api/review {work_id,rating}`（部分字段） |
| 快速收藏（星标） | 卡片星标 | `GET get-default-mark-target-playlist` → `POST add-works-to-playlist` / `remove-works-from-playlist` |
| 收藏状态回填 | 列表请求 | `withPlaylistStatus[]=[targetPlaylistId]` → `playlistStatus` |
| 随心听 | 侧边栏 | `GET /api/works?order=betterRandom` → works[0] |
| 播放列表列表 | `/playlists` | `GET get-playlists?page&pageSize&filterBy(all/owned/liked)` |
| 播放列表详情 | `/playlist?id=` | `GET get-playlist-metadata`；`GET get-playlist-works?id&page&pageSize` |
| 列表内搜索 | 详情页搜索框 | `POST get-playlist-works-by-keyword`（orderBy=create_date,sort=desc） |
| 喜欢歌单 | 详情页心形 | `GET get-liked-status`；`POST like-playlist` / `remove-like-playlist` |
| 添加到任意歌单 | 详情页下拉 | `GET get-work-exist-status-in-my-playlists?workID&page&version=2`；add/remove-works |
| 社团/标签/声优页 | `/circles` `/tags` `/vas` | `GET /api/circles/` `/api/tags/` `/api/vas/`，前端按 count 倒序 + 本地关键字过滤（无分页） |
| 本地字幕内容搜索 | `/settings/subtitle-search` | 纯浏览器端 IndexedDB，无服务端 API |

---

## 8. 与 `docs/asmrone-endpoints.md` 相比的新增 / 纠正项

| # | 项目 | 旧文档 | 本次 bundle 证据 | 处理建议 |
|---|---|---|---|---|
| 1 | `/works` 默认排序 | 未明确（易误解为 releaseDesc） | `sortOption` 初值 `{label:"works.new",order:"create_date",sort:"desc"}` | **纠正：默认「最新收录」= create_date desc**；releaseDesc 只是下拉第一项 |
| 2 | pageSize 默认 | 只写「建议 20~50」 | Works：localStorage `pageSize` 初值 20、选项 20/40/60/80/100；收藏页不传；播放列表 12（URL） | 补充各页默认值/来源 |
| 3 | 收藏页 GET /api/review | 只写「query order/sort/page/pageSize/filter」 | 前端固定传 `order/sort/page`，progress 模式才有 `filter`；**不传 pageSize** | 纠正：pageSize 由服务端默认；分页字段 currentPage/pageSize/totalCount |
| 4 | 收藏页「我的评价 vs 我的进度」 | 表述为「我的评论/进度列表」 | 同一端点同一排序；仅 `filter` 与 UI 不同 | 补充模式差异 |
| 5 | 收藏页排序 | 示例 updated_at / id | 7 项映射，含 `rating→userRating`、`sfw/nsfw→nsfw asc/desc` | 新增映射表 |
| 6 | 分类整理 folder | 未提及 | `common.comingSoon`，无本地分组逻辑 | **纠正：功能未实现** |
| 7 | 导出 type 枚举 | 「rated / progress 等来源」 | 7 值：rated/reviewed/marked/listening/listened/replay/postponed；目标列表 `filterBy=owned&pageSize=100` | 补全 |
| 8 | 星标/取消收藏 | 已说 = 加 playlist（正确） | 补充：默认目标列表来自 `get-default-mark-target-playlist`；列表用 `withPlaylistStatus[]` 回填；失败重校准 | 补细节 |
| 9 | PUT /api/review 语义 | 「整体覆盖，必须回传已有 rating/review_text」 | 列表卡内联评分只发 `{work_id,rating}`、进度只发 `{work_id,progress}`；详情/弹窗发全字段 | **弱化「必须」**：服务端允许部分字段；Flutter 端可安全「先读后合并」或只传变更字段（建议合并，避免误清空） |
| 10 | 首页热门/推荐区块 | 仅列 recommender 端点 | 开关默认 **都开**；page1 且无 keyword 才显示；`pageSize:20`；推荐前3=热门前3 时隐藏；无排序时刷新 | 新增 |
| 11 | `/popular` `/recommend` 页 | 未提路由 | 存在独立路由页，复用 Works，主请求走 recommender POST | 新增 |
| 12 | 搜索入口 | 有「搜索」概念 | **无 /search 路由**；搜索即 `/works?keyword=`；即时搜索、无历史、GET/POST 阈值（>500 或 带字幕+本地字幕） | 新增 |
| 13 | 搜索参数 | 列了带 `keyword` 的 GET/POST | GET 参数无 body；GET 也带 `includeTranslationWorks=true`；POST 才带 localSubtitledWorks；keyword 实际值前面会拼 globalFilter+空格 | 纠正/补充 |
| 14 | DSL 排除写法 | 示例 `$-tag:睡眠$` | 正确；补充 `-duration` = 时长（小于）而非排除；无 `-rate/-price/-sell` 建议项；别名 t/tw/c/v/d；取值枚举（rate 4.7~4.95、price/sell 100~2000、age general/r15/adult、lang 10 个、duration m/h） | 补全 |
| 15 | 作品详情端点 | 列了 workInfo 与 work | 匿名用 `workInfo`，**登录后才追加 `/api/work/{id}` 覆盖**；相似作品请求无 page/pageSize | 补页面逻辑 |
| 16 | 随机播放 | `order=betterRandom` | 即「随心听」：单条 works[0] 跳详情；不传 seed/page | 补交互 |
| 17 | 播放列表内搜索 | orderBy/sort 参数 | 前端固定默认 `orderBy=create_date, sort=desc, subtitlesOnly=false, includeTranslationWorks=true`，UI 不暴露；get-playlist-works 无排序参数 | 修正「前端是否暴露」 |
| 18 | get-work-exist-status | 列 page/pageSize/version=2 | 前端实际只传 workID/page/version=2（pageSize 省略） | 纠细节 |
| 19 | 系统保留歌单 | MARKED/LIKED | 显示名「我标记的 / 我喜欢的」；游客/保留歌单限制文案 | 补 UI 名 |
| 20 | 未登录访问收藏页 | 未提 | 无路由守卫；靠全局 401 拦截器「请先登录」通知；星标按钮不显示 | 新增 |

---

## 9. 未确认 / 风险点（实现时建议留余地）

1. **PUT /api/review 的部分更新语义**：前端不同入口分别只传 `{work_id,rating}` / `{work_id,progress}` / 全字段，说明服务端按字段更新；但旧文档称「整体覆盖」。Flutter 端建议**始终合并已有字段**再提交（最安全）。
2. `/api/review` 的 review 模式（不带 filter）服务端返回范围：是「所有标记过的作品」还是「有评分/评论的」——前端不做二次过滤，**未确认**。
3. 收藏页每页数量：请求不带 pageSize，按服务端默认（旧文档实测 20）；其他 `get-work-exist-status` 默认每页数量 **未确认**。
4. `$rate/$price/$sell/$duration` 的比较是否严格「大于」（i18n 写「大于」，服务端实现未实测）。
5. `$tag:` 等使用本地化名称匹配服务端标签是否跨语言生效（建议 Flutter 端优先用作品 `tags[].name` 原文/界面语言名对照尝试）。
6. `tagw`「低愿力标签」的服务端判定阈值未确认。
7. 搜索关键词长度阈值 500 是**字符长度**（`e.length > 500`）。
8. `rating` 半星：UI 只渲染 `icon-half`，点击是否会产生 .5 取决于 QRating，默认点击是整数；服务端是否接受 0.5 **未确认**。
9. 路由 `meta.auth:true` 是否在未抓取的 boot/chunk 0 中有守卫处理 **未确认**（当前 bundle 内未发现）。
10. `seed` 取值 0–99 是否为服务端期望范围 **未确认**（只影响 random 排序稳定性）。
11. 首页推荐在匿名下用客户端随机 `recommenderUuid`，服务端是否返回有效推荐 **未确认**。
12. 搜索无结果时页面显示英文 `END`，非本地化（实现时建议自定义空态）。
13. `works.sfwOnly` 的 `order=nsfw&sort=asc` 语义（nsfw 字段升序）为前端约定，服务端字段排序方式 **未确认**。
