import SwiftUI

// Use the property wrapper also available in the standalone Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>

let accent = Color(red: 0.035, green: 0.49, blue: 0.45)

extension ActionKind {
    var tint: Color {
        switch self {
        case .move, .nudge, .click: return accent
        case .text, .key, .recording: return Color(red: 0.47, green: 0.36, blue: 0.71)
        case .wait: return Color(red: 0.69, green: 0.44, blue: 0.15)
        }
    }
}

private enum EditorSheet: Identifiable {
    case create, details, area, step(ActionStep)
    var id: String {
        switch self {
        case .create: return "create"
        case .details: return "details"
        case .area: return "area"
        case .step(let step): return step.id.uuidString
        }
    }
}

struct WorkspaceView: View {
    @ObservedObject var studio: Studio
    @ViewState private var sheet: EditorSheet?
    @ViewState private var deleting = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                if let scenario = studio.current {
                    header(scenario)
                    sequence(scenario)
                    areaControl(scenario)
                    options(scenario)
                    Divider()
                    transport(scenario)
                } else {
                    Spacer()
                    Image(systemName: "square.stack.3d.up").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Создайте первый сценарий").font(.title3).padding(.top, 8)
                    Button("Новый сценарий") { sheet = .create }.padding(.top, 4)
                    Button { studio.beginRecording() } label: {
                        Label("Записать действия · F\(studio.preferences.recordFunctionKey)", systemImage: "record.circle")
                    }
                        .disabled(studio.busy || !studio.hotKeysReady)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .tint(accent)
        .frame(minWidth: 800, minHeight: 560)
        .sheet(item: $sheet) { route in
            switch route {
            case .create:
                ScenarioCreator(create: studio.createScenario)
            case .details:
                if let scenario = studio.current {
                    ScenarioDetailsEditor(scenario: scenario) { name, icon in
                        studio.update {
                            $0.name = name
                            $0.icon = icon
                        }
                    }
                }
            case .area:
                AreaEditor(area: studio.current?.area) { value in studio.update { $0.area = value } }
            case .step(let draft):
                StepEditor(step: draft, save: studio.saveStep)
            }
        }
        .sheet(item: $studio.presentation) { route in
            switch route {
            case .settings: SettingsView(studio: studio)
            case .onboarding: OnboardingView(studio: studio)
            case .about: AboutView()
            }
        }
        .sheet(item: $studio.importPreview) { preview in
            ImportPreviewView(preview: preview,
                              add: { studio.applyImport(replace: false) },
                              replace: { studio.applyImport(replace: true) },
                              cancel: studio.dismissImport)
        }
        .onChange(of: hasModal) { value in studio.editing = value }
        .onAppear { studio.editing = hasModal }
        .preferredColorScheme(preferredScheme)
        .alert("Разрешите запись действий", isPresented: $studio.needsRecordingAccess) {
            Button("Открыть настройки") { studio.requestRecordingAccess() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Включите Click в разделе «Конфиденциальность и безопасность» → «Мониторинг ввода», затем снова нажмите F\(studio.preferences.recordFunctionKey). Запись сохраняется на этом Mac.")
        }
        .alert("Удалить сценарий «\(studio.current?.name ?? "")»?", isPresented: $deleting) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) { studio.deleteCurrent() }
        }
        .alert("Разрешите управление мышью и клавиатурой", isPresented: $studio.needsAccess) {
            Button("Открыть настройки") { studio.requestAccess() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Включите Click в разделе «Конфиденциальность и безопасность» → «Универсальный доступ», затем запустите сценарий ещё раз.")
        }
        .alert("Click", isPresented: Binding(get: { studio.notice != nil }, set: { if !$0 { studio.notice = nil } })) {
            Button("Закрыть") { studio.notice = nil }
        } message: { Text(studio.notice ?? "") }
    }

    private var hasModal: Bool {
        sheet != nil || studio.presentation != nil || studio.importPreview != nil || deleting ||
            studio.needsAccess || studio.needsRecordingAccess || studio.notice != nil
    }

    private var preferredScheme: ColorScheme? {
        switch studio.preferences.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 37, height: 37)
                Text("Click").font(.system(size: 23, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 13).padding(.top, 39)
            HStack {
                Text("Сценарии").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button { sheet = .create } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless).accessibilityLabel("Новый сценарий").help("Новый сценарий")
            }
            .padding(.horizontal, 19).padding(.top, 28).padding(.bottom, 9)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(studio.library.scenarios) { scenario in
                        let selected = studio.library.selected == scenario.id
                        Button { studio.pick(scenario.id) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: scenario.displayIcon.symbol)
                                    .frame(width: 17)
                                Text(scenario.name).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? (scheme == .dark ? Color.mint : accent) : Color.primary)
                            .padding(.horizontal, 10).frame(height: 34)
                            .background(selected ? accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(scenario.name)
                    }
                }.padding(.horizontal, 9)
            }
            Spacer(minLength: 0)
            Divider().padding(.horizontal, 12)
            HStack {
                Button { studio.presentation = .settings } label: { Label("Настройки", systemImage: "gearshape") }
                    .buttonStyle(.borderless)
                Spacer()
                Menu {
                    Button("Импортировать сценарии…", action: studio.chooseImport)
                    Button("Экспортировать сценарии…", action: studio.exportLibrary)
                    Divider()
                    Button("О Click") { studio.presentation = .about }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Файлы и сведения о Click")
            }.padding(16)
        }
        .frame(width: 190)
        .frame(maxHeight: .infinity)
        .background(scheme == .dark ? Color(white: 0.145) : Color(red: 0.935, green: 0.948, blue: 0.943))
        .disabled(studio.busy)
    }

    private func header(_ scenario: Scenario) -> some View {
        HStack(alignment: .center) {
            Image(systemName: scenario.displayIcon.symbol).font(.system(size: 22)).foregroundStyle(accent)
            Text(scenario.name).font(.system(size: 26, weight: .semibold)).lineLimit(1).help(scenario.name)
            Spacer()
            Menu {
                Button("Название и значок…") { sheet = .details }
                Divider()
                Button("Удалить сценарий…", role: .destructive) { deleting = true }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Меню сценария").disabled(studio.busy)
        }
        .padding(.horizontal, 26).padding(.top, 43).padding(.bottom, 22)
    }

    private func sequence(_ scenario: Scenario) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Последовательность").font(.headline)
                Spacer()
                Menu {
                    ForEach(ActionKind.editableKinds) { kind in
                        Button {
                            let step = ActionStep(kind: kind)
                            sheet = .step(step)
                        } label: { Label(kind.title, systemImage: kind.symbol) }
                    }
                } label: { Label("Добавить шаг", systemImage: "plus") }
                .fixedSize().disabled(studio.busy)
            }
            if scenario.steps.isEmpty {
                Text("Добавьте первый шаг")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(25)
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.quaternary))
                Spacer()
            } else {
                List {
                    ForEach(Array(scenario.steps.enumerated()), id: \.element.id) { index, step in
                        row(step, index: index, count: scenario.steps.count)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 3, leading: 1, bottom: 3, trailing: 1))
                    }
                    .onMove { source, destination in
                        studio.update { $0.steps.move(fromOffsets: source, toOffset: destination) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .disabled(studio.busy)
            }
        }.padding(.horizontal, 26)
    }

    private func row(_ step: ActionStep, index: Int, count: Int) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11)).foregroundStyle(.tertiary)
                .help("Перетащите шаг, чтобы изменить порядок")
                .accessibilityLabel("Перетащить шаг")
            Text(String(format: "%02d", index + 1))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).frame(minWidth: 18)
            Image(systemName: step.kind.symbol).font(.system(size: 15, weight: .medium))
                .foregroundStyle(step.kind.tint).frame(width: 32, height: 32)
                .background(step.kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(step.kind.title).font(.system(size: 13, weight: .semibold))
                Text(step.summary).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 2)
            Menu {
                if step.kind != .recording {
                    Button("Изменить…") { sheet = .step(step) }
                    Divider()
                }
                Button("Переместить выше") { studio.update { $0.steps.swapAt(index, index - 1) } }.disabled(index == 0)
                Button("Переместить ниже") { studio.update { $0.steps.swapAt(index, index + 1) } }.disabled(index + 1 == count)
                Divider()
                Button("Удалить шаг", role: .destructive) { studio.update { $0.steps.removeAll { $0.id == step.id } } }
            } label: { Image(systemName: "ellipsis").padding(5) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Действия с шагом \(index + 1)")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.09)))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if step.kind != .recording { sheet = .step(step) } }
        .disabled(studio.busy)
    }

    private func areaControl(_ scenario: Scenario) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.dashed").foregroundStyle(accent)
            Text(scenario.area == nil ? "Рабочая область" : scenario.area!.label)
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Button(scenario.area == nil ? "Задать…" : "Изменить…") { sheet = .area }
        }.padding(.horizontal, 27).padding(.top, 12).disabled(studio.busy)
    }

    private func options(_ scenario: Scenario) -> some View {
        HStack(spacing: 10) {
            Text("Повтор").font(.headline)
            Picker("Повтор", selection: Binding(get: { scenario.mode }, set: { mode in studio.update { $0.mode = mode } })) {
                ForEach(LoopMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().fixedSize()
            if scenario.mode == .count {
                TextField("1…9999", text: Binding(get: { scenario.repetitions == 0 ? "" : String(scenario.repetitions) }, set: { value in
                    if value.isEmpty || (value.allSatisfy(\.isNumber) && value.count <= 4 && Int(value) != nil) {
                        studio.update { $0.repetitions = Int(value) ?? 0 }
                    }
                })).frame(width: 53).multilineTextAlignment(.center).accessibilityLabel("Число повторов")
                Stepper("Число повторов", value: Binding(get: { scenario.repetitions }, set: { value in studio.update { $0.repetitions = value } }), in: 1...9999).labelsHidden()
            }
            Spacer()
        }.padding(.horizontal, 27).padding(.vertical, 15).disabled(studio.busy)
    }

    private func transport(_ scenario: Scenario) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(studio.status).font(.system(size: 12, weight: .semibold))
                Text("F\(studio.preferences.recordFunctionKey) — запись · F\(studio.preferences.playFunctionKey) — запуск · F\(studio.preferences.stopFunctionKey) — стоп").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !studio.busy {
                Button { studio.beginRecording() } label: { Image(systemName: "record.circle").font(.title3) }
                    .buttonStyle(.bordered).controlSize(.large).help("Записать действия · F\(studio.preferences.recordFunctionKey)")
                    .accessibilityLabel("Записать действия").disabled(!studio.hotKeysReady)
            }
            Button { if studio.busy { studio.stop() } else { studio.start() } } label: {
                Label(studio.busy ? "Остановить" : "Запустить", systemImage: studio.busy ? "stop.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 7)
            }
            .buttonStyle(.borderedProminent).tint(studio.busy ? .red : accent).controlSize(.large)
            .disabled(!studio.busy && (!scenario.canRun || !studio.hotKeysReady))
            .help("Окно скроется перед выполнением. Задержка \(studio.preferences.launchDelay.formatted()) с.")
        }
        .padding(.horizontal, 26).padding(.vertical, 15)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }
}

