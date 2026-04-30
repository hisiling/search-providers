# Linkup `peer-reviewed` 指令的实际效果

**什么时候读：** Linkup deep 返回的结果里 SEO 站、消费者站太多、想要权威学术源；或者不确定"English-language sources only. Prioritize peer-reviewed journals" 这个指令到底多有用。

## 使用方法

在 query 末尾拼这段指令字符串：

```
<原 query>. English-language sources only. Prioritize peer-reviewed journals.
```

也可以再加"and official guidance"（对政策法律类有微弱帮助）。

## 效果对照表

| Query 领域 | 无指令 AUTH% | 加指令 AUTH% | 差值 |
|---|---|---|---|
| 科学原理解释（CRISPR / 光合作用 等）| ~0% | **~95%** | +95pp |
| 窄学术临床（tirzepatide 肾脏 等）| ~0% | **~60%** | +60pp |
| 计算机科学（transformer attention 等）| ~10% | **~62%** | +52pp |
| 经济学（货币政策传导机制 等）| ~0% | **~55%** | +55pp |
| 心理学（CBT 机制 等）| ~0% | 35% 严格 / 95% 宽义 | +35-95pp |
| 消费者医疗（减肥药对比 等）| — | ~15%（会塌陷到 GoodRx/Drugs.com）| 效果差 |
| 政策法律（EU AI Act 高风险执法 等）| — | ~10%（返回律所分析，不算真 AUTH）| 效果差 |
| 产品发布（GPT-5 时间线 等）| — | ~0%（退缩到 Wikipedia/Twitter/blog）| 无效 |

**AUTH 严格：** arxiv / pmc / NEJM / *.edu / *.gov / Nature / Science 等最硬源
**AUTH 宽义：** 再包含 tandfonline / sagepub / springer / mdpi / cambridge 等领域标准 journal

心理学的"严格"和"宽义"差异大，是因为心理学本身高度依赖 Taylor&Francis / Sage 这类 publisher 的 journal——严格口径漏掉了它们但它们实际是 peer-reviewed。对这类领域用宽义更反映真相。

## 指令生效的规律

**指令效果 ≈ 该领域的 peer-reviewed 语料丰度：**

- 有 arxiv / PubMed / NEJM / Fed-gov / 领域 journal 语料的查询 → 指令极有效（0% SEO 塌陷，多半命中权威源）
- 语料非 peer-reviewed 为主的（政策 / 产品 / 消费者 / 娱乐）→ 指令无法"凭空创造"权威源
- 产品发布类 query → Linkup 会退缩到维基百科，对"最新"信息不理想

## 加指令后的典型 top-5 源

参考 （实际会变，这里给个感觉）：

- **transformer**: arxiv.org, pmc.ncbi.nlm.nih.gov, pubs.aip.org, papers.neurips.cc
- **CBT**: cambridge.org, sciencedirect.com, pmc.ncbi, mdpi.com
- **monetary policy**: bostonfed.org, sciopen, nber.org, newyorkfed.org, link.springer.com
- **CRISPR**: nature.com, pubmed, cell.com, science.org

## 路由建议

基于上面的规律：

- **科学原理 / 窄学术 / 生物医学 / CS / 经济 / 心理** → **Linkup deep + 指令**（省 Tavily credits 且效果好）
- **消费者医疗 / 产品对比** → **别用 Linkup**，走 Tavily advanced + `include_domains` 白名单列权威站
- **政策法律** → Linkup 可用，但**理解返回是律所分析**（不是"错误"，只是语料如此）
- **产品发布 / breaking** → **Tavily topic=news + days**，别用 Linkup（它会退缩到 Wikipedia）

## 指令的局限

- 不能压制**中文本土站**，中文 query 加这个指令才有效（不然 Linkup 默认跟随 query 语言）
- 不能迫使 Linkup 产生语料里不存在的源（产品发布类无效的根因）
- 对 SEO 站的屏蔽不是 100%，偶尔漏出 1-2 条
