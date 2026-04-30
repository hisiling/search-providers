# 沙箱 egress 隐藏黑名单

**什么时候读：** 直连某个目标域名返 `403 Blocked by egress policy`、TCP 超时、503 upstream reset、或网站在普通环境下能访问却在沙箱内拿不到。

## 已实证的沙箱 egress 黑名单（GET 返 `Blocked by egress policy` 字面）

2026-04-24 smoke test 系统 probe 确认：

| 目标 | 症状 | 类型 |
|---|---|---|
| `www.reddit.com/*`（含 `/.json`、`/r/*`、`/r/*/.json`、`old.reddit.com`）| HTTP 403，body 字面 `Blocked by egress policy` | egress |
| `www.nytimes.com/*` | 同上 | egress |
| `www.bbc.com/*` | 同上 | egress |
| `apnews.com/*` | 同上 | egress |
| `*.wikipedia.org/*`（**2026-04-24 user-confirmed 扩写**）| 同上 | egress。原 v3.8 probe 仅测 `zh.wikipedia.org/*`，2026-04-24 补测 en/ja/de/es + `en.wikipedia.org/w/api.php` API 端点，**全部 403 egress**。整个 wikipedia 家族统一处理。**wikimedia 家族其他站**（commons.wikimedia.org / www.wikidata.org / *.wiktionary.org）未测，默认按黑名单保守处理，需要时实测 |
| `www.facebook.com/*` | 同上 | egress |
| `www.instagram.com/*` | 同上 | egress |
| `proxy.apify.com:8000`（Apify SERP Proxy TCP CONNECT）| TCP 超时 | egress（v3.6 §4.2.1）|

识别信号：
- **HTTP 403 + response body 字面是 `Blocked by egress policy`**（不是 JSON，不是 HTML，纯 text）→ 100% 确认是 egress 黑名单
- TCP 超时到标准端口 → 大概率是 egress 黑名单

## 现象类似但机制不同（别误判成 egress 黑名单）

| 目标 | 症状 | 实际机制 |
|---|---|---|
| `api.github.com/*` 匿名（无 token）| HTTP 403，body 是 GitHub JSON 错误消息 `"API rate limit exceeded for {IP}"` | **GitHub 针对沙箱共享 IP 池的匿名限流**，不是沙箱黑名单。带 token 调用不会触发。**但效果等同不可用**，skill 应当当作不可用对待 |
| `www.bloomberg.com/*` | HTTP 403，body 是 "Are you a robot?" HTML | **Cloudflare 反爬**，不是沙箱黑名单 |
| `www.washingtonpost.com/*` | HTTP 503，body `upstream connect error or disconnect/reset` | **上游连接重置**（机制不明，可能站端 anti-bot，可能 proxy 中间层问题），不是明确的 egress 黑名单但**效果等同不可用** |
| `www.wsj.com/*` | HTTP 401 | paywall，要订阅 |
| `www.zhihu.com/*` | HTTP 302 到登录页 | 登录墙（未登录拿不到内容） |

## HEAD 返 403 但实际可达（smoke test 发现的易误判）

**HEAD 不等于 GET**——有些站 CDN 对 HEAD 方法拒绝，但 GET 200。探测 egress 黑名单**必须用 GET 看响应体**，不能只 HEAD 看状态码。

| 目标 | HEAD 状态 | GET 实际 |
|---|---|---|
| `x.com` / `twitter.com` | 403 | **200，正常 HTML** |
| `medium.com` | 403 | **200，正常 HTML** |
| `linkedin.com` | 200 | 200（但内容受登录墙影响） |
| `tiktok.com` | 302 | 302（重定向可跟） |

**对 skill 的含义：** X / Medium 这类可以直连的站，不需要硬走 Apify actor 或 Tavily /extract。

## 实际可达的公共 endpoint（搬到 allowlist 数据文件）

**已搬迁** —— 完整清单见 `sandbox-allowlist.md`，主 skill 通过 `scripts/check_allowlist.sh` 自动消费。本文档保留以下 provider API 作为 sanity reference（这些是 skill 主路径不是直连 shortcut，所以 **不进 allowlist**）：

- `api.tavily.com` / `api.linkup.so` / `api.apify.com` ✅（skill 核心路径，主 skill 直接调用）
- `r.jina.ai/<url>` ✅（fallback，主 skill 直接调用）

其余实证可直连的稳定 endpoint（arxiv 主站及 API、HN APIs、PubMed E-utils、Substack feeds、Stratechery feed、raw.github 等）见 `sandbox-allowlist.md`。新增直连白名单条目：编辑该文件即可，`check_allowlist.sh` 会自动 grep。

## 对 skill 关键路径的影响

### 中文站抓取 / Wikipedia 全家族
**`*.wikipedia.org/*` 全家族被沙箱黑名单**（en/zh/ja/de/es 所有语言版本 + `/w/api.php` API 端点 2026-04-24 全测 403 egress）——意味着任何想"绕过 provider 直抓 wikipedia"的尝试会失败。`chinese-sites-matrix.md` 说"zh.wikipedia 用 Tavily /extract basic"仍然正确（Tavily 从外部抓，不经沙箱 egress），英文等其他语言同理。**skill 不能建议 Jina 或直 requests 抓任何语言版 wikipedia**——Jina 可能也因为 IP 限制抓不到，而直 requests 会撞 egress 黑名单。**wikimedia 家族其他站**（commons / wikidata / wiktionary）未测，保守按黑名单处理。

### Reddit 整条路径
沙箱内**所有直连 Reddit 的方式都废**（包括看似免费的 `.json` endpoint）。Reddit 在沙箱内**只能走 Tavily /search + include_domains=reddit.com**（只拿 OP 不拿评论）。要评论只能：非沙箱环境 / 让用户跑本地脚本 / Apify Reddit scraper（未测，但走 api.apify.com 应该 OK）。

### 主流新闻直连
NYT / BBC / AP News 直连黑名单。BUT 所有这些站在 **Tavily include_domains 白名单**里都正常工作（Tavily 从外部抓）。用 provider API 就好。

## 当模型在沙箱内撞到陌生域名被拦

1. **先 GET 拿 body**，看是不是 `Blocked by egress policy` 字面
2. 是 → 明确告诉用户"这个域名在沙箱里被拦了，换 provider 路径"
3. 不是但还 403/timeout → 可能是站端反爬/rate limit，原理不同但对 skill 指导相同（不依赖该直连）
4. **不要反复重试同一个被拦的 URL**

## 相关

- `sandbox-allowlist.md` — 实证可直连的稳定 endpoint 清单（脚本自动消费，日常不 read）
- `platform-specific-scraping.md` — Reddit / Substack / X 等平台路径（沙箱 caveat 已加）
- `chinese-sites-matrix.md` — 中文站抓取矩阵（zh.wiki 黑名单提醒）
- `apify-new-actor-probe.md` — Apify actor 探测流程（非直连，走 api.apify.com，不受本文黑名单影响）
