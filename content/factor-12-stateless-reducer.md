[← 回 README](../README.md) · [← Factor 11](factor-11-trigger-from-anywhere.md)

# Factor 12：讓你的 Agent 成為 Stateless Reducer

> **原則句**：**把 agent 當成純函數**：`agent(thread) → next_event`。Agent 本身無狀態，狀態全在 thread 裡。這跟 functional programming 的 `reduce`（左摺）一模一樣：`foldl(agent, initial_thread, events)`。

---

## 這條為什麼放最後（也最短）

作者自己說：

> Okay so we're over 1000 lines of markdown at this point. This one is mostly just for fun.
> OK 我們已經寫了超過 1000 行 markdown 了。這條主要是好玩。

但「好玩」之中藏著最深刻的洞察。**前 11 條的結論可以濃縮成一句話**：

```
agent : Thread → Event
```

Agent 是個從「目前 thread」推導出「下一個 event」的純函數。沒有 internal state，沒有 side effect（side effect 在 deterministic code 那邊）。

> 圖示：[1c0-stateless-reducer.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/1c0-stateless-reducer.png)

> 圖示：[1c5-agent-foldl.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/1c5-agent-foldl.png)

---

## 從 FP 的 `foldl` 看 Agent

熟悉 functional programming 的人，立刻認得這個模式：

```haskell
foldl :: (b -> a -> b) -> b -> [a] -> b
```

> `foldl(reducer, initial_state, events)` — 拿 initial_state 跟 events list，**一個一個 fold 進來**，每步用 reducer 算出新 state。

對應到 agent：

```
reducer = agent           -- (Thread -> Event -> Thread)
initial = empty_thread
events = [user_msg_1, tool_result_1, human_response, tool_result_2, ...]

foldl(agent_reducer, empty_thread, events) = final_thread
```

**每一步**：
1. 拿當前 thread
2. 算 next_event（要不要 LLM call、要 call 什麼 tool）
3. 執行 next_event（deterministic code 做事）
4. 把結果 event append 進 thread
5. 回去做下一步

**這就是把前 11 個 factor 抽象化的最終形式**。

---

## 為什麼 Stateless 重要

Stateless reducer 帶來 functional programming 的所有好處：

| 性質 | 對 agent 的意義 |
|---|---|
| **Pure 純** | 同 input 必同 output → 可重現、可測試 |
| **Composable 可組合** | 兩個 agent reducer 可以串成 pipeline |
| **Time-travelable 可時光旅行** | 任何時間點的 thread 都能 replay → debug 神器 |
| **Parallelizable 可並行** | Stateless → 不同 thread 同時跑零干擾 |
| **Distributable 可分散** | Stateless reducer 可以隨意搬到不同 worker |

對應前 11 factor：

- **Factor 3 / 5**：thread 是唯一狀態載體（不在 worker memory）
- **Factor 6**：thread 可序列化 → 可 pause/resume
- **Factor 8**：control flow 是 reducer 的一部分
- **Factor 9**：error 是 thread 裡的 event
- **Factor 11**：trigger 是把 event 塞進 thread

**12 個 factor 加起來的數學形式，就是 `foldl(agent, init, events)`**。

---

## 完整 Mental Model

```
                 User / Cron / Webhook / 另一個 Agent
                              │
                              ▼
                       [external event]
                              │
                              ▼
        ┌──────────── stateless agent reducer ────────────┐
        │                                                 │
        │   (current_thread, event) → next_event          │
        │                                                 │
        │   - 內部呼叫 LLM (Factor 1, 2, 3, 4)             │
        │   - 內部分發 switch (Factor 8)                    │
        │   - 內部處理錯誤 (Factor 9)                       │
        │                                                 │
        └──────────────────────┬──────────────────────────┘
                              │
                       [next_event]
                              │
                              ▼
                  append → thread (Factor 5)
                              │
                              ▼
                    persist (Factor 6)
                              │
                              ▼
              ┌───────────────┴───────────────┐
              ▼                               ▼
        loop continue                   pause / wait
                                              │
                                              ▼
                                        webhook → resume
                                        (Factor 11)
```

---

## 反例：Stateful Agent（in-memory state）

```python
# 反模式
class MyAgent:
    def __init__(self):
        self.current_step = None
        self.last_tool_result = None
        self.error_count = 0
    
    def run(self, user_msg):
        # 把 state 存 self.* 上
        ...
```

問題：
- **不能 pause/resume**：state 在 process memory，process 死 state 沒
- **不能水平擴展**：兩個 worker 看不到對方的 state
- **不能 fork**：複製 agent 是淺拷貝，state 互相污染
- **不能 replay**：沒辦法從 thread 重建出歷史 state

---

## 與其他 Factor 的關聯

Factor 12 是**整份 12-factor 的「形式收斂」**——前 11 條的具體實作建議，全部濃縮成一個函數簽名。

```
Factor 12 是 Factor 1-11 的最終形式
```

---

## 實戰 Checklist

- [ ] 我的 agent 沒有 instance variable（除了 stateless config）
- [ ] Agent function 簽名長得像 `(thread, event) → event` 或 `(thread) → next_event`
- [ ] 同樣 thread 餵進去，agent function 行為基本可重現（modulo LLM 隨機性）
- [ ] 我能把 thread serialize 出去、重新 deserialize 進來、繼續執行
- [ ] 我能在 N 個 worker 上並行跑 N 個不同 thread，零干擾
- [ ] 我能 replay 任意舊 thread（for debug / audit）

---

## 延伸思考

### Q：但 LLM 不是 deterministic 啊，怎麼算 stateless reducer？

A：LLM 是個 **stochastic function**——同樣 input 不同 sampling 會給不同 output，但**函數本身仍是無狀態的**（沒有跨 call 的隱藏 state）。Stateless 是函數性，不是 determinism。要做完全 deterministic 可以 temperature=0 + 固定 seed，但實務上沒必要。

### Q：那 long-term memory 算 state 嗎？

A：算，但不是 agent 內部 state——是「**外部知識庫**」。Memory 透過 retrieval 進 thread（成為 event），對 agent reducer 來說它是 input 不是 internal state。這就是「**讓 RAG 變成 Factor 3 (context) 的一部分**」的設計。

### Q：這條跟 Redux 一樣嗎？

A：**幾乎一樣**。Redux 的 reducer 是 `(state, action) → state'`，Factor 12 的 agent 是 `(thread, event) → thread'`。語意一致。差別只在「reducer 是純，agent 可能呼叫 LLM 拿到 stochastic 結果」。

### Q：那 OpenAI 的 Assistants API / Responses API 算違反這條嗎？

A：作者在 README 開頭暗示了——「**push MORE agent logic behind an API ain't it**」。把 state 託管給 LLM provider 的 server 違反了 Factor 5（unify state）和 Factor 12 同時。你拿不到 thread、不能 fork、不能 audit、不能換 provider。所以 12-factor 反對這種設計。

---

## 接下來

➡️ [Appendix 13: Pre-fetch all the context you might need](appendix-13-pre-fetch.md)

最後一條 bonus：如果你已經知道 LLM 大機率會用到某個 tool，**直接幫它 fetch、塞進 context**，省一個 LLM round trip。
