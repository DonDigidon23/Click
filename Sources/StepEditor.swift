import SwiftUI

struct StepEditor: View {
    @ViewState var step: ActionStep
    var save: (ActionStep) -> Void
    @ViewState private var atPoint: Bool
    @ViewState private var duration: String
    @ViewState private var capture: Task<Void, Never>?
    @ViewState private var keyMonitor: Any?
    @ViewState private var feedback: String?
    @Environment(\.dismiss) private var dismiss

    init(step: ActionStep, save: @escaping (ActionStep) -> Void) {
        _step = State(initialValue: step)
        _atPoint = State(initialValue: step.kind == .move || step.point != nil)
        _duration = State(initialValue: step.seconds.formatted(.number.grouping(.never).precision(.fractionLength(0...2))))
        self.save = save
    }

    private var parsedSeconds: Double? {
        Double(duration.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private var draft: ActionStep {
        var edited = step
        if edited.kind == .click && !atPoint { edited.point = nil }
        if [.wait, .nudge].contains(edited.kind) { edited.seconds = parsedSeconds ?? 0 }
        return edited
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 10) {
                Image(systemName: step.kind.symbol).foregroundStyle(step.kind.tint)
                Text(step.kind.title).font(.title2.bold())
            }
            switch step.kind {
            case .move: pointEditor
            case .click:
                Picker("Клик", selection: $step.clickStyle) {
                    ForEach(ClickStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Где", selection: $atPoint) {
                    Text("В позиции курсора").tag(false)
                    Text("В заданной точке").tag(true)
                }.pickerStyle(.radioGroup)
                if atPoint { pointEditor }
            case .key:
                Button(keyMonitor == nil ? (step.stroke?.label ?? step.portableKey?.label ?? "Записать клавиши…") : "Идёт запись…") { toggleRecording() }
                    .controlSize(.large)
                Text(keyMonitor == nil ? "Можно записать одну клавишу или сочетание с модификаторами." : "Нажмите нужные клавиши. Чтобы отменить запись, нажмите кнопку ещё раз.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .text:
                TextEditor(text: $step.text).font(.body).frame(height: 104)
                    .padding(5).background(Color(nsColor: .textBackgroundColor))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.quaternary))
                    .accessibilityLabel("Текст для ввода")
                Text("Текст будет введён в активное поле.").font(.callout).foregroundStyle(.secondary)
            case .wait:
                HStack {
                    Text("Длительность")
                    TextField("1", text: $duration).textFieldStyle(.roundedBorder).frame(width: 88)
                    Text("с")
                }
                Text("От 0,05 секунды до 24 часов.").font(.callout).foregroundStyle(.secondary)
            case .nudge:
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Расстояние")
                        Slider(value: Binding(get: { safeSliderValue(step.nudgeDistance, in: 1...500) }, set: { step.distance = $0 }), in: 1...500, step: 1)
                        Text(step.nudgeDistance.formatted(.number.precision(.fractionLength(0)))).monospacedDigit().frame(width: 38)
                    }
                    HStack {
                        Text("До возврата")
                        TextField("1", text: $duration).textFieldStyle(.roundedBorder).frame(width: 88)
                        Text("с")
                    }
                }
            case .recording: Text(step.summary)
            }
            if [.wait, .nudge].contains(step.kind) {
                Toggle("Случайная длительность", isOn: Binding(
                    get: { step.randomSeconds != nil },
                    set: { step.randomSeconds = $0 ? RandomRange(lower: 0.5, upper: 2) : nil }))
                if step.randomSeconds != nil {
                    RangeControls(range: Binding(get: { step.randomSeconds ?? RandomRange(lower: 0.5, upper: 2) }, set: { step.randomSeconds = $0 }), limits: 0.05...60, unit: "с", tick: 0.05)
                }
            }
            if step.kind == .nudge {
                Toggle("Случайное расстояние", isOn: Binding(
                    get: { step.randomDistance != nil },
                    set: { step.randomDistance = $0 ? RandomRange(lower: 1, upper: 10) : nil }))
                if step.randomDistance != nil {
                    RangeControls(range: Binding(get: { step.randomDistance ?? RandomRange(lower: 1, upper: 10) }, set: { step.randomDistance = $0 }), limits: 1...500, unit: "точек", tick: 1)
                }
            }
            if [.move, .click].contains(step.kind) {
                Toggle("Случайная точка рядом с целью", isOn: Binding(
                    get: { step.randomRadius != nil },
                    set: { step.randomRadius = $0 ? 10 : nil }))
                if let radius = step.randomRadius {
                    HStack {
                        Text("Разброс ±")
                        Slider(value: Binding(get: { safeSliderValue(step.randomRadius ?? 10, in: 1...500) }, set: { step.randomRadius = $0 }), in: 1...500, step: 1)
                        Text(radius.formatted(.number.precision(.fractionLength(0)))).monospacedDigit().frame(width: 35)
                    }
                    Text("Новое значение при каждом выполнении шага, внутри рабочей области.")
                        .font(.caption).foregroundStyle(.secondary)
                }

            }
            if let feedback { Text(feedback).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Сохранить") { save(draft); dismiss() }.keyboardShortcut(.defaultAction)
                    .disabled(!draft.isValid || (atPoint && step.point == nil) || keyMonitor != nil || capture != nil)
            }
        }
        .padding(24).frame(width: 425)
        .onDisappear { capture?.cancel(); endRecording() }
    }

    private var pointEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Выбрать точку…") { capturePoint() }.disabled(capture != nil)
                if let point = step.point {
                    Text(point.label).font(.system(.callout, design: .monospaced))
                }
            }
            Text("Окно скроется на 3 секунды. Наведите курсор на нужное место и удерживайте его там.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func capturePoint() {
        NSApp.hide(nil)
        capture = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(3))
                let pos = try MacInput().position()
                step.point = ScreenPoint(x: Int(floor(pos.x)), y: Int(floor(pos.y)))
            } catch is CancellationError {
                return
            } catch { feedback = error.localizedDescription }
            capture = nil
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func endRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func toggleRecording() {
        if keyMonitor != nil { endRecording(); return }
        feedback = nil
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            if HotKeys.isControl(code: event.keyCode, flags: CGEventFlags(rawValue: UInt64(flags.rawValue))) {
                feedback = "Эта клавиша зарезервирована для управления Click."
                return nil
            }
            var label = ""
            for (mask, mark): (NSEvent.ModifierFlags, String) in [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")] where flags.contains(mask) {
                label += mark
            }
            let special: [UInt16: String] = [
                36: "Return", 48: "Tab", 49: "Пробел", 51: "Delete", 53: "Esc", 76: "Enter",
                96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
                109: "F10", 111: "F12", 115: "Home", 116: "Page Up", 117: "⌦", 118: "F4",
                119: "End", 120: "F2", 121: "Page Down", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑"
            ]
            let chars = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
            label += special[event.keyCode] ?? (chars.isEmpty ? "Клавиша \(event.keyCode)" : chars)
            step.stroke = KeyStroke(code: event.keyCode, modifiers: UInt64(flags.rawValue), label: label)
            feedback = nil
            endRecording()
            return nil
        }
    }
}

private struct RangeControls: View {
    @Binding var range: RandomRange
    var limits: ClosedRange<Double>
    var unit: String
    var tick: Double

    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Text("От").frame(width: 25, alignment: .leading)
                Slider(value: Binding(get: { safeSliderValue(range.lower, in: limits) }, set: {
                    range.lower = $0
                    range.upper = max($0, range.upper)
                }), in: limits, step: tick)
                TextField("", value: $range.lower, format: .number).textFieldStyle(.roundedBorder)
                    .frame(width: 64).accessibilityLabel("Нижняя граница")
                Text(unit).frame(width: 36, alignment: .leading)
            }
            HStack {
                Text("До").frame(width: 25, alignment: .leading)
                Slider(value: Binding(get: { safeSliderValue(range.upper, in: limits) }, set: {
                    range.upper = $0
                    range.lower = min($0, range.lower)
                }), in: limits, step: tick)
                TextField("", value: $range.upper, format: .number).textFieldStyle(.roundedBorder)
                    .frame(width: 64).accessibilityLabel("Верхняя граница")
                Text(unit).frame(width: 36, alignment: .leading)
            }
        }
    }
}

private func safeSliderValue(_ value: Double, in limits: ClosedRange<Double>) -> Double {
    guard value.isFinite else { return limits.lowerBound }
    return max(limits.lowerBound, min(value, limits.upperBound))
}
