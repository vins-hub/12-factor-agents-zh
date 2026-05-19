[← 回 README](../README.md) · [← Factor 10](factor-10-small-focused-agents.md)

# Factor 11：從任何地方觸發，在用戶所在處回覆

> **原則句**：Agent 不該綁死在某個 UI（如 ChatGPT 介面）。**用戶在哪、agent 就要能在哪**——Slack、email、SMS、Discord、Telegram、cron、webhook、其他 agent 都該是 agent 的 I/O 通道。

---

## 為什麼這條重要

12-factor 的前 10 條都是「agent 內部」的工程紀律。Factor 11 把視角拉到外部：**agent 怎麼跟世界連接？**

> 圖示：[1b0-trigger-from-anywhere.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/1b0-trigger-from-anywhere.png)

兩個方向都要支援：

| 方向 | 例子 |
|---|---|
| **觸發 agent**（**Trigger from**）| Slack message / email / SMS / cron / webhook / GitHub event / 另一個 agent |
| **agent 回覆**（**Reply to**）| 同樣的多元 channel |

> 如果你還在等 [humanlayer](https://humanlayer.dev) 的銷售推銷，恭喜你讀到這了。**如果你已經做了 [Factor 6](factor-06-launch-pause-resume.md) 跟 [Factor 7](factor-07-contact-humans-with-tools.md)，你就準備好做這條了**。

---

## 三大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Meet users where they are 用戶在哪你在哪** | 讓 AI 應用感覺像真人或數位同事，而不是「另一個我要切換上下文的 app」 |
| 2 | **Outer Loop Agents** | Agent 可被非人類觸發（事件 / cron / outage）。可工作 5、20、90 分鐘，在關鍵點主動找人類求助 / 回饋 / 審批 |
| 3 | **High Stakes Tools** | 因為人類隨時可以介入，agent 可以被授予「**寄外部 email / 改 production 資料**」這種高風險操作的權限。維持清楚的標準，你獲得**可審計性**與**對 agent 處理大事的信心** |

對 high stakes tools 的展開：呼應 [Factor 10「等 LLM 變更聰明」](factor-10-small-focused-agents.md#what-if-llms-get-smarter)——只要人類介入機制健全，agent 可以做越來越大的事。

---

## 為什麼這條依賴 Factor 6 與 7

**Factor 6**（launch/pause/resume API）提供 agent 「**被啟動 / 被恢復**」的入口。Factor 11 把這些入口擴展到多通道：

```
POST /agents/start                 ← 來自 dashboard
POST /webhook/slack                ← 來自 Slack
POST /webhook/email                ← 來自 SendGrid
POST /webhook/sms                  ← 來自 Twilio
GET /trigger/daily-9am             ← cron
```

每個 endpoint 內部都做兩件事：
1. 解析來源資料 → 統一成 `Event`
2. 建立或恢復 thread → push event → 進 agent loop

**Factor 7**（用 tool call 聯絡人類）讓 agent 能反向找人：

```python
class RequestHumanInput:
  intent: "request_human_input"
  channel: Literal["slack", "email", "sms"]   # ← 多通道支援
  question: str
  ...
```

LLM 可以根據場景選擇「**這次找誰、走什麼通道**」（緊急走 SMS、一般走 Slack、正式走 email）。

---

## 範例工作流

```
[cron 每天早上 9am]
   ↓
觸發 daily-standup-prep agent
   ↓
Agent 讀昨天的 PR / commits / Slack 對話（pre-fetch context, Appendix 13）
   ↓
Agent 草擬 standup 內容
   ↓
Agent: request_human_input(channel=slack, question="這份草稿 OK 嗎？")
   ↓
[暫停，thread 存進 DB]
   ↓
用戶在 Slack 回「再加上昨天的 deploy 結果」
   ↓
Slack webhook → 找到 thread → resume agent
   ↓
Agent 加上 deploy 結果，再次 request_human_input
   ↓
用戶 approve
   ↓
Agent: send_message(channel=slack, target="#engineering", content=standup)
   ↓
完成
```

整個流程橫跨 cron / Slack / DB，**但 agent 的核心邏輯不變**——只是 trigger 跟 reply 通道是參數化的。

---

## 與其他 Factor 的關聯

```
Factor 11 (從任何地方觸發 / 回覆)
   │
   ├── 依賴 Factor 6 (簡單 API) — trigger/reply 都是 launch/resume
   │
   ├── 依賴 Factor 7 (聯絡人類用 tool) — 多通道 reply 就是不同 channel 的 tool
   │
   ├── 啟用 Outer Loop Agent — 跨越「人 → 機」的方向限制
   │
   └── 配合 Factor 10 — 每個 micro-agent 都可以獨立被觸發 / 通知
```

---

## 實戰 Checklist

- [ ] 我有 webhook endpoint 接收至少 2 個外部 channel（Slack + email）
- [ ] 我能從 cron / scheduled job 觸發 agent
- [ ] Agent 的 reply 支援多通道（不只 console log）
- [ ] Webhook 來的 event 能正確 route 到對應 thread（thread_id 不丟）
- [ ] 我有測試「外部 channel 變動」不影響 agent 核心邏輯

---

## 延伸思考

### Q：怎麼處理同一個 thread 被多 channel 並發更新？

A：Thread 加 version field（optimistic lock），或用 queue 串行化更新（[Factor 6](factor-06-launch-pause-resume.md) 提過）。

### Q：那 PII 跟 channel 安全怎麼辦？

A：每個 channel 都有自己的 auth/permission 模型。Agent 在跨 channel 時要做 redaction：「Slack channel 的內容能轉發到 email 嗎？」這是業務決策，不是技術問題。在 [Factor 8](factor-08-own-your-control-flow.md) 的 control flow 裡插入 redaction hook。

### Q：那這條跟 multi-modal 有什麼關係？

A：Multi-modal（語音 / 圖像 / 影片）只是另一種 channel。同樣的「**入口統一成 event、出口 routing 到 channel**」模式。語音→文字、圖像→OCR/vision model 是 channel adapter 的職責。

---

## 接下來

➡️ [Factor 12: Agent 是 Stateless Reducer](factor-12-stateless-reducer.md)

最後一條（也是最哲學的一條）：把 agent 當成純函數 `(state, event) → next_state`，整個系統就具備 FP 的所有好處。
