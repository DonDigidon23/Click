import Foundation

enum ScenarioIcon: String, CaseIterable, Codable, Identifiable {
    case list, mouse, click, keyboard, text, clock, repeatCycle, star, bolt, folder, work, record
    var id: Self { self }
    var title: String {
        switch self {
        case .list: return "Список"
        case .mouse: return "Мышь"
        case .click: return "Клик"
        case .keyboard: return "Клавиатура"
        case .text: return "Текст"
        case .clock: return "Время"
        case .repeatCycle: return "Повтор"
        case .star: return "Избранное"
        case .bolt: return "Быстрое действие"
        case .folder: return "Папка"
        case .work: return "Работа"
        case .record: return "Запись"
        }
    }
    var symbol: String {
        switch self {
        case .list: return "list.bullet"
        case .mouse: return "computermouse"
        case .click: return "cursorarrow.click"
        case .keyboard: return "keyboard"
        case .text: return "text.cursor"
        case .clock: return "clock"
        case .repeatCycle: return "repeat"
        case .star: return "star"
        case .bolt: return "bolt"
        case .folder: return "folder"
        case .work: return "briefcase"
        case .record: return "record.circle"
        }
    }
}

struct ScenarioTemplate: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: ScenarioIcon
    private let steps: [ActionStep]
    private let mode: LoopMode

    static let catalog: [Self] = {
        var longWait = ActionStep(kind: .wait)
        longWait.seconds = 19
        var shortWait = ActionStep(kind: .wait)
        shortWait.seconds = 1
        var double = ActionStep(kind: .click)
        double.clickStyle = .double
        var sampleText = ActionStep(kind: .text)
        sampleText.text = "Ваш текст"
        return [
            Self(id: "empty", title: "Пустой сценарий", detail: "Соберите последовательность с нуля.", icon: .list, steps: [], mode: .once),
            Self(id: "mouse-movement", title: "Движение мыши", detail: "Небольшой сдвиг с возвратом каждые 20 секунд.", icon: .mouse,
                 steps: [ActionStep(kind: .nudge), longWait], mode: .forever),
            Self(id: "auto-click", title: "Автоклик", detail: "Левый клик в позиции курсора раз в секунду.", icon: .click,
                 steps: [ActionStep(kind: .click), shortWait], mode: .forever),
            Self(id: "double-click", title: "Двойной клик", detail: "Один двойной клик в позиции курсора.", icon: .click,
                 steps: [double], mode: .once),
            Self(id: "text-entry", title: "Ввод текста", detail: "Замените пример своим текстом перед запуском.", icon: .text,
                 steps: [sampleText], mode: .once)
        ]
    }()

    func makeScenario(name: String, icon: ScenarioIcon) -> Scenario {
        let copies = steps.map { step in
            var copy = step
            copy.id = UUID()
            return copy
        }
        return Scenario(name: name, steps: copies, mode: mode, icon: icon)
    }
}
