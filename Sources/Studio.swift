import AppKit
import SwiftUI
import ApplicationServices
import UniformTypeIdentifiers

enum StudioPresentation: String, Identifiable {
    case settings, onboarding, about
    var id: String { rawValue }
}

@MainActor
final class Studio: NSObject, ObservableObject {
    @Published private(set) var library: Library
    @Published private(set) var preferences: AppPreferences
    @Published private(set) var running = false
    @Published private(set) var recording = false
    @Published private(set) var hotKeysReady = false
    @Published private(set) var hotKeyWarning: String?
    @Published private(set) var status = "Готово к запуску"
    @Published var needsRecordingAccess = false
    @Published var needsAccess = false
    @Published var notice: String?
    @Published var presentation: StudioPresentation?
    @Published var importPreview: TransferPreview?
    var editing = false { didSet { updateShortcutSuspension() } }
    var busy: Bool { running || recording }

    private let url: URL
    private let preferencesURL: URL
    private let defaults: UserDefaults
    private let shortcut = HotKeys()
    private let recorder = Recorder()
    private var nativePanelActive = false { didSet { updateShortcutSuspension() } }
    private var recordingName = ""
    private var recordingSequence = 1
    private var operation = UUID()
    private var task: Task<Void, Never>?
    private var statusItem: NSStatusItem?
    private var statusLine: NSMenuItem?
    private var saveEnabled = true

    init(url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Click/Scenarios.json"), defaults: UserDefaults = .standard) {
        self.url = url
        preferencesURL = url.deletingLastPathComponent().appendingPathComponent("Preferences.json")
        self.defaults = defaults
        var messages = [String]()
        do { library = try Library.read(from: url) }
        catch {
            library = Library(Scenario.starters())
            // Recovery stays in memory until a validated explicit save can preserve the original.
            saveEnabled = false
            messages.append("Не удалось прочитать сценарии. Исходный файл сохранён. \(error.localizedDescription)")
        }
        do { preferences = try AppPreferences.read(from: preferencesURL) }
        catch {
            preferences = AppPreferences()
            messages.append("Настройки не удалось прочитать. Используются начальные значения. \(error.localizedDescription)")
        }
        super.init()
        notice = messages.isEmpty ? nil : messages.joined(separator: "\n")
    }

    var current: Scenario? { library.scenarios.first { $0.id == library.selected } }
    static var controlAllowed: Bool { AXIsProcessTrusted() || CGPreflightPostEventAccess() }
    static var recordingAllowed: Bool { CGPreflightListenEventAccess() || AXIsProcessTrusted() }

    private func updateShortcutSuspension() {
        shortcut.suspended = editing || nativePanelActive
    }

    @discardableResult
    private func change(_ edit: (inout Library) -> Void) -> Bool {
        guard !busy else { return false }
        var next = library
        edit(&next)
        guard next != library else { return true }
        do {
            try next.validate()
            if saveEnabled { try next.write(to: url) }
            library = next
            status = saveEnabled ? "Готово к запуску" : "Изменения действуют до выхода"
            return true
        } catch {
            notice = "Не удалось сохранить сценарии. \(error.localizedDescription)"
            return false
        }
    }

    func pick(_ id: UUID) { change { $0.selected = id } }

    func add(_ name: String) {
        createScenario(name: name, icon: .list, template: ScenarioTemplate.catalog[0])
    }

    func createScenario(name: String, icon: ScenarioIcon, template: ScenarioTemplate) {
        let scenario = template.makeScenario(name: name.trimmingCharacters(in: .whitespacesAndNewlines), icon: icon)
        change {
            $0.scenarios.append(scenario)
            $0.selected = scenario.id
        }
    }

    func deleteCurrent() {
        change { state in
            guard let index = state.scenarios.firstIndex(where: { $0.id == state.selected }) else { return }
            state.scenarios.remove(at: index)
            state.selected = state.scenarios.isEmpty ? nil : state.scenarios[min(index, state.scenarios.count - 1)].id
        }
    }

    func update(_ edit: (inout Scenario) -> Void) {
        change { state in
            guard let index = state.scenarios.firstIndex(where: { $0.id == state.selected }) else { return }
            edit(&state.scenarios[index])
        }
    }

    func saveStep(_ step: ActionStep) {
        var saved = step
        if let stroke = step.stroke, step.kind == .key {
            saved.portableKey = PortableMacAdapter.portableKey(from: stroke)
        }
        update {
            if let index = $0.steps.firstIndex(where: { $0.id == saved.id }) { $0.steps[index] = saved }
            else { $0.steps.append(saved) }
        }
    }

    func updatePreferences(_ edit: (inout AppPreferences) -> Void) {
        guard !busy else { return }
        var candidate = preferences
        edit(&candidate)
        guard candidate != preferences else { return }
        do {
            let valid = try candidate.validated()
            let warnings = try configureHotKeys(using: valid)
            do { try valid.write(to: preferencesURL) }
            catch {
                _ = try? configureHotKeys(using: preferences)
                throw error
            }
            preferences = valid
            hotKeysReady = true
            hotKeyWarning = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
        } catch { notice = error.localizedDescription }
    }

    private func configureHotKeys(using preferences: AppPreferences) throws -> [String] {
        try shortcut.install(recordFunctionKey: preferences.recordFunctionKey,
                             playFunctionKey: preferences.playFunctionKey,
                             stopFunctionKey: preferences.stopFunctionKey) { [weak self] command in
            guard let self else { return }
            switch command {
            case 1: if self.recording { self.stop() } else { self.beginRecording() }
            case 2: self.start()
            default: self.stop()
            }
        }
    }

    func installHotKeys() {
        do {
            let warnings = try configureHotKeys(using: preferences)
            hotKeysReady = true
            hotKeyWarning = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
        } catch {
            hotKeysReady = false
            hotKeyWarning = error.localizedDescription
        }
    }

    func showInitialOnboarding() {
        if !defaults.bool(forKey: "Click.OnboardingComplete") { showOnboarding() }
    }

    func showOnboarding() { presentation = .onboarding }
    func completeOnboarding() {
        defaults.set(true, forKey: "Click.OnboardingComplete")
        presentation = nil
    }

    private func countdown(seconds: Double, recording: Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        var remaining = seconds
        while remaining > 0 {
            try Task.checkCancellation()
            showStatus("\(recording ? "Запись" : "Старт") через \(Int(ceil(remaining))) с")
            try await Task.sleep(for: .seconds(min(remaining, 1)))
            let duration = ContinuousClock.now.duration(to: deadline).components
            remaining = max(0, Double(duration.seconds) + Double(duration.attoseconds) / 1e18)
        }
    }

    func start() {
        guard task == nil, !busy, hotKeysReady, !editing, !nativePanelActive,
              let scenario = current, scenario.canRun else { return }
        guard Self.controlAllowed else { needsAccess = true; return }
        running = true
        showStatusItem()
        NSApp.hide(nil)
        let token = UUID()
        operation = token
        let delay = preferences.launchDelay
        task = Task { [self] in
            do {
                try await countdown(seconds: delay, recording: false)
                try await Playback(input: MacInput()).run(scenario) { cycle, index in
                    showStatus("Цикл \(cycle) · Шаг \(index + 1) из \(scenario.steps.count)")
                }
                try Task.checkCancellation()
                guard operation == token else { return }
                finish("Сценарий завершён")
            } catch is CancellationError {
                guard operation == token else { return }
                finish("Остановлено")
            } catch {
                guard operation == token else { return }
                finish("Ошибка выполнения")
                notice = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func beginRecording() {
        guard !busy, hotKeysReady, !editing, !nativePanelActive else { return }
        guard Self.recordingAllowed else { needsRecordingAccess = true; return }
        guard saveEnabled else {
            notice = "Перед записью восстановите библиотеку через импорт или сохраните её экспортом."
            return
        }
        let currentBytes = (try? JSONEncoder().encode(library).count) ?? PrivateJSONStore.maximumFileBytes
        let capacity = PrivateJSONStore.maximumFileBytes - currentBytes - 65_536
        guard capacity > 4096 else {
            notice = "В библиотеке мало места для записи. Экспортируйте и удалите ненужные записи."
            return
        }
        while library.scenarios.contains(where: { $0.name == "Запись \(recordingSequence)" }) { recordingSequence += 1 }
        recordingName = "Запись \(recordingSequence)"
        recording = true
        showStatusItem()
        NSApp.hide(nil)
        let token = UUID()
        operation = token
        let delay = preferences.recordingDelay
        task = Task { [self] in
            do {
                try await countdown(seconds: delay, recording: true)
                recorder.onCount = { [weak self] count in self?.showStatus("Идёт запись · \(count) событий") }
                try recorder.start(maximumSerializedBytes: capacity) { [weak self] message in
                    guard let self, self.recording, self.operation == token else { return }
                    self.stop()
                    self.notice = message
                }
                showStatus("Идёт запись · F\(preferences.stopFunctionKey) — сохранить")
            } catch is CancellationError {
                guard operation == token else { return }
                finish("Запись отменена")
            } catch {
                guard operation == token else { return }
                finish("Запись недоступна")
                notice = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func stop() {
        if recording {
            task?.cancel()
            let recorded = recorder.stop()
            let previousArea = current?.area
            finish(recorded == nil ? "Запись пуста" : "Запись сохранена")
            if let recorded {
                let scenario = Scenario(name: recordingName, steps: [recorded], area: previousArea, icon: .record)
                recordingSequence += 1
                let saved = change {
                    $0.scenarios.append(scenario)
                    $0.selected = scenario.id
                }
                if saved {
                    showStatus("Запись сохранена")
                } else {
                    let recovery = url.deletingLastPathComponent().appendingPathComponent("Recording-recovery-\(UUID().uuidString).json")
                    do {
                        let data = try LibraryTransfer(library: Library([scenario]), preferences: preferences).encoded()
                        try writeExport(data, to: recovery)
                        notice = "Запись сохранена отдельно для восстановления: \(recovery.path)"
                    } catch {
                        // Retain the recording in memory so it can still be exported.
                        library.scenarios.append(scenario)
                        library.selected = scenario.id
                        notice = "Запись доступна в окне приложения. Экспортируйте её перед выходом. \(error.localizedDescription)"
                    }
                }
            }
            NSApp.activate(ignoringOtherApps: true)
        } else { task?.cancel() }
    }

    func stopAndWait() async {
        let pending = task
        stop()
        await pending?.value
    }

    func requestRecordingAccess() {
        needsRecordingAccess = false
        _ = CGRequestListenEventAccess()
        openSettings("Privacy_ListenEvent")
    }

    func requestAccess() {
        needsAccess = false
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        openSettings("Privacy_Accessibility")
    }

    private func openSettings(_ pane: String) {
        if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(settings)
        }
    }

    func exportLibrary() {
        guard !busy else { return }
        do {
            let export = try PortableMacAdapter.normalizedForExport(library)
            let data = try LibraryTransfer(library: export, preferences: preferences).encoded()
            let panel = NSSavePanel()
            panel.title = "Экспорт сценариев и настроек"
            panel.message = "Файл включает записи клавиатуры и введённый текст, если они есть в сценариях."
            panel.nameFieldStringValue = "Click-settings.json"
            panel.allowedContentTypes = [.json]
            nativePanelActive = true
            panel.begin { [weak self] response in
                guard let self else { return }
                defer { self.nativePanelActive = false }
                guard response == .OK, let target = panel.url else { return }
                do {
                    try self.writeExport(data, to: target)
                    self.status = "Экспорт сохранён"
                } catch { self.notice = "Экспорт не сохранён. \(error.localizedDescription)" }
            }
        } catch { notice = error.localizedDescription }
    }

    private func writeExport(_ data: Data, to target: URL) throws {
        let temporary = target.deletingLastPathComponent().appendingPathComponent(".click-export-\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let file = try FileHandle(forWritingTo: temporary)
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
            try file.close()
        } catch { try? file.close(); throw error }
        guard rename(temporary.path, target.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    func chooseImport() {
        guard !busy else { return }
        presentation = nil
        let panel = NSOpenPanel()
        panel.title = "Импорт сценариев и настроек"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        nativePanelActive = true
        panel.begin { [weak self] response in
            guard let self else { return }
            defer { self.nativePanelActive = false }
            guard response == .OK, let source = panel.url else { return }
            do {
                let data = try PrivateJSONStore.read(from: source)
                self.importPreview = TransferPreview(document: try LibraryTransfer.decode(data))
            } catch { self.notice = "Импорт не открыт. \(error.localizedDescription)" }
        }
    }

    func dismissImport() { importPreview = nil }

    func applyImport(replace: Bool) {
        guard !busy, let preview = importPreview else { return }
        let document = preview.document
        var next = replace ? document.library : library
        if !replace {
            let copies = document.library.scenarios.map { scenario in
                var copy = scenario
                copy.id = UUID()
                copy.steps = copy.steps.map { step in var result = step; result.id = UUID(); return result }
                return copy
            }
            next.scenarios.append(contentsOf: copies)
            if let first = copies.first { next.selected = first.id }
        }
        do {
            try next.validate()
            let importedPreferences = try document.preferences.validated()
            let oldPreferences = preferences
            let warnings = try configureHotKeys(using: importedPreferences)
            do {
                // Commit the library last. A failed library write rolls back preferences.
                try importedPreferences.write(to: preferencesURL)
                do { try next.write(to: url) }
                catch {
                    try? oldPreferences.write(to: preferencesURL)
                    throw error
                }
            } catch {
                _ = try? configureHotKeys(using: oldPreferences)
                throw error
            }
            preferences = importedPreferences
            library = next
            saveEnabled = true
            hotKeysReady = true
            hotKeyWarning = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
            importPreview = nil
            status = "Импорт завершён"
        } catch { notice = "Импорт не применён. \(error.localizedDescription)" }
    }

    private func showStatus(_ value: String) {
        status = value
        statusLine?.title = value
        statusItem?.button?.toolTip = "Click · \(value)"
    }

    private func showStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: recording ? "record.circle.fill" : "cursorarrow.rays", accessibilityDescription: recording ? "Идёт запись Click" : "Click")
        if recording { item.button?.contentTintColor = .systemRed }
        let menu = NSMenu()
        let title = menu.addItem(withTitle: recording ? recordingName : (current?.name ?? "Click"), action: nil, keyEquivalent: "")
        title.isEnabled = false
        statusLine = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        let stopItem = menu.addItem(withTitle: "Остановить   F\(preferences.stopFunctionKey)", action: #selector(clickStop), keyEquivalent: "")
        stopItem.target = self
        item.menu = menu
        statusItem = item
    }

    @objc private func clickStop() { stop() }

    private func finish(_ result: String) {
        operation = UUID()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        statusLine = nil
        task = nil
        running = false
        recording = false
        status = result
        NSApp.unhideWithoutActivation()
    }
}
