# Tavily `/extract` basic vs advanced

**什么时候读：** Tavily `/extract` 用 basic 返回内容太少、怀疑是不是要升 advanced；或者听说某些 SPA 站"必须用 advanced"想确认是不是要硬编码白名单。

主 skill 的策略："默认 basic，basic 返 <5000 chars 且期望更大才升 advanced"。这份文件讲背后的观察，和为什么不该硬编码"SPA 必须 advanced"。

## 核心观察

绝大多数站点 basic 和 advanced 返回**字符级完全一致**：

- Wikipedia（各语言版本）
- arXiv PDF
- NIH PMC 学术页
- 政府站（congress.gov 等 *.gov）
- SSG 文档站（React docs / Vue docs / Docusaurus / Remix docs 等）
- ScienceDirect abstract

少数站会差——但到底哪些站会差**不稳定**。一度观察到 Next.js docs basic 返 2099 chars、advanced 返 87396 chars，差 40 倍；之后再测同 URL，basic 和 advanced 都返 11400 chars，完全一致。Svelte / Astro / SolidJS / Remix 等 SPA 框架 docs 在跨多 URL 多次测试下，basic 和 advanced 也完全一致。

## Tavily 后端渲染缓存

推测的机制：Tavily 对 URL 维护一个渲染缓存。首次 basic 可能返简化版本，advanced 触发完整抓取并写入缓存，之后同一 URL 的 basic 请求也命中完整缓存。这也解释了为什么 advanced 的计费是 1 credit 额外（缓存刷新成本），以及为什么硬编码"某站必须 advanced"不可靠——缓存状态会变。

**推论：skill 自己代码里不要再做 extract 缓存。** Tavily 后端已经有一层。

## 实用策略

```python
content = extract(url, extract_depth="basic")

def page_should_be_bigger(url, chars):
    if chars >= 5000:
        return False
    # 明显是长文类页面但返回极短的情况
    if any(p in url for p in ["/docs/", "/article/", "/blog/", "/wiki/"]):
        return True
    # 可选：用 HTTP HEAD 看 content-length
    # ...
    return False

if page_should_be_bigger(url, len(content)):
    content = extract(url, extract_depth="advanced")  # 回退重试
```

## 坚持用 basic 的站

即使 basic 返 <5000 chars，这些站也大概率就是那么多，升 advanced 不会多内容（省钱）：

- arxiv.* (PDF 和 abstract 页)
- pmc.ncbi.nlm.nih.gov
- sciencedirect.com 的 abstract 页
- wikipedia.org（任一语言）
- *.gov
- React docs、Vue docs、Docusaurus 风格的静态文档

## 成本

- basic：1 credit / 5 成功 URL
- advanced：2 credits / 5 成功 URL
- 失败的 URL 不扣费（包含在 `failed_results` 数组里）

## Tavily 抓不到表格数字 —— 两种根因要分清（2026-04-24 精化）

**关键订正：** 之前这节说"Tavily 不执行 JS"把所有表格/数字缺失都归因于 JS 渲染。新实测发现**两种根因**，同一个网站的不同 page 都可能出现：

### 根因 A：Tavily readability 算法过滤表格数字（最常见，容易误判成 JS）

页面的**原始 HTML 里就有**完整表格和数字——但 Tavily 的 readability 抽取把表格识别为"结构化/噪声"并过滤掉，只保留叙述性正文。

**特征：** Linkup `/fetch renderJs=**false**`（不跑 JS）就能拿到全部数字 → 证明 HTML 里本就有。

**实测：** `ualberta.ca/.../peter-lougheed-hall/index.html`，`.../alder-linden-house.html`

| 路径 | Len | `$` 金额数 |
|---|---|---|
| Tavily `/extract basic` | 4338 | 0 |
| Tavily `/extract advanced` | 同 basic | 0（升 advanced 无用）|
| **Linkup `/fetch renderJs=false`** | 12436 | **10（全部 rate）** |
| Linkup `/fetch renderJs=true` | 12660 | 10（同上，无增益）|

### 根因 B：真 JS 动态加载（SPA 式渲染）

页面**原始 HTML 里真没有**数字，靠 client-side JS 拉接口填充。必须 `renderJs=true` 才能拿到。

**实测：** `ualberta.ca/.../lister-residence.html`（同站同 genre 但和 Peter Lougheed 行为不同！）

| 路径 | Len | `$` 金额数 |
|---|---|---|
| Linkup `/fetch renderJs=false` | 13566 | **0（"Loading..."）** |
| **Linkup `/fetch renderJs=true`** | 15991 | **14（全部 rate）** |

### 识别信号（两种根因共同的 top-level signal）

页面是价格页/计算器/dashboard/rate 页/规格对比，但 Tavily 返回正文里：
- 没有 `$` / 数字
- `### Rates` / `## Pricing` section 下只有免责声明或 `Loading...`
- 正文结构、nav、描述都完整但**该有数据的地方是空的**

### 处理策略

遇到上述信号 → **不要升 Tavily advanced**（两种根因升都无用）→ **直接 Linkup `/fetch`**：

1. 先 `renderJs=false`（€0.001）—— 根因 A 一次成功
2. 返回含 `"Loading"` 或数字仍缺失 → 升 `renderJs=true`（实测 €0.005-0.013 漂移）解决根因 B
3. 仍失败（可能数字在图片里）→ Jina 试一次，或告诉用户该站抓不到

**成本：** Linkup /fetch 两次 = €0.006-0.014，比 Tavily advanced（2 cr）便宜或持平但拿到数字。

## 相关

- `sandbox-allowlist.md` — 已实证可直连的稳定站清单。arxiv / PMC / raw.github 等页 Tavily basic 够用，但**直连 requests 更便宜**（0 cost vs 1 credit）。主 skill 分支 7 的 preflight 会自动判断，命中 whitelist 走 fetch.sh
- `chinese-sites-matrix.md` — 中文站的 basic/advanced 差异和英文站不同，有些中文站（csdn）只有 advanced 抓得到
- `historical-retractions.md` — 早期规则"Next.js/Svelte/Astro docs 必须 advanced"已被推翻
