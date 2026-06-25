import Foundation

final class NoteStore {
    let rootURL: URL
    let notesURL: URL
    let dbURL: URL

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

    private func ensureNotesDirectory() throws {
        try FileManager.default.createDirectory(
            at: notesURL, withIntermediateDirectories: true)
    }
}
