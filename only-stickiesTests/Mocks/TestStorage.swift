import Foundation

/// Manages a temporary storage directory for tests, cleaning up on dealloc.
final class TestStorage {
    let url: URL

    init() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.url = dir
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    var notesURL: URL { url.appendingPathComponent("notes") }
    var dbURL: URL { url.appendingPathComponent("db.json") }

    func bootstrap() throws {
        try FileManager.default.createDirectory(at: notesURL, withIntermediateDirectories: true)
    }
}
