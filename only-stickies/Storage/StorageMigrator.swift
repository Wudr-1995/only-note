import Foundation

enum StorageMigrationError: Error, Equatable {
    case targetContainsStorage
    case targetInsideSourceData
    case missingNoteFile(UUID)
}

enum StorageMigrator {
    private static let storageItemNames = ["db.json", "notes", "assets"]

    static func migrate(from sourceRoot: URL, to targetRoot: URL) throws {
        let sourceRoot = sourceRoot.standardizedFileURL
        let targetRoot = targetRoot.standardizedFileURL
        let stagingURL = targetRoot.appendingPathComponent(".only-stickies-migration-staging-\(UUID().uuidString)")
        var committedURLs: [URL] = []

        // 暂存目录建在目标目录下，不能让它出现在即将递归复制的目录里。
        let target = targetRoot.resolvingSymlinksInPath().pathComponents
        for folder in ["notes", "assets"] {
            let source = sourceRoot.appendingPathComponent(folder).resolvingSymlinksInPath()
            if target.starts(with: source.pathComponents) {
                throw StorageMigrationError.targetInsideSourceData
            }
        }
        try ensureTargetIsAvailable(targetRoot)
        try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: stagingURL, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: stagingURL) }

        do {
            try stageStorage(from: sourceRoot, to: stagingURL)
            try validateStorage(at: stagingURL)
            try commitStorage(from: stagingURL, to: targetRoot, committedURLs: &committedURLs)
        } catch {
            for url in committedURLs.reversed() {
                try? FileManager.default.removeItem(at: url)
            }
            throw error
        }
    }

    private static func ensureTargetIsAvailable(_ targetRoot: URL) throws {
        for item in storageItemNames {
            if FileManager.default.fileExists(atPath: targetRoot.appendingPathComponent(item).path) {
                throw StorageMigrationError.targetContainsStorage
            }
        }
    }

    private static func stageStorage(from sourceRoot: URL, to stagingURL: URL) throws {
        let dbSource = sourceRoot.appendingPathComponent("db.json")
        let dbTarget = stagingURL.appendingPathComponent("db.json")
        if FileManager.default.fileExists(atPath: dbSource.path) {
            try FileManager.default.copyItem(at: dbSource, to: dbTarget)
        } else {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(Database()).write(to: dbTarget, options: .atomic)
        }

        let notesSource = sourceRoot.appendingPathComponent("notes")
        let notesTarget = stagingURL.appendingPathComponent("notes")
        if FileManager.default.fileExists(atPath: notesSource.path) {
            try FileManager.default.copyItem(at: notesSource, to: notesTarget)
        } else {
            try FileManager.default.createDirectory(at: notesTarget, withIntermediateDirectories: true)
        }

        let assetsSource = sourceRoot.appendingPathComponent("assets")
        if FileManager.default.fileExists(atPath: assetsSource.path) {
            try FileManager.default.copyItem(
                at: assetsSource,
                to: stagingURL.appendingPathComponent("assets")
            )
        }
    }

    private static func validateStorage(at rootURL: URL) throws {
        let data = try Data(contentsOf: rootURL.appendingPathComponent("db.json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let db = try decoder.decode(Database.self, from: data)
        for note in db.notes.values {
            let noteURL = rootURL
                .appendingPathComponent("notes")
                .appendingPathComponent("\(note.id.uuidString).md")
            if !FileManager.default.fileExists(atPath: noteURL.path) {
                throw StorageMigrationError.missingNoteFile(note.id)
            }
        }
    }

    private static func commitStorage(
        from stagingURL: URL,
        to targetRoot: URL,
        committedURLs: inout [URL]
    ) throws {
        for item in storageItemNames {
            let source = stagingURL.appendingPathComponent(item)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let destination = targetRoot.appendingPathComponent(item)
            try FileManager.default.moveItem(at: source, to: destination)
            committedURLs.append(destination)
        }
    }
}
