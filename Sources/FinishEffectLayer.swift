import UIKit

/// The finish pass. Every native shell places this beneath its fittings and control layers.
final class FinishEffectLayer: CALayer {
  private let bodyFX = CALayer(), shellFX = CALayer()
  private var theme = PadTheme.classic
  /// The sweeping sheen, and how far it moves for the body's width when it follows a tilt.
  private weak var sheen: CALayer?
  private var sheenWidth: CGFloat = 0
  /// The sheen follows a move of the phone, then drifts on (LookTilt.sheenShift).
  func follow(_ light: LookLight) {
    guard let sheen else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    sheen.transform = CATransform3DMakeTranslation(LookTilt.sheenShift(light) * sheenWidth, 0, 0)
    CATransaction.commit()
  }
  override init() { super.init(); addSublayer(bodyFX); addSublayer(shellFX) }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError() }
  override func action(forKey event: String) -> CAAction? { nil }
  func configure(theme: PadTheme, outline: CGPath, size: CGSize, enabled: Bool, scale: CGFloat) {
    self.theme = theme
    contentsScale = scale
    frame = CGRect(origin: .zero, size: size)
    bodyFX.sublayers?.forEach { $0.removeFromSuperlayer() }
    shellFX.sublayers?.forEach { $0.removeFromSuperlayer() }
    mask = Self.shellMask(outline: outline, size: size, scale: contentsScale)
    guard enabled, theme.fx != .none else { return }
    configureBodyFX(outline: outline)
    switch theme.fx {
    case .rainbow:
      // Every colour runs round the edge.
      let box = CALayer(), ring = CAShapeLayer(), spin = CAGradientLayer()
      box.frame = bounds
      ring.path = outline
      ring.fillColor = nil
      ring.strokeColor = UIColor.white.cgColor
      ring.lineWidth = 4
      ring.contentsScale = contentsScale
      box.mask = ring
      let side = hypot(bounds.width, bounds.height)
      spin.type = .conic
      spin.colors = theme.accent.map(\.cgColor)
      spin.startPoint = CGPoint(x: 0.5, y: 0.5)
      spin.endPoint = CGPoint(x: 0.5, y: 0)
      spin.bounds = CGRect(x: 0, y: 0, width: side, height: side)
      spin.position = CGPoint(x: bounds.midX, y: bounds.midY)
      let turn = CABasicAnimation(keyPath: "transform.rotation.z")
      turn.byValue = CGFloat.pi * 2
      turn.duration = 5
      turn.repeatCount = .infinity
      spin.keep(turn, forKey: "spin")
      box.addSublayer(spin)
      box.shadowColor = UIColor.white.cgColor
      box.shadowOpacity = 0.6
      box.shadowRadius = 8
      shellFX.addSublayer(box)
    case .galaxy, .lava, .synthwave, .aurora:
      break
    case .neon:
      // A light runs around the outline, and the whole rim breathes through the accent colours.
      let rim = CAShapeLayer()
      rim.path = outline
      rim.fillColor = nil
      rim.lineWidth = 2.5
      rim.strokeColor = theme.accent[0].cgColor
      rim.shadowColor = theme.accent[0].cgColor
      rim.shadowOpacity = 1
      rim.shadowRadius = 10
      rim.shadowOffset = .zero
      let hue = CAKeyframeAnimation(keyPath: "strokeColor")
      hue.values = theme.accent.map(\.cgColor)
      hue.duration = 6
      hue.repeatCount = .infinity
      rim.keep(hue, forKey: "hue")
      let glow = CAKeyframeAnimation(keyPath: "shadowColor")
      glow.values = theme.accent.map(\.cgColor)
      glow.duration = 6
      glow.repeatCount = .infinity
      rim.keep(glow, forKey: "glow")
      shellFX.addSublayer(rim)
      let comet = CAShapeLayer()
      comet.path = outline
      comet.fillColor = nil
      comet.lineWidth = 5
      comet.lineCap = .round
      comet.strokeColor = UIColor.white.cgColor
      comet.shadowColor = UIColor.white.cgColor
      comet.shadowOpacity = 1
      comet.shadowRadius = 8
      comet.shadowOffset = .zero
      let run = CAKeyframeAnimation(keyPath: "strokeStart")
      run.values = [0, 0.94]
      run.duration = 4.5
      run.repeatCount = .infinity
      let end = CAKeyframeAnimation(keyPath: "strokeEnd")
      end.values = [0.06, 1]
      end.duration = 4.5
      end.repeatCount = .infinity
      comet.keep(run, forKey: "start")
      comet.keep(end, forKey: "end")
      shellFX.addSublayer(comet)
    case .crystal, .afterglow, .indigo, .sheen:
      // Light sweeping across the shell. It sits in a holder that keeps the shell's outline, so it
      // can slide with a tilt (follow) without its mask sliding too.
      let holder = CALayer(), sheen = CAGradientLayer()
      holder.frame = bounds
      sheen.frame = bounds
      let tint = theme.fx == .afterglow ? UIColor.hex("#ffd2a8") : .white
      sheen.colors = [UIColor.clear.cgColor, tint.withAlphaComponent(theme.fx == .crystal ? 0.28 : theme.fx == .sheen ? 0.2 : 0.14).cgColor, UIColor.clear.cgColor]
      sheen.startPoint = CGPoint(x: 0, y: 0.2)
      sheen.endPoint = CGPoint(x: 1, y: 0.8)
      sheen.locations = [-0.6, -0.4, -0.2]
      let mask = CAShapeLayer(); mask.contentsScale = contentsScale
      mask.path = outline
      holder.mask = mask
      holder.addSublayer(sheen)
      self.sheen = sheen
      sheenWidth = outline.boundingBoxOfPath.width
      let sweep = CABasicAnimation(keyPath: "locations")
      sweep.fromValue = [-0.6, -0.4, -0.2]
      sweep.toValue = [1.2, 1.4, 1.6]
      sweep.duration = theme.fx == .crystal ? 4.5 : 7
      sweep.repeatCount = .infinity
      sheen.keep(sweep, forKey: "sweep")
      shellFX.addSublayer(holder)
      if theme.fx == .afterglow {
        // Slowly drifting colour bands.
        let bands = CAGradientLayer()
        bands.frame = bounds
        bands.colors = theme.accent.map { $0.withAlphaComponent(0.16).cgColor } + [UIColor.clear.cgColor]
        bands.startPoint = CGPoint(x: 0, y: 1)
        bands.endPoint = CGPoint(x: 1, y: 0)
        let bandMask = CAShapeLayer(); bandMask.contentsScale = contentsScale
        bandMask.path = outline
        bands.mask = bandMask
        let drift = CABasicAnimation(keyPath: "startPoint")
        drift.fromValue = CGPoint(x: 0, y: 1)
        drift.toValue = CGPoint(x: 0.6, y: 0.4)
        drift.duration = 9
        drift.autoreverses = true
        drift.repeatCount = .infinity
        bands.keep(drift, forKey: "drift")
        shellFX.addSublayer(bands)
      }
    case .none:
      break
    }
  }
  static func shellMask(outline: CGPath, size: CGSize, scale: CGFloat) -> CAShapeLayer {
    let mask = CAShapeLayer()
    mask.frame = CGRect(origin: .zero, size: size)
    mask.contentsScale = scale
    mask.path = outline
    return mask
  }
  private func blob(_ color: UIColor, alpha: CGFloat, size: CGFloat, at p: CGPoint, to q: CGPoint, duration: CFTimeInterval) -> CALayer {
    let b = CAGradientLayer()
    b.type = .radial
    b.colors = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor]
    b.startPoint = CGPoint(x: 0.5, y: 0.5)
    b.endPoint = CGPoint(x: 1, y: 1)
    b.bounds = CGRect(x: 0, y: 0, width: size, height: size)
    b.position = p
    let move = CABasicAnimation(keyPath: "position")
    move.toValue = NSValue(cgPoint: q)
    move.duration = duration
    move.autoreverses = true
    move.repeatCount = .infinity
    move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    b.keep(move, forKey: "move")
    return b
  }
  private func configureBodyFX(outline: CGPath) {
    bodyFX.sublayers?.forEach { $0.removeFromSuperlayer() }
    guard [.galaxy, .lava, .synthwave, .aurora].contains(theme.fx) else { return }
    bodyFX.frame = bounds
    let mask = CAShapeLayer(); mask.contentsScale = contentsScale
    mask.path = outline
    bodyFX.mask = mask
    let b = bounds, unit = min(b.width, b.height)
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: b.width * x, y: b.height * y) }
    switch theme.fx {
    case .galaxy:
      bodyFX.addSublayer(blob(.hex("#7c4dff"), alpha: 0.45, size: unit * 1.2, at: p(0.25, 0.4), to: p(0.45, 0.6), duration: 14))
      bodyFX.addSublayer(blob(.hex("#00b0ff"), alpha: 0.3, size: unit, at: p(0.8, 0.3), to: p(0.6, 0.65), duration: 17))
      bodyFX.addSublayer(blob(.hex("#ff4081"), alpha: 0.22, size: unit * 0.8, at: p(0.55, 0.85), to: p(0.7, 0.4), duration: 19))
      let stars = CAEmitterLayer()
      stars.frame = bodyFX.bounds
      stars.emitterShape = .rectangle
      stars.emitterPosition = CGPoint(x: b.midX, y: b.midY)
      stars.emitterSize = b.size
      let star = CAEmitterCell()
      star.contents = Self.dot
      star.birthRate = 28
      star.lifetime = 5
      star.lifetimeRange = 2
      star.velocity = 3
      star.scale = 0.12
      star.scaleRange = 0.08
      star.alphaRange = 0.6
      star.alphaSpeed = -0.18
      star.color = UIColor.white.cgColor
      stars.emitterCells = [star]
      bodyFX.addSublayer(stars)
    case .lava:
      for (i, hex) in ["#ff3d00", "#ffb300", "#ff6e40", "#ff9100", "#dd2c00"].enumerated() {
        let x = [0.15, 0.4, 0.65, 0.85, 0.5][i], y = [0.7, 0.3, 0.8, 0.35, 0.95][i]
        bodyFX.addSublayer(blob(.hex(hex), alpha: 0.55, size: unit * [0.7, 0.55, 0.65, 0.5, 0.8][i], at: p(x, y), to: p(1 - x * 0.8, 1 - y * 0.7), duration: [11, 9, 13, 10, 15][i]))
      }
    case .synthwave:
      // A sunset sun behind the screen and a neon grid rolling toward you.
      let sun = CAGradientLayer()
      sun.colors = [UIColor.hex("#ffe259").cgColor, UIColor.hex("#ff2e88").cgColor]
      sun.cornerRadius = unit * 0.3
      sun.bounds = CGRect(x: 0, y: 0, width: unit * 0.6, height: unit * 0.6)
      sun.position = CGPoint(x: b.midX, y: b.height * 0.42)
      sun.opacity = 0.35
      bodyFX.addSublayer(sun)
      let horizon = b.height * 0.62
      let grid = CAShapeLayer(), lines = CGMutablePath()
      for i in -12...12 {
        lines.move(to: CGPoint(x: b.midX + CGFloat(i) * b.width * 0.02, y: horizon))
        lines.addLine(to: CGPoint(x: b.midX + CGFloat(i) * b.width * 0.16, y: b.height))
      }
      grid.path = lines
      grid.strokeColor = UIColor.hex("#ff2e88").withAlphaComponent(0.55).cgColor
      grid.lineWidth = 1.5
      bodyFX.addSublayer(grid)
      let rows = CAReplicatorLayer()
      rows.frame = CGRect(x: 0, y: horizon, width: b.width, height: b.height - horizon)
      let row = CAShapeLayer()
      row.path = CGPath(rect: CGRect(x: 0, y: 0, width: b.width, height: 1.5), transform: nil)
      row.fillColor = UIColor.hex("#00e5ff").withAlphaComponent(0.5).cgColor
      rows.instanceCount = 8
      rows.instanceTransform = CATransform3DMakeTranslation(0, (b.height - horizon) / 8, 0)
      let roll = CABasicAnimation(keyPath: "position.y")
      roll.byValue = (b.height - horizon) / 8
      roll.duration = 0.9
      roll.repeatCount = .infinity
      row.keep(roll, forKey: "roll")
      rows.addSublayer(row)
      bodyFX.addSublayer(rows)
    case .aurora:
      for (i, hex) in ["#69f0ae", "#40c4ff", "#b388ff"].enumerated() {
        let curtain = blob(.hex(hex), alpha: 0.38, size: unit * 1.3, at: p([0.2, 0.55, 0.85][i], 0.35), to: p([0.6, 0.25, 0.45][i], 0.5), duration: [12, 15, 18][i])
        curtain.transform = CATransform3DMakeScale(1.8, 0.6, 1)
        bodyFX.addSublayer(curtain)
      }
    default: break
    }
  }
  static let dot: CGImage? = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { _ in
    UIColor.white.setFill()
    UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 16, height: 16)).fill()
  }.cgImage

}

extension CALayer {
  /// Adds an animation that runs for as long as the layer is there. iOS takes the others off when the
  /// app goes to the background, and a look that was moving stood still after coming back.
  func keep(_ animation: CAAnimation, forKey key: String) {
    animation.isRemovedOnCompletion = false
    add(animation, forKey: key)
  }
}
