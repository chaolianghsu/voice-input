import Foundation

public final class Preferences {
    public static let shared = Preferences()

    public let defaults: UserDefaults

    public enum Key {
        public static let language = "selectedLanguage"
        public static let llmEnabled = "llmEnabled"
        public static let apiBaseURL = "apiBaseURL"
        public static let apiKey = "apiKey"
        public static let model = "model"
    }

    public var language: String {
        get { defaults.string(forKey: Key.language) ?? "zh-TW" }
        set { defaults.set(newValue, forKey: Key.language) }
    }

    public var llmEnabled: Bool {
        get {
            if defaults.object(forKey: Key.llmEnabled) == nil { return true }
            return defaults.bool(forKey: Key.llmEnabled)
        }
        set { defaults.set(newValue, forKey: Key.llmEnabled) }
    }

    public var apiBaseURL: String {
        get { defaults.string(forKey: Key.apiBaseURL) ?? "https://api.openai.com/v1" }
        set { defaults.set(newValue, forKey: Key.apiBaseURL) }
    }

    public var apiKey: String {
        get { defaults.string(forKey: Key.apiKey) ?? "" }
        set { defaults.set(newValue, forKey: Key.apiKey) }
    }

    public var model: String {
        get { defaults.string(forKey: Key.model) ?? "gpt-4o-mini" }
        set { defaults.set(newValue, forKey: Key.model) }
    }

    public static let supportedLanguages: [(code: String, name: String)] = [
        ("zh-TW", "繁體中文"),
        ("zh-CN", "簡體中文"),
        ("en-US", "English"),
        ("ja-JP", "日本語"),
        ("ko-KR", "한국어"),
    ]

    private init() {
        self.defaults = .standard
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }
}
