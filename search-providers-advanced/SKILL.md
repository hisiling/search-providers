---
name: search-providers-advanced
description: "当 search-providers skill 遇到没覆盖或反常的情况时读这份——API 返回的错误消息或结构和主 skill 描述对不上、中文站抓取效果异常、想用 google-search-scraper 以外的 Apify actor、Linkup includeDomains 意外塌陷、Tavily /research 反复 432、成本和实际不匹配、用户引用和主 skill 冲突的旧规则。日常搜索路由不读这份，读 search-providers。"
---

# Search Providers — 疑难杂症手册

search-providers 的姊妹 skill，收日常不常撞但踩一次就浪费预算或搞错结论的情况。

这个 SKILL.md 本身只做**导航 + 通用应对姿态**，具体某类问题的机制和处置在 `references/` 下对应文件里。遇到某个症状，查下面的表，`view` 对应的 ref 文件。不要一次性把所有 ref 都读了，只读匹配的那一个（每份都不大）。

这份 skill 还在磨合，规则和实际 API 行为不符的时候告诉用户一下、按实际为准，别死守 skill。

## 按症状找参考

| 症状 | 读哪个文件 |
|---|---|
| Tavily `/research` 返 432，想区分 concurrent gate / 月度配额 / 和 429 误判 | `references/tavily-research-432.md` |
| Linkup `includeDomains` 白名单返回全塌陷到一个域名，相关性异常低 | `references/linkup-includedomains-collapse.md` |
| Tavily `/extract` basic 返回内容偏少，想判断要不要升 advanced | `references/tavily-extract-depth.md` |
| 抓中文站失败或内容质量差（百度百科/知乎/B 站/飞书/csdn 等）| `references/chinese-sites-matrix.md` |
| 想用 `apify/google-search-scraper` 以外的 Apify actor，怕意外烧预算 | `references/apify-new-actor-probe.md` |
| 话题在特定平台（Substack / Lenny's Newsletter / 独立博客 / 小众论坛 / 中文社媒等），主 skill 速查没覆盖或需要细节 | `references/platform-specific-scraping.md` |
| 直连某站返 403 `Blocked by egress policy`、TCP 超时、或某域名诡异地抓不到（Reddit JSON / NYT / 某些社媒）| `references/sandbox-egress-limits.md` |
| 直连某域名返 `403 Blocked by egress policy` / TCP 超时 / 异常 403；怀疑沙箱黑名单 | `references/sandbox-egress-limits.md` |
| Tavily `/crawl` 返回奇怪的 URL 集合或 0 结果；抓 GitHub 仓库 | `references/tavily-crawl-quirks.md` |
| 想省 credits，用 `/search` 替代"search + 多次 /extract"；`chunks_per_source` 报错 | `references/tavily-search-free-addons.md` |
| 想用 Tavily `include_answer` 或 Linkup `sourcedAnswer` 的 answer 字段 | ⚠️ 两个都默认关；见 `tavily-search-free-addons.md` 和 `linkup-sourcedanswer-hallucination.md` |
| Linkup `fromDate` / `toDate` 似乎没生效，需要严格时间窗口 | `references/linkup-time-filtering.md` |
| Linkup deep 返回 SEO 垃圾而不是权威源，想知道 peer-reviewed 指令的效果 | `references/linkup-peer-reviewed-instruction.md` |
| Tavily `country` 参数效果不稳定，不确定什么时候传 | `references/tavily-country-param.md` |
| Linkup `/research` 轮询拿不到 answer/sources，响应结构和预期不符 | `references/linkup-research-response.md` |
| Tavily `/map` 成本预估不准 | `references/tavily-map-cost.md` |
| 用户问"这个规则准吗"/想知道 skill 里哪些是推断哪些是实测 | `references/unresolved-items.md` |
| 用户引用和 skill 冲突的旧规则（"Apify 50K SERPs 免费"之类）| `references/historical-retractions.md` |
| 想判断某域名是否可直连 / 想加一条直连白名单 / `check_allowlist.sh` 返 `error` 想排查 | `references/sandbox-allowlist.md`（日常不 read，主 skill 通过 `scripts/check_allowlist.sh` 自动 grep 消费）|
| API 返回字段名/结构/错误消息和 skill 描述不符 | `references/api-drift-response.md` |

**不确定具体匹配哪个？** 挑最接近的一项读。读完如果判定不对，再读另一个（每份都是几十行，代价不高）。实在判断不出来，直接把 API 响应给用户看让他决定。

## 通用应对姿态（不看 ref 也该这么做）

### 遇到反常情况时

1. **先把 API 实际返回的 response 给用户看**（脱敏 key），让他判断是 API 变了还是 skill 规则不对
2. **不要按 skill 的旧字段强行解析**——会抛异常或拿到空值，还不如直接让用户看原始响应
3. **不要连续重试超过 2 次**——很多错误（比如 Tavily 432）第一次可能是暂态，第二次还错就八成不是暂态了，继续重试只会叠触发 rate limit
4. **遇到预算/配额类错误**（402 / 432 plan limit / monthlyUsageUsd 超阈值）立即切另一家 provider，不反复撞

### 修订 skill 的协议

用户确认某条规则过时或错了之后，修改流程：

- 定位到 `references/` 下对应文件（不要改这份 SKILL.md，除非是加新 ref 文件或改导航表）
- 用 `str_replace` 改具体条目，标注用户确认日期（`user-confirmed YYYY-MM-DD`）
- 如果是跨多 ref 的变化（比如某家 provider 整体改版），逐个文件改，别一次性大改
- 实锤标准：**跨 ≥2 样本、可复现**。单次偶发不足以改 skill
- 改完告诉用户改了哪些地方，让他确认

### 什么时候回主 skill

几乎所有日常操作都回 `search-providers`。这份 skill 只是处理边界：

- 主 skill 说"fallback"但想搞清楚哪种 fallback 才对
- API 响应和主 skill 描述对不上
- 想用主 skill 没列的 endpoint / actor / 参数组合
- 中文站抓取、白名单塌陷、复杂时间过滤等具体机制

排障拿到答案就回主 skill 继续执行，不要在 advanced 里停留做日常调用。

## 关于 references/ 的管理

ref 文件按症状命名，一份文件一个独立主题。新增一类疑难时：

- 创建 `references/<短描述>.md`
- 在 SKILL.md 上面的"按症状找参考"表里加一行
- 文件开头格式：标题 + "**什么时候读：**" 一句话 + 正文 + 可选"## 相关"（指其他 ref）

保持每份 ref 30-120 行。超过 120 行考虑拆两份。
