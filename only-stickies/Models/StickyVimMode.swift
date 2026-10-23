import Foundation

/// The modal editing states a sticky's Vim chip can show.
///
/// Mirrors the three top-level states the CodeMirror vim plugin reports
/// through `state.vim.mode`. The plugin's two visual sub-modes ("visual
/// line" / "visual block") both collapse into `.visual` — the chip only
/// distinguishes the three top-level states.
enum StickyVimMode: String, Codable, Equatable, CaseIterable {
    case normal
    case insert
    case visual

    /// The single-character badge drawn inside the toolbar chip.
    var chipLetter: String {
        switch self {
        case .normal: return "N"
        case .insert: return "I"
        case .visual: return "V"
        }
    }
}
