# Tavily `/crawl` 的坑

**什么时候读：** `/crawl` 返回奇怪的 URL 集合（混进了不想要的页面）；对某个 URL `/crawl` 返回 0 results；不确定 `allow_external` 怎么传；想抓 GitHub 仓库。

## 1. `allow_external` 的行为是 site-specific

三个配置值（不传 / True / False）产出的 URL 集合**和目标站的链接结构耦合**，没有跨站统一规律：

- GitHub 仓库（强内部结构）：三者结果集互不相同
- docs.tavily.com 风格的文档站（外部链接丰富）：三者互不相同
- 某些 API 文档站（外部链接少）：默认 == True，False 独立
- Wikipedia 巨型内部网：三者互不相同，交集很小

credits 也 site-specific：同样的 depth/breadth 设置，不同站产出 credits 从 0 到 6+ 不等。

**结论：不传 `allow_external`，改用 `select_paths` regex 约束爬取范围。** 这是最可靠的方式。

## 2. 对非 HTML 源返 0 results

`/crawl` 本质是 map（发现链接）+ extract（抓正文）组合。对下面这类 URL 会返 0：
- `raw.githubusercontent.com/...`
- 响应 Content-Type 是 `text/plain`
- 纯 JSON endpoint
- 任何没有 `<a href>` 可解析的 URL

map 阶段发现不了链接，extract 没东西可跑。

**处置：** 这类 URL 直接走 `/extract`，或 Jina reader。

## 3. 即使用 `select_paths` 也会进非内容页

对 GitHub 仓库用 `select_paths = ["/owner/repo/.*"]`，仓库内的这些页也会被算作候选：
- stargazers, watchers, forks
- branches, tags, releases
- activity, issues, discussions, pulls

这些页面的正文对"想拿 README"的用户是噪声。

**处置：** 两种办法：
1. `select_paths` 写得更严（`["/owner/repo/blob/main/README.md$"]` 这种定位到具体文件）
2. 不用 `/crawl` 抓 GitHub，直接用 GitHub URL rewrite + `/extract`（见 §5）

## 4. `limit` 参数语义

`limit` 限制的是**最终 extract 成功返回数**（= `results` 数组长度），不是 map 阶段发现的候选数。

`limit=3` 精确返 3 个成功结果，`limit=10` 精确返 10 个。

**成本公式：**
```
credits = map成本(1-6+) + ceil(limit / 5) × (1 或 2)
```

例：`max_depth=1, max_breadth=10, limit=10, extract_depth=basic`
→ `1 (map) + ceil(10/5) × 1 = 3 credits`

## 5. GitHub 抓取的正确路由

不要用 `/crawl` 抓 GitHub 仓库——会吃到 /stargazers /watchers /activity 等。

正确方式：URL rewrite 后用 `/extract`：

```python
def rewrite_github_for_extract(url):
    url = url.rstrip("/")   # 去尾斜杠

    # blob 页 → raw URL
    # github.com/owner/repo/blob/main/file → raw.githubusercontent.com/owner/repo/main/file
    if "github.com/" in url and "/blob/" in url:
        return url.replace("github.com/", "raw.githubusercontent.com/") \
                  .replace("/blob/", "/")

    # 仓库根页 → raw README
    # github.com/owner/repo → raw.githubusercontent.com/owner/repo/main/README.md
    if url.startswith("https://github.com/") and url.count("/") == 4:
        return url.replace("github.com/", "raw.githubusercontent.com/") \
                + "/main/README.md"

    # tree/branch 这种需要 branch 名，此处未实现
    return url
```

三种 URL 形式的对比：

| URL 形式 | 字符数 | UI chrome 命中 | README 内容命中 |
|---|---|---|---|
| 仓库页 `github.com/X/Y` | ~26K | 4/9 | 6/7 |
| blob 页 `github.com/X/Y/blob/main/README.md` | ~16K | **7/9**（最脏）| 5/7 |
| raw `raw.githubusercontent.com/X/Y/main/README.md` | ~16K | **2/9**（最干净）| 5/7 |

UI chrome markers：`Sign in, Sign up, Fork, Star, Notifications, Pull request, Issues, Marketplace, Explore`

README 内容 markers：`# 仓库名, ## Installation, npm install` 等

## 6. 响应结构

```
/crawl 响应 keys:
  results          — 成功抓取的 URL + content
  base_url         — 起始 URL
  response_time
  request_id
  usage            — ⚠️ /crawl 响应**无** usage 字段，无法运行时拿实际 credits
```

/crawl 不返回 credits，skill 按上面的理论公式本地累积。

## 相关

- `tavily-extract-depth.md` — /crawl 内部用 /extract，同样的 basic/advanced 选择逻辑适用
- `tavily-map-cost.md` — /crawl 成本的 map 那部分不是固定 1 cr
