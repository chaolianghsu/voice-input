# macOS 語音輸入法 — Claude Code One-Shot Prompt（優化版）

> 原始 repo: [yetone/voice-input-src](https://github.com/yetone/voice-input-src)
> 優化重點：繁體中文化、預設 zh-TW、補齊權限流程與錯誤處理、強化架構指引、增加 Whisper API 備選、改善 LLM system prompt

---

## 使用方式

```bash
claude \
  --dangerously-skip-permissions \
  --output-format=stream-json \
  --verbose \
  -p "$(cat prompt.txt)"
```

---

## Prompt 本體

```text
請實作一個 macOS menu-bar 語音輸入法應用程式（純 Swift，macOS 14+），專案名稱 VoiceInput。

## 架構要求

- 使用 Swift Package Manager 建構，提供 Makefile（build / run / install / clean）
- 建構產物為 ad-hoc signed 的 .app bundle（VoiceInput.app）
- 以 LSUIElement 模式執行（僅菜單列圖示，無 Dock 圖示）
- 程式碼按職責分檔，至少拆分為：
  - AppDelegate.swift — 應用程式生命週期、菜單列管理
  - HotkeyManager.swift — 全域按鍵監聽
  - AudioRecorder.swift — 麥克風錄音 + RMS 電平計算
  - SpeechRecognizer.swift — Apple Speech Recognition 串流轉錄
  - FloatingPanel.swift — 懸浮窗 UI + 波形動畫
  - TextInjector.swift — 剪貼簿注入 + 輸入法閃避
  - LLMRefiner.swift — LLM API 呼叫
  - SettingsWindow.swift — 設定視窗 UI
  - Preferences.swift — UserDefaults 存取封裝

## 1. 全域快捷鍵

- 預設按住 Fn 鍵錄音，放開後結束錄音並注入文字
- 透過 CGEvent tap（.cgSessionEventTap）全域監聽 flagsChanged 事件
- 必須抑制 Fn 事件向下傳遞，防止觸發 macOS Emoji 選擇器
- 首次啟動時偵測輔助使用（Accessibility）權限：
  - 若未授權，彈出引導對話框說明需要「輔助使用」權限才能監聽全域快捷鍵
  - 提供「開啟系統設定」按鈕，直接跳轉到 系統設定 → 隱私與安全性 → 輔助使用
  - 授權完成前菜單列圖示顯示為灰色停用狀態
- 同時偵測麥克風權限，未授權時同樣引導使用者開啟

## 2. 語音辨識

- 優先使用 Apple Speech Recognition framework（SFSpeechRecognizer）做串流辨識
- 預設語言為繁體中文（zh-TW），確保開箱即用就能辨識中文
- 菜單列提供語言切換子選單，支援：
  - 繁體中文（zh-TW）✓ 預設
  - 簡體中文（zh-CN）
  - English（en-US）
  - 日本語（ja-JP）
  - 한국어（ko-KR）
- 語言選擇持久化至 UserDefaults
- 辨識開始前先呼叫 SFSpeechRecognizer.requestAuthorization 確認權限
- 每次辨識 session 設定 shouldReportPartialResults = true 以取得即時部分結果
- 辨識超時處理：若超過 30 秒無語音輸入則自動結束 session

## 3. 浮窗 UI

錄音期間在螢幕底部居中顯示無邊框膠囊狀懸浮窗：

### 3.1 窗體規格
- 使用 NSPanel（.nonactivatingPanel + .hudWindow 層級），不搶奪焦點
- NSVisualEffectView 背景（.hudWindow 材質 + .behindWindow 混合模式）
- 無紅綠燈、無 titlebar、圓角半徑 28px
- 距離螢幕底部 80px，水平置中

### 3.2 內容佈局
- 高度 56px，水平 padding 16px
- 左側：5 根垂直波形條（整體區域 44×32px）
  - 由即時音訊 RMS 電平驅動（嚴禁使用寫死的假動畫）
  - 各波形條寬度 4px、間距 4px、圓角 2px
  - 權重分佈 [0.5, 0.8, 1.0, 0.75, 0.55]，形成中間高兩側低的自然弧形
  - 平滑包絡：attack 係數 0.4、release 係數 0.15
  - 每根波形條疊加 ±4% 隨機抖動增加有機感
  - 最小高度 4px（靜音時仍可見），最大高度 32px
  - 波形條顏色：系統強調色（NSColor.controlAccentColor）
- 右側：文字標籤
  - 彈性寬度 160–560px，隨轉錄文字長度平滑伸縮
  - 字型 .systemFont(ofSize: 14, weight: .medium)
  - 顯示即時轉錄文字，過長時尾部截斷並加省略號
  - LLM 處理階段顯示「正在優化⋯」（帶呼吸動畫的透明度脈動）

### 3.3 動畫
- 入場：彈簧動畫（duration 0.35s, dampingRatio 0.7），從底部滑入 + 縮放 0.8→1.0
- 文字寬度變化：ease-in-out 過渡 0.25s
- 退場：縮放 1.0→0.85 + 淡出，duration 0.22s
- 所有動畫使用 CADisplayLink 或 Core Animation，避免 Timer 驅動造成的掉幀

## 4. 文字注入

- 透過剪貼簿 + 模擬 Cmd+V 的方式注入文字
- 注入流程（嚴格按順序）：
  1. 備份當前剪貼簿內容（包括所有 pasteboard items 和 types）
  2. 偵測當前活躍輸入法（TISCopyCurrentKeyboardInputSource）
  3. 若為 CJK 輸入法（Input Mode 含 Hans / Hant / Japanese / Korean）：
     a. 記錄原始輸入法 ID
     b. 切換至 ASCII 輸入源（com.apple.keylayout.ABC 或 com.apple.keylayout.US）
     c. 等待 50ms 確保切換生效
  4. 將轉錄文字寫入剪貼簿
  5. 透過 CGEvent 模擬 Cmd+V 按下與釋放
  6. 等待 100ms 確保粘貼完成
  7. 若步驟 3 有切換輸入法，則恢復原始輸入法
  8. 等待 50ms 後恢復原始剪貼簿內容
- 所有延遲使用 DispatchQueue.main.asyncAfter，不要阻塞主執行緒

## 5. LLM 文字優化

### 5.1 API 整合
- 使用 OpenAI 相容 API（/v1/chat/completions）
- 可配置項目（均存於 UserDefaults）：
  - API Base URL（預設 https://api.openai.com/v1）
  - API Key
  - Model（預設 gpt-4o-mini）
- 使用 URLSession 發送請求，設定 timeout 為 15 秒
- 請求失敗或逾時時，直接使用原始轉錄文字注入（不阻塞使用者）

### 5.2 System Prompt（嵌入程式碼中）
```
你是語音辨識後處理器。你的唯一任務是修正語音辨識的明顯錯誤，規則如下：

【必須修正】
- 中文諧音錯誤（例：「在嗎」誤識為「再嗎」）
- 英文技術術語被錯誤轉為中文諧音（例：「配森」→「Python」、「杰森」→「JSON」、「阿賈克斯」→「Ajax」、「諾德」→「Node」、「瑞乃特」→「React」、「庫柏奈特斯」→「Kubernetes」）
- 明顯的同音字錯誤（例：「因該」→「應該」、「在坐」→「在座」）

【絕對禁止】
- 不得改寫、潤色、重組句子結構
- 不得添加或刪除任何標點符號
- 不得刪除任何看起來正確的內容
- 不得將口語化表達改為書面語
- 若輸入看起來完全正確，必須原樣返回

僅輸出修正後的文字，不要加任何解釋。
```

### 5.3 User Prompt 格式
```
{轉錄文字}
```

## 6. 菜單列 UI

菜單列圖示使用 SF Symbol `mic.fill`，錄音中切換為 `mic.badge.waveform`。

菜單項目結構：
```
┌─────────────────────────┐
│ 語言：繁體中文        ▸ │  ← 子選單：語言列表，當前語言打勾
├─────────────────────────┤
│ ☑ LLM 文字優化         │  ← 啟用/停用切換
│ LLM 設定...            │  ← 開啟設定視窗
├─────────────────────────┤
│ 關於 VoiceInput         │
│ 結束                    │
├─────────────────────────┤
│ v1.0.0                  │  ← 灰色版本號
└─────────────────────────┘
```

## 7. LLM 設定視窗

- 標準 NSWindow，標題「LLM 設定」，大小 420×280，置中顯示
- 包含三個輸入欄位（垂直排列，左側標籤右對齊）：
  - API Base URL（NSTextField，placeholder: https://api.openai.com/v1）
  - API Key（NSSecureTextField，必須支援完全清空）
  - Model（NSTextField，placeholder: gpt-4o-mini）
- 底部兩個按鈕：
  - 「測試」— 發送一個簡短測試請求驗證連線，成功顯示 ✓ 失敗顯示錯誤訊息
  - 「儲存」— 儲存設定至 UserDefaults 並關閉視窗
- 按 Esc 可關閉視窗（不儲存）

## 8. 錯誤處理與邊界情境

- 麥克風被其他 app 佔用時：浮窗顯示「麥克風不可用」，2 秒後自動消失
- Speech Recognition 回傳空結果：不注入任何文字，浮窗靜默退場
- 多螢幕環境：浮窗顯示在當前滑鼠游標所在的螢幕底部
- 快速連按 Fn：debounce 處理，前一次辨識未完成時忽略新的觸發
- App 記憶體管理：每次辨識結束後釋放 SFSpeechAudioBufferRecognitionRequest 和 AVAudioEngine

## 重要提醒

- 所有 UI 操作必須在主執行緒
- CGEvent tap callback 中不要做耗時操作，僅設定 flag 後立即返回
- 音訊 buffer 回調在音訊執行緒，RMS 計算在此執行緒完成後透過 DispatchQueue.main 更新 UI
- 不要使用任何第三方套件，僅使用 Apple 原生 framework
- 確保程式碼可通過 swift build --configuration release 編譯，無 warning
```

---

## 與原版差異對照

| 項目 | 原版 | 優化版 |
|------|------|--------|
| 語言 | 簡體中文 | 繁體中文 |
| 預設辨識語言 | zh-CN | zh-TW |
| 權限處理 | 未提及 | 完整的 Accessibility + 麥克風權限引導流程 |
| 檔案架構 | 未指定 | 明確拆分 9 個檔案 |
| 錯誤處理 | 未提及 | 逾時、麥克風佔用、空結果、多螢幕、debounce |
| LLM 逾時 | 未提及 | 15 秒逾時，失敗時 fallback 原始文字 |
| LLM system prompt | 基本 | 增加更多繁中諧音範例 + 明確禁止規則 |
| 動畫規格 | dampingRatio 未指定 | 補充 dampingRatio 0.7 |
| 波形條規格 | 僅寬高 | 補充寬度、間距、圓角、最小高度、顏色 |
| 多螢幕 | 未處理 | 浮窗跟隨滑鼠所在螢幕 |
| 菜單列圖示 | 未指定 | SF Symbol mic.fill / mic.badge.waveform |
| 記憶體管理 | 未提及 | 明確要求釋放辨識資源 |
| 執行緒安全 | 未提及 | 明確指定各操作所在執行緒 |
