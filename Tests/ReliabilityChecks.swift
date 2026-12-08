import AppKit
import Carbon

@MainActor
private final class ReliabilityInput: InputDevice {
    var cursor = CGPoint(x: 10, y: 10)
    var events = [(CGEventType, Int64, UInt64)]()
    var onReplay: (() -> Void)?

    func position() -> CGPoint { cursor }
    func contains(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }
    func move(to point: CGPoint) { cursor = point }
    func click(at point: CGPoint, right: Bool, count: Int) {}
    func key(_ stroke: KeyStroke) {}
    func type(_ units: [UInt16]) {}
    func replay(_ event: CGEvent) {
        events.append((event.type, event.getIntegerValueField(.keyboardEventKeycode), event.flags.rawValue))
        onReplay?()
    }
}

@main
@MainActor
private struct ReliabilityChecks {
    static func main() async throws {
        try hotKeys()
        try capture()
        try captureBudget()
        try nativePayloads()
        try await modifierCleanup()
        try await denseRecordingCancellation()
        print("Passed: independent hotkey conflicts, configured controls, suspended stop, secure capture, native payload validation, left/right modifier cleanup, dense recording cancellation.")
    }

    private static func sendHotKey(_ id: UInt32) {
        var event: EventRef?
        precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(), 0, &event) == noErr)
        var identifier = EventHotKeyID(signature: 0x434C494B, id: id)
        precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout.size(ofValue: identifier), &identifier) == noErr)
        precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
        ReleaseEvent(event)
    }

    private static func hotKeys() throws {
        let optionalConflicts = HotKeys(registration: { code, _, _ in code == 103 })
        let warnings = try optionalConflicts.install(recordFunctionKey: 9, playFunctionKey: 10, stopFunctionKey: 11) { _ in }
        precondition(warnings.count == 3)
        precondition(HotKeys.isControl(code: 101, flags: []))
        precondition(HotKeys.isControl(code: 109, flags: []))
        precondition(HotKeys.isControl(code: 103, flags: []))
        precondition(!HotKeys.isControl(code: 97, flags: []))
        optionalConflicts.remove()

        let fallbackOnly = HotKeys(registration: { code, _, _ in code != 103 })
        let fallbackWarnings = try fallbackOnly.install(recordFunctionKey: 9, playFunctionKey: 10, stopFunctionKey: 11) { _ in }
        precondition(fallbackWarnings.count == 1)
        fallbackOnly.remove()

        var attempts = [UInt32]()
        let neitherStop = HotKeys(registration: { _, _, id in attempts.append(id); return false })
        do {
            try neitherStop.install { _ in }
            fatalError("Playback enabled without a global stop")
        } catch is PlaybackError {}
        precondition(attempts == [3, 3])
        neitherStop.remove()

        var calls = [UInt32]()
        let allAvailable = HotKeys(registration: { _, _, _ in true })
        try allAvailable.install { calls.append($0) }
        allAvailable.suspended = true
        sendHotKey(1)
        sendHotKey(2)
        sendHotKey(3)
        precondition(calls == [3])
        allAvailable.suspended = false
        sendHotKey(1)
        precondition(calls == [3, 1])
        allAvailable.remove()

        do {
            try allAvailable.install(recordFunctionKey: 13) { _ in }
            fatalError("Invalid function key accepted")
        } catch is PlaybackError {}
    }

    private static func capture() throws {
        var secure = false
        let recorder = Recorder(secureInputEnabled: { secure })
        let first = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        let second = CGEvent(keyboardEventSource: nil, virtualKey: 1, keyDown: true)!
        first.flags = []
        second.flags = []
        recorder.accept(first, elapsed: 0)
        secure = true
        recorder.accept(second, elapsed: 0.1)
        secure = false
        recorder.accept(second, elapsed: 0.2)
        let result = recorder.stop(elapsed: 0.3)!
        precondition(result.events?.count == 1)
        recorder.accept(second, elapsed: 0.4)
        precondition(recorder.stop(elapsed: 0.5) == nil)
    }

    private static func captureBudget() throws {
        let recorder = Recorder(secureInputEnabled: { false })
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        event.flags = []
        let cost = ((CFDataGetLength(event.data!) + 2) / 3) * 4 + 128
        let capacity = min(99_998, (16 * 1024 * 1024) / cost)
        for index in 0..<100_000 { recorder.accept(event, elapsed: Double(index) / 1000) }
        let step = recorder.stop(elapsed: 100)!
        precondition(step.events?.count == capacity)
        let encoded = try JSONEncoder().encode(step)
        precondition(encoded.count < 16 * 1024 * 1024)
        do {
            try recorder.start(maximumSerializedBytes: 0) { _ in }
            fatalError("Zero capture budget accepted")
        } catch is PlaybackError {}
    }

    private static func nativePayloads() throws {
        let key = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        try NativeEventValidation.validate(key)
        let decoded = try NativeEventValidation.decode(key.data! as Data)
        precondition(decoded.type == .keyDown)
        precondition(decoded.flags.rawValue & ~NativeEventValidation.allowedFlags.rawValue == 0)
        for data in [Data(), Data(repeating: 0, count: NativeEventValidation.maximumDataBytes + 1)] {
            do {
                _ = try NativeEventValidation.decode(data)
                fatalError("Invalid event blob accepted")
            } catch is PlaybackError {}
        }
        let invalidKey = key.copy()!
        invalidKey.setIntegerValueField(.keyboardEventKeycode, value: 65535)
        let invalidModifier = key.copy()!
        invalidModifier.type = .flagsChanged
        let invalidButton = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
        invalidButton.setIntegerValueField(.mouseEventButtonNumber, value: 0)
        let invalidPoint = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: 1_000_001, y: 0), mouseButton: .left)!
        let invalidType = key.copy()!
        invalidType.type = .tabletPointer
        for (index, event) in [invalidKey, invalidModifier, invalidButton, invalidPoint, invalidType].enumerated() {
            do {
                try NativeEventValidation.validate(event)
                fatalError("Invalid native event accepted at index \(index)")
            } catch is PlaybackError {}
        }
    }

    private static func modifierCleanup() async throws {
        let input = ReliabilityInput()
        var step = ActionStep(kind: .recording)
        var events = [CapturedEvent]()
        for code: CGKeyCode in [56, 60, 56] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            event.type = .flagsChanged
            event.flags = .maskShift
            events.append(CapturedEvent(time: 0, data: event.data! as Data))
        }
        step.events = events
        step.seconds = 60
        let task = Task { try await Playback(input: input).run(Scenario(name: "Modifier cleanup", steps: [step])) { _, _ in } }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        do { try await task.value; fatalError("Cancellation ignored") } catch is CancellationError {}
        precondition(input.events.count == 4)
        precondition(input.events.last!.1 == 60 && input.events.last!.2 == 0)
    }

    private static func denseRecordingCancellation() async throws {
        let input = ReliabilityInput()
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        let data = event.data! as Data
        var step = ActionStep(kind: .recording)
        step.events = Array(repeating: CapturedEvent(time: 0, data: data), count: 10_000)
        step.seconds = 1
        var task: Task<Void, Error>?
        var scheduled = false
        input.onReplay = {
            guard !scheduled else { return }
            scheduled = true
            Task { task?.cancel() }
        }
        task = Task { try await Playback(input: input).run(Scenario(name: "Dense recording", steps: [step])) { _, _ in } }
        do { try await task!.value; fatalError("Cancellation ignored") } catch is CancellationError {}
        precondition(input.events.count <= 65)
        precondition(input.events.last!.0 == .keyUp)
    }
}
