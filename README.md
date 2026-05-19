# 12-Factor Agents（繁體中文精解版）

> 來源：[humanlayer/12-factor-agents](https://github.com/humanlayer/12-factor-agents) by Dex Horthy
> 譯註版本：v1.0 · 2026-05-19 · vins-hub/vinshub
> 授權：原文 CC BY-SA 4.0 / 程式碼 Apache 2.0；譯註與延伸詮釋同樣以 CC BY-SA 4.0 釋出。

---

## 為什麼要讀這份文件

如果你曾經有過以下任何一種挫敗：

- 用了 LangChain / CrewAI / AutoGen 拚到 70% 品質，剩 30% 怎麼磨都磨不到 production；
- agent 跑超過 10 步就「走火入魔」，反覆執行同一個錯誤；
- 想中斷一個 agent 等待人類審批，但 framework 不支援 tool selection 跟 invocation 之間的暫停；
- prompt 被 framework 包成黑盒，想 fine-tune 卻找不到入口；
- 把 agent 當成 magical entity 在設計，結果 debug 時毫無頭緒。

那這份文件就是寫給你的。

作者 Dex Horthy（HumanLayer 創辦人）的核心論點只有一句：

> **真正能上線的 agent，絕大多數時候只是「穿插了 LLM 步驟的 deterministic 軟體」，而不是「丟個 prompt 給 LLM 然後 loop until done」。**

12 條原則，是把「LLM 應用要能上 production」這個目標，拆成 12 條可以被任何資深工程師理解、實作、測試、debug 的模組化準則。**它不是又一個 framework，而是一張你抄回自家 codebase 就能用的設計圖。**

---

## 心智模型（你讀完所有文件後應該記住這張圖）

```
                          ┌──────────────────────────┐
                          │   你的 deterministic      │
                          │   業務軟體 (95% 的程式)    │
                          │                          │
                          │   ┌────────────────┐      │
                          │   │  micro-agent   │      │
                          │   │  (5-10 steps)  │      │
                          │   │   ↓ ↓ ↓        │      │
                          │   │   LLM 點綴在   │      │
                          │   │   決策 / 解讀 / │      │
                          │   │   翻譯 處      │      │
                          │   └────────────────┘      │
                          │                          │
                          │   (其他 micro-agents...)   │
                          └──────────────────────────┘

  你擁有：control flow · context window · prompt · state
  LLM 負責：解讀自然語言、輸出結構化下一步、從錯誤訊息中找出路
```

把 LLM 當成「**可配置的、無狀態的、容易被 long context 搞瘋的 reducer 函數**」，而不是「**萬能 magic 助手**」，是這 12 條原則背後的世界觀。

---

## 12 條原則速查表

| # | 原則 | 一句話精髓 | 對應你 codebase 的物件 |
|---|---|---|---|
| 0 | [軟體簡史](content/00-brief-history-of-software.md) | 60 年的 DAG 演進史告訴我們：agent 也只是程式 | 你的 service / orchestrator |
| 1 | [自然語言 → Tool Call](content/factor-01-natural-language-to-tool-calls.md) | LLM 最值錢的能力是把人話翻譯成 JSON | `parse_intent()` |
| 2 | [擁有你的 Prompt](content/factor-02-own-your-prompts.md) | 不要把 prompt engineering 外包給 framework | `prompts/*.baml` |
| 3 | [擁有你的 Context Window](content/factor-03-own-your-context-window.md) | Everything is context engineering | `thread_to_prompt()` |
| 4 | [Tool 只是 structured output](content/factor-04-tools-are-structured-outputs.md) | Tool call 不是函式呼叫，是 LLM 輸出的 JSON | `class CreateIssue:` |
| 5 | [統一執行狀態與業務狀態](content/factor-05-unify-execution-state.md) | 一條 event thread 就是真相的唯一來源 | `class Thread:` |
| 6 | [簡單的 Launch / Pause / Resume API](content/factor-06-launch-pause-resume.md) | Agent 是程式，要能像 program 一樣被啟停 | `POST /agent`, `webhook` |
| 7 | [用 Tool Call 聯絡人類](content/factor-07-contact-humans-with-tools.md) | `request_human_input` 也只是一個 tool | `class RequestHumanInput:` |
| 8 | [擁有你的 Control Flow](content/factor-08-own-your-control-flow.md) | Switch + for loop 在你手上，你才能 hijack | `handle_next_step()` |
| 9 | [把錯誤壓縮進 Context Window](content/factor-09-compact-errors.md) | LLM 看得懂 stack trace，給它自我修復的機會 | `try/except → events.append({type: 'error'})` |
| 10 | [小而專注的 Agent](content/factor-10-small-focused-agents.md) | 3-10 步、最多 20 步，超過就拆 | 多個 micro-agents |
| 11 | [從任何地方觸發、在用戶所在處回覆](content/factor-11-trigger-from-anywhere.md) | Slack / email / cron / webhook 都該能起 agent | 多入口 router |
| 12 | [Agent 是 Stateless Reducer](content/factor-12-stateless-reducer.md) | `agent(thread) → next_event`，純函數最美 | `(state, event) → state'` |
| 13 | [附錄：盡可能 Pre-fetch Context](content/appendix-13-pre-fetch.md) | 已知會用到的資料，不要讓 LLM 自己 round-trip 去拿 | `git_tags = fetch(); prompt(..., git_tags)` |

---

## 學習路徑（建議照此順序）

### 路徑 A：完整理論派（4-6 小時）

1. **第 0 章**：軟體簡史 → 建立「agent 也是 DAG，只是 LLM 在 runtime 決定 edges」的世界觀。
2. **Factor 1 → 4**：理解 agent 最底層的 4 個原子（自然語言、prompt、context、tool）。
3. **Factor 5 → 8**：理解 agent 作為一個可暫停可恢復的程式（state、API、人類介入、control flow）。
4. **Factor 9 → 12**：理解 agent 的工程性（錯誤、規模、入口、純函數性）。
5. **Appendix 13**：實戰優化技巧。

### 路徑 B：直接解決痛點（30 分鐘）

| 你的痛點 | 直接跳到 |
|---|---|
| Agent 走火入魔、context 越來越長 | [Factor 3](content/factor-03-own-your-context-window.md) + [Factor 10](content/factor-10-small-focused-agents.md) |
| 想做 human-in-the-loop 審批 | [Factor 7](content/factor-07-contact-humans-with-tools.md) + [Factor 6](content/factor-06-launch-pause-resume.md) |
| Framework 黑盒、prompt 不可控 | [Factor 2](content/factor-02-own-your-prompts.md) |
| Agent 失敗無法重試 / 自癒 | [Factor 9](content/factor-09-compact-errors.md) |
| 想從 Slack / cron 觸發 agent | [Factor 11](content/factor-11-trigger-from-anywhere.md) |
| Agent 狀態管理混亂 | [Factor 5](content/factor-05-unify-execution-state.md) + [Factor 12](content/factor-12-stateless-reducer.md) |
| Prompt 裡塞 `list_git_tags` 但每次都會用到 | [Appendix 13](content/appendix-13-pre-fetch.md) |

### 路徑 C：給 PM / 決策者（10 分鐘）

只讀 [軟體簡史](content/00-brief-history-of-software.md) + [Factor 10](content/factor-10-small-focused-agents.md)，搞懂為何「**全押 framework 的 greenfield rewrite 是 anti-pattern**」就夠。

---

## 與 Heroku 12-Factor Apps 的對照

原版 [12factor.net](https://12factor.net) 是 2011 年 Heroku 寫的、教大家怎麼寫 cloud-native web service 的 12 條原則（codebase / dependencies / config / backing services / build-release-run / processes / port binding / concurrency / disposability / dev-prod parity / logs / admin processes）。

Dex 借用了這個命名，但**思考層次不同**：

- 12-Factor Apps：怎麼讓你的 web service 在雲端可 scale、可 deploy、可 reproduce。
- 12-Factor Agents：怎麼讓你的 LLM 應用可 control、可 debug、可 resume、可被人類審批。

兩者的共同精神：**抽象與框架是雙面刃；當你需要 production-grade 的可控性時，請拿回主導權**。

---

## 反 framework？不是

作者很清楚地說（見 README disclaimer）：

> 這 12 條原則**不是**在攻擊 LangChain / CrewAI / LangGraph / Griptape 之類的 framework，它們讓 AI 生態加速、讓人快速 POC。但**framework 的最佳定位是「快速起跑 + 可以拆解成原則」**，而不是「拿來就直接上 production」。

正確的心態：
1. 用 framework 三天做 POC，驗證問題值不值得做。
2. 量產時，把 framework 給你的東西**對應回這 12 條原則**，然後逐項拿回控制權。
3. 90% 的情況下，你會留下 5% 的 framework 元件，自己重寫 95%。

---

## 程式碼風格說明

原文範例混用 Python / TypeScript / BAML 三種語法。本譯註版本：

- **保留原始程式碼不翻譯**（變數名、函式名都是 API contract，翻譯反而會誤導）。
- **註解全面中文化**（解釋 why，不是 what）。
- **每段重要 code 後加「程式碼解讀」段落**（拆解每一行的意圖與其他 factor 的關聯）。

---

## 目錄

```
12-factor-agents-zh/
├── README.md                          ← 你正在讀
└── content/
    ├── 00-brief-history-of-software.md
    ├── factor-01-natural-language-to-tool-calls.md
    ├── factor-02-own-your-prompts.md
    ├── factor-03-own-your-context-window.md
    ├── factor-04-tools-are-structured-outputs.md
    ├── factor-05-unify-execution-state.md
    ├── factor-06-launch-pause-resume.md
    ├── factor-07-contact-humans-with-tools.md
    ├── factor-08-own-your-control-flow.md
    ├── factor-09-compact-errors.md
    ├── factor-10-small-focused-agents.md
    ├── factor-11-trigger-from-anywhere.md
    ├── factor-12-stateless-reducer.md
    └── appendix-13-pre-fetch.md
```

每篇結構統一：

1. **原則句**：一句話濃縮這個 factor。
2. **為什麼**：first principles 推導出來的理由。
3. **反例**：常見的錯誤做法與後果。
4. **原文要點 + 程式碼**：保留原始範例，加註中文解讀。
5. **與其他 factor 的關聯**：這條原則不是孤立的，畫出依賴圖。
6. **實戰 Checklist**：你可以照著套用的具體檢查項。
7. **延伸思考**：作者沒寫但值得想的。

---

## 開始閱讀

➡️ [第 0 章：軟體簡史 — 我們是怎麼走到 agent 這一步的](content/00-brief-history-of-software.md)

或從速查表挑一個你最痛的點開始。

---

## 譯註者語

本譯註版由 vins-hub 維護。原作者 Dex Horthy 用 1000+ 行 markdown 講透了一件事：
**「agent 本質上是軟體，且只有當你把它當軟體在工程化時，它才能 production-ready。」**

讀完這 14 篇之後，你寫 agent 的方式會永久改變。
