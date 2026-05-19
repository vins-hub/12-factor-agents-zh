[← 回 README](../README.md) · [← Factor 12](factor-12-stateless-reducer.md)

# Appendix 13：盡可能 Pre-fetch 所有可能用到的 Context

> **原則句**：如果你已經知道 LLM 大機率會呼叫 tool X，**不要浪費 token 跟 LLM round trip 讓它自己決定 fetch**。直接 deterministic call 拿到結果，塞進 context window，讓 LLM 處理「**怎麼用這個結果**」就好。

---

## 為什麼這條是 Bonus

前 12 條是體系性原則，這條是**極實用的優化技巧**。但它背後的思想跟 [Factor 3 (Context Engineering)](factor-03-own-your-context-window.md) 一脈相承：

> AI engineering 的本質是 **Context Engineering**。

---

## 反模式：讓 LLM 自己決定 fetch

假設你的 prompt 長這樣：

```jinja
When looking at deployments, you will likely want to fetch the list of published git tags,
so you can use it to deploy to prod.

Here's what happened so far:

{{ thread.events }}

What's the next step?

Answer in JSON format with one of the following intents:

{
  intent: 'deploy_backend_to_prod',
  tag: string
} OR {
  intent: 'list_git_tags'
} OR {
  intent: 'done_for_now',
  message: string
}
```

對應的 code：

```python
thread = {"events": [initial_message]}
next_step = await determine_next_step(thread)

while True:
  switch next_step.intent:
    case 'list_git_tags':
      tags = await fetch_git_tags()
      thread["events"].append({
        type: 'list_git_tags',
        data: tags,
      })
    case 'deploy_backend_to_prod':
      deploy_result = await deploy_backend_to_prod(next_step.data.tag)
      thread["events"].append({
        "type": 'deploy_backend_to_prod',
        "data": deploy_result,
      })
    case 'done_for_now':
      await notify_human(next_step.message)
      break
    # ...
```

**這個流程的問題**：

1. **LLM 第一次 call**：「你要怎麼做？」→ LLM 回 `{intent: 'list_git_tags'}`
2. **Deterministic code**：呼叫 `fetch_git_tags()` → append result
3. **LLM 第二次 call**：「OK 你看到了 tags，現在呢？」→ LLM 回 `{intent: 'deploy_backend_to_prod', tag: 'v1.2.3'}`
4. **Deterministic code**：執行 deploy

**第 1 次 LLM call 完全浪費**——你**早就知道**這個 agent 要看 git tags，**為什麼讓 LLM 多繞一圈？**

---

## 正解：直接 Pre-fetch

把已知會用到的資料**先抓好**，塞進 prompt：

```diff
- When looking at deployments, you will likely want to fetch the list of published git tags,
- so you can use it to deploy to prod.

+ The current git tags are:

+ {{ git_tags }}


Here's what happened so far:

{{ thread.events }}

What's the next step?

Answer in JSON format with one of the following intents:

{
  intent: 'deploy_backend_to_prod',
  tag: string
- } OR {
-   intent: 'list_git_tags'
} OR {
  intent: 'done_for_now',
  message: string
}
```

對應 code 簡化：

```diff
thread = {"events": [initial_message]}
+ git_tags = await fetch_git_tags()

- next_step = await determine_next_step(thread)
+ next_step = await determine_next_step(thread, git_tags)

while True:
  switch next_step.intent:
-    case 'list_git_tags':
-      tags = await fetch_git_tags()
-      thread["events"].append({
-        type: 'list_git_tags',
-        data: tags,
-      })
    case 'deploy_backend_to_prod':
      deploy_result = await deploy_backend_to_prod(next_step.data.tag)
      thread["events"].append({
        "type": 'deploy_backend_to_prod',
        "data": deploy_result,
      })
    case 'done_for_now':
      await notify_human(next_step.message)
      break
    # ...
```

或者**更乾淨**——把 tags 直接塞進 thread，prompt template 都不用改：

```diff
thread = {"events": [initial_message]}
+ # 加 request 事件
+ thread["events"].append({
+  "type": 'list_git_tags',
+ })

git_tags = await fetch_git_tags()

+ # 加 result 事件
+ thread["events"].append({
+  "type": 'list_git_tags_result',
+  "data": git_tags,
+ })

- next_step = await determine_next_step(thread, git_tags)
+ next_step = await determine_next_step(thread)

while True:
  switch next_step.intent:
    case 'deploy_backend_to_prod':
      deploy_result = await deploy_backend_to_prod(next_step.data.tag)
      thread["events"].append(deploy_result)
    case 'done_for_now':
      await notify_human(next_step.message)
      break
    # ...
```

**這個版本最優雅**——LLM 看到的 thread 跟「自己呼叫 list_git_tags」的版本一模一樣，但實際上根本沒做 LLM call 來決定 fetch。

---

## 核心句

> #### If you already know what tools you'll want the model to call, just call them DETERMINISTICALLY and let the model do the hard part of figuring out how to use their outputs
> 如果你已經知道模型會想呼叫哪些 tool，**就 deterministic 地直接呼叫**，把「**怎麼用結果**」這件難事留給模型。

---

## Pre-fetch 的好處

| 好處 | 解釋 |
|---|---|
| **省 LLM call** | 一次 round trip = 一次 latency + 一次 token cost。Pre-fetch 直接省掉 |
| **延遲降低** | 對 user-facing agent 特別重要——少一次 LLM call 通常省 1-5 秒 |
| **可預測性** | LLM 不會「忘記」要呼叫 list_git_tags（有時 LLM 會直接幻覺 tag 名稱）|
| **可平行** | Pre-fetch 多個 deterministic call 可以平行做（aiohttp 等），LLM-driven 是 serial |

---

## 什麼時候**不**該 pre-fetch？

| 場景 | 為何不該 pre-fetch |
|---|---|
| LLM 真的不一定會用到 | Fetch 浪費資源 |
| Fetch 成本很高（昂貴 API call）| 沒用到就是燒錢 |
| Result 很大、會撐爆 context | Token 預算寶貴 |
| Data 變動很快、pre-fetch 後可能過時 | 要 fetch 也是 LLM 想做事的當下 fetch |

**判斷準則**：如果這個 fetch 的「期望命中率 × 收益 > 期望未命中 × 成本」，就 pre-fetch。

---

## 與其他 Factor 的關聯

```
Appendix 13 (pre-fetch)
   │
   ├── 是 Factor 3 (context engineering) 的延伸
   │
   ├── 配合 Factor 4 (tool 是結構化輸出) — 把 "list_git_tags" 從 tool 列表移除
   │
   ├── 配合 Factor 8 (control flow) — pre-fetch 在 LLM call 之前 / orchestrator 控制
   │
   └── 增強 Factor 10 (small focused agents) — 步驟更少
```

---

## 實戰 Checklist

- [ ] 我檢視每個 agent 的 tool list，找出「**幾乎一定會用到**」的 tool
- [ ] 對那些 tool 我做 pre-fetch，結果直接進 context（或 thread）
- [ ] 我從 tool list 移除這些 tool（不讓 LLM 再選它們）
- [ ] 我有 metric 量化「pre-fetch 救了多少 LLM call」
- [ ] 我能識別「**只有 X% 機率用到**」的 tool 並決定要不要 pre-fetch

---

## 延伸思考

### Q：那 LLM 想要當前 git tags 跟 pre-fetched git tags 不同的版本（譬如要 fetch 三天前的）怎麼辦？

A：你可以**同時保留兩種**：
- 把「最新 tags」pre-fetch 進 context（cover 99% case）
- 留 `fetch_git_tags_at_date(date)` 這個 tool（cover 1% case）

兩者並存，不衝突。

### Q：那這條會不會跟 Factor 7「用 tool 聯絡人類」衝突？我不能 pre-fetch 人類回覆啊。

A：對，人類回覆是**inherently 不可預測**的，不能 pre-fetch。但「**人類可能會用到的背景資料**」可以 pre-fetch——讓 agent 找人類問問題時，context 裡已經有完整資訊。

### Q：那這條跟「不要過度 engineer」會不會衝突？我是不是應該先讓 LLM 自己決定 fetch，看哪些 fetch 真的常用再 pre-fetch？

A：**正解就是這樣**。先用 LLM-driven fetch（development 階段），觀察 telemetry，**確認某個 fetch 命中率 >80% 之後**，再把它 pre-fetch 化。這是漸進優化，不是一開始就全部 pre-fetch。

---

## 全部 14 篇結束！

恭喜你讀完 12-factor agents 的完整繁中精解版。

### 核心收穫（再強調一次）

1. **Agent 是軟體**，不是魔法。用工程紀律對待它。
2. **Context window 是你跟 LLM 的主介面**。設計它、擁有它、優化它。
3. **小而專注的 agent**（5-10 步、最多 20 步）勝過 monolithic agent。
4. **狀態統一進 thread**，agent 變成 stateless reducer。
5. **Control flow 在你手上**，才能塞 pause、approval、retry、observability。
6. **Tool 是 structured output**，不是函式呼叫。LLM 決定做什麼，你的 code 決定怎麼做。
7. **錯誤是 first-class event**，給 LLM 自癒機會但設上限。
8. **Trigger 多通道，Reply 多通道**，解放 outer loop agent。

### 下一步

- 找一個現有的 agent code，照這 12 條檢視，列出違反的 factor
- 從「最容易先改的」開始——通常是 **Factor 2 (擁有 prompt)** + **Factor 9 (錯誤壓進 context)**
- 漸進重構，不要 greenfield rewrite

---

[← 回 README](../README.md)
