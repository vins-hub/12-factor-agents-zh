[← 回 README](../README.md) · [← Factor 9](factor-09-compact-errors.md)

# Factor 10：小而專注的 Agent

> **原則句**：**不要做 monolithic agent，做小而專注的 agent**。一個 agent 只做一件事，3-10 步、最多 20 步以內結束。多個 micro-agent 在一個 mostly-deterministic 系統裡協作，就是 production-grade agent 應用的標準形態。

---

## 為什麼這條這麼關鍵

12-factor 裡這條可能是「**最影響架構決策**」的一條。它直接挑戰了「agent 就是要做大、做萬能」的直覺。

> 圖示：[1a0-small-focused-agents.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/1a0-small-focused-agents.png)

---

## 核心洞察：LLM 的根本限制

> The bigger and more complex a task is, the more steps it will take, which means a longer context window. As context grows, LLMs are more likely to get lost or lose focus.

**任務越大、步驟越多 → context window 越長 → LLM 越容易迷失。**

把 agent 鎖在 specific domain、3-10 步、最多 20 步以內，**保持 context window 可控、LLM 表現高**。

> #### As context grows, LLMs are more likely to get lost or lose focus
> 「Context 越長，LLM 越容易迷失或失焦。」

這句話可以當作整份 12-factor 的核心警句來記。

---

## 小而專注的 5 大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Manageable Context 可控 context** | 小 context window 直接帶來更好的 LLM 表現 |
| 2 | **Clear Responsibilities 職責清楚** | 每個 agent 有 well-defined scope，可單獨理解 |
| 3 | **Better Reliability 更可靠** | 複雜 workflow 中走火入魔的機率大幅降低 |
| 4 | **Easier Testing 好測試** | 小範圍 agent 容易寫 unit/integration test |
| 5 | **Improved Debugging 好 debug** | 出問題定位簡單，不用追蹤跨 module 狀態 |

---

## 「等 LLM 變更聰明就好了吧？」

最常被問的反問：**等模型 context window 變更大、推理更強，是不是這條就過時了？**

> tl;dr **yes**.

> Dex 的回答：是的，會放寬。但 small focused agent 的策略**現在就能交付結果**，同時準備好「等 LLM 變強了再緩慢擴展 agent scope」。

換句話說：**這條原則是「對的方向上的小步走」**，不是「等 LLM 變強再開始」。如果你重構過大型 deterministic codebase，你會點頭——任何時候都是「先把模組切小，需要 merge 再 merge」優於「先 monolith 寫到底，需要拆再拆」。

> 圖示：[1a5-agent-scope-grow.gif](https://github.com/humanlayer/12-factor-agents/blob/main/img/1a5-agent-scope-grow.gif)

---

## 「在能力邊界」的魔力

引用 [NotebookLM 團隊](https://open.substack.com/pub/swyx/p/notebooklm?selection=08e1187c-cfee-4c63-93c9-71216640a5f8&utm_campaign=post-share-selection&utm_medium=web)：

> I feel like consistently, the most magical moments out of AI building come about for me when I'm really, really, really just close to the edge of the model capability
> 「最神奇的 AI 體驗，都是在我把產品做到剛好擦著模型能力邊界的時候發生的。」

**Small focused agent 的精神**：找到模型能力的邊界，把 agent 切到剛好在邊界內側做磁感應。一旦超出邊界，就拆成兩個。

不管邊界在哪裡，**穩定地命中邊界本身就是護城河**（moat）。這需要工程紀律。

---

## Anti-pattern：Monolithic Agent

```
反例：一個「萬能助手」agent
   ↓
給它 50 個 tool（GitHub / Linear / Slack / Notion / DB / ...）
   ↓
讓它規劃 sprint、寫 ticket、code review、跑 deploy、回 Slack
   ↓
context window 很快超過 50K tokens
   ↓
LLM 迷失，反覆犯同一個錯
   ↓
80% 正確率天花板，無法上 production
```

---

## Pattern：Micro-Agent Composition

```
正例：多個小 agent 在 deterministic orchestrator 下協作

[orchestrator]
   ├── [sprint-planner agent]    (5 step: 讀 backlog → 排優先 → 估點數 → 排 sprint → 回報)
   ├── [ticket-writer agent]     (3 step: 讀規格 → 寫 ticket → 上 Linear)
   ├── [code-reviewer agent]     (8 step: 讀 diff → 跑 linter → 給意見 → ...)
   └── [deploy-bot agent]        (10 step: 確認 tag → 要審批 → 部署 staging → e2e → 部署 prod)
```

每個 agent：
- 只看到自己需要的 context（DB 查 → 餵進 thread）
- 只有 3-10 個 tool（足以完成本職）
- 步驟可預測（不會走入死胡同）

Orchestrator 是 deterministic code，負責「**這次任務該叫哪個 agent**」、「**前後 agent 的 input/output 怎麼接**」。

---

## 與其他 Factor 的關聯

```
Factor 10 (小而專注的 agent)
   │
   ├── 緩解 Factor 3 (context window 不會無限長)
   │
   ├── 緩解 Factor 9 (錯誤 spin out 的機率降低)
   │
   ├── 啟用 Factor 11 (每個 micro-agent 都可獨立被觸發)
   │
   ├── 反映 Factor 5 (每個 agent 自己的 thread，乾淨分離)
   │
   └── 配合 第 0 章「micro-agent」概念
```

---

## 實戰 Checklist

- [ ] 我的 agent 最多 10 個 tool（**超過就考慮拆**）
- [ ] 我的 agent 完成任務的中位數步數 ≤ 10 步
- [ ] 我的 agent context window 在任一時刻 ≤ 模型上限的 50%
- [ ] 我有 orchestrator（deterministic code）串連多個 agent
- [ ] 每個 agent 有自己的 thread / 不共用 thread
- [ ] 我能說清楚每個 agent 的「**單一職責**」一句話

---

## 延伸思考

### Q：怎麼判斷一個 agent 該不該拆？

A：信號：
- Step 數中位數超過 15
- 同一個 agent 用兩個完全不相關的 tool 子集（例如有 deploy tool 又有 customer support tool）
- LLM 在 prompt 裡需要「忘記 X，現在做 Y」這種切換指令
- 兩個操作的 stakeholders 不同（一個對 dev 負責、一個對 customer 負責）

### Q：拆完之後 agent 之間怎麼溝通？

A：兩種模式：
1. **Orchestrator 中介**：agent A 完成後回 result 給 orchestrator，orchestrator 決定要不要喚起 agent B
2. **直接 tool call**：agent A 有個 tool 叫 `call_agent_b`，把 task 包成 structured input 交給 B（這就是 [Factor 7](factor-07-contact-humans-with-tools.md) 的 agent→agent 延伸）

### Q：那 multi-step 推理（需要長思考）怎麼辦？

A：思考 ≠ 步驟。LLM 內部 CoT (chain-of-thought) 可以很長，但**對 agent 來說一次 LLM call 算一步**。所以「思考很長」的任務（如複雜 reasoning）可以一次完成。問題是「**很多次 tool 互動才能完成的任務**」——那種要拆。

---

## 接下來

➡️ [Factor 11: 從任何地方觸發，在用戶所在處回覆](factor-11-trigger-from-anywhere.md)

小而專注的 agent，意味著每個 agent 都該能被任何系統喚起、回覆任何 channel。
