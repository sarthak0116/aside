import AppKit
import SwiftUI

/// Every duration and curve in the box, so all movement feels like one family. Nothing bounces, and only
/// a status repeats.
enum Motion {
    static let open = 0.16
    /// How long the box stays hidden first. An animation needs a frame or two to reach the screen.
    static let openDelay = 0.03
    /// Sending a question and growing or shrinking the box. They share a duration because they happen together.
    static let move = 0.26
    static let fade = 0.12
    /// How long each picture of a status symbol takes.
    static let statusStep = 0.6
    /// macOS fades the box out itself, because of its animationBehavior. This is how long that takes.
    static let systemClose = 0.17

    /// Starts at once and settles gently.
    private static let start = CGPoint(x: 0.215, y: 0.61), end = CGPoint(x: 0.355, y: 1)
    static let curve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: start.x, y: start.y), endControlPoint: UnitPoint(x: end.x, y: end.y)
    )
    static let layerCurve = CAMediaTimingFunction(
        controlPoints: Float(start.x), Float(start.y), Float(end.x), Float(end.y)
    )
    static let moving = Animation.timingCurve(curve, duration: move)
    static let fading = Animation.timingCurve(curve, duration: fade)

    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Lines appear one by one while typing. Moving smoothly to each would hide the newest words for a moment.
    static func isLarge(_ change: CGFloat) -> Bool { abs(change) > 40 }
}

extension AnyTransition {
    /// Carries its own animation, so nothing around it starts to move.
    static let appearing = AnyTransition.opacity.animation(Motion.fading)
    /// Twice as fast on the way out, because the first words of the answer take its place.
    static let makingRoom = AnyTransition.asymmetric(
        insertion: .appearing, removal: .opacity.animation(Motion.fading.speed(2))
    )
}

/// A height that moves smoothly to its newest target.
struct Glide {
    private(set) var target: CGFloat = 0
    /// How far from the target the glide started.
    private var gap: CGFloat = 0
    private var startedAt = 0.0

    /// A change that does not glide shows at once, even during a glide, so typed text is never cut off.
    mutating func move(to height: CGFloat, at time: Double, glides: Bool) {
        if glides {
            gap = self.height(at: time) - height
            startedAt = time
        }
        target = height
    }

    func isMoving(at time: Double) -> Bool { gap != 0 && time - startedAt < Motion.move }

    func height(at time: Double) -> CGFloat {
        guard isMoving(at: time) else { return target }
        let progress = Motion.curve.value(at: max(0, time - startedAt) / Motion.move)
        // Whole points keep the top edge still, because macOS rounds window positions.
        return (target + gap * (1 - progress)).rounded()
    }
}
