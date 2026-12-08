import AppKit
import Carbon

@MainActor
final class HotKeys {
    static let recordCode: UInt16 = 97 // Default F6
    static let playCode: UInt16 = 98   // Default F7
    static let stopCode: UInt16 = 100  // Default F8
    static private(set) var controlCodes: Set<UInt16> = [recordCode, playCode, stopCode]
    static let fallbackLabel = "⌃⌥⌘K"
    static let fallbackModifiers = UInt64(NSEvent.ModifierFlags([.control, .option, .command]).rawValue)
    private static let functionCodes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
    private var keys = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private var action: ((UInt32) -> Void)?
    private let registrationOverride: ((UInt16, UInt32, UInt32) -> Bool)?
    var suspended = false

    init(registration: ((UInt16, UInt32, UInt32) -> Bool)? = nil) {
        registrationOverride = registration
    }

    @discardableResult
    func install(recordFunctionKey: Int = 6, playFunctionKey: Int = 7, stopFunctionKey: Int = 8,
                 _ action: @escaping (UInt32) -> Void) throws -> [String] {
        remove()
        let functionKeys = [recordFunctionKey, playFunctionKey, stopFunctionKey]
        guard functionKeys.allSatisfy({ (1...12).contains($0) }) else {
            throw PlaybackError("Для горячих клавиш выберите F1–F12.")
        }
        let codes = functionKeys.map { Self.functionCodes[$0 - 1] }
        Self.controlCodes = Set(codes)
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var received = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &received) == noErr,
                  received.signature == 0x434C494B else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                if received.id == 3 || !shortcut.suspended { shortcut.action?(received.id) }
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else {
            remove()
            throw PlaybackError("Не удалось подключить горячие клавиши.")
        }

        // A global stop remains available even when an optional shortcut is occupied.
        let stopAvailable = register(code: codes[2], modifiers: 0, id: 3)
        let fallbackAvailable = register(code: UInt16(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey | cmdKey), id: 3)
        guard stopAvailable || fallbackAvailable else {
            remove()
            throw PlaybackError("Оба сочетания остановки заняты: F\(stopFunctionKey) и \(Self.fallbackLabel). Освободите одно из них в другой программе.")
        }

        var warnings = [String]()
        if !stopAvailable { warnings.append("F\(stopFunctionKey) занята. Для остановки используйте \(Self.fallbackLabel).") }
        if !fallbackAvailable { warnings.append("\(Self.fallbackLabel) занята. Для остановки используйте F\(stopFunctionKey).") }
        if !register(code: codes[0], modifiers: 0, id: 1) {
            warnings.append("F\(recordFunctionKey) занята. Запись можно начать кнопкой в Click.")
        }
        if !register(code: codes[1], modifiers: 0, id: 2) {
            warnings.append("F\(playFunctionKey) занята. Сценарий можно запустить кнопкой в Click.")
        }
        return warnings
    }

    private func register(code: UInt16, modifiers: UInt32, id: UInt32) -> Bool {
        if let registrationOverride { return registrationOverride(code, modifiers, id) }
        var key: EventHotKeyRef?
        let eventID = EventHotKeyID(signature: 0x434C494B, id: id)
        guard RegisterEventHotKey(UInt32(code), modifiers, eventID, GetApplicationEventTarget(), 0, &key) == noErr, let key else {
            return false
        }
        keys.append(key)
        return true
    }

    static func isControl(code: UInt16, flags: CGEventFlags) -> Bool {
        controlCodes.contains(code) || (code == 40 && flags.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift]).rawValue == fallbackModifiers)
    }

    func remove() {
        keys.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
        keys = []
        handler = nil
        action = nil
    }
}
