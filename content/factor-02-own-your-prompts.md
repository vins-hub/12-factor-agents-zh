[← 回 README](../README.md) · [← Factor 1](factor-01-natural-language-to-tool-calls.md)

# Factor 2：擁有你的 Prompt

> **原則句**：**不要把 prompt engineering 外包給 framework**。Prompt 是 application 邏輯與 LLM 之間最重要的介面，必須當作 first-class code 來寫、測、迭代。

---

## 為什麼這條這麼重要

Prompt 決定 LLM 表現的上限。但絕大多數 framework 把 prompt 藏在抽象層後面，原因是「方便 onboarding」。代價是：

1. **你不知道 LLM 真正收到的 token 是什麼**——debug 時黑盒。
2. **想 fine-tune 某個邊角 case 時，得 reverse engineer framework 的 prompt template**。
3. **想換 prompt engineering 技術（chain-of-thought / few-shot / role hacking）時，被框架擋住**。

> 圖示：[120-own-your-prompts.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/120-own-your-prompts.png)

> 這也[不是什麼新建議](https://hamel.dev/blog/posts/prompt/)。Hamel Husain 等很多人都講過。

---

## 反例：Framework 的黑盒

很多 framework 給你這種 API：

```python
agent = Agent(
  role="...",
  goal="...",
  personality="...",
  tools=[tool1, tool2, tool3]
)

task = Task(
  instructions="...",
  expected_output=OutputModel
)

result = agent.run(task)
```

**這對快速啟動很棒**——你可能拿到了 framework 作者精心調教的 TOP NOTCH prompt 範本。

**但 production 時你會痛**：
- 你想加一句「Always think about what to do first」——藏在 framework 哪裡？
- 你想改 system role 結尾的格式——找不到入口。
- 你想做 A/B test 兩種 prompt——framework 不支援版本管理。

---

## 正解：把 Prompt 當 First-Class Code

```rust
function DetermineNextStep(thread: string) -> DoneForNow | ListGitTags | DeployBackend | DeployFrontend | RequestMoreInformation {
  prompt #"
    {{ _.role("system") }}
    
    You are a helpful assistant that manages deployments for frontend and backend systems.
    You work diligently to ensure safe and successful deployments by following best practices
    and proper deployment procedures.
    
    Before deploying any system, you should check:
    - The deployment environment (staging vs production)
    - The correct tag/version to deploy
    - The current system status
    
    You can use tools like deploy_backend, deploy_frontend, and check_deployment_status
    to manage deployments. For sensitive deployments, use request_approval to get
    human verification.
    
    Always think about what to do first, like:
    - Check current deployment status
    - Verify the deployment tag exists
    - Request approval if needed
    - Deploy to staging before production
    - Monitor deployment progress
    
    {{ _.role("user") }}

    {{ thread }}
    
    What should the next step be?
  "#
}
```

（上例用 [BAML](https://github.com/boundaryml/baml) 生成 prompt，但你愛用任何 prompt tool、甚至手工 template 都可以。）

### 程式碼解讀

| 元素 | 意義 |
|---|---|
| `function DetermineNextStep(thread: string) -> ...` | 簽名宣告：輸入是 thread 字串，輸出是 5 個可能 union 之一。**這個簽名本身就是 prompt 的契約**。 |
| `{{ _.role("system") }}` / `{{ _.role("user") }}` | BAML 語法，渲染成標準 ChatML messages。你看得到、改得到。 |
| 中間那段 instructions | 你親手寫的 system prompt，每個字都在你 git diff 看得到。 |
| `{{ thread }}` | 把累積的 context 塞進來（呼應 [Factor 3](factor-03-own-your-context-window.md)）。 |
| 結尾 `What should the next step be?` | 給 LLM 的最後一推。 |

> 那個簽名看起來怪怪的？沒錯，那是 union return type，會在 [Factor 4 - Tool 只是 structured output](factor-04-tools-are-structured-outputs.md) 解釋。

純 TypeScript 版的簽名長這樣：

```typescript
function DetermineNextStep(thread: string) -> DoneForNow | ListGitTags | DeployBackend | DeployFrontend | RequestMoreInformation {
```

---

## 擁有 Prompt 的 5 大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Full Control 完全控制** | 你寫的每一個字 LLM 都會收到，沒有抽象層偷改你 prompt。 |
| 2 | **Testing & Evals 可測試** | Prompt 就是 code，你可以為它寫 test、跑 eval、量化 regression。 |
| 3 | **Iteration 快速迭代** | 看到 production 結果不好，直接改一行 prompt push 上去——不用等 framework release。 |
| 4 | **Transparency 透明** | debug 時你看得到 LLM 真正收到什麼。 |
| 5 | **Role Hacking 進階技巧** | 用 nonstandard 的 user/assistant role 用法，例如 OpenAI 早期非 chat 的 completions API、所謂的「model gaslighting」技術。 |

---

## 記住這句話

> **Your prompts are the primary interface between your application logic and the LLM.**
> 你的 prompt 是 application 邏輯與 LLM 之間最主要的介面。

完全控制 prompt，才能拿到 production-grade agent 所需的彈性。

> 我不知道什麼 prompt 最好，但我知道你會想**有彈性能去試所有可能**。

---

## 反例延伸：什麼狀況其實可以暫時用 framework prompt？

- POC 階段，目標是 48 小時驗證「這個產品有沒有 PMF」——可以。
- 內部 tool、容忍 60-70% 正確率——可以。
- Toy demo——可以。

但**任何要交到 customer 手上的 feature**，你都需要在某個時間點把 prompt 拿回來。越早拿回來，後面越省事。

---

## 與其他 Factor 的關聯

```
Factor 2 (你寫的 prompt)
   │
   ├── 餵給 → Factor 1 (LLM 把自然語言翻成 tool call 的能力，取決於 prompt 寫得多好)
   │
   ├── 描述 → Factor 4 (prompt 裡的「可能輸出」就是 tool schema)
   │
   ├── 注入 → Factor 3 (prompt template 裡的 {{ thread }} 是 context window)
   │
   └── 影響 → Factor 9 (error message 怎麼壓回去，要靠 prompt 教 LLM 怎麼解讀)
```

---

## 實戰 Checklist

- [ ] 我的 prompt 存在 git 裡，每次改動都有 commit history
- [ ] 我可以用 grep 找到我所有 prompt 的內容（沒有藏在 framework 黑盒裡）
- [ ] 我有 prompt 的單元測試 / eval（給定一組輸入，斷言輸出符合預期）
- [ ] 我能 5 分鐘內把目前 prompt 切換成另一版本做 A/B test
- [ ] 我知道我用的 LLM provider 在 prompt 上的 token 計算方式，並有監控
- [ ] 換 LLM provider（Anthropic ↔ OpenAI）時，我能在不改 application code 的情況下調整 prompt template

---

## 延伸思考

### Q：那我該用 BAML 嗎？

A：BAML 是個不錯的選擇（type-safe prompt + 多 LLM provider 抽象 + schema-aligned parsing）。但你也可以用：
- 純 string template + dataclass schema
- LangChain / LlamaIndex 的 prompt template（但要把 prompt 本身存自家 repo）
- Mustache / Jinja
- 完全手工 f-string

關鍵是「**你能 git diff 到完整 prompt**」，技術選型次要。

### Q：Prompt 怎麼測試？

A：把 prompt 當 pure function：給定（system instructions + thread context），斷言 LLM 在多次採樣下大致輸出某種結構/含某些 keyword/通過 schema 校驗。常見技巧：
- Snapshot test（這版 prompt 對這個 thread 應該大致回這種 intent）
- LLM-as-judge eval（用另一個 LLM 評估輸出是否符合預期）
- Production trace replay（把線上 thread 重跑，看 prompt 變動後輸出有沒有 regression）

---

## 接下來

➡️ [Factor 3: 擁有你的 Context Window](factor-03-own-your-context-window.md)

Prompt 是你寫的指令，context 是「**到目前為止發生了什麼**」。兩個合起來才是 LLM 真正看到的輸入——而 context 的 engineering 比 prompt 還要關鍵。
