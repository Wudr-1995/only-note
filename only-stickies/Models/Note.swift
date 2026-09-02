import Foundation

enum NoteFontFamily: String, Codable, CaseIterable {
    case sans
    case serif
    case handwriting
    case mono
    case rounded
}

struct Note: Codable, Equatable {
    let id: UUID
    var color: NoteColor
    var frame: Frame
    var pinned: Bool
    var fontFamily: NoteFontFamily
    var collapsed: Bool
    let createdAt: Date
    var modifiedAt: Date

    init(
        id: UUID,
        color: NoteColor,
        frame: Frame,
        pinned: Bool,
        fontFamily: NoteFontFamily = .sans,
        collapsed: Bool = false,
        createdAt: Date,
        modifiedAt: Date
    ) {
        self.id = id
        self.color = color
        self.frame = frame
        self.pinned = pinned
        self.fontFamily = fontFamily
        self.collapsed = collapsed
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case color
        case frame
        case pinned
        case fontFamily
        case collapsed
        case createdAt
        case modifiedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        color = try container.decode(NoteColor.self, forKey: .color)
        frame = try container.decode(Frame.self, forKey: .frame)
        pinned = try container.decode(Bool.self, forKey: .pinned)
        fontFamily = try container.decodeIfPresent(NoteFontFamily.self, forKey: .fontFamily) ?? .sans
        collapsed = try container.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
    }
}
