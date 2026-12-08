import AppKit

enum PortableAdapterError: LocalizedError {
    case unsupported(String)
    var errorDescription: String? {
        switch self { case .unsupported(let message): return message }
    }
}

@MainActor
enum PortableMacAdapter {
    private static let names: [UInt16: String] = [
        0: "KeyA", 1: "KeyS", 2: "KeyD", 3: "KeyF", 4: "KeyH", 5: "KeyG", 6: "KeyZ",
        7: "KeyX", 8: "KeyC", 9: "KeyV", 11: "KeyB", 12: "KeyQ", 13: "KeyW", 14: "KeyE",
        15: "KeyR", 16: "KeyY", 17: "KeyT", 18: "Digit1", 19: "Digit2", 20: "Digit3",
        21: "Digit4", 22: "Digit6", 23: "Digit5", 24: "Equal", 25: "Digit9", 26: "Digit7",
        27: "Minus", 28: "Digit8", 29: "Digit0", 30: "BracketRight", 31: "KeyO", 32: "KeyU",
        33: "BracketLeft", 34: "KeyI", 35: "KeyP", 36: "Enter", 37: "KeyL", 38: "KeyJ",
        39: "Quote", 40: "KeyK", 41: "Semicolon", 42: "Backslash", 43: "Comma", 44: "Slash",
        45: "KeyN", 46: "KeyM", 47: "Period", 48: "Tab", 49: "Space", 50: "Backquote",
        51: "Backspace", 53: "Escape", 54: "MetaRight", 55: "MetaLeft", 56: "ShiftLeft",
        58: "AltLeft", 59: "ControlLeft", 60: "ShiftRight", 61: "AltRight", 62: "ControlRight",
        64: "F17", 65: "NumpadDecimal", 67: "NumpadMultiply", 69: "NumpadAdd",
        75: "NumpadDivide", 78: "NumpadSubtract", 79: "F18", 80: "F19", 82: "Numpad0",
        83: "Numpad1", 84: "Numpad2", 85: "Numpad3", 86: "Numpad4", 87: "Numpad5",
        88: "Numpad6", 89: "Numpad7", 90: "F20", 91: "Numpad8", 92: "Numpad9",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        115: "Home", 116: "PageUp", 117: "Delete", 118: "F4", 119: "End", 120: "F2",
        121: "PageDown", 122: "F1", 123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp"
    ]
    private static let codes = Dictionary(uniqueKeysWithValues: names.map { ($0.value, $0.key) })
    private static let modifierFlags: [(String, CGEventFlags)] = [
        ("control", .maskControl), ("alt", .maskAlternate), ("shift", .maskShift), ("meta", .maskCommand)
    ]

    static func portableKey(from stroke: KeyStroke) -> PortableKey? {
        guard let name = names[stroke.code], stroke.modifiers & ~UInt64(0x001E0000) == 0 else { return nil }
        let flags = CGEventFlags(rawValue: stroke.modifiers)
        return PortableKey(key: name, modifiers: modifierFlags.filter { flags.contains($0.1) }.map(\.0))
    }

    static func nativeStroke(from key: PortableKey) throws -> KeyStroke {
        guard key.isValid, let code = codes[key.key] else {
            throw PortableAdapterError.unsupported("Клавиша «\(key.key)» не поддерживается macOS. Назначьте её заново.")
        }
        let flags = modifierFlags.filter { key.modifiers.contains($0.0) }.reduce(CGEventFlags()) { $0.union($1.1) }
        return KeyStroke(code: code, modifiers: flags.rawValue, label: key.label)
    }

    static func normalizedForExport(_ library: Library) throws -> Library {
        try library.validate()
        var result = library
        for scenarioIndex in result.scenarios.indices {
            for stepIndex in result.scenarios[scenarioIndex].steps.indices {
                var step = result.scenarios[scenarioIndex].steps[stepIndex]
                if step.kind == .key {
                    if step.portableKey == nil, let stroke = step.stroke { step.portableKey = portableKey(from: stroke) }
                    if step.portableKey != nil { step.stroke = nil }
                }
                if step.kind == .recording {
                    if step.portableEvents == nil, let events = step.events, !events.isEmpty {
                        do { step.portableEvents = try portableEvents(from: events) }
                        catch is PortableAdapterError {
                            // Mac-only input remains available locally and is flagged in the export preview.
                        }
                    }
                    if step.portableEvents != nil { step.events = nil }
                }
                result.scenarios[scenarioIndex].steps[stepIndex] = step
            }
        }
        try result.validate()
        return result
    }

    static func portableEvents(from captured: [CapturedEvent]) throws -> [PortableInputEvent] {
        var result = [PortableInputEvent]()
        var modifiers = Set<Int64>()
        for sample in captured {
            let event = try NativeEventValidation.decode(sample.data)
            var portable = PortableInputEvent(time: sample.time, type: "")
            if Recorder.mouseTypes.contains(event.type) {
                let capturedFlags = event.flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand])
                let knownFlags = modifiers.reduce(CGEventFlags()) { $0.union(NativeEventValidation.modifierMasks[$1] ?? []) }
                guard capturedFlags == knownFlags else {
                    throw PortableAdapterError.unsupported("Запись содержит удерживаемый модификатор без события нажатия.")
                }
                guard event.location.x.rounded() == event.location.x, event.location.y.rounded() == event.location.y else {
                    throw PortableAdapterError.unsupported("Запись содержит дробные координаты macOS.")
                }
                portable.point = ScreenPoint(x: Int(event.location.x), y: Int(event.location.y))
            }
            switch event.type {
            case .mouseMoved:
                portable.type = "mouseMove"
            case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                portable.type = "mouseMove"
                portable.button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
                portable.type = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) ? "mouseDown" : "mouseUp"
                portable.button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
                let clicks = Int(event.getIntegerValueField(.mouseEventClickState))
                portable.clickCount = max(1, clicks)
            case .scrollWheel:
                guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
                      event.getIntegerValueField(.scrollWheelEventDeltaAxis3) == 0 else {
                    throw PortableAdapterError.unsupported("Плавная или трёхмерная прокрутка сохраняется в формате macOS.")
                }
                portable.type = "scroll"
                portable.scrollX = Int(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
                portable.scrollY = Int(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            case .keyDown, .keyUp, .flagsChanged:
                let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                guard let name = names[code], !event.flags.contains(.maskAlphaShift),
                      !event.flags.contains(.maskSecondaryFn) || name.hasPrefix("F") else {
                    throw PortableAdapterError.unsupported("Запись содержит Fn, Caps Lock, JIS или другую клавишу macOS.")
                }
                let stroke = KeyStroke(code: code, modifiers: event.flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand]).rawValue, label: "")
                portable.key = portableKey(from: stroke)
                if event.type == .flagsChanged {
                    guard let mask = NativeEventValidation.modifierMasks[Int64(code)] else {
                        throw PortableAdapterError.unsupported("Этот модификатор macOS не имеет переносимого представления.")
                    }
                    let down = event.flags.contains(mask) && !modifiers.contains(Int64(code))
                    if down { modifiers.insert(Int64(code)) } else { modifiers.remove(Int64(code)) }
                    portable.type = down ? "keyDown" : "keyUp"
                } else {
                    portable.type = event.type == .keyDown ? "keyDown" : "keyUp"
                }
            default:
                throw PortableAdapterError.unsupported("Тип события macOS не имеет переносимого представления.")
            }
            guard portable.isValid else {
                throw PortableAdapterError.unsupported("Запись содержит действие, недоступное на другой платформе.")
            }
            result.append(portable)
        }
        return result
    }

    static func nativeEvents(from portable: [PortableInputEvent], duration: Double) throws -> [CapturedEvent] {
        try PortableSequence.validate(portable, duration: duration)
        var result = [CapturedEvent]()
        var buttons = Set<Int>()
        var modifiers = Set<Int64>()
        for sample in portable {
            let event: CGEvent?
            let point = sample.point.map { CGPoint(x: $0.x, y: $0.y) } ?? .zero
            switch sample.type {
            case "mouseMove":
                let button = sample.button ?? buttons.sorted().first
                let type: CGEventType = button == nil ? .mouseMoved : button == 0 ? .leftMouseDragged : button == 1 ? .rightMouseDragged : .otherMouseDragged
                event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: CGMouseButton(rawValue: UInt32(button ?? 0)) ?? .center)
                event?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button ?? 0))
            case "mouseDown", "mouseUp":
                let button = sample.button!
                let down = sample.type == "mouseDown"
                let type: CGEventType = button == 0 ? (down ? .leftMouseDown : .leftMouseUp) : button == 1 ? (down ? .rightMouseDown : .rightMouseUp) : (down ? .otherMouseDown : .otherMouseUp)
                event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: CGMouseButton(rawValue: UInt32(button)) ?? .center)
                event?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(sample.clickCount ?? 1))
                if down { buttons.insert(button) } else { buttons.remove(button) }
            case "scroll":
                event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                wheel1: Int32(sample.scrollY ?? 0), wheel2: Int32(sample.scrollX ?? 0), wheel3: 0)
                event?.location = point
            case "keyDown", "keyUp":
                let stroke = try nativeStroke(from: sample.key!)
                let down = sample.type == "keyDown"
                event = CGEvent(keyboardEventSource: nil, virtualKey: stroke.code, keyDown: down)
                var flags = CGEventFlags(rawValue: stroke.modifiers)
                if let mask = NativeEventValidation.modifierMasks[Int64(stroke.code)] {
                    event?.type = .flagsChanged
                    if down { modifiers.insert(Int64(stroke.code)) } else { modifiers.remove(Int64(stroke.code)) }
                    let sameModifierHeld = modifiers.contains { NativeEventValidation.modifierMasks[$0] == mask }
                    if sameModifierHeld { flags.insert(mask) } else { flags.remove(mask) }
                }
                event?.flags = flags
            default: throw PortableAdapterError.unsupported("Неизвестный тип переносимого события.")
            }
            guard let event else { throw PlaybackError("macOS не удалось создать переносимое событие.") }
            if !["keyDown", "keyUp"].contains(sample.type) {
                event.flags = modifiers.reduce(CGEventFlags()) { $0.union(NativeEventValidation.modifierMasks[$1] ?? []) }
            }
            try NativeEventValidation.validate(event)
            // Serialize after applying flags so replay receives only reconstructed fields.
            guard let normalizedData = event.data else { throw PlaybackError("Не удалось сохранить событие.") }
            result.append(CapturedEvent(time: sample.time, data: normalizedData as Data))
        }
        return result
    }
}
