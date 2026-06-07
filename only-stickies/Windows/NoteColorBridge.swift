import AppKit

enum NoteColorBridge {
    static func nsColor(for color: NoteColor) -> NSColor {
        switch color {
        case .yellow: return NSColor(calibratedRed: 1.00, green: 0.95, blue: 0.76, alpha: 1)
        case .blue:   return NSColor(calibratedRed: 0.76, green: 0.88, blue: 1.00, alpha: 1)
        case .pink:   return NSColor(calibratedRed: 1.00, green: 0.85, blue: 0.88, alpha: 1)
        case .green:  return NSColor(calibratedRed: 0.81, green: 0.96, blue: 0.79, alpha: 1)
        case .purple: return NSColor(calibratedRed: 0.87, green: 0.82, blue: 1.00, alpha: 1)
        case .orange: return NSColor(calibratedRed: 1.00, green: 0.83, blue: 0.69, alpha: 1)
        case .gray:   return NSColor(calibratedRed: 0.86, green: 0.86, blue: 0.86, alpha: 1)
        }
    }
}
