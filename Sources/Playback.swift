import AppKit
import Carbon

struct PlaybackError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor
enum NativeEventValidation {
    static let maximumDataBytes = 65_536
    static let modifierMasks: [Int64: CGEventFlags] = [
        54: .maskCommand, 55: .maskCommand, 56: .maskShift, 60: .maskShift,
        59: .maskControl, 62: .maskControl, 58: .maskAlternate, 61: .maskAlternate, 63: .maskSecondaryFn
    ]
    static let allowedFlags: CGEventFlags = [
        .maskAlphaShift, .maskShift, .maskControl, .maskAlternate, .maskCommand,
        .maskNumericPad, .maskHelp, .maskSecondaryFn, .maskNonCoalesced
    ]

    static func decode(_ data: Data) throws -> CGEvent {
        guard !data.isEmpty, data.count <= maximumDataBytes,
              let event = CGEvent(withDataAllocator: nil, data: data as CFData) else {
            throw PlaybackError("Запись содержит повреждённое событие.")
        }
        try validate(event)
        event.flags = event.flags.intersection(allowedFlags)
        return event
    }

    static func validate(_ event: CGEvent) throws {
        guard Recorder.eventTypes.contains(event.type),
              event.flags.rawValue <= UInt64(UInt32.max) else {
            throw PlaybackError("Запись содержит неподдерживаемое событие.")
        }
        if Recorder.mouseTypes.contains(event.type) {
            let point = event.location
            guard point.x.isFinite, point.y.isFinite, abs(point.x) <= 1_000_000, abs(point.y) <= 1_000_000 else {
                throw PlaybackError("Запись содержит некорректные координаты.")
            }
        }
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            guard (0...127).contains(code) else { throw PlaybackError("Запись содержит неизвестную клавишу.") }
            if event.type == .flagsChanged && modifierMasks[code] == nil && code != 57 {
                throw PlaybackError("Запись содержит неизвестный модификатор.")
            }
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard event.getIntegerValueField(.mouseEventButtonNumber) == 0 else {
                throw PlaybackError("Запись содержит некорректную кнопку мыши.")
            }
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged:
            guard event.getIntegerValueField(.mouseEventButtonNumber) == 1 else {
                throw PlaybackError("Запись содержит некорректную кнопку мыши.")
            }
        case .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            guard (2...31).contains(event.getIntegerValueField(.mouseEventButtonNumber)) else {
                throw PlaybackError("Запись содержит неизвестную кнопку мыши.")
            }
        case .scrollWheel:
            for field in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2, .scrollWheelEventDeltaAxis3] {
                guard (Int64(Int32.min)...Int64(Int32.max)).contains(event.getIntegerValueField(field)) else {
                    throw PlaybackError("Запись содержит некорректную прокрутку.")
                }
            }
        default: break
        }
    }
}

@MainActor
protocol InputDevice {
    func position() throws -> CGPoint
    func contains(_ point: CGPoint) -> Bool
    func move(to point: CGPoint) throws
    func click(at point: CGPoint, right: Bool, count: Int) throws
    func key(_ stroke: KeyStroke) throws
    func type(_ units: [UInt16]) throws
    func replay(_ event: CGEvent) throws
}

extension InputDevice {
    func replay(_ event: CGEvent) throws { throw PlaybackError("Устройство не поддерживает запись.") }
}

@MainActor
struct MacInput: InputDevice {
    private let source = CGEventSource(stateID: .privateState)
    var send: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }

    func position() throws -> CGPoint {
        guard let point = CGEvent(source: nil)?.location else { throw eventError }
        return point
    }

    func contains(_ point: CGPoint) -> Bool {
        var count: UInt32 = 0
        return CGGetDisplaysWithPoint(point, 0, nil, &count) == .success && count > 0
    }

    private var eventError: PlaybackError { PlaybackError("macOS не удалось создать событие ввода.") }

    func move(to point: CGPoint) throws {
        guard let event = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) else { throw eventError }
        send(event)
    }

    func click(at point: CGPoint, right: Bool, count: Int) throws {
        let button: CGMouseButton = right ? .right : .left
        guard let down = CGEvent(mouseEventSource: source, mouseType: right ? .rightMouseDown : .leftMouseDown, mouseCursorPosition: point, mouseButton: button),
              let up = CGEvent(mouseEventSource: source, mouseType: right ? .rightMouseUp : .leftMouseUp, mouseCursorPosition: point, mouseButton: button) else { throw eventError }
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            send(event)
        }
    }

    func key(_ stroke: KeyStroke) throws {
        let flags = CGEventFlags(rawValue: stroke.modifiers)
        guard stroke.code <= 127, flags.rawValue & ~NativeEventValidation.allowedFlags.rawValue == 0,
              !HotKeys.isControl(code: stroke.code, flags: flags) else {
            throw PlaybackError("Эта клавиша недоступна для шага. Проверьте сочетания в настройках Click.")
        }
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: false) else { throw eventError }
        let modifiers: [(CGEventFlags, CGKeyCode)] = [(.maskControl, 59), (.maskAlternate, 58), (.maskShift, 56), (.maskCommand, 55)]
        var active = CGEventFlags()
        var presses = [CGEvent]()
        var releases = [CGEvent]()
        for (mask, code) in modifiers where flags.contains(mask) {
            guard let press = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
                  let release = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { throw eventError }
            release.type = .flagsChanged
            release.flags = active
            active.insert(mask)
            press.type = .flagsChanged
            press.flags = active
            presses.append(press)
            releases.append(release)
        }
        down.flags = flags
        up.flags = flags
        for event in presses + [down, up] + releases.reversed() { send(event) }
    }

    func replay(_ event: CGEvent) throws {
        try NativeEventValidation.validate(event)
        event.flags = event.flags.intersection(NativeEventValidation.allowedFlags)
        event.timestamp = DispatchTime.now().uptimeNanoseconds
        event.setIntegerValueField(.eventSourceUserData, value: Recorder.eventMarker)
        send(event)
    }

    func type(_ units: [UInt16]) throws {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { throw eventError }
        for event in [down, up] {
            event.flags = []
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            send(event)
        }
    }
}

@MainActor
struct Playback {
    var input: InputDevice

    func run(_ scenario: Scenario, progress: (Int, Int) -> Void) async throws {
        guard scenario.canRun else { throw PlaybackError("Проверьте шаги, область и число повторов.") }
        // Reject unsupported imported keys before any action in the scenario.
        var inspected = 0
        for step in scenario.steps {
            let keys = [step.portableKey].compactMap { $0 } + (step.portableEvents ?? []).compactMap(\.key)
            for key in keys {
                if inspected % 500 == 0 { try Task.checkCancellation(); await Task.yield() }
                let stroke = try PortableMacAdapter.nativeStroke(from: key)
                if HotKeys.isControl(code: stroke.code, flags: CGEventFlags(rawValue: stroke.modifiers)) {
                    throw PlaybackError("Сценарий использует горячую клавишу Click. Измените сочетания в настройках.")
                }
                inspected += 1
            }
        }
        var cycle = 0
        while scenario.iterations.map({ cycle < $0 }) ?? true {
            cycle += 1
            let start = ContinuousClock.now
            for (index, step) in scenario.steps.enumerated() {
                try Task.checkCancellation()
                progress(cycle, index)
                try await perform(step, area: scenario.area)
                let hasNext = index + 1 < scenario.steps.count || scenario.iterations != cycle
                if hasNext && ![.wait, .nudge, .recording].contains(step.kind) {
                    try await Task.sleep(for: .milliseconds(65))
                }
            }
            if scenario.iterations != cycle {
                try await Task.sleep(until: start.advanced(by: .milliseconds(80)), clock: .continuous)
            }
        }
    }

    private func check(_ point: CGPoint, area: WorkArea?) throws {
        guard input.contains(point) else { throw PlaybackError("Точка вне подключённых экранов. Выберите её заново.") }
        if let area, !area.contains(x: point.x, y: point.y) {
            throw PlaybackError("Остановлено: курсор или действие за границами рабочей области.")
        }
    }

    private func target(_ base: CGPoint, radius: Double?, area: WorkArea?) throws -> CGPoint {
        try check(base, area: area)
        guard let radius, radius > 0 else { return base }
        let lowX = max(base.x - radius, area.map { Double($0.minX) } ?? -Double.infinity)
        let highX = min(base.x + radius, area.map { Double($0.maxX) } ?? Double.infinity)
        let lowY = max(base.y - radius, area.map { Double($0.minY) } ?? -Double.infinity)
        let highY = min(base.y + radius, area.map { Double($0.maxY) } ?? Double.infinity)
        for _ in 0..<100 {
            let sample = CGPoint(x: Double.random(in: lowX...highX), y: Double.random(in: lowY...highY))
            if input.contains(sample) { return sample }
        }
        return base
    }

    private func perform(_ step: ActionStep, area: WorkArea?) async throws {
        switch step.kind {
        case .nudge:
            let origin = try input.position()
            try check(origin, area: area)
            let amount = step.randomDistance?.sample() ?? step.nudgeDistance
            let plus = CGPoint(x: origin.x + amount, y: origin.y)
            let minus = CGPoint(x: origin.x - amount, y: origin.y)
            let fitsPlus = input.contains(plus) && (area?.contains(x: plus.x, y: plus.y) ?? true)
            let destination = fitsPlus ? plus : minus
            try check(destination, area: area)
            try input.move(to: destination)
            do {
                try await Task.sleep(for: .seconds(step.randomSeconds?.sample() ?? step.seconds))
            } catch {
                if (try? input.position()) == destination { try? input.move(to: origin) }
                throw error
            }
            if try input.position() == destination { try input.move(to: origin) }
        case .wait:
            try await Task.sleep(for: .seconds(step.randomSeconds?.sample() ?? step.seconds))
        case .move:
            guard let p = step.point else { throw PlaybackError("Выберите точку для перемещения.") }
            try input.move(to: target(CGPoint(x: p.x, y: p.y), radius: step.randomRadius, area: area))
        case .click:
            let base = try step.point.map { CGPoint(x: $0.x, y: $0.y) } ?? input.position()
            let p = try target(base, radius: step.randomRadius, area: area)
            if step.point != nil || step.randomRadius != nil { try input.move(to: p) }
            try input.click(at: p, right: step.clickStyle == .right, count: 1)
            if step.clickStyle == .double {
                try await Task.sleep(for: .milliseconds(55))
                try check(input.position(), area: area)
                try input.click(at: p, right: false, count: 2)
            }
        case .key:
            try check(input.position(), area: area)
            let stroke: KeyStroke
            if let portable = step.portableKey { stroke = try PortableMacAdapter.nativeStroke(from: portable) }
            else if let saved = step.stroke { stroke = saved }
            else { throw PlaybackError("Запишите сочетание клавиш.") }
            try input.key(stroke)
        case .text:
            var chunk = [UInt16]()
            for scalar in step.text.unicodeScalars {
                let units = scalar.utf16
                if chunk.count + units.count > 20 {
                    try check(input.position(), area: area)
                    try input.type(chunk)
                    try await Task.sleep(for: .milliseconds(12))
                    chunk.removeAll(keepingCapacity: true)
                }
                chunk.append(contentsOf: units)
            }
            if !chunk.isEmpty {
                try check(input.position(), area: area)
                try input.type(chunk)
            }
        case .recording:
            try await playRecording(step, area: area)
        }
        await Task.yield()
    }

    private func playRecording(_ step: ActionStep, area: WorkArea?) async throws {
        let events: [CapturedEvent]
        if let portable = step.portableEvents {
            events = try PortableMacAdapter.nativeEvents(from: portable, duration: step.seconds)
        } else {
            guard let saved = step.events else { throw PlaybackError("Запись не содержит событий.") }
            events = saved
        }
        // Validate the entire path before emitting the first recorded input.
        for (index, sample) in events.enumerated() {
            if index % 500 == 0 {
                try Task.checkCancellation()
                await Task.yield()
            }
            let event = try NativeEventValidation.decode(sample.data)
            if Recorder.mouseTypes.contains(event.type) { try check(event.location, area: area) }
            if [.keyDown, .keyUp, .flagsChanged].contains(event.type),
               HotKeys.isControl(code: UInt16(event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags) {
                throw PlaybackError("Запись использует горячую клавишу Click. Измените сочетания в настройках.")
            }
        }
        let started = ContinuousClock.now
        var held = [Int64: CGEvent]()
        var buttons = [Int64: CGEvent]()
        var modifiers = [Int64: CGEvent]()
        var lastPoint = try input.position()
        defer {
            // Release only inputs held by this recording, including on cancellation.
            for event in held.values {
                event.type = .keyUp
                event.flags = []
                try? input.replay(event)
            }
            for event in buttons.values {
                switch event.type {
                case .leftMouseDown: event.type = .leftMouseUp
                case .rightMouseDown: event.type = .rightMouseUp
                default: event.type = .otherMouseUp
                }
                event.location = lastPoint
                event.flags = []
                try? input.replay(event)
            }
            for event in modifiers.values {
                event.flags = []
                try? input.replay(event)
            }
        }
        for (index, sample) in events.enumerated() {
            if index % 64 == 0 { await Task.yield() }
            try await Task.sleep(until: started.advanced(by: .seconds(sample.time)), clock: .continuous)
            try Task.checkCancellation()
            let event = try NativeEventValidation.decode(sample.data)
            if Recorder.mouseTypes.contains(event.type) {
                try check(event.location, area: area)
                lastPoint = event.location
            } else {
                try check(input.position(), area: area)
            }
            try input.replay(event)
            switch event.type {
            case .keyDown: held[event.getIntegerValueField(.keyboardEventKeycode)] = event
            case .keyUp: held.removeValue(forKey: event.getIntegerValueField(.keyboardEventKeycode))
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                buttons[event.getIntegerValueField(.mouseEventButtonNumber)] = event
            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                buttons.removeValue(forKey: event.getIntegerValueField(.mouseEventButtonNumber))
            case .flagsChanged:
                let code = event.getIntegerValueField(.keyboardEventKeycode)
                if let mask = NativeEventValidation.modifierMasks[code], event.flags.contains(mask), modifiers[code] == nil {
                    modifiers[code] = event
                } else {
                    // When both left and right modifiers are held, releasing one
                    // keeps the aggregate flag set. Track each physical key.
                    modifiers.removeValue(forKey: code)
                }
            default: break
            }
        }
        try await Task.sleep(until: started.advanced(by: .seconds(step.seconds)), clock: .continuous)
    }
}
