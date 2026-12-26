import CoreMotion
import UIKit

/// The phone as a flight stick, drawn like the pad: a glareshield with warning lamps and the
/// LCD, an attitude instrument in a screwed bezel, a throttle lever with an afterburner gate, and
/// a guarded FIRE button with B X Y. Tilt the phone (or drag the instrument) to roll and pitch;
/// LEVEL recentres. The game sees a standard controller: left stick rolls and pitches, the right
/// stick Y (and RT) is throttle, A fires.
final class FlightView: DrawnSurface, ControlSurface {
  // The guarded key sends the bottom button. Keep its translated default until a game names it.
  private var customAction: FaceLegend? { faceLabels?.count == 4 ? legend(0) : nil }
  private var flightAction: FaceLegend { customAction ?? .text(tr("FIRE")) }

  override var playKey: LCDKey? {
    guard labelSet.confirmsAtBottom else { return super.playKey }
    return LCDKey(mark: .legend(flightAction), cap: theme.mixed ? theme.buttons[1] : theme.controlFX == .none ? .hex("#d93a3f") : theme.buttons[1], ink: theme.mixed ? theme.labels[1] : .white)
  }
  var mode: ControllerMode { .flight }

  // MARK: Geometry (design units: 460 tall, as wide as the screen)

  /// The flight deck is hardware inside the screen: the glareshield across the top, the throttle
  /// and FIRE consoles below it by the thumbs, all within `hardware` (clear of the island, the
  /// corners and the home bar), and the instrument between them. Taller screens centre the
  /// lower half.
  private var cx: CGFloat { canvas.width / 2 }
  private var dy: CGFloat { max(0, (canvas.height - 460) / 2) }
  /// The lever ends where THROTTLE still fits below it.
  private var track: CGRect { CGRect(x: edge + 88, y: min(404 + dy, hardware.maxY - 52) - 232, width: 34, height: 232) }
  /// FIRE and its keys rise on short screens so the lowest key's dish stays inside.
  private var keyShift: CGFloat { min(0, hardware.maxY - 24 - (438 + dy)) }
  /// Where the FIRE console's B X Y, their dish and the console's left side hang from.
  private var console: CGFloat { canvas.width - edge - 116 }
  /// FIRE sits in the middle of the console's room right of the dish, so its guard collar
  /// stands clear of the dish and of the console's edge by the same gap.
  private var fireC: CGPoint { CGPoint(x: (dish.maxX + pods[1].maxX) / 2, y: 304 + dy + keyShift) }
  private let fireR: CGFloat = 58
  private let keyR: CGFloat = 30
  /// Centre and standard button index; FIRE is button 0.
  private var keys: [(c: CGPoint, index: Int)] {
    [(CGPoint(x: console - 112, y: max(192, 200 + dy + keyShift)), 3), (CGPoint(x: console - 138, y: 304 + dy + keyShift), 2), (CGPoint(x: console - 112, y: 408 + dy + keyShift), 1)]
  }
  /// The dish under B X Y.
  private var dish: CGRect { CGRect(x: keys[1].c.x - keyR - 18, y: keys[0].c.y - keyR - 14, width: (keyR + 18) * 2 + 26, height: keys[2].c.y - keys[0].c.y + (keyR + 14) * 2) }
  /// The instrument takes the room between the throttle's scale and the key dish.
  private var cockpit: (min: CGFloat, max: CGFloat) { (track.maxX + 150 + 14, console - 138 - keyR - 18 - 14) }
  private var plateSize: CGFloat { min(300, max(200, cockpit.max - cockpit.min)) }
  private var centre: CGPoint { CGPoint(x: (cockpit.min + cockpit.max) / 2, y: 292 + dy) }
  private var ball: CGFloat { plateSize * 0.44 }
  private var plate: CGRect { CGRect(x: centre.x - plateSize / 2, y: centre.y - plateSize / 2, width: plateSize, height: plateSize) }
  private var hood: CGRect { CGRect(x: cx - 170, y: 8, width: 340, height: 126) }
  /// The glareshield: one module across the top, its wings ending in rounded corners inside the screen.
  private var wings: CGRect { CGRect(x: hardware.minX, y: 32, width: hardware.width, height: 76) }
  private var bezelRect: CGRect { CGRect(x: cx - 138, y: 38, width: 276, height: 82) }
  private var glass: CGRect { bezelRect.insetBy(dx: 10, dy: 8) }
  /// The dash row, as on any controller: MENU and SELECT on the left, START and LEVEL on the right.
  private var menuC: CGPoint { CGPoint(x: cx - 260, y: 60) }
  private var selectC: CGPoint { CGPoint(x: cx - 192, y: 60) }
  private var startC: CGPoint { CGPoint(x: cx + 192, y: 60) }
  private var levelC: CGPoint { CGPoint(x: cx + 260, y: 60) }
  private let menuR: CGFloat = 20
  /// The side consoles: separate modules below the glareshield, inside the screen. The throttle
  /// console starts higher, beside the hood; FIRE's starts below it.
  private var pods: [CGRect] {
    // The throttle console ends 8 units before the hood on narrow screens rather than stepping
    // around it; its scale and names keep their room.
    let b = hardware, l = min(track.maxX + 150, hood.minX - 8), r = console - 196
    return [CGRect(x: b.minX, y: 114, width: l - b.minX, height: b.maxY - 114), CGRect(x: r, y: 142, width: b.maxX - r, height: b.maxY - 142)]
  }

  // MARK: State

  private var roll = 0.0, pitch = 0.0, tilt: (roll: Double, pitch: Double) = (0, 0), last: (roll: Double, pitch: Double)?
  private(set) var throttle = 0.0, fireDown = false, keyDown = [false, false, false], levelDown = false, menuDown = false, selectDown = false, startDown = false
  private var held: (touch: ObjectIdentifier, start: CGPoint)?
  private var targets: [ObjectIdentifier: Target] = [:]
  private enum Target: Equatable { case throttle, fire, key(Int), level, menu, select, start, instrument }
  private var lastStep = 0, blink = false, blinkTimer: Timer?
  private var rollFilter = MotionSettings.filter(), pitchFilter = MotionSettings.filter(), filterLevel = MotionSettings.smoothing
  private var flyingHold = FlyingHold()

  // MARK: Parts

  private let ballClip = CALayer(), ballMask = CAShapeLayer()
  private var podsPart: PartLayer!, deck: PartLayer!, lamps: PartLayer!, levelPart: PartLayer!, menuPart: PartLayer!, selectPart: PartLayer!, startPart: PartLayer!
  private var platePart: PartLayer!, ballPart: PartLayer!, glassPart: PartLayer!
  private var leverPart: PartLayer!, firePart: PartLayer!, keyParts: [PartLayer] = []

  override init(frame: CGRect) {
    super.init(frame: frame)
    accessibilityIdentifier = "flight-mode"
    podsPart = part(0) { [weak self] ctx in self?.paintPods(ctx) }
    deck = part(1) { [weak self] ctx in self?.paintDeck(ctx) }
    lamps = part(3) { [weak self] ctx in self?.paintLamps(ctx) }
    levelPart = part(3) { [weak self] ctx in self?.paintLevel(ctx) }
    selectPart = part(3) { [weak self] ctx in guard let self else { return }; self.paintPill(ctx, self.selectC, down: self.selectDown) }
    startPart = part(3) { [weak self] ctx in guard let self else { return }; self.paintPill(ctx, self.startC, down: self.startDown) }
    menuPart = part(3) { [weak self] ctx in self?.paintMenu(ctx) }
    platePart = part(1) { [weak self] ctx in self?.paintPlate(ctx) }
    ballClip.zPosition = 2
    ballClip.mask = ballMask
    layer.addSublayer(ballClip)
    ballPart = part(0, in: ballClip) { [weak self] ctx in self?.paintBall(ctx) }
    glassPart = part(4) { [weak self] ctx in self?.paintGlass(ctx) }
    leverPart = part(3) { [weak self] ctx in self?.paintLever(ctx) }
    firePart = part(3) { [weak self] ctx in self?.paintFire(ctx) }
    keyParts = (0..<3).map { i in part(3) { [weak self] ctx in self?.paintKey(ctx, i) } }
    update()
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Layout

  override func layoutParts() {
    place(podsPart, CGRect(origin: .zero, size: canvas), pad: 0)
    place(deck, CGRect(x: 0, y: 0, width: canvas.width, height: hood.maxY + 10), pad: 0)
    place(lamps, hood, pad: 12)
    place(levelPart, CGRect(x: levelC.x - 34, y: levelC.y - 26, width: 68, height: 62), pad: 8)
    place(selectPart, CGRect(x: selectC.x - 40, y: selectC.y - 20, width: 80, height: 52), pad: 8)
    place(startPart, CGRect(x: startC.x - 40, y: startC.y - 20, width: 80, height: 52), pad: 8)
    place(menuPart, CGRect(x: menuC.x - 34, y: menuC.y - 26, width: 68, height: 62), pad: 8)
    place(platePart, plate, pad: 26)
    place(glassPart, plate, pad: 4)
    place(leverPart, CGRect(x: track.minX - 80, y: track.minY - 40, width: 230, height: track.height + 80), pad: 10)
    place(firePart, CGRect(x: fireC.x - fireR, y: fireC.y - fireR, width: fireR * 2, height: fireR * 2), pad: 30)
    for (i, k) in keys.enumerated() { place(keyParts[i], CGRect(x: k.c.x - keyR, y: k.c.y - keyR, width: keyR * 2, height: keyR * 2), pad: 16) }
    // The ball turns and slides under a round window.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    ballClip.frame = bounds
    var m = mapping
    ballMask.path = CGPath(ellipseIn: CGRect(x: centre.x - ball, y: centre.y - ball, width: ball * 2, height: ball * 2), transform: &m)
    let cv = view(centre)
    ballPart.mapping = mapping
    let span = (ball + 90 * 2.6 + 12) * 2
    let rect = CGRect(x: centre.x - span / 2, y: centre.y - span / 2, width: span, height: span)
    ballPart.setAffineTransform(.identity)
    ballPart.frame = rect.applying(mapping).integral
    ballPart.anchorPoint = CGPoint(x: (cv.x - ballPart.frame.minX) / max(1, ballPart.frame.width), y: (cv.y - ballPart.frame.minY) / max(1, ballPart.frame.height))
    ballPart.frame = rect.applying(mapping).integral
    ballPart.setNeedsDisplay()
    CATransaction.commit()
    screen.frame = glass.applying(mapping).integral
    applyAttitude()
  }

  // MARK: Colours

  private var lightPrint: Bool { theme.controlFX == .none }
  private var accent: UIColor { theme.controlFX == .none ? .hex("#ff9f1c") : (theme.controlAccent.first ?? .hex("#ff9f1c")) }
  private var metalBase: UIColor { theme.controlFX == .none ? .hex("#c4c6cc") : theme.controlFX == .neon ? .hex("#3a3b46") : theme.bumper.mix(.hex("#c4c6cc"), 0.35) }

  // MARK: Painting

  override var bodyPaths: [CGPath] { pods.enumerated().map { Kit.podPath($0.element, mirror: $0.offset == 1, canvasWidth: canvas.width, hood: hood) } + [deckPath] }
  /// The instrument plate stands on the black screen as a body of its own.
  override var glowPaths: [CGPath] { bodyPaths + [CGPath(roundedRect: plate, cornerWidth: 34, cornerHeight: 34, transform: nil)] }
  override var glowBodies: [CGPath] { glowPaths }
  private var deckPath: CGPath { Kit.dashPath(hood: hood, wings: wings) }
  private func paintPods(_ ctx: CGContext) {
    // Hardware on black: the throttle quadrant and the FIRE console are separate modules.
    for (i, _) in pods.enumerated() {
      if i == 0 {
        // The throttle quadrant: a slot and its scale.
        recess(ctx, CGPath(roundedRect: track.insetBy(dx: -40, dy: -26), cornerWidth: 30, cornerHeight: 30, transform: nil), theme.dpadRecess.shade(-0.08), depth: 1.2)
        let slot = CGPath(roundedRect: track.insetBy(dx: 8, dy: 0), cornerWidth: 9, cornerHeight: 9, transform: nil)
        ctx.addPath(slot)
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fillPath()
        Paint.inner(ctx, slot, offset: CGSize(width: 0, height: 3), blur: 4, color: UIColor.white.withAlphaComponent(0.12))
        // The afterburner gate, top tenth.
        let ab = CGRect(x: track.maxX + 20, y: track.minY, width: 10, height: track.height * 0.1)
        ctx.setFillColor(UIColor.hex("#ff7a1c").withAlphaComponent(0.85).cgColor)
        ctx.fill(ab)
        for k in 0...10 {
          let y = track.maxY - CGFloat(k) / 10 * track.height
          ctx.setFillColor(theme.print.withAlphaComponent(k % 5 == 0 ? 0.9 : 0.5).cgColor)
          ctx.fill(CGRect(x: track.maxX + 34, y: y - 1, width: k % 5 == 0 ? 18 : 10, height: 2))
        }
        // The detents are printed like a real throttle quadrant's, in English in every language (as on Android): IDLE, MIL and AB have no
        // everyday translations, and one translated mark beside two English ones read as a mistake.
        Kit.word(ctx, "AB", center: CGPoint(x: track.maxX + 80, y: track.minY + 12), size: 14, color: .hex("#ff7a1c"), light: false, tracking: 0.8, fit: 48)
        Kit.word(ctx, "MIL", center: CGPoint(x: track.maxX + 84, y: track.maxY - track.height * 0.8), size: 12, color: theme.print.shade(-0.22), light: lightPrint, tracking: 0.8, fit: 56)
        Kit.word(ctx, "IDLE", center: CGPoint(x: track.maxX + 88, y: track.maxY), size: 12, color: theme.print.shade(-0.22), light: lightPrint, tracking: 0.8, fit: 64)
        Kit.word(ctx, tr("THROTTLE"), center: CGPoint(x: track.midX, y: track.maxY + 38), size: 12, color: theme.print.shade(-0.22), light: lightPrint, tracking: 1.2, fit: 150)
      } else {
        // A guard collar around FIRE and a dish under B X Y.
        let collar = CGPath(ellipseIn: CGRect(x: fireC.x - fireR - 16, y: fireC.y - fireR - 16, width: (fireR + 16) * 2, height: (fireR + 16) * 2), transform: nil)
        recess(ctx, collar, theme.dish.shade(-0.1), depth: 1.4)
        recess(ctx, CGPath(roundedRect: dish, cornerWidth: keyR + 16, cornerHeight: keyR + 16, transform: nil), theme.dish, depth: 0.8)
        // Hazard stripes on the guard's lip.
        ctx.saveGState()
        ctx.addPath(collar)
        ctx.addPath(CGPath(ellipseIn: CGRect(x: fireC.x - fireR - 6, y: fireC.y - fireR - 6, width: (fireR + 6) * 2, height: (fireR + 6) * 2), transform: nil))
        ctx.clip(using: .evenOdd)
        for k in 0..<24 {
          let a = CGFloat(k) * .pi / 12
          ctx.setFillColor((k % 2 == 0 ? UIColor.hex("#f2c230") : UIColor.hex("#141418")).withAlphaComponent(0.85).cgColor)
          let p = CGMutablePath()
          p.move(to: fireC)
          p.addArc(center: fireC, radius: fireR + 20, startAngle: a, endAngle: a + .pi / 12, clockwise: false)
          p.closeSubpath()
          ctx.addPath(p)
          ctx.fillPath()
        }
        ctx.restoreGState()
      }
    }
  }
  private func paintDeck(_ ctx: CGContext) {
    let bezel = CGPath(roundedRect: bezelRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
    Paint.linear(ctx, bezel, [theme.bezel.shade(0.25), theme.bezel, theme.bezel.shade(-0.25)], from: CGPoint(x: 0, y: bezelRect.minY), to: CGPoint(x: 0, y: bezelRect.maxY), locations: [0, 0.4, 1])
    Paint.inner(ctx, bezel, offset: CGSize(width: 0, height: 3), blur: 4, color: UIColor.black.withAlphaComponent(0.6), keep: true)
    let g = CGPath(roundedRect: glass, cornerWidth: 6, cornerHeight: 6, transform: nil)
    ctx.addPath(g)
    ctx.setFillColor(theme.lcdBack.cgColor)
    ctx.fillPath()
    Paint.inner(ctx, g, offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.55), keep: true)
    let names = [(disconnects ? "DISCONNECT" : selectCloses ? "CLOSE" : scansOnSelect ? "SCAN QR" : "SELECT", selectC, CGFloat(30)), (scansOnSelect ? "ENTER CODE" : "START", startC, 30), ("MENU", menuC, 32), ("LEVEL", levelC, 32)]
    Kit.dashKeys(self, ctx, pills: [selectC, startC], rounds: [menuC, levelC], radius: menuR, names: names.map { ($0.0, CGPoint(x: $0.1.x, y: $0.1.y + $0.2)) })
  }
  /// Warning lamps on the glareshield: LINK (connection), AB (afterburner), STALL.
  var stallWarning: Bool { instruments.stall }
  var afterburnerOn: Bool { throttle >= 0.9 }
  private func paintLamps(_ ctx: CGContext) {
    let names = ["LINK", "AB", "STALL"], w: CGFloat = 70, gap: CGFloat = 12
    let x0 = hood.midX - (w * 3 + gap * 2) / 2
    let stall = stallWarning
    for (i, name) in names.enumerated() {
      let r = CGRect(x: x0 + CGFloat(i) * (w + gap), y: hood.minY + 6, width: w, height: 18)
      let (color, on): (UIColor, Bool) = switch i {
      case 0: (.hex(linkStatus.colorHex), linkStatus.light != .off && (linkStatus.light != .connecting || blink))
      case 1: (.hex("#ff7a1c"), afterburnerOn)
      default: (.hex("#ff3b3b"), stall && blink)
      }
      Kit.lamp(ctx, r, color: color, on: on, glow: true)
      let t = Paint.glyphs(tr(name), font: Paint.rounded(11, .black), center: CGPoint(x: r.midX, y: r.midY + 0.5), fit: w - 8)
      ctx.addPath(t)
      // Dark on a lit lamp; light on an unlit one, so the names read either way.
      ctx.setFillColor((on ? UIColor.black.withAlphaComponent(0.72) : UIColor.white.withAlphaComponent(0.7)).cgColor)
      ctx.fillPath()
    }
  }
  private func paintPill(_ ctx: CGContext, _ c: CGPoint, down: Bool) {
    let pill = CGPath(roundedRect: CGRect(x: c.x - 30, y: c.y - 12, width: 60, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil)
    let closing = (selectCloses || disconnects) && c == selectC, lit = scanning && c == selectC
    Kit.rubber(ctx, pill, base: closing ? .hex("#d93a3f") : lit ? Kit.scanLime : theme.rubber, down: down)
    if lit { Kit.scanCap(ctx, pill, center: c, thickness: 24, angle: 0, down: down) }
    if closing {
      let s: CGFloat = 5.5, x = CGMutablePath(), y = c.y + (down ? 1 : 0)
      x.move(to: CGPoint(x: c.x - s, y: y - s)); x.addLine(to: CGPoint(x: c.x + s, y: y + s))
      x.move(to: CGPoint(x: c.x + s, y: y - s)); x.addLine(to: CGPoint(x: c.x - s, y: y + s))
      ctx.addPath(x)
      ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
      ctx.setLineWidth(3)
      ctx.setLineCap(.round)
      ctx.strokePath()
    }
  }
  override func closeChanged() {
    selectPart?.setNeedsDisplay()
    startPart?.setNeedsDisplay()
    deck?.setNeedsDisplay()
  }
  override var scanPill: CGRect? { CGRect(x: selectC.x - 30, y: selectC.y - 12, width: 60, height: 24) }
  /// LEVEL: a round key with a little horizon (wings over a line).
  private func paintLevel(_ ctx: CGContext) {
    let circle = CGPath(ellipseIn: CGRect(x: levelC.x - menuR, y: levelC.y - menuR, width: menuR * 2, height: menuR * 2), transform: nil)
    Kit.rubber(ctx, circle, base: theme.rubber, down: levelDown)
    ctx.setStrokeColor(theme.print.shade(0.25).cgColor)
    ctx.setLineWidth(2.4)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: levelC.x - 11, y: levelC.y))
    ctx.addLine(to: CGPoint(x: levelC.x - 4, y: levelC.y))
    ctx.move(to: CGPoint(x: levelC.x + 4, y: levelC.y))
    ctx.addLine(to: CGPoint(x: levelC.x + 11, y: levelC.y))
    ctx.strokePath()
    ctx.setFillColor(theme.print.shade(0.25).cgColor)
    ctx.fillEllipse(in: CGRect(x: levelC.x - 2.5, y: levelC.y - 2.5, width: 5, height: 5))
  }
  private func paintMenu(_ ctx: CGContext) {
    let circle = CGPath(ellipseIn: CGRect(x: menuC.x - menuR, y: menuC.y - menuR, width: menuR * 2, height: menuR * 2), transform: nil)
    Kit.rubber(ctx, circle, base: theme.rubber, down: menuDown)
    Kit.gear(ctx, center: menuC, radius: menuR, color: theme.print.shade(0.25))
  }
  /// The square instrument plate, its screws and the bezel ring.
  private func paintPlate(_ ctx: CGContext) {
    let p = CGPath(roundedRect: plate, cornerWidth: 34, cornerHeight: 34, transform: nil)
    // The plate shades the pods under it, never the screen.
    let pods = bodyPaths.dropLast()
    Paint.drop(ctx, p, offset: CGSize(width: 0, height: 10), blur: 16, color: UIColor.black.withAlphaComponent(0.7), on: pods.dropFirst().reduce(pods.first!) { $0.union($1) })
    Paint.linear(ctx, p, [UIColor.hex("#2b2b31"), UIColor.hex("#161619")], from: CGPoint(x: 0, y: plate.minY), to: CGPoint(x: 0, y: plate.maxY))
    Kit.grain(ctx, p, seed: 23, count: 1600, alpha: 0.05)
    Paint.inner(ctx, p, offset: CGSize(width: 0, height: 3), blur: 3, color: UIColor.white.withAlphaComponent(0.18))
    for (dx, dy) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
      // On the plate's corners, whatever the plate's size.
      let c = CGPoint(x: centre.x + CGFloat(dx) * (plateSize / 2 - 26), y: centre.y + CGFloat(dy) * (plateSize / 2 - 26))
      let screw = CGPath(ellipseIn: CGRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16), transform: nil)
      Paint.radial(ctx, screw, [.hex("#d8d9de"), .hex("#6b6c74"), .hex("#2c2d33")], center: CGPoint(x: c.x - 2, y: c.y - 2), radius: 10)
      ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.6).cgColor)
      ctx.setLineWidth(2)
      ctx.move(to: CGPoint(x: c.x - 5, y: c.y - 5))
      ctx.addLine(to: CGPoint(x: c.x + 5, y: c.y + 5))
      ctx.strokePath()
    }
    let ring = CGMutablePath()
    ring.addEllipse(in: CGRect(x: centre.x - ball - 14, y: centre.y - ball - 14, width: (ball + 14) * 2, height: (ball + 14) * 2))
    ring.addEllipse(in: CGRect(x: centre.x - ball, y: centre.y - ball, width: ball * 2, height: ball * 2))
    ctx.saveGState()
    ctx.addPath(ring)
    ctx.clip(using: .evenOdd)
    let box = CGRect(x: centre.x - ball - 14, y: centre.y - ball - 14, width: (ball + 14) * 2, height: (ball + 14) * 2)
    ctx.drawLinearGradient(Paint.gradient([metalBase.shade(0.3), metalBase.shade(-0.35), metalBase.shade(0.1)], [0, 0.6, 1]), start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY), options: [])
    ctx.restoreGState()
  }
  /// The ball: sky, ground, horizon, pitch ladder and the roll pointer. It turns with roll and
  /// slides with pitch.
  private func paintBall(_ ctx: CGContext) {
    let span = (ball + 90 * 2.6 + 12) * 2, box = CGRect(x: centre.x - span / 2, y: centre.y - span / 2, width: span, height: span)
    let sky = CGRect(x: box.minX, y: box.minY, width: span, height: span / 2), ground = CGRect(x: box.minX, y: centre.y, width: span, height: span / 2)
    Paint.linear(ctx, CGPath(rect: sky, transform: nil), [.hex("#0d3a7a"), .hex("#2f7fd6"), .hex("#7ab8f0")], from: CGPoint(x: 0, y: centre.y - ball * 1.6), to: CGPoint(x: 0, y: centre.y), locations: [0, 0.75, 1])
    Paint.linear(ctx, CGPath(rect: ground, transform: nil), [.hex("#8a5a2e"), .hex("#5c391a"), .hex("#2e1c0c")], from: CGPoint(x: 0, y: centre.y), to: CGPoint(x: 0, y: centre.y + ball * 1.6), locations: [0, 0.3, 1])
    ctx.setFillColor(UIColor.white.cgColor)
    ctx.fill(CGRect(x: box.minX, y: centre.y - 1.5, width: span, height: 3))
    // Pitch ladder every 10 degrees (one degree is 2.6 units).
    ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.9).cgColor)
    ctx.setLineWidth(2)
    for step in [-30, -20, -10, 10, 20, 30] {
      let y = centre.y - CGFloat(step) * 2.6, w: CGFloat = step % 20 == 0 ? 74 : 44
      ctx.move(to: CGPoint(x: centre.x - w / 2, y: y))
      ctx.addLine(to: CGPoint(x: centre.x + w / 2, y: y))
      ctx.strokePath()
      if step % 20 == 0 || abs(step) == 10 {
        for side in [-1.0, 1.0] {
          let n = Paint.glyphs("\(abs(step))", font: Paint.rounded(12, .heavy), center: CGPoint(x: centre.x + CGFloat(side) * (w / 2 + 14), y: y))
          ctx.addPath(n)
          ctx.setFillColor(UIColor.white.withAlphaComponent(0.85).cgColor)
          ctx.fillPath()
        }
      }
    }
    // Roll pointer at the top.
    let tip = CGPoint(x: centre.x, y: centre.y - ball + 18)
    let tri = CGMutablePath()
    tri.move(to: tip)
    tri.addLine(to: CGPoint(x: tip.x - 9, y: tip.y + 15))
    tri.addLine(to: CGPoint(x: tip.x + 9, y: tip.y + 15))
    tri.closeSubpath()
    ctx.addPath(tri)
    ctx.setFillColor(UIColor.white.cgColor)
    ctx.fillPath()
  }
  /// Fixed marks over the ball: the roll scale, the aircraft symbol, and glass.
  private func paintGlass(_ ctx: CGContext) {
    let c = centre
    ctx.saveGState()
    ctx.setStrokeColor(UIColor.white.cgColor)
    ctx.setLineWidth(2.5)
    for deg in [-60, -45, -30, -20, -10, 0, 10, 20, 30, 45, 60] {
      let a = CGFloat(deg - 90) * .pi / 180, r1 = ball - 2, r2 = r1 - (deg % 30 == 0 ? 16 : 9)
      ctx.move(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
      ctx.addLine(to: CGPoint(x: c.x + cos(a) * r2, y: c.y + sin(a) * r2))
    }
    ctx.strokePath()
    // The aircraft: wings and a centre dot, in the accent colour.
    let wing = CGMutablePath()
    wing.addPath(CGPath(roundedRect: CGRect(x: c.x - 86, y: c.y - 4, width: 52, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil))
    wing.addPath(CGPath(roundedRect: CGRect(x: c.x + 34, y: c.y - 4, width: 52, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil))
    wing.move(to: CGPoint(x: c.x - 34, y: c.y))
    wing.addLine(to: CGPoint(x: c.x - 16, y: c.y + 16))
    wing.addLine(to: CGPoint(x: c.x, y: c.y))
    wing.addLine(to: CGPoint(x: c.x + 16, y: c.y + 16))
    wing.addLine(to: CGPoint(x: c.x + 34, y: c.y))
    ctx.addPath(wing)
    ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.7).cgColor)
    ctx.setStrokeColor(accent.cgColor)
    ctx.setLineWidth(5)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.addPath(wing)
    ctx.setFillColor(accent.cgColor)
    ctx.fillPath()
    ctx.fillEllipse(in: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10))
    ctx.restoreGState()
    // Glass: inner shadow at the rim and a soft reflection.
    let window = CGPath(ellipseIn: CGRect(x: c.x - ball, y: c.y - ball, width: ball * 2, height: ball * 2), transform: nil)
    Paint.inner(ctx, window, offset: CGSize(width: 0, height: 6), blur: 14, color: UIColor.black.withAlphaComponent(0.75))
    let shine = CGPath(ellipseIn: CGRect(x: c.x - ball * 0.75, y: c.y - ball * 0.92, width: ball * 1.5, height: ball * 0.8), transform: nil)
    Paint.linear(ctx, shine, [UIColor.white.withAlphaComponent(0.2), UIColor.white.withAlphaComponent(0)], from: CGPoint(x: c.x, y: c.y - ball * 0.92), to: CGPoint(x: c.x, y: c.y - ball * 0.15))
    if effectsOn {
      ctx.addPath(CGPath(ellipseIn: CGRect(x: c.x - ball - 7, y: c.y - ball - 7, width: (ball + 7) * 2, height: (ball + 7) * 2), transform: nil))
      ctx.setStrokeColor(accent.withAlphaComponent(0.8).cgColor)
      ctx.setLineWidth(2.5)
      ctx.setShadow(offset: .zero, blur: 10, color: accent.cgColor)
      ctx.strokePath()
    }
  }
  private var leverY: CGFloat { track.maxY - CGFloat(throttle) * track.height }
  private func paintLever(_ ctx: CGContext) {
    let y = leverY, knob = CGRect(x: track.midX - 62, y: y - 24, width: 124, height: 48)
    // The stem and the T-handle grip.
    let stem = CGPath(roundedRect: CGRect(x: track.midX - 7, y: y, width: 14, height: track.maxY - y + 10), cornerWidth: 7, cornerHeight: 7, transform: nil)
    Kit.metal(ctx, stem, base: metalBase, angle: 90)
    let grip = CGPath(roundedRect: knob, cornerWidth: 22, cornerHeight: 22, transform: nil)
    Paint.drop(ctx, grip, offset: CGSize(width: 0, height: 8), blur: 10, color: UIColor.black.withAlphaComponent(0.65))
    let rubber = theme.mixed ? theme.stick : UIColor.hex("#232229")
    Paint.linear(ctx, grip, [rubber.shade(1.2), rubber.shade(0.2), rubber.shade(-0.3)], from: CGPoint(x: 0, y: knob.minY), to: CGPoint(x: 0, y: knob.maxY))
    for k in 0..<7 {
      let x = knob.minX + 22 + CGFloat(k) * 13.5
      ctx.setFillColor(UIColor.black.withAlphaComponent(0.45).cgColor)
      ctx.fill(CGRect(x: x, y: knob.minY + 9, width: 4, height: knob.height - 18))
    }
    let stripe = CGPath(roundedRect: CGRect(x: knob.minX + 6, y: knob.midY - 3, width: 14, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)
    ctx.addPath(stripe)
    ctx.setFillColor((throttle >= 0.9 ? UIColor.hex("#ff7a1c") : accent).cgColor)
    if throttle >= 0.9 { ctx.setShadow(offset: .zero, blur: 10, color: UIColor.hex("#ff7a1c").cgColor) }
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    Paint.inner(ctx, grip, offset: CGSize(width: 0, height: 3), blur: 3, color: UIColor.white.withAlphaComponent(0.25))
    Kit.lookRim(ctx,grip,theme.stickRim)
    if throttle >= 0.9 {
      Paint.drop(ctx, grip, offset: .zero, blur: 14, color: UIColor.hex("#ff7a1c").withAlphaComponent(0.9))
    }
  }
  private func paintFire(_ ctx: CGContext) {
    Kit.faceKey(ctx, center: fireC, radius: fireR, color: theme.mixed ? theme.buttons[1] : theme.controlFX == .none ? .hex("#d93a3f") : theme.buttons[1], legend: flightAction, labelColor: theme.mixed ? theme.labels[1] : .white, down: fireDown, neon: theme.controlFX == .neon && !theme.mixed, mixed: theme.mixed, rim: theme.buttonRims[1], legendHidden: hidesLegends, ownWord: customAction == nil)
  }
  private func paintKey(_ ctx: CGContext, _ i: Int) {
    let k = keys[i]
    let pos = colourPosition(k.index)
    Kit.faceKey(ctx, center: k.c, radius: keyR, color: theme.buttons[pos], legend: legend(k.index), labelColor: theme.labels[pos], down: keyDown[i], neon: theme.controlFX == .neon && !theme.mixed, mixed: theme.mixed, rim: theme.buttonRims[pos], legendHidden: hidesLegends)
  }

  // MARK: Effects

  override func configureAttract() {
    blinkTimer?.invalidate()
    blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        self.blink.toggle()
        self.lamps.setNeedsDisplay()
      }
    }
  }
  override func lightChanged() { lamps.setNeedsDisplay() }
  override func instrumentsChanged() {
    super.instrumentsChanged()
    lamps?.setNeedsDisplay()
    applyAttitude()
  }
  override func removeFromSuperview() {
    blinkTimer?.invalidate()
    super.removeFromSuperview()
  }

  // MARK: Attitude

  /// Captures and the demo: hold the attitude and throttle, ignoring the sensors.
  private(set) var posed = false
  func pose(roll: Double? = nil, pitch: Double? = nil, throttle: Double? = nil) {
    posed = true
    if let roll { self.roll = max(-1, min(1, roll)); tilt.roll = self.roll }
    if let pitch { self.pitch = max(-1, min(1, pitch)); tilt.pitch = self.pitch }
    if let throttle { self.throttle = max(0, min(1, throttle)); leverPart.setNeedsDisplay() }
    update()
  }
  func demoFire(_ down: Bool) { demoPress(0, down) }
  /// The demo presses FIRE (0), a face key (1-3), SELECT (8), START (9), LEVEL (10) or MENU (16).
  func demoPress(_ index: Int, _ down: Bool) {
    if index == 0 { fireDown = down; firePart.setNeedsDisplay() }
    if let i = keys.firstIndex(where: { $0.index == index }) { keyDown[i] = down; keyParts[i].setNeedsDisplay() }
    if index == 8 { selectDown = down; selectPart.setNeedsDisplay() }
    if index == 9 { startDown = down; startPart.setNeedsDisplay() }
    if index == 10 { levelDown = down; levelPart.setNeedsDisplay() }
    if index == 16 { menuDown = down; menuPart.setNeedsDisplay() }
    if down { Haptics.shared.play(.button) }
    update()
  }
  func motion(_ g: CMAcceleration) {
    guard !posed, MotionSettings.tiltFlight, held == nil else { return }
    guard let r = screenAngle(g) else { loseMotion(); return }
    let p = faceUpAngle(g), level = levelAngle(interfaceOrientation)
    last = (r, p)
    if MotionSettings.flightLevel == nil {
      // The stick rests until the phone is held to fly.
      guard let hold = flyingHold.settle(roll: wrapDegrees(r - level), pitch: p, at: CACurrentMediaTime()) else {
        if roll != 0 || pitch != 0 { tilt = (0, 0); roll = 0; pitch = 0; update() }
        return
      }
      MotionSettings.flightLevel = (0, hold)
    }
    let cal = MotionSettings.flightLevel ?? (0, p)
    if filterLevel != MotionSettings.smoothing {
      filterLevel = MotionSettings.smoothing
      rollFilter = MotionSettings.filter()
      pitchFilter = MotionSettings.filter()
    }
    let t = CACurrentMediaTime(), range = MotionSettings.flightRange
    var rollDegrees = wrapDegrees(r - level - cal.roll), pitchDegrees = p - cal.pitch
    if let smoothed = rollFilter?.callAsFunction(rollDegrees, at: t) { rollDegrees = smoothed }
    if let smoothed = pitchFilter?.callAsFunction(pitchDegrees, at: t) { pitchDegrees = smoothed }
    let rr = max(-1, min(1, rollDegrees / range))
    let forward = pitchDegrees / (range * 0.875)
    tilt = (rr, max(-1, min(1, MotionSettings.invertPitch ? forward : -forward)))
    if held == nil { roll = tilt.roll; pitch = tilt.pitch; update() }
  }
  func loseMotion() {
    guard last != nil else { return }
    last = nil; rollFilter = MotionSettings.filter(); pitchFilter = MotionSettings.filter(); flyingHold = FlyingHold()
    tilt = (0,0)
    if held == nil { roll = 0; pitch = 0; update() }
  }
  func recenter() {
    if MotionSettings.tiltFlight, let last {
      let r = wrapDegrees(last.roll - levelAngle(interfaceOrientation))
      MotionSettings.flightLevel = (abs(r) < 4 ? 0 : r, last.pitch)
    }
    rollFilter = MotionSettings.filter()
    pitchFilter = MotionSettings.filter()
    tilt = (0, 0)
    roll = 0
    pitch = 0
    Theme.success()
    screen.say(tr("Level"), seconds: 1)
    update()
  }
  func restoreThrottle(_ value: Double) { throttle = max(0,min(1,value)); leverPart.setNeedsDisplay(); update() }
  func reset() {
    fireDown = false
    keyDown = [false, false, false]
    levelDown = false
    menuDown = false
    selectDown = false
    startDown = false
    held = nil
    targets = [:]
    roll = 0; pitch = 0; tilt = (0,0); last = nil; rollFilter = MotionSettings.filter(); pitchFilter = MotionSettings.filter()
    parts.forEach { $0.setNeedsDisplay() }
    update()
  }
  private func applyAttitude() {
    guard ballPart != nil else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let attitude = instruments.displayAttitude(roll: roll, pitch: pitch)
    let lift = CGFloat(attitude.pitch) * 2.6 * scale
    ballPart.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(-attitude.roll * .pi / 180)).translatedBy(x: 0, y: lift))
    CATransaction.commit()
  }
  private func update() {
    applyAttitude()
    let q = { (v: Double) in (v * 20).rounded() / 20 }
    screen.gauges = [LCDScreen.Gauge(label: tr("ROLL"), value: q(roll), signed: true), LCDScreen.Gauge(label: tr("PTCH"), value: q(-pitch), signed: true), LCDScreen.Gauge(label: tr("THR"), value: q(throttle))]
    screen.gaugeTag = throttle >= 0.9 ? "AB" : (MotionSettings.tiltFlight && last != nil && held == nil ? tr("TILT") : tr("DRAG"))
    lamps.setNeedsDisplay()
    emit()
  }
  private func emit() {
    var c = Controls()
    c.axes[0] = roll
    c.axes[1] = pitch
    c.axes[3] = -throttle  // Full throttle is the right stick pushed up.
    c.buttons[7] = MotionSettings.triggerThrottle ? throttle : 0
    c.buttons[0] = fireDown ? 1 : 0
    for (i, k) in keys.enumerated() { c.buttons[k.index] = keyDown[i] ? 1 : 0 }
    c.buttons[8] = selectDown ? 1 : 0
    c.buttons[9] = startDown ? 1 : 0
    emitInput(c)
  }

  // MARK: Touch

  private var dashHits: [CGRect] { Kit.dashHits([menuC,selectC,startC,levelC],scale:scale,canvas:canvas) }
  private func target(at p: CGPoint) -> Target? {
    if hypot(p.x - fireC.x, p.y - fireC.y) < fireR + 18 { return .fire }
    for (i, k) in keys.enumerated() where hypot(p.x - k.c.x, p.y - k.c.y) < keyR + 14 { return .key(i) }
    if dashHits[3].contains(p) { return .level }
    if dashHits[0].contains(p) { return .menu }
    if dashHits[1].contains(p) { return .select }
    if dashHits[2].contains(p) { return .start }
    if CGRect(x: track.minX - 90, y: track.minY - 50, width: 230, height: track.height + 100).contains(p) { return .throttle }
    if !MotionSettings.tiltFlight || last == nil, hypot(p.x - centre.x, p.y - centre.y) < ball + 16 { return .instrument }
    return nil
  }
  private func setThrottle(_ y: CGFloat) {
    let v = Double(min(1, max(0, (track.maxY - y) / track.height)))
    let step = Int(min(10, max(0, v * 10 + (v*10 < Double(lastStep) ? 0.15 : 0))))
    if lastStep < 9 && step >= 9 { Haptics.shared.play(.edge) }
    else if step != lastStep { Haptics.shared.tick() }
    lastStep = step
    throttle = v
    leverPart.setNeedsDisplay()
  }
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    touchAt = touches.map { $0.timestamp*1000 }.max()
    defer { touchAt = nil }
    for t in touches {
      let p = design(t.location(in: self))
      guard let target = target(at: p), !targets.values.contains(target) else { continue }
      targets[ObjectIdentifier(t)] = target
      switch target {
      case .fire: fireDown = true; firePart.setNeedsDisplay(); PressFeedback.press(.button); pixelBurst(firePart, color: theme.controlFX == .none ? .hex("#d93a3f") : theme.buttons[1])
      case .key(let i): keyDown[i] = true; keyParts[i].setNeedsDisplay(); PressFeedback.press(.button); pixelBurst(keyParts[i], color: theme.buttons[colourPosition(keys[i].index)])
      case .level: levelDown = true; levelPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .menu: menuDown = true; menuPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .select: selectDown = true; selectPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .start: startDown = true; startPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .throttle: setThrottle(p.y)
      case .instrument: held = (ObjectIdentifier(t), p)
      }
    }
    update()
  }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    touchAt = touches.map { $0.timestamp*1000 }.max()
    defer { touchAt = nil }
    var changed = false
    for t in touches {
      guard let target = targets[ObjectIdentifier(t)] else { continue }
      let p = design(t.location(in: self))
      switch target {
      case .throttle: setThrottle(p.y); changed = true
      case .instrument:
        guard let h = held, h.touch == ObjectIdentifier(t) else { continue }
        let half = ball * 0.9
        roll = max(-1, min(1, Double((p.x - h.start.x) / half)))
        pitch = max(-1, min(1, Double((p.y - h.start.y) / half) * (MotionSettings.invertPitch ? -1 : 1)))
        changed = true
      default: break
      }
    }
    if changed { update() }
  }
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches, cancelled: true) }
  private func finish(_ touches: Set<UITouch>, cancelled: Bool = false) {
    touchAt = touches.map { $0.timestamp*1000 }.max()
    defer { touchAt = nil }
    for t in touches {
      guard let target = targets.removeValue(forKey: ObjectIdentifier(t)) else { continue }
      switch target {
      case .fire: fireDown = false; firePart.setNeedsDisplay(); Haptics.shared.play(.release)
      case .key(let i): keyDown[i] = false; keyParts[i].setNeedsDisplay(); Haptics.shared.play(.release)
      case .level: levelDown = false; levelPart.setNeedsDisplay(); if !cancelled { recenter() }
      case .menu: menuDown = false; menuPart.setNeedsDisplay(); if !cancelled { onMenu?() }
      case .select: selectDown = false; selectPart.setNeedsDisplay()
      case .start: startDown = false; startPart.setNeedsDisplay()
      case .throttle: break  // The lever stays where it was left.
      case .instrument:
        if held?.touch == ObjectIdentifier(t) {
          held = nil
          if MotionSettings.tiltFlight { roll = tilt.roll; pitch = tilt.pitch } else { roll = 0; pitch = 0 }
        }
      }
    }
    update()
  }

  // MARK: Accessibility

  private var accessibleKeys = [String: UIAccessibilityElement]()
  override var accessibilityElements: [Any]? {
    get {
      var items: [UIAccessibilityElement] = []
      func element(_ label: String, _ id: String, _ rect: CGRect) {
        let e = accessibleKeys[id] ?? UIAccessibilityElement(accessibilityContainer: self)
        accessibleKeys[id] = e
        e.accessibilityLabel = label
        e.accessibilityIdentifier = id
        e.accessibilityTraits = .button
        e.accessibilityFrameInContainerSpace = rect.applying(mapping)
        items.append(e)
      }
      element(customAction?.spokenName ?? tr("Fire"), "flight.fire", CGRect(x: fireC.x - fireR, y: fireC.y - fireR, width: fireR * 2, height: fireR * 2))
      for k in keys { element(legend(k.index).spokenName, "flight.button\(k.index)", CGRect(x: k.c.x - keyR, y: k.c.y - keyR, width: keyR * 2, height: keyR * 2)) }
      element(tr("Throttle"), "flight.throttle", track)
      element(tr("Level"), "flight.level", dashHits[3])
      element(disconnects ? tr("Disconnect") : scansOnSelect ? tr("Scan QR code") : tr("Select"), "flight.select", dashHits[1])
      element(scansOnSelect ? tr("Enter code") : tr("Start"), "flight.start", dashHits[2])
      element(tr("Menu"), "Controller options", dashHits[0])
      return [screen] + items
    }
    set {}
  }
}
