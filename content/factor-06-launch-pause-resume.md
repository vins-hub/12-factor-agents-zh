[← 回 README](../README.md) · [← Factor 5](factor-05-unify-execution-state.md)

# Factor 6：簡單的 Launch / Pause / Resume API

> **原則句**：Agent 就是程式。我們對「程式」有四個基本期待：能被啟動、能被查詢、能被暫停、能被恢復、能被停止。**所有這些都應該透過簡單的 API 暴露**——尤其是「**在 tool 選好但尚未執行的瞬間**」的暫停能力。

---

## 為什麼這條重要

如果你寫過任何系統程式，這四個動詞是日常：

| 動詞 | Unix 對應 | Web service 對應 |
|---|---|---|
| Launch | `./my_program` | `POST /process` |
| Query | `ps`, `top` | `GET /process/:id` |
| Pause | `kill -STOP` | （難）|
| Resume | `kill -CONT` | （難，要 webhook + 狀態恢復）|

**Agent 也只是程式**，卻常常做不到後三項。多數 framework 沒辦法在「**LLM 選好了 tool，準備 execute 的那個瞬間**」按下暫停鍵。這正是 Factor 6 的痛點。

> 圖示：[165-pause-resume-animation.gif](https://github.com/humanlayer/12-factor-agents/blob/main/img/165-pause-resume-animation.gif)

---

## 四個基本能力

### 1. 簡單 API 啟動 agent

> It should be easy for users, apps, pipelines, and other agents to launch an agent with a simple API.

不管觸發者是：
- 用戶（從 UI 點按鈕）
- 另一個 app（內部 API 呼叫）
- Pipeline（CI/CD job）
- 另一個 agent（multi-agent 系統）

…都應該能用簡單 API 啟動 agent。**入口要統一、要 stateless 友善、要可被 retry**。

### 2. 暫停（長時操作時）

當 agent 需要等待長時間的東西，**deterministic code 應該能暫停 agent**：
- 等待 deploy pipeline 完成（5 分鐘）
- 等待人類審批（不確定時間）
- 等待 training job 完成（幾小時）

**Agent 暫停 ≠ 線程睡眠**。暫停是「把 thread 序列化進 DB，釋放 worker」。

### 3. 恢復（外部觸發）

> External triggers like webhooks should enable agents to resume from where they left off without deep integration with the agent orchestrator.

外部 webhook（Slack / GitHub / Stripe webhook 等）應該能 **resume agent**，不需要深度整合 agent orchestrator。

```python
# 恢復的入口可能就是一個普通 webhook
@app.post('/webhook')
def webhook(req: Request):
  thread_id = req.body.threadId
  thread = load_state(thread_id)
  thread.events.append({type: 'response_from_human', data: req.body})
  # 繼續跑 agent loop
```

### 4. 停止（trivial 但要有）

關閉 / 取消 agent。同樣要 first-class API。

---

## 為什麼這條跟 Factor 5、Factor 8 緊密相關

Factor 5 把狀態統一了 → 序列化 trivial → pause/resume 自然成立。

Factor 8 控制了 control flow → 你可以在**任意 switch case** 之前/之後切入 pause logic。

**這三條合起來**，你就能做到 framework 多半做不到的事：

> **在「LLM 選好 tool」與「execute tool」之間暫停。**

---

## 為什麼這個暫停點這麼關鍵

> **Note**: often AI orchestrators will allow for pause and resume, but not between the moment of tool selection and tool execution.

很多 orchestrator 支援暫停與恢復，**但不支援「tool 選好但尚未 execute」之間的暫停**。

為什麼這個暫停點關鍵？因為這是**人類審批**最自然的插入點：

```
LLM 說：「我要 deploy_backend(v1.2.3, prod)」
     ↓
[★ 暫停 ★]
     ↓
人類審核：「OK / 不要 / 改用 v1.2.2」
     ↓
（執行 / 取消 / 修改後執行）
```

如果你不能在這裡暫停，你只剩三個爛選項（[Factor 8](factor-08-own-your-control-flow.md) 會詳細談）：

1. 在 memory 裡 sleep 等審批 → 進程崩潰就全沒了
2. 限制 agent 只能跑 low-stakes operation → 沒實用價值
3. 給 agent full access 然後祈禱它不出包 → 早晚出事

---

## 跨 Factor 整合視角

這條 factor 跟 [Factor 5](factor-05-unify-execution-state.md)（unify state）和 [Factor 8](factor-08-own-your-control-flow.md)（own control flow）**緊密相關，但可以獨立實作**。

也可以搭配看：
- [Factor 7](factor-07-contact-humans-with-tools.md)：聯絡人類本身就是「暫停 → 等回覆 → 恢復」的最常見場景
- [Factor 11](factor-11-trigger-from-anywhere.md)：「**從任何地方觸發**」其實就是「**從任何地方 resume**」

---

## 實戰：典型 API 設計

### HTTP API 範例

```
POST   /agents/:type           啟動新 agent（return thread_id）
GET    /agents/threads/:id     查詢 agent 當前狀態
POST   /agents/threads/:id/pause    強制暫停
POST   /agents/threads/:id/resume   外部 resume（payload 是 new event）
DELETE /agents/threads/:id     停止 agent

POST   /webhook/:source       外部 webhook 入口（內部找對應 thread 並 resume）
```

### Resume 的核心邏輯

```python
async def resume_agent(thread_id: str, new_event: dict):
    thread = await db.load_thread(thread_id)         # 從 DB 撈完整 thread
    thread.events.append(new_event)                  # 加新事件
    next_step = await determine_next_step(thread_to_prompt(thread))
    # 接下來進 handle_next_step，可能再次暫停 / 完成 / 出錯
```

---

## 實戰 Checklist

- [ ] 我的 agent 可以用單一 HTTP POST 啟動，回傳 thread_id
- [ ] 我有方法把 thread state 完整序列化到 DB
- [ ] 我能用 thread_id 把 thread 從 DB 重建
- [ ] 我的 webhook 端點能用 thread_id 找到對應 thread 並 append event
- [ ] 我能在 tool 「選好但尚未執行」之間暫停（不只是執行完才能停）
- [ ] Resume 不要求 in-memory state（除了 cache）——重啟 worker 不影響 resume 成功

---

## 延伸思考

### Q：那 long-polling 跟 streaming 怎麼處理？

A：把 streaming response 當成多個 event：每段 chunk 是一個 event 進 thread。「在 streaming 中暫停」=「在某個 chunk 之後不再 append」。

### Q：分散式環境下，多個 worker 同時想 resume 同一個 thread？

A：用 thread-level lock（DB-level row lock、Redis lock、或者 thread 的 `version` 欄做 optimistic lock）。Resume 是 critical section。

### Q：序列化 thread 的時候不能存到 LLM 的 raw object 怎麼辦？

A：序列化只存 plain types（dict / list / str）。把 LLM-specific 物件（messages with proprietary types）拆成可序列化的中間表示——這也是 [Factor 3 (own your context)](factor-03-own-your-context-window.md) 給你的好處。

---

## 接下來

➡️ [Factor 7: 用 Tool Call 聯絡人類](factor-07-contact-humans-with-tools.md)

當你掌握了 pause/resume，最自然的應用就是「**讓 agent 主動找人類問問題**」——而這也只是一個 tool call。
