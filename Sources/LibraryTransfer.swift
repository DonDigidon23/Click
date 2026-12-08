import Foundation

struct LibraryTransfer: Codable, Equatable {
    static let currentSchemaVersion = 2
    static let formatIdentifier = "click-library"
    let format: String
    let schemaVersion: Int
    let sourcePlatform: String
    var library: Library
    var preferences: AppPreferences

    init(library: Library, preferences: AppPreferences) {
        format = Self.formatIdentifier
        schemaVersion = Self.currentSchemaVersion
        sourcePlatform = "macos"
        self.library = library
        self.preferences = preferences
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= PrivateJSONStore.maximumFileBytes else {
            throw ModelError.invalid("Файл импорта слишком большой. Максимальный размер — 32 МБ.")
        }
        let document = try JSONDecoder().decode(Self.self, from: data)
        try document.validate()
        return document
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= PrivateJSONStore.maximumFileBytes else {
            throw ModelError.invalid("Экспорт превышает максимальный размер 32 МБ.")
        }
        return data
    }

    func validate() throws {
        guard format == Self.formatIdentifier else {
            throw ModelError.invalid("Это не файл библиотеки Click.")
        }
        guard (1...Self.currentSchemaVersion).contains(schemaVersion) else {
            throw ModelError.invalid("Версия файла не поддерживается этим Click. Обновите приложение.")
        }
        guard ["macos", "windows"].contains(sourcePlatform) else {
            throw ModelError.invalid("В файле указана неподдерживаемая платформа.")
        }
        try library.validate()
        _ = try preferences.validated()
        // Hardware keycodes and opaque event data require a native platform adapter.
        if sourcePlatform != "macos", library.scenarios.contains(where: {
            $0.steps.contains(where: { $0.stroke != nil || !($0.events?.isEmpty ?? true) })
        }) {
            throw ModelError.invalid("Файл содержит события ввода другой платформы. Для них требуется совместимый формат записи.")
        }
    }

    var compatibilityNotes: [String] {
        let steps = library.scenarios.flatMap(\.steps)
        var notes = [String]()
        if steps.contains(where: { $0.kind == .recording && $0.portableEvents == nil }) {
            notes.append("Некоторые записи содержат события, специфичные для macOS, и воспроизводятся только на Mac.")
        }
        if steps.contains(where: { $0.kind == .recording }) {
            notes.append("Записи клавиатуры могут содержать введённую личную информацию.")
        }
        if steps.contains(where: { $0.stroke != nil && $0.portableKey == nil }) {
            notes.append("Некоторые клавиши macOS потребуется заново назначить в Windows.")
        }
        if library.scenarios.contains(where: { $0.area != nil || $0.steps.contains(where: { $0.point != nil }) }) {
            notes.append("Координаты зависят от расположения экранов. Проверьте точки и рабочие области на другом компьютере.")
        }
        return notes
    }
}

struct TransferPreview: Identifiable {
    let id = UUID()
    let document: LibraryTransfer
    var scenarioCount: Int { document.library.scenarios.count }
    var containsRecordings: Bool {
        document.library.scenarios.contains { $0.steps.contains { $0.kind == .recording } }
    }
    var warnings: [String] { document.compatibilityNotes }

    init(document: LibraryTransfer) {
        self.document = document
    }
}
