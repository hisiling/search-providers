# 中文站抓取完整矩阵

**什么时候读：** 抓中文站失败、内容质量差、或者不确定某个中文站最佳路径。主 skill 的简化表不够用时看这份。

## 完整站点矩阵

| 站 | Tavily /extract basic | Tavily /extract advanced | Linkup /fetch | Jina | 推荐 |
|---|---|---|---|---|---|
| zh.wikipedia.org ⚠️ | 完整（~125K chars）| 完整 | 完整（~115K）| - | **Tavily 或 Linkup**（不要直 requests / 不要 Jina 试抓，沙箱内 `zh.wikipedia.org/*` 直连返 403 Blocked by egress，详见 `sandbox-egress-limits.md`；但 Tavily/Linkup 从外部抓不受影响）|
| developer.aliyun.com | 少（~2K）| 多（~44K）| 多（~11K）| - | advanced 或 Linkup |
| cnblogs.com 博客园 | 中等（~3K）| - | 多（~10K）| 有效 | Linkup |
| tech.dewu.com | 中等（~15K）| - | 多（~24K）| 有效 | Linkup |
| aws.amazon.com 中文 | 中等（~7K）| - | 多（~18K）| - | Linkup |
| csdn.net | 失败 | **完整**（~127K）| 失败 | - | **只有 advanced** |
| jianshu.com | 失败 | 少（~700 chars）| 失败 | - | advanced 或放弃 |
| docs.feishu.cn 飞书 | failed | - | 只返 menu（~5K）| **有效**（~7K）| **Jina** |
| 知乎专栏 zhuanlan.zhihu.com | failed | failed | 400 FETCH_ERROR（renderJs=true 也不行）| 200 响应但内容 `"Target URL returned error 403: Forbidden"` | **全路径封死**，见下 |
| 知乎问答 zhihu.com/question | failed | failed | failed | 403 | 同上 |
| B 站文章 bilibili.com/read | failed | - | 短（~700）| - | 不要承诺结果 |
| 百度百科 baike.baidu.com | **漂移**（971 / failed 都见过）| - | 400 / timeout | **漂移剧烈**（21K 和 627 都见过）| 不可靠，失败立即告诉用户 |
| 人民网 / 新华网主页 | 拿到的是 nav menu | - | 同 | - | 找具体文章 URL 再抓 |

## 推荐的 fallback 顺序

```
中文站单 URL 抓取
  │
  ├─ 尝试 1: Linkup /fetch renderJs=false  (€0.001)
  │    成功 && content > 2000 chars → 返回
  │
  ├─ 尝试 2: Tavily /extract advanced  (1-2 cr)
  │    成功 → 返回
  │
  ├─ 尝试 3: Linkup /fetch renderJs=true  (€0.005)
  │    成功 → 返回
  │
  ├─ 尝试 4: Jina r.jina.ai/<URL>  (免费)
  │    成功 → 返回
  │
  └─ 全失败 → 告诉用户这个站抓不到
```

**反爬严重的站（知乎、百度百科）**可以 skip 尝试 1，直接问用户：
> "这个站可能抓不到，要不换个源？"

### 知乎的全路径封死细节（2026-04-24 实测）

测同一 zhihu 专栏 URL 跨 5 条路径 + Apify store 搜索，**全部失败**：

| 路径 | 失败模式 |
|---|---|
| Tavily `/extract basic` | `"Failed to fetch url"` |
| Tavily `/extract advanced` | 同上（advanced 不救）|
| Linkup `/fetch` **renderJs=true** | 400 `FETCH_ERROR`（JS 渲染也救不了）|
| Jina reader | **200 响应 + body 里 `"Target URL returned error 403: Forbidden"`**——zhihu 主动封 Jina 的 fetcher IP |
| 直连 `requests.get()` | 沙箱 egress 503 DNS cache overflow（沙箱不可达）|
| **Apify store 搜 "zhihu" / "知乎"** | **3 个 unrelated 结果（airbnb/youtube shorts/robots.txt），无 zhihu 专用 scraper** |

结论：**zhihu 在程序化抓取场景下完全封死**。反爬策略明确——封 Tavily/Linkup/Jina 的 datacenter IP 池、主动 403 Forbidden 响应。这不是"换家 provider 就行"的问题，而是"用户端真实浏览器才能访问"。

**处理：** Tavily /search 结果里出现 zhihu 链接时，**不要 follow 抓取**。直接告诉用户"该链接来自知乎，程序化抓不到，你自己点进去看"。

## 中文 query 做 sourced answer

- **中文 query + 要本土源** → Linkup `/search outputType=searchResults`（读 results[] 自己综合，不用 sourcedAnswer——见 `linkup-sourcedanswer-hallucination.md`）
- **中文 query + 想要英文权威源（学术类）** → query 末尾拼
  ```
  English-language sources only. Prioritize peer-reviewed journals.
  ```
  能把本土 SEO 站从 4/5 翻到 0/5，结果大多来自 arxiv / pmc / 官方 journal

## 站点行为的时间漂移

百度百科这类站的抓取成功率会随时间剧烈变化——一段时间 Jina 能抓 21K chars，换个月只有 627 chars。原因可能是：
- 站自身反爬策略更新
- Tavily / Linkup / Jina 后端对该站的适配更新
- 站内容本身重构

**skill 对这类站不承诺结果，单次失败立即告诉用户。** 不要写"reliable"、"一定能抓到"这种话。

## 相关

- `tavily-extract-depth.md` — 为什么 csdn 只有 advanced 能抓、其他多数站 basic 就够
- `api-drift-response.md` — 如果主流站（zh.wiki 等）突然抓不到，可能是 API 侧变了
