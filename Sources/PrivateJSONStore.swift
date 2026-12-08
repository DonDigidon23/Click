import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum ModelError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

enum PrivateJSONStore {
    static let maximumFileBytes = 32 * 1024 * 1024

    static func read(from url: URL) throws -> Data {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else {
            if errno == ENOENT { throw CocoaError(.fileReadNoSuchFile) }
            throw fileError()
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var attributes = stat()
        guard fstat(descriptor, &attributes) == 0,
              attributes.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw ModelError.invalid("Ожидался обычный файл настроек.")
        }
        guard attributes.st_size <= maximumFileBytes else {
            throw ModelError.invalid("Файл слишком большой. Максимальный размер — 32 МБ.")
        }
        let data = try file.read(upToCount: maximumFileBytes + 1) ?? Data()
        guard data.count <= maximumFileBytes else {
            throw ModelError.invalid("Файл слишком большой. Максимальный размер — 32 МБ.")
        }
        return data
    }

    static func write(_ data: Data, to url: URL, validatePrevious: (Data) throws -> Void) throws {
        guard data.count <= maximumFileBytes else {
            throw ModelError.invalid("Данные превышают максимальный размер 32 МБ.")
        }
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw ModelError.invalid("Папка настроек должна быть обычной папкой.")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        let lockURL = directory.appendingPathComponent(".click-storage.lock")
        let lock = open(lockURL.path, O_WRONLY | O_CREAT | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw fileError() }
        defer {
            flock(lock, LOCK_UN)
            close(lock)
        }
        guard fchmod(lock, 0o600) == 0, flock(lock, LOCK_EX) == 0 else { throw fileError() }

        do {
            let previous = try read(from: url)
            let backup: URL
            if (try? validatePrevious(previous)) != nil {
                backup = url.deletingPathExtension().appendingPathExtension("backup.json")
            } else {
                backup = directory.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent).recovered-\(UUID().uuidString).json")
            }
            try replace(previous, at: backup)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // The first save has no previous file to back up.
        }
        try replace(data, at: url)
    }

    private static func replace(_ data: Data, at url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".click-\(UUID().uuidString).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw fileError() }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer {
            try? file.close()
            try? FileManager.default.removeItem(at: temporary)
        }
        try file.write(contentsOf: data)
        try file.synchronize()
        try file.close()
        guard rename(temporary.path, url.path) == 0 else { throw fileError() }
    }

    private static func fileError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}
