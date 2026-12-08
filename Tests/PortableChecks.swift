import AppKit

@MainActor
private final class PortableProbe: InputDevice {
    var cursor = CGPoint(x: 10, y: 10)
    var types = [CGEventType]()
    var flags = [UInt64]()
    var codes = [Int64]()
    var clicks = 0
    func position() -> CGPoint { cursor }
    func contains(_ point: CGPoint) -> Bool { (0...100).contains(point.x) && (0...100).contains(point.y) }
    func move(to point: CGPoint) { cursor = point }
    func click(at point: CGPoint, right: Bool, count: Int) { clicks += 1 }
    func key(_ stroke: KeyStroke) { codes.append(Int64(stroke.code)) }
    func type(_ units: [UInt16]) {}
    func replay(_ event: CGEvent) {
        types.append(event.type)
        flags.append(event.flags.rawValue)
        codes.append(event.getIntegerValueField(.keyboardEventKeycode))
        if Recorder.mouseTypes.contains(event.type) { cursor = event.location }
    }
}

@main
@MainActor
private struct PortableChecks {
    static func main() async throws {
        let key = PortableKey(key: "KeyA", modifiers: ["control", "shift"])
        precondition(key.isValid)
        let stroke = try PortableMacAdapter.nativeStroke(from: key)
        precondition(stroke.code == 0)
        precondition(PortableMacAdapter.portableKey(from: stroke) == key)
        precondition(!PortableKey(key: "KeyA", modifiers: ["shift", "shift"]).isValid)
        precondition(!PortableKey(key: String(repeating: "A", count: 1000)).isValid)
        precondition(!PortableInputEvent(time: 0, type: "scroll", point: ScreenPoint(x: 1, y: 1), scrollY: 0).isValid)

        let events = [
            PortableInputEvent(time: 0, type: "mouseDown", point: ScreenPoint(x: 10, y: 10), button: 0, clickCount: 1),
            PortableInputEvent(time: 0.01, type: "mouseMove", point: ScreenPoint(x: 20, y: 20), button: 0),
            PortableInputEvent(time: 0.02, type: "mouseUp", point: ScreenPoint(x: 20, y: 20), button: 0, clickCount: 1),
            PortableInputEvent(time: 0.03, type: "scroll", point: ScreenPoint(x: 20, y: 20), scrollX: 1, scrollY: -2),
            PortableInputEvent(time: 0.04, type: "keyDown", key: PortableKey(key: "ControlLeft", modifiers: ["control"])),
            PortableInputEvent(time: 0.05, type: "keyDown", key: PortableKey(key: "KeyA", modifiers: ["control"])),
            PortableInputEvent(time: 0.06, type: "keyUp", key: PortableKey(key: "KeyA", modifiers: ["control"])),
            PortableInputEvent(time: 0.07, type: "keyUp", key: PortableKey(key: "ControlLeft"))
        ]
        let native = try PortableMacAdapter.nativeEvents(from: events, duration: 0.08)
        precondition(tryTypes(native) == [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel, .flagsChanged, .keyDown, .keyUp, .flagsChanged])
        let restored = try PortableMacAdapter.portableEvents(from: native)
        precondition(restored == events)
        var step = ActionStep(kind: .recording)
        step.portableEvents = events
        step.seconds = 0.08
        precondition(step.isValid)
        let library = Library([Scenario(name: "Portable", steps: [step])])
        let encoded = try LibraryTransfer(library: library, preferences: AppPreferences()).encoded()
        var json = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        precondition(json["schemaVersion"] as? Int == 2)
        json["sourcePlatform"] = "windows"
        let windows = try LibraryTransfer.decode(JSONSerialization.data(withJSONObject: json))
        precondition(windows.library == library)
        precondition(windows.library.scenarios[0].canRun)
        let probe = PortableProbe()
        try await Playback(input: probe).run(windows.library.scenarios[0]) { _, _ in }
        precondition(probe.types == tryTypes(native))

        // Normalized exports retain semantics and remove duplicated native storage.
        var rawStep = step
        rawStep.portableEvents = nil
        rawStep.events = native
        var rawKey = ActionStep(kind: .key)
        rawKey.stroke = stroke
        let normalized = try PortableMacAdapter.normalizedForExport(Library([Scenario(name: "Legacy", steps: [rawStep, rawKey])]))
        precondition(normalized.scenarios[0].steps[0].events == nil)
        precondition(normalized.scenarios[0].steps[0].portableEvents == events)
        precondition(normalized.scenarios[0].steps[1].stroke == nil)
        precondition(normalized.scenarios[0].steps[1].portableKey == key)

        // Additional mouse buttons must never trap through a closed enum initializer.
        let extraButton = [
            PortableInputEvent(time: 0, type: "mouseDown", point: ScreenPoint(x: 1, y: 1), button: 4),
            PortableInputEvent(time: 0.01, type: "mouseUp", point: ScreenPoint(x: 1, y: 1), button: 4)
        ]
        let extraNative = try PortableMacAdapter.nativeEvents(from: extraButton, duration: 0.02)
        let extraEvent = try NativeEventValidation.decode(extraNative[0].data)
        precondition(extraEvent.getIntegerValueField(.mouseEventButtonNumber) == 4)

        // An unsupported imported key is rejected before the first event is posted.
        var unsupported = step
        unsupported.portableEvents = [events[0], PortableInputEvent(time: 0.01, type: "keyDown", key: PortableKey(key: "F24"))]
        probe.types = []
        do {
            try await Playback(input: probe).run(Scenario(name: "Unsupported", steps: [ActionStep(kind: .click), unsupported])) { _, _ in }
            fatalError("unsupported key was accepted")
        } catch is PortableAdapterError {}
        precondition(probe.types.isEmpty && probe.clicks == 0)
        var reserved = ActionStep(kind: .key)
        reserved.portableKey = PortableKey(key: "F6")
        do {
            try await Playback(input: probe).run(Scenario(name: "Reserved", steps: [ActionStep(kind: .click), reserved])) { _, _ in }
            fatalError("reserved control key accepted")
        } catch is PlaybackError {}
        precondition(probe.clicks == 0)

        // Cancellation releases portable held buttons and left/right modifiers.
        let holds = [
            PortableInputEvent(time: 0, type: "mouseDown", point: ScreenPoint(x: 10, y: 10), button: 0),
            PortableInputEvent(time: 0, type: "keyDown", key: PortableKey(key: "ControlLeft", modifiers: ["control"])),
            PortableInputEvent(time: 0, type: "keyDown", key: PortableKey(key: "ControlRight", modifiers: ["control"])),
            PortableInputEvent(time: 0, type: "keyDown", key: PortableKey(key: "KeyA", modifiers: ["control"]))
        ]
        step.portableEvents = holds
        step.seconds = 100
        probe.types = []
        let running = Task { try await Playback(input: probe).run(Scenario(name: "Cancel", steps: [step])) { _, _ in } }
        try await Task.sleep(for: .milliseconds(30))
        running.cancel()
        do { try await running.value; fatalError("cancel ignored") } catch is CancellationError {}
        precondition(probe.types.filter { $0 == .flagsChanged }.count == 4)
        precondition(probe.types.contains(.leftMouseUp) && probe.types.contains(.keyUp))
        precondition(probe.flags.suffix(4).allSatisfy { $0 == 0 })

        var malicious = library
        malicious.scenarios[0].steps[0].portableEvents![0].point = ScreenPoint(x: Int.max, y: 0)
        do { try malicious.validate(); fatalError("invalid point accepted") } catch is ModelError {}
        json["schemaVersion"] = 1
        let legacySchema = try LibraryTransfer.decode(JSONSerialization.data(withJSONObject: json))
        precondition(legacySchema.schemaVersion == 1)
        print("Passed portable checks: schema1/2, Windows JSON, keyboard/mouse/drag/scroll mapping, legacy export, unsupported-key preflight and held-input cleanup.")
    }

    private static func tryTypes(_ events: [CapturedEvent]) -> [CGEventType] {
        events.map { try! NativeEventValidation.decode($0.data).type }
    }
}
