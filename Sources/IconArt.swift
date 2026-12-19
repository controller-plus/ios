import UIKit

/// The app icon, drawn with the controller's own materials (no bitmaps): the D-pad as the "+"
/// of Controller+, or the four face buttons. Rendered at 1024 x 1024 by `--render-icons`.
enum IconArt {
  enum Variant: String, CaseIterable { case plus, buttons }
  static func render(_ variant: Variant, size: CGFloat = 1024) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { r in
      let ctx = r.cgContext
      // Inner shadows are measured in this image's points; a part layer drawn later sets its own.
      let base = Paint.base; Paint.begin(ctx); defer { Paint.base = base }
      ctx.scaleBy(x: size / 1024, y: size / 1024)
      let t = PadTheme.classic, square = CGPath(rect: CGRect(x: 0, y: 0, width: 1024, height: 1024), transform: nil)
      // Moulded gray plastic, lit from the top.
      Paint.linear(ctx, square, [t.bodyTop.shade(0.04), t.bodyTop.mix(t.bodyBottom, 0.5), t.bodyBottom.shade(-0.06)], from: .zero, to: CGPoint(x: 0, y: 1024), locations: [0, 0.5, 1])
      Paint.radial(ctx, square, [UIColor.white.withAlphaComponent(0.35), .clear], center: CGPoint(x: 512, y: 150), radius: 640)
      switch variant {
      case .plus: plus(ctx, t)
      case .buttons: buttons(ctx, t)
      }
      // Fine grain so the plastic does not look flat.
      var seed: UInt32 = 11
      for _ in 0..<9000 {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        let x = CGFloat(seed % 1024)
        seed = seed &* 1_664_525 &+ 1_013_904_223
        let y = CGFloat(seed % 1024)
        ctx.setFillColor((seed % 2 == 0 ? UIColor.white : UIColor.black).withAlphaComponent(0.016).cgColor)
        ctx.fillEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
      }
    }
  }
  private static func recess(_ ctx: CGContext, _ path: CGPath, _ color: UIColor) {
    let b = path.boundingBoxOfPath
    Paint.linear(ctx, path, [color.shade(-0.1), color, color.shade(0.07)], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 18), blur: 26, color: UIColor.black.withAlphaComponent(0.42))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -10), blur: 12, color: UIColor.white.withAlphaComponent(0.35))
  }
  /// The D-pad, big and glossy, sitting in its round well: a "+" you can press.
  private static func plus(_ ctx: CGContext, _ t: PadTheme) {
    let c = CGPoint(x: 512, y: 520)
    recess(ctx, CGPath(ellipseIn: CGRect(x: c.x - 400, y: c.y - 400, width: 800, height: 800), transform: nil), t.dpadRecess)
    var layout = PadLayout.make(complete: false, twoButtons: false, analog: false)
    layout.dpad = c
    layout.dpadArm = 300
    let cross = layout.dpadPath()
    Paint.drop(ctx, cross, offset: CGSize(width: 0, height: 22), blur: 30, color: UIColor.black.withAlphaComponent(0.55))
    let d = t.dpad
    Paint.linear(ctx, cross, [d.shade(1.1), d.shade(0.25), d], from: CGPoint(x: c.x, y: c.y - 300), to: CGPoint(x: c.x, y: c.y + 300), locations: [0, 0.38, 1])
    Paint.inner(ctx, cross, offset: CGSize(width: 0, height: 7), blur: 6, color: UIColor.white.withAlphaComponent(0.32))
    Paint.inner(ctx, cross, offset: CGSize(width: 0, height: -9), blur: 14, color: UIColor.black.withAlphaComponent(0.6))
    // A soft sheen over the upper half, and arrows pressed into each arm.
    Paint.linear(ctx, cross, [UIColor.white.withAlphaComponent(0.13), UIColor.white.withAlphaComponent(0)], from: CGPoint(x: 0, y: c.y - 300), to: CGPoint(x: 0, y: c.y + 20))
    for angle in [-CGFloat.pi / 2, .pi / 2, .pi, 0] {
      let tip = CGPoint(x: c.x + cos(angle) * 238, y: c.y + sin(angle) * 238), s: CGFloat = 34
      let arrow = CGMutablePath()
      arrow.move(to: tip)
      arrow.addLine(to: CGPoint(x: tip.x - cos(angle) * s * 1.5 + cos(angle + .pi / 2) * s, y: tip.y - sin(angle) * s * 1.5 + sin(angle + .pi / 2) * s))
      arrow.addLine(to: CGPoint(x: tip.x - cos(angle) * s * 1.5 - cos(angle + .pi / 2) * s, y: tip.y - sin(angle) * s * 1.5 - sin(angle + .pi / 2) * s))
      arrow.closeSubpath()
      ctx.addPath(arrow)
      ctx.setFillColor(UIColor.black.withAlphaComponent(0.6).cgColor)
      ctx.fillPath()
      Paint.inner(ctx, arrow, offset: CGSize(width: 0, height: 4), blur: 3, color: UIColor.white.withAlphaComponent(0.22))
    }
    // The centre: a dimple pressed into the cross, the same dark gray as the arrows (Kaan, 6 Nov 2026:
    // no red centre).
    let dimple = CGPath(ellipseIn: CGRect(x: c.x - 74, y: c.y - 74, width: 148, height: 148), transform: nil)
    ctx.addPath(dimple)
    ctx.setFillColor(UIColor.black.withAlphaComponent(0.6).cgColor)
    ctx.fillPath()
    Paint.inner(ctx, dimple, offset: CGSize(width: 0, height: 9), blur: 10, color: UIColor.black.withAlphaComponent(0.45))
    Paint.inner(ctx, dimple, offset: CGSize(width: 0, height: 7), blur: 6, color: UIColor.white.withAlphaComponent(0.22))
  }
  /// The four face buttons in their dish.
  private static func buttons(_ ctx: CGContext, _ t: PadTheme) {
    let c = CGPoint(x: 512, y: 524), spread: CGFloat = 214, r: CGFloat = 132
    recess(ctx, CGPath(ellipseIn: CGRect(x: c.x - 410, y: c.y - 410, width: 820, height: 820), transform: nil), t.dish)
    var layout = PadLayout.make(complete: false, twoButtons: false, analog: false)
    let positions = [CGPoint(x: c.x, y: c.y - spread), CGPoint(x: c.x + spread, y: c.y), CGPoint(x: c.x, y: c.y + spread), CGPoint(x: c.x - spread, y: c.y)]
    for (a, b) in [(positions[3], positions[0]), (positions[2], positions[1])] {
      let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), length = hypot(b.x - a.x, b.y - a.y) + r * 2.5
      layout.face = mid
      recess(ctx, layout.pill(mid, length: length, thickness: r * 2.5, angle: atan2(b.y - a.y, b.x - a.x) * 180 / .pi), t.dish.shade(-0.12))
    }
    for (i, p) in positions.enumerated() {
      let color = t.buttons[i], circle = CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2), transform: nil)
      Paint.drop(ctx, circle, offset: CGSize(width: 0, height: 16), blur: 22, color: UIColor.black.withAlphaComponent(0.5))
      Paint.radial(ctx, circle, [color.shade(0.35), color, color.shade(-0.32)], center: CGPoint(x: p.x - r * 0.3, y: p.y - r * 0.35), radius: r * 1.45, locations: [0, 0.45, 1])
      Paint.inner(ctx, circle, offset: CGSize(width: 0, height: -8), blur: 12, color: UIColor.black.withAlphaComponent(0.35))
      let gloss = CGPath(ellipseIn: CGRect(x: p.x - r * 0.62, y: p.y - r * 0.86, width: r * 1.24, height: r * 0.72), transform: nil)
      Paint.linear(ctx, gloss, [UIColor.white.withAlphaComponent(0.6), UIColor.white.withAlphaComponent(0)], from: CGPoint(x: p.x, y: p.y - r * 0.86), to: CGPoint(x: p.x, y: p.y - r * 0.14))
    }
  }
  /// Writes every variant to the app's Documents folder (simulator tooling).
  static func writeAll() {
    guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    for v in Variant.allCases {
      try? render(v).pngData()?.write(to: folder.appendingPathComponent("icon-\(v.rawValue).png"))
    }
  }
}
