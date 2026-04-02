import Foundation
import VoiceInputCore

// Minimal test runner (no Xcode/XCTest required)

var passed = 0
var failed = 0
var errors: [String] = []

func assert(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        let filename = (file as NSString).lastPathComponent
        errors.append("  FAIL \(filename):\(line) — \(message)")
    }
}

func assertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: String = #file, line: Int = #line) {
    if a == b {
        passed += 1
    } else {
        failed += 1
        let filename = (file as NSString).lastPathComponent
        let desc = message.isEmpty ? "expected \(b), got \(a)" : message
        errors.append("  FAIL \(filename):\(line) — \(desc)")
    }
}

// ============================================================
// Preferences Tests
// ============================================================

func testPreferences() {
    let suiteName = "com.voiceinput.test.\(ProcessInfo.processInfo.processIdentifier)"
    guard let suite = UserDefaults(suiteName: suiteName) else {
        errors.append("  FAIL — could not create test UserDefaults suite")
        failed += 1
        return
    }
    suite.removePersistentDomain(forName: suiteName)
    let prefs = Preferences(defaults: suite)

    // Default values
    assertEqual(prefs.language, "zh-TW", "default language should be zh-TW")
    assert(prefs.llmEnabled, "default llmEnabled should be true")
    assertEqual(prefs.apiBaseURL, "https://api.openai.com/v1", "default API base URL")
    assertEqual(prefs.apiKey, "", "default API key should be empty")
    assertEqual(prefs.model, "gpt-4o-mini", "default model")

    // Persistence
    prefs.language = "en-US"
    assertEqual(prefs.language, "en-US", "language should persist")
    assertEqual(suite.string(forKey: Preferences.Key.language), "en-US", "language in UserDefaults")

    prefs.llmEnabled = false
    assert(!prefs.llmEnabled, "llmEnabled should persist as false")

    prefs.apiBaseURL = "https://custom.api.com/v1"
    assertEqual(prefs.apiBaseURL, "https://custom.api.com/v1", "API base URL should persist")

    prefs.apiKey = "sk-test123"
    assertEqual(prefs.apiKey, "sk-test123", "API key should persist")

    prefs.model = "gpt-4o"
    assertEqual(prefs.model, "gpt-4o", "model should persist")

    // Supported languages
    assertEqual(Preferences.supportedLanguages.count, 5, "should have 5 languages")
    assertEqual(Preferences.supportedLanguages.first?.code, "zh-TW", "first language code")
    assertEqual(Preferences.supportedLanguages.first?.name, "繁體中文", "first language name")

    let codes = Preferences.supportedLanguages.map { $0.code }
    assertEqual(codes.count, Set(codes).count, "language codes should be unique")

    suite.removePersistentDomain(forName: suiteName)
}

// ============================================================
// LLMRefiner Tests
// ============================================================

func testLLMRefinerURLBuilding() {
    // Standard base
    let url1 = LLMRefiner.buildEndpointURL(base: "https://api.openai.com/v1")
    assertEqual(url1?.absoluteString, "https://api.openai.com/v1/chat/completions", "standard URL")

    // Trailing slash
    let url2 = LLMRefiner.buildEndpointURL(base: "https://api.openai.com/v1/")
    assertEqual(url2?.absoluteString, "https://api.openai.com/v1/chat/completions", "trailing slash stripped")

    // Multiple trailing slashes
    let url3 = LLMRefiner.buildEndpointURL(base: "https://api.openai.com/v1///")
    assertEqual(url3?.absoluteString, "https://api.openai.com/v1/chat/completions", "multiple slashes stripped")

    // Custom base
    let url4 = LLMRefiner.buildEndpointURL(base: "https://my-proxy.com/api")
    assertEqual(url4?.absoluteString, "https://my-proxy.com/api/chat/completions", "custom base URL")
}

func testLLMRefinerRequestBody() {
    let body = LLMRefiner.buildRequestBody(model: "gpt-4o-mini", text: "測試")
    assertEqual(body["model"] as? String, "gpt-4o-mini", "body should contain model")
    assertEqual(body["temperature"] as? Double, 0.3, "body should contain temperature 0.3")

    let messages = body["messages"] as? [[String: String]]
    assertEqual(messages?.count, 2, "body should have 2 messages")
    assertEqual(messages?[0]["role"], "system", "first message is system")
    assertEqual(messages?[1]["role"], "user", "second message is user")
    assertEqual(messages?[1]["content"], "測試", "user message content")

    // System prompt should not be empty
    let systemContent = messages?[0]["content"] ?? ""
    assert(!systemContent.isEmpty, "system prompt should not be empty")
    assert(systemContent.contains("語音辨識"), "system prompt should mention 語音辨識")

    // Should serialize to JSON
    let data = try? JSONSerialization.data(withJSONObject: body)
    assert(data != nil, "body should serialize to JSON")
    assert((data?.count ?? 0) > 0, "serialized JSON should not be empty")
}

func testLLMRefinerResponseParsing() {
    // Valid response
    let validJSON: [String: Any] = [
        "choices": [
            ["message": ["role": "assistant", "content": "修正後的文字"]]
        ]
    ]
    let validData = try! JSONSerialization.data(withJSONObject: validJSON)
    assertEqual(LLMRefiner.parseResponse(data: validData), "修正後的文字", "valid response parsed")

    // Whitespace trimming
    let wsJSON: [String: Any] = [
        "choices": [
            ["message": ["role": "assistant", "content": "  trimmed  \n"]]
        ]
    ]
    let wsData = try! JSONSerialization.data(withJSONObject: wsJSON)
    assertEqual(LLMRefiner.parseResponse(data: wsData), "trimmed", "whitespace trimmed")

    // Empty content
    let emptyJSON: [String: Any] = [
        "choices": [
            ["message": ["role": "assistant", "content": "   "]]
        ]
    ]
    let emptyData = try! JSONSerialization.data(withJSONObject: emptyJSON)
    assert(LLMRefiner.parseResponse(data: emptyData) == nil, "empty content returns nil")

    // Empty choices
    let noChoicesJSON: [String: Any] = ["choices": [Any]()]
    let noChoicesData = try! JSONSerialization.data(withJSONObject: noChoicesJSON)
    assert(LLMRefiner.parseResponse(data: noChoicesData) == nil, "empty choices returns nil")

    // Malformed JSON
    let badData = "not json".data(using: .utf8)!
    assert(LLMRefiner.parseResponse(data: badData) == nil, "malformed JSON returns nil")

    // Error response (no choices key)
    let errJSON: [String: Any] = ["error": ["message": "Invalid API key"]]
    let errData = try! JSONSerialization.data(withJSONObject: errJSON)
    assert(LLMRefiner.parseResponse(data: errData) == nil, "error response returns nil")
}

func testLLMRefinerSystemPrompt() {
    let prompt = LLMRefiner.systemPrompt
    assert(prompt.contains("Python"), "system prompt mentions Python")
    assert(prompt.contains("JSON"), "system prompt mentions JSON")
    assert(prompt.contains("應該"), "system prompt mentions 應該")
    assert(prompt.contains("絕對禁止"), "system prompt mentions 絕對禁止")
    assert(prompt.contains("不得改寫"), "system prompt mentions 不得改寫")
}

// ============================================================
// Run all tests
// ============================================================

print("Running VoiceInput tests...\n")

testPreferences()
testLLMRefinerURLBuilding()
testLLMRefinerRequestBody()
testLLMRefinerResponseParsing()
testLLMRefinerSystemPrompt()

print("Results: \(passed) passed, \(failed) failed")
if !errors.isEmpty {
    print("\nFailures:")
    for e in errors { print(e) }
}
print("")
exit(failed > 0 ? 1 : 0)
