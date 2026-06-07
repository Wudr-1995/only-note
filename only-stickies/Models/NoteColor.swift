import Foundation

enum NoteColor: String, CaseIterable, Codable, Equatable {
    case yellow
    case blue
    case pink
    case green
    case purple
    case orange
    case gray

    static let defaultValue: NoteColor = .yellow
}
