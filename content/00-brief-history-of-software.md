[← 回 README](../README.md)

# 第 0 章：軟體簡史 — 我們是怎麼走到 Agent 這一步的

> **核心句**：軟體一直都是 directed graph。Agent 的「承諾」是讓 LLM 在 runtime 決定 edges，但這個承諾在實務上撞牆了。**真正能上 production 的 agent，是把 LLM 「灑」進更大的 deterministic DAG 裡的 micro-agent**。

---

## 為什麼這章很重要

很多人學 agent 都從「拿 LangChain 跑個 quickstart」開始。這會給你一個錯誤的世界觀：以為 agent 是某種**全新的軟體類型**，於是接下來所有 debug、優化、擴展都用「新典範」的思路在搞。

作者 Dex 反過來建議：先從 60 年的軟體史回看，你會發現 agent 不是新東西，**它是 DAG 演進到「runtime 決定 edges」這一步的自然結果**。理解這個脈絡之後，你才能正確選擇「哪些地方該 deterministic、哪些地方該讓 LLM 決定」。

---

## 60 年的軟體演進史

### 60 年前：軟體就是 Directed Graph

老牌軟體工程把程式畫成流程圖（flow chart）不是沒道理的。**所有程式本質上都是一張 directed graph（DG，方向圖）**：節點是運算、邊是控制流。

> 圖示：[010-software-dag.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/010-software-dag.png)

### 20 年前：DAG Orchestrator 崛起

大約 20 年前，**DAG orchestrator**（有向無環圖編排器）變得流行：

- 經典：[Airflow](https://airflow.apache.org/)、[Prefect](https://www.prefect.io/)
- 新一代：[Dagster](https://dagster.io/)、[Inngest](https://www.inngest.com/)、[Windmill](https://www.windmill.dev/)

它們依然遵循 graph pattern，但加上了**可觀測性、模組化、重試、管理介面**等工程能力。換句話說，業界花了 20 年把 DAG 編排這件事做到 production-grade。

### 10-15 年前：DAG + ML

當 ML 模型開始實用，業界開始在 DAG 裡**摻入 ML 步驟**：「把這欄文字摘要進新欄」、「按嚴重度分類這些 support tickets」。

但本質上，這還是 deterministic 軟體，只是某些節點換成了 ML 推論。

---

## Agent 的「承諾」：丟掉 DAG

這就是 agent 真正激進的地方：**不再由工程師預先設計 DAG**，而是給 LLM 一個目標 + 一組可能的轉移（transitions），**讓 LLM 在 runtime 自己決定路徑**。

> 比喻：以前你寫地圖；現在你只給 LLM 城市的「路口集合」，讓它自己選路。

承諾很美：
1. 寫更少程式碼；
2. 從錯誤中自動恢復；
3. LLM 可能找到工程師想不到的解法。

### Agent 的最小迴圈（4 步驟）

```python
initial_event = {"message": "..."}
context = [initial_event]
while True:
  next_step = await llm.determine_next_step(context)
  context.append(next_step)

  if (next_step.intent === "done"):
    return next_step.final_answer

  result = await execute_step(next_step)
  context.append(result)
```

**程式碼解讀**：

| 行 | 意義 | 對應 factor |
|---|---|---|
| `initial_event` | 起始事件（user 訊息 / cron / webhook） | Factor 11（從任何地方觸發） |
| `context = [...]` | 累積式 context window | Factor 3（擁有你的 context） |
| `llm.determine_next_step(context)` | LLM 看完整 context，輸出結構化 JSON | Factor 1（自然語言 → tool call）、Factor 4（tool 是 structured output）|
| `if next_step.intent === "done"` | switch statement | Factor 8（擁有 control flow）|
| `context.append(result)` | 把結果存回 context（業務狀態與執行狀態合一）| Factor 5（統一狀態）、Factor 9（錯誤也壓進去）|

---

## 為什麼這個 loop pattern 撞牆了

**最大問題（簡單到只有一條）**：

> Agent 一旦 context window 太長就會「迷路」，反覆嘗試同一個壞 approach。

寫過 Cursor / Claude Code 這類 agentic coding 工具的人都遇過這個：對話一長就要開新 chat。

更狠的論點：

> **就算模型支援越來越長的 context window，你永遠會用「短、聚焦的 prompt + context」拿到更好的結果。**

絕大多數 builders 在發現「**超過 10-20 turns 就 LLM 救不回來**」之後，都把純 loop 模式擱置了。即便 90% 正確，對 customer-facing 產品也遠遠不夠。**你能接受一個 10% 機率就崩潰的 web app 嗎？**

> 引用 [@swyx](https://x.com/swyx/status/1932125643384455237) 的補充（2025-06-09）：他用了類似的論述強化這個觀察。

---

## 真正可行：Micro-Agent

務實的做法是：**把 agent pattern「灑」進更大的 deterministic DAG 裡**。

```
[deterministic step] → [deterministic step] → [micro-agent (5-10 steps)] →
[deterministic step] → [deterministic step] → [另一個 micro-agent] → ...
```

問題：「那為何還要 agent？」

答案：**LLM 最擅長的事情是「**解讀人類的自由文字回饋、把它翻譯成 workflow 步驟**」**。當你把它鎖在一個 well-scoped 的任務裡（5-10 步以內），它就不會 spin out。

> **「讓語言模型管理 well-scoped 的任務集合，可以輕鬆整合即時人類回饋，而不會 spin out 成 context error loop」**

對應 [Factor 1](factor-01-natural-language-to-tool-calls.md)、[Factor 3](factor-03-own-your-context-window.md)、[Factor 7](factor-07-contact-humans-with-tools.md)。

---

## 真實案例：Deploybot

這是 Humanlayer 在 production 跑的 [deploybot](https://github.com/got-agents/agents/tree/main/deploybot-ts) 流程：

| 角色 | 動作 |
|---|---|
| Human | Merge PR 到 GitHub main |
| Deterministic Code | 部署到 staging |
| Deterministic Code | 跑 e2e tests against staging |
| Deterministic Code | 把控制權交給 agent，初始 context: "deploy SHA 4af9ec0 to production" |
| **Agent** | 呼叫 `deploy_frontend_to_prod(4af9ec0)` |
| Deterministic Code | 跟人類請求審批 |
| Human | 拒絕，回饋「can you deploy the backend first?」 |
| **Agent** | 解讀人類回饋 → 呼叫 `deploy_backend_to_prod(4af9ec0)` |
| Deterministic Code | 請求審批 |
| Human | 同意 |
| Deterministic Code | 執行 backend deploy |
| **Agent** | 呼叫 `deploy_frontend_to_prod(4af9ec0)` |
| Deterministic Code | 請求審批 |
| Human | 同意 |
| Deterministic Code | 執行 frontend deploy |
| **Agent** | 判定任務完成 |
| Deterministic Code | 跑 e2e tests against prod |

注意：

1. Agent 只有 5-10 步的小流程。
2. 沒給 agent 一大堆 tool。
3. LLM 在這裡的**唯一價值是解讀「can you deploy the backend first?」這種人類自然語言回饋**。
4. 真正的「執行」全部是 deterministic code 做的（agent 只 propose，不 execute）。

---

## 那「agent」到底是什麼？

把 hype 拿掉，agent 只是 **4 個元件**：

| 元件 | 意義 | 對應 factor |
|---|---|---|
| **prompt** | 告訴 LLM 怎麼行為、有哪些 tool 可用，輸出是 JSON 描述下一步 | Factor 2 |
| **switch statement** | 根據 LLM 回的 JSON 決定要做什麼 | Factor 8（部分）|
| **accumulated context** | 累積已發生的事件與結果 | Factor 3 |
| **for loop** | 持續呼叫 LLM 直到「Terminal」tool call | Factor 8 |

> 圖示：[040-4-components.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/040-4-components.png)

從 deploybot 案例可看出，**擁有 control flow + context 累積**有幾個好處：

1. **可在 switch + for loop 中 hijack**：暫停等人類、等 long-running task。
2. **context window 可序列化 → 可 pause/resume**。
3. **prompt 可被優化**：你決定怎麼把「目前發生了什麼」傳給 LLM。

---

## 為什麼要 12 條原則

Dex 訪談 100+ SaaS builders 後的觀察，多數人的旅程長這樣：

1. 決定做 agent；
2. UX、產品設計；
3. 想快速啟動 → 抓 `$FRAMEWORK` 開始 build；
4. 衝到 70-80% 品質；
5. 發現 80% 對 customer-facing 不夠；
6. 想突破 80% 要 reverse-engineer 整個 framework；
7. **整個砍掉重練**。

12-factor 的目的：**把可以模組化拿走的「小 agent 原則」抽出來，讓你不用 greenfield rewrite，直接灑進現有 codebase**。

> 「我見過建構者把 high-quality AI 軟體交到客戶手上最快的方式，就是把這些 modular concepts 從 agent 拿出來，灑進現有產品。」

---

## 本章 Checklist

讀完這章之後你應該能回答：

- [ ] 為什麼「LLM + tool + loop until done」這個樸素 pattern 撞牆？（答：context 一長就迷路）
- [ ] Micro-agent 跟 monolithic agent 的差別是什麼？（答：5-10 step、scope 收斂、deterministic code 在外圍）
- [ ] Agent 的 4 個元件是哪 4 個？（答：prompt / switch / context / for loop）
- [ ] 為什麼 deploybot 不讓 agent 直接 execute deploy？（答：審批要由 deterministic code 攔截，agent 只 propose）

---

## 接下來

➡️ [Factor 1: 自然語言 → Tool Calls](factor-01-natural-language-to-tool-calls.md)

把 LLM 最值錢的能力——「**把人話翻譯成結構化 JSON**」——拿出來單獨理解。
