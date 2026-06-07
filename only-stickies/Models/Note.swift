import Foundation

struct Note: Codable, Equatable {
    let id: UUID
    var color: NoteColor
    var frame: Frame
    var pinned: Bool
    let createdAt: Date
    var modifiedAt: Date
}
