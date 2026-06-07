import Foundation
import CoreGraphics

struct Frame: Codable, Equatable {
    var origin: CGPoint
    var size: CGSize

    static let `default` = Frame(
        origin: .zero,
        size: CGSize(width: 220, height: 160)
    )

    /// Default-sized frame centered on the given screen.
    static func defaultCentered<S: ScreenInfo>(on screen: S) -> Frame {
        Frame(
            origin: CGPoint(
                x: screen.frame.midX - Frame.default.size.width / 2,
                y: screen.frame.midY - Frame.default.size.height / 2
            ),
            size: Frame.default.size
        )
    }
}
