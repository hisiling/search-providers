# 特定平台抓取的通法

**什么时候读：** 用户想搜的话题在某个特定平台上（不是通用网页搜索），主 skill 的常见平台速查没列这个平台；或者列了但不确定该走速查里的哪条；或者对常见平台需要更详细的落地步骤。

核心原则：**不要盲目走 Google SERP 间接定位**。如果话题明确在某平台（X/Substack/某论坛），直接去那个平台，效率和信息完整度都更高。Google SERP 只是最后兜底。

## 通法决策流程

```
Step 1: 平台识别
  ├─ 主流社媒（X / Reddit / LinkedIn / YouTube / TikTok）→ 大概率有 Apify 专用 actor
  ├─ 聚合论坛（Hacker News / Product Hunt）→ 查有没有公开 API
  ├─ 长文内容平台（Substack / Medium / Ghost / 独立博客）→ 通常无专用 actor，但有 RSS 且 HTML 开放
  ├─ 学术站（arxiv / pubmed / biorxiv / SSRN）→ 有官方 API
  ├─ 官方产品博客（OpenAI / Anthropic / 公司 engineering blog）→ 通常有 RSS
  ├─ 中文社媒（微博 / 小红书 / 即刻 / 知识星球）→ Apify 少数有 actor，反爬严重
  └─ 真冷门（不认识的论坛、闭源 SaaS 社区）→ 跳到 Step 2 走通用

Step 2: 抓取方式优先级（从上往下尝试）
  1. 官方 API / 公开 search endpoint
     - 特征：免费、稳定、结构化 JSON 返回
     - 例：hn.algolia.com API、arxiv.org/api、GitHub search API
  2. RSS / Atom feed
     - 特征：免费、URL 通常可猜（/feed、/rss、/atom.xml、/feed.xml）
     - 适合"看最近发了什么"，不适合关键词搜索
  3. Apify 专用 actor
     - 查 Apify store 有没有、按 apify-new-actor-probe.md 的流程走探测
     - 适合需要结构化数据、关键词搜索、或官方 API 不给的字段
  4. Google site: 搜索 + 具体页抓
     - apify/google-search-scraper 用 `site:<domain> <关键词>`
     - 命中后用 Tavily /extract basic 或 Linkup /fetch 抓正文
     - 最通用但最间接
```

## 几个常见平台的具体路径

### Hacker News

**首选：** HN 的 Algolia API（完全免费、无需 key）

```python
import requests
r = requests.get("https://hn.algolia.com/api/v1/search",
                 params={"query": "GPT-5.5 safety", "tags": "story",
                         "numericFilters": "created_at_i>1713830400"})
# 返回 JSON，每条含 title, url, points, author, created_at, objectID (用于拼完整 URL)
# story URL: https://news.ycombinator.com/item?id={objectID}
```

排序参数 `tags=story`（主帖）/ `tags=comment`（评论）/ `tags=ask_hn`。`numericFilters` 支持 created_at_i / points 等数值过滤。

### Substack 系（含 Lenny's Newsletter、Stratechery 等独立 newsletter）

**✅ 沙箱内实证可达**（2026-04-24）：
- `www.lennysnewsletter.com/feed` 直连 200，返 387KB RSS XML，20 条 `<item>`
- `stratechery.com/feed/` 直连 200
- Tavily `/extract basic` 对 Substack RSS URL 也 work（返 119KB 解析后内容），1 cr

Substack 站点普遍有 RSS feed：`https://<subdomain>.substack.com/feed`（自建域名的如 lennysnewsletter.com 也继承这个 pattern）

**查最近内容：** 直接拉 feed
```python
# Lenny's Newsletter — 直连 requests 即可
r = requests.get("https://www.lennysnewsletter.com/feed", timeout=30,
                 headers={"User-Agent": "Mozilla/5.0"})
# 返回 application/xml，含每篇近期 post 的 title / link / pubDate / description / content:encoded
```

或者直接喂给 Tavily /extract basic 让它解析（1 cr，拿 post 标题列表 + 部分正文）。

**查历史关键词：** Substack 站内搜索有但 API 不公开。两条路：
1. Google site: 搜索
   ```
   apify/google-search-scraper, query: site:lennysnewsletter.com "product management" AI
   ```
2. 拿到具体 URL 后抓正文（见下）

**抓单篇 post 正文（2026-04-24 实测）：**

| 路径 | Lenny's 某 post 实测 chars | 含 transcript? |
|---|---|---|
| Tavily `/extract basic` | 6382 | ❌ 只核心正文 |
| Tavily `/extract advanced` | **6382（同 basic）** | ❌ 同上（SPA URL cache 现象，见 `tavily-extract-depth.md`） |
| **Jina reader** `r.jina.ai/<url>` | **14136** | ✅ 正文 + 播客 transcript |

**选择：**
- 只要文字主体摘要 → Tavily `/extract basic`（1 cr / 5 URLs 便宜）
- 要完整内容含嵌入的 transcript / 音频 inline 内容 → **Jina reader**（免费）

**注意：** Substack 付费墙后的内容三家都抓不到正文，只能拿 preview。如果用户要付费内容，告诉他抓不到。

### X / Twitter

**能力矩阵（2026-04-24 全量实测，含 4 个 actor dry run）：**

| 场景 | 路径 | 成本（实测）| 状态 |
|---|---|---|---|
| 单推正文 | Tavily `/extract advanced` | ~$0.004/URL | ✅ 4K+ chars |
| Quote Tweet（这推 quote 了另一推）| 同上 | 同上 | ✅ 被引用推内容在返回里 |
| **X Article 长文**（`x.com/{user}/status/{id}` 格式但内容是 article）| 同上 | 同上 | ✅ 实测 Dan Koe article 拿到 34K chars |
| **Reply thread**（讨论回复）| **Apify `fastcrawler/tweet-x-twitter-scraper-0-2-1k-pay-per-result-v2`** 用 `conversationIds` 字段 | **$0.0010/25 items 实测** | ✅ 最优 |
| Profile timeline / 关键词搜索 | 同 fastcrawler 的 `searchTerms` / `twitterHandles` 字段 | 类似 | 🟡 未实测但 input schema 支持 |

**Reply scraper 对比（2026-04-24 三个 actor 并测 + kaitoeasyapi 后续补测）：**

| Actor | 单次 run 成本 | 单 tweet 单价 | 字段数 | URL expand | quoted_tweet | article | nested reply | Free plan |
|---|---|---|---|---|---|---|---|---|
| **fastcrawler** | **$0.0010/25** | **$0.00004** | **29** | ✅ `entities.urls` 字段 | ✅ `quoted_tweet` 对象 | ✅ `article` 字段 | ✅ `inReplyToId/Username` | ✅ 正常 |
| kaitoeasyapi | $0.0050/20 | $0.00025（贵 6×）| 30 | 字段存在但样本 0/20 populated | ✅ `quoted_tweet_results` | ❌ | ✅ `reply_to_user_results`（冗余嵌套）| ✅ 正常 |
| `scraper_one/x-post-replies-scraper` | $0.0625/15 | $0.0042（贵 105×）| 15 | ❌ | ❌ | ❌ | ❌（扁平） | ✅ 正常 |
| `apidojo/twitter-scraper-lite` | $0.40/10 | $0.04（demo 空壳）| — | — | — | — | — | ❌ **Demo 陷阱** |

**fastcrawler 碾压 scraper_one**：便宜 **62×** + 字段多 2× + 所有高级字段全有（entities / quoted_tweet / article / communityNote / extendedEntities / reply 树状关系）。

**fastcrawler 推荐用法：**

```python
# ✅ conversationIds 路径（实测稳）：抓 reply thread
input = {
    "conversationIds": ["2047376561205325845"],  # ✅ tested (v3.8 §0.18.11)
    "maxItems": 25,     # ✅ tested; default=10
    "sortBy": "Latest", # 🟡 README-inferred, untested; or "Top" 按互动排
    # 可选 filter（全部 🟡 README-inferred）: onlyReply / minReplies / minLikes / minRetweets / onlyVerifiedUsers
}
```

**⚠️ fastcrawler startUrls 路径有 actor bug**：触发 `KeyError: 'tweets'` at `src/main.py:173`。抓单推 / X Article 用 Tavily /extract advanced 就行，别碰 fastcrawler 的 startUrls。

**fastcrawler 返回字段（29 个）：**
```
type, id, url, twitterUrl, text, source, retweetCount, replyCount, likeCount,
quoteCount, viewCount, createdAt, lang, bookmarkCount,
isReply, inReplyToId, conversationId, inReplyToUserId, inReplyToUsername,
communityNote, author (nested), media, entities, extendedEntities,
card, place, quoted_tweet, retweeted_tweet, article
```

`entities.urls` / `entities.user_mentions` / `entities.hashtags` / `entities.media` 都按 Twitter API 标准结构分类，**t.co 短链在 entities.urls[i].expanded_url 里展开**。

**X Article 实测细节：** Dan Koe 的 `x.com/thedankoe/status/2010751592346030461`（非付费长文）：
- Tavily /extract advanced：34496 chars，100+ 段落，完整 section headers
- Jina reader：31395 chars，114 段落，同等完整
- Tavily 更稳，X Article 直接当 tweet URL 处理即可，不需要特殊 actor

**Demo Mode 陷阱（⚠️ 重要教训，影响面广）：**

**apidojo/twitter-scraper-lite** 在 Apify **free plan** 下返回 `{"demo": true}` 空壳 item，按 abuse-prevention 定价 $0.04/item（paid plan 正常价 $0.0004/item，贵 **100×**）。实测 10 items = $0.40。

必要 signal：actor README 里搜 `"demo mode"` / `"higher pricing"` / `"prevent abuse"` / `"Free users: Limited to N items"` 任一 → 跳过该 actor，见 `apify-new-actor-probe.md` 第 0 步。

### Reddit

**沙箱内直连 Reddit 全废**（403 egress，见 `sandbox-egress-limits.md`）。可用路径：

**✅ 实测可用（2026-04-24）：**

1. **Apify `trudax/reddit-scraper-lite`**（⭐ **唯一拿得到评论的路径**，推荐）
   - startUrls 支持 subreddit-scoped 搜索：`reddit.com/r/{subreddit}/search/?q={query}&restrict_sr=1`
   - 返回 post + comment 混合 items，`dataType` 字段区分（`"post"` vs `"comment"`）
   - 每 item 字段：`title / url / username / body / numberOfComments / upVotes / communityName / createdAt / flair / upVoteRatio` 等
   - 运行时长约 25s（12 items 样本）
   - **真实成本：启动 $0.04（2GB × $0.02）+ 结果数 × $0.004**。10 items = $0.080，不是之前估的 $0.04
   - 见 `apify-new-actor-probe.md` 的 actor 详情

2. **Tavily `/search + include_domains=reddit.com`** — 拿到 post 列表和 OP 正文，**抓不到评论**；且 `time_range=y` 会让 rank 漂向更活跃 subreddit 而不 scope 到目标（搜 r/uAlberta 命中 r/alberta/r/Calgary）

3. **Tavily `/extract advanced` 单 thread URL** — 只抓 OP 正文，archived 帖完全抓不到

**🟡 仅非沙箱环境可用：** Reddit JSON endpoint（`url + .json`）——沙箱内 `403 Blocked by egress policy`；本地 / CI 跑：

```python
# 仅在非沙箱环境可用
r = requests.get("https://www.reddit.com/r/MachineLearning/comments/xxxxxx.json",
                 headers={"User-Agent": "Mozilla/5.0"})
# 需要 User-Agent；列表/搜索：/r/<sub>/search.json?q=<keywords>&restrict_sr=1
```

### 独立博客 / WordPress / Ghost / 自建网站

套路化：
1. 先猜 RSS：`/feed`、`/rss`、`/atom.xml`、`/feed.xml`、`/?feed=rss2` 挨个试
2. 有就用 RSS 拉近期
3. 没 RSS 或要全站关键词搜 → Google site: 搜索
4. 具体文章正文 → Linkup /fetch renderJs=false 最便宜，失败升 renderJs=true

### 中文社媒（微博 / 小红书 / 知乎 / B 站 / 即刻）

- **微博**：Apify 可能有 weibo scraper，效果视 actor 而定；反爬严重
- **小红书**：Apify 有 xiaohongshu scraper，需付费 actor；或用带登录态的浏览器方案（skill 不覆盖）
- **知乎**：三家都抓不到（参考 chinese-sites-matrix.md）
- **B 站文章**：Tavily advanced 偶尔能抓，不稳定
- **即刻 / 知识星球**：闭源/登录态，基本抓不到公开内容

中文社媒整体不可靠，如果用户要查中文圈讨论，**优先从中文专业媒体/博客侧面抓**（量子位、机器之心、知乎专栏的搜索结果），不要硬怼平台。

## 判断是否有 RSS 的启发式

大多数 CMS（WordPress / Ghost / Substack / Medium 的作者页）都自动生成 RSS。**默认假设存在**，按上面的 URL 模式挨个 HEAD 请求，有 200 且 Content-Type 含 xml/rss 就用。

例外：
- 纯 SPA 站（Next.js / SvelteKit 手写的）通常没 RSS
- 封闭平台（X、LinkedIn、知乎）不提供 RSS
- 付费 SaaS CMS 可能把 RSS 锁后门

## 找 Apify actor 的方法

不知道某平台有没有 Apify actor：

```python
# 搜 Apify store
r = requests.get("https://api.apify.com/v2/store",
                 params={"search": "substack", "limit": 20},
                 headers={"Authorization": f"Bearer {APIFY_TOKEN}"})
# 返回相关 actor 列表，每个含 name / title / description / stats.totalRuns / userFullName
```

看几个维度判断质量：
- `stats.totalRuns` 高（几千+）→ 有人在用
- `userFullName` 是 "Apify" 或 "Apidojo" 等知名 publisher → 相对靠谱
- `description` 里明确说明支持的功能
- `pricingInfos` 最新条目的单价看着合理

选好 actor 后**必须**按 `apify-new-actor-probe.md` 的流程走探测再跑生产。

## 决策流程的判断顺序小抄

1. **先问"这是哪个平台"** — 识别平台比识别 query 重要
2. **再问"这平台有 API / RSS 吗"** — 免费免 key 的永远最优
3. **再问"Apify store 有专门 actor 吗"** — 适合要结构化/关键词搜索
4. **都没有才走 Google `site:` 兜底** — 间接但通用

## 相关

- `apify-new-actor-probe.md` — 选好 Apify actor 后的首次使用流程
- `chinese-sites-matrix.md` — 中文站抓取的已知矩阵
