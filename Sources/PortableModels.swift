import Foundation

struct PortableKey: Codable, Equatable {
    var key: String
    var modifiers: [String] = []

    static let modifierOrder = ["control", "alt", "shift", "meta"]
    private static let namedKeys: Set<String> = [
        "Enter", "Tab", "Space", "Backspace", "Escape", "Delete", "Insert",
        "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown",
        "ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight",
        "MetaLeft", "MetaRight", "CapsLock", "Backquote", "Minus", "Equal", "BracketLeft",
        "BracketRight", "Backslash", "Semicolon", "Quote", "Comma", "Period", "Slash",
        "NumpadAdd", "NumpadSubtract", "NumpadMultiply", "NumpadDivide", "NumpadDecimal",
        "NumLock", "PrintScreen", "ScrollLock", "Pause", "ContextMenu"
    ]
    var isValid: Bool {
        guard key.utf8.count <= 32 else { return false }
        let function = (1...24).contains(where: { key == "F\($0)" })
        let letter = key.count == 4 && key.hasPrefix("Key") && key.last.map { ("A"..."Z").contains(String($0)) } == true
        let digit = key.count == 6 && key.hasPrefix("Digit") && key.last.map { ("0"..."9").contains(String($0)) } == true
        let numpad = key.count == 7 && key.hasPrefix("Numpad") && key.last.map { ("0"..."9").contains(String($0)) } == true
        return (Self.namedKeys.contains(key) || function || letter || digit || numpad) &&
            modifiers.count <= 4 && Set(modifiers).count == modifiers.count &&
            modifiers.allSatisfy(Self.modifierOrder.contains)
    }
    var modifierName: String? {
        switch key {
        case "ControlLeft", "ControlRight": return "control"
        case "AltLeft", "AltRight": return "alt"
        case "ShiftLeft", "ShiftRight": return "shift"
        case "MetaLeft", "MetaRight": return "meta"
        default: return nil
        }
    }
    var label: String {
        let marks = ["control": "⌃", "alt": "⌥", "shift": "⇧", "meta": "⌘"]
        let prefix = Self.modifierOrder.filter(modifiers.contains).compactMap { marks[$0] }.joined()
        let names = ["Enter": "Return", "Space": "Пробел", "Backspace": "Delete", "Escape": "Esc",
                     "Delete": "⌦", "ArrowLeft": "←", "ArrowRight": "→", "ArrowUp": "↑", "ArrowDown": "↓"]
        let name = names[key] ?? (key.hasPrefix("Key") ? String(key.dropFirst(3)) : key.hasPrefix("Digit") ? String(key.dropFirst(5)) : key)
        return prefix + name
    }

    private enum CodingKeys: String, CodingKey { case key, modifiers }
}

struct PortableInputEvent: Codable, Equatable {
    var time: Double
    var type: String
    var point: ScreenPoint?
    var button: Int?
    var clickCount: Int?
    var key: PortableKey?
    var scrollX: Int?
    var scrollY: Int?

    static let types: Set<String> = ["mouseMove", "mouseDown", "mouseUp", "scroll", "keyDown", "keyUp"]

    var isValid: Bool {
        guard time.isFinite, (0...86400).contains(time), Self.types.contains(type),
              point.map({ [$0.x, $0.y].allSatisfy { (-1_000_000...1_000_000).contains($0) } }) ?? true,
              button.map({ (0...4).contains($0) }) ?? true,
              clickCount.map({ (1...3).contains($0) }) ?? true,
              key?.isValid ?? true,
              scrollX.map({ (-100_000...100_000).contains($0) }) ?? true,
              scrollY.map({ (-100_000...100_000).contains($0) }) ?? true else { return false }
        switch type {
        case "mouseMove": return point != nil && key == nil && clickCount == nil && scrollX == nil && scrollY == nil
        case "mouseDown", "mouseUp": return point != nil && button != nil && key == nil && scrollX == nil && scrollY == nil
        case "scroll":
            return point != nil && button == nil && clickCount == nil && key == nil &&
                (scrollX != nil || scrollY != nil) && ((scrollX ?? 0) != 0 || (scrollY ?? 0) != 0)
        case "keyDown", "keyUp":
            return key != nil && point == nil && button == nil && clickCount == nil && scrollX == nil && scrollY == nil
        default: return false
        }
    }
}

enum PortableSequence {
    static func validate(_ events: [PortableInputEvent], duration: Double) throws {
        guard !events.isEmpty, events.count <= 100_000, duration.isFinite, (0...86400).contains(duration) else {
            throw ModelError.invalid("Некорректная переносимая запись.")
        }
        var previous = 0.0
        for event in events {
            guard event.isValid, event.time >= previous, event.time <= duration else {
                throw ModelError.invalid("Переносимая запись содержит некорректное событие.")
            }
            previous = event.time
        }
    }
}
