import Foundation

struct Database: Codable, Equatable {
    var schemaVersion: Int
    var notes: [String: Note]

    init(schemaVersion: Int = 1, notes: [String: Note] = [:]) {
        self.schemaVersion = schemaVersion
        self.notes = notes
    }
}
