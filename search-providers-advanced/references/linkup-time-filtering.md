# Linkup 时间过滤（`fromDate` / `toDate`）不可靠

**什么时候读：** 给 Linkup `/search` 或 `/research` 传了 `fromDate`/`toDate`，返回结果里仍然出现明显超出时间窗口的内容；或者需要严格时间边界过滤。

## 核心事实

**`fromDate` 和 `toDate` 不管是单独用还是组合用，都不严格。**

## 实测跨窗口例子

### 单独用 `toDate`

| 设置 | 返回的违规例 |
|---|---|
| `toDate=2020-01-01 + covid pandemic` | 凑巧像严格（2020 前 covid 内容本就少，没法验证）|
| `toDate=2015-01-01 + iPhone 6 review` | 20 条看似都在窗口内（无法验证）|
| `toDate=2010-01-01 + obama election` | 返 "Obama re-election"（2012 内容，URL 含 `/2012/06/`）|
| `toDate=2000-01-01 + Y2K bug` | 返 "Y2K-Type Bug Hits NYC 20 Years After Y2K"（2020 内容）|
| `toDate=2023-06-30 + gpt-4 release` | 全是 GPT-4 相关（2023-03 发布），看似严格但边界运气 |

### 组合 `fromDate + toDate`

| 窗口 + query | 跨窗口违规 |
|---|---|
| `2015-2020 + obama election` | 返 "Obama Won 2008 Election" YouTube（2008 年）|
| `2021-2023 + gpt-4 release` | 全是 2023 相关，看似严格 |
| `2000-2005 + google launch` | 多是通用 timeline 页，部分 2003 年可验证 |
| `2018-2019 + covid pandemic` | 返 Wikipedia "COVID-19 pandemic"（始于 2020）+ "COVID Pandemic Deaths"（2020+）|
| `2024-2025 + trump election` | 返 "Trump's 2026 midterm strategy Reuters"（2026）|

5 条组合测试里至少 3 条有明显跨窗口内容。

## 规律（或者说"没规律"）

严格性 ≈ `query 性质 × 日期远近` 的联合函数。不是简单的时间过滤器。具体：
- query 的主题是不是带"唯一时间点"（比如某产品发布日）
- 要求的窗口离现在有多远
- 主题在该窗口真的有多少内容

没法预先判断"这次会不会严格"。

## 推荐处置

### 要严格时间窗口 → Tavily

```python
{
    "query": "...",
    "topic": "news",
    "days": 7,        # 过去 7 天
    # 或 time_range: "d" | "w" | "m" | "y"
    # 或 start_date: "2024-01-01" + end_date: "2024-12-31"
}
```

Tavily 的 `topic=news + days=N` 实测 5/5 结果都在窗口内。Tavily 的 `time_range` 在所有 topic 下都能用，`start_date`/`end_date` 也有效。

### 必须用 Linkup 时间过滤时

事后对每条 source 做二次过滤：
```python
results = linkup_search(..., fromDate="...", toDate="...")
filtered = [
    r for r in results
    if extract_date_from_source(r) in desired_window
]
```

source 里没有 `published_date` 字段（`/search sourcedAnswer` 的 `sources[]` 只有 `{name, url, favicon, snippet}`），要从 `url` 路径（`/2012/06/`）或 `content` 正文里抓日期。

## 相关

- `historical-retractions.md` — 早期说过 "Linkup toDate 较严" 是错的
