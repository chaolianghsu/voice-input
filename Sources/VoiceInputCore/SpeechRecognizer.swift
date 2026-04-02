import Speech
import AVFoundation

final class SpeechRecognizer {
    var onPartialResult: ((String) -> Void)?
    var onFinalResult: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private let silenceTimeout: TimeInterval = 30

    static func requestPermission(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status == .authorized)
            }
        }
    }

    func startRecognition() {
        let locale = Locale(identifier: Preferences.shared.language)
        recognizer = SFSpeechRecognizer(locale: locale)

        guard let recognizer = recognizer, recognizer.isAvailable else {
            debugLog("[VoiceInput] SpeechRecognizer not available for locale \(Preferences.shared.language)")
            onError?("語音辨識不可用")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request

        resetSilenceTimer()
        debugLog("[VoiceInput] Speech recognition started")

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }

            if let result = result {
                let text = result.bestTranscription.formattedString
                self.resetSilenceTimer()

                if result.isFinal {
                    debugLog("[VoiceInput] Final result: \(text)")
                    self.cleanup()
                    self.onFinalResult?(text)
                } else {
                    self.onPartialResult?(text)
                }
            }

            if let error = error {
                let nsError = error as NSError
                if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 216 {
                    return
                }
                debugLog("[VoiceInput] Speech recognition error: \(error.localizedDescription)")
                self.cleanup()
                self.onError?(error.localizedDescription)
            }
        }
    }

    func appendBuffer(_ buffer: AVAudioPCMBuffer) {
        recognitionRequest?.append(buffer)
    }

    func stopRecognition() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        recognitionRequest?.endAudio()
        debugLog("[VoiceInput] Speech recognition stopped (endAudio)")
    }

    func cancelRecognition() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
    }

    private func cleanup() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        recognitionRequest = nil
        recognitionTask = nil
    }

    private func resetSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceTimeout, repeats: false) { [weak self] _ in
            self?.stopRecognition()
        }
    }
}
