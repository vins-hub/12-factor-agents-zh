[← 回 README](../README.md) · [← Factor 2](factor-02-own-your-prompts.md)

# Factor 3：擁有你的 Context Window

> **原則句**：**Everything is context engineering**。LLM 是無狀態的純函數，你給它什麼輸入，它就給你什麼輸出。Context window 是你跟 LLM 的主要介面，你不必照 standard message-based format，可以為自己的應用設計最 token-efficient、最 attention-friendly 的 context 格式。

---

## 為什麼這條是整份文件最重要的一條

作者在 README 開頭就特別點名：

> **Looking for Context Engineering? Jump straight to Factor 3.**

原因有二：

1. **Context window 決定 LLM 的表現天花板**。同樣的 prompt、同樣的模型，context 設計差一點，輸出品質可能差一倍。
2. **2025 年中之後，「context engineering」變成業界顯學**——Karpathy、Tobi（Shopify CEO）、@lenadroid 都在談。但 Dex 在 12-factor 首發版（2025 年 4 月）就已經把這條列為 factor 3。**這份文件是 context engineering 的早期重要論述**。

---

## 核心句

> **At any given point, your input to an LLM in an agent is "here's what's happened so far, what's the next step"**
> 在 agent 的任何時刻，你給 LLM 的輸入本質都是：「**到目前為止發生了什麼，下一步該做什麼？**」

理解了這句話，你就理解了 context window 的所有設計考量。

---

## Context 包含什麼

> **LLMs are stateless functions** that turn inputs into outputs.
> LLM 是**無狀態函數**，把輸入轉成輸出。

> 引用自 [BAML revolution in AI engineering](https://thedataexchange.media/baml-revolution-in-ai-engineering/)。

要拿到最好的輸出，要給最好的輸入。「最好的輸入」包含：

| 元素 | 說明 |
|---|---|
| **Prompt 與 instructions** | 你寫的指令（Factor 2）|
| **檢索的文件 / 外部資料** | 例如 RAG 結果 |
| **過去的狀態 / tool call / 結果 / 歷史** | Agent 已經走過的步驟 |
| **過去相關但分離的對話歷史** | Memory（跨 session 的記憶）|
| **關於要輸出什麼結構化資料的指令** | Schema / examples |

> 圖示：[context elements](https://github.com/user-attachments/assets/0f1f193f-8e94-4044-a276-576bd7764fd0)

---

## 這份指南**不**處理的事

作者明確說：他關注「用今天的模型拿到極致」，所以**不討論**：

- 改 model parameters（temperature / top_p / frequency_penalty / presence_penalty 等）
- 訓練自己的 completion / embedding model
- Fine-tune 既有模型

> 我不知道把 context 餵給 LLM 的最好方式是什麼，但我知道你會想**有彈性能去試所有可能**。

---

## 標準 vs 客製化 Context Format

### 標準格式（多數 LLM client）

```yaml
[
  {
    "role": "system",
    "content": "You are a helpful assistant..."
  },
  {
    "role": "user",
    "content": "Can you deploy the backend?"
  },
  {
    "role": "assistant",
    "content": null,
    "tool_calls": [
      {
        "id": "1",
        "name": "list_git_tags",
        "arguments": "{}"
      }
    ]
  },
  {
    "role": "tool",
    "name": "list_git_tags",
    "content": "{\"tags\": [{\"name\": \"v1.2.3\", \"commit\": \"abc123\", \"date\": \"2024-03-15T10:00:00Z\"}, {\"name\": \"v1.2.2\", \"commit\": \"def456\", \"date\": \"2024-03-14T15:30:00Z\"}, {\"name\": \"v1.2.1\", \"commit\": \"abe033d\", \"date\": \"2024-03-13T09:15:00Z\"}]}",
    "tool_call_id": "1"
  }
]
```

**這個格式可以**，多數情境下能用。**但要 squeeze out 今天 LLM 的最大效能，你需要更 token-efficient、更 attention-friendly 的格式**。

### 客製化格式（推薦）

把整個 context 包成一個 user message：

```yaml
[
  {
    "role": "system",
    "content": "You are a helpful assistant..."
  },
  {
    "role": "user",
    "content": |
            Here's everything that happened so far:
        
        <slack_message>
            From: @alex
            Channel: #deployments
            Text: Can you deploy the backend?
        </slack_message>
        
        <list_git_tags>
            intent: "list_git_tags"
        </list_git_tags>
        
        <list_git_tags_result>
            tags:
              - name: "v1.2.3"
                commit: "abc123"
                date: "2024-03-15T10:00:00Z"
              - name: "v1.2.2"
                commit: "def456"
                date: "2024-03-14T15:30:00Z"
              - name: "v1.2.1"
                commit: "ghi789"
                date: "2024-03-13T09:15:00Z"
        </list_git_tags_result>
        
        what's the next step?
    }
]
```

**程式碼解讀**：

| 元素 | 為什麼這樣設計 |
|---|---|
| `<slack_message>...</slack_message>` 等 XML-like tag | **語意分隔**，LLM 對 XML 結構非常敏感（Claude 尤其），attention 容易 focus 到正確區段 |
| 所有事件按時間順序壓進一個 user message | **避免 multi-turn message 的 alignment 開銷**，整段就是「故事」 |
| 結尾 `what's the next step?` | 把 prompt 的終極問題明確化（即使 tool schema 已暗示）|

> 模型可能從你給的 tool schema 推斷出「我要決定下一步」，但**明確問一句永遠不會錯**。

---

## 程式碼實作

```python
class Thread:
  events: List[Event]

class Event:
  # 你可以用 string，也可以用 explicit literal — 看你
  type: Literal["list_git_tags", "deploy_backend", "deploy_frontend", "request_more_information", "done_for_now", "list_git_tags_result", "deploy_backend_result", "deploy_frontend_result", "request_more_information_result", "done_for_now_result", "error"]
  data: ListGitTags | DeployBackend | DeployFrontend | RequestMoreInformation |  
        ListGitTagsResult | DeployBackendResult | DeployFrontendResult | RequestMoreInformationResult | string

def event_to_prompt(event: Event) -> str:
    data = event.data if isinstance(event.data, str) \
           else stringifyToYaml(event.data)

    return f"<{event.type}>\n{data}\n</{event.type}>"


def thread_to_prompt(thread: Thread) -> str:
  return '\n\n'.join(event_to_prompt(event) for event in thread.events)
```

**程式碼解讀**：

| 元件 | 角色 |
|---|---|
| `Thread` | 一條對話 / 一個任務的容器（呼應 [Factor 5](factor-05-unify-execution-state.md)：執行狀態與業務狀態合一）|
| `Event.type` | 事件種類的列舉。`_result` 後綴用來區分「呼叫」與「結果」 |
| `Event.data` | union type，可以是任何 typed event 或 raw string（error message）|
| `event_to_prompt` | 序列化單一事件成 XML-like 區塊 |
| `thread_to_prompt` | 把整條 thread 串成一個大字串，準備塞進 prompt |

**這就是 context engineering 的核心抽象**——你掌握了從「結構化事件 list」到「LLM 看得到的字串」的整個轉換。

---

## 三個 Context Window 演進範例

### 範例 1：初始 Slack 請求

```xml
<slack_message>
    From: @alex
    Channel: #deployments
    Text: Can you deploy the latest backend to production?
</slack_message>
```

### 範例 2：列完 git tags 之後

```xml
<slack_message>
    From: @alex
    Channel: #deployments
    Text: Can you deploy the latest backend to production?
    Thread: []
</slack_message>

<list_git_tags>
    intent: "list_git_tags"
</list_git_tags>

<list_git_tags_result>
    tags:
      - name: "v1.2.3"
        commit: "abc123"
        date: "2024-03-15T10:00:00Z"
      - name: "v1.2.2"
        commit: "def456"
        date: "2024-03-14T15:30:00Z"
      - name: "v1.2.1"
        commit: "ghi789"
        date: "2024-03-13T09:15:00Z"
</list_git_tags_result>
```

### 範例 3：錯誤後請求人類介入再恢復

```xml
<slack_message>
    From: @alex
    Channel: #deployments
    Text: Can you deploy the latest backend to production?
    Thread: []
</slack_message>

<deploy_backend>
    intent: "deploy_backend"
    tag: "v1.2.3"
    environment: "production"
</deploy_backend>

<error>
    error running deploy_backend: Failed to connect to deployment service
</error>

<request_more_information>
    intent: "request_more_information_from_human"
    question: "I had trouble connecting to the deployment service, can you provide more details and/or check on the status of the service?"
</request_more_information>

<human_response>
    data:
      response: "I'm not sure what's going on, can you check on the status of the latest workflow?"
</human_response>
```

從這裡，下一步可能是：

```python
nextStep = await determine_next_step(thread_to_prompt(thread))
```

LLM 可能回：

```python
{
  "intent": "get_workflow_status",
  "workflow_name": "tag_push_prod.yaml",
}
```

**注意**：

- `<error>` tag 把錯誤訊息壓進 context（呼應 [Factor 9](factor-09-compact-errors.md)）
- `<request_more_information>` 是 LLM 呼叫的 tool（呼應 [Factor 7](factor-07-contact-humans-with-tools.md)）
- `<human_response>` 把外部 webhook 來的人類回覆塞進 thread（呼應 [Factor 6](factor-06-launch-pause-resume.md)、[Factor 11](factor-11-trigger-from-anywhere.md)）

**這一個 XML thread 同時觸到了 6 個 factor**，是 12-factor 設計的最佳範例。

---

## 為什麼 XML 格式？

> 這只是**一個**範例。重點是「你可以為自己的應用設計 context format」。

但 XML-like 格式確實有以下優勢：

1. **明確邊界**：`<tag>...</tag>` 比 markdown heading 或 JSON 更不容易跟內容混淆。
2. **LLM 友善**：Anthropic 官方 best practice 就推 XML tags。
3. **方便 partial 解析**：你可以用 regex 抽出特定 tag。
4. **token 比 JSON 稍多但比 markdown 結構化**：trade-off 划算。

你也可以用：
- YAML（更少 token，但 alignment 容易出錯）
- JSON（標準但 verbose、escape 麻煩）
- Markdown sections（人類友善但 LLM 邊界感弱）
- 自創 DSL（極端優化但要花時間設計）

> 你會發現，**有彈性嘗試不同 context 結構（存什麼 vs 傳什麼給 LLM）**，品質會大幅提升。

---

## 擁有 Context Window 的 5 大好處

| # | 好處 | 解釋 |
|---|---|---|
| 1 | **Information Density 資訊密度** | 同樣 token，傳達更多有效資訊 |
| 2 | **Error Handling 錯誤處理** | 你決定錯誤怎麼呈現給 LLM。**重要技巧：問題解決後可以從 context 移除舊錯誤**，避免污染 |
| 3 | **Safety 安全** | 過濾 PII、密鑰、敏感資料——不要讓 LLM 看到不該看的 |
| 4 | **Flexibility 彈性** | 隨產品演進改 format，不被 framework 鎖死 |
| 5 | **Token Efficiency 省 token** | 同樣資訊用更少 token 傳達 → 省錢、降延遲、減少 LLM 注意力分散 |

---

## Context 包含什麼（再強調一次）

> Context includes: **prompts, instructions, RAG documents, history, tool calls, memory**

記住：**Context window 是你跟 LLM 的主要介面**。控制好你如何結構化與呈現資訊，agent 表現會劇烈改善。

> 範例 —— information density：同樣的訊息，更少 token。
> [Loom 截圖](https://github.com/user-attachments/assets/5cf041c6-72da-4943-be8a-99c73162b12a)

---

## 不只 Dex 這樣說

12-factor 發表約 2 個月後，「context engineering」成了熱詞：

- [@karpathy 2025-06-25](https://x.com/karpathy/status/1937902205765607626)
- [@tobi（Shopify CEO）](https://x.com/tobi/status/1935533422589399127)
- [@lenadroid 2025-07：Context Engineering Cheat Sheet](https://x.com/lenadroid/status/1943685060785524824)

主題重複：**我不知道最好的 approach 是什麼，但我知道你要有彈性嘗試所有可能**。

---

## 與其他 Factor 的關聯

```
Factor 3 (你寫的 context window)
   │
   ├── 餵給 → Factor 1 (LLM 翻譯成 tool call 需要好 context)
   │
   ├── 由 Factor 2 (prompt template) 渲染
   │
   ├── 儲存於 Factor 5 (Thread = 統一狀態)
   │
   ├── 容納 Factor 7 (人類回覆作為 event)
   │
   ├── 容納 Factor 9 (錯誤作為 event)
   │
   └── 序列化 / 反序列化 支撐 Factor 6 (pause/resume)
```

---

## 實戰 Checklist

- [ ] 我的 `thread_to_prompt()` 函式存在，是純函數，可被 unit test
- [ ] 我嘗試過至少 2 種 context format（例如 standard messages vs 客製 XML），有 quantitative 比較
- [ ] 我能在 context 進 LLM 之前做過濾（移除 PII、舊錯誤、過時資料）
- [ ] 我有 token counter 監控每次 LLM call 的 context size
- [ ] 我有「context 太長」的 fallback 策略（壓縮、總結、丟舊事件）
- [ ] 我的 event log 是 append-only，任何時間點都能 replay 整個 thread

---

## 延伸思考

### Q：那 RAG 怎麼跟這個結合？

A：RAG retrieved 的 documents 就是 context 的一部分，可以包成 `<rag_results>...</rag_results>` 塞進 thread。**RAG 不是獨立模組，是 context engineering 的子集**。

### Q：Context 越長越好嗎？

A：**不**。模型有 long context 衰減（lost-in-the-middle 等現象），實證上 short focused context 通常表現更好。當 context 接近模型 limit 的 50%，你就該考慮 summarize / prune（呼應 [Factor 8](factor-08-own-your-control-flow.md) 的 context compaction）。

### Q：跨 session 的 memory 怎麼處理？

A：把長期 memory 當成「來自過去 thread 的 retrieved fact」，需要時 retrieve 進當前 thread。**不要直接把所有歷史 thread 都串起來**——那是 long context 災難。

---

## 接下來

➡️ [Factor 4: Tools 只是 Structured Outputs](factor-04-tools-are-structured-outputs.md)

理解了 context 之後，要拆解「tool」這個迷思——所謂 tool call，不過是 LLM 輸出的 JSON。
