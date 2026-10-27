import Foundation

/// CLI 命令 → App 实际操作 的映射。
///
/// 全部在**主线程**执行（调用方保证）—— AppKit 只能在主线程动。
///
/// 只读命令的实现放在 `CLIReadCommands`（App 和 CLI 共用），
/// 这里只管写和窗口控制。
final class CLICommandRouter {
    private let windowManager: WindowManager
    private var store: NoteStore { windowManager.store }

    init(windowManager: WindowManager) {
        self.windowManager = windowManager
    }

    // MARK: - 入口

    func handle(_ request: CLIRequest) -> CLIResponse {
        do {
            switch request.cmd {
            case CLICommand.list:
                return .success(try CLIReadCommands.list(
                    store: store, isOpen: { windowManager.isOpen(id: $0) }))
            case CLICommand.read:
                let id = try CLIReadCommands.resolve(request.id ?? "", store: store)
                return .success(try CLIReadCommands.read(store: store, id: id))
            case CLICommand.search:
                guard let query = request.query, !query.isEmpty else {
                    throw CLIError.missingArgument("query")
                }
                return .success(try CLIReadCommands.search(
                    store: store, query: query, limit: request.limit))
            case CLICommand.stats:
                var result = try CLIReadCommands.stats(store: store).objectValue ?? [:]
                result["openWindows"] = .number(Double(windowManager.openNoteCount))
                return .success(.object(result))
            case CLICommand.export:
                return .success(try handleExport(request))
            case CLICommand.create:
                return .success(try handleCreate(request))
            case CLICommand.setText:
                return .success(try handleSetText(request))
            case CLICommand.append:
                return .success(try handleAppend(request))
            case CLICommand.setColor:
                return .success(try handleSetColor(request))
            case CLICommand.setSize:
                return .success(try handleSetSize(request))
            case CLICommand.setFamily:
                return .success(try handleSetFamily(request))
            case CLICommand.pin:
                return .success(try handlePin(request))
            case CLICommand.collapse:
                return .success(try handleCollapse(request))
            case CLICommand.delete:
                return .success(try handleDelete(request))
            case CLICommand.show:
                return .success(try handleShow(request))
            case CLICommand.hide:
                return .success(try handleHide(request))
            case CLICommand.focus:
                return .success(.object(["focused": .bool(windowManager.focusNextSticky())]))
            default:
                return .failure("不认识的命令：\(request.cmd)")
            }
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    // MARK: - 导出

    private func handleExport(_ request: CLIRequest) throws -> JSONValue {
        guard let path = request.outputPath, !path.isEmpty else {
            throw CLIError.missingArgument("outputPath")
        }
        let url = try SettingsActions.exportBackup(to: URL(fileURLWithPath: path))
        return .object([
            "path": .string(url.path),
            "name": .string(url.lastPathComponent)
        ])
    }

    // MARK: - 写

    private func handleCreate(_ request: CLIRequest) throws -> JSONValue {
        let color = request.args?["color"].flatMap(NoteColor.init(rawValue:))
        let family = request.args?["family"].flatMap(NoteFontFamily.init(rawValue:))
        let size = request.args?["size"].flatMap(Double.init)
        let pinned = request.args?["pinned"] == "true"
        guard let controller = windowManager.createSticky(
            text: request.body ?? "",
            color: color,
            fontSize: size,
            fontFamily: family,
            pinned: pinned
        ) else {
            throw CLIError.creationFailed
        }
        let note = (try? store.loadDatabase().notes[controller.noteID.uuidString])
        let body = controller.currentBody
        if let note {
            return CLIReadCommands.describe(
                note, body: body, isOpen: { windowManager.isOpen(id: $0) })
        }
        return .object(["id": .string(controller.noteID.uuidString)])
    }

    private func handleSetText(_ request: CLIRequest) throws -> JSONValue {
        guard let text = request.body else { throw CLIError.missingArgument("body") }
        var changed: [JSONValue] = []
        for id in try targets(request) {
            let body = try store.readNote(id: id)
            if body == text { continue }
            try write(id: id, body: text)
            changed.append(.string(id.uuidString))
        }
        return .object(["updated": .array(changed), "count": .number(Double(changed.count))])
    }

    private func handleAppend(_ request: CLIRequest) throws -> JSONValue {
        guard let text = request.body else { throw CLIError.missingArgument("body") }
        var changed: [JSONValue] = []
        for id in try targets(request) {
            let body = try store.readNote(id: id)
            let separator = body.isEmpty || body.hasSuffix("\n") ? "" : "\n"
            try write(id: id, body: body + separator + text)
            changed.append(.string(id.uuidString))
        }
        return .object(["updated": .array(changed), "count": .number(Double(changed.count))])
    }

    private func handleSetColor(_ request: CLIRequest) throws -> JSONValue {
        guard let raw = request.args?["color"], let color = NoteColor(rawValue: raw) else {
            throw CLIError.missingArgument("color")
        }
        var changed: [JSONValue] = []
        for id in try targets(request) {
            try store.updateNote(id: id) { $0.color = color }
            windowManager.controller(for: id)?.setColor(color)
            changed.append(.string(id.uuidString))
        }
        return .object(["updated": .array(changed), "count": .number(Double(changed.count))])
    }

    private func handleSetSize(_ request: CLIRequest) throws -> JSONValue {
        guard let raw = request.args?["size"], let size = Double(raw) else {
            throw CLIError.missingArgument("size")
        }
        let clamped = NoteFontSize.clamp(size)
        var changed: [JSONValue] = []
        for id in try targets(request) {
            try store.updateNote(id: id) { $0.fontSize = clamped }
            windowManager.controller(for: id)?.setFontSize(clamped)
            changed.append(.string(id.uuidString))
        }
        return .object([
            "updated": .array(changed),
            "count": .number(Double(changed.count)),
            "fontSize": .number(clamped)
        ])
    }

    private func handleSetFamily(_ request: CLIRequest) throws -> JSONValue {
        guard let raw = request.args?["family"], let family = NoteFontFamily(rawValue: raw) else {
            throw CLIError.missingArgument("family")
        }
        var changed: [JSONValue] = []
        for id in try targets(request) {
            try store.updateNote(id: id) { $0.fontFamily = family }
            windowManager.controller(for: id)?.setFontFamily(family)
            changed.append(.string(id.uuidString))
        }
        return .object(["updated": .array(changed), "count": .number(Double(changed.count))])
    }

    private func handlePin(_ request: CLIRequest) throws -> JSONValue {
        let pinned = request.args?["pinned"] != "false"
        var changed: [JSONValue] = []
        for id in try targets(request) {
            try store.updateNote(id: id) { $0.pinned = pinned }
            windowManager.controller(for: id)?.setPinned(pinned)
            changed.append(.string(id.uuidString))
        }
        return .object([
            "updated": .array(changed),
            "count": .number(Double(changed.count)),
            "pinned": .bool(pinned)
        ])
    }

    private func handleCollapse(_ request: CLIRequest) throws -> JSONValue {
        let collapsed = request.args?["collapsed"] != "false"
        var changed: [JSONValue] = []
        for id in try targets(request) {
            try store.updateNote(id: id) { $0.collapsed = collapsed }
            windowManager.controller(for: id)?.setCollapsed(collapsed)
            changed.append(.string(id.uuidString))
        }
        return .object([
            "updated": .array(changed),
            "count": .number(Double(changed.count)),
            "collapsed": .bool(collapsed)
        ])
    }

    private func handleDelete(_ request: CLIRequest) throws -> JSONValue {
        var deleted: [JSONValue] = []
        for id in try targets(request) {
            windowManager.deleteNote(id: id)
            deleted.append(.string(id.uuidString))
        }
        return .object(["deleted": .array(deleted), "count": .number(Double(deleted.count))])
    }

    // MARK: - 窗口

    private func handleShow(_ request: CLIRequest) throws -> JSONValue {
        var shown: [JSONValue] = []
        for id in try targets(request) where windowManager.showSticky(id: id) {
            shown.append(.string(id.uuidString))
        }
        return .object(["shown": .array(shown), "count": .number(Double(shown.count))])
    }

    private func handleHide(_ request: CLIRequest) throws -> JSONValue {
        var hidden: [JSONValue] = []
        for id in try targets(request) {
            windowManager.controller(for: id)?.closeSticky()
            hidden.append(.string(id.uuidString))
        }
        return .object(["hidden": .array(hidden), "count": .number(Double(hidden.count))])
    }

    // MARK: - 工具

    /// 这次要操作哪些便签。
    ///
    /// 多个 id 就批量做；`--all` 就全部。
    private func targets(_ request: CLIRequest) throws -> [UUID] {
        // `ids` 里已经包含了第一个 id —— 再单独加一遍 `id` 会让同一张
        // 便签被操作两次（"updated 2 张"就是这么来的）。
        var raw: [String] = request.ids ?? []
        if raw.isEmpty, let id = request.id { raw = [id] }
        if request.args?["all"] == "true" {
            let db = try store.loadDatabase()
            return db.notes.keys.compactMap(UUID.init(uuidString:))
        }
        guard !raw.isEmpty else { throw CLIError.missingArgument("id") }
        return try raw.map { try CLIReadCommands.resolve($0, store: store) }
    }

    /// 写正文。
    ///
    /// **不能复用 `applyLoadedBody`** —— 它先把 `lastKnownDiskBody` 设成新正文，
    /// 编辑器回传的 change 于是被 `guard content != lastKnownDiskBody` 拦掉，
    /// 新正文永远不落盘。这里先写盘再同步编辑器。
    private func write(id: UUID, body: String) throws {
        if let controller = windowManager.controller(for: id) {
            guard controller.replaceBody(body) else {
                throw CLIError.writeFailed
            }
            return
        }
        try store.writeNote(id: id, body: body)
        try store.updateNote(id: id) { $0.modifiedAt = Date() }
    }
}

