# Linkup `includeDomains` 塌陷的精细规则

**什么时候读：** Linkup `/search` 传了 `includeDomains` 白名单，结果 20 条 results 里 18-20 条都来自同一个域名，而且相关性很差（和 query 无关的文章）。或者想精确判断某个白名单组合"该不该走 Tavily"。

主 skill 给了保守规则："白名单含 apnews/reuters/nytimes/wsj/bloomberg 任一 → 走 Tavily"。下面是细化版本，想在能用 Linkup 的情况下尽量用（省 Tavily credits 时有用）。

## 触发条件

塌陷 ≈ **query 新闻性 × 白名单 newsfeed 比例** 的联合现象。精确触发条件是两者同时满足：

**维度 1：query 是 news-like**
- 含时效/突发词：news, latest, breaking, today, yesterday, this week, this month
- 明确的地缘政治或突发事件名
- 月份 + 年份（"April 2026"）
- 政策 / 监管类话题（"AI regulation"、"federal reserve"、"climate change policy"）

**维度 2：白名单里硬 newsfeed 类占比 ≥ 50%**

两个都满足时塌陷。**静态/科学类 query（比如 `photosynthesis`）+ 同样的 newsfeed 白名单下不塌陷**——实测同白名单 `[reuters, apnews, nytimes, washingtonpost]`，`photosynthesis` 分布正常（12/4/4），`AI regulation` / `federal reserve` / `climate change policy` 全部 20/20 apnews。

**硬 newsfeed 类：**
- apnews, reuters, nytimes, **washingtonpost**（注意不是 `wapo.com`——那不是真域名）, wsj, bloomberg, ft, cnn
- techcrunch, theverge, wired
- 各语言/国家的主要对等站可能也触发（比如 bbc.com/news 具体路径 vs bbc.com 主站行为可能不同，bbc.com 主站不触发）

**非硬 newsfeed 类（安全）：**
- Broadcast: bbc.com, npr.org, theguardian.com, pbs.org
- 学术: nature.com, science.org, cell.com, arxiv.org, pmc.ncbi.nlm.nih.gov, *.edu, *.gov
- 其他: wikipedia.org, stackoverflow.com, medium.com, linkedin.com 等

## 塌陷效果

触发时：
- 常见的分布是 20/20 结果全部来自白名单里**最活跃的那个 newsfeed**（通常是 apnews.com），和 ordering 无关
- query 匹配能力严重退化，相关性从正常的 15-20/20 跌到 0-15/20

单个硬 newsfeed 域名（白名单只有 `[reuters]`）也算 100% newsfeed，照样塌陷。

## 判定规则

```
白名单组成
  ├─ 硬 newsfeed 比例 ≥ 50% → Tavily include_domains（稳）
  ├─ 硬 newsfeed 比例 < 50%（例: [reuters, bbc, npr, guardian]）→ Linkup 可用
  └─ 完全不含硬 newsfeed → Linkup 可用
```

**保守规则（主 skill 用的）：** 白名单含任一硬 newsfeed 就走 Tavily。会让 "3/4 broadcast + 1 reuters" 这种能在 Linkup 工作的组合也走 Tavily，但不会出错。

**精细规则（省 Tavily credits 用）：** 数比例，< 50% 就大胆走 Linkup。

## "news-like query" 的额外判定

即使白名单本身看起来 OK，query 本身是 news-like 时也可能触发塌陷：

**news-like query 信号：**
- 含词：news, latest, breaking, today, yesterday, this week, this month
- 月份 + 年份（"April 2026"）
- 明确的地缘政治或突发事件名

**保守规则：** news-like query + 任一硬 newsfeed 白名单 → Tavily。

## 推测的内部机制

Linkup 在 news-like 条件下可能走一条"抓 newsfeed" 路径，该路径优先命中白名单里最活跃的新闻社 feed。这条路径 query 匹配能力差，所以相关性低。这是推测、不是定论——如果以后观察到不一样的塌陷模式（比如塌陷到非最活跃的域名），这个推测就错。

## 相关

- `historical-retractions.md` — 早期规则说 "Linkup includeDomains 总是塌陷到列表第一域名"是错的，目标是最活跃 newsfeed 而不是首位
