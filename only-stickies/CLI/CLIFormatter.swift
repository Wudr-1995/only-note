import Foundation

/// CLI 的输出格式化。
///
/// 默认给人看（对齐的表格），`--json` 给 Agent（结构化）。
enum CLIFormatter {
    /// JSON 输出。
    static func json(_ value: JSONValue?) -> String {
        guard let value else { return "{}" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    /// 给人看的输出。
    static func human(_ value: JSONValue?, command: String) -> String {
        guard let value else { return "完成" }
        switch command {
        case CLICommand.list:
            return listText(value)
        case CLICommand.read:
            if let body = value.stringValue { return body }
            return (value.arrayValue ?? []).compactMap { item -> String? in
                guard let note = item.objectValue, let id = note["id"]?.stringValue,
                      let body = note["body"]?.stringValue else { return nil }
                return "\(id)\n\(body)"
            }.joined(separator: "\n\n")
        case CLICommand.search:
            return searchText(value)
        case CLICommand.stats:
            return statsText(value)
        case CLICommand.create:
            guard let object = value.objectValue else { return "已创建" }
            let id = object["shortId"]?.stringValue ?? object["id"]?.stringValue ?? ""
            return "已创建便签 \(id)"
        default:
            return summaryText(value)
        }
    }

    // MARK: - 表格

    private static func listText(_ value: JSONValue) -> String {
        guard let items = value.arrayValue else { return "" }
        if items.isEmpty { return "（没有便签）" }
        var lines: [String] = []
        for item in items {
            let object = item.objectValue ?? [:]
            let id = object["shortId"]?.stringValue ?? ""
            let title = object["title"]?.stringValue ?? ""
            let color = Self.colorName(object["color"]?.stringValue)
            let size = Int(object["fontSize"]?.numberValue ?? 0)
            var marks = ""
            if object["pinned"]?.boolValue == true { marks += " 📌" }
            if object["open"]?.boolValue == true { marks += " ●" }
            let modified = Self.shortDate(object["modifiedAt"]?.stringValue)
            lines.append(
                pad(id, 10) + pad(color, 6) + pad("\(size)px", 7)
                + pad(modified, 13) + title + marks
            )
        }
        return lines.joined(separator: "\n")
    }

    private static func searchText(_ value: JSONValue) -> String {
        guard let items = value.arrayValue else { return "" }
        if items.isEmpty { return "（没有命中）" }
        var lines: [String] = []
        for item in items {
            let object = item.objectValue ?? [:]
            let id = object["shortId"]?.stringValue ?? ""
            let title = object["title"]?.stringValue ?? ""
            lines.append("\(pad(id, 10))\(title)")
            for match in object["matches"]?.arrayValue ?? [] {
                let entry = match.objectValue ?? [:]
                let number = Int(entry["line"]?.numberValue ?? 0)
                let text = entry["text"]?.stringValue ?? ""
                lines.append("  \(number): \(text)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func statsText(_ value: JSONValue) -> String {
        let object = value.objectValue ?? [:]
        let count = Int(object["stickies"]?.numberValue ?? 0)
        let bytes = ByteCountFormatter.string(
            fromByteCount: Int64(object["bytesOnDisk"]?.numberValue ?? 0),
            countStyle: .file)
        var lines = ["\(count) 张便签 · 占用 \(bytes)"]
        if let open = object["openWindows"]?.numberValue {
            lines.append("开着 \(Int(open)) 张窗口")
        }
        if let path = object["storagePath"]?.stringValue {
            lines.append("存储：\(path)")
        }
        return lines.joined(separator: "\n")
    }

    private static func summaryText(_ value: JSONValue) -> String {
        let object = value.objectValue ?? [:]
        var parts: [String] = []
        for key in ["updated", "deleted", "shown", "hidden"] {
            if let items = object[key]?.arrayValue {
                parts.append("\(key) \(items.count) 张")
            }
        }
        if let count = object["count"]?.numberValue, parts.isEmpty {
            parts.append("处理了 \(Int(count)) 张")
        }
        if let pinned = object["pinned"]?.boolValue {
            parts.append(pinned ? "已置顶" : "已取消置顶")
        }
        if let collapsed = object["collapsed"]?.boolValue {
            parts.append(collapsed ? "已折叠" : "已展开")
        }
        if let focused = object["focused"]?.boolValue {
            parts.append(focused ? "已切到下一张" : "没有可切的便签")
        }
        if let path = object["path"]?.stringValue {
            parts.append("已导出到 \(path)")
        }
        return parts.isEmpty ? "完成" : parts.joined(separator: " · ")
    }

    // MARK: - 小工具

    /// 按**显示宽度**补空格 —— 中日韩字符占两列，不然表格会歪。
    private static func pad(_ text: String, _ width: Int) -> String {
        let current = displayWidth(text)
        guard current < width else { return text + " " }
        return text + String(repeating: " ", count: width - current)
    }

    private static func displayWidth(_ text: String) -> Int {
        var width = 0
        for scalar in text.unicodeScalars {
            if isWide(scalar) { width += 2 } else { width += 1 }
        }
        return width
    }

    private static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF,
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
             0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F,
             0xFF00...0xFF60, 0xFFE0...0xFFE6:
            return true
        default:
            return false
        }
    }

    private static func colorName(_ raw: String?) -> String {
        switch raw {
        case "yellow": return "黄"
        case "blue": return "蓝"
        case "pink": return "粉"
        case "green": return "绿"
        case "purple": return "紫"
        case "orange": return "橙"
        case "gray": return "灰"
        default: return raw ?? "?"
        }
    }

    private static func shortDate(_ iso: String?) -> String {
        guard let iso, iso.count >= 16 else { return "" }
        return String(iso.prefix(10)) + " " + String(iso.dropFirst(11).prefix(5))
    }
}
