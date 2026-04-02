# VoiceInput

macOS 選單列語音輸入工具。按住 Fn 鍵錄音，放開後自動將語音轉為文字並輸入到游標位置。

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-MIT-green)

## 功能

- **按住 Fn 說話，放開即輸入** — 全域快捷鍵，任何 app 中都能使用
- **即時串流辨識** — Apple Speech Recognition，辨識過程即時顯示在浮窗中
- **浮窗 UI** — 底部膠囊狀懸浮窗，即時波形動畫 + 轉錄文字
- **多語言支援** — 繁體中文（預設）、簡體中文、English、日本語、한국어
- **LLM 文字優化**（選用）— 透過 OpenAI 相容 API 自動修正語音辨識錯誤
- **CJK 輸入法相容** — 注入文字前自動切換輸入法，避免衝突
- **純 Swift** — 零第三方依賴，僅使用 Apple 原生 framework

## 安裝

### 從原始碼建構

需要 macOS 14+ 和 Swift 5.9+（Xcode Command Line Tools）。

```bash
git clone https://github.com/chaolianghsu/voice-input.git
cd voice-input
make build
```

產物位於 `.build/release/VoiceInput.app`。

### 啟動

```bash
make run
# 或直接開啟
open .build/release/VoiceInput.app
```

安裝到 `/Applications`：

```bash
make install
```

## 首次設定

啟動後需要授予三項權限：

1. **輔助使用（Accessibility）** — 系統設定 → 隱私與安全性 → 輔助使用 → 啟用 VoiceInput
2. **麥克風** — 系統會自動彈出授權提示
3. **語音辨識** — 系統會自動彈出授權提示

另外，需要調整鍵盤設定讓 Fn 鍵可被偵測：

4. **系統設定 → 鍵盤** →「按下 🌐 鍵時」→ 選擇「不做任何動作」

## 使用方式

- **按住 Fn** — 開始錄音，螢幕底部出現浮窗
- **說話** — 浮窗顯示即時波形動畫和轉錄文字
- **放開 Fn** — 辨識結果自動輸入到當前游標位置

### 選單列

點擊選單列的麥克風圖示可以：

- 切換辨識語言
- 開關 LLM 文字優化
- 開啟 LLM 設定（API URL、API Key、Model）

### LLM 文字優化（選用）

開啟後，辨識結果會先經過 LLM 修正常見的語音辨識錯誤（諧音字、技術術語等），再注入文字。

支援任何 OpenAI 相容 API（OpenAI、Ollama、LM Studio 等）。在選單列的「LLM 設定」中配置：

| 欄位 | 預設值 |
|------|--------|
| API Base URL | `https://api.openai.com/v1` |
| Model | `gpt-4o-mini` |
| API Key | （需自行填入） |

## 專案結構

```
Sources/
├── VoiceInput/main.swift          # 程式進入點
└── VoiceInputCore/
    ├── AppDelegate.swift           # 應用生命週期、選單列
    ├── HotkeyManager.swift         # 全域 Fn 鍵監聽
    ├── AudioRecorder.swift         # 麥克風錄音 + RMS 計算
    ├── SpeechRecognizer.swift      # Apple Speech 串流辨識
    ├── FloatingPanel.swift         # 懸浮窗 UI + 波形動畫
    ├── TextInjector.swift          # 剪貼簿注入 + 輸入法閃避
    ├── LLMRefiner.swift            # LLM API 文字優化
    ├── SettingsWindow.swift        # LLM 設定視窗
    └── Preferences.swift           # UserDefaults 封裝
Tests/
└── VoiceInputTests/main.swift     # 單元測試（40 tests）
```

## 測試

```bash
swift run VoiceInputTests
```

## 致謝

原始構想來自 [yetone/voice-input-src](https://github.com/yetone/voice-input-src)。本專案為繁體中文優化版，補齊了權限流程、錯誤處理、多螢幕支援等功能。

## License

MIT
