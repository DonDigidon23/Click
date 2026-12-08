import SwiftUI

struct SettingsView: View {
    @ObservedObject var studio: Studio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Настройки").font(.title2.bold())
                Spacer()
                Button("Готово") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(24)
            Divider()
            Form {
                Section("Запуск") {
                    delayControl("До воспроизведения", value: preference(\.launchDelay))
                    delayControl("До записи", value: preference(\.recordingDelay))
                }
                Section("Горячие клавиши") {
                    keyPicker("Запись", value: preference(\.recordFunctionKey))
                    keyPicker("Запуск", value: preference(\.playFunctionKey))
                    keyPicker("Остановка", value: preference(\.stopFunctionKey))
                    Text("На клавиатуре Mac может понадобиться Fn. Дополнительная остановка — \(HotKeys.fallbackLabel).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let warning = studio.hotKeyWarning {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Section("Внешний вид") {
                    Picker("Оформление", selection: preference(\.appearance)) {
                        ForEach(AppAppearance.allCases, id: \.self) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                }
                Section("Сценарии") {
                    HStack {
                        Button("Импортировать…") {
                            dismiss()
                            studio.chooseImport()
                        }
                        Button("Экспортировать…") { studio.exportLibrary() }
                    }
                    Text("Экспорт включает сценарии, записи и общие настройки. При добавлении и замене применяются настройки из файла.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    HStack {
                        Button("Начальная настройка…") { studio.showOnboarding() }
                        Button("О Click") { studio.presentation = .about }
                    }
                }
            }.formStyle(.grouped)
        }
        .frame(width: 580, height: 600)
    }

    private func preference<Value>(_ key: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(get: { studio.preferences[keyPath: key] }, set: { value in studio.updatePreferences { $0[keyPath: key] = value } })
    }

    private func delayControl(_ title: String, value: Binding<Double>) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(width: 145, alignment: .leading)
            Slider(value: value, in: 0...30, step: 0.5).accessibilityLabel(title)
            TextField("", value: value, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder).frame(width: 55).accessibilityLabel(title)
            Text("с").foregroundStyle(.secondary)
        }
    }

    private func keyPicker(_ title: String, value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            ForEach(1...12, id: \.self) { Text("F\($0)").tag($0) }
        }
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—" }
    private var developerName: String { Bundle.main.object(forInfoDictionaryKey: "ClickDeveloperName") as? String ?? "@trust_mor" }
    private var developerURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "ClickDeveloperURL") as? String).flatMap(URL.init(string:))
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
            Text("Click").font(.system(size: 28, weight: .bold, design: .rounded))
            Text("Версия \(version)").foregroundStyle(.secondary)
            Text("Сценарии мыши и клавиатуры для macOS.").multilineTextAlignment(.center)
            Text("Сценарии и записи сохраняются на этом Mac.").font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                Text("Разработчик").foregroundStyle(.secondary)
                if let developerURL { Link(developerName, destination: developerURL) }
                else { Text(developerName) }
            }.font(.callout)
            Button("Закрыть") { dismiss() }.keyboardShortcut(.cancelAction).padding(.top, 8)
        }.padding(32).frame(width: 380)
    }
}

struct ImportPreviewView: View {
    var preview: TransferPreview
    var add: () -> Void
    var replace: () -> Void
    var cancel: () -> Void
    @ViewState private var replacing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("Импорт сценариев").font(.title2.bold())
            Text("Сценариев в файле — \(preview.scenarioCount).")
            if preview.containsRecordings {
                Label("В файле есть записи мыши и клавиатуры.", systemImage: "record.circle")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, warning in
                Label(warning, systemImage: "exclamationmark.triangle").font(.callout)
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Text("Добавление сохранит текущие сценарии. Замена обновит библиотеку содержимым файла. В обоих случаях применяются общие настройки из файла.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Заменить библиотеку…", role: .destructive) { replacing = true }
                Spacer()
                Button("Отмена", action: cancel).keyboardShortcut(.cancelAction)
                Button("Добавить", action: add).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 540)
        .alert("Заменить текущую библиотеку?", isPresented: $replacing) {
            Button("Отмена", role: .cancel) {}
            Button("Заменить", role: .destructive, action: replace)
        } message: { Text("Текущие сценарии будут заменены сценариями из выбранного файла.") }
    }
}
