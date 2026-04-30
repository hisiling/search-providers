# search-skill

Two Claude Code skills wrapping Tavily / Linkup / Apify / Jina to replace the native `web_search` and `web_fetch` tools (which are restricted in sandbox).

## [`search-providers/`](search-providers/SKILL.md)

> 使用 Tavily / Linkup / Apify / Jina 这四家 API 做搜索和 URL 抓取，替代原生 web_search 和 web_fetch（原生版本在沙箱里有额外限制）。触发场景：用户要搜网页、抓 URL 正文、做带引用的 answer、多步骤网络检索 / 需要跨 provider 交叉验证的查询、Google SERP、中文站抓取；或明确点名 Tavily/Linkup/Apify/Jina 其中一家。在原生搜索被沙箱限制挡住时也该用这个。⚠️ 用户明确调用平台 Deep Research 功能（在聊天界面打开 Deep Research 模式或明确说 "用 deep research" / "用深度研究功能"）时不要抢占，让平台的 Deep Research agent 接管。

## [`search-providers-advanced/`](search-providers-advanced/SKILL.md)

> 当 search-providers skill 遇到没覆盖或反常的情况时读这份——API 返回的错误消息或结构和主 skill 描述对不上、中文站抓取效果异常、想用 google-search-scraper 以外的 Apify actor、Linkup includeDomains 意外塌陷、Tavily /research 反复 432、成本和实际不匹配、用户引用和主 skill 冲突的旧规则。日常搜索路由不读这份，读 search-providers。

## [`patches/`](patches/)

Iteration history: v3.6 calibration → v3.7 → v3.8 → v3.9 design freeze. Each file is a patch document with empirical findings, A/B results, retractions. Read for archaeology / debugging context, not for daily skill operation.
