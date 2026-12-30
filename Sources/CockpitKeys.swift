import UIKit
import CoreText

/// The big buttons of a game's own Wheel and Flight, and its engine START key. The looks are drawn in a
/// 200-unit square with the button's middle at zero, with the browser controller's numbers.
enum CockpitPaint {
  static let lights = 24
  private static func rad(_ degrees: CGFloat) -> CGFloat { degrees * .pi / 180 }
  private static func at(_ r: CGFloat, _ degrees: CGFloat) -> CGPoint { CGPoint(x: cos(rad(degrees)) * r, y: sin(rad(degrees)) * r) }
  private static func circle(_ r: CGFloat, at c: CGPoint = .zero) -> CGPath { CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil) }
  private static func arc(_ r: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.addRelativeArc(center: .zero, radius: r, startAngle: rad(from), delta: rad(to - from))
    return p
  }
  /// A flat ring from radius `a` to `b`, its hole wound the other way so that a plain clip leaves it open.
  private static func ring(_ a: CGFloat, _ b: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.addRelativeArc(center: .zero, radius: b, startAngle: 0, delta: 2 * .pi); p.closeSubpath()
    p.move(to: CGPoint(x: a, y: 0))
    p.addRelativeArc(center: .zero, radius: a, startAngle: 0, delta: -2 * .pi); p.closeSubpath()
    return p
  }
  private static func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
    let p = CGMutablePath()
    p.move(to: a); p.addLine(to: b)
    return p
  }
  private static func fill(_ ctx: CGContext, _ path: CGPath, _ color: UIColor) { ctx.addPath(path); ctx.setFillColor(color.cgColor); ctx.fillPath() }
  private static func stroke(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, _ width: CGFloat) {
    ctx.addPath(path); ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(width); ctx.strokePath()
  }
  /// How many points one unit of the drawing takes: a shadow is measured in points whatever the scale.
  private static func unit(_ ctx: CGContext) -> CGFloat { hypot(ctx.ctm.a, ctx.ctm.b) / Paint.base }
  /// What `draw` paints casts a shadow, or glows.
  private static func shadowed(_ ctx: CGContext, blur: CGFloat, dy: CGFloat = 0, _ color: UIColor, _ draw: () -> Void) {
    let u = unit(ctx)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: dy * u), blur: blur * u, color: color.cgColor)
    draw()
    ctx.restoreGState()
  }

  // MARK: Both looks

  /// The word on a racing button is a sticker: heavy, slanted, white with a dark edge. A long one is shrunk as
  /// a whole: in a smaller font its pictures would stand further apart.
  static func sticker(_ ctx: CGContext, _ word: String, room: CGFloat, color: UIColor = .white, edge: UIColor = .hex("#0b0b0e"), glow: UIColor? = nil) {
    let size: CGFloat = 54, font = Paint.rounded(size, .black), ink = Paint.ink(word, font: font), printed = pictures(word)
    let k = min(1, room / max(1, ink.advance))
    // With a picture in it the whole line is centred, not only what has an outline.
    let letters = Paint.glyphs(word, font: font, center: CGPoint(x: printed ? ink.box.midX - ink.advance / 2 : 0, y: 0))
    ctx.saveGState()
    ctx.concatenate(CGAffineTransform(a: k, b: 0, c: -0.16 * k, d: k, tx: 0, ty: 0))
    ctx.setLineJoin(.round)
    if let glow { shadowed(ctx, blur: 16 / k, glow) { stroke(ctx, letters, edge, size * 0.24) } }
    stroke(ctx, letters, edge, size * 0.24)
    if printed {
      // Its letters stand exactly on their edge.
      let edges = letters.boundingBoxOfPath
      let start = letters.isEmpty ? CGPoint(x: -ink.advance / 2, y: font.capHeight / 2) : CGPoint(x: edges.minX - ink.box.minX, y: edges.minY - ink.box.minY)
      print(ctx, word, font: font, color: color, from: start)
    } else {
      fill(ctx, letters, color)
    }
    ctx.restoreGState()
  }
  /// A word with a picture character in it (a rocket, a flag) has no outline to fill.
  static func pictures(_ word: String) -> Bool { word.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xfe0f } }
  /// Such a word, printed by the text system: its line starts at `start`, on its baseline.
  static func print(_ ctx: CGContext, _ word: String, font: UIFont, color: UIColor, from start: CGPoint) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [.font: font, .foregroundColor: color]))
    ctx.saveGState()
    ctx.translateBy(x: start.x, y: start.y)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textMatrix = .identity
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }
  /// The light from above on the whole upper half: no edge of its own across what is under it.
  private static func gloss(_ ctx: CGContext, _ r: CGFloat) {
    Paint.linear(ctx, circle(r), [.hex("#ffffff47"), .hex("#ffffff12"), .hex("#ffffff00"), .hex("#00000038")], from: CGPoint(x: 0, y: -r), to: CGPoint(x: 0, y: r), locations: [0, 0.3, 0.52, 1])
  }

  // MARK: The tyre

  static func tireUnder(_ ctx: CGContext, down: Bool) {
    shadowed(ctx, blur: down ? 5 : 11, dy: down ? 2 : 7, .hex("#000000a6")) { fill(ctx, circle(90), .hex("#141418")) }
  }
  /// The part that turns: tread, red band, rim and spokes.
  static func tireWheel(_ ctx: CGContext) {
    let blocks = 40, step = CGFloat(360) / CGFloat(blocks), tread = CGMutablePath()
    for i in 0..<blocks {
      let a = CGFloat(i) * step
      tread.addRelativeArc(center: .zero, radius: 94, startAngle: rad(a), delta: rad(step * 0.66))
      tread.addRelativeArc(center: .zero, radius: 88.5, startAngle: rad(a + step * 0.72), delta: rad(step * 0.22))
    }
    tread.closeSubpath()
    fill(ctx, tread, .hex("#1d1d22"))
    for i in 0..<blocks {
      let a = (CGFloat(i) + 0.33) * step
      stroke(ctx, line(at(93, a), at(83, a + 4)), .hex("#0000008c"), 1.6)
    }
    Paint.radial(ctx, ring(56, 87), [.hex("#0d0d10"), .hex("#26262c"), .hex("#303037"), .hex("#1c1c21"), .hex("#0f0f12")], center: .zero, radius: 87, locations: [0.64, 0.72, 0.84, 0.95, 1])
    stroke(ctx, circle(83), .hex("#ffffff14"), 1.2)
    stroke(ctx, circle(60), .hex("#ffffff1f"), 1.4)
    for from in [CGFloat(24), 204] { stroke(ctx, arc(71.5, from, from + 132), .hex("#e23b41"), 7) }
    // Behind the spokes: the dark drum, a steel disc and its red caliper.
    fill(ctx, circle(56), .hex("#0e0e11"))
    fill(ctx, ring(20, 43), .hex("#4a4c54"))
    stroke(ctx, circle(36), .hex("#2c2d33"), 2)
    stroke(ctx, arc(37, -62, -10), .hex("#b3262d"), 13)
    for k in 0..<5 {
      let a = CGFloat(k) * 72 - 90, tip = at(53, a), side = at(6.5, a - 90), spoke = CGMutablePath()
      spoke.addLines(between: [at(8, a - 90), CGPoint(x: tip.x + side.x, y: tip.y + side.y), CGPoint(x: tip.x - side.x, y: tip.y - side.y), at(8, a + 90)])
      spoke.closeSubpath()
      fill(ctx, spoke, .hex("#c3c5cc"))
      stroke(ctx, spoke, .hex("#00000059"), 1.2)
      ctx.setLineCap(.round)
      stroke(ctx, line(at(20, a), at(47, a)), .hex("#6d6f78"), 3.4)
      ctx.setLineCap(.butt)
    }
    stroke(ctx, circle(53.5), .hex("#d5d7dc"), 5)
    stroke(ctx, circle(50.6), .hex("#7b7d86"), 1.4)
    stroke(ctx, circle(56.4), .hex("#0000008c"), 1.6)
    fill(ctx, circle(13), .hex("#d93a3f"))
    stroke(ctx, circle(13), .hex("#7c1a1e"), 2)
  }
  /// What lies over the tyre: its band glowing while it is held, the light and the word.
  static func tireOver(_ ctx: CGContext, _ word: String, down: Bool) {
    if down { shadowed(ctx, blur: 16, .hex("#ff4238")) { stroke(ctx, circle(71.5), .hex("#ff6a5cd9"), 6) } }
    gloss(ctx, 90)
    sticker(ctx, word, room: 168, glow: down ? .hex("#ff4238") : nil)
  }
  static let puffs = 7
  /// Smoke off the tread while it slides: where puff `i` is `now` (in seconds), how large and how thick.
  static func puff(_ i: Int, _ now: Double) -> (center: CGPoint, radius: CGFloat, alpha: CGFloat) {
    let k = CGFloat((now * 1000 / 620 + Double(i) / Double(puffs)).truncatingRemainder(dividingBy: 1))
    return (CGPoint(x: (i % 2 == 1 ? 1 : -1) * (26 + k * 74), y: 84 - k * 26 + CGFloat(i % 3) * 5), 9 + k * 25, (1 - k) * 0.42)
  }
  /// One puff, white and soft to its edge.
  @MainActor static let puffPicture: CGImage? = {
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { c in
      c.cgContext.drawRadialGradient(Paint.gradient([.white, .white.withAlphaComponent(0)]), startCenter: CGPoint(x: 64, y: 64), startRadius: 0, endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
    }.cgImage
  }()

  // MARK: The turbine

  static func boostUnder(_ ctx: CGContext, down: Bool, burning: Bool) {
    shadowed(ctx, blur: down ? 5 : 11, dy: down ? 2 : 7, .hex("#000000a6")) { fill(ctx, circle(97), .hex("#0b0c10")) }
    if burning { shadowed(ctx, blur: 26, .hex("#38b6ff")) { stroke(ctx, circle(90), .hex("#38b6ff80"), 10) } }
  }
  /// The charge: lights in a dark track, clockwise from the bottom, and a mark where the button starts to
  /// work. Up to there the lights only show how far it is, in grey; from there on they shine.
  static func chargeRing(_ ctx: CGContext, lit: Int, needs: Double, ready: Bool) {
    let track = ring(83, 97), u = unit(ctx)
    fill(ctx, track, .hex("#0b0c10"))
    Kit.innerRing(ctx, track, offset: CGSize(width: 0, height: 2 * u), blur: 4 * u, color: .hex("#000000d9"))
    for i in 0..<lights {
      let a = 90 + (CGFloat(i) + 0.5) * 360 / CGFloat(lights), light = arc(90, a - 5.4, a + 5.4)
      guard i < lit, ready else { stroke(ctx, light, .hex(i < lit ? "#8792a1" : "#ffffff17"), 7.5); continue }
      let c = UIColor.hex("#1f8dff").mix(.hex("#7deaff"), CGFloat(i) / CGFloat(lights - 1))
      shadowed(ctx, blur: 6, c) { stroke(ctx, light, c, 7.5) }
    }
    if needs > 0, needs < 1 { stroke(ctx, line(at(82, 90 + CGFloat(needs) * 360), at(98, 90 + CGFloat(needs) * 360)), .hex("#ffffffd9"), 2.6) }
  }
  /// The metal ring that holds the turbine, then the dark duct with the light behind the blades.
  static func turbineDuct(_ ctx: CGContext, ready: Bool) {
    Paint.linear(ctx, ring(71, 82), [.hex("#f1f2f5"), .hex("#a4a7b0"), .hex("#5d6069"), .hex("#b4b7bf")], from: CGPoint(x: 0, y: -82), to: CGPoint(x: 0, y: 82), locations: [0, 0.38, 0.68, 1])
    stroke(ctx, circle(82), .hex("#000000a6"), 1.6)
    stroke(ctx, circle(71), .hex("#000000bf"), 2)
    Paint.radial(ctx, circle(71), ready ? [.hex("#0b2b52"), .hex("#0a1c38"), .hex("#050b16")] : [.hex("#11151c"), .hex("#0c0f15"), .hex("#07090d")], center: .zero, radius: 71, locations: [0, 0.6, 1])
  }
  /// The blades, which turn. `ready`: there is enough charge.
  static func blades(_ ctx: CGContext, ready: Bool) {
    let blue = UIColor.hex("#2f95ff")
    let colors: [UIColor] = ready ? [blue.mix(.white, 0.1), blue.mix(.white, 0.55), blue.mix(.hex("#0a1626"), 0.25)] : [.hex("#262b33"), .hex("#5a6370"), .hex("#333a44")]
    for k in 0..<12 {
      let a = CGFloat(k) * 30, blade = CGMutablePath(), edge = CGMutablePath()
      blade.move(to: at(15, a))
      blade.addQuadCurve(to: at(69, a + 24), control: at(44, a - 6))
      blade.addRelativeArc(center: .zero, radius: 69, startAngle: rad(a + 24), delta: rad(17))
      blade.addQuadCurve(to: at(15, a + 17), control: at(44, a + 14))
      blade.closeSubpath()
      Paint.radial(ctx, blade, colors, center: .zero, radius: 69, locations: [0.15, 0.62, 1])
      edge.move(to: at(15, a))
      edge.addQuadCurve(to: at(69, a + 24), control: at(44, a - 6))
      stroke(ctx, edge, .hex(ready ? "#ffffff8c" : "#ffffff2b"), 1.3)
    }
  }
  /// The fire behind the word at its largest; while it burns it beats a little smaller.
  static func flame(_ ctx: CGContext) {
    ctx.saveGState()
    ctx.setAlpha(0.92)
    Paint.radial(ctx, circle(71), [.white, .hex("#c9f7ff"), .hex("#38b6ff"), .hex("#1f6dff66"), .hex("#1f6dff00")], center: .zero, radius: 71, locations: [0, 0.2, 0.52, 0.8, 1])
    ctx.restoreGState()
  }
  static func flameSize(_ now: Double) -> CGFloat { 0.92 + 0.08 * CGFloat(sin(now * 1000 / 38)) }
  static func boostOver(_ ctx: CGContext, _ word: String, ready: Bool, burning: Bool) {
    if !burning {
      // A cone over the blades' roots.
      Paint.radial(ctx, circle(17), [.hex("#e8eaee"), .hex("#8b8f99"), .hex("#3a3d45")], center: CGPoint(x: -5, y: -6), radius: 24)
      stroke(ctx, circle(17), .hex("#0000008c"), 1.4)
    }
    gloss(ctx, 71)
    if burning { sticker(ctx, word, room: 158, edge: .hex("#04245c"), glow: .white) }
    else if ready { sticker(ctx, word, room: 158, edge: .hex("#06142b")) }
    else { sticker(ctx, word, room: 158, color: .hex("#a9b6c6"), edge: .hex("#0b0e14")) }
  }

  // MARK: The other keys

  /// The yellow and black ring round a fire key, in design units: `cap` is the key's own radius, `r` the
  /// ring's outer edge.
  static func stripes(_ ctx: CGContext, at c: CGPoint, cap: CGFloat, radius r: CGFloat) {
    ctx.saveGState()
    ctx.addPath(circle(r, at: c)); ctx.addPath(circle(cap + (r - cap) * 0.38, at: c))
    ctx.clip(using: .evenOdd)
    for k in 0..<24 {
      let wedge = CGMutablePath()
      wedge.move(to: c)
      wedge.addRelativeArc(center: c, radius: r + 4, startAngle: CGFloat(k) * .pi / 12, delta: .pi / 12)
      wedge.closeSubpath()
      fill(ctx, wedge, .hex(k % 2 == 0 ? "#f2c230d9" : "#141418d9"))
    }
    ctx.restoreGState()
  }
  /// A key in the player's finish, or the red fire key, with the game's word on it.
  static func faceKey(_ ctx: CGContext, _ key: BigKey, theme t: PadTheme, down: Bool, wordHidden: Bool) {
    let label = key.button.label, fire = key.button.look == .fire, r = key.capRadius, count = CGFloat(label.count)
    // The finish colours the four buttons by their places: north, east, south, west.
    let position = !fire && key.button.button < 4 ? [2, 1, 3, 0][key.button.button] : nil
    let color = fire ? UIColor.hex("#d93a3f") : position.map { t.buttons[$0] } ?? t.bumper
    // L, R and SELECT have no letter in the finish to take the ink from.
    let plain = LookContrast.ink(on: color) == .white ? UIColor.white : .hex("#26222e")
    let ink = fire ? .white : position.map { t.labels[$0] } ?? plain, neon = !fire && t.controlFX == .neon && !t.mixed
    let size = r * (count > 2 ? min(0.62, 2.5 / count) : count > 1 ? 0.62 : 1.02), printed = pictures(label)
    Kit.faceKey(ctx, center: .zero, radius: r, color: color, legend: .text(label), labelColor: ink, down: down, neon: neon, mixed: !fire && t.mixed, rim: position.flatMap { t.buttonRims[$0] }, legendHidden: wordHidden || printed, wordSize: size)
    guard printed, !wordHidden else { return }
    let font = Paint.rounded(size, .heavy), wide = Paint.ink(label, font: font).advance, k = min(1, r * 1.7 / max(1, wide))
    ctx.saveGState()
    ctx.translateBy(x: 0, y: down ? 4 : 0); ctx.scaleBy(x: k, y: k)
    print(ctx, label, font: font, color: neon ? .white : ink, from: CGPoint(x: -wide / 2, y: font.capHeight / 2))
    ctx.restoreGState()
  }
  /// START as a car's engine key: a red cap in a metal ring, with the word on it.
  static func engineKey(_ ctx: CGContext, at c: CGPoint, word: String, down: Bool) {
    let r = CockpitDash.startRadius, base = UIColor.hex("#d8242c").shade(down ? -0.24 : 0), u = unit(ctx)
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y + (down ? 1.5 : 0))
    Paint.drop(ctx, circle(r), offset: CGSize(width: 0, height: (down ? 1 : 4) * u), blur: (down ? 2 : 6) * u, color: .hex("#00000099"))
    Paint.linear(ctx, circle(r), [.hex("#f3f4f6"), .hex("#9b9ea7"), .hex("#565962"), .hex("#b9bcc4")], from: CGPoint(x: 0, y: -r), to: CGPoint(x: 0, y: r), locations: [0, 0.4, 0.7, 1])
    let cap = circle(r - 5.5)
    Paint.radial(ctx, cap, [base.shade(0.38), base, base.shade(-0.42)], center: CGPoint(x: -r * 0.25, y: -r * 0.35), radius: r * 1.5, locations: [0, 0.45, 1])
    Paint.inner(ctx, cap, offset: CGSize(width: 0, height: -3 * u), blur: 5 * u, color: .hex("#0000005e"))
    stroke(ctx, cap, .hex("#4a0b0f"), 1.6)
    let shine = CGPath(ellipseIn: CGRect(x: -r * 0.56, y: -r * 0.72, width: r * 1.12, height: r * 0.6), transform: nil)
    Paint.linear(ctx, shine, [.hex(down ? "#ffffff30" : "#ffffff80"), .hex("#ffffff00")], from: CGPoint(x: 0, y: -r * 0.74), to: CGPoint(x: 0, y: -r * 0.1))
    // A long word (DISCONNECT) gets narrower, never past half its width: after that it gets smaller.
    let letters = Paint.glyphs(word, font: Paint.rounded(15, .heavy), center: .zero), room = r * 1.5
    let k = min(1, room / max(1, letters.isEmpty ? 1 : letters.boundingBoxOfPath.width))
    ctx.translateBy(x: 0, y: 0.5); ctx.scaleBy(x: k, y: min(1, k * 2))
    fill(ctx, letters, .white)
    ctx.restoreGState()
  }

  /// How fast a button's wheel turns now, in degrees a second: at once while it is `turning`, then it runs out.
  static func spin(_ look: CockpitButton.Look, _ speed: Double, turning: Bool, dt: Double) -> Double {
    guard look == .tire || look == .boost else { return 0 }
    let top = look == .tire ? 900.0 : 1080
    return turning ? min(top, speed + top * 6 * dt) : speed < 8 ? 0 : speed * exp(-3.2 * dt)
  }
}

/// A layer that moves at once, never by an animation of its own.
final class StillLayer: CALayer {
  override func action(forKey event: String) -> CAAction? { nil }
}

/// One big button in layers round its middle: what stands still, the wheel that turns, its flame or
/// smoke, and the word over all of it. Only what a change shows is painted again; a wheel that turns, a
/// flame and smoke only move.
@MainActor final class BigKeyArt {
  let key: BigKey
  let root = StillLayer()
  private unowned let surface: DrawnSurface
  private var painted: [PartLayer] = [], wheel: PartLayer?, flame: PartLayer?, smoke: [StillLayer] = []
  private var under: PartLayer?, ring: PartLayer?, duct: PartLayer?, over: PartLayer?
  private var down = false, charge: Double?, speed = 0.0, angle = 0.0, unit: CGFloat = 1

  init(_ key: BigKey, on surface: DrawnSurface) {
    self.key = key; self.surface = surface
    let word = key.button.label
    switch key.button.look {
    case .tire:
      under = add(110) { [weak self] ctx in CockpitPaint.tireUnder(ctx, down: self?.down ?? false) }
      wheel = add(96) { ctx in CockpitPaint.tireWheel(ctx) }
      over = add(114) { [weak self] ctx in CockpitPaint.tireOver(ctx, word, down: self?.down ?? false) }
      smoke = (0..<CockpitPaint.puffs).map { _ in
        let puff = StillLayer()
        puff.contents = CockpitPaint.puffPicture; puff.isHidden = true
        root.addSublayer(puff)
        return puff
      }
    case .boost:
      under = add(140) { [weak self] ctx in guard let self else { return }; CockpitPaint.boostUnder(ctx, down: self.down, burning: self.burning) }
      ring = add(106) { [weak self] ctx in guard let self else { return }; CockpitPaint.chargeRing(ctx, lit: self.lit, needs: self.charge == nil ? 0 : key.button.needs, ready: self.ready) }
      duct = add(84) { [weak self] ctx in CockpitPaint.turbineDuct(ctx, ready: self?.ready ?? true) }
      wheel = add(72) { [weak self] ctx in CockpitPaint.blades(ctx, ready: self?.ready ?? true) }
      flame = add(72) { ctx in CockpitPaint.flame(ctx) }
      flame?.isHidden = true
      over = add(110) { [weak self] ctx in guard let self else { return }; CockpitPaint.boostOver(ctx, word, ready: self.ready, burning: self.burning) }
    case .fire, .plain:
      over = add(nil) { [weak self] ctx in guard let self else { return }; CockpitPaint.faceKey(ctx, key, theme: self.surface.theme, down: self.down, wordHidden: self.surface.hidesLegends) }
    }
  }
  private var reach: [ObjectIdentifier: CGFloat] = [:]
  /// A painted part that reaches `reach` hundredths of the key's radius from its middle; without one it is
  /// painted in design units and reaches a little past the key.
  private func add(_ reach: CGFloat?, _ painter: @escaping (CGContext) -> Void) -> PartLayer {
    let part = PartLayer()
    part.painter = painter
    self.reach[ObjectIdentifier(part)] = reach
    root.addSublayer(part)
    painted.append(part)
    return part
  }

  /// Puts the button where the layout has it: `unit` points for each design unit.
  func place(at center: CGPoint, unit: CGFloat) {
    self.unit = unit
    let grid = 1 / UIScreen.main.scale
    root.position = CGPoint(x: (center.x / grid).rounded() * grid, y: (center.y / grid).rounded() * grid)
    for part in painted {
      let reach = self.reach[ObjectIdentifier(part)], u = reach == nil ? unit : unit * key.radius / 100
      let half = ((reach ?? key.radius + 14) * u).rounded(.up)
      part.mapping = CGAffineTransform(scaleX: u, y: u)
      part.bounds = CGRect(x: 0, y: 0, width: half * 2, height: half * 2)
      part.position = .zero
      part.setNeedsDisplay()
    }
    press()
    move(CACurrentMediaTime())
  }
  func restyle() { over?.setNeedsDisplay() }

  /// A button without a charge of its own is always full.
  private var full: Double { charge ?? 1 }
  private(set) var lit = CockpitPaint.lights
  var ready: Bool { full > 0 && full >= key.button.needs - 1e-6 }
  /// Whether the turbine burns, as in the game: from the press on once it is ready, and then until it is let
  /// go or empty.
  private(set) var burning = false
  private var turning: Bool { burning || down && key.button.look == .tire }
  /// Whether anything still moves on it.
  var moves: Bool { turning || speed > 0 }

  func set(down: Bool, charge: Double?) {
    guard self.down != down || self.charge != charge else { return }
    let was = (down: self.down, charged: self.charge != nil, lit: lit, ready: ready, burning: burning)
    self.down = down; self.charge = charge
    burning = key.button.look == .boost && down && full > 0 && (burning || ready)
    lit = Int((full * Double(CockpitPaint.lights)).rounded())
    let changed = was.down != down
    if key.button.look == .boost {
      if changed || was.burning != burning { under?.setNeedsDisplay() }
      if was.lit != lit || was.charged != (charge != nil) || was.ready != ready { ring?.setNeedsDisplay() }
      if was.ready != ready { duct?.setNeedsDisplay(); wheel?.setNeedsDisplay() }
      if was.ready != ready || was.burning != burning { over?.setNeedsDisplay() }
    } else if changed { under?.setNeedsDisplay(); over?.setNeedsDisplay() }
    if changed { press() }
    move(CACurrentMediaTime())
  }
  /// A held racing button sinks a little; the other keys paint their own press.
  private func press() {
    guard key.button.look == .tire || key.button.look == .boost else { return }
    root.setAffineTransform(down ? CGAffineTransform(translationX: 0, y: 2 * unit).scaledBy(x: 0.975, y: 0.975) : .identity)
  }
  /// The next frame of the wheel, `dt` seconds after the last one.
  func step(_ dt: Double, now: CFTimeInterval) {
    speed = CockpitPaint.spin(key.button.look, speed, turning: turning, dt: dt)
    angle = (angle + speed * dt).truncatingRemainder(dividingBy: 360)
    move(now)
  }
  /// Where everything that moves is at `now`.
  private func move(_ now: CFTimeInterval) {
    wheel?.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(angle) * .pi / 180))
    if let flame {
      flame.isHidden = !burning
      let size = CockpitPaint.flameSize(now)
      flame.setAffineTransform(CGAffineTransform(scaleX: size, y: size))
    }
    let u = unit * key.radius / 100
    for (i, layer) in smoke.enumerated() {
      layer.isHidden = !down
      guard down else { continue }
      let puff = CockpitPaint.puff(i, now)
      layer.bounds = CGRect(x: 0, y: 0, width: puff.radius * 2 * u, height: puff.radius * 2 * u)
      layer.position = CGPoint(x: puff.center.x * u, y: puff.center.y * u)
      layer.opacity = Float(puff.alpha)
    }
  }
}

/// A game's own big buttons on the wheel or the flight stick: where they are, which of them are held and
/// the wheels inside them, which turn while they are held and then run out. A phone that asks for less
/// motion keeps them still.
@MainActor final class BigKeys {
  private unowned let surface: DrawnSurface
  private(set) var keys: [BigKey] = []
  /// The held ones, by the standard button's number.
  private(set) var down: Set<Int> = []
  private(set) var art: [BigKeyArt] = []
  private var frames: FrameLink?, last: CFTimeInterval = 0
  var charge: [Int: Double]? { didSet { if oldValue != charge { refresh() } } }

  init(_ surface: DrawnSurface) { self.surface = surface }

  func show(_ next: [BigKey]) {
    guard !(next.isEmpty && keys.isEmpty) else { return }
    art.forEach { $0.root.removeFromSuperlayer() }
    keys = next
    art = next.map { key in
      let art = BigKeyArt(key, on: surface)
      art.root.zPosition = 3
      surface.layer.addSublayer(art.root)
      art.place(at: surface.view(key.center), unit: surface.scale)
      return art
    }
    refresh()
  }
  func restyle() { art.forEach { $0.restyle() } }

  /// The button of the key whose edge is nearest to `p`, if one is within reach: the small one of two never
  /// loses its rim to the large one. Its console is all a thumb needs to find: `anywhere` drops the reach.
  func at(_ p: CGPoint, among side: [BigKey]? = nil, anywhere: Bool = false) -> Int? {
    func away(_ key: BigKey) -> CGFloat { hypot(p.x - key.center.x, p.y - key.center.y) - key.radius }
    guard let nearest = (side ?? keys).min(by: { away($0) < away($1) }), anywhere || away(nearest) < 12 else { return nil }
    return nearest.button.button
  }
  func press(_ button: Int) {
    guard let i = keys.firstIndex(where: { $0.button.button == button }), down.insert(button).inserted else { return }
    refresh()
    let look = keys[i].button.look, own = button < 4 ? surface.theme.buttons[surface.colourPosition(button)] : surface.theme.bumper
    surface.pixelBurst(art[i].root, color: look == .boost ? .hex("#38b6ff") : look == .plain ? own : .hex("#ff4238"))
  }
  func release(_ button: Int) { if down.remove(button) != nil { refresh() } }
  func letGo() { if !down.isEmpty { down = []; refresh() } }
  func write(to c: inout Controls) { for button in down { c.buttons[button] = 1 } }

  private func refresh() {
    for (key, art) in zip(keys, art) { art.set(down: down.contains(key.button.button), charge: charge?[key.button.button]) }
    guard frames == nil, !UIAccessibility.isReduceMotionEnabled, art.contains(where: { $0.moves }) else { return }
    last = CACurrentMediaTime()
    frames = FrameLink(fps: 60) { [weak self] now in self?.frame(now) }
  }
  private func frame(_ now: CFTimeInterval) {
    let dt = min(0.05, max(0, now - last))
    last = now
    art.forEach { $0.step(dt, now: now) }
    if surface.window == nil || !art.contains(where: { $0.moves }) { frames?.stop(); frames = nil }
  }
}
