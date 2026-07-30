import Foundation

struct StickySearchResult: Equatable {
    let id: UUID
    let title: String
    let preview: String
    let modifiedAt: Date
}

enum StickySearchIndex {
    static func search(store: NoteStore, query: String) throws -> [StickySearchResult] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let db = try store.loadDatabase()
        let notes = db.notes.values.sorted {
            if $0.modifiedAt == $1.modifiedAt {
                return $0.createdAt > $1.createdAt
            }
            return $0.modifiedAt > $1.modifiedAt
        }

        return notes.compactMap { note in
            let body = (try? store.readNote(id: note.id)) ?? ""
            let title = TitleExtractor.extract(from: body)
            guard normalizedQuery.isEmpty
                    || title.range(of: normalizedQuery, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    || body.range(of: normalizedQuery, options: [.caseInsensitive, .diacriticInsensitive]) != nil else {
                return nil
            }

            return StickySearchResult(
                id: note.id,
                title: title,
                preview: preview(from: body, title: title, query: normalizedQuery),
                modifiedAt: note.modifiedAt
            )
        }
    }

    private static func preview(from body: String, title: String, query: String) -> String {
        let lines = body
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if !query.isEmpty,
           let matchingLine = lines.first(where: {
               $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
           }) {
            return matchingLine == title ? "" : matchingLine
        }

        return lines.first(where: { $0 != title }) ?? ""
    }
}
