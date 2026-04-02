import Cocoa
import AVFoundation

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let hotkeyManager = HotkeyManager()
    private let audioRecorder = AudioRecorder()
    private let speechRecognizer = SpeechRecognizer()
    private let textInjector = TextInjector()
    private let llmRefiner = LLMRefiner()
    private var floatingPanel: FloatingPanel?
    private var settingsWindow: SettingsWindow?
    private var audioEngine: AVAudioEngine?

    private var isRecording = false
    private var isProcessing = false

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        debugLog("[VoiceInput] App launched")
        setupStatusItem()
        setupHotkey()
        promptAccessibilityThenStart()
    }

    private func promptAccessibilityThenStart() {
        // Trigger system Accessibility prompt for this binary
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        )
        debugLog("[VoiceInput] Accessibility trusted: \(trusted)")

        if trusted {
            requestPermissions()
        } else {
            // Poll until user grants Accessibility
            debugLog("[VoiceInput] Waiting for Accessibility grant...")
            Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
                let nowTrusted = AXIsProcessTrustedWithOptions(
                    [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): false] as CFDictionary
                )
                if nowTrusted {
                    timer.invalidate()
                    debugLog("[VoiceInput] Accessibility granted!")
                    self?.requestPermissions()
                }
            }
        }
    }

    // MARK: - Status Bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon(recording: false)
        buildMenu()
    }

    private func updateStatusIcon(recording: Bool) {
        if let button = statusItem.button {
            let symbolName = recording ? "mic.badge.waveform" : "mic.fill"
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "VoiceInput")
        }
    }

    private func setStatusIconDisabled() {
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "mic.slash", accessibilityDescription: "VoiceInput (disabled)")
        }
    }

    private func buildMenu() {
        let menu = NSMenu()

        // Language submenu
        let languageItem = NSMenuItem(title: "語言：\(currentLanguageName())", action: nil, keyEquivalent: "")
        let languageSubmenu = NSMenu()
        for lang in Preferences.supportedLanguages {
            let item = NSMenuItem(title: lang.name, action: #selector(changeLanguage(_:)), keyEquivalent: "")
            item.representedObject = lang.code
            item.target = self
            if lang.code == Preferences.shared.language {
                item.state = .on
            }
            languageSubmenu.addItem(item)
        }
        languageItem.submenu = languageSubmenu
        menu.addItem(languageItem)

        menu.addItem(NSMenuItem.separator())

        // LLM toggle
        let llmToggle = NSMenuItem(title: "LLM 文字優化", action: #selector(toggleLLM(_:)), keyEquivalent: "")
        llmToggle.target = self
        llmToggle.state = Preferences.shared.llmEnabled ? .on : .off
        menu.addItem(llmToggle)

        // LLM settings
        let settingsItem = NSMenuItem(title: "LLM 設定...", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        // About
        let aboutItem = NSMenuItem(title: "關於 VoiceInput", action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        // Quit
        let quitItem = NSMenuItem(title: "結束", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.addItem(NSMenuItem.separator())

        // Version
        let versionItem = NSMenuItem(title: "v1.0.0", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        statusItem.menu = menu
    }

    private func currentLanguageName() -> String {
        let code = Preferences.shared.language
        return Preferences.supportedLanguages.first { $0.code == code }?.name ?? code
    }

    // MARK: - Menu Actions

    @objc private func changeLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        Preferences.shared.language = code
        buildMenu()
    }

    @objc private func toggleLLM(_ sender: NSMenuItem) {
        Preferences.shared.llmEnabled.toggle()
        buildMenu()
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow()
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "VoiceInput"
        alert.informativeText = "v1.0.0\n\nmacOS 語音輸入工具\n按住 Fn 鍵錄音，放開後自動輸入文字。"
        alert.alertStyle = .informational
        alert.runModal()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Permissions

    private var permissionsReady = false

    private func requestPermissions() {
        // Start hotkey monitor immediately (needs Accessibility only)
        startHotkeyMonitor()

        // Request mic + speech permissions in parallel
        AudioRecorder.requestMicrophonePermission { [weak self] micGranted in
            debugLog("[VoiceInput] Microphone permission: \(micGranted ? "granted" : "denied")")
            guard micGranted else {
                self?.setStatusIconDisabled()
                self?.showMicrophoneAlert()
                return
            }
            SpeechRecognizer.requestPermission { [weak self] speechGranted in
                debugLog("[VoiceInput] Speech recognition permission: \(speechGranted ? "granted" : "denied")")
                guard speechGranted else {
                    self?.setStatusIconDisabled()
                    return
                }
                self?.permissionsReady = true
                debugLog("[VoiceInput] All permissions ready")
            }
        }
    }

    private func showMicrophoneAlert() {
        let alert = NSAlert()
        alert.messageText = "需要麥克風權限"
        alert.informativeText = "VoiceInput 需要麥克風權限才能錄製語音。\n\n請在系統設定中授予權限後重新啟動應用程式。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "開啟系統設定")
        alert.addButton(withTitle: "稍後")

        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: - Hotkey

    private func setupHotkey() {
        hotkeyManager.onFnKeyDown = { [weak self] in
            self?.startVoiceInput()
        }
        hotkeyManager.onFnKeyUp = { [weak self] in
            self?.stopVoiceInput()
        }
    }

    private func startHotkeyMonitor() {
        if !hotkeyManager.start() {
            setStatusIconDisabled()
        }
    }

    // MARK: - Voice Input Flow

    private func startVoiceInput() {
        debugLog("[VoiceInput] startVoiceInput called, isRecording=\(isRecording), isProcessing=\(isProcessing), permissionsReady=\(permissionsReady)")
        guard !isRecording, !isProcessing else { return }
        guard permissionsReady else {
            debugLog("[VoiceInput] Permissions not ready yet, ignoring Fn press")
            return
        }
        isRecording = true

        updateStatusIcon(recording: true)

        let panel = FloatingPanel()
        floatingPanel = panel
        panel.showPanel()

        audioRecorder.onRMSLevel = { [weak panel] rms in
            DispatchQueue.main.async {
                panel?.updateRMS(rms)
            }
        }

        audioRecorder.onAudioBuffer = { [weak self] buffer in
            self?.speechRecognizer.appendBuffer(buffer)
        }

        speechRecognizer.onPartialResult = { [weak panel] text in
            panel?.updateText(text)
        }

        speechRecognizer.onFinalResult = { [weak self] text in
            self?.finishWithText(text)
        }

        speechRecognizer.onError = { [weak self] error in
            debugLog("[VoiceInput] Speech error in callback: \(error)")
            self?.dismissAndReset()
        }

        do {
            speechRecognizer.startRecognition()
            audioEngine = try audioRecorder.startRecording()
        } catch {
            floatingPanel?.updateText("麥克風不可用")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.dismissAndReset()
            }
        }
    }

    private func stopVoiceInput() {
        guard isRecording else { return }
        isRecording = false

        audioRecorder.stopRecording()
        speechRecognizer.stopRecognition()
        updateStatusIcon(recording: false)
    }

    private func finishWithText(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            dismissAndReset()
            return
        }

        if Preferences.shared.llmEnabled && !Preferences.shared.apiKey.isEmpty {
            isProcessing = true
            floatingPanel?.showProcessing()

            llmRefiner.refine(text: text) { [weak self] refined in
                self?.floatingPanel?.dismissPanel {
                    self?.textInjector.inject(text: refined) {
                        self?.isProcessing = false
                    }
                }
            }
        } else {
            floatingPanel?.dismissPanel { [weak self] in
                self?.textInjector.inject(text: text)
            }
        }
    }

    private func dismissAndReset() {
        isRecording = false
        isProcessing = false
        updateStatusIcon(recording: false)
        audioRecorder.stopRecording()
        speechRecognizer.cancelRecognition()
        floatingPanel?.dismissPanel()
    }
}
