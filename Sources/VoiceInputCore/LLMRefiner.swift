import Foundation

public final class LLMRefiner {
    public static let systemPrompt = """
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
        """

    public static func buildEndpointURL(base: String) -> URL? {
        let urlString = base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            + "/chat/completions"
        return URL(string: urlString)
    }

    public static func buildRequestBody(model: String, text: String) -> [String: Any] {
        return [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text],
            ],
            "temperature": 0.3,
        ]
    }

    public static func parseResponse(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String
        else { return nil }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func refine(text: String, completion: @escaping (String) -> Void) {
        let prefs = Preferences.shared

        guard prefs.llmEnabled, !prefs.apiKey.isEmpty else {
            completion(text)
            return
        }

        guard let url = Self.buildEndpointURL(base: prefs.apiBaseURL) else {
            completion(text)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(prefs.apiKey)", forHTTPHeaderField: "Authorization")

        let body = Self.buildRequestBody(model: prefs.model, text: text)
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard error == nil, let data = data else {
                DispatchQueue.main.async { completion(text) }
                return
            }
            let refined = Self.parseResponse(data: data)
            DispatchQueue.main.async { completion(refined ?? text) }
        }.resume()
    }

    func testConnection(completion: @escaping (Result<String, Error>) -> Void) {
        let prefs = Preferences.shared
        let urlString = prefs.apiBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            + "/chat/completions"
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "LLM", code: -1, userInfo: [NSLocalizedDescriptionKey: "無效的 URL"])))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(prefs.apiKey)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": prefs.model,
            "messages": [["role": "user", "content": "test"]],
            "max_tokens": 1,
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let httpResponse = response as? HTTPURLResponse else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "LLM", code: -1, userInfo: [NSLocalizedDescriptionKey: "無回應"])))
                }
                return
            }
            if httpResponse.statusCode == 200 {
                DispatchQueue.main.async { completion(.success("連線成功")) }
            } else {
                var message = "HTTP \(httpResponse.statusCode)"
                if let data = data, let body = String(data: data, encoding: .utf8) {
                    message += ": \(body.prefix(200))"
                }
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "LLM", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: message])))
                }
            }
        }.resume()
    }
}
