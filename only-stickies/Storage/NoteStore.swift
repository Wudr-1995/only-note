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

    /// db.json 的内存副本。
    ///
    /// 以前改一次元数据要走「读整个 db.json → 改 → 重写整个 db.json」，
    /// 打字的时候每敲一个字就走一遍 —— 在 iCloud Drive 上等于每秒三次
    /// 文件系统写入。读回来的那一份直接缓存住，之后只编码 + 落盘。
    ///
    /// 代价：外部直接改 db.json 不会实时看到（重启才生效）。
    /// db.json 是 App 自己的索引文件，用户会手工动的是 notes/*.md。
    private var cachedDatabase: Database?

    init(rootURL: URL, legacyFontSize: Double = NoteFontSize.defaultValue) throws {
        self.rootURL = rootURL
        self.notesURL = rootURL.appendingPathComponent("notes")
        self.dbURL = rootURL.appendingPathComponent("db.json")
        self.assetsURL = rootURL.appendingPathComponent("assets")
        self.legacyFontSize = legacyFontSize
        try ensureNotesDirectory()
    }

    func loadDatabase() throws -> Database {
        if let cached = cachedDatabase {
            return cached
        }
        let db = try readDatabaseFromDisk()
        cachedDatabase = db
        return db
    }

    func saveDatabase(_ db: Database) throws {
        try FileManager.default.createDirectory(
            at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(db)
        try data.write(to: dbURL, options: .atomic)
        // 落盘成功之后才换缓存 —— 写失败的话缓存还跟磁盘对得上。
        cachedDatabase = db
    }

    /// db.json 读不出来时的原因。给上层说清楚用。
    private(set) var lastDatabaseProblem: String?

    private func readDatabaseFromDisk() throws -> Database {
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            return Database()
        }
        let data = try Data(contentsOf: dbURL)

        // 空文件 —— 当成空库。
        //
        // db.json 是原子写出来的（临时文件 + rename），中途断电或者
        // iCloud 的 FileProvider 抖一下，就可能留下一个 0 字节的文件。
        // 以前这里直接抛错，后果是：便签一个都不恢复、**新建便签也静默失败**
        // ——只在目录里留一个孤零零的 .md，窗口不出现。
        guard !data.isEmpty else {
            return recoverBrokenDatabase(data)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try Note.withLegacyFontSizeFallback(legacyFontSize) {
                try decoder.decode(Database.self, from: data)
            }
        } catch {
            return recoverBrokenDatabase(data)
        }
    }

    private func recoverBrokenDatabase(_ data: Data) -> Database {
        // 备份实际解析失败的那份数据。同步程序可能已替换原文件。
        let name = "db.json.broken-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString)"
        do {
            try data.write(to: rootURL.appendingPathComponent(name), options: .withoutOverwriting)
            lastDatabaseProblem = data.isEmpty
                ? L10n.string("db.json is empty. Starting with an empty library.")
                : L10n.string("db.json could not be parsed. A backup was saved as %@.", name)
        } catch {
            lastDatabaseProblem = L10n.string("Could not back up the damaged db.json. %@", error.localizedDescription)
        }
        return Database()
    }

    /// 改一张便签的元数据。
    ///
    /// 走内存缓存，不再为了改一个字段把整个 db.json 读回来一遍。
    /// `mutate` 里改什么就是什么，`modifiedAt` 统一在这里补上。
    func updateNote(id: UUID, _ mutate: (inout Note) -> Void) throws {
        var db = try loadDatabase()
        guard var note = db.notes[id.uuidString] else { return }
        mutate(&note)
        note.modifiedAt = Date()
        db.notes[id.uuidString] = note
        try saveDatabase(db)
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
        try body.data(using: .utf8)!.write(to: url, options: .atomic)
    }

    /// 删掉便签正文文件。
    ///
    /// 新建便签失败时清场用 —— 别在目录里留一个孤零零的 .md，
    /// 用户会看到"文件出现了"，却找不到对应的便签。
    func removeNoteFile(id: UUID) throws {
        let url = try noteURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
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
        var db = try loadDatabase()
        try writeNote(id: duplicate.id, body: body)
        db.notes[duplicate.id.uuidString] = duplicate
        do {
            try saveDatabase(db)
        } catch {
            try? removeNoteFile(id: duplicate.id)
            throw error
        }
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
        let size = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
        if noteCount == 1 {
            return L10n.string("1 sticky · %@ on disk", size)
        }
        return L10n.string("%d stickies · %@ on disk", noteCount, size)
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
