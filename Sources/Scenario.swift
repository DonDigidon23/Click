import Foundation

enum ActionKind: String, CaseIterable, Codable, Identifiable {
    case nudge, move, click, key, text, wait, recording
    var id: Self { self }
    static var editableKinds: [Self] { allCases.filter { $0 != .recording } }
    var title: String {
        switch self {
        case .nudge: return "Пошевелить мышью"
        case .move: return "Переместить курсор"
        case .click: return "Клик мышью"
        case .key: return "Нажать клавиши"
        case .text: return "Ввести текст"
        case .wait: return "Пауза"
        case .recording: return "Запись действий"
        }
    }
    var symbol: String {
        switch self {
        case .nudge: return "arrow.left.and.right"
        case .move: return "location"
        case .click: return "cursorarrow.click"
        case .key: return "keyboard"
        case .text: return "text.cursor"
        case .wait: return "timer"
        case .recording: return "record.circle"
        }
    }
}

enum ClickStyle: String, CaseIterable, Codable {
    case left, right, double
    var title: String {
        switch self {
        case .left: return "Левый"
        case .right: return "Правый"
        case .double: return "Двойной"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        let legacy: [String: Self] = ["Левый": .left, "Правый": .right, "Двойной": .double]
        guard let result = Self(rawValue: value) ?? legacy[value] else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Неизвестная кнопка мыши.")
        }
        self = result
    }
}

struct ScreenPoint: Codable, Equatable {
    var x: Int
    var y: Int
    var label: String { "X \(x)   Y \(y)" }
}

struct WorkArea: Codable, Equatable {
    var first: ScreenPoint
    var second: ScreenPoint
    var minX: Int { min(first.x, second.x) }
    var minY: Int { min(first.y, second.y) }
    var maxX: Int { max(first.x, second.x) }
    var maxY: Int { max(first.y, second.y) }
    var isValid: Bool {
        let values = [first.x, first.y, second.x, second.y]
        return values.allSatisfy { (-1_000_000...1_000_000).contains($0) } && maxX > minX && maxY > minY
    }
    var label: String { "\(minX), \(minY) → \(maxX), \(maxY)" }
    func contains(x: Double, y: Double) -> Bool {
        isValid && x >= Double(minX) && x <= Double(maxX) && y >= Double(minY) && y <= Double(maxY)
    }
}

struct KeyStroke: Codable, Equatable {
    var code: UInt16
    var modifiers: UInt64
    var label: String
}

struct RandomRange: Codable, Equatable {
    var lower: Double
    var upper: Double
    func isValid(in bounds: ClosedRange<Double>) -> Bool {
        lower.isFinite && upper.isFinite && bounds.contains(lower) && bounds.contains(upper) && lower <= upper
    }
    var label: String { "\(lower.formatted(.number.precision(.fractionLength(0...2))))–\(upper.formatted(.number.precision(.fractionLength(0...2))))" }
    func sample() -> Double { Double.random(in: lower...upper) }
}

struct CapturedEvent: Codable, Equatable {
    var time: Double
    var data: Data
}

struct ActionStep: Identifiable, Codable, Equatable {
    var id = UUID()
    let kind: ActionKind
    var point: ScreenPoint?
    var clickStyle = ClickStyle.left
    var stroke: KeyStroke?
    var text = ""
    var seconds = 1.0
    // Optional fields preserve scenarios saved by version 1.0.
    var distance: Double?
    var randomSeconds: RandomRange?
    var randomRadius: Double?
    var randomDistance: RandomRange?
    var events: [CapturedEvent]?
    var portableKey: PortableKey?
    var portableEvents: [PortableInputEvent]?

    var nudgeDistance: Double { distance ?? 1 }

    var summary: String {
        let position = point?.label ?? "В позиции курсора"
        let spread = randomRadius.map { " · Разброс ±\($0.formatted(.number.precision(.fractionLength(0))))" } ?? ""
        switch kind {
        case .nudge:
            let amount = randomDistance?.label ?? nudgeDistance.formatted()
            let hold = randomSeconds?.label ?? seconds.formatted()
            return "Сдвиг \(amount) пт · Возврат через \(hold) с"
        case .move: return (point?.label ?? "Выберите точку") + spread
        case .click: return "\(clickStyle.title) · \(position)" + spread
        case .key: return portableKey?.label ?? stroke?.label ?? "Запишите сочетание"
        case .text: return text.replacingOccurrences(of: "\n", with: " ↵ ")
        case .wait: return "\(randomSeconds?.label ?? seconds.formatted(.number.precision(.fractionLength(0...2)))) с"
        case .recording: return "\(portableEvents?.count ?? events?.count ?? 0) событий · \(seconds.formatted(.number.precision(.fractionLength(1)))) с"
        }
    }

    var isValid: Bool {
        if let randomSeconds, !randomSeconds.isValid(in: 0.05...86400) { return false }
        if let randomDistance, !randomDistance.isValid(in: 1...500) { return false }
        if let randomRadius, !randomRadius.isFinite || !(0...500).contains(randomRadius) { return false }
        if let point, ![point.x, point.y].allSatisfy({ (-1_000_000...1_000_000).contains($0) }) { return false }
        switch kind {
        case .move: return point != nil
        case .key:
            if let portableKey { return portableKey.isValid }
            guard let stroke else { return false }
            return stroke.code <= 126 && stroke.modifiers & ~UInt64(0x001E0000) == 0 &&
                stroke.label.utf8.count <= 256
        case .text: return !text.isEmpty
        case .wait: return randomSeconds != nil || (seconds.isFinite && (0.05...86400).contains(seconds))
        case .nudge:
            return nudgeDistance.isFinite && (1...500).contains(nudgeDistance) &&
                (randomSeconds != nil || (seconds.isFinite && (0.05...86400).contains(seconds)))
        case .recording:
            if let portableEvents { return (try? PortableSequence.validate(portableEvents, duration: seconds)) != nil }
            guard let events, !events.isEmpty, events.count <= 100_000,
                  seconds.isFinite && (0...86400).contains(seconds) else { return false }
            var previous = 0.0
            for event in events {
                guard event.time.isFinite && event.time >= previous && event.time <= seconds,
                      !event.data.isEmpty && event.data.count <= 65536 else { return false }
                previous = event.time
            }
            return true
        default: return true
        }
    }
}

enum LoopMode: String, CaseIterable, Codable {
    case once, count, forever
    var title: String {
        switch self {
        case .once: return "Один раз"
        case .count: return "Несколько раз"
        case .forever: return "До остановки"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        let legacy: [String: Self] = ["Один раз": .once, "Несколько раз": .count, "До остановки": .forever]
        guard let result = Self(rawValue: value) ?? legacy[value] else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Неизвестный режим повторения.")
        }
        self = result
    }
}

struct Scenario: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var steps: [ActionStep] = []
    var mode = LoopMode.once
    var repetitions = 3
    var area: WorkArea?
    var icon: ScenarioIcon?
    var displayIcon: ScenarioIcon {
        if let icon { return icon }
        switch steps.first?.kind {
        case .nudge, .move: return .mouse
        case .click: return .click
        case .key: return .keyboard
        case .text: return .text
        case .wait: return .clock
        case .recording: return .record
        default: return .list
        }
    }
    var canRun: Bool {
        !steps.isEmpty && steps.allSatisfy(\.isValid) &&
            (area?.isValid ?? true) && (mode != .count || (1...9999).contains(repetitions))
    }
    var iterations: Int? {
        switch mode {
        case .once: return 1
        case .count: return repetitions
        case .forever: return nil
        }
    }
    static func starters() -> [Scenario] {
        var rest = ActionStep(kind: .wait)
        rest.seconds = 19
        return [
            Scenario(name: "Движение мыши", steps: [ActionStep(kind: .nudge), rest], mode: .forever),
            Scenario(name: "Автоклик", steps: [ActionStep(kind: .click), ActionStep(kind: .wait)], mode: .forever)
        ]
    }
}

struct Library: Codable, Equatable {
    var scenarios: [Scenario]
    var selected: UUID?

    init(_ scenarios: [Scenario]) {
        self.scenarios = scenarios
        selected = scenarios.first?.id
    }

    static func read(from url: URL) throws -> Library {
        do {
            var result = try JSONDecoder().decode(Self.self, from: PrivateJSONStore.read(from: url))
            if !result.scenarios.contains(where: { $0.id == result.selected }) {
                result.selected = result.scenarios.first?.id
            }
            try result.validate()
            return result
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Library(Scenario.starters())
        }
    }

    func validate() throws {
        guard scenarios.count <= 1000 else {
            throw ModelError.invalid("В библиотеке может быть не более 1000 сценариев.")
        }
        guard Set(scenarios.map(\.id)).count == scenarios.count else {
            throw ModelError.invalid("В библиотеке повторяются идентификаторы сценариев.")
        }
        if let selected, !scenarios.contains(where: { $0.id == selected }) {
            throw ModelError.invalid("Выбранный сценарий отсутствует в библиотеке.")
        }
        var stepIDs = Set<UUID>()
        var eventCount = 0
        for scenario in scenarios {
            guard !scenario.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  scenario.name.utf8.count <= 2048 else {
                throw ModelError.invalid("Название сценария пустое или слишком длинное.")
            }
            guard (1...9999).contains(scenario.repetitions), scenario.area?.isValid ?? true,
                  scenario.steps.count <= 10_000 else {
                throw ModelError.invalid("Некорректные настройки сценария «\(scenario.name)».")
            }
            for step in scenario.steps {
                guard stepIDs.insert(step.id).inserted, stepIDs.count <= 50_000 else {
                    throw ModelError.invalid("Шагов слишком много или их идентификаторы повторяются.")
                }
                guard step.text.utf8.count <= 1_048_576,
                      step.seconds.isFinite, (0...86400).contains(step.seconds),
                      step.nudgeDistance.isFinite, (1...500).contains(step.nudgeDistance),
                      step.randomSeconds.map({ $0.isValid(in: 0.05...86400) }) ?? true,
                      step.randomDistance.map({ $0.isValid(in: 1...500) }) ?? true,
                      step.randomRadius.map({ $0.isFinite && (0...500).contains($0) }) ?? true,
                      step.point.map({ [$0.x, $0.y].allSatisfy { (-1_000_000...1_000_000).contains($0) } }) ?? true else {
                    throw ModelError.invalid("Шаг сценария «\(scenario.name)» содержит некорректные значения.")
                }
                if let key = step.portableKey, !key.isValid {
                    throw ModelError.invalid("Шаг содержит некорректную переносимую клавишу.")
                }
                if let portableEvents = step.portableEvents {
                    try PortableSequence.validate(portableEvents, duration: step.seconds)
                    eventCount += portableEvents.count
                    guard eventCount <= 100_000 else { throw ModelError.invalid("В библиотеке слишком много событий.") }
                }
                if let stroke = step.stroke {
                    guard stroke.code <= 126, stroke.modifiers & ~UInt64(0x001E0000) == 0,
                          stroke.label.utf8.count <= 256 else {
                        throw ModelError.invalid("Шаг содержит неподдерживаемые клавиши.")
                    }
                }
                if let events = step.events {
                    eventCount += events.count
                    guard eventCount <= 100_000, events.count <= 100_000 else {
                        throw ModelError.invalid("В библиотеке слишком много записанных событий.")
                    }
                    var previous = 0.0
                    for event in events {
                        guard event.time.isFinite, event.time >= previous, event.time <= step.seconds,
                              !event.data.isEmpty, event.data.count <= 65536 else {
                            throw ModelError.invalid("Запись действий содержит некорректное событие.")
                        }
                        previous = event.time
                    }
                }
            }
        }
    }

    func write(to url: URL) throws {
        try validate()
        try PrivateJSONStore.write(try JSONEncoder().encode(self), to: url) {
            try JSONDecoder().decode(Self.self, from: $0).validate()
        }
    }
}
