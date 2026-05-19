[← 回 README](../README.md) · [← Factor 8](factor-08-own-your-control-flow.md)

# Factor 9：把錯誤壓進 Context Window

> **原則句**：Agent 最神奇的能力之一是「**自癒**」——LLM 拿到 error message / stack trace 後，有相當高的機率能讀懂並在下一次 tool call 修正。**把錯誤當成事件 append 進 thread，讓 LLM 看到，給它一次自我修復的機會**。

---

## 這條短，但很實用

> This one is a little short but is worth mentioning.

12-factor 的其他原則都比較宏大，這條反而很微觀，但**單獨實作就能帶來明顯收益**——你甚至可以**不採用其他 11 條**，只先做這條。

---

## 為什麼有效

LLM 已經吃了大量 stack trace、error message、API doc。給它看一個 `KeyError: 'team_id'`，它**真的會去想**「上次我沒給 team_id，這次補上」。

這是 agent 跟傳統 retry 機制的**根本差異**：
- 傳統 retry：盲目重試，期待 transient error 自己消失
- Agent 自癒：**改變策略**重試（因為 LLM 看了錯誤後決定走不同路）

---

## 最小實作

```python
thread = {"events": [initial_message]}

while True:
  next_step = await determine_next_step(thread_to_prompt(thread))
  thread["events"].append({
    "type": next_step.intent,
    "data": next_step,
  })
  try:
    result = await handle_next_step(thread, next_step) # 我們的 switch statement
  except Exception as e:
    # 出錯了，把錯誤 append 進 context 再試一次
    thread["events"].append({
      "type": 'error',
      "data": format_error(e),
    })
    # loop，或在這裡做其他事嘗試恢復
```

**程式碼解讀**：

| 步驟 | 在做什麼 |
|---|---|
| `try: result = handle_next_step(...)` | 執行 tool（[Factor 8](factor-08-own-your-control-flow.md)）|
| `except Exception as e` | 抓任何錯 |
| `thread["events"].append({type: 'error', data: format_error(e)})` | **錯誤本身成為一個 event**，跟其他 tool call、tool result 一樣的 first-class 公民 |
| 接著 `continue` while loop | LLM 下次看到 thread 時，會看到上次出錯了 → 自己決定怎麼補救 |

`format_error(e)` 是你客製化的「**錯誤呈現邏輯**」——可以放原始 stack trace，也可以提煉成「Failed to deploy: connection timeout to deploy service」這種精簡訊息。

---

## 加上 Retry 上限

避免 LLM 鬼打牆，加個 counter：

```python
consecutive_errors = 0

while True:

  # ... existing code ...

  try:
    result = await handle_next_step(thread, next_step)
    thread["events"].append({
      "type": next_step.intent + '_result',
      data: result,
    })
    # 成功！重置 error counter
    consecutive_errors = 0
  except Exception as e:
    consecutive_errors += 1
    if consecutive_errors < 3:
      # 進 loop 再試
      thread["events"].append({
        "type": 'error',
        "data": format_error(e),
      })
    else:
      # 跳出 loop / 重置部分 context / escalate 給人類 / 其他想做的事
      break
```

**3 次連續錯誤就 escalate** 是常見閾值。觸發 escalate 之後可以：
- 通知 [Factor 7](factor-07-contact-humans-with-tools.md) 找人類
- 把 context 大量精簡（去掉舊事件，給 LLM fresh start）
- 切換到 backup LLM / rule-based fallback

> 圖示：[195-factor-09-errors.gif](https://github.com/humanlayer/12-factor-agents/blob/main/img/195-factor-09-errors.gif)

> Hitting some consecutive-error-threshold might be a great place to [escalate to a human](factor-07-contact-humans-with-tools.md), whether by model decision or via deterministic takeover of the control flow.
> 達到連續錯誤閾值，是 escalate 給人類的好時機，無論是由模型決定或 deterministic code 主動接手。

---

## 兩大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Self-Healing 自癒** | LLM 讀錯誤訊息後能在後續 tool call 修正策略 |
| 2 | **Durable 持久** | 單一 tool call 失敗不會整個 agent 死掉 |

---

## 但別做過頭

> I'm sure you will find that if you do this TOO much, your agent will start to spin out and might repeat the same error over and over again.
> 做太多次你會發現 agent 開始走火入魔，反覆犯同樣錯誤。

這時就回到 [Factor 8](factor-08-own-your-control-flow.md) 跟 [Factor 3](factor-03-own-your-context-window.md)：

- **不一定要原封不動 append error**。你可以：
  - 重新表述錯誤（「上次嘗試失敗，請改用其他策略」而不是 raw stack trace）
  - 從 context 移除上一次失敗的 tool call（讓 LLM 不被自己的錯誤決策影響）
  - 完全重置 context 給 fresh start

- **核心防呆是 [Factor 10 (小而專注的 agent)](factor-10-small-focused-agents.md)**。Agent 走火入魔的根本原因是 context 太長 / scope 太大，把 agent 切小才是治本。

---

## 反例：拋掉錯誤、整個 retry from scratch

```python
# 反模式
try:
    result = agent.run(prompt)
except:
    result = agent.run(prompt)  # blind retry
```

問題：
- 同樣 input 通常會得到同樣 output（含同樣錯誤）
- LLM 完全沒機會看到上次發生什麼 → 學不到、改不了

---

## 與其他 Factor 的關聯

```
Factor 9 (錯誤壓進 context)
   │
   ├── 寄生於 Factor 3 (context window) — 錯誤是 event 的一種
   │
   ├── 寄生於 Factor 5 (統一狀態) — 錯誤跟其他 event 同 thread
   │
   ├── 被 Factor 8 (control flow) 攔截 — try/except 是 control flow 的部分
   │
   ├── escalate 到 Factor 7 (求助人類) — 超過閾值時
   │
   └── 根本解 Factor 10 (small focused) — 防 spin out 的最佳方法是把 agent 縮小
```

---

## 實戰 Checklist

- [ ] 我的 control flow 有 try/except 包住 tool execution
- [ ] 錯誤是 thread 裡的 first-class event（不是另存的 log）
- [ ] 我有 `format_error(e)` 函式控制錯誤呈現給 LLM 的形式
- [ ] 我有連續錯誤上限（建議 3 次）
- [ ] 超過上限會 escalate（找人類 / reset context / fallback）
- [ ] 我有 metrics 追蹤「LLM 看到錯誤後成功修復的比例」

---

## 延伸思考

### Q：要把 raw stack trace 給 LLM 看嗎？

A：**通常給 trimmed version**。完整 stack trace 太多 token，且包含 LLM 看不懂的內部細節。提煉成「what failed + why」雙行訊息即可。如果 LLM 修不出來，再給更多細節（progressive disclosure）。

### Q：那 sensitive info 在 error 裡怎麼辦？

A：**先過濾**。Database connection error 可能含 user/password；API error 可能含 token。`format_error(e)` 要做 redaction（呼應 [Factor 3](factor-03-own-your-context-window.md) 的 safety）。

### Q：可以讓 LLM 自己看 stack trace 並寫 fix 嗎？

A：可以而且有效——這就是 agentic coding tools（Cursor / Aider / Claude Code）的核心 loop。但要注意「fix 後驗證」也得進 thread，不然 LLM 不知道改完有沒有用。

---

## 接下來

➡️ [Factor 10: 小而專注的 Agent](factor-10-small-focused-agents.md)

防止 agent 走火入魔的根本方法不是錯誤處理，而是**從一開始就把 agent 切小**。
