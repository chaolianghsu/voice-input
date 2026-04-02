# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

VoiceInput is a macOS menu-bar voice input app (pure Swift, macOS 14+). Hold Fn to record, release to transcribe and inject text at the cursor. The full spec is in `voice-input-prompt-optimized.md`.

## Build System

Swift Package Manager with a Makefile. The build produces an ad-hoc signed `.app` bundle (`VoiceInput.app`).

```bash
make build    # Build release
make run      # Build and run
make install  # Install to /Applications
make clean    # Clean build artifacts
swift build --configuration release  # Direct SPM build (must compile with zero warnings)
```

## Architecture

Nine source files, each with a single responsibility:

| File | Role |
|------|------|
| `AppDelegate.swift` | App lifecycle, menu bar (NSStatusItem), LSUIElement mode |
| `HotkeyManager.swift` | Global Fn key via CGEvent tap (.cgSessionEventTap), must suppress Fn to avoid Emoji picker |
| `AudioRecorder.swift` | AVAudioEngine mic recording + RMS level calculation (on audio thread) |
| `SpeechRecognizer.swift` | SFSpeechRecognizer streaming transcription, default locale zh-TW |
| `FloatingPanel.swift` | Non-activating NSPanel with vibrancy, waveform bars driven by real RMS, spring animations |
| `TextInjector.swift` | Clipboard backup → CJK input method dodge → Cmd+V paste → restore clipboard |
| `LLMRefiner.swift` | OpenAI-compatible /v1/chat/completions, 15s timeout, fallback to raw text |
| `SettingsWindow.swift` | LLM config UI (API URL, key, model) |
| `Preferences.swift` | UserDefaults wrapper for all persisted settings |

## Key Constraints

- **No third-party dependencies** — Apple frameworks only
- **All UI on main thread** — audio buffer callbacks compute RMS on audio thread, then dispatch to main
- **CGEvent tap callback must be fast** — set flags only, no heavy work
- **Waveform bars must use real RMS data** — no fake/hardcoded animations
- **Text injection sequence is order-sensitive** — backup clipboard → detect/switch away from CJK IME → paste → restore IME → restore clipboard, with specific delays between steps
- **Default language is zh-TW** (繁體中文), with zh-CN, en-US, ja-JP, ko-KR available

## Permissions Required

The app needs three permissions with guided onboarding:
1. **Accessibility** — for CGEvent tap global hotkey
2. **Microphone** — for AVAudioEngine recording
3. **Speech Recognition** — for SFSpeechRecognizer
