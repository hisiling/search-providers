# Tavily `/search` 的隐藏免费 addons

**什么时候读：** 想省 credits，用 `/search` 替代"search + 多次 /extract"组合；或者 `chunks_per_source` 报错了想知道上限。

## 核心事实

**Tavily `/search` 的 credits 严格只取决于 `search_depth`：**

| depth | credits |
|---|---|
| ultra-fast | 1 |
| fast | 1 |
| basic | 1 |
| advanced | 2 |

**其他所有参数都是免费 addon**。搬运一张参数对 credits 和 content 影响的表：

| 参数 | credits 变化 | content 变化 |
|---|---|---|
| `max_results` 1 → 20 | 无 | 1000 → 24000 chars 线性增 |
| `chunks_per_source` 1 → 5（fast/advanced）| 无 | ~2000 → ~8000 chars |
| `chunks_per_source` > 5 | **400 错误** | N/A |
| `include_raw_content=True` | 无 | 每条附整页正文（可达 ~80K chars）|
| `include_images=True` | 无 | 额外 5 个图 URL |
| `include_answer=True` 或 `'advanced'` | 无 | 额外 answer 30-800 chars (**⚠️ LLM 合成 prose，非检索事实，默认关**) |
| `include_favicon=True` | 无 | 每条加 favicon URL |

## 实战：单次调用榨干

```python
{
    "query": "...",
    "search_depth": "basic",            # 1 cr
    "max_results": 20,                  # 免费拿 20 条结果
    "include_raw_content": True,        # 免费附 20 条整页正文（~80K chars/条）
    "include_images": True,             # 免费 5 张图 URL
    "include_usage": True,              # 返回实际 credits
    # include_answer 默认关，原因见下方 "include_answer 注意事项" 章节
}
# 仍然只收 1 credit
```

**策略意义：** 对很多"search + 然后对结果 /extract"的场景，这一条 search 就够用了——等于免费做了 20 次 /extract。适合"拿到一批候选 URL 并看它们的内容"这种需求。

## `chunks_per_source` 的上限

1 到 5 合法，6+ 返 400 错误：
```
"chunks_per_source must be an integer between 1 and 5"
```

`chunks_per_source` 只在 `fast` 和 `advanced` 两档有效，`basic` 和 `ultra-fast` 会被忽略。

## include_answer 的注意事项（2026-04-24 决定默认关）

**核心结论：虽然免费，但不划算 — 默认 `False`，即便用户没读过这条 skill 也要这么做。**

### 为什么

Tavily 的 `answer` 字段不是检索事实，是 **Tavily 内部一个合成 LLM**（推测 Haiku / gpt-4o-mini 档廉价模型）基于检索到的 top-N snippets 现场写的 prose。这意味着它继承了所有 RAG hallucination 模式：
- **源混淆：** snippets 里多个时代/版本的数字混在一起，合成 LLM 取"中间值"
- **数字误读：** "上升了 10.9 个百分点" 被读成 "分数 = 10.9%"
- **置信补全：** snippets 里没硬数字时 LLM 会**根据 world knowledge 补全一个貌似合理的**，不会说"NOT FOUND"

### A/B 实验证据（2026-04-24）

同一 query "Claude Opus 4.7 MRCR 1M benchmark score specific percentage"（已知正确答案：该数字未公开；Opus 4.6 MRCR v2 @ 256K = 91.9%，Opus 4.7 = 59.2%）跑 5 个指令变体：

| 变体 | answer 内容 | 置信度 |
|---|---|---|
| v0 无指令 | "roughly **36.5%** on MRCR 1M" | 无标记，编的 |
| v1 要求 [UNCERTAIN] 标记 | "**No publicly released figure**... Opus 4.6 ~76% MRCR v2" | 无硬标记但文字里明言 |
| v2 要求 CONFIDENCE 评分 | "roughly **71%**. CONFIDENCE: **3/10**" | 仍编，但低分自爆 |
| v3 NOT FOUND + CONFIDENCE | "**NOT FOUND. CONFIDENCE: 2/10**" | 最诚实 |
| v4 禁编 + 描述性 | "No MRCR 1M. Other: SWE 87.6%, MCP 77.3%. CONFIDENCE: 7/10" | 最优 |

**关键观察：**
- 无指令下 100% 编数字（36.5% 完全是随机合成，换次跑可能变成 71%）
- 指令能让 hallucination 可识别（置信度 2-3/10）
- **但调用方自己就有 LLM**：既然要带指令来让 answer 变诚实，不如直接读 `results[]` 自己综合，一劳永逸

### 决策规则

| 场景 | 开 include_answer 吗 |
|---|---|
| 精确事实（数字/日期/价格/版本号）| ❌ 关。读 results[] + 官方 API 交叉验证 |
| 时效性事件（最近 N 天）| ❌ 关。answer 往往混进过时 snippets |
| 稳定事实（定义、原理、历史）| ❌ 关。调用方自己的 LLM 就能答，根本不需要搜索 |
| **长尾话题速览 / 筛选深挖候选**（"大家在说什么"）| ✅ **显式 opt-in scan-mode**（见主 skill `tavily_longtail_browse()` helper + SCAN_MODE_INSTRUCTIONS wrapper）+ 读 CONFIDENCE 分层使用 |
| 综述性概览（"XX 有哪些应用"）| ✅ 同上，走 scan-mode wrapper |
| 不关心正确性的探索式搜索 | ✅ 同上 |

**实际场景 90%+ 仍应该默认关**（精确事实 + 时效性 + 稳定事实三类合计绝大多数），长尾速览是明确的少数派 opt-in。

### scan-mode 分层使用

调完 scan-mode 拿到 answer 后按 CONFIDENCE 分流：
- **CONFIDENCE ≥ 7**：可直接作为速览 prose 引用（仍不作数字提取用）
- **CONFIDENCE 4-6**：当"哪些源值得深挖"的索引，不引用 answer 内容本身
- **CONFIDENCE ≤ 3**：视作 NOT FOUND，改读 results[] + raw_content 自己综合

**铁律（任何 CONFIDENCE 分都适用）：** answer **永远不能**作为下游决策依据。CONFIDENCE 自评不是 oracle——实测 v2 变体能编 71% 同时自标 3/10，也能编 71% 同时自标 10/10。速览归速览，引用归引用。

### scan-mode 为什么成立

前面讲 answer 在精确事实上不可信。但**长尾速览**场景的约束完全不同：
- 准确度要求低——本就是"大致扫一眼"，不会作为关键决策依据
- 调用方自知这是速览不是提取，心理预期对齐
- SCAN_MODE_INSTRUCTIONS 强制"定性描述不合成数字 / 列冲突 / 拒编"——把合成 LLM 约束在它**能做好**的事上（定性概貌）、避开它**做不好**的事（具体数字）

A/B 实验 v4 aggressive 已经印证：当指令明确 "describe qualitatively, don't synthesize, list conflicts" 时，answer 能给出 "No MRCR 1M number. Other: SWE 87.6%, MCP 77.3%. CONFIDENCE: 7/10" 这种形态——拒编 + 给周边真数据 + 诚实自评。这就是速览场景要的。

### 其他 include_answer 事实（保留作 reference）

- `basic`/`fast` depth 下开 `include_answer` 不加 credits
- `advanced` 依然只收 2 cr（advanced 本身的成本），不额外加
- 传 `True` 或 `'advanced'`（字符串）都合法，`'advanced'` 返回的 answer 更长
- **中文 query 下 answer 会返英文**（即使 results 都是中文）——次要问题，主要问题是 hallucination
- **别和 /research 混：** `include_answer` 是 `/search` 的参数。不是 `/research` 的 input 约束

### 同构架构的同类问题

这不是 Tavily 独有：**Linkup `sourcedAnswer`、Perplexity、Google AI Overview、ChatGPT search** 都是"检索 + 廉价合成 LLM"架构，同样的 hallucination 倾向。

**Linkup 已实测（2026-04-24 A/B 验证）：表现比 Tavily 更差**——编造数字时自标 CONFIDENCE: 10/10、主动论证"为什么不加 [UNCERTAIN] 标记"、伪造 citation（详见 `linkup-sourcedanswer-hallucination.md`）。Linkup 使用方式已改为 `outputType: "searchResults"`（只要 results 不要 answer）。

Perplexity / AI Overview / ChatGPT search 没做系统 A/B 但同构架构 → **同样不信它们的具体数字/日期/引用**。

## 什么时候**不**用这招

- 如果你只要一个确定 URL 的完整内容 → 用 `/extract`（比 search 精准，不会多拿不相关的结果）
- 如果要爬整个子目录 → 用 `/crawl`
- 如果需要异步长查询 → 用 `/research`

## auto_parameters 的隐患（别开）

主 skill 讲过：`auto_parameters=True` 会把 90% 的非事实类 query 升到 advanced（2 cr）。

Echo 字段名是 **`search_depth`**（不是 `depth`）：
```python
resp.get("auto_parameters", {}).get("search_depth")   # "basic" 或 "advanced"
# resp["auto_parameters"]["depth"] 会返 None
```

`auto_parameters` 对 `max_results` 和 `chunks_per_source` 的影响未测，保守做法是不开它，显式指定 `search_depth`。

## 相关

- `tavily-extract-depth.md` — 什么时候还是需要单独调 /extract 而不是堆 include_raw_content
