# 遇到 API 漂移时的应对

**什么时候读：** API 返回的字段名 / 错误消息 / 响应结构和 skill 描述对不上；怀疑 skill 过时；出现了 skill 里没列过的 error code 或行为。

## 什么叫"API 漂移"

三家 provider 都会偶尔改 API。常见漂移迹象：

- 新 error code（不是 400 / 401 / 402 / 429 / 432 / 500 / 503）
- JSON 响应多了或少了顶层 key
- 字段名从 snake_case 变 camelCase 或反之
- status 枚举值变化（比如 `pending` 变成 `processing`）
- 原本 200 的请求突然 422 / 400
- 原本固定的成本变化（比如某个参数突然开始收费）
- 响应里出现 skill 没记载过的字段

这份 skill 本身就是在多次漂移纠正后形成的。目前已知漂移历史见 `historical-retractions.md`。

## 通用应对姿态

### ❌ 别做的事

- 不要按 skill 里旧字段强行解析。会抛异常或拿到 `None`，用户看到空结果不知道发生了什么
- 不要连续重试超过 2 次。如果是结构问题，重试多少次都一样
- 不要"编一个合理解释"给用户。如果你不确定，就说不确定
- 不要自己改 skill。没经过用户确认的"漂移"可能是暂态或你判断错

### ✅ 该做的事

1. **把 API 的原始响应给用户看**（脱敏 API key 以外的字段）：
   ```
   刚才调用 Tavily /research，预期返回 {content, sources, status, ...}，
   实际收到:
   {"actualResponse": "..."}
   
   可能是 API 变了。你方便确认一下吗？
   ```

2. **指出 skill 里对应的规则**：告诉用户 skill 里当前的记录是什么（比如"skill 里说字段是 `request_id`，实际返回是 `rid`"），让他判断是哪边对。

3. **暂停调用**：不要在未确认情况下继续尝试。避免连续消耗预算。

4. **等用户指令**：他可能会：
   - 说"是 API 变了，按新的来"→ 按他描述的新行为继续执行
   - 说"skill 是对的，你读错了"→ 重新读响应
   - 说"暂时不管了，用别的"→ 切另一个 provider 或放弃这次任务

### 修订 skill 的流程（只在用户明确授权后）

1. **确认实锤**：单次看到不对不算漂移，至少两次复现或用户手动确认过才算。单次可能是暂态（Tavily 偶发 failed / 网络抖动 / 本身就是 concurrent gate 等已知情况）

2. **定位文件**：
   - 相关 ref 文件优先（`references/xxx.md`）
   - 主 skill（`SKILL.md`）本身只在"导航表"或"通用应对姿态"部分改

3. **用 `str_replace` 改**：找到 skill 里对应的旧规则或代码示例，替换成新的。**标注修订日期**：
   ```markdown
   <!-- revised YYYY-MM-DD by user confirmation -->
   ```

4. **同步相关清单**：如果旧规则需要进 `historical-retractions.md`，加一行；如果变成"未决"，进 `unresolved-items.md`

5. **告诉用户改了哪些**：让他复核

## 常见"看起来像漂移但其实不是"的情况

### Tavily /research 432

消息 "exceeds your plan's set usage limit" 看起来像配额耗尽，实际上可能是 concurrent gate（pending ≥ 9）。看 `tavily-research-432.md` 分辨。

### Linkup /research 响应里没有 answer

如果你写 `data["answer"]` 拿到 None，不是 API 变了，是字段嵌套在 `data["output"]["answer"]`。看 `linkup-research-response.md`。

### Apify chargedEventCounts 和预期不符

event counts 可能少算项目（condition-dependent）。不是漂移，是已知的不一致现象。金额归因看 `monthlyUsageUsd` delta。看 `apify-new-actor-probe.md`。

### Tavily /usage 字段不变

搞了半天消耗，/usage 显示 0 / 小数字。不是漂移，是 /usage 延迟跨小时级。不要做运行时决策。

**这些"表面像漂移"的情况都有对应的 ref 解释。先排除已知的非漂移情况，再按漂移处置流程走。**

## 一个实际的漂移例子（作为参考）

Tavily `/research` 字段名变化是一次确认的漂移：

**旧（skill 里曾经写的）：**
```python
r = requests.post("https://api.tavily.com/research",
    json={"query": "...", "model": "mini"})
rid = r.json()["rid"]
r = requests.get(f"https://api.tavily.com/research/{rid}")
```

**API 实际要求（现在）：**
```python
r = requests.post("https://api.tavily.com/research",
    json={"input": "...", "model": "mini"})   # query → input
request_id = r.json()["request_id"]              # rid → request_id
r = requests.get(f"https://api.tavily.com/research/{request_id}")
```

漂移特征：
- `query` 字段直接返 422 `"Field required: input"`（硬拒绝，不是 deprecation warning）
- 同时传 `query` 和 `input` 不同值时，`input` 生效、`query` 被静默忽略

这一次是在用户实测中发现的——模型直接按旧规则跑就会 422。修订方式：改了主 skill 里的 /research 示例代码，加了 `historical-retractions.md` 里的条目。

## 相关

- `historical-retractions.md` — 历史漂移记录，用户引用旧规则时参考
- `unresolved-items.md` — 未决项和漂移可能混合出现
