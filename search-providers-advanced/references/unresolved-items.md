# 未决项清单

**什么时候读：** 用户问"这个规则准吗"、"你怎么知道的"、"这个场景试过吗"；或者想知道 skill 里哪些是实测结论、哪些是推断/保守估计。

这份文件是**明确标注还没验证清楚**的项。遇到相关场景时用"保守处置"那列的做法，不要自己在用户没授权下推断具体值。

## Tavily

| 未决项 | 保守处置 |
|---|---|
| `/research` mini / pro 单次 credits 精确值 | mini 按 20 cr、pro 按 100 cr 估（/usage 延迟跨小时，运行时归因不可靠）|
| `/research` 432 具体触发条件没完全分离（concurrent gate 阈值 vs 月度配额 vs 两者叠加）| 遇 432 按 `tavily-research-432.md` 里的"第一次按 gate retry，第二次按配额 fallback" |
| `research_usage > 500 cr` 时"恢复窗口变 30-60s"没复现出来 | 本地累积 research_usage > 500 cr 时 backoff 保守设 60s |
| `/research` 是否存在独立的长期月度硬 quota | 没触发过 1000 credits。撞到时再判断 |
| `output_schema` 3+ 层深嵌套稳定性 | 只测过 2 层。需要 3+ 层先用 2 层重构的替代方案 |
| `auto_parameters` 对 `max_results` / `chunks_per_source` 的影响 | 未测。禁用 `auto_parameters`（反正本来就不推荐开）|
| 429 cooldown 真实时长上限 | 遵守 `Retry-After` header（通常 60s），不自己加码 |
| dev key 100 RPM 真实触发条件 | 没触发过。按官方文档的 100 RPM 假设 |
| `/crawl allow_external` 三值具体语义 | 知道三者结果集不同、site-specific，具体含义（是不是"auto"/第三状态）没查到文档 |

## Linkup

| 未决项 | 保守处置 |
|---|---|
| `includeDomains` 塌陷阈值精确值（是不是 50% newsfeed 比例）| 最保守规则：白名单含任一 apnews / reuters / nytimes / wsj / bloomberg → 走 Tavily，不博弈比例 |
| 429 文案区分 rate-limit vs credits-exhausted | 没触发过。调用失败就 fallback，不强解析消息 |
| `fromDate` 单独使用的严格性 | 知道 `toDate` 和组合都不严，`fromDate` 单独未直接测过。认为一律不严即可 |
| `/research` 响应结构跨时间稳定性 | 结构变过一次（早期 answer/sources 在顶层，现在在 `output.` 下）。按当前结构访问，用 try-except 兜底 |
| `/search sourcedAnswer` 返回 sources 数量是否总是 20 | 没严格测。不要假设固定 20 条，遍历实际返回 |

## Apify

| 未决项 | 保守处置 |
|---|---|
| SERP Proxy endpoint 真实可用性（`GOOGLE_SERP availableCount: 0` 的含义）| 不用 SERP Proxy，用 `apify/google-search-scraper` actor 做 SERP |
| 其他热门 actor（Reddit / TikTok / LinkedIn 等）的计费模式 | 按 `apify-new-actor-probe.md` 流程首次探测 |
| premium event 具体触发条件（哪些 input 参数会触发哪个 event）| 默认所有 AI / ChatGPT / Perplexity / lead 参数全关，用户明确要求才开 |
| `chargedEventCounts` 和 delta 不一致的精确触发条件 | 只知道 rpp=5/10 会不一致、rpp=1 一致。规律不全。金额归因只信 `monthlyUsageUsd` delta |
| concurrent runs 25 上限真实触发 | 没触发过。按官方文档 |
| `platformUsageBillingModel` 字段的完整语义 | 只见过 "USER" 和 "DEVELOPER"，但两者和实际计费模式不对应。不依赖此字段 |
| Apify 改 pricing 的频率和通知机制 | 历史上至少变过一次（google-search-scraper）。**每次用新 actor 前读一次 `pricingInfos`** 避免用过时价格 |

## Jina

| 未决项 | 保守处置 |
|---|---|
| 速率限制 | 匿名访问未知。小规模用；大量用引导用户申请 Jina API key |
| 反爬站（百度百科等）成功率 | 随时间剧烈漂移（21K → 627 chars 都见过）。单次失败立即告诉用户，不承诺结果 |
| 首次请求偶发 503 的具体频率 | 未精确统计。包在 503 retry wrapper 里即可 |

## 跨 provider

| 未决项 | 保守处置 |
|---|---|
| 三家同时触发 503 "DNS cache overflow" 时是不是同一基础设施问题 | 不知道。各自 retry，不做跨 provider 联动（比如"一家 503 了别家也先停"）|

## 遇到未决项的通用姿态

1. **不要承诺精确数字**（特别是成本/延迟/成功率）
2. **遵循"保守处置"列的做法**
3. 如果用户明确要一个精确答案，告诉他当前是估值 + 估值的依据
4. 遇到能提供明确实证数据的场景（用户刚跑了一次能看到真实结果），**主动记下来**——这是把"未决"变"实锤"的机会，按主 skill 的修订协议请求授权后更新

## 相关

- `historical-retractions.md` — 过去一度"解决"但后来被推翻的结论。注意这些"撤回"不是 unresolved，是"曾经以为知道，后来发现错了"
- `api-drift-response.md` — 未决项和 API 漂移可能混合出现
