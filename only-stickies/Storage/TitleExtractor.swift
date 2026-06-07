import Foundation

enum TitleExtractor {
    static let fallback = "无标题便笺"
    static let maxLength = 30

    static func extract(from content: String) -> String {
        let firstNonBlank = content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty })

        guard let line = firstNonBlank else { return fallback }

        if line.hasPrefix("#") {
            let stripped = line.drop { $0 == "#" }
                .trimmingCharacters(in: .whitespaces)
            return truncate(stripped.isEmpty ? fallback : stripped)
        }
        return truncate(line)
    }

    private static func truncate(_ s: String) -> String {
        s.count <= maxLength ? s : String(s.prefix(maxLength))
    }
}
