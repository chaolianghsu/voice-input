import Cocoa
import Carbon

final class TextInjector {
    func inject(text: String, completion: (() -> Void)? = nil) {
        let pasteboard = NSPasteboard.general
        let backupItems = backupPasteboard(pasteboard)

        let originalInputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        let needsInputSourceSwitch = isCJKInputSource(originalInputSource)

        if needsInputSourceSwitch {
            switchToASCIIInputSource()
        }

        let switchDelay: Int = needsInputSourceSwitch ? 50 : 0

        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(switchDelay)) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)

            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) {
                self.simulatePaste()

                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                    if needsInputSourceSwitch, let original = originalInputSource {
                        let sourceID = Unmanaged.passUnretained(original).toOpaque()
                        TISSelectInputSource(Unmanaged.fromOpaque(sourceID).takeUnretainedValue())
                    }

                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) {
                        self.restorePasteboard(pasteboard, items: backupItems)
                        completion?()
                    }
                }
            }
        }
    }

    private func backupPasteboard(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        var backup: [NSPasteboardItem] = []
        guard let items = pasteboard.pasteboardItems else { return backup }

        for item in items {
            let newItem = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    newItem.setData(data, forType: type)
                }
            }
            backup.append(newItem)
        }
        return backup
    }

    private func restorePasteboard(_ pasteboard: NSPasteboard, items: [NSPasteboardItem]) {
        pasteboard.clearContents()
        if !items.isEmpty {
            pasteboard.writeObjects(items)
        }
    }

    private func isCJKInputSource(_ source: TISInputSource?) -> Bool {
        guard let source = source else { return false }
        guard let inputModePtr = TISGetInputSourceProperty(source, kTISPropertyInputModeID) else {
            return false
        }
        let inputMode = Unmanaged<CFString>.fromOpaque(inputModePtr).takeUnretainedValue() as String
        let cjkMarkers = ["Hans", "Hant", "Japanese", "Korean", "Pinyin", "Zhuyin", "Cangjie", "Wubi"]
        return cjkMarkers.contains { inputMode.contains($0) }
    }

    private func switchToASCIIInputSource() {
        let inputSourceCriteria: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsASCIICapable as String: true,
        ]
        guard let sources = TISCreateInputSourceList(inputSourceCriteria as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource],
              let asciiSource = sources.first else { return }
        TISSelectInputSource(asciiSource)
    }

    private func simulatePaste() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true) // V key
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
