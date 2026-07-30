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
            return matchingLine == title ? "" : compactPreview(from: matchingLine, query: query)
        }

        return lines.first(where: { $0 != title }) ?? ""
    }

    private static func compactPreview(from line: String, query: String) -> String {
        guard line.count > 80 else { return line }

        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let matchIndex = words.firstIndex(where: {
            $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }) else {
            return line
        }

        let start = max(matchIndex - 3, 0)
        let end = min(matchIndex + 4, words.count - 1)
        var preview = words[start...end].joined(separator: " ")
        if start > 0 {
            preview = "..." + preview
        }
        if end < words.count - 1 {
            preview += "..."
        }
        return preview
    }
}
