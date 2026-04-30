# Tavily `/map` 成本不是固定 1 cr

**什么时候读：** `/map` 成本预估不准；想知道 credits 和 `max_depth` / `max_breadth` 的关系；做 `/crawl` 成本估算（/crawl 的 map 阶段也适用）。

## 成本表

| `max_depth` | `max_breadth` | 实测 credits | 返回 URLs 数 |
|---:|---:|---:|---:|
| 1 | 5 | 1 | 6 |
| 1 | 10 | 1 | 11 |
| 1 | 20 | 2 | 21 |
| 1 | 50 | 2-3（小抖动）| 22 |
| 2 | 10 | 3 | 24 |
| 2 | 20 | 6 | 58 |

## 预算规则

| 规模 | 预估 credits |
|---|---|
| 小爬（depth=1, breadth ≤ 10）| 1 cr |
| 中等（depth=1, breadth 20-50）| 2-3 cr |
| 大范围（depth=2, breadth 10）| 3 cr |
| 很大（depth=2, breadth 20+）| 5-6 cr |

**保守估算：** 3 cr/次。

## 响应结构

```json
{
    "base_url": "https://example.com",
    "results": ["url1", "url2", ...],
    "response_time": 1.23,
    "request_id": "uuid"
}
```

**响应不返回 `usage` 字段**，skill 按上表本地累积。

## 对 `/crawl` 成本公式的影响

`/crawl` 内部是 map + extract 组合，总 credits：

```
/crawl credits = /map 阶段 credits（1-6+）
               + ceil(limit / 5) × (1 或 2)   ← extract 阶段
```

所以当你用 `/crawl` 爬深度较大的站（max_depth=2, max_breadth=20），map 阶段本身就可能吃掉 5-6 credits，加上 extract 可能总成本到 10+ cr。别按"1 cr map + extract"去估。

## 什么影响 map 成本

直观推测（没完全验证）：
- 爬得越深越宽，Tavily 后端需要处理的链接越多
- `max_breadth` 每翻倍大致多 1 cr
- `max_depth` 增加 1 级可能多 1-3 cr（具体量级视站结构）

**稳定性：** 同样的 `(depth, breadth)` 在同一个站上 3 次重复，credits 基本一致（极少抖动 ±1）。不同站之间则可能差得多。

## 参数速查

```python
{
    "url": "https://docs.example.com",
    "max_depth": 1,         # 从起始 URL 跳几层（1 是只看起始页的链接）
    "max_breadth": 20,      # 每层最多走多少链接
    "limit": 10,            # /crawl 专用：最终成功 extract 的数量上限；/map 不需要
    "instructions": "Return only pages about API endpoints",   # 可选
    "select_domains": [...],     # 限制在这些域名
    "select_paths": [...],       # regex 路径过滤
    "allow_external": False,     # /crawl 的 knob；/map 可能也有，行为不可预测
}
```

## 相关

- `tavily-crawl-quirks.md` — `/crawl` 整体成本和常见坑（allow_external / 非 HTML 源 / GitHub 抓取等）
