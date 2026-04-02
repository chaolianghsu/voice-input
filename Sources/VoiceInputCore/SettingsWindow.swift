import Cocoa

final class SettingsWindow: NSWindow {
    private let apiURLField = NSTextField()
    private let apiKeyField = NSSecureTextField()
    private let modelField = NSTextField()
    private let statusLabel = NSTextField(labelWithString: "")
    private let llmRefiner = LLMRefiner()

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 280),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        title = "LLM 設定"
        isReleasedWhenClosed = false
        center()
        setupUI()
        loadPreferences()
    }

    private func setupUI() {
        guard let contentView = contentView else { return }

        let padding: CGFloat = 20
        let labelWidth: CGFloat = 100
        let fieldHeight: CGFloat = 24
        let rowHeight: CGFloat = 36

        let labels = ["API Base URL", "API Key", "Model"]
        let fields: [NSTextField] = [apiURLField, apiKeyField, modelField]
        let placeholders = ["https://api.openai.com/v1", "sk-...", "gpt-4o-mini"]

        for (i, field) in fields.enumerated() {
            let y = CGFloat(280 - 50 - i * Int(rowHeight) - Int(fieldHeight))

            let label = NSTextField(labelWithString: labels[i])
            label.frame = NSRect(x: padding, y: y, width: labelWidth, height: fieldHeight)
            label.alignment = .right
            label.font = .systemFont(ofSize: 13)
            contentView.addSubview(label)

            field.frame = NSRect(x: padding + labelWidth + 10, y: y, width: 420 - padding * 2 - labelWidth - 10, height: fieldHeight)
            field.placeholderString = placeholders[i]
            field.font = .systemFont(ofSize: 13)
            contentView.addSubview(field)
        }

        statusLabel.frame = NSRect(x: padding, y: 50, width: 420 - padding * 2, height: 20)
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        contentView.addSubview(statusLabel)

        let testButton = NSButton(title: "測試", target: self, action: #selector(testConnection))
        testButton.frame = NSRect(x: 420 - padding - 70 - 10 - 70, y: 15, width: 70, height: 30)
        testButton.bezelStyle = .rounded
        contentView.addSubview(testButton)

        let saveButton = NSButton(title: "儲存", target: self, action: #selector(savePreferences))
        saveButton.frame = NSRect(x: 420 - padding - 70, y: 15, width: 70, height: 30)
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        contentView.addSubview(saveButton)
    }

    private func loadPreferences() {
        let prefs = Preferences.shared
        apiURLField.stringValue = prefs.apiBaseURL
        apiKeyField.stringValue = prefs.apiKey
        modelField.stringValue = prefs.model
    }

    @objc private func testConnection() {
        saveFieldsToPreferences()
        statusLabel.stringValue = "測試中⋯"
        statusLabel.textColor = .secondaryLabelColor

        llmRefiner.testConnection { [weak self] result in
            switch result {
            case .success:
                self?.statusLabel.stringValue = "✓ 連線成功"
                self?.statusLabel.textColor = .systemGreen
            case .failure(let error):
                self?.statusLabel.stringValue = "✗ \(error.localizedDescription)"
                self?.statusLabel.textColor = .systemRed
            }
        }
    }

    @objc private func savePreferences() {
        saveFieldsToPreferences()
        close()
    }

    private func saveFieldsToPreferences() {
        let prefs = Preferences.shared
        prefs.apiBaseURL = apiURLField.stringValue
        prefs.apiKey = apiKeyField.stringValue
        prefs.model = modelField.stringValue
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}
