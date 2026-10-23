import Foundation

enum NoteFontFamily: String, Codable, CaseIterable {
    case sans
    case serif
    case handwriting
    case mono
    case rounded
}

/// 便签的字号。
///
/// 字号是**每张便签自己的**，存在 `Note` 里。设置里那份全局值只是
/// 「新建便签时的初始字号」—— 便签上按 ⌘+ / ⌘- 改的是这张便签，
/// 不会再顺手动到别的便签上去。
enum NoteFontSize {
    /// 可选范围。
    static let range: ClosedRange<Double> = 10...20
    /// 默认值。正文 13px —— 与 `editor.css` 里的 `--sticky-font-size: 13px` 对齐。
    static let defaultValue: Double = 13.0

    /// 夹到合法区间。
    static func clamp(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

struct Note: Codable, Equatable {
    let id: UUID
    var color: NoteColor
    var frame: Frame
    var pinned: Bool
    var fontFamily: NoteFontFamily
    /// 这张便签自己的字号（CSS px，不是 pt —— 1 CSS px = 1/96 英寸）。
    var fontSize: Double
    var collapsed: Bool
    var vimEnabled: Bool
    let createdAt: Date
    var modifiedAt: Date

    init(
        id: UUID,
        color: NoteColor,
        frame: Frame,
        pinned: Bool,
        fontFamily: NoteFontFamily = .sans,
        fontSize: Double = NoteFontSize.defaultValue,
        collapsed: Bool = false,
        vimEnabled: Bool = false,
        createdAt: Date,
        modifiedAt: Date
    ) {
        self.id = id
        self.color = color
        self.frame = frame
        self.pinned = pinned
        self.fontFamily = fontFamily
        self.fontSize = NoteFontSize.clamp(fontSize)
        self.collapsed = collapsed
        self.vimEnabled = vimEnabled
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case color
        case frame
        case pinned
        case fontFamily
        case fontSize
        case collapsed
        case vimEnabled
        case createdAt
        case modifiedAt
    }

    /// 老库里没有 `fontSize` 字段时的回退值。
    ///
    /// 老版本把字号存在全局，用户改过一次全局值，所有便签一起变。
    /// 升级后不能让这些便签的字号跳回默认 —— 所以解码时用当时的
    /// 全局值（"新便签的初始字号"）顶上。
    ///
    /// 只有 `NoteStore.loadDatabase` 会临时改写它，改完立刻还原，
    /// 见 `withLegacyFontSizeFallback(_:_:)`。
    private static var legacyFontSizeFallback: Double = NoteFontSize.defaultValue

    /// 在指定的回退值下解码，跑完自动还原。
    static func withLegacyFontSizeFallback<T>(_ value: Double, _ body: () throws -> T) rethrows -> T {
        let previous = legacyFontSizeFallback
        legacyFontSizeFallback = value
        defer { legacyFontSizeFallback = previous }
        return try body()
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        color = try container.decode(NoteColor.self, forKey: .color)
        frame = try container.decode(Frame.self, forKey: .frame)
        pinned = try container.decode(Bool.self, forKey: .pinned)
        fontFamily = try container.decodeIfPresent(NoteFontFamily.self, forKey: .fontFamily) ?? .sans
        fontSize = NoteFontSize.clamp(
            try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? Self.legacyFontSizeFallback
        )
        collapsed = try container.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        vimEnabled = try container.decodeIfPresent(Bool.self, forKey: .vimEnabled) ?? false
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
    }
}
