import CoreMotion
import UIKit

// Shine that follows the phone (Kaan, 21 Dec 2026: "work with accelerometer/gyro - shine differently
// when moved"). Polished metal mirrors the room as the phone turns: leaning it back or forward slides
// the light up or down, rolling it turns the light the other way, as a reflected horizon stays level.
// Glossy and see-through plastics keep their slow sheen and let it follow a move, then drift again.
// The numbers are the SDK's (web/look-tilt.mjs) and Android's (LookTilt.kt), so a look shines alike.

/// Where a shiny look's light is.
struct LookLight: Equatable {
  /// The metal's light, -1 to 1: across with the roll, up with the lean.
  var x: CGFloat = 0, y: CGFloat = 0
  /// The sheen's move: the pose minus a slow follower, so it is zero once the phone is still.
  var mx: CGFloat = 0, my: CGFloat = 0
  /// The light at the usual hold: the designed still look, as the store pictures show it.
  static let rest = LookLight()
}

enum LookTilt {
  /// Degrees of roll and of lean for the full move, the usual lean (degrees back from upright), the
  /// light's lag and the slow follower's (seconds), and the smallest change worth a redraw.
  static let fullRoll = 25.0, fullLean = 25.0, restLean = 40.0, settle = 0.12, drift = 1.5
  static let step: CGFloat = 0.01
  /// How far the metal's light moves at a full tilt: up or down by `lean` of the height, turned by
  /// `turn` degrees, the glints slid by `slide` of the width and leaning `lean2` radians more.
  static let moveLean: CGFloat = 0.08, moveTurn: CGFloat = 8, moveSlide: CGFloat = 0.06, moveLean2: CGFloat = 0.14

  private static func clamp(_ v: Double) -> Double { max(-1, min(1, v)) }
  /// The light a pose asks for. Gravity points down, in the screen's axes: x to the right of the
  /// picture, y up it, z out of the glass toward the player.
  static func target(_ g: (x: Double, y: Double, z: Double)) -> (x: CGFloat, y: CGFloat) {
    let n = (g.x * g.x + g.y * g.y + g.z * g.z).squareRoot()
    guard n > 0 else { return (0, 0) }
    let roll = asin(clamp(g.x / n)) * 180 / .pi, lean = atan2(-g.z / n, -g.y / n) * 180 / .pi
    return (CGFloat(clamp(roll / fullRoll)), CGFloat(clamp((lean - restLean) / fullLean)))
  }
  /// CoreMotion's gravity (the device's axes) in the axes of the picture, as the interface is turned.
  static func screenGravity(_ g: CMAcceleration, _ o: UIInterfaceOrientation) -> (x: Double, y: Double, z: Double) {
    switch o {
    case .landscapeLeft: return (g.y, -g.x, g.z)  // the phone's top on the right
    case .landscapeRight: return (-g.y, g.x, g.z)
    case .portraitUpsideDown: return (-g.x, -g.y, g.z)
    default: return (g.x, g.y, g.z)
    }
  }
  /// True when the light moved enough to be worth a redraw.
  static func moved(_ a: LookLight, _ b: LookLight) -> Bool {
    abs(a.x - b.x) >= step || abs(a.y - b.y) >= step || abs(a.mx - b.mx) >= step || abs(a.my - b.my) >= step
  }
  /// Looks whose light follows the phone: polished metal, gold keys, and the glossy and see-through sheens.
  static func reacts(_ t: PadTheme) -> Bool {
    // A matte shell has no gloss for the sheen to run along; its metal still catches the light.
    t.texture == .metal || t.keyMetal != nil || !t.matte && [.sheen, .crystal, .afterglow, .indigo].contains(t.fx)
  }
  /// How far a glossy sweep follows a move, as a share of the body's width (at most 0.6 either way).
  static func sheenShift(_ l: LookLight) -> CGFloat { max(-0.6, min(0.6, l.mx * 0.6 + l.my * 0.3)) }

  /// The gloss sweep over a glossy shell, one on every platform (look-tilt.mjs SWEEP and sweepBand).
  /// In layout units: a band from (middle - half, 0) to (middle + half, drop), clear at both ends
  /// and the tint at `alpha` (of 255) in the middle. Its middle crosses from `lead` before the
  /// shell's left edge to `lead` after its right in `period` seconds; crystal is quicker and
  /// brighter, Afterglow warm.
  static let sweepLead: CGFloat = 400, sweepHalf: CGFloat = 180, sweepDrop: CGFloat = 160
  static let sweepPeriod: CFTimeInterval = 7, sweepCrystalPeriod: CFTimeInterval = 4.5
  static let sweepAlpha = 0x24, sweepCrystalAlpha = 0x47, sweepTint = "#ffffff", sweepAfterglowTint = "#ffd2a8"
  struct Sweep: Equatable { var from: CGPoint, to: CGPoint, tint: String, alpha: Int }
  /// The sweep `time` seconds into its run over a shell `width` units wide, moved along by the phone.
  static func sweep(_ time: CFTimeInterval, width: CGFloat, light: LookLight = .rest, fx: PadTheme.FX = .sheen) -> Sweep {
    let period = fx == .crystal ? sweepCrystalPeriod : sweepPeriod
    let phase = CGFloat(time.truncatingRemainder(dividingBy: period) / period)
    let middle = -sweepLead + phase * (width + 2 * sweepLead) + sheenShift(light) * width
    return Sweep(from: CGPoint(x: middle - sweepHalf, y: 0), to: CGPoint(x: middle + sweepHalf, y: sweepDrop),
                 tint: fx == .afterglow ? sweepAfterglowTint : sweepTint, alpha: fx == .crystal ? sweepCrystalAlpha : sweepAlpha)
  }
}

/// Smooths the light so it glides, never jitters. The metal's light starts at the still look and
/// follows the pose with a short lag; the sheen's move is the pose minus a slow follower.
struct LightFilter {
  private var light: (x: CGFloat, y: CGFloat)?
  private var fast: (x: CGFloat, y: CGFloat) = (0, 0), slow: (x: CGFloat, y: CGFloat) = (0, 0)
  private(set) var last = LookLight.rest
  mutating func step(_ target: (x: CGFloat, y: CGFloat), dt: Double) -> LookLight {
    if light == nil { light = (0, 0); fast = target; slow = target }
    let a = CGFloat(1 - exp(-max(0, dt) / LookTilt.settle)), b = CGFloat(1 - exp(-max(0, dt) / LookTilt.drift))
    var l = light!
    l.x += (target.x - l.x) * a; fast.x += (target.x - fast.x) * a; slow.x += (fast.x - slow.x) * b
    l.y += (target.y - l.y) * a; fast.y += (target.y - fast.y) * a; slow.y += (fast.y - slow.y) * b
    light = l
    last = LookLight(x: l.x, y: l.y, mx: max(-1, min(1, fast.x - slow.x)), my: max(-1, min(1, fast.y - slow.y)))
    return last
  }
  /// The light has caught up with the pose and the sheen's move has settled.
  func settled(at target: (x: CGFloat, y: CGFloat)) -> Bool {
    let e = LookTilt.step / 2
    return abs(last.x - target.x) < e && abs(last.y - target.y) < e && abs(last.mx) < e && abs(last.my) < e
  }
  mutating func reset() { light = nil; last = .rest }
}

/// The look's light on the controller: fed gravity by the app's one motion manager while a shiny
/// look is on screen, it glides at up to 60 frames a second and stops when the light has settled,
/// so a still phone draws nothing.
@MainActor final class LookTiltDriver {
  var onLight: ((LookLight) -> Void)?
  var orientation: UIInterfaceOrientation = .landscapeRight
  private var filter = LightFilter()
  private var pose: (x: CGFloat, y: CGFloat)?
  private(set) var light = LookLight.rest
  private var link: FrameLink?
  private var last: CFTimeInterval = 0
  /// A gravity sample, in the device's axes.
  func feed(_ gravity: CMAcceleration) {
    let next = LookTilt.target(LookTilt.screenGravity(gravity, orientation))
    pose = next
    guard link == nil, !filter.settled(at: next) else { return }
    last = 0
    link = FrameLink(fps: 60) { [weak self] now in self?.tick(now) }
  }
  private func tick(_ now: CFTimeInterval) {
    guard let pose else { return halt() }
    let dt = last > 0 ? min(0.1, now - last) : 1.0 / 60
    last = now
    let next = filter.step(pose, dt: dt)
    if LookTilt.moved(next, light) { light = next; onLight?(next) }
    if filter.settled(at: pose) { halt() }
  }
  private func halt() { link?.stop(); link = nil; last = 0 }
  /// Back to the still look; nothing more until the next sample.
  func stop() {
    halt()
    filter.reset()
    pose = nil
    if light != .rest { light = .rest; onLight?(.rest) }
  }
}

/// The looks' patterns, drawn as the SDK draws them (gamepad-paint.mjs): the same generator and seeds,
/// so camo falls the same way in the browser and in both apps. Boxes are in design units.
enum LookPattern {
  /// The SDK's generator: a 32-bit linear congruential sequence from a fixed seed.
  struct Random {
    var seed: UInt32
    mutating func next() -> CGFloat { seed = seed &* 1664525 &+ 1013904223; return CGFloat(seed) / 4294967296 }
  }
  static let camoColours = ["#3b4529d9", "#8a7a4fd9", "#2c2a1ed9", "#56603dd9"].map(UIColor.hex)
  static let pixelColours = ["#3b4529", "#8a7a4f", "#2c2a1e", "#56603d"].map(UIColor.hex)
  /// Camo: seventy soft-edged patches, each in the next of the look's colours.
  static func camo(_ ctx: CGContext, _ box: CGRect, _ pattern: [UIColor]?) {
    let colours = pattern.flatMap { $0.isEmpty ? nil : $0 } ?? camoColours
    var r = Random(seed: 19)
    for i in 0..<70 {
      let x = box.minX + r.next() * box.width, y = box.minY + r.next() * box.height, size = 18 + r.next() * 46
      let blob = CGMutablePath()
      for k in 0..<9 {
        let a = CGFloat(k) / 9 * .pi * 2, rr = size * (0.6 + r.next() * 0.6)
        let p = CGPoint(x: x + cos(a) * rr, y: y + sin(a) * rr * 0.7)
        if k == 0 { blob.move(to: p) } else { blob.addLine(to: p) }
      }
      blob.closeSubpath()
      ctx.addPath(blob)
      ctx.setFillColor(colours[i % colours.count].cgColor)
      ctx.fillPath()
    }
  }
  /// Pixel camouflage: camo patches on a grid of square pixels, the LCD's own kind of dot, drawn
  /// one rectangle per run of a colour, reaching a little into the next, so no hairline shows.
  static func pixels(_ ctx: CGContext, _ box: CGRect, _ pattern: [UIColor]?) {
    let colours = pattern.flatMap { $0.isEmpty ? nil : $0 } ?? pixelColours
    var r = Random(seed: 23)
    let cell = max(6, (box.width / 110).rounded()), cols = Int((box.width / cell).rounded(.up)), rows = Int((box.height / cell).rounded(.up))
    guard cols > 0, rows > 0 else { return }
    var grid = [Int](repeating: -1, count: cols * rows)
    for i in 0..<150 {
      let cx = r.next() * CGFloat(cols), cy = r.next() * CGFloat(rows), size = 1.2 + r.next() * 3.6, c = i % colours.count
      var y = Int(floor(cy - size))
      while CGFloat(y) <= cy + size {
        var x = Int(floor(cx - size * 1.5))
        while CGFloat(x) <= cx + size * 1.5 {
          defer { x += 1 }
          if x < 0 || y < 0 || x >= cols || y >= rows { continue }
          let dx = (CGFloat(x) - cx) / 1.5, dy = CGFloat(y) - cy
          if dx * dx + dy * dy <= size * size * (0.7 + r.next() * 0.6) { grid[y * cols + x] = c }
        }
        y += 1
      }
    }
    for y in 0..<rows {
      var x = 0
      while x < cols {
        let c = grid[y * cols + x]
        var end = x + 1
        while end < cols && grid[y * cols + end] == c { end += 1 }
        if c >= 0 {
          ctx.setFillColor(colours[c].cgColor)
          ctx.fill(CGRect(x: box.minX + CGFloat(x) * cell, y: box.minY + CGFloat(y) * cell, width: CGFloat(end - x) * cell + 0.6, height: cell + 0.6))
        }
        x = end
      }
    }
  }
  /// The SDK's alpha steps (a colour's alpha written as two hex digits).
  private static func alpha(_ c: UIColor, _ a: CGFloat) -> UIColor { c.withAlphaComponent((a * 255).rounded() / 255) }
  /// Polished metal, as a curved shell mirrors a bright room: a wide soft light along the top, the
  /// floor's dark band across the middle with a faint bounce under it, and a narrow glint leaning
  /// down each grip, in the metal's own light and shadow (`pattern`). At `.rest` this is the
  /// designed still look; the tilt slides and turns it within bounds that never wash the metal out.
  static func metal(_ ctx: CGContext, _ box: CGRect, _ outline: CGPath, _ theme: PadTheme, _ light: LookLight) {
    guard theme.texture == .metal else { return }
    // Matte metal is satin: its light is weaker and moves less (LookColour).
    let move = theme.matte ? LookColour.matteMotion : 1, strength = theme.matte ? LookColour.matteMetal : 1
    let w = box.width, h = box.height, tx = light.x * move, ty = light.y * move
    let glow = theme.pattern?.first ?? .white, dark = (theme.pattern?.count ?? 0) > 1 ? theme.pattern![1] : .black
    func alpha(_ c: UIColor, _ a: CGFloat) -> UIColor { Self.alpha(c, a * strength) }
    let dy = ty * LookTilt.moveLean * h, turn = -tx * LookTilt.moveTurn * .pi / 180
    ctx.saveGState()
    ctx.addPath(outline)
    ctx.clip()
    ctx.saveGState()
    ctx.translateBy(x: box.minX, y: box.minY)
    if turn != 0 { ctx.translateBy(x: w / 2, y: h / 2); ctx.rotate(by: turn); ctx.translateBy(x: -w / 2, y: -h / 2) }
    func band(_ y0: CGFloat, _ y1: CGFloat, _ c: UIColor, _ stops: [(CGFloat, CGFloat)]) {
      let rect = CGRect(x: -w * 0.3, y: h * y0 + dy, width: w * 1.6, height: h * (y1 - y0))
      ctx.saveGState()
      ctx.clip(to: rect)
      ctx.drawLinearGradient(Paint.gradient(stops.map { alpha(c, $0.1) }, stops.map(\.0)), start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
      ctx.restoreGState()
    }
    band(0, 0.44, glow, [(0, 0), (0.32, 0.8), (0.5, 0.5), (1, 0)])
    band(0.38, 0.8, dark, [(0, 0), (0.5, 0.42), (1, 0)])
    band(0.76, 1, glow, [(0, 0), (0.55, 0.32), (1, 0)])
    ctx.restoreGState()
    let stops: [(CGFloat, CGFloat)] = [(0, 0), (0.42, 0.1), (0.5, 0.55), (0.58, 0.1), (1, 0)]
    for (x, lean) in [(CGFloat(0.17), CGFloat(1)), (0.83, -1)] {
      ctx.saveGState()
      ctx.translateBy(x: box.minX + w * (x - tx * LookTilt.moveSlide), y: box.minY + h * 0.58 + dy)
      ctx.rotate(by: lean * 0.42 - tx * LookTilt.moveLean2)
      ctx.clip(to: CGRect(x: -w * 0.05, y: -h, width: w * 0.1, height: h * 2))
      ctx.drawLinearGradient(Paint.gradient(stops.map { alpha(glow, $0.1) }, stops.map(\.0)), start: CGPoint(x: -w * 0.05, y: 0), end: CGPoint(x: w * 0.05, y: 0), options: [])
      ctx.restoreGState()
    }
    ctx.restoreGState()
  }
  /// A gold key catches the light as the phone tilts: a soft spot on the cap that grows with the
  /// tilt and moves against it. Nothing at the still look.
  static func keyGlint(_ ctx: CGContext, _ path: CGPath, center c: CGPoint, radius r: CGFloat, colour: UIColor?, light: LookLight) {
    let k = min(1, hypot(light.x, light.y))
    guard let colour, k >= 0.01 else { return }
    Paint.radial(ctx, path, [alpha(colour, k * 127 / 255), colour.withAlphaComponent(0)], center: CGPoint(x: c.x - light.x * r * 0.45, y: c.y + light.y * r * 0.45), radius: r * 0.7)
  }
}
