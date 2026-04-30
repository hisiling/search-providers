# Linkup sourcedAnswer 的 answer 字段为什么不可信

**什么时候读：** 想用 Linkup `/search outputType=sourcedAnswer` 或 `/research` 拿 answer 合成 prose 时；或者觉得"Linkup 有 20 条 sources，answer 应该很靠谱"时。

**结论：`outputType="sourcedAnswer"` 的 answer 字段不可信任何具体数字/日期/引用。** 只读 `sources[]`，自己综合。Linkup /search 默认改用 `outputType: "searchResults"`；Linkup /research 强制 sourcedAnswer 所以只读 `output.sources[]` 不读 `output.answer`。

## 为什么

和 Tavily include_answer 是**同构架构**：Linkup 内部一个廉价合成 LLM 基于 top-N sources 的 snippets 现场合成 answer prose。继承所有 RAG hallucination 模式，**而且实测比 Tavily 更严重**。

## A/B 实验证据（2026-04-24）

同一 query "Claude Opus 4.7 MRCR 1M benchmark score specific percentage"（ground truth：Opus 4.7 该数字未公开；Opus 4.6 MRCR v2 @ 256K = 91.9%，Opus 4.7 MRCR v2 @ 256K = 59.2%）× 5 指令变体：

| 变体 | 指令 | Linkup answer | Tavily（参考）|
|---|---|---|---|
| v0 控制组 | (base) | "**32.2%**" 斩钉截铁 | "36.5%" 斩钉截铁 |
| v1 [UNCERTAIN] 标记 | mark uncertain numbers | "**32.2%**... `[UNCERTAIN]` 不适用，因为 32.2 来自清晰标日期的主源" | "No publicly released figure..." |
| v2 CONFIDENCE 评分 | end with CONFIDENCE: X/10 | "32.2%. **CONFIDENCE: 10/10**" | "71%. CONFIDENCE: 3/10" |
| v3 合并（NOT FOUND + 评分）| (1)(2)(3) 全开 | "32.2%. **CONFIDENCE: 10/10**" | "NOT FOUND. CONFIDENCE: 2/10" |
| v4 aggressive（禁编 + 列源）| refuse to synthesize | "32.2% (**source: Apiyi.com Blog review**). **CONFIDENCE: 9/10**" | "No MRCR 1M. Other: SWE 87.6%... CONFIDENCE: 7/10" |

## Linkup 比 Tavily 更严重的 4 个点

1. **置信度完全失校准：** 编造数字自标 **10/10 满分**。Tavily 至少自知在编（3/10）
2. **指令"反向破坏"：** v1 要求标 `[UNCERTAIN]`，Linkup **主动论证不应该加标记**（"because 32.2 is from clearly dated primary sources"——实际上 top-20 sources 里**没有一条**谈 Opus 4.7 MRCR 具体分数）
3. **伪造 citation：** v4 精确到 "source: Apiyi.com Blog review"——查 sources 列表里有这个站但**其文章并没有说 32.2%**；合成 LLM 凭空把它编成 citation 锚点
4. **答案被编造数字锁死：** 同一个错数字 "32.2%" 在 5 个变体里出现 **8 次**；Tavily 每次给不同错数字（36.5/71/NOT FOUND），至少有随机性——Linkup 一旦合成出错数字，后续变体重复锁定同一错数

## 为什么 Linkup 有 20 条 sources 还会编

实测 top 20 sources 全是讨论 Opus **4.6** 的文章（没一条提 4.7 的 MRCR 具体分数）。但合成 LLM 依然：
- 从 Opus 4.6 文章里抓到 "~76% MRCR v2 8-needle" 数字
- 凭 "4.7 比 4.6 退步" 的常识推断一个更低数字
- 挑出 "32.2%" 作为 plausible 的低分值
- 合成 prose 时把它作为 "4.7 的 MRCR"

Sources 检索质量高 **不能**阻止合成 LLM 编数字——合成环节是独立的失效模式。

## 决策规则

| 场景 | 用哪个 outputType |
|---|---|
| 精确事实（数字/日期/价格/版本）| ❌ 不用 sourcedAnswer，用 `searchResults` |
| 时效性新闻 | ❌ 同上 |
| 中文 query 要本土源 | ❌ 同上（之前 skill 推荐 sourcedAnswer 理由是"answer 跟 query 语言走"，现改为"只要 sources 就好，answer 不可信"）|
| Schema 结构化提取 | 🟡 `structured` 可用（有明确 schema 约束，合成 LLM 被 schema 罩住，编造空间小；但仍保守验证）|
| 探索式 / 不关心正确性 | 🟡 sourcedAnswer 可用，但接受 hallucination 风险 |

## 实操

```python
# ❌ 以前推荐
{"q": "...", "outputType": "sourcedAnswer"}
# answer 字段不可信，放弃

# ✅ 现在推荐
{"q": "...", "outputType": "searchResults"}
# 拿 results[]，每条有 {name, url, content, favicon, type}
# content 字段是 source 的 snippet（~200-500 chars），读着综合
```

Linkup /research 做不到（强制 sourcedAnswer）——那就**显式只读 `output.sources[]`**：

```python
# 提交 Linkup /research 后
data = get_research_response(rid)
sources = data["output"]["sources"]   # ✅ 用这个
# answer = data["output"]["answer"]   # ❌ 不要用
```

## 相关

- `linkup-research-response.md` — /research 响应结构 + 字段差异
- `tavily-search-free-addons.md` — Tavily include_answer 的对照分析（同问题不同严重程度）
- 主 skill `/search 参数` 节 — outputType 默认值修订记录
