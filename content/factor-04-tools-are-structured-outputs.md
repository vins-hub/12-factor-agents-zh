[← 回 README](../README.md) · [← Factor 3](factor-03-own-your-context-window.md)

# Factor 4：Tools 只是 Structured Outputs

> **原則句**：Tool 不是什麼神秘的東西。Tool call 在本質上**只是 LLM 輸出一段結構化 JSON，描述你的 deterministic code 該做什麼**。LLM 決定「做什麼」，你的 code 控制「怎麼做」。

---

## 為什麼這條重要

「Tool」這個詞被 framework 行銷得很玄。聽起來像 LLM 真的有某種「呼叫函式」的超能力。**但事實是**：

- LLM 不會「呼叫」任何東西。
- LLM 唯一做的事情是「**輸出一段 JSON**」。
- 那段 JSON 到底要不要觸發 `stripe.paymentlinks.create(...)`，是**你的程式碼**決定的。

理解這個之後，你會獲得巨大的自由度：
- 同一個 tool intent，可以在不同情境下做不同事（dev 環境 dry-run、prod 環境真執行）。
- 可以在 tool 執行前插入 human approval、rate limiting、permission check。
- 可以把「等待」、「快取」、「重試」這些非函式的概念都包成 tool。

> 圖示：[140-tools-are-just-structured-outputs.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/140-tools-are-just-structured-outputs.png)

---

## 核心範例

假設有兩個 tool：`CreateIssue` 和 `SearchIssues`。「請 LLM 從幾個 tool 中選一個」這件事，本質上就是「**請 LLM 輸出能被 parse 成這幾種型別之一的 JSON**」。

```python
class Issue:
  title: str
  description: str
  team_id: str
  assignee_id: str

class CreateIssue:
  intent: "create_issue"
  issue: Issue

class SearchIssues:
  intent: "search_issues"
  query: str
  what_youre_looking_for: str
```

**程式碼解讀**：

| 元素 | 意義 |
|---|---|
| `Issue` | 業務領域型別（title / description / team_id / assignee_id）|
| `intent: "create_issue"` | 用 literal type 標記 intent；這就是「tool 名稱」|
| `CreateIssue` / `SearchIssues` 兩個 class | LLM 的可能輸出是「這兩個 class 的 union」 |

你可以把這個 schema 餵給：
- Anthropic / OpenAI 的 function calling API
- Structured output mode
- JSON schema constrained generation
- BAML 的 schema-aligned parsing
- 純 prompt + 後處理 parser

**選哪一種是工程取捨，不影響原則**。

---

## 模式拆解（3 步驟）

```
1. LLM outputs structured JSON
2. Deterministic code executes the appropriate action (like calling an external API)
3. Results are captured and fed back into the context
```

| 步驟 | 誰負責 | Factor 對應 |
|---|---|---|
| 1. LLM 輸出 JSON | LLM | Factor 1 |
| 2. Deterministic code 執行 | 你 | Factor 8 |
| 3. 結果寫回 context | 你 | Factor 3 / 5 |

這建立了一條乾淨的分離：**LLM 負責決策，你的 code 控制 how**。

> **Just because an LLM "called a tool" doesn't mean you have to go execute a specific corresponding function in the same way every time.**
> LLM 「呼叫」了一個 tool 不代表你每次都要用同樣方式執行對應函式。

---

## Switch Statement 範例（回顧 Factor 1）

```python
if nextStep.intent == 'create_payment_link':
    stripe.paymentlinks.create(nextStep.parameters)
    return # 或你想做的其他事
elif nextStep.intent == 'wait_for_a_while': 
    # do something monadic idk（做點 monadic 的事，不知道）
else: # 模型呼叫了我們不認識的 tool
    # 做其他處理
```

注意 `'wait_for_a_while'` 這個 intent——**它根本不是「呼叫一個 API」，而是「停下來等」**。這正是 Factor 4 想表達的：tool 可以是任何 intent，不限於「執行 deterministic function」。

> **下一步可能不像「呼叫一個 pure function 拿結果」那麼原子化**。當你把 tool call 想成「LLM 輸出 JSON 描述 deterministic code 該做什麼」，你就解鎖了大量彈性。

把這條跟 [Factor 8 (own your control flow)](factor-08-own-your-control-flow.md) 搭起來看。

---

## 反例：把 tool 當成「LLM 自動呼叫的 API」

```python
# 反模式
agent = Agent(tools=[stripe_api, slack_api, github_api])
result = agent.run("create a payment link for $750 to Terri")
# 期待 agent 「自動」呼叫 stripe API、回傳結果
```

**為什麼壞**：
- 你完全不知道 framework 在 stripe API 呼叫前做了什麼前處理 / 後處理
- 想加 human approval、想做 dry-run、想 mock 都沒入口
- Error handling 全部托管給 framework

**正解**：
- LLM 只輸出 `{intent: 'create_payment_link', amount: 750, ...}`
- 你的 deterministic code 拿到這個 JSON 後，自己決定要不要呼 stripe、什麼時候呼、怎麼處理錯誤

---

## 「Plain Prompting / Tool Calling / JSON Mode / Structured Output」之爭

關於哪一種輸出機制最好，業界討論很多，**這份指南不選邊站**。給你三個延伸資源自己讀：

- [Prompting vs JSON Mode vs Function Calling vs Constrained Generation vs SAP](https://www.boundaryml.com/blog/schema-aligned-parsing)
- [When should I use function calling, structured outputs, or JSON mode?](https://www.vellum.ai/blog/when-should-i-use-function-calling-structured-outputs-or-json-mode#:~:text=We%20don%27t%20recommend%20using%20JSON,always%20use%20Structured%20Outputs%20instead)
- [OpenAI JSON vs Function Calling](https://docs.llamaindex.ai/en/stable/examples/llm/openai_json_vs_function_calling/)

**重點**：不管你選哪一個，原則不變——LLM 輸出結構化資料，你的 code 解讀並執行。

---

## 與其他 Factor 的關聯

```
Factor 4 (tool 只是結構化輸出)
   │
   ├── 被 Factor 1 (自然語言→JSON) 直接體現
   │
   ├── 由 Factor 2 (你的 prompt) 教 LLM 怎麼生產
   │
   ├── 餵給 Factor 8 (control flow 接手執行)
   │
   ├── 結果寫進 Factor 3 (context window)
   │
   └── 特例：Factor 7 (聯絡人類也是一個 tool)
```

---

## 實戰 Checklist

- [ ] 我的所有 tool 都有明確的 schema（型別 + intent literal）
- [ ] 我的 switch statement 涵蓋所有 tool intent + `else` 兜底
- [ ] 我可以為「同一個 intent」實作多種執行策略（dev / staging / prod 不同行為）
- [ ] 我能在 tool 執行前插入 hook（rate limit、permission check、human approval）
- [ ] 我的 tool result 都會被結構化寫回 context
- [ ] 我不依賴 framework 的 tool dispatcher，自己掌握分發邏輯

---

## 延伸思考

### Q：那 MCP（Model Context Protocol）呢？

A：作者明說「我不討論 MCP，但你應該看得出它怎麼 fit in」。把 MCP 當成「tool definition 的傳輸標準」即可——它沒改變 Factor 4 的本質（tool 還是 structured output），只是讓 tool schema 跨 server 共享。

### Q：那 agent 之間呼叫 tool 呢（Agent → Agent）？

A：同樣模式。Agent A 輸出 JSON 描述「我要 agent B 做什麼」，你的 deterministic code 把這 JSON 路由給 agent B。Tool call 是 agent 之間溝通的通用協定。

### Q：可以把「LLM 自我反思」也當成 tool 嗎？

A：可以。`{intent: 'reflect', current_state: "...", question: "did I miss something?"}` 就是個合理 tool。它的「執行」是再叫一次 LLM 做 critique。

---

## 接下來

➡️ [Factor 5: 統一執行狀態與業務狀態](factor-05-unify-execution-state.md)

LLM 輸出 JSON、你的 code 執行、結果寫回 context——這條 thread 就同時是「執行狀態」也是「業務狀態」。不用分開存。
