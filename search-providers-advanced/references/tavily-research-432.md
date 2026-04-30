# Tavily `/research` 432 的三种含义

**什么时候读：** Tavily `/research` 请求返回 432，尤其是想区分"并发上限触发（可重试）"vs"月度配额耗尽（要 fallback）"，或确认这是 432 还是 429 被误认。

主 skill 说"第二次还 432 就 fallback"。这是安全但保守的策略。想精确判断能不能继续用 /research，看下面三种情况。

## 1. Concurrent gate（pending ≥ 9）

**触发：** 短时间内 submit 了很多 /research 任务，同时 pending/in_progress 的数量达到上限。Free tier 上限精确是 9。完成一个立即释放一个位置。

**特征：**
- 第 10 个 submit 立即 432
- 消息字面："This request exceeds your plan's set usage limit. Please upgrade your plan or contact support@tavily.com"
- 账户的 `plan_usage` 和 `research_usage` 都还不高（比如 < 500 credits）
- **被拒的请求不消耗 credits**，可安全 retry

**处置：** 每 5-10 秒 poll 现有 pending 任务，等至少 1 个 completed 就能再 submit，不需要长 backoff。

## 2. /research 月度配额耗尽

**触发：** /research 在账户层有独立的月度 quota。大致在 `research_usage` 累积到 500 cr 左右开始出问题，但确切阈值没完全分离出来——可能和 `plan_usage` 接近 1000 也有叠加关系。

**特征：**
- 任何 /research submit 立即 432，即使账户没有并发 pending
- 消息和 concurrent gate 完全一样（无法从消息本身区分）
- `/search` / `/extract` / `/map` 全部正常 200，不受影响
- 同账户的另一个 key 也会 432；换新账户恢复

**处置：** 本月 /research 基本不可用，fallback 到 Linkup /research 或更便宜的 Linkup /search sourcedAnswer。不要重试，只会叠触发 429。

## 3. 实际是 429，被误认为 432

频繁轮询 /usage 或高速重试时可能触发 ELB 层的 429，和 432 完全两回事：

| 特征 | 429 | 432 |
|---|---|---|
| HTTP code | 429 | 432 |
| response header `server` | `awselb/2.0` | 不是 awselb |
| `Retry-After` header | 有（通常 60）| 没有 |
| 消息关键词 | `"excessive requests"` | `"exceeds your plan's set usage limit"` |
| 影响范围 | 只 scope 到被限的 endpoint | /research 配额类型下影响 /research 全部 |

**429 处置：** 遵守 `Retry-After` header，默认 60s 再试。

## 实战分支

```python
if r.status_code == 429 and "excessive requests" in r.text:
    # 情况 3 - ELB rate limit
    wait = int(r.headers.get("Retry-After", "60"))
    time.sleep(wait)
    # 可以 retry

elif r.status_code == 432 and "exceeds your plan's set usage limit" in r.text:
    # 情况 1 或 2 - 用本地累积估算判断
    if local_research_usage_estimate < 400:
        # 大概率 concurrent gate (情况 1)
        # 等现有 pending 完成再 retry
        poll_existing_pending(timeout=30)
        # 等完成后 retry
    else:
        # 大概率月度配额 (情况 2)
        fallback_to_linkup()

else:
    # 未知 432 变体 - 参考 api-drift-response.md
    report_to_user_and_halt()
```

## 注意事项

- 真实触发机制没完全分离出来：情况 1 和 2 消息相同，只能靠"账户近期消耗估算"猜
- **保守策略**（主 skill 用的）：第一次 432 当 concurrent gate 处理 retry 一次，第二次还 432 当配额耗尽 fallback
- pro 模型单次可能跑 7 分钟，pro 任务的 retry backoff 设 120s

## 相关

- `api-drift-response.md` — 如果消息文本或结构和上述描述不符，可能是 API 又变了
- `historical-retractions.md` — 过去说过"20 分钟 backoff"是错的（就是这份文件纠正的）
