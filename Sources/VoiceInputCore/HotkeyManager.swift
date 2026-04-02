import Cocoa

func debugLog(_ message: String) {
    let logFile = "/tmp/voiceinput-debug.log"
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"
    if let data = line.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: logFile) {
            if let handle = FileHandle(forWritingAtPath: logFile) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            }
        } else {
            FileManager.default.createFile(atPath: logFile, contents: data)
        }
    }
}

final class HotkeyManager {
    var onFnKeyDown: (() -> Void)?
    var onFnKeyUp: (() -> Void)?

    fileprivate var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isFnDown = false
    private var globalMonitor: Any?
    private var localMonitor: Any?

    func start() -> Bool {
        // Try CGEvent tap first (needs Accessibility permission, can suppress events)
        if startEventTap() {
            debugLog("[VoiceInput] Using CGEvent tap mode")
            return true
        }

        // Fallback: NSEvent global monitor (no Accessibility needed, can't suppress)
        debugLog("[VoiceInput] CGEvent tap failed, falling back to NSEvent global monitor")
        startGlobalMonitor()
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
        }
        eventTap = nil
        runLoopSource = nil
        isFnDown = false
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    // MARK: - CGEvent Tap (preferred)

    private func startEventTap() -> Bool {
        let eventMask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: hotkeyCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            debugLog("[VoiceInput] CGEvent.tapCreate returned nil")
            return false
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        debugLog("[VoiceInput] CGEvent tap started")
        return true
    }

    // MARK: - NSEvent Global Monitor (fallback)

    private func startGlobalMonitor() {
        // flagsChanged catches Fn on external keyboards; keyDown catches Globe key
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.flagsChanged, .keyDown, .keyUp]
        ) { [weak self] event in
            self?.handleNSEvent(event)
        }

        // Also monitor local events (when our app is in focus)
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.flagsChanged, .keyDown, .keyUp]
        ) { [weak self] event in
            self?.handleNSEvent(event)
            return event
        }

        debugLog("[VoiceInput] NSEvent global monitor started")
    }

    private func handleNSEvent(_ event: NSEvent) {
        // Check for Fn/Globe key via keyCode
        if event.type == .keyDown || event.type == .keyUp {
            let keyCode = event.keyCode
            // keyCode 63 = Fn, 179 = Globe key
            if keyCode == 63 || keyCode == 179 {
                if event.type == .keyDown && !isFnDown {
                    isFnDown = true
                    debugLog("[VoiceInput] NSEvent Fn/Globe DOWN (keyCode=\(keyCode))")
                    onFnKeyDown?()
                } else if event.type == .keyUp && isFnDown {
                    isFnDown = false
                    debugLog("[VoiceInput] NSEvent Fn/Globe UP (keyCode=\(keyCode))")
                    onFnKeyUp?()
                }
            }
            return
        }

        // flagsChanged: detect Fn via modifier flags
        if event.type == .flagsChanged {
            let fnPressed = event.modifierFlags.contains(.function)
            if fnPressed && !isFnDown {
                isFnDown = true
                debugLog("[VoiceInput] NSEvent Fn flagsChanged DOWN")
                onFnKeyDown?()
            } else if !fnPressed && isFnDown {
                isFnDown = false
                debugLog("[VoiceInput] NSEvent Fn flagsChanged UP")
                onFnKeyUp?()
            }
        }
    }

    // MARK: - CGEvent tap handler

    fileprivate func handleEvent(type: CGEventType, event: CGEvent) -> Bool {
        if type == .keyDown || type == .keyUp {
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            if keyCode == 63 || keyCode == 179 {
                if type == .keyDown && !isFnDown {
                    isFnDown = true
                    debugLog("[VoiceInput] CGEvent Fn/Globe DOWN (keyCode=\(keyCode))")
                    DispatchQueue.main.async { self.onFnKeyDown?() }
                    return true
                } else if type == .keyUp && isFnDown {
                    isFnDown = false
                    debugLog("[VoiceInput] CGEvent Fn/Globe UP (keyCode=\(keyCode))")
                    DispatchQueue.main.async { self.onFnKeyUp?() }
                    return true
                }
            }
            return false
        }

        if type == .flagsChanged {
            let flags = event.flags
            let fnPressed = flags.contains(.maskSecondaryFn)

            if fnPressed && !isFnDown {
                isFnDown = true
                debugLog("[VoiceInput] CGEvent Fn flagsChanged DOWN")
                DispatchQueue.main.async { self.onFnKeyDown?() }
                return true
            } else if !fnPressed && isFnDown {
                isFnDown = false
                debugLog("[VoiceInput] CGEvent Fn flagsChanged UP")
                DispatchQueue.main.async { self.onFnKeyUp?() }
                return true
            }
        }

        return false
    }
}

private func hotkeyCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo = userInfo else { return Unmanaged.passRetained(event) }
    let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        debugLog("[VoiceInput] Event tap re-enabled")
        if let tap = manager.eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passRetained(event)
    }

    if manager.handleEvent(type: type, event: event) {
        return nil
    }

    return Unmanaged.passRetained(event)
}
