import Foundation

final class NoteStore {
    let rootURL: URL
    let notesURL: URL
    let dbURL: URL
    let assetsURL: URL

    /// 老库里没有 `fontSize` 字段时的回退值。
    ///
    /// 升级前字号是全局的，老便签没有自己的字号。解码时用当时那份全局值
    /// 顶上，已有便签的字号才不会在升级后跳掉。
    private let legacyFontSize: Double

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

    init(rootURL: URL, legacyFontSize: Double = NoteFontSize.defaultValue) throws {
        self.rootURL = rootURL
        self.notesURL = rootURL.appendingPathComponent("notes")
        self.dbURL = rootURL.appendingPathComponent("db.json")
        self.assetsURL = rootURL.appendingPathComponent("assets")
        self.legacyFontSize = legacyFontSize
        try ensureNotesDirectory()
    }

    func loadDatabase() throws -> Database {
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            return Database()
        }
        let data = try Data(contentsOf: dbURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try Note.withLegacyFontSizeFallback(legacyFontSize) {
            try decoder.decode(Database.self, from: data)
        }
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
            // 副本要跟原张长得一样：字体、字号都得带过去。
            fontFamily: source.fontFamily,
            fontSize: source.fontSize,
            createdAt: createdAt,
            modifiedAt: createdAt
        )
        try writeNote(id: duplicate.id, body: body)
        var db = try loadDatabase()
        db.notes[duplicate.id.uuidString] = duplicate
        try saveDatabase(db)
        return duplicate
    }

    /// 存储目录的规模：几条便签 + 占多少磁盘。
    ///
    /// 设置页要显示这个 —— 改存储位置之前，用户最想知道的就是
    /// "我到底有多少数据要搬"。
    func storageStats() -> StorageStats {
        StorageStats.measure(rootURL: rootURL)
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

/// 存储目录的规模。
struct StorageStats: Equatable {
    let noteCount: Int
    let byteCount: Int

    /// 人话摘要，给设置页用。
    var summary: String {
        let count = "\(noteCount) \(noteCount == 1 ? "sticky" : "stickies")"
        let size = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
        return "\(count) · \(size) on disk"
    }

    /// 量一个存储目录。
    ///
    /// 只读，不产生副作用 —— 不能因为看一眼大小就往用户的目录里塞东西。
    static func measure(rootURL: URL) -> StorageStats {
        var noteCount = 0
        let dbURL = rootURL.appendingPathComponent("db.json")
        if let data = try? Data(contentsOf: dbURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let db = try? decoder.decode(Database.self, from: data) {
                noteCount = db.notes.count
            }
        }

        var byteCount = 0
        if let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let url as URL in enumerator {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values?.isRegularFile == true else { continue }
                byteCount += values?.fileSize ?? 0
            }
        }
        return StorageStats(noteCount: noteCount, byteCount: byteCount)
    }
}
