import CoreMotion
import UIKit

/// Materials shared by every drawn surface (gamepad, wheel, flight), so each mode reads as the
/// same device: moulded plastic, debossed print, brushed metal, rubber keys, glossy face keys.
enum Kit {
  /// Three recessed dots, lit from bottom to top, wholly outside the LCD glass.
  static func signalDots(_ ctx: CGContext, center: CGPoint, status: ControllerLinkStatus) {
    for i in 0..<3 {
      let lit = i < status.quality, y = center.y + 8 - CGFloat(i) * 8
      let dot = CGPath(ellipseIn: CGRect(x: center.x - 2.6, y: y - 2.6, width: 5.2, height: 5.2), transform: nil)
      let color = UIColor.hex(status.cellular ? "#ff8a3d" : "#4ade80")
      if lit { Paint.drop(ctx, dot, offset: .zero, blur: 5, color: color) }
      Paint.radial(ctx, dot, lit ? [color.shade(0.5), color] : [.hex("#3a3a40"), .hex("#1d1d22")], center: CGPoint(x: center.x - 0.8, y: y - 1), radius: 5)
    }
  }

  static func dashHits(_ centers: [CGPoint], scale: CGFloat, canvas: CGSize) -> [CGRect] {
    let sizes: [CGSize] = [CGSize(width:40,height:40),CGSize(width:60,height:24),CGSize(width:60,height:24),CGSize(width:40,height:40)]
    return ControllerGeometry.touchRects(zip(centers,sizes).map { c,s in CGRect(x:c.x-s.width/2,y:c.y-s.height/2,width:s.width,height:s.height) },minimum:44/max(scale,0.001),bounds:CGRect(origin:.zero,size:canvas))
  }
  /// A moulded well. Clear or smoked plastic shows the shell through it, never the finish's
  /// light, which runs beneath every fitting: `shell` paints the plastic into the well first.
  /// The whole well is then one group that meets the body along a single antialiased edge
  /// (painting each layer through the same clip would harden and darken that edge).
  static func recess(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, depth: CGFloat = 1, lift: CGFloat = 0.18, unit: CGFloat = 1, shell: ((CGContext) -> Void)? = nil) {
    let b = path.boundingBoxOfPath, backed = color.cgColor.alpha < 1 && shell != nil
    if backed, let shell {
      let box = b.insetBy(dx: -2, dy: -2)
      ctx.saveGState()
      ctx.addPath(path)
      ctx.clip()
      ctx.beginTransparencyLayer(in: box, auxiliaryInfo: nil)
      ctx.setFillColor(UIColor.black.cgColor)
      ctx.fill(box)
      shell(ctx)
      ctx.drawLinearGradient(Paint.gradient([color.shade(-0.1 * depth), color, color.shade(0.06 * depth)]), start: CGPoint(x: 0, y: b.minY), end: CGPoint(x: 0, y: b.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    } else {
      Paint.linear(ctx, path, [color.shade(-0.1 * depth), color, color.shade(0.06 * depth)], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY))
    }
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 5 * depth * unit), blur: 7 * depth * unit, color: UIColor.black.withAlphaComponent(0.42), keep: true)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -3 * depth * unit), blur: 4 * unit, color: UIColor.white.withAlphaComponent(lift), keep: true)
    if backed {
      ctx.endTransparencyLayer()
      ctx.restoreGState()
    }
  }
  /// Inner shadow for a ring (an outline whose hole is a second sub-path): light or shade falls
  /// in from both edges and the hole stays untouched.
  static func innerRing(_ ctx: CGContext, _ path: CGPath, offset: CGSize, blur: CGFloat, color: UIColor) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip(using: .evenOdd)
    let box = path.boundingBoxOfPath.insetBy(dx: -blur * 4 - abs(offset.width) * 2, dy: -blur * 4 - abs(offset.height) * 2)
    ctx.setShadow(offset: offset, blur: blur, color: color.cgColor)
    ctx.addRect(box)
    ctx.addPath(path)
    ctx.setFillColor(UIColor.black.cgColor)
    ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
  }
  /// Print pressed into the surface: a light catch below, the ink, a soft inner shadow.
  static func deboss(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, light: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: 1.2)
    ctx.addPath(path)
    ctx.setFillColor(UIColor.white.withAlphaComponent(light ? 0.5 : 0.1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 1), blur: 1, color: UIColor.black.withAlphaComponent(0.45))
  }
  static func grain(_ ctx: CGContext, _ path: CGPath, seed start: UInt32 = 7, count: Int = 2200, alpha: CGFloat = 0.035, evenOdd: Bool = false) {
    // The dots never change for an outline: where they fall is kept (see `Paint.Kept`), and a
    // repaint (another finish) lays the two colours through it, light first, as below.
    let numbers: [CGFloat] = [CGFloat(start), CGFloat(count), evenOdd ? 1 : 0]
    func dots(_ light: Bool) -> (CGContext) -> Void {
      { c in
        c.addPath(path); c.clip(using: evenOdd ? .evenOdd : .winding)
        let dots = grainDots(path.boundingBoxOfPath, seed: start, count: count)
        c.addPath(light ? dots.white : dots.black); c.setFillColor(UIColor.white.cgColor); c.fillPath()
      }
    }
    if let light = Paint.Kept.coverage(ctx, "grain-light", [path], numbers, dots(true)),
      let dark = Paint.Kept.coverage(ctx, "grain-dark", [path], numbers, dots(false)) {
      light.lay(UIColor.white.withAlphaComponent(alpha), on: ctx)
      dark.lay(UIColor.black.withAlphaComponent(alpha), on: ctx)
      return
    }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip(using: evenOdd ? .evenOdd : .winding)
    // The same dots as ever, gathered into one fill per colour (where two dots of a colour
    // overlap, the overlap is no longer darkened twice: a 3.5 % dot, a few pixels a body).
    let dots = grainDots(path.boundingBoxOfPath, seed: start, count: count)
    for (dots, color) in [(dots.white, UIColor.white), (dots.black, UIColor.black)] {
      ctx.addPath(dots)
      ctx.setFillColor(color.withAlphaComponent(alpha).cgColor)
      ctx.fillPath()
    }
    ctx.restoreGState()
  }
  /// The grain's dots in a box: light and dark ones, from the same seeded sequence as always.
  static func grainDots(_ b: CGRect, seed start: UInt32, count: Int) -> (white: CGPath, black: CGPath) {
    var seed = start
    let white = CGMutablePath(), black = CGMutablePath()
    for _ in 0..<count {
      seed = seed &* 1_664_525 &+ 1_013_904_223
      let x = b.minX + CGFloat(seed % 10_000) / 10_000 * b.width
      seed = seed &* 1_664_525 &+ 1_013_904_223
      let y = b.minY + CGFloat(seed % 10_000) / 10_000 * b.height
      (seed % 2 == 0 ? white : black).addEllipse(in: CGRect(x: x, y: y, width: 1.4, height: 1.4))
    }
    return (white, black)
  }
  /// The moulded body material of a theme (the pad's plastic) on any outline.
  /// The moulded body material of a theme on any outline. Its rim light and drop shadow fall
  /// everywhere around it, or with `under` only on those parts (none for an empty list): hardware
  /// standing on the black screen shades only its own modules, never the screen, which is where
  /// its glow is. A pattern leaves out the places in `plain`.
  static func body(_ ctx: CGContext, _ path: CGPath, _ t: PadTheme, under: [CGPath]? = nil, plain: [CGPath] = []) {
    let b = path.boundingBoxOfPath
    let on = under.flatMap { parts in parts.first.map { first in parts.dropFirst().reduce(first) { $0.union($1) } } }
    if under == nil || on != nil {
      Paint.drop(ctx, path, offset: .zero, blur: 18, color: t.rimLight.withAlphaComponent(t.materialFX == .none ? 0.10 : 0.26), on: on)
      Paint.drop(ctx, path, offset: CGSize(width: 0, height: 8), blur: 14, color: UIColor.black.withAlphaComponent(0.6), on: on)
    }
    Paint.linear(ctx, path, [t.bodyTop, t.bodyTop.mix(t.bodyBottom, 0.55), t.bodyBottom], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY), locations: [0, 0.55, 1])
    Paint.radial(ctx, path, [UIColor.white.withAlphaComponent((t.materialFX == .none ? 0.2 : 0.09) * (t.matte ? LookColour.matteHighlight : 1)), .clear], center: CGPoint(x: b.midX, y: b.minY + b.height * 0.15), radius: max(b.width, b.height) * 0.6)
    LookMaterial.paint(ctx,path,t,plain:plain)
    grain(ctx, path)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 4), blur: 5, color: t.matte ? t.rimLight.withAlphaComponent(t.rimLight.cgColor.alpha * LookColour.matteEdge) : t.rimLight, keep: true)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -5), blur: 9, color: UIColor.black.withAlphaComponent(0.32), keep: true)
    // The light rim, where a dark shell would meet the glow (LookColour).
    LookColour.paintRim(ctx, [path], t, top: b.minY, bottom: b.maxY)
  }
  /// The dash (wheel and flight): one moulded glareshield with rounded wing ends and a raised
  /// hood in the middle, all inside the screen. The browser controller traces the same outline.
  static func dashPath(hood h: CGRect, wings w: CGRect, radius r: CGFloat = 20) -> CGPath {
    let hr: CGFloat = 24, bottom = w.maxY, p = CGMutablePath()
    p.move(to: CGPoint(x: w.minX + r, y: w.minY))
    p.addLine(to: CGPoint(x: h.minX - 12, y: w.minY))
    p.addCurve(to: CGPoint(x: h.minX + hr, y: h.minY), control1: CGPoint(x: h.minX, y: w.minY), control2: CGPoint(x: h.minX, y: h.minY))
    p.addLine(to: CGPoint(x: h.maxX - hr, y: h.minY))
    p.addCurve(to: CGPoint(x: h.maxX + 12, y: w.minY), control1: CGPoint(x: h.maxX, y: h.minY), control2: CGPoint(x: h.maxX, y: w.minY))
    p.addLine(to: CGPoint(x: w.maxX - r, y: w.minY))
    p.addArc(center: CGPoint(x: w.maxX - r, y: w.minY + r), radius: r, startAngle: -.pi / 2, endAngle: 0, clockwise: false)
    p.addLine(to: CGPoint(x: w.maxX, y: bottom - r))
    p.addArc(center: CGPoint(x: w.maxX - r, y: bottom - r), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false)
    p.addLine(to: CGPoint(x: h.maxX + 12, y: bottom))
    p.addCurve(to: CGPoint(x: h.maxX - hr, y: h.maxY), control1: CGPoint(x: h.maxX, y: bottom), control2: CGPoint(x: h.maxX, y: h.maxY))
    p.addLine(to: CGPoint(x: h.minX + hr, y: h.maxY))
    p.addCurve(to: CGPoint(x: h.minX - 12, y: bottom), control1: CGPoint(x: h.minX, y: h.maxY), control2: CGPoint(x: h.minX, y: bottom))
    p.addLine(to: CGPoint(x: w.minX + r, y: bottom))
    p.addArc(center: CGPoint(x: w.minX + r, y: bottom - r), radius: r, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
    p.addLine(to: CGPoint(x: w.minX, y: w.minY + r))
    p.addArc(center: CGPoint(x: w.minX + r, y: w.minY + r), radius: r, startAngle: .pi, endAngle: .pi * 1.5, clockwise: false)
    p.closeSubpath()
    return p
  }
  /// A side console: a rounded slab inside the screen. Where its inner top corner would meet the
  /// dash's hood it steps down around the hood, eight units clear (`mirror` for the right one).
  static func podPath(_ b: CGRect, mirror: Bool, canvasWidth W: CGFloat, hood: CGRect, radius r: CGFloat = 30) -> CGPath {
    let k: CGFloat = 0.5522847498307936
    let outer = mirror ? W - b.maxX : b.minX, inner = outer + b.width, top = b.minY, bottom = b.maxY
    let cut = hood.minX - 8, low = hood.maxY + 8
    if inner <= cut || top >= low { return CGPath(roundedRect: b, cornerWidth: r, cornerHeight: r, transform: nil) }
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: mirror ? W - x : x, y: y) }
    let cr = min(20, (cut - outer) / 2, (low - top) / 2), p = CGMutablePath()
    p.move(to: pt(outer + r, top))
    p.addLine(to: pt(cut - cr, top))
    p.addCurve(to: pt(cut, top + cr), control1: pt(cut - cr + k * cr, top), control2: pt(cut, top + cr - k * cr))
    p.addLine(to: pt(cut, low - 8))
    p.addCurve(to: pt(inner, low + cr), control1: pt(cut, low), control2: pt(inner, low))
    p.addLine(to: pt(inner, bottom - r))
    p.addCurve(to: pt(inner - r, bottom), control1: pt(inner, bottom - r + k * r), control2: pt(inner - r + k * r, bottom))
    p.addLine(to: pt(outer + r, bottom))
    p.addCurve(to: pt(outer, bottom - r), control1: pt(outer + r - k * r, bottom), control2: pt(outer, bottom - r + k * r))
    p.addLine(to: pt(outer, top + r))
    p.addCurve(to: pt(outer + r, top), control1: pt(outer, top + r - k * r), control2: pt(outer + r - k * r, top))
    p.closeSubpath()
    return p
  }
  /// The Dynamic Island's socket (custom surfaces, whose panel fills the screen; the gamepad,
  /// wheel and flight sit inside the screen, clear of the island): on island iPhones the shell opens around the island like a
  /// smoked infrared window let into the side of the controller, so the island reads as part of
  /// the device. Drawn only where an island is (never on notched or square phones).
  static func islandSocket(_ ctx: CGContext, _ island: CGRect, canvas: CGSize) {
    let left = island.midX < canvas.width / 2, air: CGFloat = 9
    let r = island.insetBy(dx: -air, dy: -air - 8)
    let open = left ? CGRect(x: -40, y: r.minY, width: r.maxX + 40, height: r.height) : CGRect(x: r.minX, y: r.minY, width: canvas.width + 40 - r.minX, height: r.height)
    let socket = CGPath(roundedRect: open, cornerWidth: 26, cornerHeight: 26, transform: nil)
    // The lip: lit along its lower edge, shaded above, like a cut in moulded plastic.
    Paint.drop(ctx, socket, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(0.45))
    Paint.drop(ctx, socket, offset: CGSize(width: 0, height: -2), blur: 3, color: UIColor.black.withAlphaComponent(0.35))
    // Smoked glass, almost black, so the island itself disappears into it.
    Paint.linear(ctx, socket, [UIColor.hex("#2a161c"), UIColor.hex("#12080b"), UIColor.hex("#050304")], from: CGPoint(x: 0, y: open.minY), to: CGPoint(x: 0, y: open.maxY), locations: [0, 0.45, 1])
    Paint.inner(ctx, socket, offset: CGSize(width: 0, height: 5), blur: 7, color: UIColor.black.withAlphaComponent(0.85))
    // A soft reflection across the glass and a fine highlight on the inner rim.
    ctx.saveGState()
    ctx.addPath(socket)
    ctx.clip()
    let band = CGMutablePath(), x0 = left ? 0 : open.minX, w = open.width - (left ? 40 : 40)
    band.move(to: CGPoint(x: x0 + w * 0.15, y: open.minY))
    band.addLine(to: CGPoint(x: x0 + w * 0.55, y: open.minY))
    band.addLine(to: CGPoint(x: x0 + w * 0.25, y: open.maxY))
    band.addLine(to: CGPoint(x: x0 - w * 0.15, y: open.maxY))
    band.closeSubpath()
    ctx.addPath(band)
    ctx.setFillColor(UIColor.white.withAlphaComponent(0.05).cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    Paint.inner(ctx, socket, offset: CGSize(width: 0, height: -1.5), blur: 1.5, color: UIColor.white.withAlphaComponent(0.22))
  }
  // MARK: The parts the wheel and the flight stick share with the gamepad

  static func crossPath(center c: CGPoint, arm a: CGFloat) -> CGPath {
    let h = a * 0.355, k = h * 0.32, p = CGMutablePath()
    let pts: [CGPoint] = [
      CGPoint(x: -h, y: -a), CGPoint(x: h, y: -a), CGPoint(x: h, y: -h), CGPoint(x: a, y: -h), CGPoint(x: a, y: h), CGPoint(x: h, y: h),
      CGPoint(x: h, y: a), CGPoint(x: -h, y: a), CGPoint(x: -h, y: h), CGPoint(x: -a, y: h), CGPoint(x: -a, y: -h), CGPoint(x: -h, y: -h),
    ].map { CGPoint(x: c.x + $0.x, y: c.y + $0.y) }
    p.move(to: CGPoint(x: (pts[11].x + pts[0].x) / 2, y: (pts[11].y + pts[0].y) / 2))
    for i in 0..<12 { p.addArc(tangent1End: pts[i], tangent2End: pts[(i + 1) % 12], radius: [2, 5, 8, 11].contains(i) ? k * 0.8 : k) }
    p.closeSubpath()
    return p
  }
  /// The gamepad's D-pad on another surface: the same cross, arrows and held light.
  static func cross(_ ctx: CGContext, center c: CGPoint, arm a: CGFloat, theme: PadTheme, dirs: Set<Int>) {
    let path = crossPath(center: c, arm: a), d = theme.dpad
    let shift = CGPoint(x: (dirs.contains(15) ? 3.5 : 0) - (dirs.contains(14) ? 3.5 : 0), y: (dirs.contains(13) ? 3.5 : 0) - (dirs.contains(12) ? 3.5 : 0))
    Paint.drop(ctx, path, offset: CGSize(width: shift.x * 0.6, height: 5 + shift.y * 0.6), blur: dirs.isEmpty ? 7 : 5, color: UIColor.black.withAlphaComponent(0.55))
    Paint.linear(ctx, path, [d.shade(0.9), d.shade(0.2), d], from: CGPoint(x: c.x, y: c.y - a), to: CGPoint(x: c.x, y: c.y + a), locations: [0, 0.35, 1])
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(0.28), keep: true)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -2.5), blur: 4, color: UIColor.black.withAlphaComponent(0.55), keep: true)
    for (i, angle) in [(12, -CGFloat.pi / 2), (13, CGFloat.pi / 2), (14, CGFloat.pi), (15, 0)] where dirs.contains(i) {
      Paint.radial(ctx, path, [UIColor.black.withAlphaComponent(0.6), .clear], center: CGPoint(x: c.x + cos(angle) * a, y: c.y + sin(angle) * a), radius: a * 0.95)
    }
    lookRim(ctx, path, theme.dpadRim)
    for (i, x, y) in [(12, CGFloat(0), CGFloat(-1)), (13, 0, 1), (14, -1, 0), (15, 1, 0)] where dirs.contains(i) {
      let h = a * 0.355 + 1, near = min(x, 0) * (a + 1) - abs(y) * h, top = min(y, 0) * (a + 1) - abs(x) * h
      ctx.saveGState()
      ctx.clip(to: CGRect(x: c.x + near, y: c.y + top, width: abs(x) * (a + 1) + abs(y) * h * 2, height: abs(y) * (a + 1) + abs(x) * h * 2))
      heldLight(ctx, path, d, fade: (CGPoint(x: c.x + x * a * 0.18, y: c.y + y * a * 0.18), CGPoint(x: c.x + x * a * 0.5, y: c.y + y * a * 0.5)))
      ctx.restoreGState()
    }
    let dimple = CGPath(ellipseIn: CGRect(x: c.x - a * 0.26, y: c.y - a * 0.26, width: a * 0.52, height: a * 0.52), transform: nil)
    Paint.radial(ctx, dimple, [d.shade(-0.4), d.shade(0.35)], center: CGPoint(x: c.x, y: c.y - a * 0.06), radius: a * 0.3)
    Paint.inner(ctx, dimple, offset: CGSize(width: 0, height: 2), blur: 3, color: UIColor.black.withAlphaComponent(0.6), keep: true)
    for angle in [-CGFloat.pi / 2, .pi / 2, .pi, 0] {
      let arrow = triangle(CGPoint(x: c.x + cos(angle) * a * 0.8, y: c.y + sin(angle) * a * 0.8), angle: angle, size: a * 0.11)
      ctx.addPath(arrow)
      ctx.setFillColor(UIColor.black.withAlphaComponent(0.55).cgColor)
      ctx.fillPath()
      Paint.inner(ctx, arrow, offset: CGSize(width: 0, height: 1), blur: 1, color: UIColor.white.withAlphaComponent(0.25), keep: true)
    }
  }
  /// A small arrow whose point is at `tip`.
  static func triangle(_ tip: CGPoint, angle: CGFloat, size s: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: tip)
    p.addLine(to: CGPoint(x: tip.x - cos(angle) * s * 1.6 + cos(angle + .pi / 2) * s, y: tip.y - sin(angle) * s * 1.6 + sin(angle + .pi / 2) * s))
    p.addLine(to: CGPoint(x: tip.x - cos(angle) * s * 1.6 - cos(angle + .pi / 2) * s, y: tip.y - sin(angle) * s * 1.6 - sin(angle + .pi / 2) * s))
    p.closeSubpath()
    return p
  }
  /// The two grooves under four buttons, as in the gamepad's dish.
  static func grooves(_ north: CGPoint, _ east: CGPoint, _ south: CGPoint, _ west: CGPoint, radius r: CGFloat) -> [CGPath] {
    [(west, north), (south, east)].map { a, b in
      let length = hypot(b.x - a.x, b.y - a.y) + r * 2.5, thick = r * 2.5
      var t = CGAffineTransform(translationX: (a.x + b.x) / 2, y: (a.y + b.y) / 2).rotated(by: atan2(b.y - a.y, b.x - a.x))
      return CGPath(roundedRect: CGRect(x: -length / 2, y: -thick / 2, width: length, height: thick), cornerWidth: thick / 2, cornerHeight: thick / 2, transform: &t)
    }
  }
  /// L and R on the wheel and the flight stick: a metal key at each end of the dash, under the
  /// index fingers, where the gamepad has its shoulder keys. `mark` paints beside the letter.
  static func endKey(_ ctx: CGContext, _ rect: CGRect, letter: String, left: Bool, down: Bool, theme: PadTheme, mark: (CGContext, CGPoint) -> Void) {
    ctx.saveGState()
    if down { ctx.translateBy(x: 0, y: 2) }
    let path = CGPath(roundedRect: rect, cornerWidth: 15, cornerHeight: 15, transform: nil)
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: down ? 1 : 4), blur: down ? 2 : 6, color: UIColor.black.withAlphaComponent(0.6))
    metal(ctx, path, base: theme.controlFX == .none ? .hex("#33333b") : theme.bumper.mix(.black, 0.3), angle: 0)
    if down { heldLight(ctx, path, theme.bumper) }
    let ink = UIColor.white.withAlphaComponent(0.92)
    // A short key (the closed Duo) keeps the letter and its mark the same share apart.
    let apart = min(1, rect.width / 122)
    let word = Paint.glyphs(letter, font: Paint.rounded(30, .heavy), center: CGPoint(x: rect.midX + (left ? -21 : 21) * apart, y: rect.midY + 0.5))
    ctx.addPath(word); ctx.setFillColor(ink.cgColor); ctx.fillPath()
    ctx.setFillColor(ink.withAlphaComponent(0.62).cgColor)
    ctx.setStrokeColor(ink.withAlphaComponent(0.62).cgColor)
    mark(ctx, CGPoint(x: rect.midX + (left ? 23 : -23) * apart, y: rect.midY))
    ctx.restoreGState()
  }
  /// The light behind a lever that stays: chevrons from the bottom up to its level. `off` is a
  /// level that is kept but not sent now (the brake is down).
  static func chevrons(_ ctx: CGContext, _ rect: CGRect, level: CGFloat, off: Bool, count: Int = 9, tone: UIColor = .hex("#3ee86b"), top: UIColor = .hex("#ffb52e")) {
    let step = rect.height / CGFloat(count), w = min(24, rect.width / 2 - 8)
    for i in 0..<count {
      let y = rect.maxY - (CGFloat(i) + 0.5) * step, lit = CGFloat(i) + 0.5 < level * CGFloat(count)
      let c = i >= count - 2 ? top : tone, p = CGMutablePath()
      p.move(to: CGPoint(x: rect.midX - w, y: y + 7)); p.addLine(to: CGPoint(x: rect.midX, y: y - 6)); p.addLine(to: CGPoint(x: rect.midX + w, y: y + 7))
      ctx.saveGState()
      ctx.setLineWidth(7); ctx.setLineCap(.round); ctx.setLineJoin(.round)
      if lit && !off { ctx.setShadow(offset: .zero, blur: 9, color: c.cgColor) }
      ctx.setStrokeColor((lit ? (off ? c.mix(.black, 0.55) : c) : UIColor.white.withAlphaComponent(0.09)).cgColor)
      ctx.addPath(p); ctx.strokePath()
      ctx.restoreGState()
    }
  }
  /// The dark well a wheel or an instrument sits in, behind the consoles.
  static func cockpit(_ ctx: CGContext, _ rect: CGRect, _ t: PadTheme) {
    let path = CGPath(rect: rect.insetBy(dx: -4, dy: -4), transform: nil)
    let base = t.materialFX == .none ? UIColor.hex("#2d2c33") : t.bodyBottom.mix(.black, 0.62)
    Paint.linear(ctx, path, [base.shade(0.16), base, base.shade(-0.4)], from: CGPoint(x: 0, y: rect.minY), to: CGPoint(x: 0, y: rect.maxY), locations: [0, 0.45, 1])
    grain(ctx, path, seed: 11, count: 1800, alpha: 0.05)
  }
  static func circuit(_ ctx: CGContext, _ path: CGPath) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let b = path.boundingBoxOfPath
    ctx.setStrokeColor(UIColor.hex("#bfe8ff").withAlphaComponent(0.16).cgColor)
    ctx.setLineWidth(2)
    var seed: UInt32 = 5
    func next(_ n: UInt32) -> CGFloat { seed = seed &* 1_103_515_245 &+ 12345; return CGFloat(seed % max(n, 1)) }
    for _ in 0..<Int(max(8, b.width * b.height / 9000)) {
      var p = CGPoint(x: b.minX + next(UInt32(b.width)), y: b.minY + next(UInt32(b.height)))
      ctx.move(to: p)
      for _ in 0..<3 {
        p = next(2) == 0 ? CGPoint(x: p.x + next(110) - 55, y: p.y) : CGPoint(x: p.x, y: p.y + next(80) - 40)
        ctx.addLine(to: p)
      }
      ctx.strokePath()
      ctx.setFillColor(UIColor.hex("#bfe8ff").withAlphaComponent(0.22).cgColor)
      ctx.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
    }
    ctx.restoreGState()
  }
  /// Brushed metal: a cool gradient with fine streaks along `angle` (degrees).
  static func metal(_ ctx: CGContext, _ path: CGPath, base: UIColor, angle: CGFloat = 0) {
    let b = path.boundingBoxOfPath
    Paint.linear(ctx, path, [base.shade(0.32), base.shade(0.05), base.shade(-0.22), base.shade(0.12)], from: CGPoint(x: b.minX, y: b.minY), to: CGPoint(x: b.minX, y: b.maxY), locations: [0, 0.35, 0.7, 1])
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let c = CGPoint(x: b.midX, y: b.midY), a = angle * .pi / 180, span = hypot(b.width, b.height)
    let dir = CGPoint(x: cos(a), y: sin(a)), normal = CGPoint(x: -sin(a), y: cos(a))
    var seed: UInt32 = 11
    var k = -span / 2
    while k < span / 2 {
      seed = seed &* 1_664_525 &+ 1_013_904_223
      let o = CGPoint(x: c.x + normal.x * k, y: c.y + normal.y * k)
      ctx.move(to: CGPoint(x: o.x - dir.x * span, y: o.y - dir.y * span))
      ctx.addLine(to: CGPoint(x: o.x + dir.x * span, y: o.y + dir.y * span))
      ctx.setStrokeColor((seed % 3 == 0 ? UIColor.white : UIColor.black).withAlphaComponent(0.06).cgColor)
      ctx.setLineWidth(0.8)
      ctx.strokePath()
      k += 2.2
    }
    ctx.restoreGState()
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(0.45))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -2), blur: 3, color: UIColor.black.withAlphaComponent(0.4))
  }
  /// A rubber key (Start, Menu): soft gradient that sinks when pressed.
  /// SCAN QR's lime, the key every controller shows before a game is joined.
  static let scanLime = UIColor.hex("#8fd14f")
  /// SCAN QR's cap, over its lime rubber (Kaan, 18 Dec 2026: the scan key on the controller, more
  /// noticeable): a QR viewfinder (four corners and three finder squares) moulded in along the
  /// key's lean. The light is the ring round its well, not a glow on the cap.
  static func scanCap(_ ctx: CGContext, _ path: CGPath, center c: CGPoint, thickness: CGFloat, angle: CGFloat, down: Bool) {
    let s = thickness * 0.3, k = s * 0.62, mark = CGMutablePath()
    for (sx, sy) in [(CGFloat(-1), CGFloat(-1)), (1, -1), (1, 1), (-1, 1)] {
      let x = sx * s, y = sy * s
      mark.move(to: CGPoint(x: x, y: y - sy * k)); mark.addLine(to: CGPoint(x: x, y: y)); mark.addLine(to: CGPoint(x: x - sx * k, y: y))
    }
    let dots = CGMutablePath(), d = s * 0.42
    for (x, y) in [(-s * 0.55, -s * 0.55), (s * 0.55 - d, -s * 0.55), (-s * 0.55, s * 0.55 - d)] { dots.addRect(CGRect(x: x, y: y, width: d, height: d)) }
    dots.addRect(CGRect(x: s * 0.2, y: s * 0.2, width: d * 0.7, height: d * 0.7))
    var t = CGAffineTransform(translationX: c.x, y: c.y + (down ? 1 : 0)).rotated(by: angle * .pi / 180)
    let ink = UIColor.hex("#1d3a0b").withAlphaComponent(0.88)
    ctx.saveGState()
    if let placed = mark.copy(using: &t) {
      ctx.addPath(placed); ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(max(1.6, s * 0.26)); ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
    }
    if let placed = dots.copy(using: &t) { ctx.addPath(placed); ctx.setFillColor(ink.cgColor); ctx.fillPath() }
    ctx.restoreGState()
  }
  /// The lime light that breathes round SCAN QR's well before a game, the one light on the
  /// controller to follow (steady with Reduce Motion): a thin light pipe set in the shell with a
  /// short glow, so the name printed under the key stays clear of it. `path` is its centre line in
  /// design units: the key's outline 3 units out. `glow` is the glow's reach in units past the pipe
  /// (shorter where the name had to come closer: `PadLayout.scanGlow`).
  @MainActor static func scanRing(_ path: CGPath, mapping: CGAffineTransform, unit: CGFloat, glow: CGFloat = 3.5, practice: Bool = false) -> CAShapeLayer {
    var t = mapping
    let ring = CAShapeLayer()
    ring.path = path.copy(using: &t)
    ring.fillColor = UIColor.clear.cgColor
    ring.strokeColor = UIColor.hex(practice ? "#ffbb74" : "#c4ff7a").cgColor
    ring.lineWidth = 2 * unit
    ring.shadowColor = UIColor.hex(practice ? "#e9893a" : "#8dff3a").cgColor
    ring.shadowOpacity = 1
    ring.shadowRadius = glow * unit
    ring.shadowOffset = .zero
    ring.opacity = practice ? 0.425 : 0.85
    if !UIAccessibility.isReduceMotionEnabled {
      let breathe = CABasicAnimation(keyPath: "opacity")
      breathe.fromValue = practice ? 0.15 : 0.3; breathe.toValue = practice ? 0.5 : 1
      breathe.duration = practice ? 1.5 : 1.1; breathe.autoreverses = true; breathe.repeatCount = .infinity
      breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      ring.keep(breathe, forKey: "attract")
    }
    return ring
  }
  /// A rubber key on the dash, set in its well: a short contact shadow as on the gamepad's centre
  /// keys, not a float above the plastic (Kaan, 18 Dec 2026).
  static func rubber(_ ctx: CGContext, _ path: CGPath, base: UIColor, down: Bool) {
    let b = path.boundingBoxOfPath, c = down ? base.shade(-0.2) : base
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: down ? 0.5 : 1.5), blur: down ? 1.5 : 2.5, color: UIColor.black.withAlphaComponent(0.45))
    Paint.linear(ctx, path, [c.shade(0.3), c, c.shade(-0.2)], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(down ? 0.1 : 0.35))
    if down { heldLight(ctx, path, base) }
  }
  /// The mark on a red key that leaves: BACK turns round, DISCONNECT switches off. Never an X,
  /// which is a button on a controller (Kaan, 31 Dec 2026).
  static func leaveMark(_ ctx: CGContext, center: CGPoint, size s: CGFloat, disconnects: Bool, down: Bool) {
    let c = CGPoint(x: center.x, y: center.y + (down ? 1 : 0)), p = CGMutablePath()
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * s, y: c.y + y * s) }
    if disconnects {
      p.addArc(center: at(0, 0.08), radius: s * 0.88, startAngle: -.pi * 0.27, endAngle: .pi * 1.27, clockwise: false)
      p.move(to: at(0, -1)); p.addLine(to: at(0, -0.12))
    } else {
      p.move(to: at(-0.4, -0.95)); p.addLine(to: at(-0.95, -0.4)); p.addLine(to: at(-0.4, 0.15))
      p.move(to: at(-0.95, -0.4)); p.addLine(to: at(0.4, -0.4))
      p.addArc(center: at(0.4, 0.18), radius: s * 0.58, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
      p.addLine(to: at(-0.25, 0.76))
    }
    ctx.addPath(p)
    ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
    ctx.setLineWidth(s * 0.42)
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.strokePath()
  }
  static func gear(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat, color: UIColor) {
    let gear = CGMutablePath(), teeth = 8, outer = r * 0.62, inner = r * 0.46
    for i in 0..<(teeth * 2) {
      let a = CGFloat(i) * .pi / CGFloat(teeth) - .pi / 2, rr = i % 2 == 0 ? outer : inner
      let a1 = a - .pi / CGFloat(teeth) * 0.36, a2 = a + .pi / CGFloat(teeth) * 0.36
      let p1 = CGPoint(x: c.x + cos(a1) * rr, y: c.y + sin(a1) * rr), p2 = CGPoint(x: c.x + cos(a2) * rr, y: c.y + sin(a2) * rr)
      if i == 0 { gear.move(to: p1) } else { gear.addLine(to: p1) }
      gear.addLine(to: p2)
    }
    gear.closeSubpath()
    gear.addEllipse(in: CGRect(x: c.x - r * 0.2, y: c.y - r * 0.2, width: r * 0.4, height: r * 0.4))
    ctx.addPath(gear)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath(using: .evenOdd)
  }
  /// A glossy face key with its letter, word or shape optically centred (the pad's buttons, anywhere).
  static func faceKey(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat, color: UIColor, legend: FaceLegend, labelColor: UIColor, down: Bool, neon: Bool, mixed: Bool = false, rim: UIColor? = nil, legendHidden: Bool = false) {
    let circle = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
    Paint.drop(ctx, circle, offset: CGSize(width: 0, height: down ? 1 : 6), blur: down ? 2 : 8, color: UIColor.black.withAlphaComponent(0.55))
    ctx.saveGState()
    ctx.translateBy(x: 0, y: down ? 4 : 0)
    if mixed { ctx.addPath(circle);ctx.setFillColor(color.cgColor);ctx.fillPath() } else if neon {
      Paint.radial(ctx, circle, [color.withAlphaComponent(down ? 0.65 : 0.22), UIColor.hex("#0b0b10")], center: c, radius: r)
      ctx.addPath(circle)
      ctx.setStrokeColor(color.cgColor)
      ctx.setLineWidth(r * 0.09)
      ctx.setShadow(offset: .zero, blur: down ? 18 : 9, color: color.cgColor)
      ctx.strokePath()
      ctx.setShadow(offset: .zero, blur: 0, color: nil)
    } else {
      let base = down ? color.shade(-0.24) : color
      Paint.radial(ctx, circle, [base.shade(down ? 0.12 : 0.35), base, base.shade(-0.3)], center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.35), radius: r * 1.45, locations: [0, 0.45, 1])
      Paint.inner(ctx, circle, offset: CGSize(width: 0, height: -3), blur: 5, color: UIColor.black.withAlphaComponent(0.35))
      if down { Paint.inner(ctx, circle, offset: CGSize(width: 0, height: 5), blur: 7, color: UIColor.black.withAlphaComponent(0.45)) }
      ctx.addPath(circle)
      ctx.setStrokeColor(base.shade(-0.45).withAlphaComponent(0.8).cgColor)
      ctx.setLineWidth(1.6)
      ctx.strokePath()
      let gloss = CGPath(ellipseIn: CGRect(x: c.x - r * 0.62, y: c.y - r * 0.86, width: r * 1.24, height: r * 0.72), transform: nil)
      Paint.linear(ctx, gloss, [UIColor.white.withAlphaComponent(down ? 0.25 : 0.55), UIColor.white.withAlphaComponent(0)], from: CGPoint(x: c.x, y: c.y - r * 0.86), to: CGPoint(x: c.x, y: c.y - r * 0.14))
    }
    lookRim(ctx,circle,rim)
    // The held light is part of the cap, so a test that hides the legend still sees it.
    if down { heldLight(ctx, circle, color) }
    if legendHidden { ctx.restoreGState(); return }
    let letter: CGPath
    switch legend {
    case .text(let word) where legend.isWord: letter = Paint.keyName(word, font: Paint.rounded(r * (word.count > 4 ? 0.5 : 0.62), .heavy), center: c, radius: r)
    case .text(let label): letter = Paint.glyphs(label, font: Paint.rounded(r * (label.count > 1 ? 0.62 : 1.02), .heavy), center: c, fit: r * 1.7)
    // A shape takes a single letter's place, at that letter's size and stem weight.
    case .shape(let shape): letter = FaceShapePath.outline(shape, center: c, letterFont: Paint.rounded(r * 1.02, .heavy))
    }
    ctx.addPath(letter)
    ctx.setFillColor((neon ? UIColor.white : labelColor).withAlphaComponent(mixed ? 1 : 0.94).cgColor)
    if neon { ctx.setShadow(offset: .zero, blur: 6, color: color.cgColor) }
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    if !mixed { Paint.inner(ctx, letter, offset: CGSize(width: 0, height: 1.2), blur: 1, color: UIColor.black.withAlphaComponent(0.35)) }
    ctx.restoreGState()
  }
  /// The tones of a held key in its own colour: `glow` is screened over the pressed face,
  /// lifting it without washing it out (a dark key, the D-pad or a stick, still comes up
  /// clearly lighter); `rim` is the bright band just inside the edge; `line` is the dark
  /// hairline behind that band, stronger the paler the key (`pale`, 0...1), because a white
  /// key cannot get any brighter.
  static func heldTones(_ base: UIColor) -> (glow: UIColor, rim: UIColor, line: UIColor, pale: CGFloat) {
    let pale = CGFloat(max(0, min(1, (LookContrast.luminance(base.withAlphaComponent(1)) - 0.5) / 0.4)))
    return (base.mix(.white, 0.25).mix(.black, 0.4).withAlphaComponent(1), base.mix(.white, 0.68).withAlphaComponent(1), UIColor.black.withAlphaComponent(0.3 + 0.3 * pale), pale)
  }
  /// The widths of the held rim and of its hairline, for a key `size` across its narrow side.
  static func heldBands(_ size: CGFloat, pale: CGFloat) -> (rim: CGFloat, line: CGFloat) {
    (max(1.8, min(4, size * 0.045)), 1.2 + pale)
  }
  /// `color` with `glow` screened over it (what `heldLight` does to a face, for layers that
  /// state their colours instead of drawing).
  static func screened(_ color: UIColor, _ glow: UIColor) -> UIColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0, gr: CGFloat = 0, gg: CGFloat = 0, gb: CGFloat = 0, ga: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    glow.getRed(&gr, green: &gg, blue: &gb, alpha: &ga)
    return UIColor(red: 1 - (1 - r) * (1 - gr), green: 1 - (1 - g) * (1 - gg), blue: 1 - (1 - b) * (1 - gb), alpha: a)
  }
  /// A held control lights up: its face brightens in its own colour and a bright rim runs just
  /// inside its edge, with a dark hairline behind the rim so the ring also reads on white and
  /// pastel keys. The control paints this itself, inside its own outline, so it shows on every
  /// finish, with effects off and with Reduce Motion. `fade` lets the light grow from nothing at
  /// one point to full at another (a D-pad arm lights from the hub outward).
  static func heldLight(_ ctx: CGContext, _ path: CGPath, _ base: UIColor, fade: (from: CGPoint, to: CGPoint)? = nil) {
    let b = path.boundingBoxOfPath, tones = heldTones(base), bands = heldBands(min(b.width, b.height), pale: tones.pale)
    func wash(_ color: UIColor) {
      if let fade {
        ctx.drawLinearGradient(Paint.gradient([color.withAlphaComponent(0), color]), start: fade.from, end: fade.to, options: [.drawsAfterEndLocation])
      } else {
        ctx.setFillColor(color.cgColor)
        ctx.fill(b.insetBy(dx: -1, dy: -1))
      }
    }
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.addPath(path)
    ctx.clip()
    ctx.setBlendMode(.screen)
    wash(tones.glow)
    ctx.setBlendMode(.normal)
    // Each band straddles the outline; the clip keeps its inner half.
    for (color, width) in [(tones.line, (bands.rim + bands.line) * 2), (tones.rim, bands.rim * 2)] {
      ctx.saveGState()
      ctx.addPath(path)
      ctx.setLineWidth(width)
      ctx.setLineJoin(.round)
      ctx.replacePathWithStrokedPath()
      ctx.clip()
      wash(color)
      ctx.restoreGState()
    }
    ctx.restoreGState()
  }
  static func lookRim(_ ctx:CGContext,_ path:CGPath,_ color:UIColor?) {
    guard let color else{return};ctx.saveGState();ctx.addPath(path);ctx.setStrokeColor(color.cgColor);ctx.setLineWidth(2.5);ctx.strokePath();ctx.restoreGState()
  }
  /// A small indicator lamp (shift lights, status light).
  static func lamp(_ ctx: CGContext, _ rect: CGRect, color: UIColor, on: Bool, glow: Bool) {
    let path = CGPath(roundedRect: rect, cornerWidth: min(rect.width, rect.height) / 2.4, cornerHeight: min(rect.width, rect.height) / 2.4, transform: nil)
    if on && glow { Paint.drop(ctx, path, offset: .zero, blur: 9, color: color) }
    let c = on ? color : color.mix(.black, 0.78)
    Paint.linear(ctx, path, [c.shade(on ? 0.55 : 0.2), c, c.shade(-0.35)], from: CGPoint(x: 0, y: rect.minY), to: CGPoint(x: 0, y: rect.maxY))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 1), blur: 1.5, color: UIColor.black.withAlphaComponent(0.55))
    let shine = CGPath(roundedRect: CGRect(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.14, width: rect.width * 0.64, height: rect.height * 0.3), cornerWidth: 2, cornerHeight: 2, transform: nil)
    ctx.addPath(shine)
    ctx.setFillColor(UIColor.white.withAlphaComponent(on ? 0.45 : 0.12).cgColor)
    ctx.fillPath()
  }
  /// Brand print: "Controller" plus the red (or accent) plus sign.
  static func brand(_ ctx: CGContext, center: CGPoint, size: CGFloat, theme t: PadTheme) {
    let brand = Paint.glyphs("Controller", font: Paint.rounded(size, .heavy), center: .zero)
    let plus = Paint.glyphs("+", font: Paint.rounded(size * 1.05, .black), center: .zero)
    let bw = brand.boundingBoxOfPath.width, pw = plus.boundingBoxOfPath.width, gap = size * 0.08
    let left = center.x - (bw + gap + pw) / 2
    var tb = CGAffineTransform(translationX: left + bw / 2, y: center.y), tp = CGAffineTransform(translationX: left + bw + gap + pw / 2, y: center.y - size * 0.05)
    deboss(ctx, brand.copy(using: &tb)!, t.print, light: t.materialFX == .none)
    deboss(ctx, plus.copy(using: &tp)!, LookColour.plusColour(t), light: t.materialFX == .none)
  }
  /// The dash's small keys (wheel and flight): each sits in a shallow well 3 units larger all
  /// round, as the gamepad's SELECT, MENU and START do, and its name is printed flat below it in
  /// the finish's print colour, the gamepad's name font (BACK and DISCONNECT too: their key turns
  /// red, and red print could not be read on dark and mid-tone finishes); ENTER CODE and DISCONNECT
  /// smaller for room (Kaan, 18 Dec 2026: keys that look like a real controller's).
  @MainActor static func dashKeys(_ surface: DrawnSurface, _ ctx: CGContext, pills: [CGPoint], rounds: [CGPoint], radius r: CGFloat, names: [(String, CGPoint)]) {
    let well = surface.theme.dpadRecess.shade(-0.06)
    for c in pills { surface.recess(ctx, CGPath(roundedRect: CGRect(x: c.x - 33, y: c.y - 15, width: 66, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil), well, depth: 0.6) }
    for c in rounds { surface.recess(ctx, CGPath(ellipseIn: CGRect(x: c.x - r - 3, y: c.y - r - 3, width: (r + 3) * 2, height: (r + 3) * 2), transform: nil), well, depth: 0.6) }
    for (word, at) in names {
      // The names are this app's own English key names, shown in the phone's language here.
      let size: CGFloat = ["DISCONNECT", "ENTER CODE"].contains(word) ? 9 : 11
      let g = Paint.glyphs(tr(word), font: Paint.rounded(size, .bold), center: at, tracking: 0.5, fit: 70)
      ctx.addPath(g); ctx.setFillColor(surface.theme.print.cgColor); ctx.fillPath()
    }
  }
  static func word(_ ctx: CGContext, _ text: String, center: CGPoint, size: CGFloat, color: UIColor, light: Bool, angle: CGFloat = 0, tracking: CGFloat = 0, fit: CGFloat = 0) {
    let g = Paint.glyphs(text, font: Paint.rounded(size, .heavy), center: .zero, tracking: tracking, fit: fit)
    var move = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle * .pi / 180)
    if let placed = g.copy(using: &move) { deboss(ctx, placed, color, light: light) }
  }
}

/// A drawn control surface: a design canvas mapped onto the view, drawn parts, an LCD and the
/// pad's finishes. The wheel and flight modes build on it.
class DrawnSurface: UIView {
  let screen = LCDScreen()
  let practiceKey = PracticeKey(.dash)
  /// The screen's orientation, which decides where level is for tilt.
  var interfaceOrientation: UIInterfaceOrientation { window?.windowScene?.interfaceOrientation ?? .landscapeRight }
  var theme = PadTheme.classic { didSet { applyTheme() } }
  var effects = true { didSet { if oldValue != effects { configureFX() } } }
  var attract = false { didSet { if oldValue != attract { configureAttract(); showScanRing() } } }
  var linkStatus = ControllerLinkStatus() {
    didSet { screen.linkStatus = linkStatus; if oldValue != linkStatus { lightChanged() } }
  }
  /// While practising SELECT reads BACK and is red: the way out.
  var selectCloses = false { didSet { if oldValue != selectCloses { closeChanged(); showScanRing() } } }
  var disconnects = false { didSet { if oldValue != disconnects { closeChanged(); showScanRing() } } }
  /// Before a game is joined SELECT is SCAN QR (lime, lit, with a breathing ring) and START
  /// reads ENTER CODE.
  var scansOnSelect = false { didSet { if oldValue != scansOnSelect { closeChanged(); configureAttract(); showScanRing() } } }
  func closeChanged() {}
  /// SCAN QR's pill on the dash, in design units (nil: this surface has none).
  var scanPill: CGRect? { nil }
  /// Where SCAN QR sits, seen from the LCD: left of the glass on the dash.
  var scanToward: LCDPrompt.Toward { scanPill == nil ? .none : .left }
  /// Whether SELECT is showing SCAN QR now.
  var scanning: Bool { scansOnSelect && !selectCloses && !disconnects }
  private var scanRing: CAShapeLayer?
  func showScanRing() {
    scanRing?.removeFromSuperlayer(); scanRing = nil
    guard attract, scanning, let pill = scanPill, bounds.width > 0 else { return }
    let r = pill.height / 2 + 3
    let ring = Kit.scanRing(CGPath(roundedRect: pill.insetBy(dx: -3, dy: -3), cornerWidth: r, cornerHeight: r, transform: nil), mapping: mapping, unit: scale)
    fx.addSublayer(ring)
    scanRing = ring
  }
  /// A at the bottom, B at the bottom or the four shapes, as on the pad.
  var labelSet = FaceLabelSet.classic {
    didSet {
      guard oldValue != labelSet else { return }
      legendsChanged()
      screen.setNeedsDisplay()
    }
  }
  /// What the key for a standard button index (0 bottom, 1 right, 2 left, 3 top) shows.
  func legend(_ index: Int) -> FaceLegend { FaceLabels.legend(index, set: labelSet, custom: faceLabels) }
  /// The key's name in words: its letter, or the shape's name.
  func letter(_ index: Int) -> String { legend(index).name }
  var faceLabels: [String]? { didSet { if oldValue != faceLabels { legendsChanged() } } }
  func legendsChanged() { parts.forEach { $0.setNeedsDisplay() } }
  #if DEBUG
  /// Pixel tests compare a face key with and without its letter or shape.
  var legendsHidden = false { didSet { if oldValue != legendsHidden { legendsChanged(); big.showLegends() } } }
  var hidesLegends: Bool { legendsHidden }
  #else
  var hidesLegends: Bool { false }
  #endif
  var instruments = GamepadInstruments() { didSet { if oldValue != instruments { instrumentsChanged() } } }
  func instrumentsChanged() { showGameLines(); big.charge = instruments.charge }
  /// A meter that a big button shows round itself is not on the display as well.
  private func showGameLines() { screen.gameLines = cockpit.map { $0.lines(instruments.lcd, charge: instruments.charge) } ?? instruments.lcd }
  /// A game's own big buttons (its view's `cockpit`). They take the places of the arrows, the four
  /// buttons, L, R and SELECT, and the display gets wider. Other buttons under the thumbs: every touch
  /// is let go.
  var cockpit: Cockpit? {
    didSet {
      guard oldValue != cockpit else { return }
      screen.dashReadout = cockpit != nil
      showGameLines()
      letGo()
      refreshGeometry()
    }
  }
  private(set) lazy var big = BigKeys(self)
  private(set) var practiceLayout: PracticeSurfaceLayout?
  func paintPracticeKeys(_ ctx: CGContext, _ layout: PracticeSurfaceLayout, second: String) {
    let centers = [layout.menu, layout.center, layout.start, layout.close]
    let names = zip(["MENU", second, "START", "BACK"], centers).map { ($0.0, CGPoint(x: $0.1.x, y: $0.1.y + 32)) }
    Kit.dashKeys(self, ctx, pills: [], rounds: centers, radius: 20, names: names)
  }
  /// Nothing stays pressed. What stays by itself (a gas that is left on, the throttle) keeps its level.
  func letGo() { big.letGo() }
  /// Theme colour position (north, east, south, west) for a standard button index.
  func colourPosition(_ index: Int) -> Int { [2, 1, 3, 0][index] }
  /// The key that plays on the last computer from the home (the menus' accept key: the bottom
  /// one unless B is printed there), as this controller paints it, for the LCD to draw.
  var playKey: LCDKey? {
    let index = labelSet.confirmsAtBottom ? 0 : 1, position = colourPosition(index)
    return LCDKey(mark: .legend(FaceLabels.legend(index, set: labelSet, custom: nil)), cap: theme.buttons[position], ink: theme.labels[position])
  }
  var onInput: ((Controls) -> Void)?
  var touchAt: Double?
  var onMenu: (() -> Void)?
  /// The key that says DISCONNECT was tapped: the finger lifted on it while the game was still away.
  var onDisconnect: (() -> Void)?
  /// The design canvas: 460 units tall and as wide as the screen's shape, so every mode fills
  /// the phone edge to edge like the pad.
  var canvas: CGSize { fit.size }
  private(set) var fit = ScreenFit(size: CGSize(width: 1000, height: 460))
  var scale: CGFloat { fit.scale }
  /// Where controls start in from the left and right edges: clear of the island or notch.
  var edge: CGFloat { fit.side + 10 }
  /// Where hardware may go, in design units: the canvas less an 8-unit margin, the island's side
  /// reservation and the home bar (the pad's `PadLayout.bounds`).
  var hardware: CGRect {
    let side = max(8, fit.side), bottom = max(8, fit.bottom)
    return CGRect(x: side, y: 8, width: canvas.width - side * 2, height: canvas.height - bottom - 8)
  }
  var mapping: CGAffineTransform { CGAffineTransform(scaleX: scale, y: scale) }
  var effectsOn: Bool { effects && theme.fx != .none && !UIAccessibility.isReduceMotionEnabled }
  let bodyEffectLayer = CALayer()
  private let finishFX = FinishEffectLayer()
  let fx = CALayer()
  /// A press's pixel bits: over the deck, the plates and the pedals, under the keys, the glass
  /// and the screen, inside the shells (as the pad's `PadStack.pressLight`).
  let pressLight = CALayer()
  static let pressLightZ: CGFloat = 2.5
  private var bodyPart: PartLayer!
  var bodyPaths: [CGPath] { [] }
  /// The glow under the hardware (see `BodyGlow`): every shell, and whatever else stands on
  /// the black screen as a body of its own (the wheel, the instrument plate).
  let glow = BodyGlowLayer()
  var glowPaths: [CGPath] { bodyPaths }
  /// The plastic the glow beside it is judged against (the modules; the flight stick's plate).
  var glowBodies: [CGPath] { bodyPaths }
  /// Fittings that stand on the glow outside the silhouette (the wheel's paddles, spokes and hub).
  var standingOnGlow: [CGPath] { [] }
  private func showGlow() {
    var m = mapping
    glow.show(glowPaths.compactMap { $0.copy(using: &m) }, seeThrough: bodyPaths.compactMap { $0.copy(using: &m) }, size: bounds.size, unit: scale, theme: theme)
  }
  /// The shells, each shading only the shells painted before it (the dash over the pods);
  /// `near` limits them to those within reach of a rectangle.
  private func paintShells(_ ctx: CGContext, near: CGRect? = nil) {
    let paths = bodyPaths, plates = namePlates + keyCutouts
    for (i, path) in paths.enumerated() where near.map({ path.boundingBoxOfPath.intersects($0) }) ?? true { Kit.body(ctx, path, theme, under: Array(paths.prefix(i)), plain: plates) }
  }
  /// The names printed on the shell under the pedals and the throttle: each stands below its `well`.
  struct EdgeName {
    var text: String, well: CGRect, tracking: CGFloat
    var center: CGPoint { CGPoint(x: well.midX, y: well.maxY + 22) }
    var width: CGFloat { well.width + 18 }
    /// The small plate it stands on where the shell has a pattern.
    var plate: CGRect { CGRect(x: center.x - width / 2, y: center.y - 10, width: width, height: 20) }
  }
  var edgeNames: [EdgeName] { [] }
  /// A pattern of patches or a weave stays clear of these names, as on the browser's controller.
  var namePlates: [CGPath] {
    guard [.camo, .digital, .carbon].contains(theme.texture) else { return [] }
    return edgeNames.map { CGPath(roundedRect: $0.plate, cornerWidth: 10, cornerHeight: 10, transform: nil) }
  }
  /// Print lighter than its shell keeps its full colour and lies flat, as MENU and CENTER do. Darker print
  /// is darkened a little and pressed into the shell.
  var printsLight: Bool {
    let shell = theme.split.flatMap { $0.count == 2 ? $0[0].mix($0[1], 0.5) : nil } ?? theme.bodyBottom
    return LookContrast.luminance(theme.print) > LookContrast.luminance(shell)
  }
  var edgePrint: UIColor { printsLight ? theme.print : theme.print.shade(-0.3) }
  func paintEdgeNames(_ ctx: CGContext) {
    for name in edgeNames {
      if printsLight {
        ctx.addPath(Paint.glyphs(name.text, font: Paint.rounded(14, .heavy), center: name.center, tracking: name.tracking, fit: name.width))
        ctx.setFillColor(edgePrint.cgColor)
        ctx.fillPath()
      } else {
        Kit.word(ctx, name.text, center: name.center, size: 14, color: edgePrint, light: theme.controlFX == .none, tracking: name.tracking, fit: name.width)
      }
    }
  }
  /// Pixel FX (Pro): presses throw little pixel-art bits.
  var pixelFX: PixelFX = .off
  func pixelBurst(_ part: CALayer, color: UIColor) {
    // A part may ride on a turned layer of its own (the wheel's paddles): its centre where it is now.
    let centre = CGPoint(x: part.frame.midX, y: part.frame.midY)
    PixelBurst.emit(in: pressLight, at: part.superlayer.map { $0.convert(centre, to: pressLight) } ?? centre, color: color, style: pixelFX, unit: scale)
  }
  private(set) var parts: [PartLayer] = []

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    isMultipleTouchEnabled = true
    bodyPart = part(-2) { [weak self] ctx in self?.paintShells(ctx) }
    layer.insertSublayer(glow, at: 0)
    bodyEffectLayer.zPosition = -1
    layer.addSublayer(bodyEffectLayer)
    bodyEffectLayer.addSublayer(finishFX)
    bodyEffectLayer.addSublayer(fx)
    pressLight.zPosition = Self.pressLightZ
    layer.addSublayer(pressLight)
    addSubview(screen)
    addSubview(practiceKey)
    practiceKey.visibilityChanged = { [weak self] in self?.refreshGeometry() }
    screen.practiceKeyDirection = { .right }
    screen.scanKeyDirection = { [weak self] in self?.scanToward ?? .none }
    screen.homeKey = { [weak self] in self?.playKey }
    screen.layer.zPosition = 30
    Haptics.shared.prepare()
  }
  required init?(coder: NSCoder) { fatalError() }

  /// A drawn part painting in design units.
  @discardableResult
  func part(_ z: CGFloat, in parent: CALayer? = nil, _ painter: @escaping (CGContext) -> Void) -> PartLayer {
    let p = PartLayer()
    p.painter = painter
    p.zPosition = z
    let host = parent ?? layer
    let index = host.sublayers?.firstIndex { $0.zPosition > z } ?? host.sublayers?.count ?? 0
    host.insertSublayer(p, at: UInt32(index))
    parts.append(p)
    return p
  }
  func place(_ p: PartLayer, _ rect: CGRect, pad: CGFloat = 14) {
    p.mapping = mapping
    p.frame = rect.insetBy(dx: -pad, dy: -pad).applying(mapping).integral
    p.setNeedsDisplay()
  }
  /// A view point in design units.
  func design(_ p: CGPoint) -> CGPoint { p.applying(mapping.inverted()) }
  func view(_ p: CGPoint) -> CGPoint { p.applying(mapping) }

  /// The geometry the parts were last placed for.
  private var laidOut: ScreenFit?
  /// The island moves to the other edge when the phone turns over; the size does not change.
  func orientationChanged() { setNeedsLayout() }
  override func layoutSubviews() {
    super.layoutSubviews()
    // UIKit asks for layout far more often than the geometry changes: turning the wheel's layer
    // alone asks on every frame. Placing a part repaints it, and repainting every part cost
    // ~165 ms a frame, so tilt updates queued and the wheel trailed and stuck. Parts only move
    // when this view's size or safe area does.
    let now = ScreenFit.fitting(self, height: 460)
    if let done = laidOut, done == now { return }
    laidOut = now
    fit = now
    fx.frame = bounds
    pressLight.frame = bounds
    if let game = screen.practice, let cockpit {
      practiceLayout = PracticeSurfaceLayout(bounds: hardware, density: scale * traitCollection.displayScale, cockpit: cockpit, flight: game.mode == .flight)
    } else { practiceLayout = nil }
    layoutParts()
    place(bodyPart, CGRect(origin: .zero, size: canvas), pad: 0)
    showGlow()
    configureFX()
    configureAttract()
    showScanRing()
  }
  /// A wheel-range change also changes the swept hardware, even when the view size is unchanged.
  func refreshGeometry() { laidOut = nil; setNeedsLayout() }
  /// Subclasses place their parts and the LCD here.
  func layoutParts() {}
  func applyTheme() {
    screen.style = LCDScreen.Style(back: theme.lcdBack, ink: theme.lcdInk, glow: theme.lcdGlow)
    parts.forEach { $0.setNeedsDisplay() }
    showGlow()
    configureFX()
  }
  func configureFX() {
    let outline = CGMutablePath()
    for path in bodyPaths { outline.addPath(path, transform: mapping) }
    bodyEffectLayer.frame = bounds
    bodyEffectLayer.mask = FinishEffectLayer.shellMask(outline: outline, size: bounds.size, scale: contentScaleFactor)
    pressLight.mask = FinishEffectLayer.shellMask(outline: outline, size: bounds.size, scale: contentScaleFactor)
    finishFX.configure(theme: theme, outline: outline, size: bounds.size, enabled: effectsOn, scale: contentScaleFactor, layout: mapping, width: canvas.width)
  }
  /// A well in one of this surface's shells (see `Kit.recess`).
  func recess(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, depth: CGFloat = 1) {
    Kit.recess(ctx, path, color, depth: depth) { [unowned self] ctx in
      // Each shell and whatever its soft shadow reaches, in the order the body part paints them.
      paintShells(ctx, near: path.boundingBoxOfPath.insetBy(dx: -90, dy: -90))
    }
  }
  /// The dark mounting hole and its contact shadow belong to the stationary console.
  func paintKeyWell(_ ctx: CGContext, at center: CGPoint, radius: CGFloat) {
    let unit = radius * scale / 100
    func circle(_ r: CGFloat) -> CGPath {
      CGPath(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil)
    }
    let path = circle(radius)
    Kit.recess(ctx, path, theme.dpadRecess, depth: 1.1, lift: 56 / 255, unit: unit) { [unowned self] ctx in
      paintShells(ctx, near: path.boundingBoxOfPath.insetBy(dx: -90, dy: -90))
    }
    let seat = circle(radius * 0.95)
    Paint.drop(ctx, seat, offset: CGSize(width: 0, height: 6 * unit), blur: 8 * unit, color: .hex("#000000bf"))
    ctx.addPath(seat)
    ctx.setFillColor(UIColor.hex("#0c0d11").cgColor)
    ctx.fillPath()
  }
  func paintBigWells(_ ctx: CGContext) {
    for key in big.keys { paintKeyWell(ctx, at: key.center, radius: key.radius) }
  }

  /// In a game's cockpit the round engine key takes the place of the regular START pill.
  private var engineKey: BigKeyArt?
  var keyCutouts: [CGPath] { big.art.map(\.finishCutout) + [engineKey].compactMap { $0?.finishCutout } }
  private var engineMark: FaceLegend { .text(tr(disconnects ? "DISCONNECT" : "START")) }
  /// Only a connected game's own cockpit has the round engine key.
  var showsEngineKey: Bool { cockpit != nil && practiceLayout == nil }
  func placeStart(_ pill: PartLayer, at center: CGPoint, down: Bool) {
    engineKey?.root.removeFromSuperlayer()
    pill.isHidden = showsEngineKey
    if showsEngineKey {
      engineKey = BigKeyArt(.start, on: self, at: center, radius: CockpitDash.startRadius + 4, mark: engineMark, down: down)
    } else {
      engineKey = nil
      // The small games have a round START with its name below it.
      place(pill, practiceLayout == nil ? CGRect(x: center.x - 40, y: center.y - 20, width: 80, height: 52) : CGRect(x: center.x - 40, y: center.y - 40, width: 80, height: 80), pad: 8)
    }
  }
  func updateStart(_ pill: PartLayer, down: Bool) {
    if let engineKey {
      engineKey.relabel(engineMark)
      engineKey.set(down: down)
    } else {
      pill.setNeedsDisplay()
    }
  }
  /// What the shell of a game's own dash has under its three keys: START's word is on its key.
  func paintOwnDash(_ ctx: CGContext, menu: CGPoint, second: (at: CGPoint, name: String), start: CGPoint) {
    paintKeyWell(ctx, at: start, radius: CockpitDash.startRadius + 4)
    Kit.dashKeys(self, ctx, pills: [], rounds: [menu, second.at], radius: 20, names: [("MENU", menu), (second.name, second.at)].map { ($0.0, CGPoint(x: $0.1.x, y: $0.1.y + 32)) })
  }
  func configureAttract() {}
  func lightChanged() {}
  func emitInput(_ c: Controls) { var input = c; input.at = touchAt; onInput?(input) }
}
