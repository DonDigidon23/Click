import Foundation

@main
struct ModelChecks {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("click-model-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let libraryURL = folder.appendingPathComponent("Scenarios.json")
        let preferencesURL = folder.appendingPathComponent("Preferences.json")
        let legacy = """
        {"scenarios":[{"id":"11111111-1111-1111-1111-111111111111","name":"Old","steps":[{"id":"22222222-2222-2222-2222-222222222222","kind":"nudge","clickStyle":"Левый","text":"","seconds":1}],"mode":"До остановки","repetitions":3}],"selected":"11111111-1111-1111-1111-111111111111"}
        """
        let oldLibrary = try JSONDecoder().decode(Library.self, from: Data(legacy.utf8))
        try oldLibrary.validate()
        precondition(oldLibrary.scenarios[0].displayIcon == .mouse)
        precondition(oldLibrary.scenarios[0].canRun)
        let canonical = String(decoding: try JSONEncoder().encode(oldLibrary), as: UTF8.self)
        precondition(canonical.contains("\"forever\"") && canonical.contains("\"left\""))
        precondition(!canonical.contains("До остановки"))

        let template = ScenarioTemplate.catalog.first { $0.id == "mouse-movement" }!
        let first = template.makeScenario(name: "First", icon: .star)
        let second = template.makeScenario(name: "Second", icon: .bolt)
        precondition(first.id != second.id)
        precondition(Set(first.steps.map(\.id)).isDisjoint(with: second.steps.map(\.id)))
        precondition(first.icon == .star && second.icon == .bolt)
        precondition(template.title == "Движение мыши" && template.icon == .mouse)

        try oldLibrary.write(to: libraryURL)
        let restored = try Library.read(from: libraryURL)
        precondition(restored == oldLibrary)
        let later = Library([first, second])
        try later.write(to: libraryURL)
        let backupURL = folder.appendingPathComponent("Scenarios.backup.json")
        let backup = try Library.read(from: backupURL)
        precondition(backup == oldLibrary)
        for url in [libraryURL, backupURL] {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            precondition((attributes[.posixPermissions] as! NSNumber).intValue == 0o600)
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
        precondition((attributes[.posixPermissions] as! NSNumber).intValue == 0o700)

        var prefs = AppPreferences()
        prefs.recordFunctionKey = 1
        prefs.playFunctionKey = 2
        prefs.stopFunctionKey = 3
        prefs.appearance = .dark
        try prefs.write(to: preferencesURL)
        let restoredPreferences = try AppPreferences.read(from: preferencesURL)
        precondition(restoredPreferences == prefs)
        var invalidPrefs = prefs
        invalidPrefs.stopFunctionKey = 2
        expectFailure { _ = try invalidPrefs.validated() }
        invalidPrefs = prefs
        invalidPrefs.launchDelay = .infinity
        expectFailure { _ = try invalidPrefs.validated() }

        let transfer = LibraryTransfer(library: later, preferences: prefs)
        let decoded = try LibraryTransfer.decode(transfer.encoded())
        precondition(decoded == transfer)
        precondition(TransferPreview(document: decoded).scenarioCount == 2)
        var future = try JSONSerialization.jsonObject(with: transfer.encoded()) as! [String: Any]
        future["schemaVersion"] = 999
        expectFailure { _ = try LibraryTransfer.decode(JSONSerialization.data(withJSONObject: future)) }

        var duplicate = later
        duplicate.scenarios.append(first)
        expectFailure { try duplicate.validate() }
        var wrongSteps = later
        wrongSteps.scenarios[1].steps = first.steps
        expectFailure { try wrongSteps.validate() }
        var invalid = later
        invalid.scenarios[0].steps[0].randomRadius = Double.greatestFiniteMagnitude
        // Rendering malformed input must not trap before validation rejects it.
        _ = invalid.scenarios[0].steps[0].summary
        expectFailure { try invalid.validate() }
        invalid = later
        invalid.scenarios[0].steps[0].seconds = .nan
        expectFailure { try invalid.validate() }

        let beforeInvalidWrite = try Data(contentsOf: libraryURL)
        expectFailure { try duplicate.write(to: libraryURL) }
        let afterInvalidWrite = try Data(contentsOf: libraryURL)
        precondition(afterInvalidWrite == beforeInvalidWrite)

        let external = folder.appendingPathComponent("External.json")
        try Data("external".utf8).write(to: external)
        let symlink = folder.appendingPathComponent("Linked.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: external)
        expectFailure { _ = try PrivateJSONStore.read(from: symlink) }
        expectFailure { try later.write(to: symlink) }
        let externalContents = try Data(contentsOf: external)
        precondition(externalContents == Data("external".utf8))

        let tooLarge = Data(count: PrivateJSONStore.maximumFileBytes + 1)
        expectFailure { _ = try LibraryTransfer.decode(tooLarge) }
        let oversizedURL = folder.appendingPathComponent("Oversized.json")
        try tooLarge.write(to: oversizedURL)
        expectFailure { _ = try PrivateJSONStore.read(from: oversizedURL) }

        var foreignLibrary = Library([Scenario(name: "Foreign")])
        var foreignKey = ActionStep(kind: .key)
        foreignKey.stroke = KeyStroke(code: 8, modifiers: 0, label: "C")
        foreignLibrary.scenarios[0].steps = [foreignKey]
        let nativeTransfer = LibraryTransfer(library: foreignLibrary, preferences: prefs)
        var foreign = try JSONSerialization.jsonObject(with: nativeTransfer.encoded()) as! [String: Any]
        foreign["sourcePlatform"] = "windows"
        expectFailure { _ = try LibraryTransfer.decode(JSONSerialization.data(withJSONObject: foreign)) }
        precondition(!nativeTransfer.compatibilityNotes.isEmpty)

        let missing = folder.appendingPathComponent("Missing.json")
        let initial = try Library.read(from: missing)
        precondition(initial.scenarios.count == 2)
        print("Passed model checks: legacy migration, immutable template copies, portable preferences, bounded import, duplicate/numeric validation, private atomic backups, symlink rejection.")
    }

    private static func expectFailure(_ action: () throws -> Void) {
        do { try action(); fatalError("Expected operation to be rejected.") }
        catch {}
    }
}
