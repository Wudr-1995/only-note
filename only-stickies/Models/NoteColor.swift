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

    /// 人看的名字（菜单里用）。
    ///
    /// 不能直接用 `rawValue.capitalized` —— 那是英文的，写死在代码里
    /// 没法本地化。
    func displayName() -> String {
        L10n.string(String(rawValue.capitalized))
    }
}
