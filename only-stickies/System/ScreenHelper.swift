import AppKit

extension NSScreen: ScreenInfo {}

enum ScreenHelper {
    /// Returns the screen where new stickies should appear.
    /// Prefers the screen of the frontmost non-our-app window; falls back to main, then first.
    static func activeScreen() -> ScreenInfo {
        // Prefer the screen of the frontmost (non-our-app) window
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier,
           let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] {
            for window in windowList {
                if let ownerPID = window[kCGWindowOwnerPID as String] as? Int,
                   ownerPID == frontmost.processIdentifier,
                   let boundsDict = window[kCGWindowBounds as String] as? [String: CGFloat],
                   let x = boundsDict["X"], let y = boundsDict["Y"],
                   let w = boundsDict["Width"], let h = boundsDict["Height"] {
                    let bounds = CGRect(x: x, y: y, width: w, height: h)
                    if let screen = NSScreen.screens.first(where: { $0.frame.intersects(bounds) }) {
                        return screen
                    }
                }
            }
        }
        if let main = NSScreen.main {
            return main
        }
        return NSScreen.screens.first ?? ZeroScreen()
    }
}

struct ZeroScreen: ScreenInfo {
    let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
}
