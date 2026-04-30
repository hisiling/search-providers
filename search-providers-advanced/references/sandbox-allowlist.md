# sandbox-allowlist.md — 沙箱可直连的稳定 endpoint 清单

**本文件日常不被 read。** 主 skill 通过 `scripts/check_allowlist.sh` 自动 grep 消费。
仅在以下情况手动 view：
- 维护：新增 / 修订 entry
- Debug：check 脚本返 `error`，或 `whitelist` / `unlisted` 结果反常

## 数据格式

每行一个 domain pattern，第一个 token 是匹配模式，`#` 后是注释 + 实测日期：

```
<domain_pattern>      # <用法说明> [YYYY-MM-DD]
```

匹配语义（脚本实现）：
- `arxiv.org` → 仅精确匹配 `arxiv.org` 自己
- `*.substack.com` → 匹配 `foo.substack.com` 等子域，**也匹配 `substack.com` 自身**

## 维护规则

新增 entry 必须满足:
1. 跨 ≥2 样本实测可达（不同 URL 路径或不同时间段）
2. 直连返回 **parseable content**（HTML 正文 / JSON / XML / PDF / raw text），不是 SPA 空壳
3. 标注 `user-confirmed YYYY-MM-DD`

不进 allowlist 的情况：
- 站端反爬（JS challenge / Cloudflare 验证码）
- 付费墙站，即使 egress 可达也只能拿 preview
- 需要登录态才能拿正文
- provider 自己的 API（api.tavily.com / api.linkup.so / api.apify.com / r.jina.ai）—— 它们是 skill 主路径，不是 shortcut

## Allowlist 数据

```
arxiv.org                       # 主站: /abs HTML, /pdf PDF stream, /list listing 页;偶发 503 DNS cache  [2026-04-24]
export.arxiv.org                # arxiv API, /api/query 参数查询返 Atom XML  [2026-04-24]
hn.algolia.com                  # HN 公开搜索 API, JSON, 免 key  [2026-04-24]
hacker-news.firebaseio.com      # HN Firebase API, JSON  [2026-04-24]
eutils.ncbi.nlm.nih.gov         # PubMed E-utilities API, JSON / XML  [2026-04-24]
*.substack.com                  # Substack RSS feed (/feed 路径); 文章正文走 /extract  [2026-04-24]
stratechery.com                 # Stratechery RSS feed  [2026-04-24]
raw.githubusercontent.com       # GitHub raw content (README / 源码), text  [2026-04-24]
```

## 相关

- `sandbox-egress-limits.md` —— 黑名单（已实证 egress 拦截）+ debug 指引
- `scripts/check_allowlist.sh` —— grep 本文件 + blacklist 返四态
- `scripts/fetch.sh` —— 命中 whitelist 后的直连 wrapper
