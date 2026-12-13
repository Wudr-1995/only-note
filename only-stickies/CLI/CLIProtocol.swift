import Foundation

/// 任意 JSON 值。
///
/// 协议的响应要能装下各种形状的结果：字符串（正文）、数组（列表、搜索结果）、
/// 对象（单个便签的描述）。用 `Any` 编解码不可靠，用 enum 干净。
enum JSONValue: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "无法识别的 JSON 值")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    // MARK: - 便捷访问

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }
}

/// CLI 发给 App 的一条请求。
///
/// 一行一个 JSON。命令行解析在 CLI 那边做，这里只管语义。
struct CLIRequest: Codable, Equatable {
    /// 命令名，见 `CLICommand`。
    var cmd: String
    /// 便签 id —— 可以是完整 uuid，也可以是前缀（CLI 那边先解析成完整 uuid）。
    var id: String?
    /// 批量操作时的多个 id。
    var ids: [String]?
    /// 正文。
    var body: String?
    /// 命令参数（颜色、字号、字体族……）。
    var args: [String: String]?
    /// 搜索词。
    var query: String?
    /// 导出目录。
    var outputPath: String?
    /// 限制条数。
    var limit: Int?

    init(
        cmd: String,
        id: String? = nil,
        ids: [String]? = nil,
        body: String? = nil,
        args: [String: String]? = nil,
        query: String? = nil,
        outputPath: String? = nil,
        limit: Int? = nil
    ) {
        self.cmd = cmd
        self.id = id
        self.ids = ids
        self.body = body
        self.args = args
        self.query = query
        self.outputPath = outputPath
        self.limit = limit
    }
}

/// App 回给 CLI 的一条响应。
struct CLIResponse: Codable, Equatable {
    var ok: Bool
    var error: String?
    var result: JSONValue?

    static func success(_ result: JSONValue? = nil) -> CLIResponse {
        CLIResponse(ok: true, error: nil, result: result)
    }

    static func failure(_ message: String) -> CLIResponse {
        CLIResponse(ok: false, error: message, result: nil)
    }
}

/// 命令名。
///
/// CLI 和 App 共用 —— 拼错了命令名两边都知道。
enum CLICommand {
    // 读
    static let list = "list"
    static let read = "read"
    static let search = "search"
    static let stats = "stats"
    static let export = "export"
    // 写
    static let create = "create"
    static let setText = "set-text"
    static let append = "append"
    static let setColor = "set-color"
    static let setSize = "set-size"
    static let setFamily = "set-family"
    static let pin = "pin"
    static let collapse = "collapse"
    static let delete = "delete"
    // 窗口
    static let show = "show"
    static let hide = "hide"
    static let focus = "focus"
    // 兜底
    static let raw = "raw"
}

/// CLI 层的错误（App 和 CLI 共用）。
enum CLIError: LocalizedError {
    case notFound(String)
    case ambiguous(String, [UUID])
    case missingArgument(String)
    case creationFailed
    case writeFailed
    case conflictingEdits

    var errorDescription: String? {
        switch self {
        case .notFound(let raw):
            return "找不到便签 \(raw)"
        case .ambiguous(let raw, let matches):
            let list = matches.map { String($0.uuidString.prefix(8)) }.joined(separator: ", ")
            return "前缀 \(raw) 匹配到多张便签：\(list)"
        case .missingArgument(let name):
            return "缺少参数 \(name)"
        case .creationFailed:
            return "创建便签失败（存储位置可能不可用）"
        case .writeFailed:
            return "写盘失败（存储位置可能不可用）"
        case .conflictingEdits:
            return "便签和磁盘文件都有改动，请先在 App 中解决冲突"
        }
    }
}
