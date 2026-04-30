---
name: search-providers
description: "使用 Tavily / Linkup / Apify / Jina 这四家 API 做搜索和 URL 抓取，替代原生 web_search 和 web_fetch（原生版本在沙箱里有额外限制）。触发场景：用户要搜网页、抓 URL 正文、做带引用的 answer、多步骤网络检索 / 需要跨 provider 交叉验证的查询、Google SERP、中文站抓取；或明确点名 Tavily/Linkup/Apify/Jina 其中一家。在原生搜索被沙箱限制挡住时也该用这个。⚠️ 用户明确调用平台 Deep Research 功能（在聊天界面打开 Deep Research 模式或明确说 \"用 deep research\" / \"用深度研究功能\"）时不要抢占，让平台的 Deep Research agent 接管。"
---

# Search Providers

四家 API 封装，给模型做搜索和抓取用。日常规则都在这里；遇到奇怪情况再去看姊妹 skill `search-providers-advanced`。

这份 skill 还在磨合，规则和实际 API 行为不符的时候告诉用户一下、按实际为准，别卡在 skill 上。

## API Keys

按这个顺序找 key：

1. **环境变量**（`TAVILY_API_KEY` / `LINKUP_API_KEY` / `APIFY_TOKEN`）
2. **下面 `API_KEYS_BLOCK` 里填的 fallback 值**
3. **对话历史里用户之前贴过的 key**（如果有且看起来没明确失效）

三者都没有才问用户。不要因为"这个 key 之前被分享过"就主动要新 key——很多场景下用户并没有立即 rotate，照跑就行。

```python
import os

# ========== API_KEYS_BLOCK ==========
# env var 优先；env 空则用下面的值。失效后把新 key 填到这里。
TAVILY_API_KEY_FALLBACK = ""   # tvly-dev-XXXX 或 tvly-XXXX
LINKUP_API_KEY_FALLBACK = ""   # UUID 格式
APIFY_TOKEN_FALLBACK    = ""   # apify_api_XXXX
# ========== /API_KEYS_BLOCK ==========

TAVILY_API_KEY = os.environ.get("TAVILY_API_KEY") or TAVILY_API_KEY_FALLBACK
LINKUP_API_KEY = os.environ.get("LINKUP_API_KEY") or LINKUP_API_KEY_FALLBACK
APIFY_TOKEN    = os.environ.get("APIFY_TOKEN")    or APIFY_TOKEN_FALLBACK

# Apify proxy password 动态取（不是 API token）：
# requests.get("https://api.apify.com/v2/users/me",
#              headers={"Authorization": f"Bearer {APIFY_TOKEN}"}
#             ).json()["data"]["proxy"]["password"]  # apify_proxy_XXXX
```

**什么时候真要新 key：** API 返 `401` / `403`，或消息含 `"Unauthorized"` / `"missing or invalid API key"`。这时告诉用户哪一家的 key 不能用了，让他给一把新的，填到 `API_KEYS_BLOCK`。不要在同一把 key 上连续重试。

**什么时候不要问新 key：** 只要没收到上面这类失效信号就继续用手上这把。"曾经在对话里出现过"不等于"已失效"。

## 触发规则

**用户显式让搜索时必须搜，不要即答。** 关键词信号："搜一下" / "查查" / "查一下" / "帮我搜" / "search" / "look up" / "找一下" 等。

哪怕 query 简单到能凭常识答（"1+1 等于几"、"圆周率前 5 位"、"光速是多少"），用户说搜就搜。常识推理不能替代用户明确下的搜索指令——用户发起搜索说明他要的是真实外部信息，不是模型记忆或推理。

反过来，用户没说搜索、且 query 属于纯常识能答的场景，不用硬触发 skill。

**搜索前的思考是 skill 执行的一部分，不是替代搜索。** 猜测用户真实意图、分析 query 的关键词 / 时效 / 语言 / 领域、构造有效搜索词、判断走哪条路径——这些动作都在 skill 里做，该想就想。不想直接瞎搜反而浪费 credits。规则是"必须发起搜索"，不是"不许动脑子再搜"。

**不要和平台 Deep Research 功能抢占。** Claude 平台自带 Deep Research 模式，用户可以显式打开（聊天界面的切换按钮，或明确说"用 deep research / 用深度研究功能"）。**那是一个独立的 agent 模式，启动后会接管整轮对话**。这个 skill 是给**普通对话模式**下的搜索需求用的（替代受限的 web_search/web_fetch）。区分：
- 用户在普通对话说"帮我研究一下 X / 深挖一下 X / 多角度查一下 X" → ✅ **激活本 skill**（可能走 Tavily /research mini 或多路并行）
- 用户明确说"用 deep research / 打开 deep research / 用深度研究功能 / 开启深度研究模式" → ❌ **不激活本 skill**，让平台 Deep Research 接管；如果平台 Deep Research 不可用再考虑本 skill
- 用户已经在 Deep Research 模式里（系统提示或对话上下文显示已激活） → ❌ **不激活本 skill**

## 路由决策树

通常从上往下挑首选路径。但**路径之间不互斥**——遇到一个 query 能从多条路径拿到互补结果时（最典型：国际话题既要英文权威报道、又要中文社区反应），并行跑多路再综合也 OK，不必只走一条。

并行路径的典型场景（不限于这些）：
- **跨语言话题**（国际产品发布、跨国事件、技术 vs 政策双重视角）→ 英文路径 + 中文路径各跑一遍，结果互补
- **多类型需求**（同时要权威 answer 和原始 SERP 反应）→ Tavily sourced answer + Apify google-search-scraper
- **相互验证**（结果有疑问想交叉 check）→ 两家都跑一遍看是否一致

单路还是并行是 judgment call，没有死规则。并行会翻倍成本，不确定收益时默认单路，发现信息不够再补一路。

**并行编排模板（3-7 路并行都用这个，加 503 retry wrapper）：**

```python
import time, requests
from concurrent.futures import ThreadPoolExecutor

def req_with_retry(method, url, max_retries=5, **kwargs):
    """三家 API 通用 503 retry，见 §错误处理"""
    for i in range(max_retries):
        r = requests.request(method, url, timeout=40, **kwargs)
        if r.status_code == 503 and "DNS cache" in r.text:
            time.sleep(1.5 + i * 1.5); continue
        return r
    return r

def path_a(): return ("tavily", req_with_retry("POST", "https://api.tavily.com/search", ...))
def path_b(): return ("linkup", req_with_retry("POST", "https://api.linkup.so/v1/search", ...))
# ... 更多 path

with ThreadPoolExecutor(max_workers=7) as pool:
    results = [f.result() for f in [pool.submit(fn) for fn in [path_a, path_b, ...]]]
```

max_workers 建议 ≤7（留给 Tavily /research concurrent gate 的余量，见 advanced）。

```
用户需求
  |
  ├─ 简单事实查询 → Tavily /search depth=fast (1 cr) + include_usage=True
  │    延迟: ultra-fast 0.08s / fast 0.19s / basic 0.64s / advanced 1-3s
  │    ⚠️ **默认不开 include_answer** — 那段是 RAG LLM 合成的，在具体数字/日期/
  │       事件上 hallucination 常见，不如读 results[] 自己综合（见下方 §Tavily 参数）
  │
  ├─ 长尾话题速览 / 筛选深挖候选 / "大家在说什么"的定性扫视
  │    → Tavily /search + **scan-mode wrapper**（显式 opt-in 用 include_answer）
  │      用 v4 aggressive 指令强制定性 + 禁编数字 + CONFIDENCE 自评
  │      见下方 §Tavily 参数"长尾速览 scan-mode"小节
  │    ⚠️ **CONFIDENCE ≤ 3 视作 NOT FOUND**；≥ 7 才能作为速览 prose 引用
  │    ⚠️ answer 永远**不能**作为下游决策（数字、日期、引用）的直接依据
  │
  ├─ 新闻时效性（today / breaking / this week / 前天 / 上周 / 月份+年份）
  │    ├─ 中文 query 或 话题主要在中文圈 → Linkup /search outputType=**searchResults**
  │    │    query 里塞具体日期做软性时间过滤（例如 "2026-04-21 XXX"）
  │    │    读 results[] 自己综合；**不用 sourcedAnswer**（见下方 §Linkup 参数）
  │    ├─ 英文 query 或 话题主要在英文圈 → Tavily /search + topic=news + days=N
  │    │    每条结果带 published_date，格式 "Thu, 16 Apr 2026 15:27:37 GMT"
  │    └─ 跨语言国际话题（如国际产品发布、跨国事件）→ 上面两条**并行跑**再综合
  │         中文路径拿到社区/本土反应，英文路径拿到官方/权威报道
  │
  ├─ 域名白名单
  │    ├─ 白名单含 apnews / reuters / nytimes / wsj / bloomberg / ft /
  │    │  techcrunch / verge / wired 其中任一 → Tavily include_domains
  │    │  （Linkup 对 newsfeed 白名单会塌陷，见 advanced skill）
  │    └─ 白名单是 broadcast（bbc/npr/guardian）或学术（nature/arxiv/pmc/edu/gov）
  │       → Linkup includeDomains 可用
  │
  ├─ 域名黑名单 → Linkup excludeDomains（长列表也能工作）
  │
  ├─ 中文 query 要拿中文本土源
  │    → Linkup /search outputType=**searchResults**（不用 sourcedAnswer）
  │    读 results[] 自己综合；想强制英文权威源：query 末尾加
  │      "English-language sources only. Prioritize peer-reviewed journals."
  │    ⚠️ **Linkup sourcedAnswer 的 answer 字段已停用**（hallucination 严重，见 §Linkup 参数）
  │
  ├─ 单 URL 抓正文
  │    **抓同一站多个相关页前：** 先抓站的 index/nav 页（如 `/our-residences/index.html`
  │    / sitemap / 分类索引）拿到真实相对 URL 列表，别按 pattern 猜 URL。很多站有
  │    URL 改名（`hub-residence.html` → `hub.html` 类的），猜错会 404 浪费 credits。
  │
  │    **🆕 preflight（v3.9）：** 调具体 provider 前，先判断能不能直连零成本
  │    1. 从 URL 提取 domain（urlparse(url).netloc，去 scheme 和 path）
  │    2. 调 `bash /mnt/skills/user/search-providers-advanced/scripts/check_allowlist.sh <domain>`
  │       返回 `whitelist` / `blacklist` / `unlisted` / `error: <reason>`
  │    3. 分支：
  │       - `whitelist` → 用 fetch.sh 直连，零 credits：
  │         `bash /mnt/.../scripts/fetch.sh <category> <url> <max_length> <retries> <follow_redirect>`
  │         category: `text` / `binary` / `json`（PDF 用 binary 返路径，HTML 用 text 走 stdout）
  │         **fetch.sh 仅 GET + 503 retry。需要 POST / cookie / 自定义 headers / stream
  │         → 直接用 Python `req_with_retry` 模板，不要凑合用 fetch.sh**
  │       - `blacklist` → 跳过直连尝试，按下面子分支走 provider（Tavily/Linkup/Jina
  │         从外部抓，不受沙箱 egress 影响）
  │       - `unlisted` / `error` → 保守按下面子分支走（默认不直连）；error 顺手告知
  │         用户哪里不对（数据文件丢了 / 参数没规范化等）
  │
  │    **澄清付费墙：** allowlist 只解 egress 层（沙箱能不能 TCP 连通）。付费墙站
  │    （WSJ / NYT / FT 等）即使 egress 可达也不进 allowlist——provider 从外部抓和
  │    直连一样只能拿 preview，不"绕过"付费墙，不要对此抱预期。
  │
  │    （preflight 没命中 whitelist 才走下面这些 provider 子分支：）
  │    ├─ GitHub README / 文档 → rewrite 到 raw.githubusercontent.com，
  │    │    然后 Tavily /extract basic；失败用 Jina r.jina.ai/<URL>
  │    │    （注：raw.githubusercontent.com 在 allowlist，rewrite 后 preflight 会命中
  │    │    whitelist 直连，不走 Tavily /extract）
  │    │    不要用仓库页和 blob 页（UI 噪声高）
  │    │    老项目默认分支可能是 master 不是 main，/main/ 404 了试 /master/
  │    ├─ 中文站 → 按页类型分路，见下表
  │    ├─ 普通静态页 → Linkup /fetch renderJs=false (€0.001，最便宜)
  │    ├─ 动态 CSR 站（Reuters 类）→ Linkup /fetch renderJs=true (€0.005-0.013 实测)
  │    ├─ ⚠️ **结构化数据页**（识别信号：Tavily /extract 返回正文齐但缺 \$/数字 ——
  │    │    页面属于 rate 表 / 价格对比 / 营养成分 / 规格对比类）
  │    │    → **Linkup /fetch 优先**（先 renderJs=false，"Loading..." 再升 true）
  │    │    根因区分：
  │    │    (a) Tavily readability 过滤表格/数字（原始 HTML 就是静态，Linkup
  │    │        renderJs=false 就够；实测 UAlberta Peter Lougheed / Alder-Linden）
  │    │    (b) 真 JS 动态加载（需 Linkup renderJs=true；实测 UAlberta Lister）
  │    │    两种现象在同一个网站的不同 page 可能都有，别一刀切假设
  │    │    Jina 对这类表格效果不稳定，不保证有数字
  │    └─ 其他都失败 → Jina r.jina.ai/<URL>（免费）
  │
  ├─ 批量 URL 抓正文（≥5 条）—— 🆕 v3.9 sweet point 分流
  │    设 N = URL 总数，D = unique domain 数（提 netloc 算）
  │    ├─ D == 1（全同域）→ check 该 domain
  │    │     whitelist → 在**一个 bash 调用**里循环 fetch.sh（不要每个 URL 单独 bash）
  │    │     blacklist / unlisted / error → Tavily /extract basic（1 cr / 5 成功）
  │    ├─ D > 1 且 N ≥ 10 且 N/D ≥ 3（domain 平均重复率高）
  │    │     → bulk check 所有 unique domains（一个 bash 里循环 check）
  │    │       whitelist 的 URL 走 fetch.sh 循环，剩余走 Tavily /extract basic
  │    │       合并结果
  │    └─ 其他（N < 10 或 N/D < 3，重复率低 / 拆分省得不多）
  │          → Tavily /extract basic 全批
  │
  │    默认 basic；如果 basic 返回 <5000 chars 且页面看起来应该更大，
  │    才回退到 advanced 重试（不硬编码哪些站必须 advanced）
  │
  │    **付费墙澄清同分支 7：** Tavily/Linkup/Jina 不绕付费墙，不要对此抱预期。
  │
  ├─ 整站爬 → Tavily /crawl + select_paths regex
  │    select_paths 是限制爬取范围最可靠的方式
  │    对非 HTML 源（raw.* / text/plain）会返 0 results，直接走 /extract
  │    别用 apify/website-content-crawler（贵 20 倍）
  │
  ├─ 结构化输出（JSON schema）
  │    ├─ 简单事实单次 → Linkup /search outputType=structured (€0.005)
  │    │    schema 顶层要 "type": "object"
  │    ├─ 搜索+浅结构化 → Tavily /research model=mini + output_schema
  │    │    schema 顶层不要 "type"，每个 property 要有 description
  │    └─ 深度研究+结构化 → Tavily /research model=pro + output_schema
  │       Linkup /research 不支持 structured，别走那条
  │
  ├─ 要一批带 citation 的 sources（~5-20s）
  │    → Linkup /search outputType=**searchResults** (€0.005)
  │    读 results[] 自己综合，每条带 url + content snippet
  │    不要走 /research（贵 10 倍慢 4-8 倍）；不要用 sourcedAnswer（answer 不可信，见 §Linkup 参数）
  │
  ├─ 多步深度研究
  │    ├─ 中等复杂度 → Tavily /research mini（估 20 cr/次，10-55s）
  │    ├─ 深度 → Tavily /research pro（估 100 cr/次，可达 7 分钟）
  │    │    pro 的 input 里不要加"只给一句/只给代码"约束，会把
  │    │    sources 从 30+ 砍到 3
  │    └─ Linkup /research（€0.05/次，~80s，只支持 sourcedAnswer）
  │       响应的 answer 和 sources 在 output 字段里，不是顶层
  │       ⚠️ **只读 output.sources，不读 output.answer**——Linkup 合成 LLM hallucination
  │       比 Tavily 还严重（实测 A/B 见 advanced `linkup-sourcedanswer-hallucination.md`）
  │
  ├─ 学术查询要权威源
  │    ├─ 科学原理 / 窄学术 / CS / 经济 / 心理 → Linkup deep + 英文指令
  │    │    指令："English-language sources only. Prioritize peer-reviewed journals."
  │    │    能把 AUTH% 从 ~10% 提到 ~60%
  │    ├─ 消费者医疗 / 产品对比 → Tavily advanced + include_domains 白名单
  │    └─ 产品发布 / breaking → Tavily topic=news + days
  │
  ├─ 话题在某个特定平台（不是通用网页搜索）
  │    抓取方式优先级：官方 API → RSS/Atom feed → Apify 专用 actor → Google site: 搜索
  │    ⚠️ 沙箱 egress 有隐藏黑名单（Reddit JSON / 部分新闻站直连被拦）
  │      优先走已签约的 provider API，慎重直连目标站，详见 advanced `sandbox-egress-limits.md`
  │    常见平台速查（**仅作路径参考**——具体 URL 沙箱可达性以
  │    `bash /mnt/skills/user/search-providers-advanced/scripts/check_allowlist.sh <domain>`
  │    实测为准；命中 whitelist 直连零成本，blacklist 走 provider，unlisted 保守。
  │    本表不再标 ✅/🟡，避免状态副本和 allowlist 漂移）：
  │      X / Twitter → 单推正文 + Quote Tweet + **X Article 长文**：Tavily /extract advanced（~$0.004/URL）
                    Reply thread：Apify `fastcrawler/tweet-x-twitter-scraper-0-2-1k-pay-per-result-v2`
                                     用 **conversationIds** 字段（$0.0010/25 items 实测，29 字段含 entities.urls/
                                     quoted_tweet/article/communityNote/inReplyToId）
                                     ⚠️ 同 actor 用 startUrls 触发 `KeyError: 'tweets'` bug，单推抓取走 Tavily 不碰它
                    Profile timeline / 搜索 / 批量：fastcrawler 的 searchTerms / twitterHandles 字段（未实证但有）
                    ❌ **apidojo 系列**（twitter-scraper-lite / tweet-scraper）Apify **Free plan 返 Demo 空壳 $0.04/item**
                       （实测 10 items $0.40 什么都没拿到），见 advanced `apify-new-actor-probe.md`
  │      Reddit → Apify `trudax/reddit-scraper-lite`（**唯一拿得到评论的路径**；实测 $0.04 启动 + $0.004/条，subreddit-scoped 搜索 URL 作 startUrls）;
  │               Tavily /search + include_domains=reddit.com 只拿 OP 正文不抓评论（且 time_range 会漂向更活跃 subreddit）
  │      Hacker News → hn.algolia.com 的公开 API（免费，无需 Apify）
  │      Substack 系（含 Lenny's Newsletter 等独立 newsletter）→ RSS feed (`<sub>.substack.com/feed`)
  │                                                              或 site: 搜索 + /extract
  │      LinkedIn 登录态内容 → Apify 专用 scraper（未测过具体 actor）
  │      YouTube / TikTok → Apify 专用 scraper（未测过具体 actor）
  │    冷门/小众平台（独立博客、行业论坛、中文社媒等）→ 按 advanced skill 的
  │                        `platform-specific-scraping.md` 通法自行研判
  │    不要绕 Google SERP 间接定位——如果话题明确在某平台，直接去那个平台效率更高
  │    Google SERP 只用于：(a) 没有平台专用 actor 的兜底，或 (b) 严格共现语义场景（用引号操作符）。其他情况优先平台专用路径。
  │
  └─ Google SERP（纯通用网页搜索，不针对特定平台）→ apify/google-search-scraper (~$0.0055/run)
       要 Google AI Mode 深度答案（Gemini 3 驱动的，用户看到的就是 Google 搜索页"AI Mode" tab 那个东西）→ aiMode=True ($0.2055/run)
       只要普通 AI 摘要 → 默认参数就行，aiOverview 字段免费带（也是 Gemini 3 生成）
       禁用 perplexitySearch / chatGptSearch / 所有 lead 相关参数
       **"两概念严格共现"场景用 Google 引号操作符：** query 里写 `"GPT-5.5" "LD50"`
       强制两词同时出现（Google `"quoted phrase"` 严格匹配）。实测对这类 query
       Apify Google SERP 比 Tavily /search 强——Tavily 会把两概念拆开理解返
       无关结果；Google 引号严格过滤 1 条 SERP 就定位到原推/原帖 URL，之后
       Tavily /extract 抓全文
```

## Tavily 速查

**Base:** `https://api.tavily.com` · **Auth:** `Authorization: Bearer tvly-...`

| 端点 | 成本 | 说明 |
|---|---|---|
| `/search` | 1 cr (ultra-fast/fast/basic) / 2 cr (advanced) | 要带 `include_usage: true` 才返 credits |
| `/extract` | 1 cr / 5 成功 URL (basic) · 2 cr / 5 (advanced) | 失败不扣 |
| `/map` | 1-6+ cr（随 depth × breadth 变） | 预算按 3 cr/次估 |
| `/crawl` | map 成本 + ceil(limit/5) × (1 或 2) | 要配 select_paths |
| `/research` | mini 估 20 cr · pro 估 100 cr | 异步 |
| `/research/{request_id}` | 0 | 轮询，用 request_id（不是 rid）|
| `/usage` | 0 | **延迟跨小时级，别用它做运行时决策** |

### /search 参数

```python
{
    "query": "...",
    "search_depth": "basic",         # ultra-fast | fast | basic | advanced
                                     # ⚠️ ultra-fast 必须连字符，ultra_fast 返 400
    "max_results": 20,               # 免费加内容
    "chunks_per_source": 5,          # 1-5；10 会 400；仅 fast/advanced 有效
    "include_answer": False,         # 默认关，见下方说明
    "include_raw_content": True,     # 免费；每条附整页正文 (~80K chars)
    "include_domains": [...],
    "exclude_domains": [...],
    "topic": "news",                 # general | news | finance
    "days": 7,                       # 仅 topic=news 生效
    "time_range": "w",               # d | w | m | y
    "country": "Japan",              # 全称国名
    "include_usage": True,           # 要开
}
```

**省钱技巧：** /search 的 credits 只看 `search_depth`，其他参数全免费。单次可以堆满 `max_results=20 + include_raw_content=True`，仍然只 1 cr（basic），替代不少"search 完再 /extract"的场景。

**⚠️ include_answer 默认关：** 虽然它免费，但那段 answer 是 Tavily 内部一个**合成 LLM** 基于 top-N snippets 现场写出来的 prose——**不是检索到的事实，是现场合成**。实测（2026-04-24 同一 query × 5 变体 A/B test）：
- 无指令控制组：编造"Opus 4.7 MRCR 1M = 36.5%"（ground truth 该数字未公开）
- 同一 query 反复调：每次编的数字都不一样（36.5 / 10.9 / 71 ...），非确定性
- 加指令要求"标不确定 + CONFIDENCE 评分"：**指令 100% 被 follow**，LLM 能主动自标 2-3/10 低置信度
- 结论：**指令能让 hallucination 可识别**，但**调用方既然有自己的 LLM（我们自己），不如直接读 `results[]` snippets + 自己综合**。include_answer 节省的只是"把 snippets 读一遍"的工作，代价是承担一次 LLM 合成的 hallucination 风险——**不划算**。

### 长尾速览 scan-mode（显式 opt-in 的 include_answer 用法）

**适用场景：** 冷门话题现状扫描、筛选深挖候选、了解"大家在说什么"。**前提是调用方心里清楚这是速览不是提取**。

**用法：** query 包 v4 aggressive wrapper + 堆满免费 addon：

```python
SCAN_MODE_INSTRUCTIONS = """

SCAN-MODE INSTRUCTIONS (long-tail overview, NOT precise extraction):
- Describe qualitatively what sources discuss; don't synthesize specific numbers/dates
- If sources disagree on a fact, list the conflicting positions with source names
- If information is not directly present, say "NOT DIRECTLY COVERED" with what was found instead
- Do NOT guess or infer figures not directly stated in sources
- End with: "CONFIDENCE: X/10" (10=direct source quote, 1=inferred from adjacent)"""

def tavily_longtail_browse(base_query, **kwargs):
    return requests.post("https://api.tavily.com/search",
        headers={"Authorization": f"Bearer {TAVILY_API_KEY}"},
        json={
            "query": base_query + SCAN_MODE_INSTRUCTIONS,
            "search_depth": "basic",             # 1 cr
            "max_results": 20,                   # 免费
            "include_raw_content": True,         # 免费，每条附整页正文
            "include_answer": "advanced",        # 免费，显式 opt-in
            "include_usage": True,
            **kwargs,
        }, timeout=40)
```

**分层使用规则（读到 response 后）：**

| CONFIDENCE | 怎么用 |
|---|---|
| **≥ 7** | 可直接作为速览 prose 引用（但仍不作数字提取用）|
| **4-6** | 当作"哪些源值得深挖"的索引，不引用 answer 内容本身 |
| **≤ 3** | 视作 NOT FOUND，改读 results[] + raw_content 自己综合 |

**铁律（任何 CONFIDENCE 分都适用）：** answer **永远不能**作为下游决策依据——合成 LLM 的 CONFIDENCE 自评也不是 oracle，v2 实测它能编造 71% 同时自标 3/10，也能编造 32.2% 同时自标 10/10（Linkup 那边更糟）。速览归速览，引用归引用。

**不是这个场景就别开：** 精确事实、时效性新闻、已知稳定知识都走默认（关 answer 读 results[]），不要因为"反正免费"就打开。

**不要开 auto_parameters：** 它会把 90% 的非事实类 query 升到 advanced (2 cr)。

### /research

```python
# 提交
r = requests.post("https://api.tavily.com/research",
    headers={"Authorization": f"Bearer {TAVILY_API_KEY}"},
    json={
        "input": "...",             # ⚠️ 字段名是 input，不是 query
        "model": "mini",            # mini | pro | auto
        "output_schema": {...},     # 可选
    })
request_id = r.json()["request_id"] # ⚠️ 字段名是 request_id，不是 rid

# 轮询
r = requests.get(f"https://api.tavily.com/research/{request_id}",
                 headers={"Authorization": f"Bearer {TAVILY_API_KEY}"})
# status: pending → in_progress → completed | failed
# completed 后 keys: {content, sources, status, created_at, response_time, request_id}
# content: markdown string (无 schema) 或 dict (有 schema)
# sources[i]: {url, title, favicon}  ← 只 3 字段
```

**⚠️ 沙箱 bash_tool 超时问题——必须分 bash 调用提交+轮询：**

Claude 的 bash_tool **单次调用有超时**（通常 2 分钟左右，超过会被 kill 整个 bash 进程）。Tavily `/research`：
- mini 一般 15-55s，**勉强能在一次 bash 里 submit + poll 完成**
- **pro 可跑 7 分钟**——一次 bash 里 `while: poll` 一定会被超时 kill，工具调用结果直接变红

**正确姿势——split：**

1. **第一次 bash 调用**：提交 research，**只拿 request_id 就立即结束这次 bash**。把 request_id 记到变量、写入 `/tmp/research_<id>.txt`、或在回答里告诉用户
2. **之后的 bash 调用**（可多次、间隔 30-60s）：分别 poll `GET /research/{request_id}`，status 不是 completed/failed 就再等下一次
3. 每次 poll bash 调用里只做一两次 HTTP GET，≤10s 结束，永远不超时
4. 完成后再第三次 bash 取结果

**错误姿势：** `while status != "completed": time.sleep(15); poll()` 在一个 bash 里阻塞 7 分钟——会被 kill，`request_id` 也丢失（如果没提前持久化）。

对话流示例（pro 研究）：
```
Claude: [bash 1] 提交 → 拿 request_id "rq_abc123" → 持久化到 /tmp
Claude: [向用户]  "已提交 pro 研究，request_id=rq_abc123，等 2-7 分钟"
User:   "好"
Claude: [bash 2] poll 一次 → in_progress → 告诉用户还在跑
...
Claude: [bash N] poll → completed → 返回 content + sources
```

mini 场景不需要 split，一般 20-40s 单 bash 搞定；**但超过 60s 还 pending 时主动 split**——省得浪费 bash 调用超时。
```

**output_schema 格式：**
- 顶层不要 `"type": "object"`（会 400）
- 顶层只放 `properties` 和 `required`
- 每个 property 要带 `description`（缺会 400）

## Linkup 速查

**Base:** `https://api.linkup.so/v1` · **Auth:** `Authorization: Bearer <uuid-key>`

| 端点 | 成本 |
|---|---|
| `/search` depth=fast/standard | €0.005 |
| `/search` depth=deep | €0.05 |
| `/fetch` renderJs=false | €0.001 |
| `/fetch` renderJs=true | €0.005-0.013（实测漂移，可能有长时/复杂页附加）|
| `/research` | €0.05 |
| `/credits/balance` | 0（实时，无延迟）|

### /search 参数

```python
{
    "q": "...",                      # ⚠️ 字段名是 q，不是 query
    "depth": "standard",             # fast | standard | deep
    "outputType": "searchResults",   # ⚠️ 默认 searchResults（详见下方说明）
                                     # sourcedAnswer 的 answer 字段已停用（hallucination 严重）
                                     # structured 仍可用于 schema 提取
    "includeDomains": [...],         # 对 newsfeed 白名单会塌陷
    "excludeDomains": [...],         # 工作正常
    "fromDate": "2024-01-01",        # ⚠️ 不严格，别依赖
    "toDate":   "2024-12-31",        # ⚠️ 同上
    "structuredOutputSchema": {...}, # 仅 outputType=structured
    "includeInlineCitations": True,
}
```

**响应顶层随 outputType 变：**
- `searchResults` → `{"results": [...]}`，元素字段 `{name, url, content, favicon, type}` ← **默认用这个**
- `sourcedAnswer` → `{"answer": "...", "sources": [...]}` ← **answer 字段不可信，别用**
- `structured` → schema 的 properties 直接在顶层

**⚠️ sourcedAnswer 默认关（2026-04-24 决定）：** 和 Tavily include_answer 同样问题，且**比 Tavily 更严重**。实测（同 query × 5 变体 A/B）：
- 无指令控制组：编造 "Opus 4.7 MRCR 32.2%" + 10/10 自信 + 假 citation "source: Apiyi.com Blog review"
- 加 `[UNCERTAIN]` 指令：LLM **主动论证为什么不需要加标记**（"because 32.2 is from clearly dated primary sources"，但实际上 sources 里根本没这条）
- 加 CONFIDENCE 评分：编造数字也自标 10/10（Tavily 至少会自标 3/10）
- 同一错数字 "32.2%" 在 5 变体里出现 8 次——Linkup 对错答案锁死比 Tavily 还牢
- 结论：**Linkup sourcedAnswer 的 answer 字段不可信任何具体数字/日期/引用**。改用 `searchResults` 拿纯 results，自己读 content snippets 综合。
- 详见 advanced `linkup-sourcedanswer-hallucination.md`。

**structured schema 格式**（和 Tavily 相反）：顶层要 `"type": "object"`；property 的 description 可选；dict 或 json.dumps 都能传。

### /fetch

响应只有 `{"markdown": "..."}` 一个字段。别读 title / url / statusCode 等，不存在。

### /research

```python
# 提交
r = requests.post("https://api.linkup.so/v1/research",
    headers={"Authorization": f"Bearer {LINKUP_API_KEY}"},
    json={
        "q": "...",
        "depth": "deep",                   # 服务端 echo 回 "research"
        "outputType": "sourcedAnswer",     # ⚠️ 唯一合法值
        "includeInlineCitations": True,
    })
research_id = r.json()["id"]               # 提交响应只有 {"id": "..."}

# 轮询
r = requests.get(f"https://api.linkup.so/v1/research/{research_id}",
                 headers={"Authorization": f"Bearer {LINKUP_API_KEY}"})
# status: processing | completed | failed  (不是 pending/in_progress)
data = r.json()
answer = data["output"]["answer"]
sources = data["output"]["sources"]        # 元素 {favicon, name, snippet}（没 url）
```

## 中文站抓取分路

| 站类型 | 首选路径 |
|---|---|
| 静态 wiki（zh.wikipedia 等）| Tavily /extract basic |
| JS-heavy 技术站（developer.aliyun 等）| Tavily /extract advanced 或 Linkup /fetch |
| cnblogs / tech.dewu 等博客站 | Linkup /fetch（多数情况下比 Tavily 多几倍内容）|
| csdn | Tavily /extract advanced（basic 和 Linkup 都抓不到）|
| 飞书文档 docs.feishu.cn | Jina reader |
| 知乎专栏 zhuanlan | 三家都抓不到，告诉用户抓不到 |
| B 站文章 / 百度百科 | 不稳定，成功率会漂移，别承诺结果 |

## Apify 速查

**Base:** `https://api.apify.com` · **Auth:** `Authorization: Bearer apify_api_...`

### google-search-scraper（主要用法）

```python
run_input = {
    "queries": "your query here",
    "resultsPerPage": 10,
    "maxPagesPerQuery": 1,
    # 下面这组必须全部显式关掉，不然 $5 预算秒烧
    "aiMode": False,
    "aiModeSearch":     {"enableAiMode": False},
    "perplexitySearch": {"enablePerplexity": False},
    "chatGptSearch":    {"enableChatGpt": False},
    "maximumLeadsEnrichmentRecords": 0,
}
```

**成本：**
- 基础 SERP run = **$0.0055** (actor-start $0.001 + search-page-scraped $0.0045)
- `$5 / $0.0055 ≈ 909 runs/月`
- `aiMode=True` → +$0.2 → **$0.2055/run**，$5 只够 ~24 次
- rpp（resultsPerPage）对成本没影响，1/5/10/50 都是 $0.0055

**返回结构：** 主内容在 `organicResults[]`，每项 `{title, url, displayedUrl, description, emphasizedKeywords, siteLinks, productInfo, type, position}`。
其他顶级字段（基础 15 个）：`#debug, #error, searchQuery, url, hasNextPage, serpProviderCode, resultsTotal, relatedQueries, paidResults, paidProducts, organicResults, suggestedResults, peopleAlsoAsk, customData, htmlSnapshotUrl`。
`aiMode=True` 时额外加 `aiOverview`（Google SERP 标准 AI Overview，Gemini 3 生成的短摘要，默认参数下也免费带）和 `aiModeResult`（对应用户在 Google 搜索页"AI Mode" tab 看到的**完整深度 AI 答案**，Gemini 3 Flash 默认 / Gemini 3 Pro Thinking 可选，这才是触发 $0.2 的那一份）。

### 想用其他 actor

先看 advanced skill 的探测流程。任何新 actor 不要直接跑大任务，先 dry-run 读计费结构。

### 计费判定

运行 actor 前后各读一次 `/v2/users/me/limits.current.monthlyUsageUsd`，等 ≥10s 后 diff 拿真实 delta。别信 run metadata 里的 `usageTotalUsd`（在 per-event actor 上可能为 0）。

## Jina Reader

无鉴权：`https://r.jina.ai/<完整 URL>`

```python
# 纯 markdown
r = requests.get(f"https://r.jina.ai/{url}")
# 响应顶部有 3-5 行元数据（Title/URL Source/Published Time/Markdown Content），
# 按首次空行或者 "Markdown Content:" 标记 strip 拿正文

# JSON
r = requests.get(f"https://r.jina.ai/{url}", headers={"Accept": "application/json"})
```

**Jina 内部会执行 JavaScript**（headless browser 渲染，类似 Linkup renderJs=true），对 SPA / 动态加载的**叙述性正文**一般抓得到，Substack post 的 transcript / UAlberta rate 页的动态数字都能拿到。但对**结构化表格 / 纯数字数据**稳定性不如 Linkup `/fetch renderJs=true`（见 advanced `tavily-extract-depth.md` 的"两种根因"处理策略）。

首次请求偶发 503，带 retry。速率限制不明确，高并发场景让用户申请 Jina API key。

## 参数陷阱清单

这些错一次调用直接废，单独列出来方便 scan：

| 陷阱 | 正确姿势 |
|---|---|
| Linkup 用 `q`，不是 `query` | 传 `query` 返 400 |
| Tavily /research 用 `input`（不是 query）和 `request_id`（不是 rid） | 只传 query 返 422 "Field required: input" |
| Tavily `ultra-fast` 必须连字符 | `ultra_fast` 返 400 |
| Tavily output_schema 顶层不要 type，property 要 description | Linkup 正好相反：顶层要 type，description 可选 |
| Tavily `chunks_per_source` 最多 5 | 传 10 返 400 |
| Linkup includeDomains 给 newsfeed 白名单会塌陷 | 含 apnews/reuters/nytimes/wsj/bloomberg 其中任一就走 Tavily |
| Linkup /research 只能 `outputType: "sourcedAnswer"` | 其他值返 400 |
| Linkup fromDate/toDate 都不严 | 要严格时间窗口走 Tavily topic=news + days |
| Tavily include_answer 是 LLM 合成 prose，不是检索事实 | 默认关；调用方自己读 results[] 综合（详见主 skill /search 参数节）|
| Tavily auto_parameters echo 里字段叫 `search_depth` | `resp["auto_parameters"]["depth"]` 取不到 |
| Tavily /crawl 对非 HTML 源（raw.* / text/plain）返 0 results | 直接走 /extract 或 Jina |
| Tavily /crawl `allow_external` 行为不可预测 | 别传它，走 `select_paths` regex |
| GitHub blob URL 返回 UI chrome | rewrite 到 raw.githubusercontent.com |
| Linkup /fetch 响应只有 markdown 字段 | 别读 title / url / statusCode |
| Apify google-search-scraper 有两层 AI 参数 | 顶级 `aiMode` 和子对象 `aiModeSearch.enableAiMode` 都要显式 False |

## 错误处理

### Tavily

| HTTP | 含义 | 处理 |
|---|---|---|
| 400 | 参数错 | output_schema 问题先查顶层 type 和 description；search_depth 查拼写 |
| 401 | key 失效 | 告诉用户要新 key（按顶部 API_KEYS_BLOCK 规则）|
| 429 | rate limit（ELB 层）| headers 有 `server: awselb/2.0` + `Retry-After: 60`，消息含 `"excessive requests"`；遵守 Retry-After。只 scope 到被限的 endpoint，其他 endpoint 不受影响 |
| 432 | plan limit（应用层）| 消息含 `"exceeds your plan's set usage limit"`。分三种情况，见下 |
| 500 | 服务端错 | 重试 |
| 503 "DNS cache overflow" | 基础设施抖动（不是真 DNS 问题）| 用下面的 retry wrapper |

**432 分支：**
- `/search`/`/extract`/`/map` 拿到 432 → 真 plan limit 了，fallback 到 Linkup
- `/research` 拿到 432 → 可能是 concurrent gate（并发 pending ≥9），也可能是 /research 月度配额耗尽。第一次遇到时 backoff 15-30s retry 一次；如果第二次还是 432，当成配额耗尽 → fallback Linkup /research 或 Linkup `/search outputType=searchResults`。**不要连续重试超过 2 次，会叠触发 429。** 具体机制区分见 advanced skill。

**pro 模型 backoff：** 单次可能跑 7 分钟，backoff 设 120s。

### Linkup

| HTTP | 含义 | 处理 |
|---|---|---|
| 400 | 参数错 | body 的 `error.details` 有具体字段 |
| 401 | key 失效 | 按 API_KEYS_BLOCK 规则 |
| 402 | credits 耗尽 | 查 `/credits/balance` 确认，fallback Tavily/Jina |
| 429 | rate limit 或 credits 耗尽 | 看 message 区分；保守 fallback |
| 5xx（含 503 DNS cache）| 服务端 / 基础设施 | retry wrapper |

### Apify

任何错误先查 `/v2/users/me/limits` 是否超 $5 budget。

### 503 retry（三家通用）

见上方"并行编排模板"小节里的 `req_with_retry()` —— 三家所有端点（POST 和 GET）都可能触发 503 DNS cache，Jina 首次请求也是。

### 通用规则

- 第一次错误 → retry 一次
- 仍然失败且属于"预算/配额耗尽"类 → 切另一家 provider
- 属于"参数/结构不符"类 → 告诉用户原始错误消息，停止重试
- 属于 "skill 规则没覆盖" 类 → **查 search-providers-advanced skill**

## 异步轮询时序

| 任务 | 起始等待 | 间隔 | 最多次数 | 覆盖时长 |
|---|---|---|---|---|
| Tavily /research mini | 5s | 5-6s | 15 | ~90s |
| Tavily /research pro | 15s | 10-15s | 50 | 8-10 分钟 |
| Linkup /research | 10s | 10s | 10 | ~100s |
| Apify runs | 5s | 3-5s | 10 | ~50s |

**注意事项：**
- Tavily /research 在 Free tier 上并发 pending 上限是 9，主动限到 ≤7 留余量
- Tavily /research 的 content 可能非空但 sources=[]，代码别假设 sources 一定有内容
- pro 模型的 input 里不要加输出约束（"只给一句"之类），会把 sources 从 30+ 砍到 3

## 成本追踪基础

**Tavily：**
- `/search` 响应里 `usage.credits` 实时返回（要 `include_usage: true`）
- 其他端点响应不返 usage，按本地累积估：
  - `/extract`：`ceil(成功数/5) × (1 或 2)`
  - `/map`：3 cr/次（保守）
  - `/crawl`：map 成本 + ceil(limit/5) × (1 或 2)
  - `/research`：mini=20 cr，pro=100 cr
- **`/usage` endpoint 延迟跨小时级，不要用它做运行时决策。**想给用户看余额，指引他们看 app.tavily.com 的 dashboard

**Linkup：** `/v1/credits/balance` 实时。每次重要调用前后 diff。

**Apify：** `/v2/users/me/limits.current.monthlyUsageUsd`，等 ≥10s 聚合后读 delta。

**阈值告警：**
- Tavily 本地累积 plan_usage 接近 700 → 提醒用户
- Tavily research_usage 本地累积接近 400 → 主动切 Linkup
- Linkup balance < €0.5 → 切 Tavily
- Apify monthlyUsageUsd > $4 → 停 Apify

## 什么时候去看 search-providers-advanced

主要是这几类情况：

- **没见过的错误消息** / 返回了 skill 里没列的字段结构 → advanced skill 里有已知的 API 漂移记录
- **中文站抓取效果和预期差很多**（尤其是百度百科、知乎这类反爬站）→ advanced 有更细的页类型矩阵和 fallback 顺序
- **想用 google-search-scraper 以外的 Apify actor** → advanced 有新 actor 首次探测的安全流程（不然容易烧钱）
- **Linkup includeDomains 在"不该塌陷"的白名单下塌陷了** → advanced 有塌陷触发的精细规则
- **Tavily /research 反复 432** → advanced 有 concurrent gate vs 月度配额的区分方法
- **成本估算和实际对不上** / Apify `chargedEventCounts` 看起来不对 → advanced 有已知不一致的条件
- **用户引用了旧版规则**（比如"Apify 有 50K SERPs 免费"/"Tavily /research 要 backoff 20 分钟"）→ advanced 有历史撤回清单
- 拿不准的边界情况 → 去翻一下没坏处

## 安全

- keys 尽量从 env 读；fallback 的 key 在 skill 顶部独立块里，要改就改那一个地方
- 不要 log keys，不要复制 key 到消息体或 artifact
- **把这份 skill 打包分发给其他人之前**，把 `API_KEYS_BLOCK` 里的 key 清空或换成占位符——别把自己的 key 随着 skill 发出去
