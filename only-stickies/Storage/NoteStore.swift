import Foundation

final class NoteStore {
    let rootURL: URL
    let notesURL: URL
    let dbURL: URL
    let assetsURL: URL

    // Set by `writeNote` / `saveDatabase` right before they touch
    // the filesystem. WindowManager's FileWatcher reads this and
    // ignores events that arrive within `selfWriteSuppressionWindow`
    // of a self-write — otherwise every keystroke would round-trip
    // through write → FileWatcher → setContent → reset the cursor.
    //
    // Process-wide (static) so any code path that ends up writing
    // — StickyWindowController.didChangeContent, db.json save, etc.
    // — automatically marks the window for the watcher to skip.
    private static var lastSelfWriteTime: Date = .distantPast
    static let selfWriteSuppressionWindow: TimeInterval = 0.5

    static func recordSelfWrite() {
        lastSelfWriteTime = Date()
    }

    static func isWithinSelfWriteSuppressionWindow() -> Bool {
        Date().timeIntervalSince(lastSelfWriteTime) < selfWriteSuppressionWindow
    }

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        self.notesURL = rootURL.appendingPathComponent("notes")
        self.dbURL = rootURL.appendingPathComponent("db.json")
        self.assetsURL = rootURL.appendingPathComponent("assets")
        try ensureNotesDirectory()
    }

    func loadDatabase() throws -> Database {
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            return Database()
        }
        let data = try Data(contentsOf: dbURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Database.self, from: data)
    }

    func saveDatabase(_ db: Database) throws {
        try FileManager.default.createDirectory(
            at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(db)
        Self.recordSelfWrite()
        try data.write(to: dbURL, options: .atomic)
    }

    func noteURL(for id: UUID) throws -> URL {
        try ensureNotesDirectory()
        return notesURL.appendingPathComponent("\(id.uuidString).md")
    }

    func readNote(id: UUID) throws -> String {
        let url = try noteURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        return try String(contentsOf: url, encoding: .utf8)
    }

    func writeNote(id: UUID, body: String) throws {
        let url = try noteURL(for: id)
        Self.recordSelfWrite()
        try body.data(using: .utf8)!.write(to: url, options: .atomic)
    }

    func importImageAsset(
        for id: UUID,
        from sourceURL: URL,
        preferredFileName: String? = nil
    ) throws -> String {
        let fileName = sanitizedFileName(preferredFileName ?? sourceURL.lastPathComponent)
        let fileExtension = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        guard Self.supportedImageExtensions.contains(fileExtension) else {
            throw NoteStoreError.unsupportedImageAsset
        }

        let destinationURL = try prepareImageAssetDestination(for: id, fileName: fileName)
        Self.recordSelfWrite()
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        return markdownImage(for: id, destinationURL: destinationURL)
    }

    func importImageAssetData(
        _ data: Data,
        for id: UUID,
        preferredFileName: String
    ) throws -> String {
        let fileName = sanitizedFileName(preferredFileName)
        let fileExtension = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        guard Self.supportedImageExtensions.contains(fileExtension) else {
            throw NoteStoreError.unsupportedImageAsset
        }

        let destinationURL = try prepareImageAssetDestination(for: id, fileName: fileName)
        Self.recordSelfWrite()
        try data.write(to: destinationURL, options: .atomic)
        return markdownImage(for: id, destinationURL: destinationURL)
    }

    private func prepareImageAssetDestination(for id: UUID, fileName: String) throws -> URL {
        let noteAssetsURL = assetsURL.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: noteAssetsURL, withIntermediateDirectories: true)
        return uniqueDestinationURL(in: noteAssetsURL, fileName: fileName)
    }

    private func markdownImage(for id: UUID, destinationURL: URL) -> String {
        let alt = destinationURL.deletingPathExtension().lastPathComponent
        let encodedFileName = destinationURL.lastPathComponent
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? destinationURL.lastPathComponent
        let relativePath = "../assets/\(id.uuidString)/\(encodedFileName)"
        return "![\(alt)](\(relativePath))"
    }

    func duplicateNote(from source: Note, body: String, createdAt: Date = Date()) throws -> Note {
        let duplicate = Note(
            id: UUID(),
            color: source.color,
            frame: source.frame,
            pinned: source.pinned,
            createdAt: createdAt,
            modifiedAt: createdAt
        )
        try writeNote(id: duplicate.id, body: body)
        var db = try loadDatabase()
        db.notes[duplicate.id.uuidString] = duplicate
        try saveDatabase(db)
        return duplicate
    }

    private func ensureNotesDirectory() throws {
        try FileManager.default.createDirectory(
            at: notesURL, withIntermediateDirectories: true)
    }

    private func sanitizedFileName(_ fileName: String) -> String {
        let name = URL(fileURLWithPath: fileName).lastPathComponent
        return name.isEmpty ? "image" : name
    }

    private func uniqueDestinationURL(in directory: URL, fileName: String) -> URL {
        let original = URL(fileURLWithPath: fileName)
        let ext = original.pathExtension
        let stem = original.deletingPathExtension().lastPathComponent
        var candidate = directory.appendingPathComponent(fileName)
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(stem)-\(index)" : "\(stem)-\(index).\(ext)"
            candidate = directory.appendingPathComponent(nextName)
            index += 1
        }
        return candidate
    }

    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic"
    ]
}

enum NoteStoreError: Error {
    case unsupportedImageAsset
}
