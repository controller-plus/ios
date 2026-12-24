import UIKit

/// Practice on the controller's own LCD: each mode gets a small game that exercises every control
/// with no computer at all (a first try, and a working app for App Review). SELECT leaves.
@MainActor protocol PracticeGame: AnyObject {
  /// Advances by dt seconds with the controller's current state.
  func step(_ dt: Double, _ c: Controls)
  func draw(_ ctx: CGContext, _ r: CGRect, ink: UIColor, glow: Bool)
}

/// Shared pixel helpers for drawing on the LCD in its ink, with faint "ghost" segments.
@MainActor enum Pix {
  static func text(_ ctx: CGContext, _ s: String, _ rect: CGRect, size: CGFloat, ink: UIColor, align: NSTextAlignment = .left, glow: Bool) {
    let style = NSMutableParagraphStyle()
    style.alignment = align
    style.lineBreakMode = .byClipping
    var attrs: [NSAttributedString.Key: Any] = [.font: Theme.pixel(size, bold: true), .foregroundColor: ink, .paragraphStyle: style]
    // A translation wider than its place is drawn smaller (down to 55 %) instead of being clipped.
    if !L10n.isEnglish, rect.width > 0 {
      let wide = (s as NSString).size(withAttributes: attrs).width
      if wide > rect.width { attrs[.font] = Theme.pixel(max(size * 0.55, size * rect.width / wide), bold: true) }
    }
    let h = (s as NSString).size(withAttributes: attrs).height
    ctx.saveGState()
    if glow { ctx.setShadow(offset: .zero, blur: 4, color: ink.withAlphaComponent(0.8).cgColor) }
    (s as NSString).draw(in: CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h), withAttributes: attrs)
    ctx.restoreGState()
  }
  static func fill(_ ctx: CGContext, _ path: CGPath, _ color: UIColor) {
    ctx.addPath(path)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
  }
  static func stroke(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, _ width: CGFloat) {
    ctx.addPath(path)
    ctx.setStrokeColor(color.cgColor)
    ctx.setLineWidth(width)
    ctx.strokePath()
  }
}

/// Pad: the LCD calls a button, you press it. Every control lights while you hold it.
@MainActor final class PadPractice: PracticeGame {
  private var c = Controls(), previous = Controls()
  private var target = 0, score = 0, streak = 0, best = 0, good = 0.0, bad = 0.0, clock = 3.0
  /// What each face button shows on the controller: its letter, or its shape.
  private let legend: (Int) -> FaceLegend
  /// Standard indices the game asks for: the face buttons and the D-pad this gamepad has (all of
  /// them when it was built with fewer than two).
  private let pool: [Int]
  init(legend: @escaping (Int) -> FaceLegend, playable: Set<Int>? = nil, target: Int? = nil) {
    let every = [0, 1, 2, 3, 12, 13, 14, 15], here = every.filter { playable?.contains($0) ?? true }
    self.legend = legend
    pool = here.count > 1 ? here : every
    self.target = target ?? pool.randomElement()!
  }
  /// The call names the button in words: PRESS A, or PRESS CROSS when the buttons show shapes.
  private func name(_ i: Int) -> String { i >= 12 ? [tr("UP"), tr("DOWN"), tr("LEFT"), tr("RIGHT")][i - 12] : legend(i).shownName.shownUppercased }
  var call: String { bad > 0 ? tr("MISS") : good > 0 ? tr("NICE") : tr("PRESS {0}", name(target)) }
  func step(_ dt: Double, _ next: Controls) {
    previous = c
    c = next
    good = max(0, good - dt)
    bad = max(0, bad - dt)
    clock -= dt
    for i in [0, 1, 2, 3, 4, 5, 6, 7, 12, 13, 14, 15] where c.buttons[i] > 0.5 && previous.buttons[i] <= 0.5 {
      if i == target {
        score += 1
        streak += 1
        best = max(best, streak)
        good = 0.35
        Haptics.shared.play(.edge)
        clock = max(1.2, 3 - Double(streak) * 0.08)
        target = pool.filter { $0 != target }.randomElement()!
      } else if pool.contains(i) {
        streak = 0
        bad = 0.35
      }
    }
    if clock <= 0 {
      streak = 0
      bad = 0.35
      clock = 3
      target = pool.filter { $0 != target }.randomElement()!
    }
  }
  func draw(_ ctx: CGContext, _ r: CGRect, ink: UIColor, glow: Bool) {
    let ghost = ink.withAlphaComponent(0.13), h = r.height, w = r.width
    // The call, big, with a timer bar under it.
    Pix.text(ctx, call, CGRect(x: r.minX, y: r.minY + h * 0.06, width: w, height: h * 0.26), size: h * 0.17, ink: ink, align: .center, glow: glow)
    let bar = CGRect(x: r.minX + w * 0.2, y: r.minY + h * 0.33, width: w * 0.6, height: max(2, h * 0.035))
    Pix.fill(ctx, CGPath(rect: bar, transform: nil), ghost)
    Pix.fill(ctx, CGPath(rect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * CGFloat(max(0, min(1, clock / 3))), height: bar.height), transform: nil), ink)
    // A small pad: D-pad left, face buttons right, every control lit while held. (Only what the
    // game asks for: no shoulder bars across the diagram.)
    let s = min(w * 0.11, h * 0.15), y = r.minY + h * 0.62
    let dc = CGPoint(x: r.minX + w * 0.24, y: y)
    for (i, dx, dy) in [(12, 0.0, -1.0), (13, 0.0, 1.0), (14, -1.0, 0.0), (15, 1.0, 0.0)] {
      let cell = CGRect(x: dc.x + CGFloat(dx) * s - s / 2, y: dc.y + CGFloat(dy) * s - s / 2, width: s, height: s)
      Pix.fill(ctx, CGPath(rect: cell.insetBy(dx: 1, dy: 1), transform: nil), c.buttons[i] > 0.5 ? ink : (i == target ? ink.withAlphaComponent(0.4) : ghost))
    }
    Pix.fill(ctx, CGPath(rect: CGRect(x: dc.x - s / 2, y: dc.y - s / 2, width: s, height: s).insetBy(dx: 1, dy: 1), transform: nil), ghost)
    let fc = CGPoint(x: r.minX + w * 0.76, y: y)
    for (i, dx, dy) in [(3, 0.0, -1.0), (1, 1.0, 0.0), (0, 0.0, 1.0), (2, -1.0, 0.0)] {
      let cell = CGRect(x: fc.x + CGFloat(dx) * s * 1.05 - s * 0.45, y: fc.y + CGFloat(dy) * s * 1.05 - s * 0.45, width: s * 0.9, height: s * 0.9)
      let on = c.buttons[i] > 0.5
      Pix.fill(ctx, CGPath(ellipseIn: cell, transform: nil), on ? ink : (i == target ? ink.withAlphaComponent(0.4) : ghost))
      let mark = on ? ink.withAlphaComponent(0.15) : ink.withAlphaComponent(0.9)
      switch legend(i) {
      case .text(let letter): Pix.text(ctx, letter, cell, size: s * 0.55, ink: mark, align: .center, glow: false)
      // The little pad shows the same shapes as the buttons, about as tall and as heavy as a letter.
      case .shape(let shape): Pix.fill(ctx, FaceShapePath.outline(shape, center: CGPoint(x: cell.midX, y: cell.midY), unit: s * 0.5, stroke: max(1, s * 0.08)), mark)
      }
    }
    let left = Int((min(1,hypot(c.axes[0],c.axes[1]))*100).rounded())
    let right = Int((min(1,hypot(c.axes[2],c.axes[3]))*100).rounded())
    let readout = left + right > 0 ? "L \(left)%   R \(right)%" : tr("SCORE {0}  BEST {1}", score, best)
    Pix.text(ctx, readout, CGRect(x: r.minX, y: r.minY + h * 0.84, width: w * 0.62, height: h * 0.14), size: h * 0.075, ink: ink, glow: glow)
    Pix.text(ctx, tr("CLOSE: EXIT"), CGRect(x: r.minX + w * 0.5, y: r.minY + h * 0.84, width: w * 0.5, height: h * 0.14), size: h * 0.065, ink: ink.withAlphaComponent(0.7), align: .right, glow: false)
  }
}

/// Wheel: keep your marker in a lane that wanders, and work the pedals when the dash calls them.
@MainActor final class WheelPractice: PracticeGame {
  private var t = 0.0, steer = 0.0, gas = 0.0, brake = 0.0, inside = 0.0, pedal = 0, pedalClock = 4.0, bonus = 0.0, score = 0.0
  private var laneCentre: Double { 0.55 * sin(t * 0.7) + 0.25 * sin(t * 1.9 + 1) }
  private let laneHalf = 0.16
  func step(_ dt: Double, _ c: Controls) {
    t += dt
    steer = c.axes[0]
    gas = c.buttons[7]
    brake = c.buttons[6]
    let ok = abs(steer - laneCentre) <= laneHalf
    if ok { inside += dt; score += dt * 10 }
    pedalClock -= dt
    bonus = max(0, bonus - dt)
    // 0 coast, 1 gas, 2 brake: holding the called pedal scores extra.
    let wanted = pedal == 1 ? gas > 0.5 : pedal == 2 ? brake > 0.5 : gas < 0.1 && brake < 0.1
    if wanted { score += dt * (pedal == 0 ? 2 : 8) }
    if pedalClock <= 0 {
      pedal = (pedal + 1 + Int.random(in: 0...1)) % 3
      pedalClock = 3.5
      if wanted { bonus = 0.5; Haptics.shared.play(.edge) }
    }
  }
  func draw(_ ctx: CGContext, _ r: CGRect, ink: UIColor, glow: Bool) {
    let ghost = ink.withAlphaComponent(0.13), w = r.width, h = r.height
    let track = CGRect(x: r.minX + w * 0.04, y: r.minY + h * 0.38, width: w * 0.92, height: h * 0.3)
    let x = { (v: Double) in track.midX + CGFloat(v) * track.width / 2 }
    let lane = CGRect(x: x(laneCentre - laneHalf), y: track.minY, width: x(laneCentre + laneHalf) - x(laneCentre - laneHalf), height: track.height)
    let mx = x(steer), inLane = abs(steer - laneCentre) <= laneHalf
    // Tick marks along the track (ghost segments, like the gauges), only on open track: none
    // inside the lane window or under your marker.
    let ticks = 31, gap = track.width / CGFloat(ticks)
    for i in 0..<ticks {
      let tick = CGRect(x: track.minX + CGFloat(i) * gap + gap * 0.2, y: track.midY - 1, width: gap * 0.6, height: 2)
      if tick.maxX > lane.minX - 3 && tick.minX < lane.maxX + 3 { continue }
      if abs(tick.midX - mx) < gap { continue }
      Pix.fill(ctx, CGPath(rect: tick, transform: nil), ghost)
    }
    // The lane window.
    Pix.stroke(ctx, CGPath(rect: lane, transform: nil), ink, max(1.5, h * 0.03))
    // Your marker: a caret above and below.
    let caret = CGMutablePath()
    caret.move(to: CGPoint(x: mx, y: track.minY - 1))
    caret.addLine(to: CGPoint(x: mx - h * 0.07, y: track.minY - h * 0.12))
    caret.addLine(to: CGPoint(x: mx + h * 0.07, y: track.minY - h * 0.12))
    caret.closeSubpath()
    caret.move(to: CGPoint(x: mx, y: track.maxY + 1))
    caret.addLine(to: CGPoint(x: mx - h * 0.07, y: track.maxY + h * 0.12))
    caret.addLine(to: CGPoint(x: mx + h * 0.07, y: track.maxY + h * 0.12))
    caret.closeSubpath()
    Pix.fill(ctx, caret, ink)
    Pix.fill(ctx, CGPath(rect: CGRect(x: mx - 1.5, y: track.minY, width: 3, height: track.height), transform: nil), inLane ? ink : ink.withAlphaComponent(0.5))
    let call = [tr("COAST"), tr("GAS!"), tr("BRAKE!")][pedal]
    Pix.text(ctx, (inLane ? tr("IN LANE") : tr("STEER BACK")) + " · " + call, CGRect(x: r.minX, y: r.minY, width: w, height: h * 0.3), size: h * 0.19, ink: ink, align: .center, glow: glow || bonus > 0)
    Pix.text(ctx, tr("SCORE {0}", String(format: "%05d", Int(score))), CGRect(x: r.minX + w * 0.04, y: r.minY + h * 0.78, width: w * 0.5, height: h * 0.2), size: h * 0.14, ink: ink, glow: glow)
    Pix.text(ctx, tr("CLOSE: EXIT"), CGRect(x: r.minX + w * 0.5, y: r.minY + h * 0.78, width: w * 0.46, height: h * 0.2), size: h * 0.12, ink: ink.withAlphaComponent(0.7), align: .right, glow: false)
  }
}

/// Flight: hold your aim inside a ring that drifts, and set the throttle the panel asks for.
@MainActor final class FlightPractice: PracticeGame {
  private var t = 0.0, roll = 0.0, pitch = 0.0, throttle = 0.0, score = 0.0, want = 0.5, wantClock = 4.0
  private var ring: (x: Double, y: Double) { (0.6 * sin(t * 0.55), 0.55 * sin(t * 0.83 + 0.6)) }
  func step(_ dt: Double, _ c: Controls) {
    t += dt
    roll = c.axes[0]
    pitch = -c.axes[1]
    throttle = max(c.buttons[7], -c.axes[3])
    let r = ring
    if hypot(roll - r.x, pitch - r.y) < 0.22 { score += dt * 10 }
    if abs(throttle - want) < 0.12 { score += dt * 4 }
    wantClock -= dt
    if wantClock <= 0 {
      want = [0.25, 0.5, 0.8, 1.0].randomElement()!
      wantClock = 4
    }
  }
  func draw(_ ctx: CGContext, _ r: CGRect, ink: UIColor, glow: Bool) {
    let ghost = ink.withAlphaComponent(0.13), w = r.width, h = r.height
    let field = CGRect(x: r.minX + w * 0.2, y: r.minY + h * 0.06, width: w * 0.6, height: h * 0.78)
    let p = { (x: Double, y: Double) in CGPoint(x: field.midX + CGFloat(x) * field.width / 2, y: field.midY - CGFloat(y) * field.height / 2) }
    // A tilted horizon (roll) for feel, and the frame.
    Pix.stroke(ctx, CGPath(rect: field, transform: nil), ghost, 1)
    let a = CGFloat(-roll) * 0.6, hy = field.midY + CGFloat(pitch) * field.height * 0.3
    let horizon = CGMutablePath()
    horizon.move(to: CGPoint(x: field.minX, y: hy - tan(a) * field.width / 2))
    horizon.addLine(to: CGPoint(x: field.maxX, y: hy + tan(a) * field.width / 2))
    ctx.saveGState()
    ctx.clip(to: field)
    Pix.stroke(ctx, horizon, ink.withAlphaComponent(0.45), 1.5)
    ctx.restoreGState()
    // The ring and your aim.
    let ringCentre = p(ring.x, ring.y), rr = min(field.width, field.height) * 0.12
    Pix.stroke(ctx, CGPath(ellipseIn: CGRect(x: ringCentre.x - rr, y: ringCentre.y - rr, width: rr * 2, height: rr * 2), transform: nil), ink, max(1.5, h * 0.025))
    let aim = p(roll, pitch), inside = hypot(roll - ring.x, pitch - ring.y) < 0.22
    let cross = CGMutablePath()
    cross.move(to: CGPoint(x: aim.x - rr * 0.6, y: aim.y))
    cross.addLine(to: CGPoint(x: aim.x + rr * 0.6, y: aim.y))
    cross.move(to: CGPoint(x: aim.x, y: aim.y - rr * 0.6))
    cross.addLine(to: CGPoint(x: aim.x, y: aim.y + rr * 0.6))
    Pix.stroke(ctx, cross, inside ? ink : ink.withAlphaComponent(0.6), 2)
    // Throttle: the ask and where you are.
    let bar = CGRect(x: r.minX + w * 0.05, y: field.minY, width: w * 0.06, height: field.height)
    Pix.fill(ctx, CGPath(rect: bar, transform: nil), ghost)
    Pix.fill(ctx, CGPath(rect: CGRect(x: bar.minX, y: bar.maxY - bar.height * CGFloat(throttle), width: bar.width, height: bar.height * CGFloat(throttle)), transform: nil), ink)
    let wy = bar.maxY - bar.height * CGFloat(want)
    Pix.fill(ctx, CGPath(rect: CGRect(x: bar.minX - 3, y: wy - 1.5, width: bar.width + 6, height: 3), transform: nil), ink)
    Pix.text(ctx, inside ? tr("LOCK") : tr("AIM"), CGRect(x: r.minX + w * 0.8, y: r.minY + h * 0.08, width: w * 0.2, height: h * 0.34), size: h * 0.17, ink: ink, align: .center, glow: glow || inside)
    Pix.text(ctx, String(format: "%05d", Int(score)), CGRect(x: r.minX + w * 0.8, y: r.minY + h * 0.44, width: w * 0.2, height: h * 0.26), size: h * 0.14, ink: ink, align: .center, glow: glow)
    Pix.text(ctx, tr("CLOSE: EXIT"), CGRect(x: r.minX, y: r.minY + h * 0.86, width: w, height: h * 0.13), size: h * 0.065, ink: ink.withAlphaComponent(0.7), align: .center, glow: false)
  }
}
