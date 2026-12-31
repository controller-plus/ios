import CoreMotion
import UIKit

/// The phone as a racing wheel: a whole gamepad with a steering wheel in its middle. BRAKE and
/// GAS stand at the edges, a D-pad and the four buttons lie where the thumbs rest, L and R are
/// the metal keys at the ends of the dash under the index fingers. The gas stays where the thumb
/// leaves it, so that thumb is free for the buttons; the brake takes over while it is pressed.
/// Tilt the phone (or drag the rim) to steer; tap the hub to recentre. The game sees a standard
/// controller: left stick X steers, RT is gas, LT is brake. A game that says what it uses (`cockpit`)
/// has one or two big buttons of its own beside each pedal instead, and a wider display.
final class WheelView: DrawnSurface, ControlSurface {
  var mode: ControllerMode { .wheel }

  // MARK: Geometry (design units: 460 tall, as wide as the screen)

  /// The wheel is hardware inside the screen: the dash runs across the top and the consoles sit
  /// below it, all within `bounds` (clear of the island, the corners and the home bar). Pedals
  /// sit by the edges under the thumbs and the rim fills the cockpit between the key dishes.
  /// Taller screens (iPhone SE, iPad) centre the lower half.
  private var cx: CGFloat { canvas.width / 2 }
  private var dy: CGFloat { max(0, (canvas.height - 460) / 2) }
  private let pedalW: CGFloat = 76
  /// The wheel is a picture to steer by; the thumbs get the room beside it.
  private var podW: CGFloat { min(cockpit == nil ? 294 : 310, cx - hardware.minX - 130) }
  private var dash: CockpitDash { CockpitDash(bounds: hardware, width: canvas.width) }
  /// The field beside a pedal reaches this far to each side of its middle, and `fieldB` up and down.
  private var dishR: CGFloat { (podW - 114) / 2 }
  private var fieldB: CGFloat { (hardware.maxY - 136) / 2 - 8 }
  private var clusterY: CGFloat { (136 + hardware.maxY) / 2 }
  private var leftC: CGPoint { CGPoint(x: hardware.minX + podW - 8 - dishR, y: clusterY) }
  private var rightC: CGPoint { CGPoint(x: canvas.width - leftC.x, y: clusterY) }
  /// The four buttons lie under the thumb that is free: the right one while the gas stays, the
  /// left one while it springs back. The D-pad takes the other side.
  private var gasStays: Bool { MotionSettings.gasStays }
  private var buttonsC: CGPoint { gasStays ? rightC : leftC }
  private var crossC: CGPoint { gasStays ? leftC : rightC }
  private var arm: CGFloat { dishR * 0.83 }
  /// The pedals end where their printed names still fit below them (a 12-unit lip, then 6).
  private var pedalBottom: CGFloat { min(432 + dy, hardware.maxY - 38) }
  private var brakeRect: CGRect { CGRect(x: hardware.minX + 14, y: pedalBottom - 243, width: pedalW, height: 243) }
  private var gasRect: CGRect { CGRect(x: hardware.maxX - 14 - pedalW, y: pedalBottom - 243, width: pedalW, height: 243) }
  /// Four keys in a tall diamond: each is wider than a thumb, and the whole console is theirs. On a narrow
  /// screen and in a short window they get smaller, so that four units always stay between two of them.
  private var diamond: (keyR: CGFloat, reach: CGSize) {
    var r = min(dishR * 0.45, (dishR - 6) / 2 - 1)
    while true {
      let reach = CGSize(width: dishR - r - 6, height: min(dishR * 1.08, fieldB - r - 6))
      if r < 8 || min(hypot(reach.width, reach.height), reach.width * 2, reach.height * 2) >= r * 2 + 4 - 1e-6 { return (r, reach) }
      r -= 0.5
    }
  }
  private var keyR: CGFloat { diamond.keyR }
  /// Centre and standard button index (0 bottom, 1 right, 2 left, 3 top), as on the gamepad. None on a
  /// game's own wheel.
  private var keys: [(c: CGPoint, index: Int)] {
    guard cockpit == nil else { return [] }
    let c = buttonsC, d = diamond.reach
    return [(CGPoint(x: c.x, y: c.y + d.height), 0), (CGPoint(x: c.x + d.width, y: c.y), 1), (CGPoint(x: c.x - d.width, y: c.y), 2), (CGPoint(x: c.x, y: c.y - d.height), 3)]
  }
  /// The one dish under them.
  private var dish: CGRect { let c = buttonsC, h = diamond.reach.height + keyR + 6; return CGRect(x: c.x - dishR, y: c.y - h, width: dishR * 2, height: h * 2) }
  /// A game's own big buttons, beside the brake and beside the gas.
  private var bigKeys: [[BigKey]] {
    if let practiceLayout { return practiceLayout.keys }
    guard let cockpit else { return [] }
    return [BigKey.places(cockpit.left, in: leftC, a: dishR, b: fieldB, left: true), BigKey.places(cockpit.right, in: rightC, a: dishR, b: fieldB, left: false)]
  }
  /// L and R, set into the ends of the dash. A narrow or notched screen (the closed Duo) leaves
  /// less room before MENU: the keys get narrower there and never touch its well.
  private var endW: CGFloat { min(122, menuC.x - menuR - 13 - (hardware.minX + 11)) }
  private func endRect(_ i: Int) -> CGRect { CGRect(x: i == 0 ? hardware.minX + 11 : hardware.maxX - 11 - endW, y: 45, width: endW, height: 70) }
  /// Shrink only when the complete rim and paddle sweep cannot fit between bezel and floor.
  private var wheelFit: (radius: CGFloat, y: CGFloat, above: CGFloat, below: CGFloat) {
    ControllerGeometry.wheel(min(182,max(112,cx - (hardware.minX + podW) - 12)), designY:298 + dy, bezelBottom:bezelRect.maxY, floor:hardware.maxY, lock:CGFloat(max(10,MotionSettings.wheelRange / 2)))
  }
  private var hub: CGPoint { practiceLayout?.hub ?? (CGPoint(x:cx,y:wheelFit.y)) }
  private var outer: CGFloat { practiceLayout?.wheelRadius ?? (wheelFit.radius) }
  private var thick: CGFloat { max(32, outer * 0.22) }
  private let flat: CGFloat = 0.8
  private var innerR: CGFloat { outer - thick }
  private var hubR: CGFloat { max(36, outer * 0.25) }
  private var hood: CGRect { practiceLayout?.display.bezel ?? (cockpit == nil ? CGRect(x: cx - 154, y: 8, width: 308, height: 120) : dash.hood) }
  /// The dash: one straight module across the top, with a hump for the shift lights.
  private var wings: CGRect { CGRect(x: hardware.minX, y: 32, width: hardware.width, height: 96) }
  private var bezelRect: CGRect { practiceLayout?.display.bezel ?? (CGRect(x: hood.minX + 20, y: 33, width: hood.width - 40, height: 86)) }
  private var glass: CGRect { practiceLayout?.display.glass ?? (bezelRect.insetBy(dx: 10, dy: 8)) }
  /// The dash row, as on any controller: MENU and SELECT on the left, START and CENTER on the right.
  /// A game's own dash has MENU and CENTER on the left and START alone on the right.
  private var menuC: CGPoint { practiceLayout?.menu ?? (cockpit == nil ? CGPoint(x: cx - 260, y: 70) : dash.menu) }
  private var selectC: CGPoint { practiceLayout?.close ?? (CGPoint(x: cx - 192, y: 70)) }
  private var startC: CGPoint { practiceLayout?.start ?? (cockpit == nil ? CGPoint(x: cx + 192, y: 70) : dash.start) }
  private var centreC: CGPoint { practiceLayout?.center ?? (cockpit == nil ? CGPoint(x: cx + 260, y: 70) : dash.centre) }
  private let menuR: CGFloat = 20
  /// The side consoles: separate modules below the dash, inside the screen. Without a button beside it
  /// a pedal's console is as wide as the pedal needs.
  private var pods: [CGRect] {
    if let practiceLayout { return practiceLayout.pods }
    let b = hardware, left = cockpit?.left.isEmpty == true ? 104 : podW, right = cockpit?.right.isEmpty == true ? 104 : podW
    return [CGRect(x: b.minX, y: 136, width: left, height: b.maxY - 136), CGRect(x: b.maxX - right, y: 136, width: right, height: b.maxY - 136)]
  }

  // MARK: State

  private var steer = 0.0, tiltSteer = 0.0, lastAngle: Double?
  private var gas = 0.0, brake = 0.0
  private var keyDown = [false, false, false, false], paddleDown = [false, false], selectDown = false, menuDown = false, hubDown = false, centreDown = false, dirs: Set<Int> = []
  private var rimDrag: (touch: ObjectIdentifier, angle: CGFloat, steer: Double)?
  private var startDown = false {
    didSet { if oldValue != startDown { updateStart(startPart, down: startDown) } }
  }
  private var targets: [ObjectIdentifier: Target] = [:]
  private enum Target: Equatable { case brake, gas, key(Int), big(Int), paddle(Int), cross, hub, rim, start, select, menu, centre }
  private var inDetent = true, atLock = false, chase = 0, chaseTimer: Timer?, shiftTimer: Timer?
  private var shiftBlink = true
  private var filter = MotionSettings.filter(), filterLevel = MotionSettings.smoothing

  // MARK: Parts

  private let wheelLayer = CALayer()
  private var deck: PartLayer!, lamps: PartLayer!, startPart: PartLayer!, selectPart: PartLayer!, menuPart: PartLayer!, centrePart: PartLayer!
  private var podsPart: PartLayer!, brakePart: PartLayer!, gasPart: PartLayer!
  private var keyParts: [PartLayer] = [], paddleParts: [PartLayer] = [], crossPart: PartLayer!
  private var rimPart: PartLayer!
  override var bodyPaths: [CGPath] { practiceLayout?.paths ?? [podPath(0), podPath(1), deckPath] }
  /// The rim as a whole ring, without its flat: the wheel turns, and a ring is the one outline
  /// that holds at every angle. The glow follows the rim outside and inside; the spokes, hub and
  /// paddles are fittings.
  override var glowPaths: [CGPath] {
    let ring = CGMutablePath()
    ring.addEllipse(in: CGRect(x: hub.x - outer, y: hub.y - outer, width: outer * 2, height: outer * 2))
    ring.addEllipse(in: CGRect(x: hub.x - innerR, y: hub.y - innerR, width: innerR * 2, height: innerR * 2))
    return bodyPaths + [ring]
  }
  /// Inside the ring the hub, the spokes and the rim's flat bar stand on the glow; outside it the
  /// rim's top mark, a point proud of the circle.
  override var standingOnGlow: [CGPath] {
    let flatBar = CGRect(x: hub.x - outer, y: outerFlatY - thick, width: outer * 2, height: hub.y + outer - outerFlatY + thick)
    return [CGPath(ellipseIn: CGRect(x: hub.x - hubR, y: hub.y - hubR, width: hubR * 2, height: hubR * 2), transform: nil)]
      + spokes + [CGPath(rect: flatBar, transform: nil), CGPath(rect: CGRect(x: hub.x - 8, y: hub.y - outer - 1, width: 16, height: thick + 2), transform: nil)]
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    accessibilityIdentifier = "wheel-mode"
    wheelLayer.zPosition = 10
    layer.addSublayer(wheelLayer)
    podsPart = part(0) { [weak self] ctx in self?.paintPods(ctx) }
    deck = part(1) { [weak self] ctx in self?.paintDeck(ctx) }
    lamps = part(3) { [weak self] ctx in self?.paintLamps(ctx) }
    startPart = part(3) { [weak self] ctx in
      guard let self, !self.showsEngineKey else { return }
      self.paintPill(ctx, self.startC, down: self.startDown)
    }
    selectPart = part(3) { [weak self] ctx in guard let self else { return }; self.paintPill(ctx, self.selectC, down: self.selectDown) }
    centrePart = part(3) { [weak self] ctx in self?.paintCentre(ctx) }
    menuPart = part(3) { [weak self] ctx in self?.paintMenu(ctx) }
    brakePart = part(2) { [weak self] ctx in self?.paintPedal(ctx, gas: false) }
    gasPart = part(2) { [weak self] ctx in self?.paintPedal(ctx, gas: true) }
    keyParts = (0..<4).map { i in part(3) { [weak self] ctx in self?.paintKey(ctx, i) } }
    paddleParts = (0..<2).map { i in part(3) { [weak self] ctx in self?.paintPaddle(ctx, i) } }
    crossPart = part(3) { [weak self] ctx in guard let self else { return }; Kit.cross(ctx, center: self.crossC, arm: self.arm, theme: self.theme, dirs: self.dirs) }
    rimPart = part(2, in: wheelLayer) { [weak self] ctx in self?.paintWheel(ctx) }
    buildAccessibility()
    update()
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Layout

  override func layoutParts() {
    place(podsPart, CGRect(origin: .zero, size: canvas), pad: 0)
    place(deck, CGRect(x: 0, y: 0, width: canvas.width, height: hood.maxY + 10), pad: 0)
    place(lamps, CGRect(x: hood.minX, y: 0, width: hood.width, height: bezelRect.maxY), pad: 14)
    // A game's own wheel has none of these.
    for p in [selectPart, crossPart].compactMap({ $0 }) + keyParts + paddleParts { p.isHidden = cockpit != nil }
    selectPart.isHidden = showsEngineKey
    lamps.isHidden = practiceLayout != nil
    placeStart(startPart, at: startC, down: startDown)
    place(selectPart, CGRect(x: selectC.x - 40, y: selectC.y - 20, width: 80, height: 52), pad: 8)
    place(centrePart, CGRect(x: centreC.x - 34, y: centreC.y - 26, width: 68, height: 62), pad: 8)
    place(menuPart, CGRect(x: menuC.x - 34, y: menuC.y - 26, width: 68, height: 62), pad: 8)
    place(brakePart, brakeRect.insetBy(dx: -12, dy: -14), pad: 10)
    place(gasPart, gasRect.insetBy(dx: -12, dy: -14), pad: 10)
    place(crossPart, CGRect(x: crossC.x - arm, y: crossC.y - arm, width: arm * 2, height: arm * 2), pad: 16)
    for (i, k) in keys.enumerated() { place(keyParts[i], CGRect(x: k.c.x - keyR, y: k.c.y - keyR, width: keyR * 2, height: keyR * 2), pad: 16) }
    // The wheel turns about its hub: its layer spans the view with the anchor on the hub.
    let angle = wheelLayer.affineTransform()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    wheelLayer.setAffineTransform(.identity)
    let cv = view(hub)
    wheelLayer.bounds = bounds
    wheelLayer.anchorPoint = CGPoint(x: bounds.width > 0 ? cv.x / bounds.width : 0.5, y: bounds.height > 0 ? cv.y / bounds.height : 0.5)
    wheelLayer.position = cv
    wheelLayer.setAffineTransform(angle)
    CATransaction.commit()
    if cockpit == nil { for (i, p) in paddleParts.enumerated() { place(p, endRect(i), pad: 14) } }
    if cockpit == nil {
      practiceKey.place(in: endRect(1).applying(mapping), scale: scale, theme: theme)
      paddleParts[1].isHidden = !practiceKey.isHidden
    }
    big.show(bigKeys.flatMap { $0 })
    place(rimPart, CGRect(x: hub.x - outer, y: hub.y - outer, width: outer * 2, height: outer * 2), pad: 24)
    screen.frame = practiceLayout == nil ? glass.applying(mapping).integral : glass.applying(mapping)
    applyAngle()
  }

  // MARK: Shapes

  /// A flat-bottomed (D) circle around the hub.
  private func dPath(_ r: CGFloat, flatY: CGFloat) -> CGPath {
    let dy = flatY - hub.y, dx = sqrt(max(0, r * r - dy * dy))
    let p = CGMutablePath()
    p.addArc(center: hub, radius: r, startAngle: atan2(dy, -dx), endAngle: atan2(dy, dx) + 2 * .pi, clockwise: false)
    p.closeSubpath()
    return p
  }
  private var outerFlatY: CGFloat { hub.y + outer * flat }
  private var rimPath: CGPath {
    let p = CGMutablePath()
    p.addPath(dPath(outer, flatY: outerFlatY))
    p.addPath(dPath(innerR, flatY: outerFlatY - thick))
    return p
  }
  private func spoke(_ deg: CGFloat, to r1: CGFloat, w0: CGFloat, w1: CGFloat) -> CGPath {
    let a = deg * .pi / 180, d = CGPoint(x: cos(a), y: sin(a)), n = CGPoint(x: -d.y, y: d.x), r0 = hubR * 0.5
    let p = CGMutablePath()
    p.move(to: CGPoint(x: hub.x + d.x * r0 + n.x * w0 / 2, y: hub.y + d.y * r0 + n.y * w0 / 2))
    p.addLine(to: CGPoint(x: hub.x + d.x * r1 + n.x * w1 / 2, y: hub.y + d.y * r1 + n.y * w1 / 2))
    p.addLine(to: CGPoint(x: hub.x + d.x * r1 - n.x * w1 / 2, y: hub.y + d.y * r1 - n.y * w1 / 2))
    p.addLine(to: CGPoint(x: hub.x + d.x * r0 - n.x * w0 / 2, y: hub.y + d.y * r0 - n.y * w0 / 2))
    p.closeSubpath()
    return p
  }
  private var spokes: [CGPath] {
    [spoke(166, to: innerR + 14, w0: 46, w1: 34), spoke(14, to: innerR + 14, w0: 46, w1: 34), spoke(90, to: outerFlatY - thick - hub.y + 14, w0: 44, w1: 30)]
  }
  private var cockpitCut: CGPath { CGPath(ellipseIn: CGRect(x: hub.x - outer - 10, y: hub.y - outer - 10, width: (outer + 10) * 2, height: (outer + 10) * 2), transform: nil) }
  private var deckPath: CGPath { Kit.dashPath(hood: hood, wings: wings) }
  private func podPath(_ i: Int) -> CGPath {
    // On the narrowest screens the rim's clearance circle can reach a console: cut it there.
    Kit.podPath(pods[i], mirror: i == 1, canvasWidth: canvas.width, hood: hood).subtracting(cockpitCut)
  }

  // MARK: Colours

  private var leather: UIColor { theme.controlFX == .none ? .hex("#1f1e24") : theme.dpad.mix(.black, 0.25) }
  private var stitch: UIColor { theme.controlFX == .none ? .hex("#d93a3f") : (theme.controlAccent.first ?? theme.buttons[1]) }
  private var metalBase: UIColor { theme.controlFX == .none ? .hex("#c4c6cc") : theme.controlFX == .neon ? .hex("#3a3b46") : theme.bumper.mix(.hex("#c4c6cc"), 0.35) }

  // MARK: Painting

  override var edgeNames: [EdgeName] { [EdgeName(text: tr("BRAKE"), well: brakeRect, tracking: 1.4), EdgeName(text: tr("GAS"), well: gasRect, tracking: 1.4)] }
  private func paintPods(_ ctx: CGContext) {
    // Hardware on black: each console is its own moulded module; the wheel floats between.
    for i in 0..<2 {
      let pedal = i == 0 ? brakeRect : gasRect, slides = i == 1 && gasStays
      recess(ctx, CGPath(roundedRect: pedal.insetBy(dx: -8, dy: -8), cornerWidth: 26, cornerHeight: 26, transform: nil), slides ? .hex("#1b1b20") : theme.dpadRecess.shade(-0.08), depth: 1.3)
    }
    paintEdgeNames(ctx)
    guard cockpit == nil else { return paintBigWells(ctx) }
    recess(ctx, CGPath(ellipseIn: CGRect(x: crossC.x - dishR, y: crossC.y - dishR, width: dishR * 2, height: dishR * 2), transform: nil), theme.dpadRecess, depth: 1)
    recess(ctx, CGPath(roundedRect: dish, cornerWidth: dishR, cornerHeight: dishR, transform: nil), theme.dish, depth: 1)
  }
  private func paintDeck(_ ctx: CGContext) {
    // The bezel and glass for the LCD.
    let bezel = CGPath(roundedRect: bezelRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
    Paint.linear(ctx, bezel, [theme.bezel.shade(0.25), theme.bezel, theme.bezel.shade(-0.25)], from: CGPoint(x: 0, y: bezelRect.minY), to: CGPoint(x: 0, y: bezelRect.maxY), locations: [0, 0.4, 1])
    Paint.inner(ctx, bezel, offset: CGSize(width: 0, height: 3), blur: 4, color: UIColor.black.withAlphaComponent(0.6), keep: true)
    let g = CGPath(roundedRect: glass, cornerWidth: 6, cornerHeight: 6, transform: nil)
    ctx.addPath(g)
    ctx.setFillColor(theme.lcdBack.cgColor)
    ctx.fillPath()
    Paint.inner(ctx, g, offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.55), keep: true)
    if let practiceLayout { return paintPracticeKeys(ctx, practiceLayout, second: "CENTER") }
    // A strip for the shift lights.
    let strip = CGRect(x: hood.minX + 30, y: hood.minY + 4, width: hood.width - 60, height: 20)
    recess(ctx, CGPath(roundedRect: strip, cornerWidth: 10, cornerHeight: 10, transform: nil), UIColor.black.withAlphaComponent(0.9), depth: 0.5)
    guard cockpit == nil else { return paintOwnDash(ctx, menu: menuC, second: (centreC, "CENTER"), start: startC) }
    let names = [(disconnects ? "DISCONNECT" : selectCloses ? "BACK" : scansOnSelect ? "SCAN QR" : "SELECT", selectC, CGFloat(30)), (scansOnSelect ? "ENTER CODE" : "START", startC, 30), ("MENU", menuC, 32), ("CENTER", centreC, 32)]
    Kit.dashKeys(self, ctx, pills: [selectC, startC], rounds: [menuC, centreC], radius: menuR, names: names.map { ($0.0, CGPoint(x: $0.1.x, y: $0.1.y + $0.2)) })
    for i in 0..<2 { recess(ctx, CGPath(roundedRect: endRect(i).insetBy(dx: -4, dy: -4), cornerWidth: 19, cornerHeight: 19, transform: nil), theme.dpadRecess.shade(-0.1), depth: 0.8) }
  }
  /// Shift lights show game RPM, or the gas pedal without telemetry. Only the game requests a
  /// shift flash. The chase on the start screen is decoration.
  var shiftLights: [Bool] { instruments.wheelLights(gas: gas, attract: attract && !scanning, chase: chase, blink: shiftBlink) }
  private func paintLamps(_ ctx: CGContext) {
    let count = 10, strip = CGRect(x: hood.minX + 36, y: hood.minY + 7, width: hood.width - 72, height: 14)
    let w = (strip.width - CGFloat(count - 1) * 5) / CGFloat(count)
    let lights = shiftLights
    for i in 0..<count {
      let color: UIColor = i < 4 ? .hex("#3ee86b") : i < 7 ? .hex("#ffc23d") : .hex("#ff3b3b")
      let on = lights[i]
      Kit.lamp(ctx, CGRect(x: strip.minX + CGFloat(i) * (w + 5), y: strip.minY, width: w, height: strip.height), color: instruments.shift ? .hex("#5ab8ff") : color, on: on, glow: true)
    }
    // Connection light on the bezel.
    let r = CGRect(x: bezelRect.minX + 2.5, y: bezelRect.midY - 3.5, width: 7, height: 7)
    let c = UIColor.hex(linkStatus.colorHex)
    Kit.lamp(ctx, r, color: c, on: linkStatus.light != .off, glow: linkStatus.light != .off)
    Kit.signalDots(ctx, center: CGPoint(x: bezelRect.maxX - 6, y: bezelRect.midY), status: linkStatus)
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
  private func paintCentre(_ ctx: CGContext) {
    let circle = CGPath(ellipseIn: CGRect(x: centreC.x - menuR, y: centreC.y - menuR, width: menuR * 2, height: menuR * 2), transform: nil)
    Kit.rubber(ctx, circle, base: theme.rubber, down: centreDown)
    let mark = CGMutablePath()
    mark.addEllipse(in: CGRect(x: centreC.x - 7, y: centreC.y - 7, width: 14, height: 14))
    for (dx, dy) in [(0.0, -1.0), (0.0, 1.0), (-1.0, 0.0), (1.0, 0.0)] {
      mark.move(to: CGPoint(x: centreC.x + CGFloat(dx) * 4, y: centreC.y + CGFloat(dy) * 4))
      mark.addLine(to: CGPoint(x: centreC.x + CGFloat(dx) * 11, y: centreC.y + CGFloat(dy) * 11))
    }
    ctx.addPath(mark)
    ctx.setStrokeColor(theme.print.shade(0.25).cgColor)
    ctx.setLineWidth(2.4)
    ctx.setLineCap(.round)
    ctx.strokePath()
  }
  private func paintMenu(_ ctx: CGContext) {
    let circle = CGPath(ellipseIn: CGRect(x: menuC.x - menuR, y: menuC.y - menuR, width: menuR * 2, height: menuR * 2), transform: nil)
    Kit.rubber(ctx, circle, base: theme.rubber, down: menuDown)
    Kit.gear(ctx, center: menuC, radius: menuR, color: theme.print.shade(0.25))
  }
  /// The gas while it stays: the plate rides in its well and stands at the level it was left at,
  /// lit from below up to there. A slider says by itself that it stays; a pedal says it comes back.
  private let plateH: CGFloat = 84
  private var gasTravel: CGFloat { gasRect.height - plateH }
  private func paintGasSlider(_ ctx: CGContext) {
    let well = gasRect, value = CGFloat(gas), held = targets.values.contains(.gas)
    Kit.chevrons(ctx, well.insetBy(dx: 0, dy: 8), level: value * (well.height - plateH) / well.height + (value > 0 ? plateH / 2 / well.height : 0), off: braking)
    let plate = CGRect(x: well.minX, y: well.maxY - plateH - value * gasTravel, width: well.width, height: plateH)
    let path = CGPath(roundedRect: plate, cornerWidth: 18, cornerHeight: 18, transform: nil)
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: 7), blur: 10, color: UIColor.black.withAlphaComponent(0.7))
    Kit.metal(ctx, path, base: metalBase, angle: 90)
    for row in 0..<3 {
      for x in [plate.midX - 18, plate.midX + 18] {
        let slot = CGPath(roundedRect: CGRect(x: x - 13, y: plate.minY + 17 + CGFloat(row) * 20, width: 26, height: 10), cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(slot); ctx.setFillColor(UIColor.black.withAlphaComponent(0.85).cgColor); ctx.fillPath()
        Paint.inner(ctx, slot, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(0.25))
      }
    }
    if held { Kit.heldLight(ctx, path, metalBase) }
  }
  private var braking: Bool { gasStays && brake > 0.04 && !targets.values.contains(.gas) }
  private func paintPedal(_ ctx: CGContext, gas isGas: Bool) {
    if isGas && gasStays { return paintGasSlider(ctx) }
    let rect = isGas ? gasRect : brakeRect, value = CGFloat(isGas ? gas : brake)
    // Pressing tips the plate away: its top edge comes down and falls into shade.
    var plate = rect
    plate.origin.y += value * 20
    plate.size.height -= value * 20
    let path = CGPath(roundedRect: plate, cornerWidth: 20, cornerHeight: 20, transform: nil)
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: 9 - value * 6), blur: 12 - value * 6, color: UIColor.black.withAlphaComponent(0.65))
    Kit.metal(ctx, path, base: metalBase, angle: 90)
    if isGas {
      // A racing pedal: rows of slots through the plate.
      let rows = 8, slotH: CGFloat = 10, top = plate.minY + 22, span = plate.height - 70
      for r in 0..<rows {
        let y = top + CGFloat(r) * span / CGFloat(rows - 1)
        for cx in [plate.midX - 18, plate.midX + 18] {
          let slot = CGPath(roundedRect: CGRect(x: cx - 13, y: y - slotH / 2, width: 26, height: slotH), cornerWidth: slotH / 2, cornerHeight: slotH / 2, transform: nil)
          ctx.addPath(slot)
          ctx.setFillColor(UIColor.black.withAlphaComponent(0.85).cgColor)
          ctx.fillPath()
          Paint.inner(ctx, slot, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(0.25))
        }
      }
    } else {
      // A brake pedal: a rubber pad with ridges.
      let pad = plate.insetBy(dx: 11, dy: 14)
      let padPath = CGPath(roundedRect: CGRect(x: pad.minX, y: pad.minY, width: pad.width, height: pad.height - 34), cornerWidth: 14, cornerHeight: 14, transform: nil)
      Paint.linear(ctx, padPath, [UIColor.hex("#2b2a30"), UIColor.hex("#17161b")], from: CGPoint(x: 0, y: pad.minY), to: CGPoint(x: 0, y: pad.maxY))
      ctx.saveGState()
      ctx.addPath(padPath)
      ctx.clip()
      var y = pad.minY + 10
      while y < pad.maxY - 34 {
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.07).cgColor)
        ctx.fill(CGRect(x: pad.minX, y: y, width: pad.width, height: 3))
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.5).cgColor)
        ctx.fill(CGRect(x: pad.minX, y: y + 3, width: pad.width, height: 4))
        y += 16
      }
      ctx.restoreGState()
      Paint.inner(ctx, padPath, offset: CGSize(width: 0, height: 3), blur: 3, color: UIColor.black.withAlphaComponent(0.6))
    }
    // The heel strip.
    let heel = CGPath(roundedRect: CGRect(x: plate.minX + 10, y: plate.maxY - 30, width: plate.width - 20, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil)
    Paint.linear(ctx, heel, [UIColor.hex("#24232a"), UIColor.hex("#121116")], from: CGPoint(x: 0, y: plate.maxY - 30), to: CGPoint(x: 0, y: plate.maxY - 10))
    // Shade growing from the top as the plate tips away.
    Paint.linear(ctx, path, [UIColor.black.withAlphaComponent(0.5 * value), UIColor.black.withAlphaComponent(0)], from: CGPoint(x: 0, y: plate.minY), to: CGPoint(x: 0, y: plate.minY + plate.height * 0.7))
    let tone: UIColor = isGas ? .hex("#3ee86b") : .hex("#ff4d4d")
    if value > 0 {
      Paint.inner(ctx, path, offset: .zero, blur: 6 + 10 * value, color: (effectsOn ? (theme.controlAccent.first ?? tone) : tone).withAlphaComponent(0.35 + 0.5 * value))
    }
  }
  private func paintKey(_ ctx: CGContext, _ i: Int) {
    // A hidden part can still be asked to paint: a game's own wheel has none of these keys.
    guard let k = keys[safe: i] else { return }
    let pos = colourPosition(k.index)
    Kit.faceKey(ctx, center: k.c, radius: keyR, color: theme.buttons[pos], legend: legend(k.index), labelColor: theme.labels[pos], down: keyDown[i], neon: theme.controlFX == .neon && !theme.mixed, mixed: theme.mixed, rim: theme.buttonRims[pos], legendHidden: hidesLegends)
  }
  private func paintPaddle(_ ctx: CGContext, _ i: Int) {
    Kit.endKey(ctx, endRect(i), letter: i == 0 ? "L" : "R", left: i == 0, down: paddleDown[i], theme: theme) { ctx, c in
      // A gear down and a gear up, as on a wheel's shift paddles.
      let sign = CGMutablePath()
      sign.move(to: CGPoint(x: c.x - 9, y: c.y)); sign.addLine(to: CGPoint(x: c.x + 9, y: c.y))
      if i == 1 { sign.move(to: CGPoint(x: c.x, y: c.y - 9)); sign.addLine(to: CGPoint(x: c.x, y: c.y + 9)) }
      ctx.setLineWidth(5); ctx.setLineCap(.round); ctx.addPath(sign); ctx.strokePath()
    }
  }
  private func paintWheel(_ ctx: CGContext) {
    // Spokes and bolts under the rim.
    // The wheel's parts shade one another and nothing else: the spokes and paddles are the only
    // metal under the rim and the hub, and behind them is the screen with its glow.
    for s in spokes { Kit.metal(ctx, s, base: metalBase, angle: 0) }
    let metalwork = spokes.dropFirst().reduce(spokes[0]) { $0.union($1) }
    let flatIn = outerFlatY - thick - hub.y
    for (deg, bolts) in [(CGFloat(166), [hubR + 13, innerR - 13]), (14, [hubR + 13, innerR - 13]), (90, [(hubR + flatIn) / 2])] {
      let a = deg * .pi / 180
      for r in bolts {
        let c = CGPoint(x: hub.x + cos(a) * r, y: hub.y + sin(a) * r)
        let bolt = CGPath(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10), transform: nil)
        Paint.radial(ctx, bolt, [.hex("#f2f2f5"), .hex("#7b7d86"), .hex("#3a3b42")], center: CGPoint(x: c.x - 1.5, y: c.y - 1.5), radius: 7)
        Paint.inner(ctx, bolt, offset: CGSize(width: 0, height: 1), blur: 1, color: UIColor.black.withAlphaComponent(0.5))
      }
    }
    // The rim: leather, grip zones, stitching and the centre band.
    let rim = rimPath
    Paint.drop(ctx, dPath(outer, flatY: outerFlatY), offset: CGSize(width: 0, height: 10), blur: 16, color: UIColor.black.withAlphaComponent(0.75), on: metalwork)
    ctx.saveGState()
    ctx.addPath(rim)
    ctx.clip(using: .evenOdd)
    let box = CGRect(x: hub.x - outer, y: hub.y - outer, width: outer * 2, height: outer * 2)
    ctx.drawLinearGradient(Paint.gradient([leather.shade(0.55), leather.shade(0.1), leather.shade(-0.3)], [0, 0.5, 1]), start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
    // Grip zones at ten-to-two, a finer suede with perforations.
    for (from, to) in [(CGFloat(140), CGFloat(222)), (CGFloat(-42), CGFloat(40))] {
      let zone = CGMutablePath()
      zone.move(to: hub)
      zone.addArc(center: hub, radius: outer + 4, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: false)
      zone.closeSubpath()
      ctx.saveGState()
      ctx.addPath(zone)
      ctx.clip()
      ctx.setFillColor(UIColor.black.withAlphaComponent(0.22).cgColor)
      ctx.fill(box)
      var deg = from
      while deg < to {
        let a = deg * .pi / 180
        for r in stride(from: innerR + 9, through: outer - 9, by: 7.5) {
          ctx.setFillColor(UIColor.black.withAlphaComponent(0.55).cgColor)
          ctx.fillEllipse(in: CGRect(x: hub.x + cos(a) * r - 1.3, y: hub.y + sin(a) * r - 1.3, width: 2.6, height: 2.6))
        }
        deg += 2.6
      }
      ctx.restoreGState()
    }
    ctx.restoreGState()
    Kit.grain(ctx, rim, seed: 19, count: 3800, alpha: 0.05, evenOdd: true)
    // Rounded section: light along the top of the tube, shade beneath.
    Kit.innerRing(ctx, rim, offset: CGSize(width: 0, height: 5), blur: 7, color: UIColor.white.withAlphaComponent(theme.controlFX == .none ? 0.28 : 0.16))
    Kit.innerRing(ctx, rim, offset: CGSize(width: 0, height: -6), blur: 9, color: UIColor.black.withAlphaComponent(0.6))
    // Stitching along both edges.
    ctx.saveGState()
    ctx.setStrokeColor(stitch.withAlphaComponent(0.9).cgColor)
    ctx.setLineWidth(2.2)
    ctx.setLineDash(phase: 0, lengths: [6, 5])
    ctx.setLineCap(.round)
    ctx.addPath(dPath(outer - 6, flatY: outerFlatY - 6))
    ctx.addPath(dPath(innerR + 6, flatY: outerFlatY - thick + 6))
    if effectsOn { ctx.setShadow(offset: .zero, blur: 4, color: stitch.cgColor) }
    ctx.strokePath()
    ctx.restoreGState()
    // The centre band at twelve o'clock.
    let band = CGPath(roundedRect: CGRect(x: hub.x - 8, y: hub.y - outer - 1, width: 16, height: thick + 2), cornerWidth: 3, cornerHeight: 3, transform: nil)
    ctx.saveGState()
    ctx.addPath(rim)
    ctx.clip(using: .evenOdd)
    ctx.addPath(band)
    ctx.setFillColor(stitch.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    Paint.inner(ctx, band, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.black.withAlphaComponent(0.4))
    // The hub: tap it to recentre.
    let hubPath = CGPath(ellipseIn: CGRect(x: hub.x - hubR, y: hub.y - hubR, width: hubR * 2, height: hubR * 2), transform: nil)
    Paint.drop(ctx, hubPath, offset: CGSize(width: 0, height: hubDown ? 2 : 7), blur: hubDown ? 3 : 10, color: UIColor.black.withAlphaComponent(0.6), on: metalwork)
    Kit.metal(ctx, hubPath, base: metalBase.shade(-0.1), angle: 45)
    let cap = CGPath(ellipseIn: CGRect(x: hub.x - hubR + 7, y: hub.y - hubR + 7, width: (hubR - 7) * 2, height: (hubR - 7) * 2), transform: nil)
    let capColor = hubDown ? leather.shade(-0.2) : leather
    Paint.radial(ctx, cap, [capColor.shade(0.9), capColor.shade(0.1), capColor.shade(-0.3)], center: CGPoint(x: hub.x - 8, y: hub.y - 12), radius: hubR * 1.1)
    Paint.inner(ctx, cap, offset: CGSize(width: 0, height: hubDown ? 5 : 2), blur: 4, color: UIColor.black.withAlphaComponent(0.6))
    // A centring mark: ring and cross-hair, in the accent colour.
    let mark = CGMutablePath()
    mark.addEllipse(in: CGRect(x: hub.x - 15, y: hub.y - 15, width: 30, height: 30))
    for (dx, dy) in [(0.0, -1.0), (0.0, 1.0), (-1.0, 0.0), (1.0, 0.0)] {
      mark.move(to: CGPoint(x: hub.x + CGFloat(dx) * 9, y: hub.y + CGFloat(dy) * 9))
      mark.addLine(to: CGPoint(x: hub.x + CGFloat(dx) * 22, y: hub.y + CGFloat(dy) * 22))
    }
    ctx.saveGState()
    ctx.addPath(mark)
    ctx.setStrokeColor((hubDown || effectsOn ? stitch : stitch.withAlphaComponent(0.85)).cgColor)
    ctx.setLineWidth(3.2)
    ctx.setLineCap(.round)
    if hubDown || effectsOn { ctx.setShadow(offset: .zero, blur: hubDown ? 12 : 5, color: stitch.cgColor) }
    ctx.strokePath()
    ctx.restoreGState()
  }

  // MARK: Effects

  override func configureAttract() {
    chaseTimer?.invalidate()
    chaseTimer = nil
    // While SCAN QR is lit its ring is the one light moving; the chase is for waiting for a game.
    if attract && !scanning && !UIAccessibility.isReduceMotionEnabled {
      chaseTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { [weak self] _ in
        Task { @MainActor in
          guard let self else { return }
          self.chase += 1
          if self.gas < 0.02 { self.lamps.setNeedsDisplay() }
        }
      }
    }
    lamps?.setNeedsDisplay()
  }
  override func lightChanged() { lamps.setNeedsDisplay() }
  override func instrumentsChanged() {
    super.instrumentsChanged()
    if !instruments.shift || window == nil {
      shiftTimer?.invalidate(); shiftTimer = nil
      shiftBlink = true
    } else if shiftTimer == nil {
      shiftBlink = true
      shiftTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
        guard let self else { return }
        self.shiftBlink.toggle()
        self.lamps?.setNeedsDisplay()
      }
    }
    lamps?.setNeedsDisplay()
  }
  override func didMoveToWindow() { super.didMoveToWindow(); instrumentsChanged() }
  override func applyTheme() {
    super.applyTheme()
    configureFX()
  }
  override func removeFromSuperview() {
    shiftTimer?.invalidate(); shiftTimer = nil
    chaseTimer?.invalidate()
    super.removeFromSuperview()
  }

  // MARK: Steering

  /// Captures and the demo: hold the wheel at a state, ignoring the sensors.
  private(set) var posed = false
  func pose(steer: Double? = nil, gas: Double? = nil, brake: Double? = nil) {
    posed = true
    if let steer { self.steer = max(-1, min(1, steer)); tiltSteer = self.steer }
    if let gas { self.gas = max(0, min(1, gas)); gasPart.setNeedsDisplay(); lamps.setNeedsDisplay() }
    if let brake { self.brake = max(0, min(1, brake)); brakePart.setNeedsDisplay() }
    update()
  }
  /// The demo presses a face key (standard index 0-3), a paddle (4, 5), SELECT (8), START (9),
  /// CENTER (10) or MENU (16).
  func demoPress(_ index: Int, _ down: Bool) {
    if big.keys.contains(where: { $0.button.button == index }) { if down { big.press(index) } else { big.release(index) } }
    if let i = keys.firstIndex(where: { $0.index == index }) { keyDown[i] = down; keyParts[i].setNeedsDisplay() }
    if index == 4 || index == 5 { paddleDown[index - 4] = down; paddleParts[index - 4].setNeedsDisplay() }
    if index == 8 { selectDown = down; selectPart.setNeedsDisplay() }
    if index == 9 { startDown = down }
    if index == 10 { centreDown = down; centrePart.setNeedsDisplay() }
    if index == 16 { menuDown = down; menuPart.setNeedsDisplay() }
    if (12...15).contains(index) { if down { dirs.insert(index) } else { dirs.remove(index) }; crossPart.setNeedsDisplay() }
    if down { Haptics.shared.play(.button) }
    update()
  }
  func motion(_ g: CMAcceleration) {
    guard !posed, MotionSettings.tiltSteering, rimDrag == nil else { return }
    guard let angle = screenAngle(g) else { loseMotion(); return }
    lastAngle = angle
    if filterLevel != MotionSettings.smoothing {
      filterLevel = MotionSettings.smoothing
      filter = MotionSettings.filter()
    }
    // Straight ahead is level, or where CENTER put it: never wherever the phone happened to be
    // when this screen appeared. Smoothing only if chosen; a small dead zone keeps the car
    // straight when you mean straight.
    var degrees = wrapDegrees(angle - levelAngle(interfaceOrientation) - MotionSettings.wheelCentre)
    if let smoothed = filter?.callAsFunction(degrees, at: CACurrentMediaTime()) { degrees = smoothed }
    let half = max(10, MotionSettings.wheelRange / 2), dz = MotionSettings.deadzone
    let raw = max(-1, min(1, degrees / half))
    tiltSteer = abs(raw) <= dz ? 0 : (raw < 0 ? -1 : 1) * (abs(raw) - dz) / (1 - dz)
    if rimDrag == nil { steer = tiltSteer; update() }
  }
  func loseMotion() {
    guard lastAngle != nil else { return }
    lastAngle = nil; filter = MotionSettings.filter(); tiltSteer = 0
    if rimDrag == nil { steer = 0; inDetent = true; update() }
  }
  func recenter() {
    filter = MotionSettings.filter()
    if MotionSettings.tiltSteering {
      // CENTER makes the way the phone is held now straight ahead (kept across screens and
      // launches); pressed while held level, it goes back to level.
      if let a = lastAngle {
        let offset = wrapDegrees(a - levelAngle(interfaceOrientation))
        MotionSettings.wheelCentre = abs(offset) < 4 ? 0 : offset
      }
      tiltSteer = 0
    }
    steer = 0
    Theme.success()
    screen.say(MotionSettings.tiltSteering ? (MotionSettings.wheelCentre == 0 ? tr("Centred: level") : tr("Centred")) : tr("Straight"), seconds: 1)
    update()
  }
  /// A game or its connection came or went: a gas that stays goes to zero, so no car drives off by
  /// itself and the screen never shows a level the game does not get.
  func dropGas() {
    guard gasStays, gas > 0 else { return }
    setPedal(gas: true, 0); update()
  }
  func reset() {
    gas = 0
    steer = 0; tiltSteer = 0; lastAngle = nil; filter = MotionSettings.filter()
    letGo()
  }
  override func letGo() {
    super.letGo()
    // A gas that stays keeps its level; one that springs back comes back with the brake.
    if !gasStays { gas = 0 }
    brake = 0; pedalLocked = [false,false]
    keyDown = [false, false, false, false]; paddleDown = [false, false]
    startDown = false; selectDown = false; menuDown = false; hubDown = false; centreDown = false; dirs = []
    targets = [:]
    if rimDrag != nil { rimDrag = nil; steer = MotionSettings.tiltSteering ? tiltSteer : 0 }
    parts.forEach { $0.setNeedsDisplay() }
    update()
  }
  private func applyAngle() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    wheelLayer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(steer * max(10, MotionSettings.wheelRange / 2) * .pi / 180)))
    CATransaction.commit()
  }
  private func update() {
    applyAngle()
    // Detent and lock clicks with hysteresis: a steady hand never makes them chatter.
    let a = abs(steer)
    if a < 0.015 {
      if !inDetent { inDetent = true; Haptics.shared.tick() }
    } else if a > 0.06 { inDetent = false }
    if a > 0.995 {
      if !atLock { atLock = true; Haptics.shared.play(.edge) }
    } else if a < 0.94 { atLock = false }
    if screen.practice == nil {
      let q = { (v: Double) in (v * 20).rounded() / 20 }
      screen.gauges = [LCDScreen.Gauge(label: "", value: q(steer), signed: true)]
      // Turning the phone steers and needs no word; only a phone that cannot says what to do.
      screen.gaugeTag = MotionSettings.tiltSteering && (lastAngle != nil || posed) && rimDrag == nil ? "" : tr("DRAG")
    }
    emit()
  }
  private func emit() {
    var c = Controls()
    c.axes[0] = steer
    c.buttons[6] = brake
    // The brake takes over from a gas that was left on, until it is let go.
    c.buttons[7] = braking ? 0 : gas
    for i in dirs { c.buttons[i] = 1 }
    for (i, k) in keys.enumerated() { c.buttons[k.index] = keyDown[i] ? 1 : 0 }
    c.buttons[4] = paddleDown[0] ? 1 : 0
    c.buttons[5] = paddleDown[1] ? 1 : 0
    c.buttons[8] = selectDown && wayOut != .select ? 1 : 0
    c.buttons[9] = startDown && wayOut != .start ? 1 : 0
    big.write(to: &c)
    emitInput(c)
  }

  // MARK: Touch

  private var wheelAngle: CGFloat { CGFloat(steer * max(10, MotionSettings.wheelRange / 2) * .pi / 180) }
  /// A design point in the wheel's own (unturned) frame.
  private func onWheel(_ p: CGPoint) -> CGPoint {
    let a = -wheelAngle, dx = p.x - hub.x, dy = p.y - hub.y
    return CGPoint(x: hub.x + dx * cos(a) - dy * sin(a), y: hub.y + dx * sin(a) + dy * cos(a))
  }
  private var controlHits: (menu: CGRect, centre: CGRect, start: CGRect) {
    guard let h = practiceLayout?.hits else { return dash.hits }
    return (h.menu, h.centre, h.start)
  }
  private var dashHits: [CGRect] { Kit.dashHits([menuC,selectC,startC,centreC],scale:scale,canvas:canvas) }
  private func target(at p: CGPoint) -> Target? {
    if cockpit != nil {
      if let button = big.at(p) { return .big(button) }
      if practiceLayout?.hits.close.contains(p) == true { return .select }
      let hits = controlHits
      if hits.start.contains(p) { return .start }
      if hits.menu.contains(p) { return .menu }
      if hits.centre.contains(p) { return .centre }
    } else {
      // The rooms round close keys overlap: a touch belongs to the nearest one.
      func away(_ c: CGPoint) -> CGFloat { hypot(p.x - c.x, p.y - c.y) }
      if let i = keys.indices.min(by: { away(keys[$0].c) < away(keys[$1].c) }), away(keys[i].c) < keyR + 14 { return .key(i) }
      if dashHits[2].contains(p) { return .start }
      if dashHits[1].contains(p) { return .select }
      if dashHits[0].contains(p) { return .menu }
      if dashHits[3].contains(p) { return .centre }
      // L and R reach to the corner of the screen, where the index finger comes over the edge.
      for i in 0..<2 where p.y < 126 && (i == 0 ? p.x < endRect(0).maxX + 6 : p.x > endRect(1).minX - 6) { return .paddle(i) }
      if hypot(p.x - crossC.x, p.y - crossC.y) < dishR + 8 { return .cross }
    }
    let w = onWheel(p)
    let d = hypot(w.x - hub.x, w.y - hub.y)
    // Steering by tilt, the wheel ignores touches: a thumb resting on the rim must never freeze
    // the steering, and a brush of the hub must never move straight ahead.
    if !MotionSettings.tiltSteering || lastAngle == nil {
      if d < hubR + 10 { return .hub }
      if d > innerR - 30 && d < outer + 22 && w.y < outerFlatY + 18 { return .rim }
    }
    if brakeRect.insetBy(dx: -24, dy: -26).contains(p) { return .brake }
    if gasRect.insetBy(dx: -24, dy: -26).contains(p) { return .gas }
    // What the pedal leaves of a console belongs to its button: a thumb never has to aim.
    for (pod, side) in zip(pods, bigKeys) where pod.contains(p) { return big.at(p, among: side, anywhere: true).map { .big($0) } }
    return nil
  }
  private func gasValue(_ p: CGPoint) -> Double {
    guard gasStays else { return pedalValue(p, gasRect) }
    return Double(min(1, max(0, (gasRect.maxY - plateH / 2 - p.y) / gasTravel)))
  }
  private func steerCross(_ p: CGPoint) {
    let dx = p.x - crossC.x, dy = p.y - crossC.y
    let next = hypot(dx, dy) < dishR * 0.16 ? [] : ControllerPad.dpadDirections(angle: atan2(dy, dx) * 180 / .pi, console: false)
    guard next != dirs else { return }
    if !next.subtracting(dirs).isEmpty { PressFeedback.press(.button) }
    dirs = next
    crossPart.setNeedsDisplay()
  }
  private func pedalValue(_ p: CGPoint, _ rect: CGRect) -> Double {
    let f = Double(min(1, max(0, (p.y - rect.minY) / rect.height)))
    return 1 - f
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
      case .key(let i): keyDown[i] = true; keyParts[i].setNeedsDisplay(); PressFeedback.press(.button); pixelBurst(keyParts[i], color: theme.buttons[colourPosition(keys[i].index)])
      case .paddle(let i): paddleDown[i] = true; paddleParts[i].setNeedsDisplay(); PressFeedback.press(.shoulder); pixelBurst(paddleParts[i], color: theme.controlAccent.first ?? .white)
      case .cross: steerCross(p)
      case .start:
        startDown = true; PressFeedback.press(.small)
        // A pause menu: the gas goes to zero, never on by itself when the game goes on.
        if gasStays { setPedal(gas: true, 0) }
      case .select: selectDown = true; selectPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .centre: centreDown = true; centrePart.setNeedsDisplay(); PressFeedback.press(.small)
      case .menu: menuDown = true; menuPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .hub: hubDown = true; rimPart.setNeedsDisplay(); PressFeedback.press(.small)
      case .rim:
        let w = p, a = atan2(w.y - hub.y, w.x - hub.x)
        rimDrag = (ObjectIdentifier(t), a, steer)
      case .brake: setPedal(gas: false, pedalValue(p, brakeRect))
      case .gas: setPedal(gas: true, gasValue(p))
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
      case .brake: setPedal(gas: false, pedalValue(p, brakeRect)); changed = true
      case .gas: setPedal(gas: true, gasValue(p)); changed = true
      case .cross: steerCross(p); changed = true
      case .rim:
        guard let drag = rimDrag, drag.touch == ObjectIdentifier(t) else { continue }
        let a = atan2(p.y - hub.y, p.x - hub.x)
        var delta = Double(a - drag.angle) * 180 / .pi
        delta = wrapDegrees(delta)
        steer = max(-1, min(1, drag.steer + delta / max(10, MotionSettings.wheelRange / 2)))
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
      case .key(let i): keyDown[i] = false; keyParts[i].setNeedsDisplay(); Haptics.shared.play(.release)
      case .paddle(let i): paddleDown[i] = false; paddleParts[i].setNeedsDisplay()
      case .start: startDown = false
      case .select: selectDown = false; selectPart.setNeedsDisplay()
      case .centre:
        centreDown = false
        centrePart.setNeedsDisplay()
        if !cancelled { recenter() }
      case .menu:
        menuDown = false
        menuPart.setNeedsDisplay()
        if !cancelled { onMenu?() }
      case .hub:
        hubDown = false
        rimPart.setNeedsDisplay()
        if !cancelled { recenter() }
      case .rim:
        if rimDrag?.touch == ObjectIdentifier(t) {
          rimDrag = nil
          if MotionSettings.tiltSteering {
            steer = tiltSteer
          } else {
            UIView.animate(withDuration: 0.25) { self.steer = 0; self.applyAngle() }
            steer = 0
          }
        }
      case .brake: setPedal(gas: false, 0)
      case .gas: if gasStays { gasPart.setNeedsDisplay() } else { setPedal(gas: true, 0) }
      case .cross: dirs = []; crossPart.setNeedsDisplay()
      }
    }
    update()
    if leaves { onDisconnect?() }
  }
  private var pedalLocked = [false,false]
  private func setPedal(gas isGas: Bool, _ value: Double) {
    let old = isGas ? gas : brake
    if isGas { gas = value } else { brake = value }
    if (old == 0) != (value == 0) { if value == 0 { Haptics.shared.play(.release) } else { PressFeedback.press(.shoulder) } }
    let index = isGas ? 1 : 0
    if value < 0.94 { pedalLocked[index] = false }
    if !pedalLocked[index] && value >= 0.99 {
      if old > 0 { Haptics.shared.play(.edge) }
      pedalLocked[index] = true
    }
    (isGas ? gasPart : brakePart)?.setNeedsDisplay()
    if !isGas && gasStays { gasPart?.setNeedsDisplay() }
    if isGas { lamps.setNeedsDisplay() }
  }

  // MARK: Accessibility

  private func buildAccessibility() {
    isAccessibilityElement = false
  }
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
      for k in keys { element(legend(k.index).spokenName, "wheel.button\(k.index)", CGRect(x: k.c.x - keyR, y: k.c.y - keyR, width: keyR * 2, height: keyR * 2)) }
      for k in big.keys { element(k.button.label, "wheel.button\(k.button.button)", CGRect(x: k.center.x - k.radius, y: k.center.y - k.radius, width: k.radius * 2, height: k.radius * 2)) }
      if cockpit == nil {
        element(tr("D-pad"), "wheel.dpad", CGRect(x: crossC.x - arm, y: crossC.y - arm, width: arm * 2, height: arm * 2))
        element("L", "wheel.l", endRect(0))
        if practiceKey.isHidden { element("R", "wheel.r", endRect(1)) } else { items.append(practiceKey) }
      }
      element(tr("Brake"), "wheel.brake", brakeRect)
      element(tr("Gas"), "wheel.gas", gasRect)
      element(tr("Centre the wheel"), "wheel.center", CGRect(x: hub.x - hubR, y: hub.y - hubR, width: hubR * 2, height: hubR * 2))
      if cockpit != nil {
        let hits = controlHits
        if let practiceLayout { element(tr("Back"), "wheel.select", practiceLayout.hits.close) }
        element(disconnects ? tr("Disconnect") : tr("Start"), "wheel.start", hits.start)
        element(tr("Centre the wheel"), "wheel.centre", hits.centre)
        element(tr("Menu"), "Controller options", hits.menu)
        return [screen] + items
      }
      element(disconnects ? tr("Disconnect") : scansOnSelect ? tr("Scan QR code") : tr("Select"), "wheel.select", dashHits[1])
      element(scansOnSelect ? tr("Enter code") : tr("Start"), "wheel.start", dashHits[2])
      element(tr("Centre the wheel"), "wheel.centre", dashHits[3])
      element(tr("Menu"), "Controller options", dashHits[0])
      return [screen] + items
    }
    set {}
  }
}
