# Apify 新 Actor 首次使用的安全探测流程

**什么时候读：** 想用 `apify/google-search-scraper` 以外的 Apify actor（比如 Reddit / TikTok / 其他爬虫），不知道它的计费模式、可能的费用、或者怕默认参数触发 premium event 烧预算。

主 skill 只讲了 google-search-scraper。任何新 actor 首次使用前都应该走下面的流程，不然一次 run 可能烧几十 cents 甚至更多（premium event 单价 $0.1-$0.2）。

## ⚠️ 第 0 步（新增）：Free Plan Demo Mode 检查

**背景：** 一些热门商业 actor（尤其是流量第一梯队的）对 Apify **free plan** 用户**不返回真数据**——而是返回 demo 壳子，同时按 "abuse-prevention" 定价（比 paid plan 贵 **100×**）。

**实锤案例（2026-04-24）：** `apidojo/twitter-scraper-lite` free plan dry run
- 请求 25 items，返回 10 个 `{"demo": true}` 空壳
- Cost: **$0.40**（paid plan 正常价应该 $0.004）
- chargedEventCounts: `dataset-item-tier-one: 10` 按单条 $0.04 计费

**首次使用前必扫 README：** 拉 `/v2/acts/{slug}/builds/default` 的 `readme` 字段，grep 以下关键字：

```python
bad_markers = ["demo mode", "demo data", "demo output", "demo result",
               "placeholder", "higher pricing", "prevent abuse",
               "free users limited", "free plan is", "free users: limited to"]
```

命中任何一个 → **换 actor**。

**已知有 Demo Mode 的 actor：**
- `apidojo/twitter-scraper-lite` ⚠️
- `apidojo/tweet-scraper`（README 明写 "Free users: Limited to 10 items with higher pricing"）

**已知 free plan 正常（给真数据，仅 rate-limit）的 actor：**
- `scraper_one/x-post-replies-scraper` ✅（实测 15 items = $0.0625 真数据；字段精简，$0.0042/tweet 贵 100x，已降为备用）
- **`fastcrawler/tweet-x-twitter-scraper-0-2-1k-pay-per-result-v2` ✅（实测 25 items = $0.0010 真数据；29 字段含 entities/quoted_tweet/article/communityNote）— X reply 首选**
  - 单价 $0.00004/tweet（title 写 $0.2/1K 实测 free plan $0.04/1K，便宜 5×）
  - ⚠️ 注意：`startUrls` 路径有 actor bug（`KeyError: 'tweets'`），只用 `conversationIds` / `searchTerms` / `twitterHandles`
- `kaitoeasyapi/twitter-x-data-tweet-scraper-pay-per-result-cheapest` ✅（实测 20 items = $0.0050 真数据；30 字段与 fastcrawler 基本等价，但贵 6×）
  - 单价 $0.00025/tweet（title 写 $0.25/1K 精确匹配）
  - 备用，**除非需要 Twitter advanced search 语法过滤**（`min_replies`/`-min_replies`/date range/geotag/filter:verified 等 48 个 input field）否则不如 fastcrawler
- `trudax/reddit-scraper-lite` ✅（实测 8 items = $0.072 真数据）
- `apify/google-search-scraper` ✅（实测 ~$0.0055/run 真 SERP）

## 探测流程

```python
APIFY_API = "https://api.apify.com/v2"
H = {"Authorization": f"Bearer {APIFY_TOKEN}"}

# Step 1: 拿当前用户的 tier（价格随 tier 变动 2-67 倍）
me = requests.get(f"{APIFY_API}/users/me", headers=H).json()
user_tier = me["data"]["plan"]["tier"]
# 可能值: "FREE" | "BRONZE" | "SILVER" | "GOLD" | "PLATINUM" | "DIAMOND"

# Step 2: 拿 actor 最新 pricing
actor_id = "owner~actor-name"   # URL encoding: owner/name → owner~name
pricing_resp = requests.get(f"{APIFY_API}/acts/{actor_id}", headers=H).json()
latest_pricing = pricing_resp["data"]["pricingInfos"][-1]  # 最新条目

# Step 3: 根据 pricingModel 分支
model = latest_pricing["pricingModel"]
```

`pricingModel` 可能的值：
- `"PAY_PER_EVENT"` — 按事件计费（google-search-scraper 是这种）
- `"PAY_PER_DATASET_ITEM"` — 按结果条目
- `"FLAT_PRICE_PER_MONTH"` — 月度 flat fee
- CU-based（老模式，通常 `pricingModel` 字段不是上面任一）— 按 ACTOR_COMPUTE_UNITS

```python
# Step 4: 如果是 PAY_PER_EVENT，扫一遍所有 event 单价
if model == "PAY_PER_EVENT":
    events = latest_pricing["pricingPerEvent"]["actorChargeEvents"]
    for ev_name, ev in events.items():
        price = ev["eventTieredPricingUsd"][user_tier]["tieredEventPriceUsd"]
        if price >= 0.1:
            # premium event — actor input 里默认把触发此 event 的参数禁掉
            print(f"⚠️ PREMIUM: {ev_name} = ${price}")
        else:
            print(f"   {ev_name} = ${price}")

# Step 5: 小规模 dry run
before_resp = requests.get(f"{APIFY_API}/users/me/limits", headers=H).json()
before = before_resp["data"]["current"]["monthlyUsageUsd"]

# 用最小 input 异步启动
r = requests.post(f"{APIFY_API}/acts/{actor_id}/runs", headers=H,
                   json={"maxItems": 1})   # 或对应 actor 的最小量参数
run_id = r.json()["data"]["id"]

# 等 run 完成 + 聚合时间
import time
# poll run 状态直到 SUCCEEDED...
time.sleep(15)   # delta 在 ≥10s 后才稳定

# Step 6: 读真实 delta
after_resp = requests.get(f"{APIFY_API}/users/me/limits", headers=H).json()
after = after_resp["data"]["current"]["monthlyUsageUsd"]
actual_cost = after - before   # 这是单次真实花费

# Step 7: 读 chargedEventCounts 判计费模式（只作模式判定，不做金额归因）
run = requests.get(f"{APIFY_API}/actor-runs/{run_id}", headers=H).json()
cec = run["data"].get("chargedEventCounts")
# cec == None → CU-based
# cec == dict → per-event
```

## Apify 计费里容易踩的坑

### ① `apifyMarginPercentage: 0.2` 不加到用户价

这个 20% 是 Apify 从 actor 开发者那里抽成，**不加到用户价格**。用户实付 = `eventTieredPricingUsd[tier].tieredEventPriceUsd` 本身，别乘 1.2。

### ② `chargedEventCounts` 和真实 delta **条件性**不一致

同一个 actor 不同参数下：
- rpp=1 时 `chargedEventCounts` 和 delta 对得上
- rpp=5 或 rpp=10 时可能对不上（event counts 少算一项）

**金额归因只信 `monthlyUsageUsd` 前后 delta**（等 ≥10s 聚合）。event counts 只作预估和计费模式判定。

### ③ `platformUsageBillingModel` 字段语义不明

实测：
- `apify/hello-world` = "USER" + chargedEventCounts=None → CU-based
- `apify/website-content-crawler` = "USER" + chargedEventCounts=None → CU-based
- `apify/google-search-scraper` = "DEVELOPER" + chargedEventCounts=dict → per-event

前两个都是 "USER" 但都是 CU-based，说明这个字段不能用来判路由。**改用 `chargedEventCounts` 是 None 还是 dict 判断模式。**

### ④ `usageTotalUsd` 在 per-event actor 上可能为 0

别信这个字段。

### ⑤ pricing 会改版

历史上发生过：`apify/google-search-scraper` 某个日期改版成 PAY_PER_EVENT，改前 "rpp=5 免费" 之类的规则全部失效。**每次使用前读一次最新 pricingInfos**，不要相信 skill 里硬编码的价格（可能已过时）。

## 已知 actor 计费记录

| Actor | 模式 | 单次成本 | 备注 |
|---|---|---|---|
| `apify/google-search-scraper` | PAY_PER_EVENT | FREE tier $0.0055（基础）/ $0.2055（aiMode=True）| rpp 对成本无影响 |
| `apify/website-content-crawler` | CU-based | ~$0.117 / 2 页 | 贵，优先 Tavily /crawl |
| `apify/hello-world` | CU-based | < $0.0001 | 连通性测试用 |

**未测 actor（skill 提到但没实证过，别按经验猜成本）：**

| Actor | 类型猜测 | 状态 |
|---|---|---|
| `trudax/reddit-scraper-lite` | Reddit 帖子/评论/搜索 | **实测 ✅**（2026-04-24）：PAY_PER_EVENT，两个事件：`actor-start-gb` **$0.020/GB**（默认 memory 2GB，即每次启动固定 **$0.040**）+ `result` **$0.004/条**。真实成本公式：**启动 $0.04 + 条数 × $0.004**。样本：12 items run = $0.088（$0.04 + 12×$0.004）。2.8M total runs 活跃 actor。startUrls 接受 `reddit.com/r/{sub}/search/?q=...&restrict_sr=1` 格式做 subreddit-scoped 搜索。返回混合 `dataType=post` 和 `dataType=comment` 的 item，含 title/url/username/body/numberOfComments/upVotes/communityName/createdAt 等完整字段 |
| `clockworks/tiktok-scraper` | TikTok | **未测** |
| 其他社媒 scraper | X / LinkedIn / YouTube 等 | **未测**，Apify store 搜索选择 |

**⚠️ 关于 X/Twitter：** 沙箱 smoke test 实证 `x.com` 和 `twitter.com` **可直连 GET**（HEAD 会被拒但 GET 200）。单推 URL 场景用 Tavily /extract advanced 抓正文 4820+ chars 足矣（v3.8 §0.12.4），**不必上 Apify Twitter scraper**。仅在需要 profile timeline / 搜索 / 批量的场景才考虑 Apify。

上面没列的 actor **都按本文 § 5.1 探测流程走**，别按经验猜。

## Apify 账户常量

`GET /v2/users/me/limits` 返回的 `plan` 字段里：
- `maxConcurrentActorJobs = 25`（**字段名是 ActorJobs 不是 ActorRuns**——Apify doc 和代码里两个命名都见过，但 API 响应字段是 Jobs）
- `maxMonthlyUsageUsd = 5`（FREE tier 硬上限）

## Apify SERP Proxy（可用性未最终确认）

`GET /v2/users/me.data.proxy.groups` 返回：
- `BUYPROXIES94952 availableCount=5`
- `GOOGLE_SERP availableCount=0`
- `RESIDENTIAL availableCount=0`

`availableCount: 0` 具体含义不明（可能是本月剩余、可能 FREE tier 不含）。**skill 里不依赖 SERP Proxy，统一用 `apify/google-search-scraper` actor 做 Google SERP。**

如果用户想测 SERP Proxy：

```python
# 注意：proxy password 不是 API token
me = requests.get(f"{APIFY_API}/users/me", headers=H).json()
pw = me["data"]["proxy"]["password"]   # 格式 apify_proxy_XXXX

proxies = {
    "http":  f"http://groups-GOOGLE_SERP:{pw}@proxy.apify.com:8000",
    "https": f"http://groups-GOOGLE_SERP:{pw}@proxy.apify.com:8000",
}
r = requests.get("http://www.google.com/search?q=test", proxies=proxies, timeout=30)
# 失败（timeout / ProxyError）就退回 actor 路径
```

## 相关

- `historical-retractions.md` — Apify 相关的历史错误规则（"50K SERPs 免费"、"margin × 1.2" 等）
- `api-drift-response.md` — 如果 pricing schema 字段名变了（比如 `pricingPerEvent` 改名），按漂移应对流程
