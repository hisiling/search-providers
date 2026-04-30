# 历史撤回清单

**什么时候读：** 用户引用了和 skill 现行规则冲突的说法（比如从旧文档、旧对话、别的模型、或搜索结果看来的旧规则）；或者怀疑 skill 里某条现行规则本身过时了。

这份文件列**曾经是"结论"但后来被推翻或大幅修正**的说法。遇到时按"现在"列走，不要按"旧说法"。

## Apify

| 旧说法 | 现在 |
|---|---|
| "Apify FREE tier 有 50K SERPs 独立 quota，不吃 $5 budget" | 改成 PAY_PER_EVENT 后，SERP 吃 $5 budget；$5 ÷ $0.0055 ≈ **909 runs/月** |
| "用户实付 = base price × 1.2 margin" | `apifyMarginPercentage: 0.2` 是 Apify 从 actor 开发者抽成，**不加**到用户价；用户实付 = `eventTieredPricingUsd[tier]` 本身 |
| "`apify/google-search-scraper` rpp=5 单页免费（$0）" | 2026-04-15 改 pricing 后一律 $0.0055，rpp=1/5/10/50 全部同价 |
| "aiMode=True 触发 $0.2 是因为 aiOverview 要付费" | `aiOverview` 在默认参数下就免费返回（Google SERP 标准 AI Overview block）；aiMode=True 触发的是 `aiModeResult` 对应的 `ai-mode-result-scraped` event $0.2 |
| "`platformUsageBillingModel` 可以用来判 CU-based vs per-event（USER = CU / DEVELOPER = per-event）" | hello-world 也是 "USER" 但是 CU-based；字段语义不明，不依赖它。改用 `chargedEventCounts` 字段（None vs dict）判模式 |
| "`chargedEventCounts` 可以做金额归因" | **条件性不可信**（rpp=5/10 和 delta 不一致）。只作模式判定。金额归因只信 `monthlyUsageUsd` delta + 等 ≥10s 聚合 |
| "`accountedChargedEventCounts` 是'真实入账事件'可以做金额归因" | 多次观察和实际 delta 也不一致；两个 counts 字段都不作金额归因用 |
| "`usageTotalUsd` 是准确的本次 run 成本" | 在 per-event actor 上可能为 0 或错；不信 |

## Tavily

| 旧说法 | 现在 |
|---|---|
| "`/research` 提交字段用 `query`，返回 id 字段用 `rid`" | API 改了：字段是 **`input`**，id 是 **`request_id`**。传 `query` 返 422 "Field required: input" |
| "`/research` 432 要 backoff 20 分钟" | 有两种 432：concurrent gate 完成一个就释放一个位置（不用长 backoff）；月度配额耗尽是本月不可用（要 fallback 不是 backoff）。详见 `tavily-research-432.md` |
| "`/research` pro 对带输出约束（'Give only the code.'）的 query 会 failed" | failed 是偶发，同 query 重测会 completed；真问题是约束**限制深度**（sources 从 30+ 掉到 3），所以不要在 /research input 里加这种约束，但原因是深度问题不是 failed |
| "`/research` 并发上限 ~7（Free tier）" | 精确是 **9**（Free tier）。skill 主动限到 ≤ 7 留余量 |
| "`/extract` advanced 对 Next.js docs / Svelte docs / Astro docs 必需" | 跨多次测试不稳定（有时 basic=advanced，有时差 40 倍）。Tavily 后端有渲染缓存，行为会变。**改用 runtime 启发式**（basic <5000 chars 且期望更大才升），不硬编码 SPA 站白名单 |
| "`/extract` basic 在所有场景零增益（全等价 advanced）" | 绝大多数站是这样，但**冷启动**下某些站 basic 会返简化版，advanced 触发完整抓取写缓存。所以虽然推荐默认 basic，也别假设"永远和 advanced 一样" |
| "`/map` 固定 1 cr/req" | 1-6+ cr，随 `max_depth × max_breadth` 变化。详见 `tavily-map-cost.md` |
| "`auto_parameters` echo 字段名叫 `depth`" | 实际字段名是 **`search_depth`**。`resp["auto_parameters"]["depth"]` 会返 None |
| "`country` 参数对非本地化 query 完全无效" | 过强的表述。实际是"对没有本地化媒体/语言版本的目标无效"。Messi + Germany 返 de.wikipedia 是本地化有效的例子。详见 `tavily-country-param.md` |
| "`/usage` endpoint 延迟 30 分钟" | 实际延迟**跨小时级**（有时几小时），绝对不要做运行时决策依据 |
| "`/crawl` 默认 `allow_external` 的值是 False（或是 True）" | 三者（默认/True/False）产出结果集互不相同，**site-specific**。默认的具体语义没查到文档。不要依赖此参数，用 `select_paths` regex |
| "`include_answer=True` 是检索的事实摘要，可作为可信内容引用" | answer 是 Tavily 内部廉价合成 LLM 现场写的 prose（继承 RAG hallucination：编数字 / 误读 / 置信补全）。**默认改为 `False`**，仅用 scan-mode wrapper 显式 opt-in 做长尾速览（参见主 skill `tavily_longtail_browse`）。详见 `tavily-search-free-addons.md` |

## Linkup

| 旧说法 | 现在 |
|---|---|
| "`includeDomains` 总是 bug 全部塌陷到列表第一域名" | **条件性塌陷**（触发 ≈ 白名单 newsfeed 比例 ≥ 50%），塌陷目标是最活跃 newsfeed（通常 apnews.com），和 ordering 无关。详见 `linkup-includedomains-collapse.md` |
| "混入 1 个 broadcast 域名（BBC 等）到 newsfeed 白名单就解除塌陷" | 过于乐观。实测 3/4 newsfeed + 1 broadcast（例如 `[reuters, apnews, nytimes, bbc]`）仍然塌陷。真实规则是 newsfeed 比例 ≥ 50% 触发 |
| "`/research` 响应顶层有 `answer` 和 `sources`" | 结构变过：现在 answer 和 sources 嵌在 `output` 字段下。访问用 `data["output"]["answer"]` |
| "`/research` status 值是 `pending` / `in_progress` / `completed` / `failed`" | 现在是 `processing` / `completed` / `failed`。没有 pending 和 in_progress |
| "`/research` 提交响应带 `{research_id, status, ...}` 多字段" | 现在只有 `{"id": "..."}` |
| "Linkup `toDate` 较严" | 单独或组合用都不严；严格时间窗口走 Tavily `topic=news + days` |
| "`/search sourcedAnswer` 和 `/search searchResults` 的 sources 字段结构一样" | 字段名不同：sourcedAnswer 的 sources 元素用 `snippet`，searchResults 的 results 元素用 `content` |
| "`outputType: \"sourcedAnswer\"` 拿 answer + sources 引用，是 Linkup 的默认推荐用法" | answer 字段不可信 —— A/B 测试 Linkup 比 Tavily 更糟（编数字时自标 10/10 置信度、伪造 citation、CONFIDENCE 指令被反向破坏）。**默认改为 `outputType: \"searchResults\"`**，只读 results。`/research` 强制 sourcedAnswer 时**只读 `output.sources`，不读 `output.answer`**。详见 `linkup-sourcedanswer-hallucination.md` |

## 普适性问题

| 旧说法 | 现在 |
|---|---|
| "只有 Linkup 和 Apify 会返 503 'DNS cache overflow'" | Tavily 也会，三家都可能触发；retry wrapper 用在所有三家的所有端点 |
| "某一家的 rate limit / quota 问题会影响其他家" | 三家独立，一家问题不连带其他。Tavily 自己的 429 和 432 在 endpoint 层面也是独立的（不影响同账户的其他 endpoint） |

## 为什么列这个清单

模型读到网上搜到的旧文章、用户旧对话的引用、或者另一个 skill 的过时内容时，容易把旧规则当成"其他来源的证据"试图调和进现行规则。这份清单的作用是：

**遇到旧说法 → 不要"调和"，直接按"现在"列执行**。现行规则已经是推翻过旧说法后的版本，不是在和旧说法并列。

## 相关

- `unresolved-items.md` — 未决项和已撤回是两码事：未决是"不知道"，撤回是"曾经以为知道后来发现错"
- `api-drift-response.md` — 如果发现现行规则里某条也错了（相当于"这份清单即将新增一条"），按漂移应对流程
