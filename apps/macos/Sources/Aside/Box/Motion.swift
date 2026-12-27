import AppKit
import SwiftUI

/// Every duration and curve in the box, so all movement feels like one family. What moves is on a spring, like
/// Liquid Glass in macOS: it goes slightly too far and settles. Text that is being read does not bounce.
enum Motion {
    static let open = 0.24
    /// How long the box stays hidden first. An animation needs a frame or two to reach the screen.
    static let openDelay = 0.03
    /// Sending a question and growing or shrinking the box. They share a spring because they happen together.
    static let spring = Spring(duration: 0.36, bounce: 0.25)
    /// After this time the spring is less than half a point from its end.
    static let settle = 0.75
    static let scroll = 0.34
    static let fade = 0.12
    /// How long each picture of a status symbol takes.
    static let statusStep = 0.6

    /// Starts at once and settles gently.
    private static let start = CGPoint(x: 0.215, y: 0.61), end = CGPoint(x: 0.355, y: 1)
    static let curve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: start.x, y: start.y), endControlPoint: UnitPoint(x: end.x, y: end.y)
    )
    static let moving = Animation.spring(spring)
    static let scrolling = Animation.timingCurve(curve, duration: scroll)
    static let fading = Animation.timingCurve(curve, duration: fade)

    /// The same feeling for windows, which cannot use a spring.
    static let overshooting = CAMediaTimingFunction(controlPoints: 0.3, 1.3, 0.6, 1)

    /// Grows a layer from its bottom edge and slightly too far, like a macOS alert but faster. Only the picture
    /// moves, so an interrupted animation cannot leave it at the wrong size.
    static func pop(_ layer: CALayer, room: CGFloat, delay: Double = 0) {
        let bottom = CATransform3DMakeTranslation(layer.bounds.midX, 0, 0)
        // A tall or wide layer has less room to be too big in.
        let largest = min(1.04, 1 + room / layer.bounds.height, 1 + 2 * room / layer.bounds.width)
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [0.3, largest, 1].map { (scale: CGFloat) in
            CATransform3DConcat(CATransform3DInvert(bottom), CATransform3DConcat(CATransform3DMakeScale(scale, scale, 1), bottom))
        }
        pop.keyTimes = [0, 0.6, 1]
        pop.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        pop.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        pop.duration = open
        pop.fillMode = .backwards
        layer.add(pop, forKey: "opening")
    }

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

/// A height on a spring. A new target during a glide keeps the speed, so the box never stops or jumps.
struct Glide {
    private(set) var target: CGFloat = 0
    private var start: CGFloat = 0
    private var startSpeed: CGFloat = 0
    private var startedAt = -Double.infinity

    /// A change that does not glide shows at once, even during a glide, so typed text is never cut off.
    mutating func move(to height: CGFloat, at time: Double, glides: Bool) {
        if glides {
            (start, startSpeed) = (position(at: time), speed(at: time))
            startedAt = time
        } else {
            start += height - target
        }
        target = height
    }

    func isMoving(at time: Double) -> Bool { time - startedAt < Motion.settle }

    /// Whole points keep the bottom edge still, because macOS rounds window positions.
    func height(at time: Double) -> CGFloat { position(at: time).rounded() }

    private func position(at time: Double) -> CGFloat {
        guard isMoving(at: time) else { return target }
        return start + Motion.spring.value(target: target - start, initialVelocity: startSpeed, time: max(0, time - startedAt))
    }

    private func speed(at time: Double) -> CGFloat {
        guard isMoving(at: time) else { return 0 }
        return Motion.spring.velocity(target: target - start, initialVelocity: startSpeed, time: max(0, time - startedAt))
    }
}
