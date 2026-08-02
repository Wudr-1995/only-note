import AppKit

enum NoteColorBridge {
    static func nsColor(for color: NoteColor) -> NSColor {
        let components = components(for: color)
        return NSColor(
            calibratedRed: components.red,
            green: components.green,
            blue: components.blue,
            alpha: 1
        )
    }

    static func cssColor(for color: NoteColor) -> String {
        let components = components(for: color)
        return String(
            format: "#%02x%02x%02x",
            Int((components.red * 255).rounded()),
            Int((components.green * 255).rounded()),
            Int((components.blue * 255).rounded())
        )
    }

    private static func components(for color: NoteColor) -> Components {
        switch color {
        case .yellow: return Components(red: 1.00, green: 0.95, blue: 0.76)
        case .blue:   return Components(red: 0.76, green: 0.88, blue: 1.00)
        case .pink:   return Components(red: 1.00, green: 0.85, blue: 0.88)
        case .green:  return Components(red: 0.81, green: 0.96, blue: 0.79)
        case .purple: return Components(red: 0.87, green: 0.82, blue: 1.00)
        case .orange: return Components(red: 1.00, green: 0.83, blue: 0.69)
        case .gray:   return Components(red: 0.86, green: 0.86, blue: 0.86)
        }
    }

    private struct Components {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
    }
}
