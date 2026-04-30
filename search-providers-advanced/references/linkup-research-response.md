# Linkup `/research` 响应结构

**什么时候读：** Linkup `/research` 轮询返回的结果里找不到 `answer` 或 `sources`；按顶层访问拿到 `None`；响应结构和想象不一样。

## 当前响应结构

### 提交响应

```json
{"id": "uuid"}
```

只有一个字段 `id`。不是 `research_id`，不是 `{id, status}`。

### 轮询响应（完整结构）

```json
{
    "id": "uuid",
    "status": "processing" | "completed" | "failed",
    "createdAt": "ISO 时间戳",
    "updatedAt": "ISO 时间戳",
    "error": null | {...},
    "input": {
        "q": "...",
        "depth": "research",
        "outputType": "sourcedAnswer",
        "includeSources": false,
        "includeInlineCitations": true,
        "includeImages": false,
        "toDate": "auto-filled 提交时间"
    },
    "output": {
        "type": "sourcedAnswer",
        "answer": "...",
        "sources": [
            {"favicon": "...", "name": "...", "snippet": "..."}
        ]
    }
}
```

## 访问模式

```python
data = r.json()

# 关键数据在 output 嵌套字段里
answer = data["output"]["answer"]
sources = data["output"]["sources"]

# ⚠️ 千万别写成
# answer = data["answer"]     # None，没这个顶层字段
# sources = data["sources"]   # None
```

## 几个容易栽的细节

### `status` 值不是 pending/in_progress

```python
while status != "completed":
    time.sleep(10)
    r = requests.get(...)
    status = r.json()["status"]
    if status == "failed":
        handle_error()
        break
    if status == "processing":
        continue
    # 不要 check "pending" 或 "in_progress"——它们不会出现
```

### `input` echo 会被服务端改写

- 提交时传 `depth: "deep"`，服务端 echo 回 `"research"`
- 提交时传 `includeSources: true`，服务端 echo 里可能显示 `false`
- 不传 `toDate` 时，服务端自动填当前时间

这些 echo 字段是"服务端处理后的"，不是你传了什么就 echo 什么。如果要还原提交参数，用客户端自己的记录。

### `sources[]` 元素字段

```
{favicon, name, snippet}
```

**只 3 个字段，没有 `url`**（这点挺反直觉的）。如果需要 URL，没办法从 /research 响应里拿，得用 `/search` 替代。

对比：
- `/research output.sources[]` → `{favicon, name, snippet}`，无 url
- `/search outputType=sourcedAnswer sources[]` → `{name, url, content, favicon, type}`，有 url 和 content（⚠️ answer 字段不可信，见 `linkup-sourcedanswer-hallucination.md`）
- `/search outputType=searchResults results[]` → `{name, url, content, favicon, type}`，有 url 和 content ← **推荐用这个**

**skill 里千万别用同一个 parser 解析两个 endpoint 的 sources**，字段名都不一样（`snippet` vs `content`）。

## outputType 限制

**`outputType: "sourcedAnswer"` 是唯一合法值。** 传 `"structured"` 或 `"searchResults"` 返 400：

```
"outputType must be one of the following values: sourcedAnswer"
```

需要"深度研究 + 结构化输出"→ 走 Tavily `/research` + `output_schema`。Linkup `/research` 做不到。

## 防御性访问

响应结构以前变过一次（早期版本 answer/sources 直接在顶层）。为了未来可能再变：

```python
def extract_research_output(data):
    # 当前版本
    if isinstance(data.get("output"), dict):
        return data["output"].get("answer"), data["output"].get("sources", [])
    # 兜底（旧版或将来变回顶层）
    if data.get("answer") is not None:
        return data["answer"], data.get("sources", [])
    # 都拿不到 → 报告异常结构
    raise ValueError(f"Unknown response structure: keys={list(data.keys())}")
```

## 提交时的推荐参数

```python
{
    "q": "...",
    "depth": "deep",                         # 服务端 echo 回 "research"
    "outputType": "sourcedAnswer",           # 唯一合法值
    "includeSources": True,
    "includeInlineCitations": True,
    "fromDate": "2024-01-01",                # 可选，不严
    "toDate":   "2024-12-31",                # 可选，不严；不传服务端自填提交时间
}
```

## 成本和耗时

- €0.05 / 次（和 Linkup `/search` depth=deep 同价）
- 简单 query ~80s
- **比 Linkup `/search` 贵 10 倍且慢 4-8 倍**——如果不是真需要多轮迭代，优先 `/search outputType=searchResults`

## ⚠️ /research answer 字段也不可信

Linkup `/research` 强制 `outputType: "sourcedAnswer"`，响应 `output.answer` 字段**同样是 RAG LLM 合成 prose，同样高 hallucination 率**（见 `linkup-sourcedanswer-hallucination.md`）。规则：
- **只读 `output.sources[]`**（注意 /research 的 source 只有 `{favicon, name, snippet}`，没 url——如果需要 url 用 `/search` 替代）
- **不读 `output.answer`**
- 这是 /research 的一个结构性缺陷：它本来就是给你"一段合成 answer"作为卖点的，但实测 answer 和 Linkup /search sourcedAnswer 表现一致（编造数字 + 自标高置信度）

## 相关

- `linkup-time-filtering.md` — fromDate/toDate 都不严的问题
