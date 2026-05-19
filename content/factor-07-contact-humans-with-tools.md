[← 回 README](../README.md) · [← Factor 6](factor-06-launch-pause-resume.md)

# Factor 7：用 Tool Call 聯絡人類

> **原則句**：LLM 的第一個 token 決定了「我是要回自然語言還是結構化 JSON」這個高賭注選擇。**強制 LLM 永遠輸出 JSON、用 `request_human_input` 這種 intent 表達「我需要問人類」，輸出品質更可控，agent 工作流也更可組合**。

---

## 核心洞察：第一個 token 的 high-stakes choice

預設情況下，LLM API 在每次呼叫的「第一個 token」就要做一個重大選擇：

| 場景 | 第一個 token 是 |
|---|---|
| 純文字回答（如「The weather in Tokyo is...」）| `"The"` |
| Tool call（如呼叫 `fetch_weather`）| `<JSON_START>` 或某個 special token |

> 圖示：[170-contact-humans-with-tools.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/170-contact-humans-with-tools.png)

「自然語言 vs JSON」這個分岔點壓力很大，且**幾乎不可逆轉**——一旦 LLM 開始講「The」，整個輸出就走上自然語言之路。

**Dex 的提議**：**永遠強制 LLM 輸出 JSON**，把「我想問人類」也包成一個 tool intent（例如 `request_human_input`），跟 `check_weather_in_city` 同層級。

> 你可能不會因此拿到效能提升，**但你應該去實驗**，確保自己「自由嘗試怪招」的能力（reinforce 對 [Factor 2](factor-02-own-your-prompts.md) 的 ownership）。

---

## 把「問人類」當 Tool

```python
class Options:
  urgency: Literal["low", "medium", "high"]
  format: Literal["free_text", "yes_no", "multiple_choice"]
  choices: List[str]

# Tool 定義：跟人類互動
class RequestHumanInput:
  intent: "request_human_input"
  question: str
  context: str
  options: Options

# Agent loop 裡的用法
if nextStep.intent == 'request_human_input':
  thread.events.append({
    type: 'human_input_requested',
    data: nextStep
  })
  thread_id = await save_state(thread)
  await notify_human(nextStep, thread_id)
  return # 跳出 loop，等回覆帶 thread_id 回來
else:
  # ... 其他 case
```

**程式碼解讀**：

| 元素 | 在做什麼 |
|---|---|
| `Options.urgency` | 通知緊急度——high 可能觸發 SMS，low 只發 email |
| `Options.format` | 問題型態：自由文字 / yes-no / 多選 |
| `Options.choices` | 多選題的選項 |
| `RequestHumanInput.intent` | 跟其他 tool 一樣是 literal intent |
| `save_state(thread)` | 序列化 thread 到 DB（呼應 [Factor 6](factor-06-launch-pause-resume.md)）|
| `notify_human(...)` | 透過 Slack / email / SMS 通知（呼應 [Factor 11](factor-11-trigger-from-anywhere.md)）|
| `return` | **跳出 agent loop**——不在 memory 裡等，而是真正釋放 |

---

## 人類回覆怎麼回來：Webhook

稍後，某個系統（Slack bot / email server / SMS gateway）會把人類回覆透過 webhook 送回：

```python
@app.post('/webhook')
def webhook(req: Request):
  thread_id = req.body.threadId
  thread = await load_state(thread_id)
  thread.events.push({
    type: 'response_from_human',
    data: req.body
  })
  # ... 為簡化省略；你大概不會想在 web worker 內阻塞
  next_step = await determine_next_step(thread_to_prompt(thread))
  thread.events.append(next_step)
  result = await handle_next_step(thread, next_step)
  # todo - loop / break / 隨你

  return {"status": "ok"}
```

**程式碼解讀**：

| 步驟 | 對應 factor |
|---|---|
| `load_state(thread_id)` | Factor 5（thread 序列化）+ Factor 6（resume）|
| `thread.events.push({type: 'response_from_human', ...})` | Factor 3（把事件壓進 context）|
| `determine_next_step(thread_to_prompt(thread))` | Factor 2 + Factor 4 |
| `handle_next_step(...)` | Factor 8 |

注意註解 `# 為簡化省略；你大概不會想在 web worker 內阻塞`——production 應該把 next_step 處理塞進 queue，而不是同步處理。

---

## Context Window 完整範例

如果用 [Factor 3](factor-03-own-your-context-window.md) 的 XML-like 格式，幾輪互動後 thread 長這樣：

```xml
(snipped for brevity)

<slack_message>
    From: @alex
    Channel: #deployments
    Text: Can you deploy backend v1.2.3 to production?
    Thread: []
</slack_message>

<request_human_input>
    intent: "request_human_input"
    question: "Would you like to proceed with deploying v1.2.3 to production?"
    context: "This is a production deployment that will affect live users."
    options: {
        urgency: "high"
        format: "yes_no"
    }
</request_human_input>

<human_response>
    response: "yes please proceed"
    approved: true
    timestamp: "2024-03-15T10:30:00Z"
    user: "alex@company.com"
</human_response>

<deploy_backend>
    intent: "deploy_backend"
    tag: "v1.2.3"
    environment: "production"
</deploy_backend>

<deploy_backend_result>
    status: "success"
    message: "Deployment v1.2.3 to production completed successfully."
    timestamp: "2024-03-15T10:30:00Z"
</deploy_backend_result>
```

注意這個 thread 已經混合了：

- 外部訊息（Slack）
- Agent 的 tool call（request_human_input、deploy_backend）
- 人類回覆（response_from_human）
- 執行結果（deploy_backend_result）

**全部用統一格式**——這就是 [Factor 5](factor-05-unify-execution-state.md) 統一狀態的威力。

---

## 用 Tool Call 聯絡人類的 5 大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Clear Instructions 明確指令** | 用不同 tool 區分不同種類的人類互動（要 yes-no / 要文字 / 要多選 / 要審批）—— LLM 也學會用不同 tool |
| 2 | **Inner vs Outer Loop 內外迴圈** | 解放出 `Agent → Human` 主動觸發的工作流（不只 `Human → Agent` 的 ChatGPT 模式）。Cron / event 起的 agent 可以中途主動找人 |
| 3 | **Multiple Human Access 多人類** | 同一個 thread 可以追蹤多個人類的輸入（PM 確認需求 + Eng 確認技術 + Manager 審批）|
| 4 | **Multi-Agent 多代理** | 同樣 abstraction 擴展到 `Agent → Agent`：A agent 「請求」B agent，B agent 「回覆」A agent |
| 5 | **Durable 持久** | 配合 [Factor 6](factor-06-launch-pause-resume.md)，產生持久、可靠、可內省的多方工作流 |

---

## Outer Loop Agents：被低估的範式

> [More on Outer Loop Agents over here](https://theouterloop.substack.com/p/openais-realtime-api-is-a-step-towards)
>
> 圖示：[175-outer-loop-agents.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/175-outer-loop-agents.png)

「Inner loop」= 傳統的「人類問 agent，agent 回」的 chat 模式。

「**Outer loop**」= **agent 由 cron / event / webhook 觸發**，跑一陣子（5 / 20 / 90 分鐘），需要時主動找人類。

例子：
- 早上 9:00 cron 觸發「review yesterday's incident reports」agent
- Agent 跑 30 分鐘分析 logs
- 找到一個需要 SRE 判斷的事件 → 用 `request_human_input` 找 SRE
- SRE 回覆後 agent 繼續，最終發出 daily report 到 Slack

**這種 outer loop 是 enterprise AI 真正有價值的場景**，不是 chat。要做到這個就必須有 Factor 7。

---

## 結合 Factor 11

> Works great with [Factor 11 - trigger from anywhere, meet users where they are](factor-11-trigger-from-anywhere.md)

人類在哪、agent 就要能在哪找到他。Slack / email / SMS / Telegram / Discord / WhatsApp / 內部 dashboard——所有人類習慣的介面都該是 agent 的 I/O 通道。

---

## 與其他 Factor 的關聯

```
Factor 7 (用 tool 聯絡人類)
   │
   ├── 是 Factor 4 (tool 只是結構化輸出) 的特例
   │
   ├── 觸發 Factor 6 (暫停 + 之後 resume)
   │
   ├── 通過 Factor 11 (從任何通道觸發 / 回覆)
   │
   ├── 寫進 Factor 3 (人類回覆作為 event)
   │
   └── 啟用「Outer Loop Agent」這個範式
```

---

## 實戰 Checklist

- [ ] 我有 `RequestHumanInput` tool（或類似），LLM 可以呼叫它
- [ ] 我支援多種 input format（yes-no / free text / multi-choice）
- [ ] 我有 webhook 端點接收人類回覆，append 進 thread 並 resume
- [ ] 我支援多個 human 在同一 thread 中互動
- [ ] Agent 可以由 cron / event / webhook 觸發（不只是人類觸發）
- [ ] 我的 notification 支援多通道（至少 Slack + email）

---

## 延伸思考

### Q：LLM 怎麼知道何時該問人類？

A：靠 [Factor 2](factor-02-own-your-prompts.md) 的 prompt 教它。Prompt 可以列出「以下情況請使用 `request_human_input` tool」清單：
- High-stakes operation（要審批）
- 資訊不足（要補充）
- 多個合理選項（要決策）
- 不確定使用者意圖（要釐清）

### Q：那如果人類遲遲不回呢？

A：應該有超時機制（agent metadata 裡記 expiry，cron 掃 expired threads）。超時策略：升級給另一個人類 / 主動取消 / 用 safe default 繼續。

### Q：可以讓 agent 跟 agent 互相 `request_input` 嗎？

A：可以而且應該。把 agent B 包裝成「**虛擬的人類**」（同樣的 webhook 接口），agent A 用同一個 `request_human_input` tool 跟 B 互動，B 的回覆走同一個 webhook 路徑回來。架構上零差別——這就是 multi-agent 系統的基礎。

---

## 接下來

➡️ [Factor 8: 擁有你的 Control Flow](factor-08-own-your-control-flow.md)

人類介入只是 control flow 的一種特例。要支援這種特例，你必須先擁有 control flow 本身。
