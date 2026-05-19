[← 回 README](../README.md) · [← 第 0 章](00-brief-history-of-software.md)

# Factor 1：自然語言 → Tool Calls

> **原則句**：Agent 最常見也最值錢的模式，就是把使用者的自由文字翻譯成結構化的 tool call（一個描述「該呼叫哪個函式、用什麼參數」的 JSON 物件）。

---

## 為什麼這條是第 1 條

12 factor 裡這條被排第一，不是因為它最難，而是因為它**最定義 agent 是什麼**。

如果你抽離掉所有 framework 的外殼，agent 在做的最核心動作就是：

```
自然語言輸入 → LLM → 結構化 JSON 輸出
"create a payment link for $750 to Terri" → { function: "create_payment_link", parameters: {...} }
```

這個翻譯動作做好了，剩下的 11 factor 都是在處理「怎麼把這個動作工程化到 production」。做不好，後面什麼都別談。

---

## 原文重點

### 核心場景

> 圖示：[110-natural-language-tool-calls.png](https://github.com/humanlayer/12-factor-agents/blob/main/img/110-natural-language-tool-calls.png)

當使用者說：

> can you create a payment link for $750 to Terri for sponsoring the february AI tinkerers meetup?
> （「幫我建立一個 $750 的付款連結給 Terri，贊助二月的 AI tinkerers meetup？」）

LLM 應該輸出：

```json
{
  "function": {
    "name": "create_payment_link",
    "parameters": {
      "amount": 750,
      "customer": "cust_128934ddasf9",
      "product": "prod_8675309",
      "price": "prc_09874329fds",
      "quantity": 1,
      "memo": "Hey Jeff - see below for the payment link for the february ai tinkerers meetup"
    }
  }
}
```

**注意**：Stripe 真實 API 比這複雜得多。一個真正的 agent（如 [mailcrew](https://github.com/dexhorthy/mailcrew)，[demo 影片](https://www.youtube.com/watch?v=f_cKnoPC_Oo)）會先去：
- 查 customer list（撈出 `cust_128934ddasf9`）
- 查 product list（撈出 `prod_8675309`）
- 查 price list（撈出 `prc_09874329fds`）

…或者把這些 ID 預先塞進 prompt / context window（這兩種做法**其實是同一件事**——見 [Factor 3](factor-03-own-your-context-window.md)）。

---

## 拿到 JSON 之後怎麼處理

一旦 LLM 給出結構化輸出，**deterministic code 接手**：

```python
# LLM 把自然語言翻譯成結構化物件
nextStep = await llm.determineNextStep(
  """
  create a payment link for $750 to Jeff 
  for sponsoring the february AI tinkerers meetup
  """
  )

# 根據結構化輸出的 function 名稱分流
if nextStep.function == 'create_payment_link':
    stripe.paymentlinks.create(nextStep.parameters)
    return  # 或你想做的其他事，後面 factor 會討論
elif nextStep.function == 'something_else':
    # ... 更多 case
    pass
else:  # 模型呼叫了我們不認識的 tool
    # 做其他處理（fallback、報錯、escalate）
    pass
```

**程式碼解讀**：

| 區塊 | 在做什麼 | 對應 factor |
|---|---|---|
| `llm.determineNextStep(...)` | 把 prompt 丟給 LLM，要求結構化輸出 | Factor 2（你寫的 prompt）|
| `if nextStep.function == 'X'` | switch statement，分發到 deterministic code | Factor 8（control flow 在你手上）|
| `stripe.paymentlinks.create(...)` | LLM 「呼叫」的 tool，本質上是 your code 在執行 | Factor 4（tool 只是 structured output）|
| `else: # 不認識的 tool` | 處理 LLM 幻覺、未定義意圖 | Factor 9（錯誤壓回 context）|

---

## 這條 factor 故意「省略」的部分

一個完整的 agent 拿到 API 結果後會回 loop，最終回出類似這樣的訊息給使用者：

> I've successfully created a payment link for $750 to Terri for sponsoring the february AI tinkerers meetup. Here's the link: https://buy.stripe.com/test_1234567890

但 Factor 1 **故意不講這段**，因為那個 loop 牽涉太多東西：context 怎麼累積、error 怎麼處理、什麼時候停。這些是後續 factor 的範圍。

> 👉 **Factor 1 只負責一件事：自然語言進 → 結構化 JSON 出**。

---

## 反例：把這件事做爛的常見方式

### 反例 1：讓 LLM 直接吐自然語言再用 regex / LLM 解析

```python
# 反模式
response = llm("create a payment link for $750 to Terri")
# 然後用 regex 從 response 撈 amount, customer name...
amount = re.search(r'\$(\d+)', response)
```

**為什麼壞**：
- LLM 自由文字 → 你又要寫 parser → parser 失敗率高 → 鎖死你的 prompt（不敢改）
- 等於把「結構化」這件事從 LLM 那邊推回給你自己

**正解**：用 function calling / structured output / JSON mode 強制 LLM 吐結構（見 [Factor 4](factor-04-tools-are-structured-outputs.md)）。

### 反例 2：把所有 ID 都讓 LLM「猜」

```python
# 反模式
prompt = "create a payment link for $750 to Terri"
# 期待 LLM 知道 Terri 的 customer ID 是 "cust_128934ddasf9"...
```

**為什麼壞**：LLM 沒看過你的 customer DB，要嘛幻覺一個假 ID，要嘛拒答。

**正解**：先 query 你的 DB，把 customer list 塞進 prompt / context。這就是 [Appendix 13: Pre-fetch context](appendix-13-pre-fetch.md) 的核心思想。

---

## 與其他 Factor 的關聯

```
Factor 1 (自然語言→Tool Call)
   │
   ├── 依賴 → Factor 2 (你寫的 prompt 才能訓練 LLM 怎麼輸出)
   │
   ├── 依賴 → Factor 4 (tool 是結構化輸出，不是函式定義)
   │
   ├── 依賴 → Appendix 13 (要先 pre-fetch ID/data 才能正確 tool call)
   │
   └── 被 Factor 8 包圍 (switch statement 是 control flow 的一部分)
```

---

## 實戰 Checklist

寫一個「自然語言 → tool call」的 module 時，檢查：

- [ ] LLM 一定吐 JSON，不吐自由文字（用 function calling / structured output / JSON mode 強制）
- [ ] 你定義了「我認得這個 tool」的 switch statement，**包含 `else` 分支處理未知 intent**
- [ ] 所有需要 ID 的 tool call，ID 都已 pre-fetch 到 context（不是讓 LLM 幻覺）
- [ ] LLM 回的 JSON 經過 schema validation（用 zod / pydantic / BAML 等）
- [ ] schema 解析失敗的 case 被當作可恢復錯誤處理（見 Factor 9）

---

## 延伸思考

### Q：那要不要直接呼叫 LLM provider 的 function calling API？

A：可以，但**不要被綁死**。Factor 4 會告訴你「tool 只是 structured output」——你可以用 function calling、structured output、JSON mode、甚至 plain prompt + schema-aligned parsing。各種選擇的取捨見：
- [Prompting vs JSON Mode vs Function Calling vs Constrained Generation vs SAP](https://www.boundaryml.com/blog/schema-aligned-parsing)
- [When should I use function calling, structured outputs, or JSON mode?](https://www.vellum.ai/blog/when-should-i-use-function-calling-structured-outputs-or-json-mode)

### Q：multi-turn 怎麼辦？

A：那是後面 factor 的事。Factor 1 把單次翻譯做好，多輪只是「**把更多 context 餵進去 → 重新做一次翻譯**」，本質沒變。

---

## 接下來

➡️ [Factor 2: 擁有你的 Prompt](factor-02-own-your-prompts.md)

既然 LLM 的輸出品質取決於 prompt，那 prompt 就必須在你手上，而不是被 framework 封裝。
