import CoreMotion
import UIKit

/// The phone as a flight stick: a whole gamepad with an attitude instrument in its middle. The
/// throttle stands at the left edge and stays where it is left; pulled below zero it brakes and
/// springs back. A D-pad lies where the left thumb rests, the guarded FIRE button with B X Y
/// under the right one, L and R at the ends of the glareshield under the index fingers. Tilt the
/// phone (or drag the instrument) to roll and pitch; LEVEL recentres. The game sees a standard
/// controller: left stick rolls and pitches, the right stick Y (and RT) is throttle, LT brakes. A game
/// that says what it uses (`cockpit`) has one or two big buttons of its own beside the throttle and
/// under the right thumb instead, and a wider display.
final class FlightView: DrawnSurface, ControlSurface {
  // The guarded key sends the bottom button. Keep its translated default until a game names it.
  private var customAction: FaceLegend? { faceLabels?.count == 4 ? legend(0) : nil }
  private var flightAction: FaceLegend { customAction ?? .text(tr("FIRE")) }

  override var playKey: LCDKey? {
    guard labelSet.confirmsAtBottom else { return super.playKey }
    return LCDKey(mark: .legend(flightAction), cap: .hex("#b91d27"), ink: .hex("#f5e6e2"))
  }
  var mode: ControllerMode { .flight }

  // MARK: Geometry (design units: 460 tall, as wide as the screen)

  /// The flight deck is hardware inside the screen: the glareshield across the top, the throttle
  /// and FIRE consoles below it by the thumbs, all within `hardware` (clear of the island, the
  /// corners and the home bar), and the instrument between them. Taller screens centre the
  /// lower half.
  private var cx: CGFloat { canvas.width / 2 }
  private var dy: CGFloat { max(0, (canvas.height - 460) / 2) }
  private var podW: CGFloat { min(cockpit == nil ? 294 : 310, cx - hardware.minX - 130) }
  private var dash: CockpitDash { CockpitDash(bounds: hardware, width: canvas.width) }
  private var dishR: CGFloat { (podW - 114) / 2 }
  private var crossC: CGPoint { CGPoint(x: hardware.minX + podW - 8 - dishR, y: (136 + hardware.maxY) / 2) }
  private var arm: CGFloat { dishR * 0.83 }
  /// The throttle's well by the edge, as high as the wheel's pedals; THROTTLE fits below it.
  private var well: CGRect { let b = min(432 + dy, hardware.maxY - 38); return CGRect(x: hardware.minX + 14, y: b - 243, width: 76, height: 243) }
  /// The lever's middle from zero up to full, and below zero the brake it springs back from.
  private var track: CGRect { CGRect(x: well.minX, y: well.minY + 28, width: well.width, height: well.height - 28 - 28 - brakeRoom) }
  private let brakeRoom: CGFloat = 46
  /// L and R, set into the ends of the glareshield. A narrow or notched screen (the closed Duo) leaves
  /// less room before MENU: the keys get narrower there and never touch its well.
  private var endW: CGFloat { min(122, menuC.x - menuR - 13 - (hardware.minX + 11)) }
  private func endRect(_ i: Int) -> CGRect { CGRect(x: i == 0 ? hardware.minX + 11 : hardware.maxX - 11 - endW, y: 45, width: endW, height: 70) }
  /// FIRE and its keys rise on short screens so the lowest key's dish stays inside.
  private var keyShift: CGFloat { min(0, hardware.maxY - 24 - (438 + dy)) }
  /// Where the FIRE console's B X Y, their dish and the console's left side hang from.
  private var console: CGFloat { canvas.width - edge - 116 }
  /// FIRE sits in the middle of the console's room right of the dish, so its guard collar
  /// stands clear of the dish and of the console's edge by the same gap.
  private var fireC: CGPoint { CGPoint(x: (dish.maxX + pods[1].maxX) / 2, y: bow.mid) }
  private let fireR: CGFloat = 58
  private var fireMount: CGFloat { fireR + 16 }
  /// B X Y stand in a bow, the middle one halfway. In a short window they get smaller and never touch.
  private var bow: (top: CGFloat, mid: CGFloat, low: CGFloat, keyR: CGFloat) {
    let top = max(192, 200 + dy + keyShift), low = 408 + dy + keyShift
    return (top, (top + low) / 2, low, min(42, hypot(26, (low - top) / 2) / 2 - 2))
  }
  private var keyR: CGFloat { bow.keyR }
  /// Centre and standard button index; FIRE is button 0. None on a game's own flight stick.
  private var keys: [(c: CGPoint, index: Int)] {
    let b = bow
    return cockpit != nil ? [] : [(CGPoint(x: console - 112, y: b.top), 3), (CGPoint(x: console - 138, y: b.mid), 2), (CGPoint(x: console - 112, y: b.low), 1)]
  }
  /// The dish under B X Y.
  private var dish: CGRect { CGRect(x: keys[1].c.x - keyR - 6, y: keys[0].c.y - keyR - 6, width: (keyR + 6) * 2 + 26, height: keys[2].c.y - keys[0].c.y + (keyR + 6) * 2) }
  /// A game's own big buttons: beside the throttle, and on the whole console under the right thumb.
  private var bigKeys: [[BigKey]] {
    if let practiceLayout { return practiceLayout.keys }
    guard let cockpit else { return [] }
    let b = (hardware.maxY - 136) / 2 - 8, right = podW - 20
    return [BigKey.places(cockpit.left, in: crossC, a: dishR, b: b, left: true),
      BigKey.places(cockpit.right, in: CGPoint(x: hardware.maxX - right / 2, y: crossC.y), a: right / 2 - 10, b: b, left: false)]
  }
  /// The instrument takes the room between the throttle's console and the key dish, which a camera
  /// in the corner of a short screen (the closed Duo) makes narrow.
  private var room: (min: CGFloat, max: CGFloat) {
    guard cockpit != nil else { return (hardware.minX + podW + 10, console - 200) }
    return (pods[0].maxX + 10, (pods.count > 1 ? pods[1].minX : hardware.maxX) - 10)
  }
  private var plateSize: CGFloat { practiceLayout?.plate.width ?? (min(300, max(160, room.max - room.min))) }
  private var centre: CGPoint { if let p = practiceLayout?.plate { return CGPoint(x: p.midX, y: p.midY) }; return CGPoint(x: (room.min + room.max) / 2, y: 292 + dy) }
  private var ball: CGFloat { plateSize * 0.44 }
  /// The instrument is drawn for a plate of 300. On a smaller one its ring, screws, ladder and
  /// aircraft shrink with it, so nothing stands over the edge.
  private var plateScale: CGFloat { plateSize / 300 }
  private func onPlate(_ ctx: CGContext, _ draw: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: centre.x, y: centre.y); ctx.scaleBy(x: plateScale, y: plateScale); ctx.translateBy(x: -centre.x, y: -centre.y)
    draw()
    ctx.restoreGState()
  }
  private var plate: CGRect { CGRect(x: centre.x - plateSize / 2, y: centre.y - plateSize / 2, width: plateSize, height: plateSize) }
  private var hood: CGRect { practiceLayout?.display.bezel ?? (cockpit == nil ? CGRect(x: cx - 170, y: 8, width: 340, height: 120) : dash.hood) }
  /// The glareshield: one module across the top, its wings ending in rounded corners inside the screen.
  private var wings: CGRect { CGRect(x: hardware.minX, y: 32, width: hardware.width, height: 96) }
  private var bezelRect: CGRect { practiceLayout?.display.bezel ?? (cockpit == nil ? CGRect(x: cx - 138, y: 37, width: 276, height: 82) : CGRect(x: hood.minX + 20, y: 37, width: hood.width - 40, height: 82)) }
  private var glass: CGRect { practiceLayout?.display.glass ?? (bezelRect.insetBy(dx: 10, dy: 8)) }
  /// The dash row, as on any controller: MENU and SELECT on the left, START and LEVEL on the right.
  /// A game's own dash has MENU and LEVEL on the left and START alone on the right.
  private var menuC: CGPoint { practiceLayout?.menu ?? (cockpit == nil ? CGPoint(x: cx - 260, y: 70) : dash.menu) }
  private var selectC: CGPoint { practiceLayout?.close ?? (CGPoint(x: cx - 192, y: 70)) }
  private var startC: CGPoint { practiceLayout?.start ?? (cockpit == nil ? CGPoint(x: cx + 192, y: 70) : dash.start) }
  private var levelC: CGPoint { practiceLayout?.center ?? (cockpit == nil ? CGPoint(x: cx + 260, y: 70) : dash.centre) }
  private let menuR: CGFloat = 20
  /// The side consoles: separate modules below the glareshield, inside the screen. The throttle
  /// console starts higher, beside the hood; FIRE's starts below it.
  /// A game's own console is as wide as its buttons need; without one on the right there is none.
  private var pods: [CGRect] {
    if let practiceLayout { return practiceLayout.pods }
    let b = hardware, l = b.minX + podW, r = console - 196
    if let cockpit {
      let left = CGRect(x: b.minX, y: 136, width: cockpit.left.isEmpty ? 104 : podW, height: b.maxY - 136)
      return cockpit.right.isEmpty ? [left] : [left, CGRect(x: b.maxX - podW + 20, y: 136, width: podW - 20, height: b.maxY - 136)]
    }
    return [CGRect(x: b.minX, y: 136, width: l - b.minX, height: b.maxY - 136), CGRect(x: r, y: 136, width: b.maxX - r, height: b.maxY - 136)]
  }

  // MARK: State

  private var roll = 0.0, pitch = 0.0, tilt: (roll: Double, pitch: Double) = (0, 0), last: (roll: Double, pitch: Double)?
  private(set) var throttle = 0.0, keyDown = [false, false, false], levelDown = false, menuDown = false, selectDown = false
  private var airBrake = 0.0, endDown = [false, false], dirs: Set<Int> = []
  private var held: (touch: ObjectIdentifier, start: CGPoint)?
  private(set) var fireDown = false {
    didSet { if oldValue != fireDown { firePart?.set(down: fireDown) } }
  }
  private(set) var startDown = false {
    didSet { if oldValue != startDown { updateStart(startPart, down: startDown) } }
  }
  private var targets: [ObjectIdentifier: Target] = [:]
  private enum Target: Equatable { case throttle, fire, key(Int), big(Int), end(Int), cross, level, menu, select, start, instrument }
  private var lastStep = 0, blink = false, blinkTimer: Timer?
  private var rollFilter = MotionSettings.filter(), pitchFilter = MotionSettings.filter(), filterLevel = MotionSettings.smoothing
  private var flyingHold = FlyingHold()

  // MARK: Parts

  private let ballClip = CALayer(), ballMask = CAShapeLayer()
  private var podsPart: PartLayer!, deck: PartLayer!, lamps: PartLayer!, levelPart: PartLayer!, menuPart: PartLayer!, selectPart: PartLayer!, startPart: PartLayer!
  private var platePart: PartLayer!, ballPart: PartLayer!, glassPart: PartLayer!
  private var leverPart: PartLayer!, keyParts: [PartLayer] = [], endParts: [PartLayer] = [], crossPart: PartLayer!

  override init(frame: CGRect) {
    super.init(frame: frame)
    accessibilityIdentifier = "flight-mode"
    podsPart = part(0) { [weak self] ctx in self?.paintPods(ctx) }
    deck = part(1) { [weak self] ctx in self?.paintDeck(ctx) }
    lamps = part(3) { [weak self] ctx in self?.paintLamps(ctx) }
    levelPart = part(3) { [weak self] ctx in self?.paintLevel(ctx) }
    selectPart = part(3) { [weak self] ctx in guard let self else { return }; self.paintPill(ctx, self.selectC, down: self.selectDown) }
    startPart = part(3) { [weak self] ctx in
      guard let self, !self.showsEngineKey else { return }
      self.paintPill(ctx, self.startC, down: self.startDown)
    }
    menuPart = part(3) { [weak self] ctx in self?.paintMenu(ctx) }
    platePart = part(1) { [weak self] ctx in self?.paintPlate(ctx) }
    ballClip.zPosition = 2
    ballClip.mask = ballMask
    layer.addSublayer(ballClip)
    ballPart = part(0, in: ballClip) { [weak self] ctx in self?.paintBall(ctx) }
    glassPart = part(4) { [weak self] ctx in self?.paintGlass(ctx) }
    leverPart = part(3) { [weak self] ctx in self?.paintLever(ctx) }
    keyParts = (0..<3).map { i in part(3) { [weak self] ctx in self?.paintKey(ctx, i) } }
    endParts = (0..<2).map { i in part(3) { [weak self] ctx in self?.paintEnd(ctx, i) } }
    crossPart = part(3) { [weak self] ctx in guard let self else { return }; Kit.cross(ctx, center: self.crossC, arm: self.arm, theme: self.theme, dirs: self.dirs) }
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
    // A game's own flight stick has none of these.
    for p in [selectPart, crossPart].compactMap({ $0 }) + keyParts + endParts { p.isHidden = cockpit != nil }
    selectPart.isHidden = showsEngineKey
    lamps.isHidden = practiceLayout != nil
    placeStart(startPart, at: startC, down: startDown)
    place(menuPart, CGRect(x: menuC.x - 34, y: menuC.y - 26, width: 68, height: 62), pad: 8)
    place(platePart, plate, pad: 26)
    place(glassPart, plate, pad: 4)
    place(leverPart, well.insetBy(dx: -14, dy: -8), pad: 10)
    place(crossPart, CGRect(x: crossC.x - arm, y: crossC.y - arm, width: arm * 2, height: arm * 2), pad: 16)
    firePart?.root.removeFromSuperlayer()
    firePart = nil
    if cockpit == nil {
      for (i, p) in endParts.enumerated() { place(p, endRect(i), pad: 14) }
      firePart = BigKeyArt(.fire, on: self, at: fireC, radius: fireMount, mark: fireMark, down: fireDown)
    }
    if cockpit == nil {
      practiceKey.place(in: endRect(1).applying(mapping), scale: scale, theme: theme)
      endParts[1].isHidden = !practiceKey.isHidden
    }
    big.show(bigKeys.flatMap { $0 })
    for (i, k) in keys.enumerated() { place(keyParts[i], CGRect(x: k.c.x - keyR, y: k.c.y - keyR, width: keyR * 2, height: keyR * 2), pad: 16) }
    // The ball turns and slides under a round window.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    ballClip.frame = bounds
    var m = mapping
    ballMask.path = CGPath(ellipseIn: CGRect(x: centre.x - ball, y: centre.y - ball, width: ball * 2, height: ball * 2), transform: &m)
    let cv = view(centre)
    ballPart.mapping = mapping
    let span = (132 + 90 * 2.6 + 12) * 2 * plateScale
    let rect = CGRect(x: centre.x - span / 2, y: centre.y - span / 2, width: span, height: span)
    ballPart.setAffineTransform(.identity)
    ballPart.frame = rect.applying(mapping).integral
    ballPart.anchorPoint = CGPoint(x: (cv.x - ballPart.frame.minX) / max(1, ballPart.frame.width), y: (cv.y - ballPart.frame.minY) / max(1, ballPart.frame.height))
    ballPart.frame = rect.applying(mapping).integral
    ballPart.setNeedsDisplay()
    CATransaction.commit()
    screen.frame = practiceLayout == nil ? glass.applying(mapping).integral : glass.applying(mapping)
    applyAttitude()
  }

  // MARK: Colours

  private var accent: UIColor { theme.controlFX == .none ? .hex("#ff9f1c") : (theme.controlAccent.first ?? .hex("#ff9f1c")) }
  private var metalBase: UIColor { theme.controlFX == .none ? .hex("#c4c6cc") : theme.controlFX == .neon ? .hex("#3a3b46") : theme.bumper.mix(.hex("#c4c6cc"), 0.35) }

  // MARK: Painting

  override var bodyPaths: [CGPath] { practiceLayout?.paths ?? pods.enumerated().map { Kit.podPath($0.element, mirror: $0.offset == 1, canvasWidth: canvas.width, hood: hood) } + [deckPath] }
  /// The instrument plate stands on the black screen as a body of its own.
  override var glowPaths: [CGPath] { bodyPaths + [platePath] }
  private var platePath: CGPath { CGPath(roundedRect: plate, cornerWidth: 34 * plateScale, cornerHeight: 34 * plateScale, transform: nil) }
  override var glowBodies: [CGPath] { glowPaths }
  private var deckPath: CGPath { Kit.dashPath(hood: hood, wings: wings) }
  override var edgeNames: [EdgeName] { [EdgeName(text: tr("THROTTLE"), well: well, tracking: 0.8)] }
  private func paintPods(_ ctx: CGContext) {
    // Hardware on black: the throttle quadrant and the FIRE console are separate modules.
    for (i, _) in pods.enumerated() {
      if i == 0 {
        // The throttle's dark well, with its brake printed below zero, and the D-pad's recess.
        recess(ctx, CGPath(roundedRect: well.insetBy(dx: -8, dy: -8), cornerWidth: 26, cornerHeight: 26, transform: nil), .hex("#1b1b20"), depth: 1.3)
        paintEdgeNames(ctx)
        guard cockpit == nil else {
          if let practiceLayout, practiceLayout.keys[1].isEmpty { paintSpeaker(ctx, in: practiceLayout.pods[1]) }
          return paintBigWells(ctx)
        }
        recess(ctx, CGPath(ellipseIn: CGRect(x: crossC.x - dishR, y: crossC.y - dishR, width: dishR * 2, height: dishR * 2), transform: nil), theme.dpadRecess, depth: 1)
      } else {
        recess(ctx, CGPath(roundedRect: dish, cornerWidth: keyR + 8, cornerHeight: keyR + 8, transform: nil), theme.dish, depth: 0.8)
        paintKeyWell(ctx, at: fireC, radius: fireMount)
      }
    }
  }
  /// A small game without a key under the right thumb shows the handheld's loudspeaker there.
  private func paintSpeaker(_ ctx: CGContext, in pod: CGRect) {
    let step: CGFloat = 15, r: CGFloat = 3.6, middle = (pod.minY + 86 + pod.maxY) / 2
    for (row, count) in [3, 5, 7, 7, 7, 5, 3].enumerated() {
      for i in 0..<count {
        let x = pod.midX + (CGFloat(i) - CGFloat(count - 1) / 2) * step, y = middle + CGFloat(row - 3) * step
        recess(ctx, CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil), .hex("#17161c"), depth: 0.35)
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
    if let practiceLayout { return paintPracticeKeys(ctx, practiceLayout, second: "LEVEL") }
    guard cockpit == nil else { return paintOwnDash(ctx, menu: menuC, second: (levelC, "LEVEL"), start: startC) }
    for i in 0..<2 { recess(ctx, CGPath(roundedRect: endRect(i).insetBy(dx: -4, dy: -4), cornerWidth: 19, cornerHeight: 19, transform: nil), theme.dpadRecess.shade(-0.1), depth: 0.8) }
    let names = [(disconnects ? "DISCONNECT" : selectCloses ? "BACK" : scansOnSelect ? "SCAN QR" : "SELECT", selectC, CGFloat(30)), (scansOnSelect ? "ENTER CODE" : "START", startC, 30), ("MENU", menuC, 32), ("LEVEL", levelC, 32)]
    Kit.dashKeys(self, ctx, pills: [selectC, startC], rounds: [menuC, levelC], radius: menuR, names: names.map { ($0.0, CGPoint(x: $0.1.x, y: $0.1.y + $0.2)) })
  }
  /// Warning lamps on the glareshield: LINK (connection), AB (afterburner), STALL.
  var stallWarning: Bool { instruments.stall }
  var afterburnerOn: Bool { throttle >= 0.9 }
  private func paintLamps(_ ctx: CGContext) {
    let names = ["LINK", "MAX", "STALL"], w: CGFloat = 70, gap: CGFloat = 12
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
    let pill = practiceLayout == nil
      ? CGPath(roundedRect: CGRect(x: c.x - 30, y: c.y - 12, width: 60, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil)
      : CGPath(ellipseIn: CGRect(x: c.x - 20, y: c.y - 20, width: 40, height: 40), transform: nil)
    let closing = (selectCloses || disconnects) && c == selectC, lit = scanning && c == selectC
    Kit.rubber(ctx, pill, base: closing ? .hex("#d93a3f") : lit ? Kit.scanLime : theme.rubber, down: down)
    if lit { Kit.scanCap(ctx, pill, center: c, thickness: 24, angle: 0, down: down) }
    if closing { Kit.leaveMark(ctx, center: c, size: practiceLayout == nil ? 7 : 9, disconnects: disconnects, down: down) }
  }
  /// The key that says DISCONNECT while the game is away. It is a key of its own and sends nothing.
  private var wayOut: Target? { disconnects ? cockpit == nil ? .select : .start : nil }
  override func closeChanged() {
    // DISCONNECT shares its key with SELECT, or with START on a game's own dash: a finger on one never
    // becomes the other.
    let shared = cockpit == nil ? Target.select : .start
    if targets.values.contains(shared) { targets = targets.filter { $0.value != shared }; selectDown = false; startDown = targets.values.contains(.start); update() }
    selectPart?.setNeedsDisplay()
    if let startPart { updateStart(startPart, down: startDown) }
    deck?.setNeedsDisplay()
  }
  override var scanPill: CGRect? { cockpit == nil ? CGRect(x: selectC.x - 30, y: selectC.y - 12, width: 60, height: 24) : nil }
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
    // The plate shades the pods under it, never the screen.
    let pods = bodyPaths.dropLast()
    Paint.drop(ctx, platePath, offset: CGSize(width: 0, height: 10), blur: 16, color: UIColor.black.withAlphaComponent(0.7), on: pods.dropFirst().reduce(pods.first!) { $0.union($1) })
    onPlate(ctx) {
      let ball: CGFloat = 132, plate = CGRect(x: centre.x - 150, y: centre.y - 150, width: 300, height: 300)
      let p = CGPath(roundedRect: plate, cornerWidth: 34, cornerHeight: 34, transform: nil)
      Paint.linear(ctx, p, [UIColor.hex("#2b2b31"), UIColor.hex("#161619")], from: CGPoint(x: 0, y: plate.minY), to: CGPoint(x: 0, y: plate.maxY))
      Kit.grain(ctx, p, seed: 23, count: 1600, alpha: 0.05)
      Paint.inner(ctx, p, offset: CGSize(width: 0, height: 3), blur: 3, color: UIColor.white.withAlphaComponent(0.18))
      for (dx, dy) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
        let c = CGPoint(x: centre.x + CGFloat(dx) * 124, y: centre.y + CGFloat(dy) * 124)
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
  }
  /// The ball: sky, ground, horizon, pitch ladder and the roll pointer. It turns with roll and
  /// slides with pitch.
  private func paintBall(_ ctx: CGContext) {
    onPlate(ctx) {
      let ball: CGFloat = 132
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
  }
  /// Fixed marks over the ball: the roll scale, the aircraft symbol, and glass.
  private func paintGlass(_ ctx: CGContext) {
    onPlate(ctx) {
      let ball: CGFloat = 132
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
  }
  private var leverY: CGFloat { track.maxY - CGFloat(throttle) * track.height + CGFloat(airBrake) * brakeRoom }
  private func paintEnd(_ ctx: CGContext, _ i: Int) {
    // Left and right: where the rudder goes in most flying games.
    Kit.endKey(ctx, endRect(i), letter: i == 0 ? "L" : "R", left: i == 0, down: endDown[i], theme: theme) { ctx, c in
      ctx.addPath(Kit.triangle(CGPoint(x: c.x + (i == 0 ? -11 : 11), y: c.y), angle: i == 0 ? .pi : 0, size: 11)); ctx.fillPath()
    }
  }
  private func paintLever(_ ctx: CGContext) {
    let y = leverY, warm = UIColor.hex("#ff7a1c"), full = throttle >= 0.9
    // Lit from zero up to the lever; below zero the brake.
    let run = CGRect(x: well.minX, y: track.minY - 20, width: well.width, height: track.maxY - track.minY + 20)
    Kit.chevrons(ctx, run, level: CGFloat(throttle), off: false, count: 7, top: warm)
    ctx.setFillColor(theme.controlFX == .none ? UIColor.white.withAlphaComponent(0.35).cgColor : accent.withAlphaComponent(0.5).cgColor)
    ctx.fill(CGRect(x: well.minX, y: track.maxY + 24, width: well.width, height: 2))
    let word = Paint.glyphs(tr("BRAKE"), font: Paint.rounded(13, .heavy), center: CGPoint(x: well.midX, y: track.maxY + 47), tracking: 0.8, fit: well.width - 10)
    ctx.saveGState()
    if airBrake > 0 { ctx.setShadow(offset: .zero, blur: 8, color: UIColor.hex("#ff4d4d").cgColor) }
    ctx.addPath(word); ctx.setFillColor(UIColor.hex("#ff6b6b").withAlphaComponent(airBrake > 0 ? 1 : 0.75).cgColor); ctx.fillPath()
    ctx.restoreGState()
    let knob = CGRect(x: well.midX - 44, y: y - 24, width: 88, height: 48)
    let grip = CGPath(roundedRect: knob, cornerWidth: 20, cornerHeight: 20, transform: nil)
    Paint.drop(ctx, grip, offset: CGSize(width: 0, height: 8), blur: 10, color: UIColor.black.withAlphaComponent(0.7))
    let rubber = theme.mixed ? theme.stick : UIColor.hex("#35343d")
    Paint.linear(ctx, grip, [rubber.shade(1.1), rubber.shade(0.2), rubber.shade(-0.3)], from: CGPoint(x: 0, y: knob.minY), to: CGPoint(x: 0, y: knob.maxY))
    for k in 0..<5 {
      ctx.setFillColor(UIColor.black.withAlphaComponent(0.45).cgColor)
      ctx.fill(CGRect(x: knob.midX - 28 + CGFloat(k) * 13, y: knob.minY + 10, width: 4, height: knob.height - 20))
    }
    for x in [knob.minX + 7, knob.maxX - 13] {
      let stripe = CGPath(roundedRect: CGRect(x: x, y: knob.midY - 3, width: 6, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)
      ctx.saveGState()
      if full { ctx.setShadow(offset: .zero, blur: 10, color: warm.cgColor) }
      ctx.addPath(stripe); ctx.setFillColor((full ? warm : accent).cgColor); ctx.fillPath()
      ctx.restoreGState()
    }
    Paint.inner(ctx, grip, offset: CGSize(width: 0, height: 3), blur: 3, color: UIColor.white.withAlphaComponent(0.25))
    Kit.lookRim(ctx,grip,theme.stickRim)
    if targets.values.contains(.throttle) { Kit.heldLight(ctx, grip, rubber) }
  }
  private var firePart: BigKeyArt?
  override var keyCutouts: [CGPath] { firePart.map { [$0.finishCutout] } ?? super.keyCutouts }
  private var fireMark: FaceLegend { hidesLegends ? .text("") : flightAction }
  override func legendsChanged() {
    super.legendsChanged()
    firePart?.relabel(fireMark)
  }
  private func paintKey(_ ctx: CGContext, _ i: Int) {
    guard let k = keys[safe: i] else { return }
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
    if big.keys.contains(where: { $0.button.button == index }) { if down { big.press(index) } else { big.release(index) } }
    if index == 0, cockpit == nil { fireDown = down }
    if let i = keys.firstIndex(where: { $0.index == index }) { keyDown[i] = down; keyParts[i].setNeedsDisplay() }
    if index == 8 { selectDown = down; selectPart.setNeedsDisplay() }
    if index == 9 { startDown = down }
    if index == 10 { levelDown = down; levelPart.setNeedsDisplay() }
    if index == 16 { menuDown = down; menuPart.setNeedsDisplay() }
    if index == 4 || index == 5 { endDown[index - 4] = down; endParts[index - 4].setNeedsDisplay() }
    if (12...15).contains(index) { if down { dirs.insert(index) } else { dirs.remove(index) }; crossPart.setNeedsDisplay() }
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
    roll = 0; pitch = 0; tilt = (0,0); last = nil; rollFilter = MotionSettings.filter(); pitchFilter = MotionSettings.filter()
    letGo()
  }
  override func letGo() {
    super.letGo()
    fireDown = false
    keyDown = [false, false, false]
    levelDown = false
    menuDown = false
    selectDown = false
    startDown = false
    airBrake = 0; endDown = [false, false]; dirs = []
    if held != nil { held = nil; if MotionSettings.tiltFlight { roll = tilt.roll; pitch = tilt.pitch } else { roll = 0; pitch = 0 } }
    targets = [:]
    parts.forEach { $0.setNeedsDisplay() }
    update()
  }
  private func applyAttitude() {
    guard ballPart != nil else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let attitude = instruments.displayAttitude(roll: roll, pitch: pitch)
    let lift = CGFloat(attitude.pitch) * 2.6 * plateScale * scale
    ballPart.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(-attitude.roll * .pi / 180)).translatedBy(x: 0, y: lift))
    CATransaction.commit()
  }
  private func update() {
    applyAttitude()
    // The instrument shows the attitude and the lever shows the throttle: the glass is the game's.
    if !lamps.isHidden { lamps.setNeedsDisplay() }
    emit()
  }
  /// The lever stands where it was left, also in what a gamepad connected to the phone reports. Full throttle is
  /// the right stick pushed up, and the right trigger with it where the player wants that.
  func keepThrottle(in c: inout Controls) {
    guard throttle > 0 else { return }
    c.axes[3] = min(c.axes[3], -throttle)
    if MotionSettings.triggerThrottle { c.buttons[7] = max(c.buttons[7], throttle) }
  }
  private func emit() {
    var c = Controls()
    c.axes[0] = roll
    c.axes[1] = pitch
    keepThrottle(in: &c)
    c.buttons[0] = fireDown ? 1 : 0
    for (i, k) in keys.enumerated() { c.buttons[k.index] = keyDown[i] ? 1 : 0 }
    c.buttons[4] = endDown[0] ? 1 : 0
    c.buttons[5] = endDown[1] ? 1 : 0
    c.buttons[6] = airBrake
    for i in dirs { c.buttons[i] = 1 }
    c.buttons[8] = selectDown && wayOut != .select ? 1 : 0
    c.buttons[9] = startDown && wayOut != .start ? 1 : 0
    big.write(to: &c)
    emitInput(c)
  }

  // MARK: Touch

  private var controlHits: (menu: CGRect, centre: CGRect, start: CGRect) {
    guard let h = practiceLayout?.hits else { return dash.hits }
    return (h.menu, h.centre, h.start)
  }
  private var dashHits: [CGRect] { Kit.dashHits([menuC,selectC,startC,levelC],scale:scale,canvas:canvas) }
  private func target(at p: CGPoint) -> Target? {
    if cockpit != nil {
      if let button = big.at(p) { return .big(button) }
      if practiceLayout?.hits.close.contains(p) == true { return .select }
      let hits = controlHits
      if hits.start.contains(p) { return .start }
      if hits.menu.contains(p) { return .menu }
      if hits.centre.contains(p) { return .level }
    } else {
      func away(_ c: CGPoint) -> CGFloat { hypot(p.x - c.x, p.y - c.y) }
      if away(fireC) < fireR + 18 { return .fire }
      // The rooms round close keys overlap: a touch belongs to the nearest one.
      if let i = keys.indices.min(by: { away(keys[$0].c) < away(keys[$1].c) }), away(keys[i].c) < keyR + 14 { return .key(i) }
      if dashHits[3].contains(p) { return .level }
      if dashHits[0].contains(p) { return .menu }
      if dashHits[1].contains(p) { return .select }
      if dashHits[2].contains(p) { return .start }
      for i in 0..<2 where p.y < 126 && (i == 0 ? p.x < endRect(0).maxX + 6 : p.x > endRect(1).minX - 6) { return .end(i) }
      if away(crossC) < dishR + 8 { return .cross }
    }
    if well.insetBy(dx: -26, dy: -26).contains(p) { return .throttle }
    // What the throttle leaves of a console belongs to its button: a thumb never has to aim.
    for (pod, side) in zip(pods, bigKeys) where pod.contains(p) { return big.at(p, among: side, anywhere: true).map { .big($0) } }
    if !MotionSettings.tiltFlight || last == nil, hypot(p.x - centre.x, p.y - centre.y) < ball + 16 { return .instrument }
    return nil
  }
  private func steerCross(_ p: CGPoint) {
    let dx = p.x - crossC.x, dy = p.y - crossC.y
    let next = hypot(dx, dy) < dishR * 0.16 ? [] : ControllerPad.dpadDirections(angle: atan2(dy, dx) * 180 / .pi, console: false)
    guard next != dirs else { return }
    if !next.subtracting(dirs).isEmpty { PressFeedback.press(.button) }
    dirs = next
    crossPart.setNeedsDisplay()
  }
  private func setThrottle(_ y: CGFloat) {
    let v = Double(min(1, max(0, (track.maxY - y) / track.height)))
    let step = Int(min(10, max(0, v * 10 + (v*10 < Double(lastStep) ? 0.15 : 0))))
    if lastStep < 9 && step >= 9 { Haptics.shared.play(.edge) }
    else if step != lastStep { Haptics.shared.tick() }
    lastStep = step
    throttle = v
    // Pulled below zero: the brake, which springs back when the thumb lifts.
    let pulled = y > track.maxY + 8 ? min(1, Double((y - track.maxY - 8) / (brakeRoom - 12))) : 0
    if (pulled > 0) != (airBrake > 0) { Haptics.shared.play(.edge) }
    airBrake = pulled
    leverPart.setNeedsDisplay()
  }
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    touchAt = touches.map { $0.timestamp*1000 }.max()
    defer { touchAt = nil }
    for t in touches {
      let p = design(t.location(in: self))
      guard let target = target(at: p) else { continue }
      if case .big = target {} else if targets.values.contains(target) { continue }
      targets[ObjectIdentifier(t)] = target
      switch target {
      case .big(let button): PressFeedback.press(.button); big.press(button)
      case .fire: fireDown = true; PressFeedback.press(.button)
      case .key(let i): keyDown[i] = true; keyParts[i].setNeedsDisplay(); PressFeedback.press(.button); pixelBurst(keyParts[i], color: theme.buttons[colourPosition(keys[i].index)])
      case .level: levelDown = true; levelPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .menu: menuDown = true; menuPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .select: selectDown = true; selectPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .start: startDown = true; PressFeedback.press(.small)
      case .throttle: setThrottle(p.y)
      case .cross: steerCross(p)
      case .end(let i): endDown[i] = true; endParts[i].setNeedsDisplay(); PressFeedback.press(.shoulder)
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
      case .cross: steerCross(p); changed = true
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
    var leaves = false
    for t in touches {
      guard let target = targets.removeValue(forKey: ObjectIdentifier(t)) else { continue }
      if !cancelled, target == wayOut, self.target(at: design(t.location(in: self))) == target { leaves = true }
      switch target {
      case .big(let button): if !targets.values.contains(target) { big.release(button); Haptics.shared.play(.release) }
      case .fire: fireDown = false; Haptics.shared.play(.release)
      case .key(let i): keyDown[i] = false; keyParts[i].setNeedsDisplay(); Haptics.shared.play(.release)
      case .level: levelDown = false; levelPart.setNeedsDisplay(); if !cancelled { recenter() }
      case .menu: menuDown = false; menuPart.setNeedsDisplay(); if !cancelled { onMenu?() }
      case .select: selectDown = false; selectPart.setNeedsDisplay()
      case .start: startDown = false
      case .throttle: airBrake = 0; leverPart.setNeedsDisplay()  // The lever stays where it was left; the brake springs back.
      case .cross: dirs = []; crossPart.setNeedsDisplay()
      case .end(let i): endDown[i] = false; endParts[i].setNeedsDisplay()
      case .instrument:
        if held?.touch == ObjectIdentifier(t) {
          held = nil
          if MotionSettings.tiltFlight { roll = tilt.roll; pitch = tilt.pitch } else { roll = 0; pitch = 0 }
        }
      }
    }
    update()
    if leaves { onDisconnect?() }
  }

  // MARK: Accessibility

  private var accessibleKeys = [String: UIAccessibilityElement]()
  override var accessibilityElements: [Any]? {
    get {
      var items: [Any] = []
      func element(_ label: String, _ id: String, _ rect: CGRect) {
        let e = accessibleKeys[id] ?? UIAccessibilityElement(accessibilityContainer: self)
        accessibleKeys[id] = e
        e.accessibilityLabel = label
        e.accessibilityIdentifier = id
        e.accessibilityTraits = .button
        e.accessibilityFrameInContainerSpace = rect.applying(mapping)
        items.append(e)
      }
      if cockpit != nil {
        for k in big.keys { element(k.button.label, "flight.button\(k.button.button)", CGRect(x: k.center.x - k.radius, y: k.center.y - k.radius, width: k.radius * 2, height: k.radius * 2)) }
        let hits = controlHits
        if let practiceLayout { element(tr("Back"), "flight.select", practiceLayout.hits.close) }
        element(tr("Throttle"), "flight.throttle", well)
        element(tr("Level"), "flight.level", hits.centre)
        element(disconnects ? tr("Disconnect") : tr("Start"), "flight.start", hits.start)
        element(tr("Menu"), "Controller options", hits.menu)
        return [screen] + items
      }
      element(customAction?.spokenName ?? tr("Fire"), "flight.fire", CGRect(x: fireC.x - fireR, y: fireC.y - fireR, width: fireR * 2, height: fireR * 2))
      for k in keys { element(legend(k.index).spokenName, "flight.button\(k.index)", CGRect(x: k.c.x - keyR, y: k.c.y - keyR, width: keyR * 2, height: keyR * 2)) }
      element(tr("Throttle"), "flight.throttle", well)
      element(tr("D-pad"), "flight.dpad", CGRect(x: crossC.x - arm, y: crossC.y - arm, width: arm * 2, height: arm * 2))
      element("L", "flight.l", endRect(0))
      if practiceKey.isHidden { element("R", "flight.r", endRect(1)) } else { items.append(practiceKey) }
      element(tr("Level"), "flight.level", dashHits[3])
      element(disconnects ? tr("Disconnect") : scansOnSelect ? tr("Scan QR code") : tr("Select"), "flight.select", dashHits[1])
      element(scansOnSelect ? tr("Enter code") : tr("Start"), "flight.start", dashHits[2])
      element(tr("Menu"), "Controller options", dashHits[0])
      return [screen] + items
    }
    set {}
  }
}
