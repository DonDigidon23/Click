import Foundation

enum AppAppearance: String, CaseIterable, Codable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self {
        case .system: return "Системное"
        case .light: return "Светлое"
        case .dark: return "Тёмное"
        }
    }
}

struct AppPreferences: Codable, Equatable {
    var launchDelay: Double = 3
    var recordingDelay: Double = 3
    var appearance: AppAppearance = .system
    var recordFunctionKey: Int = 6
    var playFunctionKey: Int = 7
    var stopFunctionKey: Int = 8

    func validated() throws -> Self {
        guard launchDelay.isFinite, recordingDelay.isFinite,
              (0...30).contains(launchDelay), (0...30).contains(recordingDelay) else {
            throw ModelError.invalid("Задержка запуска и записи должна быть от 0 до 30 секунд.")
        }
        let keys = [recordFunctionKey, playFunctionKey, stopFunctionKey]
        guard keys.allSatisfy({ (1...12).contains($0) }), Set(keys).count == 3 else {
            throw ModelError.invalid("Выберите три разные горячие клавиши от F1 до F12.")
        }
        return self
    }

    static func read(from url: URL) throws -> Self {
        do { return try JSONDecoder().decode(Self.self, from: PrivateJSONStore.read(from: url)).validated() }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return Self() }
    }

    func write(to url: URL) throws {
        let valid = try validated()
        try PrivateJSONStore.write(try JSONEncoder().encode(valid), to: url) {
            _ = try JSONDecoder().decode(Self.self, from: $0).validated()
        }
    }
}
