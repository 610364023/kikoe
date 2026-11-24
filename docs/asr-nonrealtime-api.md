# 阿里云百炼「非实时语音识别（文件转写）」API 实测笔记

> 面向 `kikoe`（Kikoeru/ASMR One 客户端）ASR 歌词重做：长音频 → 句级时间戳 → LRC/SRT。
> 实测时间：**2026-11-02**（华北2/北京，旧通用域名 `https://dashscope.aliyuncs.com`，用户环境变量 `DASHSCOPE_API_KEY`）。
> 实测音频：
> 1. 日语 TTS：`qwen-audio-3.1-tts-flash` + `xunanchuan_v3.1`，16kHz 单声道 WAV，10.64s（340,524 B）；
> 2. 中文 TTS：含「测试」的句子，16kHz 单声道 WAV，8.24s（263,724 B）；
> 3. 真实日语 ASMR：asmr.one 作品 1727560「本編mp3/01.導入パート.mp3」，MP3、48kHz 立体声、20,655,360 B、**516.331s**（验证上传/识别/时间戳的真实尺度）。
> 所有密钥、签名 URL、工作空间 ID 均已脱敏；fixtures 见 `test/fixtures/asr/`。

---

## 0. 结论速览（TL;DR）

| 问题 | 结论 |
|---|---|
| 句级时间戳 | `transcripts[].sentences[].begin_time/end_time`，单位**毫秒**；Qwen-Audio-3.1/3.0、Fun-ASR、Paraformer 实测均返回；Qwen3-ASR Filetrans 文档称默认句级、`enable_words=true` 字级（本环境未跑通，见 §8）。 |
| 推荐模型 | **`qwen-audio-3.1-asr-flash-filetrans`**（日语效果好、句级/字级、支持热词/上下文/说话人分离）；性价比备选 **`fun-asr`**；`paraformer-v2` 不适合日语字幕（无标点、整段一句）。 |
| 长音频 | Qwen-Audio-ASR-Filetrans、Fun-ASR、Qwen3-ASR-Filetrans、Paraformer 均支持 **12 小时 / 2GB**（官方文档）；实测 516s/20.6MB MP3 通过。 |
| 上传方式 | 手机本地文件必须先 `GET /api/v1/uploads?action=getPolicy&model=...` 拿 OSS 临时凭证 → multipart 上传 → 得到 `oss://...`（**48h 有效**，仅 REST 支持）。 |
| 提交/查询 | `POST /api/v1/services/audio/asr/transcription`（异步，需 `X-DashScope-Async: enable`、`X-DashScope-OssResourceResolve: enable`）→ `GET /api/v1/tasks/{task_id}` 轮询。 |
| 敏感词默认行为 | 不传 `special_word_filter` 时默认启用官方词表，命中替换为等长 `*`。**可自行关闭**：`special_word_filter.system_reserved_filter=false`（实测提交成功）。 |
| 官方词表语言 | 下载的词表 284 行：261 行纯中文、13 行纯英文/数字、其余中英混合；**无任何日语假名**，即官方词表仅覆盖中英文。日语 ASMR 默认过滤对结果基本无影响（实测默认 vs 关闭输出完全一致）。 |
| 自定义敏感词 | `filter_with_signed.word_list: ["测试"]` 实测生效：「测试」→「**」；`system_reserved_filter` 与自定义词表可同时生效。 |
| 取消任务 | 仅 `PENDING` 可取消；本环境任务调度极快（提交→scheduled 约 35–60ms），**PENDING 窗口几乎不可观测**；RUNNING/SUCCEEDED/已取消后再取消均返回 `400 UnsupportedOperation`；不存在的 task_id 返回 `400 InvalidParameter: Task is not exist.`。客户端应把取消当成 best-effort，真正停止以“停止轮询/丢弃结果”为准。 |
| 结果 URL 有效期 | `transcription_url` **24 小时**有效；拿到后立即下载落盘（失败可重新查询任务拿新 URL，若仍在有效期）。 |
| 识别速度 | 10.64s 日语 TTS：约 1.16–1.18s 完成（固定开销约 0.8s）；516.33s ASMR：约 **8.8–11.4s** 完成（约 **45–58× 实时**），52 句级时间戳。 |
| usage 语义 | Qwen-Audio 系列按 **token** 计费（`input_tokens/output_tokens/total_tokens`）；Fun-ASR/Paraformer/Qwen3 按**音频秒数**计费（`usage.duration`）。`usage.duration` = 识别内容时长（秒，向下取整），**可能明显小于音频总长**（ASMR：417 vs 516.331），不是音频时长。 |
| Qwen3-ASR-Filetrans | 本环境（旧通用域名）提交成功但任务 FAILED：`InvalidParameter.MalformedURL / A valid file URL is required.`（oss://、HTTPS、官方示例 URL 全失败）；官方示例走业务空间专属域名 `{WorkspaceId}.cn-beijing.maas.aliyuncs.com`，推测该模型需专属域名，**未实测确认**。 |

---

## 1. 官方参考链接

| 内容 | 链接 |
|---|---|
| 非实时语音识别用户指南（总览/敏感词/时间戳/回调） | <https://help.aliyun.com/zh/model-studio/non-realtime-speech-recognition-user-guide> |
| Qwen-Audio-ASR-Filetrans HTTP API | <https://help.aliyun.com/zh/model-studio/qwen-audio-asr-filetrans-http-api> |
| Fun-ASR HTTP API | <https://help.aliyun.com/zh/model-studio/fun-asr-recorded-speech-recognition-http-api> |
| Qwen-ASR（含 `qwen3-asr-flash-filetrans`）API | <https://help.aliyun.com/zh/model-studio/qwen-asr-api-reference> |
| Paraformer HTTP API | <https://help.aliyun.com/zh/model-studio/paraformer-recorded-speech-recognition-restful-api> |
| 异步任务管理（查询/批量查询/取消） | <https://help.aliyun.com/zh/model-studio/manage-asynchronous-tasks> |
| 获取临时文件上传凭证 | <https://help.aliyun.com/zh/model-studio/get-temporary-file-url> |
| 模型介绍：qwen-audio-3.1-asr-flash-filetrans | <https://help.aliyun.com/zh/model-studio/qwen-audio-3-1-asr-flash-filetrans> |
| 模型介绍：qwen-audio-3.0-asr-flash-filetrans | <https://help.aliyun.com/zh/model-studio/qwen-audio-3-0-asr-flash-filetrans> |
| 模型介绍：qwen3-asr-flash-filetrans | <https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-filetrans> |
| 模型介绍：fun-asr | <https://help.aliyun.com/zh/model-studio/fun-asr> |
| 模型介绍：paraformer-v2 | <https://help.aliyun.com/zh/model-studio/paraformer-v2> |
| 模型选型总览 | <https://help.aliyun.com/zh/model-studio/asr-model> |

> 本文档对应的本地文档镜像（`C:\Users\lenovo\AppData\Local\Temp\asr_rework\`）：`non-realtime.md`、`qwen-audio-asr-filetrans-http-api.md`、`manage-async-tasks.md`、`get-temporary-file-url.md`、各模型 `*-model.md`。

---

## 2. 调用链路（手机本地音频）

```
本地音频
  │ ① GET /api/v1/uploads?action=getPolicy&model=<模型ID>   → OSS 临时凭证（300s 内有效）
  │ ② multipart POST <upload_host>                            → HTTP 200，空 body
  ▼
oss://dashscope-instant/<workspace>/<yyyy-mm-dd>/<uuid>/<file>   （48h 有效）
  │ ③ POST /api/v1/services/audio/asr/transcription            → task_id（PENDING）
  │    Header: X-DashScope-Async: enable
  │            X-DashScope-OssResourceResolve: enable
  │ ④ GET /api/v1/tasks/{task_id}  每 1–2s 轮询               → PENDING/RUNNING/SUCCEEDED/FAILED/CANCELED
  │ ⑤ GET <output 里的 transcription_url>（24h 内）             → 识别结果 JSON
  ▼
sentences[]（begin_time/end_time 毫秒）→ LRC / SRT
```

所有请求统一：`Authorization: Bearer <DASHSCOPE_API_KEY>`；JSON 请求 `Content-Type: application/json; charset=utf-8`。

> 旧通用域名 `https://dashscope.aliyuncs.com` 实测可用（Qwen-Audio-3.x / Fun-ASR / Paraformer）。
> 官方推荐迁往业务空间专属域名 `https://{WorkspaceId}.cn-beijing.maas.aliyuncs.com`（新加坡为 `{WorkspaceId}.ap-southeast-1.maas.aliyuncs.com`），本笔记未测试专属域名。

---

## 3. 临时文件上传（getPolicy + OSS）

### 3.1 获取上传凭证

```http
GET https://dashscope.aliyuncs.com/api/v1/uploads?action=getPolicy&model=qwen-audio-3.1-asr-flash-filetrans
Authorization: Bearer sk-***
```

```json
{
  "request_id": "...",
  "data": {
    "policy": "<base64 policy>",
    "signature": "<signature>",
    "upload_dir": "dashscope-instant/92197.../2026-11-02/xxxx-xxxx",
    "upload_host": "https://dashscope-instant.oss-cn-beijing.aliyuncs.com",
    "expire_in_seconds": 300,
    "oss_access_key_id": "<oss_access_key_id>",
    "x_oss_object_acl": "private",
    "x_oss_forbid_overwrite": "true"
  }
}
```

字段说明（`data`）：

| 字段 | 说明 |
|---|---|
| `policy` / `signature` / `oss_access_key_id` | OSS PostObject 表单签名参数 |
| `upload_dir` | 本次上传的 key 前缀（服务端分配，每天不同） |
| `upload_host` | OSS bucket 地址（作为 POST URL） |
| `expire_in_seconds` | 凭证有效时长，实测 **300s**（上传要在 5 分钟内开始/完成） |
| `x_oss_object_acl` / `x_oss_forbid_overwrite` | 原样带回表单 |

### 3.2 multipart 上传

```http
POST <upload_host>
Content-Type: multipart/form-data

OSSAccessKeyId=<oss_access_key_id>
Signature=<signature>
policy=<policy>
x-oss-object-acl=<x_oss_object_acl>
x-oss-forbid-overwrite=<x_oss_forbid_overwrite>
key=<upload_dir>/<唯一文件名>          # 文件名仅 [A-Za-z0-9._-]，需唯一
success_action_status=200
file=@<本地音频>;type=audio/wav
```

实测结果：HTTP **200**，响应 body 为空；随后 `oss://<upload_dir>/<文件名>` 即可提交。

> 注意事项（官方文档 + 实测）：
> - 临时 URL/凭证 **48h 后失效**，且 getPolicy 接口限流 100 QPS，**不要用于生产高并发**；生产建议自己的阿里云 OSS。
> - SDK 方式不支持 `oss://` 临时 URL；**RESTful 方式支持**（必须在提交任务时带 `X-DashScope-OssResourceResolve: enable`）。
> - 文件名建议 `asr_<workId>_<sanitizedKey>_<ts>.<ext>`，只保留 `[A-Za-z0-9._-]`。
> - 实测上传 20.66MB MP3 约 **5.8–6.0s**（约 3.4–3.6 MB/s，取决于网络）。

---

## 4. 提交异步任务

### 4.1 请求

```http
POST https://dashscope.aliyuncs.com/api/v1/services/audio/asr/transcription
Authorization: Bearer sk-***
Content-Type: application/json; charset=utf-8
X-DashScope-Async: enable
X-DashScope-OssResourceResolve: enable

{
  "model": "qwen-audio-3.1-asr-flash-filetrans",
  "input": {
    "file_urls": ["oss://dashscope-instant/WORKSPACE_ID/2026-11-02/uuid/ja.wav"]
  },
  "parameters": {
    "channel_id": [0],
    "language_hints": ["ja"],
    "special_word_filter": { "system_reserved_filter": false }
  }
}
```

> 注意：不同模型的 `input` schema 不同！
> - Qwen-Audio-ASR-Filetrans / Fun-ASR / Paraformer：`input.file_urls`（数组，单次仅 1 个）。
> - **Qwen-ASR（`qwen3-asr-flash-filetrans`）：`input.file_url`（字符串，单数）**，参数用 `parameters.language`（单值，如 `"ja"`），不用 `language_hints`；详见 §8。

### 4.2 参数表（Qwen-Audio-ASR-Filetrans 系）

`parameters` **对象必须存在**（无参数也要传 `{}`，省略可能导致任务失败）。

| 参数 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `channel_id` | int[] | `[0]` | 多音轨选择；**每个音轨分别计费** |
| `language_hints` | string[] | 自动 | 最多 4 个：`zh`/`en`/`ja`/`ko`/`vi`/`th`/`id`/`ms`/`tl`/`hi`/`ar`/`fr`/`de`/`es`/`pt`/`ru`/`it`/`nl`/`sv`/`da`/`fi`/`no`/`el`/`pl`/`cs`/`hu`/`ro`/`bg`/`hr`/`sk` 等。日语 ASMR 传 `["ja"]` |
| `special_word_filter` | object | 启用官方词表 | 见 §9：`system_reserved_filter`、`filter_with_signed.word_list`、`filter_with_empty.word_list` |
| `vocabulary` | object | – | 即时热词 `{词: 权重}`，权重 1–5 或 50（超级热词 ≤50 个） |
| `vocabulary_id` | string | – | 预编译热词列表 ID（与 `vocabulary` 合并，最多 2000 个） |
| `diarization_enabled` | bool | false | 说话人分离（单声道；≤2h 建议） |
| `speaker_count` | int | 自动 | 2–100，仅辅助 |
| `keep_dialect` | bool | false | **仅 `qwen-audio-3.1-asr-flash-filetrans`**：保留方言表达 |
| `context`（input 级） | array | – | 对话上下文增强（`input.context`）：`user/assistant` 交替，各 ≤5 条、每轮 ≤400 字符；含 `input_audio` 的 user 必须最后 |
| `enable_words` | bool | false | **Qwen3-ASR-Filetrans**：false 句级时间戳；true 字级（部分语种） |
| `enable_itn` | bool | false | **Qwen3-ASR**：中英文数字标准化 |
| `language` | string | – | **Qwen3-ASR**：单语种提示（替代 `language_hints`） |

### 4.3 响应

```json
{
  "request_id": "77ae55ae-be17-97b8-9942-...",
  "output": {
    "task_id": "c2e5d63b-96e1-4607-bb91-...",
    "task_status": "PENDING"
  }
}
```

`task_status=PENDING`，业务侧拿 `task_id` 轮询。

---

## 5. 查询任务

### 5.1 请求

```http
GET https://dashscope.aliyuncs.com/api/v1/tasks/{task_id}
Authorization: Bearer sk-***
```

（带上 `X-DashScope-OssResourceResolve: enable` 无妨；查询接口默认 20 QPS，最高可扩到 100 QPS。）

### 5.2 响应（成功，Qwen-Audio 系）

实测 `qwen-audio-3.1-asr-flash-filetrans` 成功响应（已脱敏，**注意 `output` 与 `output.output` 双份**）：

```json
{
  "request_id": "b78f019b-772d-92e7-a9cb-fced13d91487",
  "output": {
    "task_id": "d54fa1da-8eb7-4415-90e4-ecf44e462eeb",
    "task_status": "SUCCEEDED",
    "submit_time": "2026-11-02 19:27:35.254",
    "scheduled_time": "2026-11-02 19:27:35.315",
    "end_time": "2026-11-02 19:27:44.017",
    "output": {
      "file_url": "http://dashscope-file-mgr.oss-cn-beijing.aliyuncs.com/dashscope-instant/WORKSPACE_ID/.../asmr.mp3?Expires=0&OSSAccessKeyId=PLACEHOLDER&Signature=PLACEHOLDER",
      "results": [
        {
          "file_url": "http://dashscope-file-mgr.oss-cn-beijing.aliyuncs.com/.../asmr.mp3?...",
          "results": [],
          "transcription_url": "https://dashscope-result-bj.oss-cn-beijing.aliyuncs.com/prod/qwen-audio-3.1-asr-flash-filetrans/.../xxx.json?Expires=0&OSSAccessKeyId=PLACEHOLDER&Signature=PLACEHOLDER",
          "subtask_status": "SUCCEEDED"
        }
      ],
      "transcription_url": "https://dashscope-result-bj.oss-cn-beijing.aliyuncs.com/prod/.../xxx.json?...",
      "subtask_status": "SUCCEEDED"
    },
    "file_url": "http://dashscope-file-mgr.oss-cn-beijing.aliyuncs.com/.../asmr.mp3?...",
    "usage": { "duration": 417, "total_tokens": 6226, "output_tokens": 846, "input_tokens": 5380 },
    "request_id": "8ed05212-213f-403e-b723-8081a3aab61a",
    "results": [
      {
        "file_url": "http://dashscope-file-mgr.oss-cn-beijing.aliyuncs.com/.../asmr.mp3?...",
        "results": [],
        "transcription_url": "https://dashscope-result-bj.oss-cn-beijing.aliyuncs.com/prod/.../xxx.json?...",
        "subtask_status": "SUCCEEDED"
      }
    ],
    "transcription_url": "https://dashscope-result-bj.oss-cn-beijing.aliyuncs.com/prod/.../xxx.json?...",
    "subtask_status": "SUCCEEDED"
  },
  "usage": { "duration": 417, "total_tokens": 6226, "output_tokens": 846, "input_tokens": 5380 }
}
```

### 5.3 两种（实际是多种）嵌套 —— 解析必须兼容

| 模型/来源 | 取 `transcription_url` 的路径（按优先级尝试） |
|---|---|
| Qwen-Audio-3.1 / 3.0、asmr.one 真实任务 | ① `output.results[0].transcription_url` ② `output.output.results[0].transcription_url` ③ `output.transcription_url` |
| Fun-ASR / Paraformer-v2 | ① `output.results[0].transcription_url` ② `output.results[0].output.results[0].transcription_url` ③ `output.transcription_url` |
| 失败（单文件、URL 不可下载等） | `output.code` + `output.message`（实测顶层）；部分子任务失败会在 `output.results[0].code/message`，并配合 `subtask_status=FAILED` / `task_metrics.FAILED` |

> 实测 Fun-ASR / Paraformer 的 `output.results[0]` **本身又是一个完整 output 对象**（内部还带 `output.results[0].transcription_url`、`request_id`、`usage`）。建议封装递归查找函数：在 `output`/`results`/`output.output` 各层里找第一个 `transcription_url`，同时检查 `task_status` 与 `code/message`。

### 5.4 状态与时间字段

| 字段 | 说明 |
|---|---|
| `output.task_status` | `PENDING`（排队）/ `RUNNING`（处理中）/ `SUCCEEDED` / `FAILED` / `CANCELED`（终态） |
| `output.submit_time` | 提交时间 `"YYYY-MM-DD HH:mm:ss.SSS"`（无时区） |
| `output.scheduled_time` | 调度开始时间；与 `submit_time` 间隔实测 **35–60ms** |
| `output.end_time` | 任务结束时间；**是任务完成时间，不是音频内时间戳**，勿与 `begin_time/end_time` 混用 |
| `output.usage` / 顶层 `usage` | 两处重复；Qwen-Audio 系带 token，其余多为 `{duration}` |
| `output.task_metrics` | `{TOTAL, SUCCEEDED, FAILED}`（Fun/ASMR 等） |
| `output.request_id`（results 内） | 子任务请求 ID |

### 5.5 失败响应

实测（把不可访问的 URL 交给 Qwen-Audio-3.1）：

```json
{
  "request_id": "d30d06fc-69c1-9005-a55c-e07cfa00b9c2",
  "output": {
    "task_id": "3946ee0c-6110-4e07-b1a9-dabfa2c64573",
    "task_status": "FAILED",
    "submit_time": "2026-11-02 19:29:29.890",
    "scheduled_time": "2026-11-02 19:29:29.925",
    "end_time": "2026-11-02 19:29:30.946",
    "code": "FILE_DOWNLOAD_FAILED",
    "message": "FILE_DOWNLOAD_FAILED"
  }
}
```

Qwen3-ASR Filetrans 的失败（本环境）：

```json
{
  "output": {
    "task_status": "FAILED",
    "code": "InvalidParameter.MalformedURL",
    "message": "A valid file URL is required."
  }
}
```

> 失败文案需要映射给 UI（例如 `FILE_DOWNLOAD_FAILED` → “音频下载失败，请重试/检查 URL”）；重试策略：网络/5xx 可退避重试；`FILE_DOWNLOAD_FAILED` 可重试一次；`InvalidParameter.*` 属参数/模型问题，不要盲目重试。

---

## 6. 识别结果 JSON（`transcription_url` 下载内容）

实测 Qwen-Audio-3.1 结果结构：

```json
{
  "file_url": "http://dashscope-file-mgr.oss-cn-beijing.aliyuncs.com/dashscope-instant/WORKSPACE_ID/.../ja.wav?Expires=0&OSSAccessKeyId=PLACEHOLDER&Signature=PLACEHOLDER",
  "properties": {
    "audio_format": "pcm_s16le",
    "channels": [0],
    "original_sampling_rate": 16000,
    "original_duration_in_milliseconds": 10640
  },
  "transcripts": [
    {
      "channel_id": 0,
      "content_duration_in_milliseconds": 8120,
      "text": "こんにちは。今日はとてもいい天気ですね。...",
      "sentences": [
        {
          "begin_time": 80,
          "end_time": 600,
          "text": "こんにちは。",
          "sentence_id": 1,
          "words": [
            { "begin_time": 80, "end_time": 600, "text": "こんにちは", "punctuation": "。", "confidence": 1.0 }
          ]
        }
      ]
    }
  ],
  "usage": { "input_tokens": 133, "output_tokens": 28, "total_Tokens": 161 }
}
```

| 字段 | 说明 |
|---|---|
| `properties.original_duration_in_milliseconds` | 音频总时长（毫秒） |
| `properties.channels` | 声道列表（ASMR 实测 `[0,1]`） |
| `properties.audio_format` / `original_sampling_rate` | 容器/编码与采样率 |
| `transcripts[]` | 每个 `channel_id` 一项（多声道时多段） |
| `transcripts[].text` | 全文（含标点） |
| `transcripts[].content_duration_in_milliseconds` | 识别内容时长（= 句子时长之和） |
| `sentences[]` | **句级时间戳**：`begin_time`/`end_time` 毫秒、`text`、`sentence_id`（从 1 开始） |
| `sentences[].words[]` | 词/字级时间戳（Qwen-Audio/Fun/Paraformer 默认返回；Qwen3 需 `enable_words=true`） |
| `words[].punctuation` | 词后标点；`words[].confidence`（Fun/Qwen 有，Paraformer 无） |
| `usage` | Qwen-Audio：`input_tokens/output_tokens/total_Tokens`；Fun-ASR/Paraformer 结果 JSON **无** usage 字段（只有查询响应顶层 `usage.duration`） |

> Fun-ASR/Paraformer 的 `sentences[].words[]` 也返回，但 Paraformer 的 `confidence` 字段缺失；解析器不要强依赖。多声道只取 `channel_id == 0`。

---

## 7. 时间戳与字幕换算

- 单位：毫秒整数（如 `80`），与任务级 `end_time`（任务完成时间字符串）**不是一回事**。
- 句子级：`sentences[].begin_time/end_time`；句内字级：`sentences[].words[].begin_time/end_time`。
- 实测日语 TTS（10.64s）→ 5 句：
  - `[80–600] こんにちは。`
  - `[1120–2800] 今日はとてもいい天気ですね。`
  - `[3280–4880] 少しだけ お話ししましょう。`
  - `[5360–7280] 昨日は何をしていましたか？`
  - `[8160–10560] 私は家でゆっくり 本を読んでいました。`
- 实测 ASMR（516.331s）→ 51–52 句（两次运行差 1 句，模型有轻微非确定性；不要断言固定句数）：
  - `[7880–10360] 頭領、夜分に失礼します。`
  - `[61650–74360] ちゅっ、はっ、やっ…ちゅっ、んっ…とっさの区内での反撃、さすがは棟梁…ん?`
  - `[510320–515920] いえ、棟梁がおっしゃられるのでしたら、疑いようなどありません。`
- 字幕换算：
  - LRC：`[mm:ss.xx]` 行，取 `begin_time`；空句/异常句跳过。
  - SRT：`HH:MM:SS,mmm --> HH:MM:SS,mmm`，用 `begin_time/end_time`。
  - 时间轴修正建议：`end_time <= begin_time` 时补 400ms；相邻句重叠时前一句 `end` 收到下一句 `begin`；`end_time` 超过 `original_duration` 时截断。
- **条目顺序**按 `sentence_id`/数组顺序即时间序；`channel_id != 0` 丢弃（单声道 ASMR）。

---

## 8. 模型对比与实测数据

### 8.1 支持能力（官方文档 + 实测）

| 模型 ID | 类型 | 最长音频/大小 | 时间戳 | 敏感词 | 说话人分离 | 计费（北京） |
|---|---|---|---|---|---|---|
| `qwen-audio-3.1-asr-flash-filetrans` | 异步 | 12h / 2GB | 句级（固定开启），句内 words 字级 | 支持 | 支持 | 输入 0.8 元/百万 token + 输出 2.7 元/百万 token |
| `qwen-audio-3.0-asr-flash-filetrans` | 异步 | 12h / 2GB | 句级（固定开启） | 支持 | 支持（官方说明） | token 计费（本轮未核对价格；实测 usage tokens 为 0） |
| `fun-asr` | 异步 | 12h / 2GB | 句级（固定开启） | 支持 | 支持（官方说明） | 0.00022 元/秒（北京），0.00026（新加坡） |
| `paraformer-v2` | 异步 | 12h / 2GB | 句级（固定开启，但**分句弱**） | 支持 | 支持 | 0.00008 元/秒（北京） |
| `qwen3-asr-flash-filetrans` | 异步 | 12h / 2GB | 句级默认，`enable_words=true` 字级 | 文档未列支持 | 不支持 | 0.00022 元/秒（北京），0.00026（新加坡） |

### 8.2 同一音频实测（日语 TTS，10.64s，16k mono WAV）

| 模型 | 提交 | 最终状态 | 提交→终态耗时 | 句数 | 时间戳 | usage（查询响应） | 识别文本质量 |
|---|---|---|---|---|---|---|---|
| `fun-asr` | 200 PENDING | SUCCEEDED | **1.18s** | **5** | 句级 + words（含 confidence） | `{"duration":8}` | 好，标点/分词接近 3.1 |
| `qwen-audio-3.0-asr-flash-filetrans` | 200 PENDING | SUCCEEDED | **1.16s** | **5** | 句级 + words | `{"duration":8,"total_tokens":0,"output_tokens":0,"input_tokens":0}` | 好，标点略粗 |
| `qwen-audio-3.1-asr-flash-filetrans` | 200 PENDING | SUCCEEDED | **1.16s** | **5** | 句级 + words（confidence） | `{"duration":8,"total_tokens":161,"output_tokens":28,"input_tokens":133}` | 最好（标点/空格自然） |
| `paraformer-v2` | 200 PENDING | SUCCEEDED | **1.16s**（首次调用另一段音频实测 71.7s，属冷启动/排队） | **1**（整段一句） | 句级 + words（无 confidence） | `{"duration":11}` | 日语无标点、无分句，不适合字幕 |
| `qwen3-asr-flash-filetrans` | 200 PENDING | **FAILED** | 1.2s | 0 | – | null | `InvalidParameter.MalformedURL: A valid file URL is required.`（见 §8.4） |

> 小文件固定开销约 0.8s；10.64s 音频整体约 9× 实时，长音频才接近 45–58×。

### 8.3 真实日语 ASMR 实测（516.331s / 20.66MB MP3 / 48kHz stereo）

- 上传：**5.8–6.0s**（getPolicy 到 OSS POST 完成）。
- 提交：`qwen-audio-3.1-asr-flash-filetrans` + `language_hints:["ja"]` + `special_word_filter.system_reserved_filter=false`。
- 提交→SUCCEEDED：**8.76s（任务侧 submit_time→end_time）/ 8.94s（客户端轮询实测，250ms 间隔）**；Lead 用 2s 轮询测得 11.4s —— 均约 **45–58× 实时**。
- 句级时间戳：**51 句（本轮）/ 52 句（Lead 同时段运行）**；示例见 §7。
- `transcripts[0].content_duration_in_milliseconds = 417310`，句子时长之和 = 417310，**speech coverage = 80.8%**（Lead 测得 80.6%，同量级）。
- `usage`：`{"duration":417,"total_tokens":6226,"output_tokens":846,"input_tokens":5380}`（Lead 同时段：`duration 416 / total 6228 / out 848 / in 5380`）。
  - **`usage.duration` = `content_duration_in_milliseconds / 1000` 向下取整**，不是音频总长，也不是“计费秒数=音频长度”。按 token 计费的模型请用 tokens；按秒计费的模型用 `duration`。
- 结论：这条真实音轨完全可用于歌词/字幕；句内停顿/拟声词（`ちゅっ`）也能切句，但句边界可能因 VAD 有 ±1 句波动。

### 8.4 Qwen3-ASR-Filetrans 说明（重要）

官方 API 文档（§1 链接）中，Qwen-ASR 的提交格式与 Qwen-Audio 系**不同**：

```json
{
  "model": "qwen3-asr-flash-filetrans",
  "input": { "file_url": "https://... 或 oss://..." },
  "parameters": {
    "language": "ja",
    "enable_itn": false,
    "enable_words": true,
    "channel_id": [0]
  }
}
```

且文档 curl/SDK 示例使用**业务空间专属域名** `https://{WorkspaceId}.cn-beijing.maas.aliyuncs.com`。
本环境使用旧通用域名 `dashscope.aliyuncs.com` 实测：提交返回 200/PENDING，但任务立即 FAILED：

```
code:    InvalidParameter.MalformedURL
message: A valid file URL is required.
```

分别尝试 `oss://`、TTS 的 HTTPS 签名 URL、官方示例 HTTPS URL；`input.file_url` / `input.file_urls`；带/不带 `X-DashScope-OssResourceResolve` —— 均失败。
**结论**：该模型在本环境的旧域名下不可用；若要在 App 中启用，需先用真实 WorkspaceId 的专属域名验证（未完成）。**默认模型选择不要依赖它**；需要字级时间戳时可先用 Qwen-Audio-3.1 的 `words[]`（已实测返回字级 words）。

### 8.5 模型选择建议（面向日语 ASMR 歌词）

1. **首选 `qwen-audio-3.1-asr-flash-filetrans`**：日语识别与标点最好；句级时间戳稳定；可选 `words[]` 字级；支持热词/上下文/说话人分离；缺点是 token 计费，长音频成本略高。
2. **性价比备选 `fun-asr`**：本样本 5 句、标点/分词接近 3.1；按秒计费（约 0.00022 元/s，约 **0.013 元/分钟**），极便宜；文档支持 30 语种（含日语），并支持说话人分离（官方说明）。
3. **`qwen-audio-3.0-asr-flash-filetrans`**：与 3.1 接近，可作为兼容/降级备选；实测 usage token 全 0（可能计费口径不同），需以控制台账单为准。
4. **`paraformer-v2` 不推荐用于日语字幕**：实测整段 1 句、无标点，句级时间戳形同虚设；仅适合“只要一段文本”或极低成本场景（0.00008 元/s）。
5. **`qwen3-asr-flash-filetrans`**：本环境不可用（需专属域名验证）；若启用需注意不同 schema（`file_url` 单数、`language` 单值、`enable_words`）。

---

## 9. 敏感词过滤（实测）

### 9.1 官方行为

- 不传 `special_word_filter`：默认启用**官方内置词表**，命中词替换为**等长 `*`**。
- `special_word_filter.system_reserved_filter`：默认 `true`；设为 `false` 关闭官方词表。
- 自定义：
  - `filter_with_signed.word_list: ["测试"]`：替换为等长 `*`（「测试」→「**」）。
  - `filter_with_empty.word_list: ["开始"]`：从结果中完全移除。
  - 两者可与 `system_reserved_filter` 叠加（实测同时传 true/false 均生效）。

### 9.2 官方词表语言结论

把官方词表（`sensitive_words.txt`，284 行）下载后统计：

| 检查项 | 结果 |
|---|---|
| 总行数 | 284 |
| 纯中文词 | 261 |
| 纯 ASCII（英文/缩写） | 13 |
| 中英混合（如 `SM后庭器具`、`sm女王`） | 10 |
| 含日语平假名/片假名 | **0** |

**结论：官方词表只覆盖中文 + 英文（含少量中英混合），没有日语词条。** 因此日语 ASMR 开启/关闭官方词表，识别结果基本无差异。

### 9.3 对日语音频：默认 vs 关闭

同一 10.64s 日语音频、同模型（3.1）、同参数（仅 `special_word_filter` 不同）：

- 默认（不传 `special_word_filter`）与 `{"system_reserved_filter": false}`：
  - 均 SUCCEEDED、5 句；
  - `transcripts[0].text` **逐字符完全一致**（长度 66，内容相同）；
  - 句时间戳完全一致。
- 结论：**日语场景可安全关闭官方词表（保留原文歌词）**。

### 9.4 中文自定义词表：`测试` → `**`

用中文 TTS 生成 8.24s 音频（含「测试」3 次），Qwen-Audio-3.1、`language_hints:["zh"]`：

| 配置 | 结果 `text` |
|---|---|
| 不传 filter（对照） | `你好，这是一段测试音频。我们现在测试一下敏感词过滤，看看“测试”这个词会不会被替换。` |
| `system_reserved_filter:false` + `filter_with_signed.word_list:["测试"]` | `你好，这是一段**音频。我们现在**一下敏感词过滤，看看“**”这个词会不会被替换。` |
| 仅 `filter_with_signed.word_list:["测试"]`（系统词表默认开启） | 同上（** 替换，说明叠加生效） |

- 句级时间戳与句子边界不变，只改文本。
- **能否禁用官方词表：可以。** `special_word_filter.system_reserved_filter=false` 已被服务端接受且任务成功；自定义 `filter_with_signed` / `filter_with_empty` 仍然生效。设置页建议默认关闭（日语场景保留原文），需要中文合规时再打开。

---

## 10. 取消任务（实测）

### 10.1 接口

```http
POST /api/v1/tasks/{task_id}/cancel
Authorization: Bearer sk-***
```

成功示例（官方文档）：`{"request_id":"45ac7f13-...-e03c35068d83"}`（无 task_status）。

### 10.2 实测结果

| 场景 | HTTP | 响应 |
|---|---|---|
| 提交后**立即**取消（不等待） | 400 | `{"code":"UnsupportedOperation","message":"Failed to cancel the task, please confirm if the task is in PENDING status."}` |
| 任务已 RUNNING（首次查询即 RUNNING） | 400 | 同上 |
| 任务已 SUCCEEDED | 400 | 同上 |
| 同一任务取消第二次 | 400 | 同上 |
| 不存在的 task_id | 400 | `{"code":"InvalidParameter","message":"Task is not exist."}` |

### 10.3 为什么没拿到 PENDING？

- 提交响应 `task_status=PENDING`，但 `submit_time` → `scheduled_time` 实测仅 **35–60ms**；
- 提交后立刻（无 sleep）查询/取消，任务已是 RUNNING；
- 连续 40 次 150ms 轮询，首个可观测状态均为 RUNNING；批量提交 6 个任务后立刻查询也全是 RUNNING。
- **结论：本环境 PENDING 窗口极小，客户端几乎不可能成功取消 PENDING。** 取消 API 只能作 best-effort：点“取消”后本地停止轮询/清理任务记录即可；不要依赖服务端返回 CANCELED。
- `PENDING` 会话在文档中的响应结构 = 提交响应去掉 `submit_time/scheduled_time/end_time`（`output.task_id`, `output.task_status`）。

---

## 11. 轮询与进度估算建议（UI 进度条）

### 11.1 轮询

- 间隔：**1–2s**（文档建议 2s；本客户端可用 1s 提升 UI 反馈；查询接口 20 QPS，勿更密）。
- 终止条件：`SUCCEEDED` / `FAILED` / `CANCELED`；否则继续，最长 30 分钟（12h 音频场景可放宽到 60 分钟）。
- 后台任务：持久化 `task_id/模型/文件/创建时间`；App 重启后继续 `GET /api/v1/tasks/{task_id}`（查询接口按 task_id 可查，文档称批量查询支持 24h 内提交的任务；单查未明确限制，但结果文件 24h 后失效，需尽早拉取）。
- 失败重试：网络错误/5xx 指数退避（2s/4s/8s，最多 3 次）；`FILE_DOWNLOAD_FAILED` 重试一次；`InvalidParameter.*` 不重试。
- 成功后：**立即下载** `transcription_url`（24h），落盘 JSON 后再解析。

### 11.2 进度模型（结合实测）

实测阶段耗时（516s/20.66MB ASMR）：

| 阶段 | 实测 | 估算 |
|---|---|---|
| 上传（getPolicy + OSS POST） | 5.8–6.0s（20.66MB） | `t_upload ≈ 文件MB / 3.5` 秒（可按已上传字节实时算 0–100%） |
| 提交 | 0.1–0.2s | 5% 阶段 |
| 识别（submit→SUCCEEDED） | 8.8–11.4s | `t_asr ≈ 1.0 + 音频秒数 / 60`（约 60× 实时），再乘模型系数：fun ≈1.0、3.1 ≈1.0、paraformer ≈1.0（冷启动可能 60s+） |
| 下载结果 | <0.2s（小型 JSON） | 95–100% |

UI 建议（契约要求进度单调、封顶 0.92 直到终态）：

1. 上传：0.00 → 0.30（按已上传字节/总字节）；
2. 提交成功：0.30 → 0.35；
3. 识别轮询：0.35 → 0.92，按 `elapsed / t_asr` 平滑逼近（不要倒退）；
4. 拿到 SUCCEEDED：0.92 → 0.97（下载结果）；
5. 解析完成：1.00。
6. 失败：停在当前值并显示错误；取消：直接结束。

> 注意：小音频（10s）识别总耗时约 1.16s，固定开销占主导；进度条会很快走完，属正常。

---

## 12. 已知限制 / 坑清单

1. **`parameters` 必传**（可为 `{}`）；省略可能导致任务失败。
2. **`oss://` 临时 URL 48h 有效**；上传凭证 300s/100QPS 限流；不要用于生产高并发（官方建议自家 OSS）。
3. **提交时必须带 `X-DashScope-OssResourceResolve: enable`**（REST + oss://）；否则服务端无法解析 oss:// 资源。
4. **`transcription_url` 24h 失效**；拿到立即下载；重查任务可拿新 URL（若任务仍在保留期）。
5. **任务级 `end_time` 不是音频内时间戳**；音频内时间戳是 `begin_time/end_time` 毫秒。
6. **`usage.duration` ≠ 音频时长**：等于 `content_duration_in_milliseconds/1000` 向下取整（ASMR 417 vs 516.331），不要用它算字幕总时长。
7. **两种 `output` 嵌套**（`output.results` / `output.output.results`），按 §5.3 兼容解析；Qwen3-ASR 的字段/域名/参数又不同（§8.4）。
8. **`filename` 必须唯一**，且 `key` 会被 OSS 拒绝重复；文件名只允许 `[A-Za-z0-9._-]`（中文/空格需清洗，扩展名保留）。
9. **模型差异**：Paraformer 对日语分句/标点差（实测整段 1 句）；Qwen3-ASR 需专属域名验证。
10. **冷启动**：Paraformer 首次提交实测 71.7s（之后 1.16s）；UI 的 ETA 应留余量，勿显示精确秒数。
11. **敏感词**：官方词表仅中英文；日语开启与否结果一致；默认开启时中文命中词会变 `*`，设置页应提供开关（`system_reserved_filter=false`）。
12. **取消基本不可用**（PENDING 窗口 <60ms）；只做 best-effort，真正取消=本地停止轮询。
13. **旧域名可用但不是推荐路径**：Qwen-Audio/Fun/Paraformer 在 `dashscope.aliyuncs.com` 实测成功；官方建议迁专属域名；Qwen3 在旧域名不可用。
14. **音频规格**：官方限制随模型不同，文件 ≥ 一定大小/格式需确认（12h/2GB 为异步模型上限；Qwen-Audio-ASR 实时模型仅 5 分钟/2GB）；实测 WAV 16k mono、MP3 48k stereo 均可。
15. **免费/计费**：token 计费模型（3.1/3.0）与按秒计费模型（fun/paraformer/qwen3）不同，估算成本时用 `usage` 字段而非音频长度。

---

## 13. 请求/响应完整示例（脱敏）

### 13.1 提交（Qwen-Audio-3.1）

```json
{
  "model": "qwen-audio-3.1-asr-flash-filetrans",
  "input": {
    "file_urls": ["oss://dashscope-instant/WORKSPACE_ID/2026-11-02/uuid/asmr.mp3"]
  },
  "parameters": {
    "channel_id": [0],
    "language_hints": ["ja"],
    "special_word_filter": { "system_reserved_filter": false }
  }
}
```

### 13.2 查询（成功，节选）

见 §5.2；完整脱敏结构见 `test/fixtures/asr/query_succeeded.json`。

### 13.3 识别结果（日语，节选）

见 §6；完整结构见 `test/fixtures/asr/transcription_ja.json`（5 句、含 words）与 `test/fixtures/asr/transcription_zh.json`（中文 2 句、含 words）。

---

## 14. `test/fixtures/asr/` 说明

| 文件 | 内容 | 来源/用途 |
|---|---|---|
| `query_submitted.json` | 提交后立即查询到的 **RUNNING** 查询响应（PENDING 转瞬即逝，无法稳定捕获，见 §10.3） | 真实任务 `ca670f42-...`；用于解析非终态响应 |
| `query_succeeded.json` | 真实 ASMR 516s 任务的 SUCCEEDED 查询响应，**同时含 `output.results` 与 `output.output.results` 双嵌套**、`usage`、`submit_time/scheduled_time/end_time` | 真实任务；用于嵌套解析/时间字段/usage 测试 |
| `query_failed.json` | `task_status=FAILED`，顶层 `code=FILE_DOWNLOAD_FAILED`、`message=FILE_DOWNLOAD_FAILED` | 真实任务（不可访问音频 URL）；用于失败映射 |
| `transcription_ja.json` | 日语 TTS 识别结果：`properties`、`transcripts[0].text`、5 个 `sentences`（含 `begin_time/end_time/words`）、`usage` | Qwen-Audio-3.1 实测；用于句级时间戳/LRC/SRT 解析 |
| `transcription_zh.json` | 中文 TTS 识别结果：2 个 `sentences`，含「测试」原文（未过滤） | Qwen-Audio-3.1 实测；用于中文解析与敏感词对照 |

脱敏规则：所有带 `Expires/OSSAccessKeyId/Signature` 的 URL 已替换为 `?Expires=0&OSSAccessKeyId=PLACEHOLDER&Signature=PLACEHOLDER`；工作空间 ID 替换为 `WORKSPACE_ID`；真实签名/密钥不在仓库中。fixtures 保留真实字段名与结构，可直接 `jsonDecode` 用于单元测试。

---

## 15. 备注

- 本笔记所有实测使用北京地域 API Key；新加坡地域模型名/价格基本一致（价格略高 0.00026 元/秒），域名需换 `ap-southeast-1`。
- 官方文档建议：长音频/生产环境用 OSS 稳定存储 + 异步任务；高频轮询用**事件回调**替代轮询（本客户端规模用 1–2s 轮询足够）。
- 相关实现（`kikoe` 仓库）：`lib/services/asr/asr_filetrans_service.dart`、`dashscope_filetrans_client.dart`、`asr_job.dart`、`asr_task_store.dart`（由 offline-asr 并行实现，本文档只提供 API 事实与 fixtures）。
- 文档与 fixtures 生成脚本位于临时目录（不入库）：`C:\Users\lenovo\AppData\Local\Temp\asr_rework\probe*.ps1`、`make_fixtures.py`。

---

## 16. 客户端当前实现策略（2026-11-24 核对）

> 以下为 Kikoe 当前产品行为，不是 DashScope API 本身；改动时同步
> [AGENTS.md](../AGENTS.md)、[ARCHITECTURE](ARCHITECTURE.md) 与 [QA](QA.md)。

### 16.1 上传来源优先级

`AsrUploadSourceResolver` 按顺序选择：

1. **同作品、同归一化主文件名的 MP3**：同一文件树优先，其次同组目录；即使原曲目
   有公开直链，同主文件名 MP3 仍然优先；
2. **原曲目公开跨域 CDN 直链**：绝对 http(s)、非私网、host 不等于 API origin；
   直接写入 `input.file_urls`，跳过下载/压缩/OSS 上传；
3. **下载 → WAV→MP3（可选）→ OSS 上传**：同源/私网/相对地址走此路径。

直链提交被立即拒绝（如参数/URL 校验失败）时本次任务自动回退上传；**提交成功后**
CDN 对阿里云不可达导致的失败不自动二次上传，UI 提示重试。

### 16.2 长句/字幕行处理

- 只用句末强标点、静音间隔、长度拆分；逗号/顿号不断行；
- 行末 `。，、`（含 ASCII `. ,`）去掉；
- 默认单行最大 **48 个单位**，过短行合并；旧字幕不会自动重排。

### 16.3 字幕翻译

`TranslationController.translateLyricLines` 走 `WholeSegmentTranslationApi`：

- LLM / Bing 整段一次请求；
- Index 方向可判定时 `Index-Nailong-2B` + 整段 JSON 数组提示词；
- 失败依次回退通用整段 → 逐行；译文按原 cue 下标回填，时间轴不变。

### 16.4 任务/文件

- 轮询 6h 总超时、指数退避、连续错误上限；取消按 job 模型判断；
- 保存 LRC / SRT / `.asr.meta.json` / raw gzip；同主文件名共享；
- 字幕管理支持导入/导出/编辑/重拆分/生效音频范围；导出含 JSON 原始数据。
