# Tavily `country` 参数的规律

**什么时候读：** 给 Tavily `/search` 传了 `country` 参数但效果不稳定；或者不确定什么时候传 country 有用。

## 规律

**country 参数对有本地化媒体/语言版本的目标 query 有效果；对纯英语/全球查询基本无效。**

## 实测对照

### 名人/娱乐 query（有本地化对应版本）

| Query | country | 观察到的变化 |
|---|---|---|
| Lionel Messi | germany | 返 transfermarkt.com + de.wikipedia.org |
| Lionel Messi | brazil | 返 pt.wikipedia.org + ogol.com.br（葡语足球站）|
| BTS kpop | japan | 返 ja.wikipedia.org + Universal Music Japan |
| BTS kpop | brazil | 返 kpop.fandom + letras.mus.br（葡语歌词站）|
| Taylor Swift | japan | 返 UNIVERSAL MUSIC JAPAN 的本地化页面 |

### "本地服务"类 query（有地理本地化需求）

| Query | country | 本地 TLD 命中（max_results=10）|
|---|---|---|
| best local restaurants | None | 0（.com ×10）|
| best local restaurants | Germany | **.de ×2** |
| best local restaurants | India | **.in ×3** |
| best local restaurants | South Korea | 0（.com ×9 + .net ×1）|
| best local restaurants | Russia | .ru ×1 |
| best local restaurants | Brazil | 0（.com ×10）|
| best local restaurants | Japan | 0（.com ×10）|
| best local restaurants | France | **.fr ×2** |
| best local restaurants | United States | 0（.com ×9, .net ×1）|

### 非本地化 query（纯英语全球主题）

| Query | country 尝试 | 结果 |
|---|---|---|
| rust borrow checker explained | 任何国 | 无差异，top 3 title 完全一致 |
| how does CRISPR work | 任何国 | 无差异 |
| semaglutide mechanism | 任何国 | 无差异 |

## 什么时候传 country

- **query 含本地化意图**（"local" / "在 X 国" / "附近" / 某语言特有词）→ 传 country 弱有效
- **目标有本地化媒体/语言版本**（国际名人、有 Wikipedia 多语言版本的主题）→ 传 country 能切到本地版本
- **其他情况** → 不传 country，它不会有用，甚至可能引入干扰

## 国家 TLD 文化强度

从上面数据看规律：

- **本地 TLD 文化强**（部分有效）：德国 `.de`、印度 `.in`、法国 `.fr`、俄罗斯 `.ru`
- **主用 `.com` 的国家**（基本无效）：美国、日本、韩国、巴西

所以"传 Japan 希望拿到 `.jp` 域"的预期往往落空——日本公司也大量用 `.com`。

## 要强制本地源怎么办

**用 `include_domains` 白名单列本地新闻/官方域名**，比 country 参数可靠得多。

例如想要日本本地源：
```python
{
    "query": "...",
    "include_domains": [
        "asahi.com", "nhk.or.jp", "nikkei.com",
        "mainichi.jp", "yomiuri.co.jp", "jp.reuters.com",
        # 等等
    ]
}
```

## 参数值格式

country 参数是**全称国名**（不是 ISO 代码）：
- ✅ `"Japan"`, `"United States"`, `"Germany"`, `"India"`
- ❌ `"JP"`, `"US"`, `"DE"`

## 相关

- `historical-retractions.md` — 早期曾说"country 对非本地化 query 完全无效"是过强的表述，实际是"对没有本地化媒体的 query 无效"
