import UIKit

/// Pixel FX (Pro): every press throws little pixel-art bits. Square pixels in the button's
/// colour, twinkling stars, hearts that float up, or a coin that pops out.
enum PixelFX: String, CaseIterable {
  case off, pixels, stars, hearts, coins
  var title: String { ["off": "Off", "pixels": "Pixels", "stars": "Stars", "hearts": "Hearts", "coins": "Coins"][rawValue] ?? "Off" }
}

enum PixelBurst {
  /// Throws a burst at `point` in `host` (its coordinates). `unit` is points per design unit,
  /// so a burst is the same size on every phone. Nothing moves when Reduce Motion is on.
  /// A few big, crisp bits, each on its own arc: chunky 8-bit pixels, not a cloud.
  @MainActor static func emit(in host: CALayer, at point: CGPoint, color: UIColor, style: PixelFX, unit: CGFloat) {
    guard style != .off, !UIAccessibility.isReduceMotionEnabled else { return }
    let k = max(0.5, unit)
    // count, the bits' size in points, speed, gravity (points per second), life and the sprite.
    let spec: (count: Int, size: CGFloat, speed: ClosedRange<CGFloat>, gravity: CGFloat, life: Double, sprite: CGImage?, spread: ClosedRange<CGFloat>)
    switch style {
    case .pixels: spec = (12, 7 * k, 120 * k...230 * k, 620 * k, 0.6, nil, -.pi...(.pi))
    case .stars: spec = (6, 11 * k, 90 * k...170 * k, 120 * k, 0.6, star, -.pi...(.pi))
    case .hearts: spec = (3, 15 * k, 70 * k...120 * k, -60 * k, 0.9, heart, (-.pi / 2 - 0.6)...(-.pi / 2 + 0.6))
    case .coins: spec = (2, 15 * k, 220 * k...280 * k, 760 * k, 0.75, coin, (-.pi / 2 - 0.35)...(-.pi / 2 + 0.35))
    case .off: return
    }
    let shades = [color, color.lighter(0.35), color.lighter(-0.25)]
    for i in 0..<spec.count {
      let bit = CALayer(), size = style == .pixels ? spec.size * CGFloat([1, 0.75, 1.25][i % 3]) : spec.size
      bit.bounds = CGRect(x: 0, y: 0, width: size, height: style == .hearts ? size * 6 / 7 : size)
      bit.position = point
      bit.zPosition = 30
      if let sprite = spec.sprite {
        bit.contents = sprite
        bit.magnificationFilter = .nearest
        if style != .coins { bit.contents = tinted(sprite, style == .stars ? color.lighter(0.45) : .hex("#ff4f8b")) }
      } else {
        bit.backgroundColor = shades[i % shades.count].cgColor
      }
      // A ballistic arc, sampled: the start velocity at an angle, then gravity.
      let angle = CGFloat.random(in: spec.spread), speed = CGFloat.random(in: spec.speed)
      let v = CGPoint(x: cos(angle) * speed, y: sin(angle) * speed), steps = 8
      let path = (0...steps).map { n -> NSValue in
        let t = CGFloat(n) / CGFloat(steps) * spec.life
        return NSValue(cgPoint: CGPoint(x: point.x + v.x * t, y: point.y + v.y * t + 0.5 * spec.gravity * t * t))
      }
      let move = CAKeyframeAnimation(keyPath: "position")
      move.values = path
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 1; fade.toValue = 0
      fade.beginTime = spec.life * 0.45; fade.duration = spec.life * 0.55
      let group = CAAnimationGroup()
      group.animations = [move, fade]
      group.duration = spec.life
      group.isRemovedOnCompletion = false
      group.fillMode = .forwards
      host.addSublayer(bit)
      bit.add(group, forKey: "burst")
      DispatchQueue.main.asyncAfter(deadline: .now() + spec.life + 0.05) { bit.removeFromSuperlayer() }
    }
  }
  /// A white sprite in a colour (stars and hearts take the press's colour).
  private static func tinted(_ image: CGImage, _ color: UIColor) -> CGImage? {
    let size = CGSize(width: image.width, height: image.height), format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
      let rect = CGRect(origin: .zero, size: size)
      ctx.cgContext.translateBy(x: 0, y: size.height); ctx.cgContext.scaleBy(x: 1, y: -1)
      ctx.cgContext.clip(to: rect, mask: image)
      color.setFill(); ctx.fill(rect)
      ctx.cgContext.setBlendMode(.multiply)
      ctx.cgContext.draw(image, in: rect)
    }.cgImage
  }

  /// A sprite from rows of characters: "." is clear, any other character a colour.
  private static func sprite(_ rows: [String], _ colors: [Character: UIColor]) -> CGImage? {
    let w = rows.map(\.count).max() ?? 1, h = rows.count
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
      for (y, row) in rows.enumerated() {
        for (x, ch) in row.enumerated() where ch != "." {
          (colors[ch] ?? .white).setFill()
          ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
      }
    }.cgImage
  }
  private static let pixel = sprite(["X"], [:])
  private static let star = sprite(["..X..", "..X..", "XXWXX", "..X..", "..X.."], ["W": .white, "X": UIColor.white.withAlphaComponent(0.85)])
  private static let heart = sprite([".XX.XX.", "XWXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."], ["W": .white, "X": UIColor(white: 0.92, alpha: 1)])
  private static let coin = sprite([".OOOO.", "OYYYYO", "OYWYYO", "OYWYYO", "OYYYYO", ".OOOO."], ["O": .hex("#c98a00"), "Y": .hex("#ffd23f"), "W": .hex("#fff6c4")])
}

private extension UIColor {
  /// The colour mixed toward white (stars glow brighter than the button).
  /// The colour mixed toward white (amount > 0) or black (amount < 0).
  func lighter(_ amount: CGFloat) -> UIColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    getRed(&r, green: &g, blue: &b, alpha: &a)
    let m = { (c: CGFloat) in amount >= 0 ? c + (1 - c) * amount : c * (1 + amount) }
    return UIColor(red: m(r), green: m(g), blue: m(b), alpha: a)
  }
}
