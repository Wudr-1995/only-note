import Foundation

enum NoteExternalChangeDecision: Equatable {
    case acceptDisk
    case ignore
    case conflict
}

enum NoteConflictResolver {
    static func decide(lastLoaded: String, current: String, disk: String) -> NoteExternalChangeDecision {
        if disk == current {
            return .ignore
        }
        if current == lastLoaded {
            return .acceptDisk
        }
        if disk == lastLoaded {
            return .ignore
        }
        return .conflict
    }
}
