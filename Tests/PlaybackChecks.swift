import AppKit

@MainActor
private final class Probe: InputDevice {
    var cursor = CGPoint(x: 9, y: 4)
    var moves = [CGPoint]()
    var clicks = [String]()
    var keys = [KeyStroke]()
    var chunks = [[UInt16]]()
    var rawTypes = [CGEventType]()
    var rawPoints = [CGPoint]()
    func replay(_ event: CGEvent) {
        rawTypes.append(event.type)
        rawPoints.append(event.location)
        if Recorder.mouseTypes.contains(event.type) { cursor = event.location }
    }

    func position() -> CGPoint { cursor }
    func contains(_ p: CGPoint) -> Bool { (0..<10).contains(p.x) && (0..<10).contains(p.y) }
    func move(to p: CGPoint) { cursor = p; moves.append(p) }
    func click(at p: CGPoint, right: Bool, count: Int) { clicks.append("\(Int(p.x)),\(Int(p.y)) \(right) \(count)") }
    func key(_ stroke: KeyStroke) { keys.append(stroke) }
    func type(_ units: [UInt16]) { chunks.append(units) }
}

@main
@MainActor
private struct Checks {
    static func main() async throws {
        let first = Scenario.starters()[0]
        precondition(first.mode == .forever && first.steps.map(\.kind) == [.nudge, .wait] && first.steps[1].seconds == 19)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("Scenarios.json")
        let initial = try Library.read(from: path)
        precondition(initial.scenarios.count == 2)
        try initial.write(to: path)
        let loaded = try Library.read(from: path)
        precondition(loaded == initial)
        try Library([]).write(to: path)
        let empty = try Library.read(from: path)
        precondition(empty.scenarios.isEmpty)

        let input = Probe()
        let engine = Playback(input: input)
        let point = ScreenPoint(x: 3, y: 6)
        var move = ActionStep(kind: .move)
        move.point = point
        var right = ActionStep(kind: .click)
        right.clickStyle = .right
        var twice = ActionStep(kind: .click)
        twice.clickStyle = .double
        twice.point = ScreenPoint(x: 4, y: 2)
        var key = ActionStep(kind: .key)
        key.stroke = KeyStroke(code: 36, modifiers: 0, label: "Return")
        var type = ActionStep(kind: .text)
        type.text = "Абракадабра Привет!👋🏽👩‍👩‍👧‍👦\n新しい"
        var rest = ActionStep(kind: .wait)
        rest.seconds = 0.05
        let scenario = Scenario(name: "Test", steps: [move, right, twice, key, type, rest], mode: .count, repetitions: 2)
        var visits = [Int]()
        try await engine.run(scenario) { visits.append($0 * 10 + $1) }
        precondition(visits == [10,11,12,13,14,15,20,21,22,23,24,25])
        precondition(input.clicks == Array(repeating: ["3,6 true 1", "4,2 false 1", "4,2 false 2"], count: 2).flatMap { $0 })
        precondition(input.keys == [key.stroke!, key.stroke!])
        precondition(input.chunks.allSatisfy { $0.count <= 20 && String(decoding: $0, as: UTF16.self).utf16.elementsEqual($0) })
        precondition(String(decoding: input.chunks.flatMap { $0 }, as: UTF16.self) == type.text + type.text)

        let outside = ScreenPoint(x: -1000, y: 99)
        move.point = outside
        do {
            try await engine.run(Scenario(name: "Missing screen", steps: [move])) { _, _ in }
            fatalError("off-screen point accepted")
        } catch is PlaybackError {}

        for userMoves in [false, true] {
            input.cursor = CGPoint(x: 9, y: 4)
            let running = Task { try await engine.run(first) { _, _ in } }
            try await Task.sleep(for: .milliseconds(50))
            precondition(input.cursor == CGPoint(x: 8, y: 4))
            if userMoves { input.cursor = CGPoint(x: 2, y: 5) }
            running.cancel()
            do { try await running.value; fatalError("cancel ignored") } catch is CancellationError {}
            precondition(input.cursor == (userMoves ? CGPoint(x: 2, y: 5) : CGPoint(x: 9, y: 4)))
        }

        input.cursor = CGPoint(x: 4, y: 3)
        try await engine.run(Scenario(name: "Nudge", steps: [ActionStep(kind: .nudge)])) { _, _ in }
        precondition(input.moves.suffix(2) == [CGPoint(x: 5, y: 3), CGPoint(x: 4, y: 3)])

        rest.seconds = 3600
        let waiting = Task { try await engine.run(Scenario(name: "Wait", steps: [rest], mode: .forever)) { _, _ in } }
        try await Task.sleep(for: .milliseconds(30))
        waiting.cancel()
        do { try await waiting.value; fatalError("wait did not cancel") } catch is CancellationError {}

        var events = [CGEvent]()
        let quartz = MacInput { events.append($0) }
        try quartz.move(to: CGPoint(x: 12, y: 13))
        try quartz.click(at: CGPoint(x: 12, y: 13), right: true, count: 1)
        try quartz.click(at: CGPoint(x: 12, y: 13), right: false, count: 2)
        precondition(events.map(\.type) == [.mouseMoved, .rightMouseDown, .rightMouseUp, .leftMouseDown, .leftMouseUp])
        precondition(events.allSatisfy { $0.location == CGPoint(x: 12, y: 13) })
        precondition(events.last?.getIntegerValueField(.mouseEventClickState) == 2)
        events.removeAll()
        let flags: CGEventFlags = [.maskCommand, .maskShift]
        try quartz.key(KeyStroke(code: 8, modifiers: flags.rawValue, label: "⇧⌘C"))
        precondition(events.map(\.type) == [.flagsChanged, .flagsChanged, .keyDown, .keyUp, .flagsChanged, .flagsChanged])
        precondition(events.map { $0.flags.rawValue } == [CGEventFlags.maskShift.rawValue, flags.rawValue, flags.rawValue, flags.rawValue, CGEventFlags.maskShift.rawValue, 0])
        precondition(events.map { $0.getIntegerValueField(.keyboardEventKeycode) } == [56, 55, 8, 8, 55, 56])
        events.removeAll()
        let unicode = Array("Привет👋".utf16)
        try quartz.type(unicode)
        precondition(events.map(\.type) == [.keyDown, .keyUp])
        for event in events {
            var units = [UInt16](repeating: 0, count: 20)
            var length = 0
            event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
            precondition(Array(units.prefix(length)) == unicode)
        }

        var repeatCount = 0
        let forever = Task { try await engine.run(Scenario(name: "Loop", steps: [right], mode: .forever)) { cycle, _ in repeatCount = cycle } }
        try await Task.sleep(for: .milliseconds(260))
        forever.cancel()
        do { try await forever.value; fatalError("loop did not cancel") } catch is CancellationError {}
        precondition(repeatCount >= 2 && repeatCount <= 5)
        // Version 1.0 libraries must remain readable, including user-created steps.
        let oldJSON = """
        {"scenarios":[{"id":"11111111-1111-1111-1111-111111111111","name":"Old","steps":[{"id":"22222222-2222-2222-2222-222222222222","kind":"nudge","clickStyle":"Левый","text":"","seconds":1}],"mode":"До остановки","repetitions":3}],"selected":"11111111-1111-1111-1111-111111111111"}
        """
        let legacy = try JSONDecoder().decode(Library.self, from: Data(oldJSON.utf8))
        precondition(legacy.scenarios[0].canRun && legacy.scenarios[0].area == nil && legacy.scenarios[0].steps[0].nudgeDistance == 1)

        let area = WorkArea(first: ScreenPoint(x: 2, y: 2), second: ScreenPoint(x: 7, y: 7))
        precondition(area.isValid && area.contains(x: 2, y: 7) && !area.contains(x: 8, y: 3))
        right.point = ScreenPoint(x: 8, y: 3)
        let beforeClicks = input.clicks.count
        do {
            try await engine.run(Scenario(name: "Outside", steps: [right], area: area)) { _,_ in }
            fatalError("clicked outside area")
        } catch is PlaybackError {}
        precondition(input.clicks.count == beforeClicks)

        move.point = ScreenPoint(x: 2, y: 2)
        move.randomRadius = 500
        for _ in 0..<100 {
            try await engine.run(Scenario(name: "Random", steps: [move], area: area)) { _,_ in }
            precondition(area.contains(x: input.cursor.x, y: input.cursor.y))
        }
        let random = RandomRange(lower: 1, upper: 3)
        precondition((0..<100).allSatisfy { _ in (1...3).contains(random.sample()) })
        precondition(!RandomRange(lower: 5, upper: 1).isValid(in: 0...10))
        precondition(!RandomRange(lower: .nan, upper: 1).isValid(in: 0...10))

        // Capture the same CGEvents as the real tap, preserving holds, drags, scroll and timing.
        let capture = Recorder()
        let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: CGPoint(x: 3, y: 4), mouseButton: .left)!
        let drag = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: CGPoint(x: 5, y: 6), mouseButton: .left)!
        let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: CGPoint(x: 5, y: 6), mouseButton: .left)!
        let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true)!
        let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: false)!
        let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -50, wheel2: 10, wheel3: 0)!
        scroll.location = CGPoint(x: 5, y: 6)
        let f8 = CGEvent(keyboardEventSource: nil, virtualKey: HotKeys.stopCode, keyDown: true)!
        let f7 = CGEvent(keyboardEventSource: nil, virtualKey: HotKeys.playCode, keyDown: false)!
        capture.accept(f8, elapsed: 0)
        capture.accept(f7, elapsed: 0)
        let sequence = [down, drag, up, keyDown, keyUp, scroll]
        for (index, event) in sequence.enumerated() { capture.accept(event, elapsed: Double(index) * 0.02) }
        let recorded = capture.stop(elapsed: 0.11)!
        precondition(recorded.isValid && recorded.events!.count == sequence.count)
        let json = try JSONEncoder().encode(recorded)
        let decodedRecording = try JSONDecoder().decode(ActionStep.self, from: json)
        precondition(decodedRecording == recorded)
        input.cursor = CGPoint(x: 3, y: 4)
        try await engine.run(Scenario(name: "Replay", steps: [recorded], area: area)) { _,_ in }
        precondition(input.rawTypes == sequence.map(\.type))
        precondition(input.rawPoints[1] == CGPoint(x: 5, y: 6))

        input.rawTypes = []
        var outsideRecording = recorded
        let outsideDown = down.copy()!
        outsideDown.location = CGPoint(x: 8, y: 8)
        outsideRecording.events![0].data = outsideDown.data! as Data
        do {
            try await engine.run(Scenario(name: "Unsafe recording", steps: [outsideRecording], area: area)) { _,_ in }
            fatalError("unsafe recording started")
        } catch is PlaybackError {}
        precondition(input.rawTypes.isEmpty)

        // An interrupted recorded hold must release its own mouse and keyboard inputs.
        input.cursor = CGPoint(x: 3, y: 4)
        var hold = ActionStep(kind: .recording)
        hold.events = [CapturedEvent(time: 0, data: down.data! as Data), CapturedEvent(time: 0, data: keyDown.data! as Data)]
        hold.seconds = 100
        let holding = Task { try await engine.run(Scenario(name: "Hold", steps: [hold], area: area)) { _,_ in } }
        try await Task.sleep(for: .milliseconds(40))
        holding.cancel()
        do { try await holding.value; fatalError("hold not cancelled") } catch is CancellationError {}
        precondition(input.rawTypes == [.leftMouseDown, .keyDown, .keyUp, .leftMouseUp])

        input.rawTypes = []
        var flagsHold = ActionStep(kind: .recording)
        var combined = CGEventFlags()
        flagsHold.events = [(CGKeyCode(59), CGEventFlags.maskControl), (58, .maskAlternate), (55, .maskCommand)].map { code, mask in
            combined.insert(mask)
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            event.type = .flagsChanged
            event.flags = combined
            return CapturedEvent(time: 0, data: event.data! as Data)
        }
        flagsHold.seconds = 100
        let modifiersTask = Task { try await engine.run(Scenario(name: "Modifiers", steps: [flagsHold], area: area)) { _,_ in } }
        try await Task.sleep(for: .milliseconds(40))
        modifiersTask.cancel()
        do { try await modifiersTask.value; fatalError("modifiers not cancelled") } catch is CancellationError {}
        precondition(input.rawTypes == Array(repeating: .flagsChanged, count: 6))

        let motionCapture = Recorder()
        for index in 0..<1000 {
            let motion = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: index, y: 3), mouseButton: .left)!
            motionCapture.accept(motion, elapsed: Double(index) / 1000)
        }
        let sampled = motionCapture.stop(elapsed: 1)!
        precondition(sampled.events!.count <= 61 && sampled.events!.last!.time == 0.999)

        print("Passed: legacy persistence, sequence, loops, Unicode, capture/replay, drag/scroll, held-input cleanup, random bounds, work-area enforcement, cancellation.")
    }
}
