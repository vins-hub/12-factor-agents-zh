[← 回 README](../README.md) · [← Factor 4](factor-04-tools-are-structured-outputs.md)

# Factor 5：統一執行狀態與業務狀態

> **原則句**：盡量把 agent 的「執行狀態」（current step / waiting / retry count）與「業務狀態」（已發生的訊息 / tool call / result）**合而為一**。一條 event thread 就是唯一真相來源（single source of truth），所有執行狀態都能從 context 推斷出來。

---

## 兩種狀態的定義

| 狀態類型 | 包含什麼 | 例子 |
|---|---|---|
| **執行狀態 Execution State** | 流程控制資訊 | 當前步驟、下一步、等待狀態、重試次數、計時器 |
| **業務狀態 Business State** | 已發生的事情與內容 | OpenAI messages、tool call、tool result、人類回覆 |

很多 infrastructure 系統把這兩種分開存（甚至連名字都不同：execution context vs domain state）。對某些 use case 確實必要，但**對 AI agent 來說，往往 overkill**。

> **As always, it's up to you to decide what's right for your application. But don't think you HAVE to manage them separately.**
> 跟以前一樣，要不要分開存看你的應用。但**不要以為你「必須」分開存**。

---

## 為什麼要合一

**事實**：在大多數 agent 設計裡，**執行狀態其實是「已發生事件」的 metadata**。

```
「當前步驟」      = thread.events[-1].type
「下一步是什麼」  = LLM(thread.events) 的下次輸出
「在等什麼」      = thread.events[-1].type == 'request_human_input'
「重試了幾次」    = count(thread.events, type='error') for the latest action
```

**所有執行狀態都能從 context window 推斷出來**。那為什麼還要另外存一份？

> 圖示：[155-unify-state-animation.gif](https://github.com/humanlayer/12-factor-agents/blob/main/img/155-unify-state-animation.gif)

---

## 例外：什麼狀態不能進 context

有些東西**不應該**塞進 context window：
- Session ID
- API token / 密碼
- 內部用戶 ID 等敏感資訊
- 大型 binary blob（圖片、PDF）

**目標：把「不能進 context 的東西」最小化**。對於這些，你可以：
- 存在 session-level metadata（不傳給 LLM）
- 用「reference id」放進 context（LLM 不知道真值，只知道有這個東西）

擁抱 [Factor 3](factor-03-own-your-context-window.md)，你就能 fine-grained 控制「哪些資料進 LLM 視野」。

---

## 統一狀態的 7 大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Simplicity 簡單** | 一個 source of truth，少寫一半 state management 程式碼 |
| 2 | **Serialization 可序列化** | 整條 thread trivially 序列化為 JSON / DB row |
| 3 | **Debugging 可調試** | 整個歷史一目了然，不用 join 多個表 |
| 4 | **Flexibility 彈性** | 加新狀態 = 加新 event type，不用 migrate schema |
| 5 | **Recovery 可恢復** | 從任意 checkpoint 載入 thread 就能 resume |
| 6 | **Forking 可分支** | 複製 thread 的子集到新 context 即可 fork 出新分支 |
| 7 | **Human Interface 可視化** | Thread → markdown / Web UI 是 trivial 轉換 |

---

## 反例：執行狀態分開存

```python
# 反模式：state machine 分離
class AgentState:
    current_step: str  # "waiting_for_human" / "executing_tool" / ...
    next_step: str
    retry_count: int
    waiting_since: datetime
    
class AgentMessages:
    messages: List[Message]

# 你現在要同步維護 AgentState 跟 AgentMessages，並保證一致
# 而且 LLM 還是只看得到 messages，看不到 state...
```

**為什麼壞**：
- **雙寫一致性問題**：state 跟 messages 隨時可能 desync（尤其在 crash 後恢復時）
- **LLM 反正只看 messages**：state 對 LLM 來說是隱形的，存了等於沒存
- **代碼複雜度爆炸**：每次更新都要兩邊都動

---

## 正解：一條 Thread 走天下

```python
class Thread:
  events: List[Event]

class Event:
  type: Literal["...", "error", "human_response", "tool_call", "tool_result"]
  data: ...
```

執行狀態的查詢都變成 thread 的 derived computation：

```python
def is_waiting_for_human(thread: Thread) -> bool:
    last = thread.events[-1]
    return last.type == 'request_human_input'

def retry_count_for_tool(thread: Thread, tool: str) -> int:
    return sum(1 for e in thread.events 
               if e.type == 'error' and e.data.tool == tool)
```

**不用維護額外 state**，因為 thread 已經是 source of truth。

---

## 與其他 Factor 的關聯

這條是「**centripetal force 向心力**」，把 6 個 factor 連在一起：

```
                    Factor 5
                  (統一 Thread)
                       │
       ┌───────┬───────┼───────┬───────┐
       │       │       │       │       │
   Factor 3  Factor 6  Factor 7  Factor 9  Factor 12
  (Context) (Pause)   (Human)   (Error)   (Reducer)
```

- **Factor 3**：Thread 就是 context window 的 source（呼叫 `thread_to_prompt(thread)` 得到 prompt）
- **Factor 6**：Thread 可序列化 → 可以隨時 pause/resume
- **Factor 7**：人類回覆作為一個 event 寫進 thread
- **Factor 9**：錯誤作為一個 event 寫進 thread（不是分開的 error log）
- **Factor 12**：`agent(thread) → next_event` 是純函數，thread 是 state

---

## 實戰 Checklist

- [ ] 我的 agent 只有一個主 state object（叫 Thread / Conversation / Session 都行）
- [ ] 所有 agent 行為（讀、執行、人類介入、錯誤）都 append 進這個 object
- [ ] 我沒有額外的「execution state」表 / class
- [ ] 我能用 `json.dumps(thread)` 完整序列化 agent 狀態
- [ ] 我能 `Thread.from_json(s)` 還原並 resume
- [ ] 「目前 agent 在等什麼」這種查詢都是 derived from thread

---

## 延伸思考

### Q：那 agent 跑了 1000 步、thread 變很大怎麼辦？

A：把舊 event「壓縮」或「丟棄」是 [Factor 8 (own your control flow)](factor-08-own-your-control-flow.md) 的範圍。你可以：
- 維護完整 thread 在 DB（for debugging / audit）
- 但餵給 LLM 的 context 只用 thread 的子集（summarize 舊事件 / 只保留最近 N 個）

「**儲存 vs 傳給 LLM**」是兩件事——統一狀態指的是「儲存」這側合一，「傳給 LLM」可以再 filter。

### Q：那 race condition / concurrent updates 怎麼處理？

A：Thread 設計成 append-only 就解決了大半。同時間多個 worker 想 append，用 optimistic locking（version field）或 single-writer pattern（用 queue 串行化 thread updates）。

### Q：跨 thread 的 memory 怎麼存？

A：那是另一個 concept（memory）不是 thread。Memory 是「過去 thread 結束後抽取出的 fact」，需要時 retrieve 進當前 thread。**不要混在一起**。

---

## 接下來

➡️ [Factor 6: 簡單的 Launch / Pause / Resume API](factor-06-launch-pause-resume.md)

Thread 統一了之後，agent 自然就具備「**從任何時間點繼續**」的能力——但你還是需要把 launch / pause / resume 包成清楚的 API。
