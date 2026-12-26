import AppKit

/// Every duration and curve in the box, so all movement feels like one family. Nothing bounces.
enum Motion {
    static let open = 0.16
    /// How long the box stays hidden first. An animation needs a frame or two to reach the screen.
    static let openDelay = 0.03
    /// macOS fades the box out itself, because of its animationBehavior. This is how long that takes.
    static let systemClose = 0.17

    /// Starts at once and settles gently.
    private static let start = CGPoint(x: 0.215, y: 0.61), end = CGPoint(x: 0.355, y: 1)
    static let layerCurve = CAMediaTimingFunction(
        controlPoints: Float(start.x), Float(start.y), Float(end.x), Float(end.y)
    )

    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
