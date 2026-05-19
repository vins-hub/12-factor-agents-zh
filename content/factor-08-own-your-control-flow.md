[← 回 README](../README.md) · [← Factor 7](factor-07-contact-humans-with-tools.md)

# Factor 8：擁有你的 Control Flow

> **原則句**：**Switch + for loop 在你手上，你才能 hijack。**自己擁有 control flow，你才能做客製暫停、人類審批、summarize、cache、rate limit、durable sleep——所有 framework 通用實作給不了的細節。

---

## 為什麼這條是 12-factor 的「核心引擎」

回顧 [第 0 章](00-brief-history-of-software.md)：agent 拆解後就是 4 個元件——prompt、switch statement、accumulated context、for loop。後兩個就是 control flow。

**擁有 control flow**，意味著你能：
- 在任意 switch case 之前/之後插入邏輯
- 自由跳出 / 繼續 / 分支
- 注入跨 case 的橫切關注點（observability、rate limiting）
- 客製化 step 之間的 state transition

> 圖示：[180-control-flow.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/180-control-flow.png)

> 如果你擁有 control flow，你可以做很多好玩的事。

---

## 你可以在 control flow 裡塞什麼

當你自己寫 control flow，你可以實作：

- **特定 tool call 跳出 loop**——例如等人類回覆 / 等 training pipeline 完成
- **Tool call 結果的 summarization 或 caching**
- **LLM-as-judge** 對 structured output 做驗證
- **Context window compaction**（壓縮 / 摘要長 context）—— 呼應 [Factor 3](factor-03-own-your-context-window.md)
- **Logging、tracing、metrics**
- **Client-side rate limiting**
- **Durable sleep / pause / wait for event**

這些**全是 framework 通用實作給不了的**，因為它們依賴你的業務語境。

---

## 三種 Control Flow Pattern 範例

下面範例展示 3 種不同的 control flow 模式：

```python
def handle_next_step(thread: Thread):

  while True:
    next_step = await determine_next_step(thread_to_prompt(thread))
    
    # 為清楚直接 inline；實際上你可以拆 method、用 exception 控制流、隨你
    if next_step.intent == 'request_clarification':
      thread.events.append({
        type: 'request_clarification',
          data: nextStep,
        })

      await send_message_to_human(next_step)
      await db.save_thread(thread)
      # async step — 跳出 loop，之後 webhook 會回來
      break
    elif next_step.intent == 'fetch_open_issues':
      thread.events.append({
        type: 'fetch_open_issues',
        data: next_step,
      })

      issues = await linear_client.issues()

      thread.events.append({
        type: 'fetch_open_issues_result',
        data: issues,
      })
      # sync step — 把新 context 餵 LLM，決定 NEXT next step
      continue
    elif next_step.intent == 'create_issue':
      thread.events.append({
        type: 'create_issue',
        data: next_step,
      })

      await request_human_approval(next_step)
      await db.save_thread(thread)
      # async step — 跳出 loop，之後 webhook 會回來
      break
```

### 三種模式比較

| Intent | 模式 | 行為 |
|---|---|---|
| `request_clarification` | **async / break** | 模型要更多資訊，**跳出 loop 等人類回覆** |
| `fetch_open_issues` | **sync / continue** | 模型要列 issue，**抓完直接 continue**，把結果餵回 LLM 決定下一步 |
| `create_issue` | **async / break with approval** | 模型要建 issue，**這是 high-stakes**，跳出 loop 等人類審批 |

**這就是擁有 control flow 的精髓**：**同一個 LLM、同一個 thread、不同 tool 有不同的「執行策略」**——sync 跟 async、需要審批跟不需要。Framework 不可能預知你的業務怎麼分類，**只有你能寫**。

---

## 為什麼這樣設計？「interrupt at tool selection 而非 tool invocation」

> 我對每個 AI framework 最大的 feature request 就是：**我們需要能中斷一個正在跑的 agent 並稍後恢復**，**特別是「tool 選擇」跟「tool 執行」之間的瞬間**。

沒有這種 resumability/granularity，你只剩三個爛選項：

1. **在 memory 裡 `while...sleep` 等 long-running thing 完成**，process 中斷就要全部重來
2. **限制 agent 只能做 low-stakes、low-risk 的事**（research / summarize），用處有限
3. **給 agent 高權限然後 YOLO**，祈禱它不出包

**正確做法**：在 switch statement 裡，**特定 intent 自動跳出 loop 並等待外部 trigger 恢復**。這就是把 [Factor 6](factor-06-launch-pause-resume.md) 跟 [Factor 5](factor-05-unify-execution-state.md) 真正落實。

---

## 反例：把 control flow 託管給 framework

```python
# 反模式
agent = SomeFramework.Agent(tools=[...])
result = agent.run(prompt)  # 黑盒，沒辦法中途介入
```

問題：
- 想在 `create_issue` 之前審批——沒入口
- 想在每個 tool call 後做 rate limit——沒入口
- 想根據 intent 走不同 retry 邏輯——沒入口
- 想把每個 step 寫進 audit log——沒入口

framework 的 `agent.run()` 是個 god method，**所有客製需求都得 reverse engineer 才能塞進去**。

---

## 與其他 Factor 的關聯

```
Factor 8 (擁有 control flow)
   │
   ├── 載體 → Factor 1 (switch case 分發 tool call)
   │
   ├── 使能 → Factor 6 (pause/resume 的具體實作)
   │
   ├── 使能 → Factor 7 (人類介入是某個 case 的 break)
   │
   ├── 使能 → Factor 9 (錯誤 handling 是某個 case 的 catch)
   │
   ├── 互補 → Factor 5 (狀態統一 + control flow 你有 → 可以 hijack 任意時點)
   │
   └── 互補 → Factor 3 (control flow 可以對 context 做 compaction)
```

---

## 實戰 Checklist

- [ ] 我有自己的 `handle_next_step()` 函式，不依賴 framework 的 `agent.run()`
- [ ] 每個 tool intent 在 switch statement 裡都有對應 case（不是用 framework dispatcher）
- [ ] 我能區分 sync intent（continue）跟 async intent（break）
- [ ] 我能在 switch 之前/之後插入 hook（logging / metrics / rate limit）
- [ ] 我能在 break 之前 `db.save_thread(thread)` 確保狀態持久
- [ ] 我能在 high-stakes intent 強制 human approval

---

## 延伸思考

### Q：Control flow 跟 state machine 是同一件事嗎？

A：**接近但不完全等同**。State machine 強調離散 state 之間的 transition；control flow 更廣義，包含 conditional、loop、subroutine call。Agent 可以實作成 state machine（intent 對應 state），但這只是一種可能形式。

### Q：要不要把 control flow 拉成 graph / DAG？

A：對於複雜場景可以（這是 LangGraph 的核心 idea）。但 Dex 的觀點是「**對多數情況，一個 while + switch 就夠了**」。Graph framework 是 trade-off：可視化好、但學習成本高、debug 複雜。**先寫 while + switch，確實複雜到需要 graph 再升級**。

### Q：可以用 exception 做 control flow 嗎？

A：可以。`raise NeedHumanApproval(thread)` → 在外層 catch → save thread + break loop。對某些情境（特別是需要從深層 callback 跳出）會比直接 break 簡潔。

### Q：那 client-side rate limiting 怎麼塞？

A：在 switch case 之前 / `determine_next_step` 之前。例如：

```python
while True:
    await rate_limiter.acquire()  # client-side rate limit
    next_step = await determine_next_step(thread)
    # ...switch case...
```

這種橫切關注點**只有在你擁有 control flow 時才能優雅實作**。

---

## 接下來

➡️ [Factor 9: 把錯誤壓進 Context Window](factor-09-compact-errors.md)

擁有 control flow 之後，最值錢的 hook 之一就是「**抓住錯誤，把它包成 event 塞回 context，給 LLM 自我修復的機會**」。
