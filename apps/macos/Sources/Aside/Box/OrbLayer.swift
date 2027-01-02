import AppKit

/// A ball of light that flows while Claude works and keeps still when the answer is done.
final class OrbLayer: CALayer {
    private let ball = CAGradientLayer()
    /// Each holds a soft light away from its middle, so turning it moves the light around the ball.
    private let lights = [CALayer(), CALayer(), CALayer()]
    /// The place of each light in the ball, its size, and the seconds for one turn. They never line up twice the same way.
    private static let paths: [(x: Double, y: Double, size: Double, turn: Double)] = [
        (0.3, 0.72, 0.95, 2.6), (0.78, 0.5, 0.8, -3.7), (0.45, 0.15, 0.7, 4.9),
    ]
    private static let deep = color(0x5c63fb), upper = color(0x7a8ffb), lower = color(0xb8c7f9), highlight = color(0xe3eafa)

    private static func color(_ hex: Int) -> CGColor {
        CGColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255, alpha: 1)
    }

    override init() {
        super.init()
        ball.colors = [Self.deep, Self.upper, Self.lower]
        ball.masksToBounds = true
        addSublayer(ball)
        for (light, color) in zip(lights, [Self.highlight, Self.deep, Self.highlight]) {
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.colors = [color, color.copy(alpha: 0)!]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            light.addSublayer(glow)
            ball.addSublayer(light)
        }
    }

    /// Core Animation copies the layer to show it.
    override init(layer: Any) { super.init(layer: layer) }

    required init?(coder: NSCoder) { nil }

    override func layoutSublayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Not `frame`, which is wrong for a layer that is turned.
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), side = bounds.width
        (ball.bounds, ball.position, ball.cornerRadius) = (bounds, middle, side / 2)
        for (light, path) in zip(lights, Self.paths) {
            (light.bounds, light.position) = (bounds, middle)
            light.sublayers?.first?.bounds.size = CGSize(width: side * path.size, height: side * path.size)
            light.sublayers?.first?.position = CGPoint(x: side * path.x, y: side * path.y)
        }
        CATransaction.commit()
    }

    var isFlowing: Bool { ball.animation(forKey: "breath") != nil }

    func flow() {
        guard !isFlowing else { return }
        for (light, path) in zip(lights, Self.paths) {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.byValue = path.turn > 0 ? 2 * Double.pi : -2 * Double.pi
            turn.duration = abs(path.turn)
            turn.repeatCount = .infinity
            light.add(turn, forKey: "turn")
        }
        let breath = CABasicAnimation(keyPath: "transform.scale")
        breath.toValue = 0.8
        breath.duration = 0.9
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ball.add(breath, forKey: "breath")
    }

    /// The lights stay where they are, and the ball gets back to its size.
    func rest() {
        guard isFlowing else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for light in lights {
            if let angle = light.presentation()?.value(forKeyPath: "transform.rotation.z") { light.setValue(angle, forKeyPath: "transform.rotation.z") }
            light.removeAnimation(forKey: "turn")
        }
        CATransaction.commit()
        let settle = CABasicAnimation(keyPath: "transform.scale")
        settle.fromValue = ball.presentation()?.value(forKeyPath: "transform.scale")
        settle.duration = Motion.scroll
        settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ball.removeAnimation(forKey: "breath")
        ball.add(settle, forKey: "settle")
    }
}
