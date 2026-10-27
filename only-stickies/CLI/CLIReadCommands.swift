import Foundation

/// 只读命令的实现 —— **App 和 CLI 共用**。
///
/// CLI 在 App 没跑的时候要能直接读磁盘出结果，所以这部分不能只住在
/// App 那边（那两边就会写出两套不一样的东西）。
///
/// 唯一的差别是「这张便签现在开着吗」—— 只有 App 知道，CLI 那边传
/// 一个恒返回 false 的闭包就行。
enum CLIReadCommands {
    /// 列出所有便签。
    static func list(store: NoteStore, isOpen: (UUID) -> Bool) throws -> JSONValue {
        let db = try store.loadDatabase()
        let notes = db.notes.values.sorted { $0.modifiedAt > $1.modifiedAt }
        return .array(notes.map { note in
            let body = (try? store.readNote(id: note.id)) ?? ""
            return describe(note, body: body, isOpen: isOpen)
        })
    }

    /// 读正文。
    static func read(store: NoteStore, id: UUID) throws -> JSONValue {
        .string(try store.readNote(id: id))
    }

    /// 全文搜索 —— 标题 + 正文。
    static func search(
        store: NoteStore,
        query: String,
        limit: Int? = nil
    ) throws -> JSONValue {
        let needle = query.lowercased()
        let db = try store.loadDatabase()
        var hits: [JSONValue] = []
        for note in db.notes.values.sorted(by: { $0.modifiedAt > $1.modifiedAt }) {
            let body = (try? store.readNote(id: note.id)) ?? ""
            guard body.lowercased().contains(needle) else { continue }
            // 命中的是哪几行 —— Agent 要这个，不是整篇正文。
            let matchingLines = body
                .split(separator: "\n", omittingEmptySubsequences: false)
                .enumerated()
                .filter { $0.element.lowercased().contains(needle) }
                .prefix(10)
                .map { JSONValue.object([
                    "line": .number(Double($0.offset + 1)),
                    "text": .string(String($0.element))
                ]) }
            hits.append(.object([
                "id": .string(note.id.uuidString),
                "shortId": .string(String(note.id.uuidString.prefix(8))),
                "title": .string(TitleExtractor.extract(from: body)),
                "matches": .array(Array(matchingLines))
            ]))
            if let limit, hits.count >= limit { break }
        }
        return .array(hits)
    }

    /// 统计。
    static func stats(store: NoteStore) throws -> JSONValue {
        let stats = store.storageStats()
        return .object([
            "stickies": .number(Double(stats.noteCount)),
            "bytesOnDisk": .number(Double(stats.byteCount)),
            "storagePath": .string(store.rootURL.path)
        ])
    }

    /// 一张便签的描述。
    static func describe(
        _ note: Note,
        body: String,
        isOpen: (UUID) -> Bool
    ) -> JSONValue {
        .object([
            "id": .string(note.id.uuidString),
            "shortId": .string(String(note.id.uuidString.prefix(8))),
            "title": .string(TitleExtractor.extract(from: body)),
            "color": .string(note.color.rawValue),
            "fontFamily": .string(note.fontFamily.rawValue),
            "fontSize": .number(note.fontSize),
            "pinned": .bool(note.pinned),
            "collapsed": .bool(note.collapsed),
            "vimEnabled": .bool(note.vimEnabled),
            "createdAt": .string(iso8601(note.createdAt)),
            "modifiedAt": .string(iso8601(note.modifiedAt)),
            "characters": .number(Double(body.count)),
            "open": .bool(isOpen(note.id))
        ])
    }

    static func iso8601(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter.string(from: date)
    }

    /// 把 id（完整 uuid 或前缀）解析成完整 uuid。
    static func resolve(_ raw: String, store: NoteStore) throws -> UUID {
        if let uuid = UUID(uuidString: raw) { return uuid }
        let db = try store.loadDatabase()
        let matches = db.notes.keys.compactMap { key -> UUID? in
            guard let uuid = UUID(uuidString: key) else { return nil }
            return uuid.uuidString.lowercased().hasPrefix(raw.lowercased()) ? uuid : nil
        }
        switch matches.count {
        case 0: throw CLIError.notFound(raw)
        case 1: return matches[0]
        default: throw CLIError.ambiguous(raw, matches)
        }
    }
}
