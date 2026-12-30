import UIKit

// The plastic cap has a short painted travel. A thumb can use the entire well.
// Keep this radial curve in sync with Android and the browser controller.
enum TouchStick {
  static func vector(_ point: CGPoint, center: CGPoint, radius: CGFloat) -> CGPoint {
    let x = point.x - center.x, y = point.y - center.y
    let length = hypot(x, y)
    guard radius.isFinite, radius > 0, length.isFinite, length > radius * 0.04 else { return .zero }
    // Quiet center, full output near the rim, and extra precision for small pushes.
    let t = min(1, (length / radius - 0.04) / 0.92)
    let gain = t * (0.8 + 0.2 * t) / length
    return CGPoint(x: x * gain, y: y * gain)
  }
}

/// Haptics for the controller: prepared generators so every press lands instantly.
@MainActor final class Haptics {
  static let shared = Haptics()
  private let rigid = UIImpactFeedbackGenerator(style: .rigid)
  private let medium = UIImpactFeedbackGenerator(style: .medium)
  private let soft = UIImpactFeedbackGenerator(style: .soft)
  private let light = UIImpactFeedbackGenerator(style: .light)
  private let heavy = UIImpactFeedbackGenerator(style: .heavy)
  private let selection = UISelectionFeedbackGenerator()
  /// Button haptics (the player's setting): taps on key presses, menu ticks. The game's own
  /// rumble is a separate setting in FeedbackPlayer.
  var enabled: Bool { PressFeedback.haptics > 0 }
  /// 0 off, 1 light, 2 normal, 3 strong.
  var level: Int { PressFeedback.haptics }
  func prepare() { [rigid, medium, soft, light, heavy].forEach { $0.prepare() }; selection.prepare() }
  enum Kind { case button, dpad, shoulder, small, release, edge }
  func play(_ kind: Kind) {
    let level = self.level
    guard level > 0 else { return }
    let k: CGFloat = level == 1 ? 0.5 : 1
    let press = level == 3 ? heavy : rigid
    switch kind {
    case .button: press.impactOccurred(intensity: k); press.prepare()
    case .dpad: medium.impactOccurred(intensity: 0.8 * k); medium.prepare()
    case .shoulder: (level == 3 ? heavy : medium).impactOccurred(intensity: k); medium.prepare(); heavy.prepare()
    case .small: light.impactOccurred(intensity: 0.75 * k); light.prepare()
    case .release: soft.impactOccurred(intensity: 0.4 * k); soft.prepare()
    case .edge: light.impactOccurred(intensity: 0.45 * k); light.prepare()
    }
  }
  func tick() { guard enabled else { return }; selection.selectionChanged(); selection.prepare() }
}

/// The controller's layers, bottom to top, where a press's light belongs (Kaan, 21 Dec 2026:
/// "when I press a button - the effects should radiate from under the buttons - over the
/// controller - ... includin the buttonpad"). The look's own moving light stays on the shell
/// under the fittings; a press's light starts under the pressed cap and spreads over the wells,
/// the button pad and the shell; the caps and the screen stay on top of it.
enum PadStack {
  static let finish: CGFloat = 0.5
  static let fittings: CGFloat = 1
  static let pressLight: CGFloat = 1.5
  static let caps: CGFloat = 2
  static let sticks: CGFloat = 3
  static let screen: CGFloat = 4
}

/// One drawn part of the controller. It paints in design units through `draw`.
final class PartLayer: CALayer {
  var painter: ((CGContext) -> Void)?
  var mapping = CGAffineTransform.identity
  override init() {
    super.init()
    contentsScale = UIScreen.main.scale
    needsDisplayOnBoundsChange = true
  }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(in ctx: CGContext) {
    // Paint from the untransformed origin: once a part is turned or slid (the wheel, the attitude
    // ball), `frame` is the box around it, and a repaint would shift the drawing by the difference.
    ctx.translateBy(x: -(position.x - anchorPoint.x * bounds.width), y: -(position.y - anchorPoint.y * bounds.height))
    ctx.concatenate(mapping)
    Paint.base = contentsScale
    painter?(ctx)
  }
  override func action(forKey event: String) -> CAAction? { nil }
}

/// The controller, drawn natively: body, D-pad, face buttons, shoulders, sticks, Select, Start,
/// a MENU key and an LCD built into the body. Pro finishes add animated effects.
final class ControllerPad: UIView {
  var compact: CompactPad? { didSet { if oldValue != compact { rebuild(relabelled: oldValue?.controls == compact?.controls) } } }
  var captions: [String: String] = [:] { didSet { if oldValue != captions { fittings.setNeedsDisplay(); configureFX(); buildAccessibility() } } }
  var completeControls = false { didSet { if oldValue != completeControls { reset(); rebuild() } } }
  /// A controller built from parts (GamepadParts.swift): a game's view or the player's own choice,
  /// on the grip or the compact body. nil for the built-in layouts.
  struct PartsRequest: Equatable {
    var choice: PartsChoice; var compactBody = false; var start = false
    /// The request without its names and colours. One that has some keeps an empty list of them: a
    /// built-in combination is drawn from parts only then.
    var controls: PartsRequest {
      var bare = choice.bare
      if choice.names != nil || choice.colors != nil { bare.names = [:] }
      return PartsRequest(choice: bare, compactBody: compactBody, start: start)
    }
  }
  var parts: PartsRequest? { didSet { if oldValue != parts { rebuild(relabelled: oldValue?.controls == parts?.controls) } } }
  /// The part buttons that send no gamepad button and are held now, in control order, every time
  /// that list changes (they travel as part-keys).
  var onParts: (([String]) -> Void)?
  /// How the face buttons are marked: A at the bottom, B at the bottom, or the four shapes.
  var labelSet = FaceLabelSet.classic {
    didSet {
      if oldValue != labelSet {
        redrawKeyNames()
        // VoiceOver names follow the printed letters or shapes.
        buildAccessibility()
        // The home's footer draws the key that plays, which can change with the marking.
        screen.setNeedsDisplay()
      }
      mirror?.labelSet = labelSet
    }
  }
  /// For callers that only tell A at the bottom from B at the bottom. Shapes count as A at the
  /// bottom: the bottom button confirms in menus.
  var standardLabels: Bool {
    get { labelSet.confirmsAtBottom }
    set { labelSet = newValue ? .standard : .classic }
  }
  var faceLabels: [String]? {
    didSet {
      if oldValue != faceLabels { redrawKeyNames(); buildAccessibility() }
      mirror?.faceLabels = faceLabels
    }
  }
  /// The face keys and, on a pad a game built from parts, the keys that stand in for them. A
  /// caption that repeats its key's name is left out, so the captions follow too.
  private func redrawKeyNames() {
    faces.forEach { $0?.setNeedsDisplay() }
    partLayers.values.forEach { $0.setNeedsDisplay() }
    if !captions.isEmpty { fittings.setNeedsDisplay() }
  }
  var instruments = GamepadInstruments() { didSet { screen.gameLines = instruments.lcd; mirror?.instruments = instruments } }
  /// A game's own big buttons, for the wheel and the flight stick. The gamepad keeps its own.
  var cockpit: Cockpit? { didSet { mirror?.cockpit = cockpit } }
  /// The game's colour for this phone's player (`BodyGlow.player`): the edge around the controller
  /// glows in it. Nil leaves the finish's own grey.
  var playerColor: UIColor? { didSet { glow.player = playerColor; mirror?.glow.player = playerColor } }
  /// What the button at a standard index (0 bottom, 1 right, 2 left, 3 top) shows.
  func legend(_ index: Int) -> FaceLegend { FaceLabels.legend(index, set: labelSet, custom: faceLabels, menu: console) }
  /// The button's name in words: its letter, or the shape's name.
  func letter(_ index: Int) -> String { legend(index).name }
  /// The key that plays on the last computer from the home (the menus' accept key: the bottom
  /// one unless B is printed there), as this controller paints it, for the LCD to draw.
  var playKey: LCDKey {
    let index = labelSet.confirmsAtBottom ? 0 : 1, position = index == 0 ? 2 : 1
    return LCDKey(mark: .legend(FaceLabels.legend(index, set: labelSet, custom: nil, menu: true)), cap: theme.buttons[position], ink: theme.labels[position])
  }
  /// In the menu the console's two keys are a green accept key with a check mark and a red back
  /// key with a back arrow, whatever the buttons show in a game (Kaan, 18 Dec 2026: "don't have
  /// X O - have YES / BACK etc. - or maybe icons"). Positions: north 0, east 1, south 2, west 3.
  func menuIcon(_ position: Int) -> MenuKeyIcon? {
    guard layout.kind == .console, position == 1 || position == 2 else { return nil }
    return position == (labelSet.confirmsAtBottom ? 2 : 1) ? .confirm : .back
  }
  #if DEBUG
  /// Pixel tests compare a face button with and without its letter or shape.
  var legendsHidden = false { didSet { if oldValue != legendsHidden { redrawKeyNames() } } }
  #endif
  var twoButtons = false { didSet { if oldValue != twoButtons { reset(); rebuild() } } }
  var analog = false { didSet { if oldValue != analog { reset(); rebuild() } } }
  /// While a menu is open the controller becomes a wide handheld with a big screen.
  var console = false { didSet { if oldValue != console { reset(); rebuild() } } }
  /// The list on that screen is a game's own: the keys go to the game.
  var gameConsole = false { didSet { if oldValue != gameConsole, console { reset(); rebuild() } } }
  /// Re-reads the trigger placement setting.
  func refreshLayout() { reset(); rebuild() }
  var look = ControllerLook.matched("classic") {
    didSet {
      guard oldValue != look else { return }
      let wasShiny = shiny
      theme = look.theme
      shell = nil
      metalLight.isHidden = theme.texture != .metal
      metalLight.setNeedsDisplay()
      if wasShiny != shiny { onShinyChange?() }
      // A look changes no geometry: the same parts repaint in place (the finish list repaints
      // the controller on every move of its highlight) and whatever is held stays held.
      for part in layer.sublayers ?? [] where part is PartLayer { part.setNeedsDisplay() }
      screen.style = LCDScreen.Style(back: theme.lcdBack, ink: theme.lcdInk, glow: theme.lcdGlow)
      showGlow()
      configureFX()
      configureAttract()
      mirror?.theme = theme
    }
  }
  var skinName: String {
    get { look.finish }
    set { look = .matched(newValue) }
  }
  /// Pro effects on or off (and always off with Reduce Motion).
  var animation = true { didSet { if oldValue != animation { configureFX(); onShinyChange?() }; mirror?.effects = animation } }
  /// Before a game is joined the face buttons light up in turn, like an arcade attract loop.
  var attract = false { didSet { if oldValue != attract { configureAttract() }; mirror?.attract = attract } }
  var onInput: ((Controls) -> Void)?
  /// While practising SELECT is the way out: it turns red and reads CLOSE (on every mode).
  var selectCloses = false { didSet { if oldValue != selectCloses { select.setNeedsDisplay() }; mirror?.selectCloses = selectCloses } }
  var disconnects = false { didSet { if oldValue != disconnects { select.setNeedsDisplay(); buildAccessibility() }; mirror?.disconnects = disconnects } }
  /// Before a game is joined SELECT is the SCAN QR key (lit lime, the only light breathing on the
  /// controller) and START reads ENTER CODE.
  var scansOnSelect = false { didSet { if oldValue != scansOnSelect { select.setNeedsDisplay(); start.setNeedsDisplay(); buildAccessibility(); configureAttract() }; mirror?.scansOnSelect = scansOnSelect } }
  /// Where SCAN QR sits, seen from the LCD, for the arrow the home's words point with.
  var scanToward: LCDPrompt.Toward {
    guard layout.hasSelect, layout.kind != .console, screen.frame.width > 0 else { return .none }
    let key = layout.select.applying(mapping), glass = screen.frame
    if key.y > glass.maxY { return .down(min(0.9, max(0.1, (key.x - glass.minX) / glass.width))) }
    return key.x < glass.minX ? .left : .none
  }
  /// The MENU key on the body.
  var onMenu: (() -> Void)?
  /// The menu console's gold Get Pro key.
  var onPro: (() -> Void)?
  /// Pixel FX (Pro): presses throw little pixel-art bits.
  var pixelFX: PixelFX = .off { didSet { mirror?.pixelFX = pixelFX } }
  private var proPart: PartLayer?, proGlow = CALayer(), proDown = false
  /// The menu console's WEBSITE / APP key (opens controller.plus) and SHARE key (sends the link).
  var onLanguage: (() -> Void)?
  var onWebsite: (() -> Void)?, onShare: ((UIView) -> Void)?
  /// The menu console's printed contact address: a plain email to it.
  var onContact: (() -> Void)?
  private var languagePart: PartLayer?, languageDown = false
  private var websitePart: PartLayer?, sharePart: PartLayer?, websiteDown = false, shareDown = false
  var player = "PLAYER" { didSet { screen.player = player; mirror?.screen.player = player } }
  /// `player` is a name from elsewhere (the game's label for this player): capitals by the name rule.
  var playerIsName = false { didSet { screen.playerIsName = playerIsName; mirror?.screen.playerIsName = playerIsName } }
  var connectionText = "Not connected · —" { didSet { screen.connection = connectionText; mirror?.screen.connection = connectionText } }
  var hint = "READY" { didSet { screen.hint = hint; mirror?.screen.hint = hint } }
  /// The hint came from the computer or game (its own words, English capitals).
  var hintFromGame = false { didSet { screen.hintFromGame = hintFromGame; mirror?.screen.hintFromGame = hintFromGame } }
  var linkStatus = ControllerLinkStatus() {
    didSet {
      guard oldValue != linkStatus else { return }
      screen.linkStatus = linkStatus
      configureLight()
      signalLayer.setNeedsDisplay()
      mirror?.linkStatus = linkStatus
    }
  }
  /// The wheel or flight surface showing instead of the pad: it gets the same status, finish
  /// and effects, so every mode shows one controller's state.
  weak var mirror: (any ControlSurface)? {
    didSet {
      guard let m = mirror else { return }
      m.theme = theme
      m.effects = animation
      m.pixelFX = pixelFX
      m.labelSet = labelSet
      m.faceLabels = faceLabels
      m.cockpit = cockpit
      m.instruments = instruments
      m.glow.player = playerColor
      m.selectCloses = selectCloses
      m.disconnects = disconnects
      m.scansOnSelect = scansOnSelect
      m.attract = attract
      m.linkStatus = linkStatus
      m.screen.player = player
      m.screen.playerIsName = playerIsName
      m.screen.connection = connectionText
      m.screen.hint = hint
      m.screen.hintFromGame = hintFromGame
      m.screen.notice = screen.notice
    }
  }
  /// The LCD built into the body.
  let screen = LCDScreen()
  private(set) var theme = PadTheme.classic
  private(set) var layout = PadLayout.make(complete: false, twoButtons: false, analog: false)
  /// The screen the controller fills (design size, scale, the edges controls keep clear of).
  private var fit = ScreenFit()
  private var scale: CGFloat { fit.scale }
  /// Design units to points: the scale, and on a screen squarer than 16:9 the centred canvas's
  /// offset from the top (0 on phones).
  private var mapping: CGAffineTransform { CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: 0, ty: fit.offset) }
  private let body = PartLayer(), fittings = PartLayer(), lightLayer = PartLayer(), signalLayer = PartLayer(), fx = CALayer()
  /// A press's light (sparks and pixel bits): over the wells and the button pad, under every cap
  /// and the screen, inside the controller's outline. See `PadStack`.
  private let pressLight = CALayer()
  /// The glow under the body (see `BodyGlow`): the shell with both shoulder flaps at rest, and
  /// both trigger flaps when the triggers are stacked above them. The handheld shapes (compact,
  /// the settings console) have no flaps.
  let glow = BodyGlowLayer()
  /// Black under each see-through flap, wherever a press puts it (see `paintBackings`).
  private let backing = PartLayer()
  private func showGlow() {
    var m = mapping
    let silhouette = ([layout.bodyPath()] + flaps().map { layout.shoulderPath(left: $0.left, trigger: $0.trigger) }).compactMap { $0.copy(using: &m) }
    glow.show(silhouette, seeThrough: [layout.bodyPath().copy(using: &m)!], size: bounds.size, unit: scale, theme: theme)
  }
  /// The flaps behind the shell, back to front: the bumpers, and behind them the triggers when
  /// those are stacked above.
  private func flaps() -> [(left: Bool, trigger: Bool)] {
    guard ![.console, .compact].contains(layout.kind), layout.parts?.shoulderRow != "none" else { return [] }
    return (layout.triggers && layout.triggerStyle == .stacked ? [true, false] : [false]).flatMap { trigger in [(left: true, trigger: trigger), (left: false, trigger: trigger)] }
  }
  private func flapHeld(left: Bool, trigger: Bool) -> Bool { pressed.buttons[(left ? 4 : 5) + (trigger ? 2 : 0)] > 0.5 }
  /// A flap where it is now: a held one sinks 3 units.
  private func placedFlap(left: Bool, trigger: Bool) -> CGPath {
    var t = CGAffineTransform(translationX: 0, y: flapHeld(left: left, trigger: trigger) ? 3 : 0)
    return layout.shoulderPath(left: left, trigger: trigger).copy(using: &t)!
  }
  /// A see-through flap keeps the black screen behind it, so its approved colour shows over
  /// black and not over the glow. Every backing goes down before any flap: a bumper's would hide
  /// the trigger a clear bumper shows. Solid plastic simply covers the glow.
  private func paintBackings(_ ctx: CGContext) {
    guard BodyGlow.seeThrough(theme) else { return }
    ctx.setFillColor(UIColor.black.cgColor)
    for f in flaps() { ctx.addPath(placedFlap(left: f.left, trigger: f.trigger)); ctx.fillPath() }
  }
  /// Shell light and particles sit beneath fittings; held feedback is painted by each control.
  let bodyEffectLayer = CALayer()
  private let finishFX = FinishEffectLayer()
  /// Polished metal's light, above the body and beneath the fittings, as the SDK's effects canvas.
  private let metalLight = PartLayer()
  /// The phone's tilt for a shiny look (LookTilt.swift): the metal's light, the sheen and gold keys follow it.
  private(set) var light = LookLight.rest
  /// The look's light follows the phone's tilt.
  var shiny: Bool { LookTilt.reacts(theme) }
  /// Called when the look changes whether it follows the tilt (the app starts or stops its motion).
  var onShinyChange: (() -> Void)?
  func setLight(_ next: LookLight) {
    guard next != light else { return }
    light = next
    if theme.texture == .metal { metalLight.setNeedsDisplay() }
    if theme.keyMetal != nil { dpad?.setNeedsDisplay(); faces.forEach { $0?.setNeedsDisplay() } }
    finishFX.follow(next)
  }
  private var shoulders: [PartLayer] = [], triggers: [PartLayer] = []
  private var faces: [PartLayer?] = [], dpad: PartLayer?, sticks: [PartLayer?] = [nil, nil]
  private var select = PartLayer(), start = PartLayer(), menu = PartLayer()
  private var attractLayers: [CALayer] = []
  private var pressed = Controls(), menuDown = false
  /// A parts layout's controls: one layer each, the extras held now, and what each was last
  /// drawn as (a change repaints only that control).
  private var partLayers: [String: PartLayer] = [:]
  private var heldExtras: [String] = []
  private var partDrawn: [String: String] = [:]
  private var stickValues: [CGPoint] = [.zero, .zero]
  private var dpadDirections = Set<Int>()

  private enum Target: Equatable { case button(Int), dpad, stick(Int), menu, language, pro, part(String), website, share, contact }
  private struct Touch { var target: Target; var point: CGPoint; var began: CFTimeInterval; var click: Int? = nil; var held = false; var sector: Int? = nil; var vertical = false; var landing: CGPoint?; var slop: CGFloat = 0
    func quiet(_ point: CGPoint) -> Bool {
      guard let landing else { return false }
      return hypot(point.x-landing.x,point.y-landing.y) <= slop
    }
    var origin: CGPoint?; var triggerY: CGFloat?; var away = false; var tick = false }
  private var touches: [ObjectIdentifier: Touch] = [:]
  private var lastTap = [Int: Double]()
  private var pulses: [Int: CFTimeInterval] = [:]
  /// Accessibility presses of part buttons that send no gamepad button, and the part D-pads' arms.
  private var extraPulses: [String: CFTimeInterval] = [:]
  private var partCrosses: [String: Set<Int>] = [:]

  /// The drawn body inside the view, for overlays.
  var drawnRect: CGRect { CGRect(origin: CGPoint.zero, size: layout.size).applying(mapping) }
  /// A rectangle in percent of the drawn body (centre x, centre y, width, height).
  func percentRect(_ v: [Double]) -> CGRect {
    let r = drawnRect
    return CGRect(x: r.minX + r.width * (v[0] - v[2] / 2) / 100, y: r.minY + r.height * (v[1] - v[3] / 2) / 100, width: r.width * v[2] / 100, height: r.height * v[3] / 100)
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isMultipleTouchEnabled = true
    backgroundColor = .black
    layer.addSublayer(glow)
    backing.zPosition = -3
    layer.addSublayer(backing)
    layer.addSublayer(body)
    layer.addSublayer(lightLayer)
    layer.addSublayer(signalLayer)
    bodyEffectLayer.zPosition = 0.5
    layer.addSublayer(bodyEffectLayer)
    metalLight.zPosition = 0.5
    bodyEffectLayer.addSublayer(metalLight)
    bodyEffectLayer.addSublayer(finishFX)
    bodyEffectLayer.addSublayer(fx)
    metalLight.painter = { [weak self] ctx in
      guard let self else { return }
      LookPattern.metal(ctx, CGRect(origin: .zero, size: self.layout.size), self.layout.bodyPath(), self.theme, self.light)
    }
    fittings.zPosition = PadStack.fittings
    layer.addSublayer(fittings)
    pressLight.zPosition = PadStack.pressLight
    layer.addSublayer(pressLight)
    addSubview(screen)
    screen.scanKeyDirection = { [weak self] in self?.scanToward ?? .none }
    screen.homeKey = { [weak self] in self?.playKey }
    screen.layer.zPosition = 4
    isAccessibilityElement = false
    accessibilityIdentifier = "controller-pad"
    Haptics.shared.prepare()
    rebuild()
    NotificationCenter.default.addObserver(self, selector: #selector(proChanged), name: Purchases.changed, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  /// The console's gold key says whether Pro is active ("★ PRO" or "★ " + GET PRO, and its spoken
  /// name): it follows the store the moment Pro changes, not the next time it happens to repaint.
  @objc private func proChanged() {
    guard layout.proKey != nil else { return }
    proPart?.setNeedsDisplay()
    buildAccessibility()
  }

  // MARK: Building

  private func part(_ z: CGFloat, _ painter: @escaping (CGContext) -> Void) -> PartLayer {
    let p = PartLayer()
    p.painter = painter
    p.zPosition = z
    // Keep the sublayers in their stacking order too: the screen honours zPosition, but
    // layer.render(in:) (captures, snapshots) draws in array order, and a shoulder added after
    // the body was drawn over it there (a store capture showed huge, broken-looking L and R).
    let index = layer.sublayers?.firstIndex { $0.zPosition > z } ?? layer.sublayers?.count ?? 0
    layer.insertSublayer(p, at: UInt32(index))
    return p
  }
  /// Which parts a layout has. The part layers are built for one such set; a layout with another
  /// set needs them built again, not only moved.
  private struct PartSet: Equatable {
    var triggers: Bool, innerTriggers: Bool, shoulders: Bool, dpad: Bool, faces: [Bool], sticks: [Bool], pro: Bool, parts: [String] = [], links = false, menu = true
    init(_ l: PadLayout) {
      triggers = l.triggers; innerTriggers = l.triggerStyle == .inner
      shoulders = ![.console, .compact].contains(l.kind) && l.parts?.shoulderRow != "none"
      parts = l.parts?.controls.map(\.id) ?? []
      dpad = l.leftStick == nil || l.kind == .complete
      faces = (0..<4).map { l.facePositions[$0] != nil }
      sticks = [l.leftStick != nil, l.rightStick != nil]; pro = l.proKey != nil; links = l.websiteKey != nil; menu = l.hasMenuKey
    }
  }
  private var builtParts: PartSet?
  /// Other names or colours on the same controls are printed in place, so a stick or a button the
  /// player holds stays held. Other controls are another pad, and everything is let go.
  private func rebuild(relabelled: Bool) {
    guard relabelled else { reset(); rebuild(); return }
    layout = makeLayout()
    shell = nil
    laidOut = nil
    setNeedsLayout()
  }
  private func rebuild() {
    layout = makeLayout()
    shell = nil
    buildParts()
    body.zPosition = 0
    body.painter = { [weak self] ctx in self?.drawShell(ctx) }
    backing.painter = { [weak self] ctx in self?.paintBackings(ctx) }
    fittings.painter = { [weak self] ctx in self?.paintFittings(ctx) }
    signalLayer.zPosition = 2
    signalLayer.painter = { [weak self] ctx in
      guard let self else { return }
      Kit.signalDots(ctx, center: CGPoint(x: self.layout.lcd.maxX - 6, y: self.lightRect.midY), status: self.linkStatus)
    }
    lightLayer.zPosition = 2
    lightLayer.painter = { [weak self] ctx in self?.paintLight(ctx) }
    fx.zPosition = 2
    finishFX.zPosition = 1
    screen.style = LCDScreen.Style(back: theme.lcdBack, ink: theme.lcdInk, glow: theme.lcdGlow)
    laidOut = nil
    setNeedsLayout()
  }
  /// One layer per part of the current layout. Called again whenever the layout's set of parts
  /// changes: the playing pads have no Get Pro key and the settings console (in either
  /// orientation) has, and turning the phone used to leave the glow with no key on it.
  private func buildParts() {
    builtParts = PartSet(layout)
    (shoulders + triggers + faces.compactMap { $0 } + [dpad].compactMap { $0 } + sticks.compactMap { $0 } + [select, start, menu] + Array(partLayers.values)).forEach { $0.removeFromSuperlayer() }
    partLayers = [:]; partDrawn = [:]
    // Shoulders sit behind the body and peek over the grips (top triggers behind them).
    triggers = layout.triggers ? [true, false].map { left in part(layout.triggerStyle == .inner ? 2 : -2) { [weak self] ctx in self?.paintShoulder(ctx, left: left, trigger: true) } } : []
    shoulders = [.console, .compact].contains(layout.kind) || layout.parts?.shoulderRow == "none" ? [] : [true, false].map { left in part(-1) { [weak self] ctx in self?.paintShoulder(ctx, left: left, trigger: false) } }
    if let parts = layout.parts {
      // Buttons from the top row down, so a cap always covers the shadow of the one above it.
      let buttons = parts.controls.filter { $0.kind == .button }.sorted { ($0.center.y, $0.center.x) < ($1.center.y, $1.center.x) }
      for (rank, c) in buttons.enumerated() { let id = c.id; partLayers[id] = part(2 + CGFloat(rank + 1) * 0.0001) { [weak self] ctx in self?.paintPart(ctx, id) } }
      for c in parts.controls where c.kind != .button { let id = c.id; partLayers[id] = part(c.kind == .stick ? 3 : 2) { [weak self] ctx in self?.paintPart(ctx, id) } }
    }
    dpad = layout.leftStick == nil || layout.kind == .complete ? part(2) { [weak self] ctx in self?.paintDpad(ctx) } : nil
    faces = (0..<4).map { i in layout.facePositions[i] == nil ? nil : part(2) { [weak self] ctx in self?.paintFace(ctx, i) } }
    sticks = [layout.leftStick, layout.rightStick].enumerated().map { i, c in c == nil ? nil : part(3) { [weak self] ctx in self?.paintStick(ctx, i) } }
    select = part(2) { [weak self] ctx in self?.paintKey(ctx, select: true) }
    start = part(2) { [weak self] ctx in self?.paintKey(ctx, select: false) }
    if layout.hasMenuKey { menu = part(2) { [weak self] ctx in self?.paintMenu(ctx) } }
    languagePart?.removeFromSuperlayer()
    languagePart = layout.languageKey == nil ? nil : part(3) { [weak self] ctx in self?.paintLanguage(ctx) }
    proPart?.removeFromSuperlayer()
    proPart = layout.proKey == nil ? nil : part(3) { [weak self] ctx in self?.paintPro(ctx) }
    websitePart?.removeFromSuperlayer(); sharePart?.removeFromSuperlayer()
    websitePart = layout.websiteKey == nil ? nil : part(3) { [weak self] ctx in self?.paintLinkKey(ctx, website: true) }
    sharePart = layout.shareKey == nil ? nil : part(3) { [weak self] ctx in self?.paintLinkKey(ctx, website: false) }
  }
  private func makeLayout() -> PadLayout {
    if console { return PadLayout.console(screen:fit,portrait:ControllerMode.saved == .remote && bounds.height > bounds.width,game:gameConsole) }
    return ownLayout()
  }
  /// The gamepad's own layout, also while the menu's hardware is on the screen.
  private func ownLayout() -> PadLayout {
    if let parts, let l = PadLayout.parts(parts.choice, compactBody: parts.compactBody, start: parts.start, screen: fit) { return l }
    if let compact { return PadLayout.compact(compact, screen: fit) }
    return PadLayout.make(complete: completeControls, twoButtons: twoButtons && !completeControls, analog: analog && !completeControls, screen: fit)
  }
  /// The geometry the parts were last placed for (nil after a rebuild).
  private var laidOut: ScreenFit?
  /// The island moves to the other edge when the phone turns over; the size does not change.
  func orientationChanged() { setNeedsLayout() }
  override func layoutSubviews() {
    super.layoutSubviews()
    // Placing a part repaints it. UIKit asks for layout more often than the geometry changes,
    // so parts are placed again only when the size, safe area, island or layout changed.
    let portraitRemoteConsole = console && ControllerMode.saved == .remote && bounds.height > bounds.width
    // A gamepad keeps a real pad's proportions on a tablet; the settings console fills the screen.
    let now = ScreenFit.fitting(self,height:portraitRemoteConsole ? bounds.height : 450,minWidth:portraitRemoteConsole ? bounds.width : 940,minAspect:console ? 0 : ScreenFit.padMinAspect)
    if let done = laidOut, done == now { return }
    laidOut = now
    fit = now
    layout = makeLayout()
    shell = nil
    if builtParts != PartSet(layout) { buildParts() }
    let m = mapping
    func place(_ p: PartLayer?, _ rect: CGRect, pad: CGFloat = 14) {
      guard let p else { return }
      p.mapping = m
      p.frame = rect.insetBy(dx: -pad, dy: -pad).applying(m).integral
      p.setNeedsDisplay()
    }
    body.mapping = m
    body.frame = bounds
    body.setNeedsDisplay()
    fittings.mapping = m
    fittings.frame = bounds
    fittings.setNeedsDisplay()
    bodyEffectLayer.frame = bounds
    metalLight.mapping = m
    metalLight.frame = bounds
    metalLight.isHidden = theme.texture != .metal
    metalLight.setNeedsDisplay()
    var tForMask = m
    let mask = CAShapeLayer()
    mask.path = layout.bodyPath().copy(using: &tForMask)
    bodyEffectLayer.mask = mask
    pressLight.frame = bounds
    let pressMask = CAShapeLayer()
    pressMask.path = pressOutline()
    pressLight.mask = pressMask
    // The backings cover the flaps and the travel of a held one, nothing more.
    let reach = flaps().reduce(CGRect.null) { $0.union(layout.shoulderPath(left: $1.left, trigger: $1.trigger).boundingBoxOfPath) }
    if reach.isNull { backing.frame = .zero } else { place(backing, CGRect(x: reach.minX, y: reach.minY, width: reach.width, height: reach.height + 3), pad: 4) }
    for (i, s) in shoulders.enumerated() { place(s, layout.bumperPath(left: i == 0).boundingBoxOfPath, pad: 20) }
    for (i, t) in triggers.enumerated() { place(t, layout.shoulderPath(left: i == 0, trigger: true).boundingBoxOfPath, pad: 20) }
    place(dpad, layout.dpadPath().boundingBoxOfPath, pad: 16)
    for (i, f) in faces.enumerated() {
      guard let c = layout.facePositions[i] else { continue }
      let r = layout.faceButtonRadius
      place(f, CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), pad: 16)
    }
    for (i, s) in sticks.enumerated() {
      guard let c = i == 0 ? layout.leftStick : layout.rightStick else { continue }
      let r = layout.stickWell
      place(s, CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), pad: 26)
    }
    for c in layout.parts?.controls ?? [] {
      switch c.kind {
      case .button: place(partLayers[c.id], CGRect(x: c.center.x - c.cap, y: c.center.y - c.cap, width: c.cap * 2, height: c.cap * 2), pad: 18)
      case .dpad: place(partLayers[c.id], layout.dpadPath(center: c.center, arm: c.arm).boundingBoxOfPath, pad: 16)
      case .stick: place(partLayers[c.id], CGRect(x: c.center.x - c.radius!, y: c.center.y - c.radius!, width: c.radius! * 2, height: c.radius! * 2), pad: 26)
      }
    }
    place(select, keyBox(select: true), pad: 8)
    place(start, keyBox(select: false), pad: 8)
    let mr = layout.menuRadius
    place(menu, CGRect(x: layout.menu.x - mr, y: layout.menu.y - mr, width: mr * 2, height: mr * 2), pad: 10)
    if let c = layout.languageKey { place(languagePart, linkBox(c, layout.languageSize), pad: 12) }
    if let c = layout.websiteKey { place(websitePart, linkBox(c, layout.websiteSize), pad: 12) }
    if let c = layout.shareKey { place(sharePart, linkBox(c, layout.shareSize), pad: 12) }
    if let c = layout.proKey {
      let box = CGRect(x: c.x - layout.proSize.width / 2, y: c.y - layout.proSize.height / 2, width: layout.proSize.width, height: layout.proSize.height)
      place(proPart, box, pad: 12)
      // A warm glow that breathes behind the key, so it is the first thing you see.
      proGlow.removeFromSuperlayer()
      proGlow.frame = box.applying(m)
      proGlow.cornerRadius = proGlow.frame.height / 2
      proGlow.backgroundColor = UIColor.hex("#ffc93c").withAlphaComponent(0.35).cgColor
      proGlow.shadowColor = UIColor.hex("#ffb300").cgColor
      proGlow.shadowRadius = 14
      proGlow.shadowOpacity = 0.9
      proGlow.shadowOffset = .zero
      proGlow.zPosition = 2.5
      layer.addSublayer(proGlow)
      if animation && !UIAccessibility.isReduceMotionEnabled {
        let breathe = CABasicAnimation(keyPath: "shadowOpacity")
        breathe.fromValue = 0.35
        breathe.toValue = 1
        breathe.duration = 1.1
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        proGlow.keep(breathe, forKey: "breathe")
      }
    } else { proGlow.removeFromSuperlayer() }
    place(lightLayer, lightRect, pad: 10)
    place(signalLayer, CGRect(x: layout.lcd.maxX - 9, y: lightRect.midY - 11, width: 6, height: 22), pad: 5)
    fx.frame = bounds
    finishFX.frame = bounds
    showGlow()
    let glass = layout.lcd.insetBy(dx: 12, dy: 12)
    screen.frame = glass.applying(m).integral
    configureFX()
    configureAttract()
    configureLight()
    for part in (layer.sublayers ?? []).sorted(by: { $0.zPosition < $1.zPosition }) { layer.addSublayer(part) }
    buildAccessibility()
  }

  // MARK: Painting (design units)

  /// The connection light sits in the screen bezel, beside the glass.
  private var lightRect: CGRect { CGRect(x: layout.lcd.minX + 2.5, y: layout.lcd.minY + 22, width: 7, height: 7) }

  private func paintBody(_ ctx: CGContext) {
    let t = theme, path = layout.bodyPath(), box = CGRect(origin: .zero, size: layout.size)
    // A faint rim of light and a soft contact shadow, on the flaps behind the shell wherever a
    // press puts them. Nothing of them falls on the screen: that is where the glow is.
    var behind: CGPath?
    for f in flaps() {
      let flap = layout.shoulderPath(left: f.left, trigger: f.trigger)
      var down = CGAffineTransform(translationX: 0, y: 3)
      let both = flap.union(flap.copy(using: &down)!)
      behind = behind.map { $0.union(both) } ?? both
    }
    if let behind {
      // Only the shell near the flaps casts what lands on them. Blurring the whole shell for
      // light that is clipped to the flaps was most of a repaint; the part of the shell within
      // twice the widest blur (plus the drop's offset) of a flap casts exactly the same there.
      let reach: CGFloat = 22 * 2 + 7
      let caster = path.intersection(CGPath(rect: behind.boundingBoxOfPath.insetBy(dx: -reach, dy: -reach), transform: nil))
      Paint.drop(ctx, caster, offset: .zero, blur: 22, color: t.rimLight.withAlphaComponent(t.materialFX == .none ? 0.10 : 0.28), on: behind)
      Paint.drop(ctx, caster, offset: CGSize(width: 0, height: 7), blur: 14, color: UIColor.black.withAlphaComponent(0.7), on: behind)
    }
    // Moulded plastic lit from above (two-tone finishes: one colour per grip).
    if let split = t.split, split.count == 2 {
      for (i, color) in split.enumerated() {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: i == 0 ? -10 : box.midX, y: -10, width: box.midX + 10, height: box.height + 20))
        Paint.linear(ctx, path, [color.shade(0.12), color, color.shade(-0.22)], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: box.height), locations: [0, 0.55, 1])
        ctx.restoreGState()
      }
    } else {
      Paint.linear(ctx, path, [t.bodyTop, t.bodyTop.mix(t.bodyBottom, 0.55), t.bodyBottom], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: box.height), locations: [0, 0.55, 1])
    }
    paintTexture(ctx, path, box)
    // Matte keeps a soft light from above and drops the shine (LookColour).
    Paint.radial(ctx, path, [UIColor.white.withAlphaComponent((t.materialFX == .none ? 0.22 : 0.10) * (t.matte ? LookColour.matteHighlight : 1)), .clear], center: CGPoint(x: box.midX, y: box.height * 0.18), radius: box.width * 0.42)
    // The grips round away under the palms.
    for g in layout.grips {
      let r = max(g.base.y - g.peak.y, abs(g.peak.x - g.side.x) * 2) * 0.65
      Paint.radial(ctx, path, [UIColor.clear, UIColor.clear, UIColor.black.withAlphaComponent(0.16)], center: CGPoint(x: g.peak.x, y: g.side.y - r * 0.15), radius: r, locations: [0, 0.72, 1])
    }
    if t.materialFX == .crystal { paintCircuit(ctx, path) }
    grain(ctx, path)
    if t.matte { LookColour.paintGrain(ctx, path) }
    // Moulded edges: light catches the top, the bottom falls into shade.
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 5), blur: 6, color: t.matte ? t.rimLight.withAlphaComponent(t.rimLight.cgColor.alpha * LookColour.matteEdge) : t.rimLight, keep: true)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -6), blur: 10, color: UIColor.black.withAlphaComponent(0.32), keep: true)
  }
  private func paintFittings(_ ctx: CGContext) {
    let t = theme
    // The light rim inside the outline, where a dark shell would meet the glow (LookColour).
    let shell = layout.bodyPath(), span = shell.boundingBoxOfPath
    LookColour.paintRim(ctx, [shell], t, top: span.minY, bottom: span.maxY)
    if layout.parts != nil { paintPartRecesses(ctx) } else {
    // Recesses.
    if layout.leftStick == nil || layout.kind == .complete {
      let well = CGPath(ellipseIn: CGRect(x: layout.dpad.x - layout.dpadRecess, y: layout.dpad.y - layout.dpadRecess, width: layout.dpadRecess * 2, height: layout.dpadRecess * 2), transform: nil)
      recess(ctx, well, t.dpadRecess, depth: 1)
    }
    let dish = CGPath(ellipseIn: CGRect(x: layout.face.x - layout.faceDish, y: layout.face.y - layout.faceDish, width: layout.faceDish * 2, height: layout.faceDish * 2), transform: nil)
    recess(ctx, dish, t.dish, depth: 1)
    let f = layout.facePositions, r = layout.faceButtonRadius
    let pairs: [(CGPoint, CGPoint)] = layout.kind == .compact ? [] : layout.twoButtons ? [(f[2]!, f[1]!)] : [(f[3]!, f[0]!), (f[2]!, f[1]!)]
    if layout.kind == .compact {
      for c in f.compactMap({ $0 }) { recess(ctx, CGPath(ellipseIn:CGRect(x:c.x-r-12,y:c.y-r-12,width:(r+12)*2,height:(r+12)*2),transform:nil),t.dish.shade(-0.12),depth:0.8) }
    }
    for (a, b) in pairs {
      let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), length = hypot(b.x - a.x, b.y - a.y) + r * 2.5
      let angle = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
      recess(ctx, layout.pill(mid, length: length, thickness: r * 2.5, angle: angle), t.dish.shade(-0.12), depth: 0.8)
    }
    for c in [layout.leftStick, layout.rightStick].compactMap({ $0 }) {
      let w = layout.stickWell
      recess(ctx, CGPath(ellipseIn: CGRect(x: c.x - w, y: c.y - w, width: w * 2, height: w * 2), transform: nil), t.dpadRecess.shade(-0.1), depth: 1.2)
    }
    }
    // SELECT, MENU and START sit in shallow wells moulded into the shell, 3 units larger all
    // round, as a real pad's keys do (Kaan, 18 Dec 2026: they did not "look natural - like they
    // would look on a controller").
    let keyWell = t.dpadRecess.shade(-0.06)
    if layout.hasSelect { recess(ctx, layout.pill(layout.select, length: layout.pillLength + 6, thickness: layout.pillThickness + 6, angle: layout.pillAngle), keyWell, depth: 0.6) }
    if layout.hasStart { recess(ctx, layout.pill(layout.start, length: layout.pillLength + 6, thickness: layout.pillThickness + 6, angle: layout.pillAngle), keyWell, depth: 0.6) }
    if layout.hasMenuKey {
      let menuWell = layout.menuRadius + 3
      recess(ctx, CGPath(ellipseIn: CGRect(x: layout.menu.x - menuWell, y: layout.menu.y - menuWell, width: menuWell * 2, height: menuWell * 2), transform: nil), keyWell, depth: 0.6)
    }
    // The screen bezel and its glass.
    let bezel = CGPath(roundedRect: layout.lcd, cornerWidth: 18, cornerHeight: 18, transform: nil)
    Paint.linear(ctx, bezel, [t.bezel.shade(0.25), t.bezel, t.bezel.shade(-0.25)], from: CGPoint(x: 0, y: layout.lcd.minY), to: CGPoint(x: 0, y: layout.lcd.maxY), locations: [0, 0.4, 1])
    Paint.inner(ctx, bezel, offset: CGSize(width: 0, height: 3), blur: 4, color: UIColor.black.withAlphaComponent(0.6), keep: true)
    let glass = CGPath(roundedRect: layout.lcd.insetBy(dx: 12, dy: 12), cornerWidth: 6, cornerHeight: 6, transform: nil)
    ctx.addPath(glass)
    ctx.setFillColor(t.lcdBack.cgColor)
    ctx.fillPath()
    Paint.inner(ctx, glass, offset: CGSize(width: 0, height: 2), blur: 4, color: UIColor.black.withAlphaComponent(0.55), keep: true)
    // Printing on the plastic.
    let brand = Paint.glyphs("Controller", font: Paint.rounded(layout.brandSize, .heavy), center: .zero)
    let plus = Paint.glyphs("+", font: Paint.rounded(layout.brandSize * 1.05, .black), center: .zero)
    let bw = brand.boundingBoxOfPath.width, pw = plus.boundingBoxOfPath.width, gap = layout.brandSize * 0.08
    let left = layout.brand.x - (bw + gap + pw) / 2
    var tb = CGAffineTransform(translationX: left + bw / 2, y: layout.brand.y), tp = CGAffineTransform(translationX: left + bw + gap + pw / 2, y: layout.brand.y - layout.brandSize * 0.05)
    deboss(ctx, brand.copy(using: &tb)!, t.print)
    deboss(ctx, plus.copy(using: &tp)!, LookColour.plusColour(t))
    if layout.hasMenuKey {
      let menuWord = Paint.glyphs(tr("MENU"), font: Paint.rounded(layout.keyNameSize, .bold), center: CGPoint(x: layout.menu.x, y: layout.menu.y + layout.menuRadius + (layout.kind == .complete ? 11 : 13)), tracking: 0.5, fit: layout.menuRadius * 2 + 24)
      printName(ctx, menuWord, t.print)
    }
    // The contact address, printed in full under the console's screen, never translated or cased.
    if let c = layout.contact {
      printName(ctx, Paint.glyphs(ProblemReport.recipient, font: Paint.rounded(PadLayout.contactSize, .bold), center: c, tracking: 0.3, fit: layout.lcd.width - 16), t.print)
    }
    if layout.kind != .console {
      // What a caption in a fixed place keeps clear of (face captions sit in the dish), worked out once a drawing.
      var clearOf: [Bool: [PrintedShape]] = [:]
      for (id, rect) in layout.captionBoxes {
        guard let caption = captions[id], !caption.isEmpty else { continue }
        // The key already says it: the same word under it is noise.
        if let own = printedName(id), own.trimmingCharacters(in:.whitespacesAndNewlines).caseInsensitiveCompare(caption.trimmingCharacters(in:.whitespacesAndNewlines)) == .orderedSame { continue }
        let word = caption.uppercased(), base = rect.height*0.8
        // A stick's caption takes the clear stretch beside its stick, on up to three lines.
        if id.hasPrefix("stick.") {
          for line in layout.stickCaption(id, word, width: { SurfacePaint.textWidth($0, $1, true) }) {
            SurfacePaint.label(ctx, line.text, line.center.x, line.center.y, line.size, t.print, pixel: true, maxWidth: line.room, deboss: true)
          }
          continue
        }
        let size = max(rect.height*0.45,min(base,base*rect.width/max(1,SurfacePaint.textWidth(word,base,true))))
        // Moved sideways only where its ink would meet something printed beside it.
        let dish = !id.hasPrefix("face."), shapes = clearOf[dish] ?? layout.printedShapes(besides: id, dish: dish, captions: false)
        clearOf[dish] = shapes
        let x = PadLayout.captionCenterX(rect, ink: SurfacePaint.labelInk(word, rect.midX, rect.midY, size, pixel: true, maxWidth: rect.width), shapes: shapes)
        SurfacePaint.label(ctx,word,x,rect.midY,size,t.print,pixel:true,maxWidth:rect.width,deboss:true)
      }
    }
    if layout.kind == .complete, layout.parts == nil {
      for (word, c) in [("L3", layout.leftStick!), ("R3", layout.rightStick!)] {
        let g = Paint.glyphs(word, font: Paint.rounded(11, .heavy), center: CGPoint(x: c.x + layout.stickWell * 0.82, y: c.y + layout.stickWell * 0.86))
        deboss(ctx, g, t.print.withAlphaComponent(0.8))
      }
    }
    // A part's stick that clicks says which click it is, as the Two sticks layout's do.
    for c in layout.parts?.controls ?? [] where c.kind == .stick && c.control.press != nil {
      let g = Paint.glyphs(c.control.press == "stick.right.press" ? "R3" : "L3", font: Paint.rounded(11, .heavy), center: CGPoint(x: c.center.x + c.radius! * 0.82, y: c.center.y + c.radius! * 0.86))
      deboss(ctx, g, t.print.withAlphaComponent(0.8))
    }
  }
  /// A well in the shell. See-through finishes show the moulded plastic through their wells.
  private func recess(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, depth: CGFloat) {
    Kit.recess(ctx, path, color, depth: depth, lift: 0.22) { [unowned self] ctx in drawShell(ctx) }
  }

  // MARK: Parts

  /// Each part's recess, dish, plate, grooves and wells, by the rules of the built-in ones. The
  /// six's rows sit in arched grooves; the nine's caps each sit in a well of a rounded plate.
  private func paintPartRecesses(_ ctx: CGContext) {
    guard let parts = layout.parts else { return }
    let t = theme
    func disc(_ c: CGPoint, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil) }
    for e in parts.pods {
      switch (e.type, e.shape) {
      case (.dpad, _): recess(ctx, disc(e.center, e.recess), t.dpadRecess, depth: 1)
      case (.stick, _): recess(ctx, disc(e.center, e.well), t.dpadRecess.shade(-0.1), depth: 1.2)
      case (.buttons, .six?):
        recess(ctx, disc(e.center, e.dish), t.dish, depth: 1)
        for row in e.rows {
          let band = CGMutablePath(), end = { (a: CGFloat) in CGPoint(x: row.pivot.x + cos(a) * row.radius, y: row.pivot.y + sin(a) * row.radius) }
          band.addArc(center: row.pivot, radius: row.radius + row.half, startAngle: row.from, endAngle: row.to, clockwise: false)
          band.addArc(center: end(row.to), radius: row.half, startAngle: row.to, endAngle: row.to + .pi, clockwise: false)
          band.addArc(center: row.pivot, radius: row.radius - row.half, startAngle: row.to, endAngle: row.from, clockwise: true)
          band.addArc(center: end(row.from), radius: row.half, startAngle: row.from + .pi, endAngle: row.from + .pi * 2, clockwise: false)
          band.closeSubpath()
          recess(ctx, band, t.dish.shade(-0.12), depth: 0.8)
        }
      case (.buttons, .nine?):
        let half = e.plate!.half
        recess(ctx, CGPath(roundedRect: CGRect(x: e.center.x - half, y: e.center.y - half, width: half * 2, height: half * 2), cornerWidth: e.plate!.corner, cornerHeight: e.plate!.corner, transform: nil), t.dish, depth: 1)
        for cap in e.caps { recess(ctx, disc(cap.center, e.well), t.dish.shade(-0.12), depth: 0.8) }
      case (.buttons, _):
        recess(ctx, disc(e.center, e.dish), t.dish, depth: 1)
        // The pair's one groove, the diamond's two: left with top, bottom with right.
        let slot = { (n: Int) in e.caps.first { $0.slot == n }!.center }
        let pairs = e.shape == .two ? [(slot(1), slot(2))] : [(slot(3), slot(4)), (slot(1), slot(2))], r = e.cap
        for (a, b) in pairs {
          let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), length = hypot(b.x - a.x, b.y - a.y) + r * 2.5
          recess(ctx, layout.pill(mid, length: length, thickness: r * 2.5, angle: atan2(b.y - a.y, b.x - a.x) * 180 / .pi), t.dish.shade(-0.12), depth: 0.8)
        }
      }
    }
  }
  /// One part control: a D-pad, a stick or a button, by the pad's own painters.
  private func paintPart(_ ctx: CGContext, _ id: String) {
    guard let parts = layout.parts, let c = parts.controls.first(where: { $0.id == id }) else { return }
    switch c.kind {
    case .dpad: paintCross(ctx, center: c.center, arm: c.arm, dirs: partDirections(c))
    case .stick:
      let e = parts.pods[c.element]
      paintStickCap(ctx, center: c.center, well: e.well, cap: e.cap, value: partStickValue(c), held: partStickClicked(c))
    case .button:
      paintCap(ctx, center: c.center, radius: c.cap, colour: c.control.color ?? 0, legend: partLegend(c), down: partHeld(c), compactLabel: false)
    }
  }
  /// What a part button's cap shows: its own name (A B C X Y Z, 1 to 9, or a game's), else the
  /// letter or shape of the face button it sends, as Button letters and the game say, else the
  /// short name of what it sends (L, R, L2, R2, L3, R3), else nothing.
  func partLegend(_ c: PlacedPartControl) -> FaceLegend {
    if let name = c.control.name { return .text(name) }
    if let i = FaceLabels.positions.firstIndex(of: c.control.sends ?? "") { return legend(i) }
    return .text(c.control.capName([:]))
  }
  private func partHeld(_ c: PlacedPartControl) -> Bool {
    if let i = StandardControls.index(c.control.sends) { return pressed.buttons[i] > 0.5 }
    return heldExtras.contains(c.id)
  }
  /// A stick shows its click held, also when another button holds the same click.
  private func partStickClicked(_ c: PlacedPartControl) -> Bool { pressed.buttons[c.control.sends == "stick.right" ? 11 : 10] > 0.5 }
  private func partStickValue(_ c: PlacedPartControl) -> CGPoint {
    c.control.sends == "stick.right" ? CGPoint(x: pressed.axes[2], y: pressed.axes[3]) : CGPoint(x: pressed.axes[0], y: pressed.axes[1])
  }
  /// The first D-pad shows the D-pad buttons; one that steers the right stick shows that stick.
  private func partDirections(_ c: PlacedPartControl) -> Set<Int> {
    if c.control.sends == "dpad" { return Set((12...15).filter { pressed.buttons[$0] > 0.5 }) }
    let x = pressed.axes[2], y = pressed.axes[3]
    return Set([(12, y < -0.35), (13, y > 0.35), (14, x < -0.35), (15, x > 0.35)].filter(\.1).map(\.0))
  }
  /// What a part control was drawn as: a change repaints only that control.
  private func partLook(_ c: PlacedPartControl) -> String {
    switch c.kind {
    case .button: return partHeld(c) ? "held" : "up"
    case .dpad: return partDirections(c).sorted().map(String.init).joined(separator: ",")
    case .stick: let v = partStickValue(c); return "\(v.x),\(v.y),\(partStickClicked(c))"
    }
  }
  private func refreshParts() {
    for c in layout.parts?.controls ?? [] {
      let look = partLook(c)
      if partDrawn[c.id] != look { partDrawn[c.id] = look; partLayers[c.id]?.setNeedsDisplay() }
    }
  }
  private func directions(_ point: CGPoint, center: CGPoint, arm: CGFloat, owner: ObjectIdentifier) -> Set<Int> {
    let p = design(point), x = p.x-center.x, y = p.y-center.y
    let sector = touches[owner]?.sector
    let threshold: CGFloat = sector != nil ? 0.14 : (layout.kind == .compact ? 0.2 : 0.16)
    guard hypot(x,y) > arm * threshold else { touches[owner]?.sector = nil; return [] }
    let angle = atan2(y,x) * 180 / .pi
    if console { return Self.dpadDirections(angle: angle, console: true) }
    if let sector, abs(wrapDegrees(Double(angle) - Double(sector)*45)) <= 26 {
      return Self.dpadDirections(angle: CGFloat(sector)*45, console: false)
    }
    touches[owner]?.sector = Int((angle / 45).rounded())
    return Self.dpadDirections(angle: angle, console: false)
  }
  private func partStick(_ c: PlacedPartControl, _ point: CGPoint) -> CGPoint {
    TouchStick.vector(design(point), center: c.center, radius: c.radius ?? 0)
  }
  /// Sparks where a part button was pressed, in its own colour.
  private func partBurst(_ c: PlacedPartControl) {
    let at = c.control.color ?? 0, color = at > 3 ? theme.dpad : theme.buttons[at]
    burst(at: c.center.applying(mapping), color: color, radius: c.cap * scale)
    if pixelFX != .off { PixelBurst.emit(in: pressLight, at: c.center.applying(mapping), color: color, style: pixelFX, unit: scale) }
  }
  #if DEBUG
  private var simulated: [NSObject] = []
  var pressedForTesting: Controls { pressed }
  /// Fingers at these design points (tests): each finds its control as a touch does, and the
  /// fingers before them lift.
  func simulateTouches(_ points: [CGPoint]) {
    for o in simulated { touches.removeValue(forKey: ObjectIdentifier(o)) }
    simulated = points.map { _ in NSObject() }
    for (o, p) in zip(simulated, points) {
      let at = p.applying(mapping)
      guard let t = target(at) else { continue }
      touches[ObjectIdentifier(o)] = Touch(target: t, point: at, began: CACurrentMediaTime())
    }
    update(at: ProcessInfo.processInfo.systemUptime * 1000)
  }
  /// Shows part controls held without sending input (pictures and pixel checks): a button, a
  /// D-pad's up arm, a stick pushed most of the way right.
  func showPartsHeld(_ ids: [String]) {
    var c = Controls(), extras = [String]()
    for id in ids {
      guard let pc = layout.partControl(id) else { continue }
      switch pc.kind {
      case .button: if let i = StandardControls.index(pc.control.sends) { c.buttons[i] = 1 } else { extras.append(id) }
      case .dpad: if pc.control.sends == "dpad" { c.buttons[12] = 1 } else { c.axes[3] = -1 }
      case .stick: c.axes[pc.control.sends == "stick.right" ? 2 : 0] = 0.9
      }
    }
    pressed = c
    heldExtras = layout.parts?.controls.map(\.id).filter { extras.contains($0) } ?? []
    for i in 0..<12 { redraw(button: i) }
    refreshParts()
  }
  #endif
  /// The shell as pixels, for a finish whose wells let the plastic show through: painted once for
  /// a look at the scale it is shown at, then shown by the body layer and seen through every well
  /// (a key in a clear well repaints over it on every press). Every other finish paints its shell
  /// straight into the body layer, with nothing kept.
  /// Internal so a supersampled test reference can repaint it at a shifted position.
  var shell: (perUnit: CGFloat, image: CGImage)?
  private func drawShell(_ ctx: CGContext) {
    guard theme.dish.cgColor.alpha < 1 || theme.dpadRecess.cgColor.alpha < 1 else { shell = nil; return paintBody(ctx) }
    let perUnit = abs(ctx.ctm.a), base = Paint.base, size = layout.size
    if shell?.perUnit != perUnit {
      let format = UIGraphicsImageRendererFormat()
      format.scale = base
      format.opaque = false
      format.preferredRange = .standard
      let k = perUnit / base
      let image = UIGraphicsImageRenderer(size: CGSize(width: size.width * k, height: size.height * k), format: format).image { r in
        r.cgContext.scaleBy(x: k, y: k)
        paintBody(r.cgContext)
      }.cgImage
      shell = image.map { (perUnit, $0) }
    }
    guard let image = shell?.image else { return paintBody(ctx) }
    ctx.saveGState()
    ctx.interpolationQuality = .none
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(origin: .zero, size: size))
    ctx.restoreGState()
  }
  /// A key's name, pad-printed: flat ink on the plastic, no highlight and no shadow.
  private func printName(_ ctx: CGContext, _ path: CGPath, _ color: UIColor) {
    ctx.addPath(path)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
  }
  private func deboss(_ ctx: CGContext, _ path: CGPath, _ color: UIColor) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: 1.2)
    ctx.addPath(path)
    ctx.setFillColor(UIColor.white.withAlphaComponent(theme.controlFX == .none ? 0.55 : 0.12).cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 1), blur: 1, color: UIColor.black.withAlphaComponent(0.45), keep: true)
  }
  private func grain(_ ctx: CGContext, _ path: CGPath) { Kit.grain(ctx, path, count: 2600) }
  private func paintCircuit(_ ctx: CGContext, _ path: CGPath) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.setStrokeColor(UIColor.hex("#bfe8ff").withAlphaComponent(0.16).cgColor)
    ctx.setLineWidth(2)
    var seed: UInt32 = 3
    func next(_ n: UInt32) -> CGFloat { seed = seed &* 1_103_515_245 &+ 12345; return CGFloat(seed % n) }
    let w = UInt32(max(1, layout.size.width)), h = UInt32(max(1, layout.size.height))
    for _ in 0..<52 {
      var p = CGPoint(x: next(w), y: next(h))
      ctx.move(to: p)
      for _ in 0..<3 {
        p = next(2) == 0 ? CGPoint(x: p.x + next(120) - 60, y: p.y) : CGPoint(x: p.x, y: p.y + next(90) - 45)
        ctx.addLine(to: p)
      }
      ctx.strokePath()
      ctx.setFillColor(UIColor.hex("#bfe8ff").withAlphaComponent(0.22).cgColor)
      ctx.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
    }
    ctx.restoreGState()
  }
  private func paintShoulder(_ ctx: CGContext, left: Bool, trigger: Bool) {
    if trigger && layout.triggerStyle == .inner { return paintInnerTrigger(ctx, left: left) }
    guard layout.grips.count == 2 else { return }
    let index = (left ? 4 : 5) + (trigger ? 2 : 0), down = pressed.buttons[index] > 0.5
    let path = layout.shoulderPath(left: left, trigger: trigger), f = layout.shoulderFlap(left: left, trigger: trigger)
    let base = trigger ? theme.bumper.shade(-0.16) : theme.bumper, top = f.top, bottom = layout.grips[left ? 0 : 1].peak.y + 16
    let depth = layout.flapDepth(f) - (down ? 6 : 0)
    // A large flap behind the shell, a thick slab: a lit top face along its outer edge over a
    // darker front face, the depth showing above the shell. Pressed, it sinks.
    // A bumper shades the trigger behind it, wherever that trigger is; no flap shades the screen.
    if !trigger && layout.triggers && layout.triggerStyle == .stacked {
      Paint.drop(ctx, path, offset: CGSize(width: 0, height: down ? 2 : 6), blur: down ? 3 : 10, color: UIColor.black.withAlphaComponent(0.5), on: placedFlap(left: left, trigger: true))
    }
    ctx.saveGState()
    if down {
      // A held flap sinks into the body: nothing of it reaches past the silhouette at rest, so
      // the screen around the pad does not change while a shoulder is held.
      ctx.addPath(flaps().reduce(layout.bodyPath()) { $0.union(layout.shoulderPath(left: $1.left, trigger: $1.trigger)) })
      ctx.clip()
    }
    ctx.translateBy(x: 0, y: down ? 3 : 0)
    Paint.linear(ctx, path, [base.shade(down ? -0.24 : -0.14), base.shade(down ? -0.5 : -0.44)], from: CGPoint(x: 0, y: top + depth), to: CGPoint(x: 0, y: bottom))
    var shift = CGAffineTransform(translationX: 0, y: depth)
    if let under = path.copy(using: &shift) {
      // The top face: the part of the flap within `depth` of its outer edge.
      ctx.saveGState()
      ctx.addPath(path)
      ctx.clip()
      let mask = CGMutablePath()
      mask.addRect(CGRect(x: -4000, y: -4000, width: 12000, height: 12000))
      mask.addPath(under)
      ctx.addPath(mask)
      ctx.clip(using: .evenOdd)
      Paint.linear(ctx, path, [base.shade(down ? 0.04 : 0.26), base.shade(down ? -0.06 : 0.08)], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: top + depth + 10))
      ctx.restoreGState()
      // The crease between the faces.
      ctx.saveGState()
      ctx.addPath(path)
      ctx.clip()
      ctx.addPath(under)
      ctx.setStrokeColor(base.shade(-0.5).withAlphaComponent(0.6).cgColor)
      ctx.setLineWidth(1.4)
      ctx.strokePath()
      ctx.restoreGState()
    }
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(down ? 0.12 : 0.65), keep: true)
    if theme.controlFX != .none && animation, down, let glow = theme.controlAccent.first {
      Paint.inner(ctx, path, offset: .zero, blur: 10, color: glow.withAlphaComponent(0.8), keep: true)
    }
    if down {
      // The flap runs on behind the shell (and a top trigger behind its bumper): light only
      // what shows, or a see-through shell would carry a bright line across its middle.
      ctx.saveGState()
      var back = CGAffineTransform(translationX: 0, y: -3)
      Paint.clipOutside(ctx, layout.bodyPath().copy(using: &back))
      if trigger { Paint.clipOutside(ctx, layout.bumperPath(left: left).copy(using: &back)) }
      Kit.heldLight(ctx, path, base)
      ctx.restoreGState()
    }
    let span = layout.bodyPath().boundingBoxOfPath
    LookColour.paintRim(ctx, [path], theme, top: span.minY, bottom: span.maxY)
    let text = (left ? "L" : "R") + (trigger ? "2" : "")
    let g = Paint.glyphs(text, font: Paint.rounded(layout.shoulderLabelSize(left: left, trigger: trigger), .black), center: layout.shoulderLabel(left: left, trigger: trigger))
    deboss(ctx, g, theme.print.shade(-0.1))
    ctx.restoreGState()
  }
  /// L2 / R2 inside the body: firm rubber pads with their name, pressed into the plastic.
  /// A D-pad direction as VoiceOver says it, whole phrases so each language can order its words.
  static func dpadName(_ direction: String, side: String?) -> String {
    switch (side, direction) {
    case (nil, "up"): return tr("D-pad up")
    case (nil, "down"): return tr("D-pad down")
    case (nil, "left"): return tr("D-pad left")
    case (nil, "right"): return tr("D-pad right")
    case ("left", "up"): return tr("Left D-pad up")
    case ("left", "down"): return tr("Left D-pad down")
    case ("left", "left"): return tr("Left D-pad left")
    case ("left", "right"): return tr("Left D-pad right")
    case ("right", "up"): return tr("Right D-pad up")
    case ("right", "down"): return tr("Right D-pad down")
    case ("right", "left"): return tr("Right D-pad left")
    case ("right", "right"): return tr("Right D-pad right")
    default: return (side == nil ? "D-pad " : side == "left" ? "Left D-pad " : "Right D-pad ") + direction
    }
  }
  private func paintInnerTrigger(_ ctx: CGContext, left: Bool) {
    let path = layout.innerTriggerPath(left: left), b = path.boundingBoxOfPath, down = pressed.buttons[left ? 6 : 7] > 0.5
    let well = layout.pill(CGPoint(x: b.midX, y: b.midY), length: 102, thickness: 48, angle: layout.innerTriggerAngle(left: left))
    recess(ctx, well, theme.dpadRecess.shade(-0.05), depth: 0.8)
    ctx.saveGState()
    ctx.translateBy(x: 0, y: down ? 3 : 0)
    let base = down ? theme.bumper.shade(-0.28) : theme.bumper.shade(-0.12)
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: down ? 1 : 4), blur: down ? 2 : 6, color: UIColor.black.withAlphaComponent(0.5))
    Paint.linear(ctx, path, [base.shade(0.22), base, base.shade(-0.18)], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(down ? 0.12 : 0.45), keep: true)
    if theme.controlFX != .none && animation, down, let glow = theme.controlAccent.first {
      Paint.inner(ctx, path, offset: .zero, blur: 10, color: glow.withAlphaComponent(0.85), keep: true)
    }
    if down { Kit.heldLight(ctx, path, theme.bumper.shade(-0.12)) }
    let g = Paint.glyphs(left ? "L2" : "R2", font: Paint.rounded(17, .black), center: CGPoint(x: b.midX, y: b.midY))
    deboss(ctx, g, theme.print.shade(-0.1))
    ctx.restoreGState()
  }
  private func paintDpad(_ ctx: CGContext) { paintCross(ctx, center: layout.dpad, arm: layout.dpadArm, dirs: dpadDirections) }
  /// A D-pad, the built-in one or a part's: the same painter for both.
  private func paintCross(_ ctx: CGContext, center c: CGPoint, arm a: CGFloat, dirs: Set<Int>) {
    let path = layout.dpadPath(center: c, arm: a)
    // A pressed arm tilts into the recess: its shadow deepens on that side. The cross itself
    // stays put (sliding it uncovered the recess's bright rim on the far side).
    let shift = CGPoint(x: (dirs.contains(15) ? 3.5 : 0) - (dirs.contains(14) ? 3.5 : 0), y: (dirs.contains(13) ? 3.5 : 0) - (dirs.contains(12) ? 3.5 : 0))
    Paint.drop(ctx, path, offset: CGSize(width: shift.x * 0.6, height: 6 + shift.y * 0.6), blur: dirs.isEmpty ? 8 : 6, color: UIColor.black.withAlphaComponent(dirs.isEmpty ? 0.55 : 0.6))
    let d = theme.dpad
    Paint.linear(ctx, path, [d.shade(0.9), d.shade(0.2), d], from: CGPoint(x: c.x, y: c.y - a), to: CGPoint(x: c.x, y: c.y + a), locations: [0, 0.35, 1])
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2.5), blur: 2.5, color: UIColor.white.withAlphaComponent(0.28), keep: true)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -3), blur: 5, color: UIColor.black.withAlphaComponent(0.55), keep: true)
    // Pressed arms sink into shadow.
    for (i, angle) in [(12, -CGFloat.pi / 2), (13, CGFloat.pi / 2), (14, CGFloat.pi), (15, 0)] where dirs.contains(i) {
      let tip = CGPoint(x: c.x + cos(angle) * a, y: c.y + sin(angle) * a)
      Paint.radial(ctx, path, [UIColor.black.withAlphaComponent(0.6), .clear], center: tip, radius: a * 0.95)
      if theme.controlFX != .none && animation, let glow = theme.controlAccent.first {
        Paint.radial(ctx, path, [glow.withAlphaComponent(0.5), .clear], center: tip, radius: a * 0.8)
      }
    }
    if theme.controlFX == .neon {
      ctx.addPath(path)
      ctx.setStrokeColor(theme.controlAccent[0].withAlphaComponent(0.85).cgColor)
      ctx.setLineWidth(2.5)
      ctx.setShadow(offset: .zero, blur: 8, color: theme.controlAccent[0].cgColor)
      ctx.strokePath()
      ctx.setShadow(offset: .zero, blur: 0, color: nil)
    }
    LookPattern.keyGlint(ctx, path, center: c, radius: a, colour: theme.keyMetal, light: light)
    Kit.lookRim(ctx,path,theme.dpadRim)
    // A held direction lights its own arm: nothing at the hub, full from the arm's root to its tip.
    for (i, x, y) in [(12, CGFloat(0), CGFloat(-1)), (13, 0, 1), (14, -1, 0), (15, 1, 0)] where dirs.contains(i) {
      let h = a * 0.355 + 1, near = min(x, 0) * (a + 1) - abs(y) * h, top = min(y, 0) * (a + 1) - abs(x) * h
      ctx.saveGState()
      ctx.clip(to: CGRect(x: c.x + near, y: c.y + top, width: abs(x) * (a + 1) + abs(y) * h * 2, height: abs(y) * (a + 1) + abs(x) * h * 2))
      Kit.heldLight(ctx, path, d, fade: (CGPoint(x: c.x + x * a * 0.18, y: c.y + y * a * 0.18), CGPoint(x: c.x + x * a * 0.5, y: c.y + y * a * 0.5)))
      ctx.restoreGState()
    }
    // The dimple and the arrows.
    let dimple = CGPath(ellipseIn: CGRect(x: c.x - a * 0.26, y: c.y - a * 0.26, width: a * 0.52, height: a * 0.52), transform: nil)
    Paint.radial(ctx, dimple, [d.shade(-0.4), d.shade(0.35)], center: CGPoint(x: c.x, y: c.y - a * 0.06), radius: a * 0.3)
    Paint.inner(ctx, dimple, offset: CGSize(width: 0, height: 2), blur: 3, color: UIColor.black.withAlphaComponent(0.6), keep: true)
    for angle in [-CGFloat.pi / 2, .pi / 2, .pi, 0] {
      let tip = CGPoint(x: c.x + cos(angle) * a * 0.8, y: c.y + sin(angle) * a * 0.8), s = a * 0.11
      let arrow = CGMutablePath()
      arrow.move(to: tip)
      arrow.addLine(to: CGPoint(x: tip.x - cos(angle) * s * 1.6 + cos(angle + .pi / 2) * s, y: tip.y - sin(angle) * s * 1.6 + sin(angle + .pi / 2) * s))
      arrow.addLine(to: CGPoint(x: tip.x - cos(angle) * s * 1.6 - cos(angle + .pi / 2) * s, y: tip.y - sin(angle) * s * 1.6 - sin(angle + .pi / 2) * s))
      arrow.closeSubpath()
      ctx.addPath(arrow)
      ctx.setFillColor(UIColor.black.withAlphaComponent(0.55).cgColor)
      ctx.fillPath()
      Paint.inner(ctx, arrow, offset: CGSize(width: 0, height: 1), blur: 1, color: UIColor.white.withAlphaComponent(0.25), keep: true)
    }
  }
  /// Button index for a face position (north, east, south, west).
  private func faceIndex(_ position: Int) -> Int { [3, 1, 0, 2][position] }
  /// The face and D-pad buttons this gamepad has: what practice may ask for.
  var playableButtons: Set<Int> {
    let own = ownLayout()
    guard let built = own.parts else {
      return Set((0..<4).filter { own.facePositions[$0] != nil }.map(faceIndex)).union(own.hasDpad ? Set(12...15) : [])
    }
    return built.controls.reduce(into: Set<Int>()) { all, c in
      if c.kind == .dpad { if c.control.sends == "dpad" { all.formUnion(12...15) } }
      else if c.kind == .button, let i = StandardControls.index(c.control.sends) { all.insert(i) }
    }
  }
  /// A compact pad's button carries the game's own name, as written. Any other face button
  /// carries its letter or shape.
  private func faceLegend(_ position: Int) -> FaceLegend {
    if let own = layout.compact?.labels[CompactPad.faceIDs[position]], !own.isEmpty { return .text(own) }
    return legend(faceIndex(position))
  }
  /// The letter or word on the key that `id` captions, if it shows one.
  private func printedName(_ id: String) -> String? {
    let legend: FaceLegend?
    if let parts = layout.parts { legend = parts.controls.first { $0.kind == .button && $0.target == id }.map(partLegend) } else {
      legend = CompactPad.faceIDs.firstIndex(of: id).map(faceLegend)
    }
    if case .text(let name) = legend { return name }
    return nil
  }
  /// The letter, word or shape as a filled outline, so every finish inks all three the same way.
  /// A shape is sized and weighted like the letter it replaces.
  private func faceMark(_ legend: FaceLegend, font: UIFont, center: CGPoint, radius: CGFloat) -> CGPath {
    switch legend {
    case .text(let text): return Paint.keyName(text, font: font, center: center, radius: radius)
    case .shape(let shape): return FaceShapePath.outline(shape, center: center, letterFont: font)
    }
  }
  private func paintFace(_ ctx: CGContext, _ position: Int) {
    guard let c = layout.facePositions[position] else { return }
    paintCap(ctx, center: c, radius: layout.faceButtonRadius, colour: position, legend: faceLegend(position), down: pressed.buttons[faceIndex(position)] > 0.5, compactLabel: layout.kind == .compact, icon: menuIcon(position))
  }
  /// A face button's cap, built-in or a part's: `colour` is the finish's button colour (top, right,
  /// bottom, left). Names are sized as in the browser: 1.02 r tall, a game's word 0.5 r, and never
  /// wider than 1.65 r.
  private func paintCap(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat, colour position: Int, legend: FaceLegend, down: Bool, compactLabel: Bool, icon: MenuKeyIcon? = nil) {
    // 4: dark rubber, for a button that has no colour on a gamepad.
    let rubber = position > 3, own = rubber ? theme.dpad.shade(0.12) : theme.buttons[position], print: UIColor = rubber ? .hex(SurfacePaint.light(own) ? "#26232c" : "#f3efe6") : theme.labels[position]
    let color = icon?.cap ?? own, ink = icon == nil ? print : .white, circle = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
    Paint.drop(ctx, circle, offset: CGSize(width: 0, height: down ? 1 : 6), blur: down ? 2 : 8, color: UIColor.black.withAlphaComponent(0.55))
    ctx.translateBy(x: 0, y: down ? 4 : 0)
    let neon = theme.controlFX == .neon && !theme.mixed
    if theme.mixed { ctx.addPath(circle);ctx.setFillColor(color.cgColor);ctx.fillPath() } else if neon {
      Paint.radial(ctx, circle, [color.withAlphaComponent(down ? 0.65 : 0.22), UIColor.hex("#0b0b10")], center: c, radius: r)
      ctx.addPath(circle)
      ctx.setStrokeColor(color.cgColor)
      ctx.setLineWidth(4)
      ctx.setShadow(offset: .zero, blur: down ? 18 : 9, color: color.cgColor)
      ctx.strokePath()
      ctx.setShadow(offset: .zero, blur: 0, color: nil)
    } else {
      let base = down ? color.shade(-0.24) : color
      Paint.radial(ctx, circle, [base.shade(down ? 0.12 : 0.35), base, base.shade(-0.3)], center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.35), radius: r * 1.45, locations: [0, 0.45, 1])
      Paint.inner(ctx, circle, offset: CGSize(width: 0, height: -3), blur: 5, color: UIColor.black.withAlphaComponent(0.35), keep: true)
      if down { Paint.inner(ctx, circle, offset: CGSize(width: 0, height: 5), blur: 7, color: UIColor.black.withAlphaComponent(0.45), keep: true) }
      ctx.addPath(circle)
      ctx.setStrokeColor(base.shade(-0.45).withAlphaComponent(0.8).cgColor)
      ctx.setLineWidth(1.6)
      ctx.strokePath()
      let gloss = CGPath(ellipseIn: CGRect(x: c.x - r * 0.62, y: c.y - r * 0.86, width: r * 1.24, height: r * 0.72), transform: nil)
      Paint.linear(ctx, gloss, [UIColor.white.withAlphaComponent(down ? 0.25 : 0.55), UIColor.white.withAlphaComponent(0)], from: CGPoint(x: c.x, y: c.y - r * 0.86), to: CGPoint(x: c.x, y: c.y - r * 0.14))
    }
    if icon == nil, !neon { LookPattern.keyGlint(ctx, circle, center: c, radius: r, colour: theme.keyMetal, light: light) }
    Kit.lookRim(ctx,circle,rubber ? nil : theme.buttonRims[position])
    // The held light is part of the cap, so a test that hides the legend still sees it.
    if down { Kit.heldLight(ctx, circle, color) }
    #if DEBUG
    if legendsHidden { return }
    #endif
    if compactLabel {
      let ink = neon ? UIColor.white : print, base = min(30,r*0.5)
      switch legend {
      case .text(let word):
        let size = SurfacePaint.fitSize(word,r*1.65,base,min:base*0.6,pixel:false)
        SurfacePaint.label(ctx,word,c.x,c.y,size,ink,maxWidth:r*1.65)
      case .shape(let shape):
        // A compact button without a name of its own: the shape at the size and weight of the
        // small letter it replaces (drawn with a 3.5 % outline, like the names).
        let stroke = FaceShapePath.stem(SurfacePaint.font(base,false))+base*0.035
        ctx.addPath(FaceShapePath.outline(shape,center:c,unit:base/FaceShapePath.letterSize,stroke:stroke))
        ctx.setFillColor(ink.cgColor); ctx.fillPath()
      }
      return
    }
    let face = Paint.rounded(r * (legend.isWord ? 0.5 : 1.02), .heavy)
    let letter = icon.map { $0.outline(center: c, radius: r, stroke: FaceShapePath.stem(face)) } ?? faceMark(legend, font: face, center: c, radius: r)
    ctx.addPath(letter)
    ctx.setFillColor((neon ? UIColor.white : ink).withAlphaComponent(theme.mixed ? 1 : 0.94).cgColor)
    if neon { ctx.setShadow(offset: .zero, blur: 6, color: color.cgColor) }
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    if !theme.mixed { Paint.inner(ctx, letter, offset: CGSize(width: 0, height: 1.2), blur: 1, color: UIColor.black.withAlphaComponent(0.35), keep: true) }
  }
  /// The area SELECT or START draws in: the key and its printed name below it.
  private func keyBox(select isSelect: Bool) -> CGRect {
    let path = isSelect ? layout.selectPath : layout.startPath
    let at = layout.labelCenter(below: isSelect ? layout.select : layout.start, gap: layout.nameGap)
    return path.boundingBoxOfPath.union(CGRect(x: at.x - 48, y: at.y - 22, width: 96, height: 44))
  }
  /// SELECT or START: a rubber key, its name printed straight below it along its lean. While
  /// practising SELECT is the way out: it turns red, shows an X and reads CLOSE.
  private func paintKey(_ ctx: CGContext, select isSelect: Bool) {
    guard isSelect ? layout.hasSelect : layout.hasStart else { return }
    let c = isSelect ? layout.select : layout.start, path = isSelect ? layout.selectPath : layout.startPath
    let down = pressed.buttons[isSelect ? 8 : 9] > 0.5, closing = isSelect && (selectCloses || disconnects) && layout.kind != .console
    // Before a game is joined SELECT is SCAN QR: lime rubber with a QR viewfinder moulded into
    // its cap, a light round its well (Kaan, 18 Dec 2026: the scan key on the controller, more
    // noticeable).
    let scanning = isSelect && scansOnSelect && !closing && layout.kind != .console
    let entering = !isSelect && scansOnSelect && layout.kind != .console
    paintRubber(ctx, path, pressed: down, tint: closing ? UIColor.hex("#d93a3f") : scanning ? Kit.scanLime : nil)
    if scanning { Kit.scanCap(ctx, path, center: c, thickness: layout.pillThickness, angle: layout.pillAngle, down: down) }
    if closing {
      let s = layout.pillThickness * 0.2, x = CGMutablePath()
      x.move(to: CGPoint(x: c.x - s, y: c.y - s + (down ? 1 : 0)))
      x.addLine(to: CGPoint(x: c.x + s, y: c.y + s + (down ? 1 : 0)))
      x.move(to: CGPoint(x: c.x + s, y: c.y - s + (down ? 1 : 0)))
      x.addLine(to: CGPoint(x: c.x - s, y: c.y + s + (down ? 1 : 0)))
      ctx.addPath(x)
      ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
      ctx.setLineWidth(3.2)
      ctx.setLineCap(.round)
      ctx.strokePath()
    }
    let word = isSelect && disconnects ? tr("DISCONNECT") : closing ? tr("CLOSE") : scanning ? tr("SCAN QR") : entering ? tr("ENTER CODE") : (isSelect ? tr("SELECT") : tr("START"))
    // Printed flat on the plastic in one ink, all at one size, below the key's well along its lean
    // (Kaan, 18 Dec 2026: the embossed names had "a weird effect").
    let at = layout.labelCenter(below: c, gap: layout.nameGap)
    var move = CGAffineTransform(translationX: at.x, y: at.y).rotated(by: layout.pillAngle * .pi / 180)
    let size: CGFloat = isSelect && disconnects ? 9 : layout.keyNameSize
    if let placed = Paint.glyphs(word, font: Paint.rounded(size, .bold), center: .zero, tracking: 0.5, fit: 66).copy(using: &move) {
      printName(ctx, placed, theme.print)  // the key turns red for CLOSE and DISCONNECT; red print vanished on dark and mid-tone finishes
    }
  }
  private func paintRubber(_ ctx: CGContext, _ path: CGPath?, pressed down: Bool, tint: UIColor? = nil) {
    guard let path else { return }
    let rubber = tint ?? theme.rubber
    let b = path.boundingBoxOfPath, base = down ? rubber.shade(-0.2) : rubber
    // A key sits in its well: a short contact shadow, not a float above the shell.
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: down ? 0.5 : 1.5), blur: down ? 1.5 : 2.5, color: UIColor.black.withAlphaComponent(0.45))
    Paint.linear(ctx, path, [base.shade(0.3), base, base.shade(-0.2)], from: CGPoint(x: 0, y: b.minY), to: CGPoint(x: 0, y: b.maxY))
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(down ? 0.1 : 0.35), keep: true)
    if down { Kit.heldLight(ctx, path, rubber) }
  }
  /// Moulded-in patterns: a woodgrain band across the middle, a carbon weave, camouflage.
  private func paintTexture(_ ctx: CGContext, _ path: CGPath, _ box: CGRect) {
    guard theme.texture != .none else { return }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    var seed: UInt64 = 0x9e3779b97f4a7c15
    func rand() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    switch theme.texture {
    case .wood:
      // A walnut band between the grips, like the front of a classic console.
      let inset: CGFloat = layout.kind == .complete ? 126 : 75, grips = layout.grips
      let from = (grips.first?.peak.x ?? layout.dpad.x) + inset, to = (grips.last?.peak.x ?? layout.face.x) - inset
      let band = CGRect(x: from, y: layout.topDip + 6, width: max(0, to - from), height: max(60, layout.lcd.minY - layout.topDip - 12))
      let bandPath = CGPath(roundedRect: band, cornerWidth: 14, cornerHeight: 14, transform: nil)
      Paint.linear(ctx, bandPath, [.hex("#7a4a26"), .hex("#5c341a"), .hex("#3f2210")], from: CGPoint(x: 0, y: band.minY), to: CGPoint(x: 0, y: band.maxY))
      ctx.saveGState()
      ctx.addPath(bandPath)
      ctx.clip()
      for i in 0..<22 {
        let y = band.minY + CGFloat(i) / 22 * band.height, wave = rand() * 4 + 2, phase = rand() * 6
        let line = CGMutablePath()
        line.move(to: CGPoint(x: band.minX, y: y))
        var x = band.minX
        while x < band.maxX { x += 8; line.addLine(to: CGPoint(x: x, y: y + sin(x / 40 + phase) * wave)) }
        ctx.addPath(line)
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.12 + rand() * 0.14).cgColor)
        ctx.setLineWidth(0.8 + rand() * 1.4)
        ctx.strokePath()
      }
      ctx.restoreGState()
      Paint.inner(ctx, bandPath, offset: CGSize(width: 0, height: 2), blur: 3, color: UIColor.black.withAlphaComponent(0.6), keep: true)
    case .carbon:
      // A fine diagonal weave.
      let pitch: CGFloat = 12
      var y: CGFloat = 0
      var row = 0
      while y < box.height {
        var x: CGFloat = row % 2 == 0 ? 0 : -pitch / 2
        while x < box.width {
          let cell = CGRect(x: x, y: y, width: pitch / 2, height: pitch / 2)
          ctx.setFillColor(UIColor.white.withAlphaComponent(0.05).cgColor)
          ctx.fill(cell)
          ctx.setFillColor(UIColor.black.withAlphaComponent(0.18).cgColor)
          ctx.fill(cell.offsetBy(dx: pitch / 2, dy: 0))
          x += pitch
        }
        y += pitch / 2
        row += 1
      }
    case .camo: LookPattern.camo(ctx, box, theme.pattern)
    case .digital: LookPattern.pixels(ctx, box, theme.pattern)
    case .metal: break  // its light is a layer of its own (metalLight), so it can follow the tilt
    case .none: break
    }
    ctx.restoreGState()
  }
  private func linkBox(_ c: CGPoint, _ s: CGSize) -> CGRect { CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height) }
  /// WEBSITE / APP in its own teal (no other key has it) and SHARE in dark rubber beside it, each
  /// in a moulded well of its own, quieter than Get Pro.
  private func paintLinkKey(_ ctx: CGContext, website: Bool) {
    guard let c = website ? layout.websiteKey : layout.shareKey else { return }
    let s = website ? layout.websiteSize : layout.shareSize, down = website ? websiteDown : shareDown
    let r = linkBox(c, s).offsetBy(dx: 0, dy: down ? 2 : 0), well = linkBox(c, s).insetBy(dx: -7, dy: -6)
    recess(ctx, CGPath(roundedRect: well, cornerWidth: well.height / 2, cornerHeight: well.height / 2, transform: nil), theme.dpadRecess, depth: 0.9)
    let path = CGPath(roundedRect: r, cornerWidth: s.height / 2, cornerHeight: s.height / 2, transform: nil)
    paintRubber(ctx, path, pressed: down, tint: website ? DesktopLink.teal : UIColor.hex("#3a3a44"))
    let g = Self.linkLabel(website ? DesktopLink.key : DesktopLink.shareKey, website: website, key: r)
    ctx.addPath(g); ctx.setFillColor(UIColor.white.cgColor); ctx.fillPath()
  }
  /// The word on WEBSITE / APP or SHARE for the key face `key` (pressed or not). Its measured ink
  /// shrinks evenly, in every language including English, until it fits a content area clearly
  /// smaller than the pill: 74% of WEBSITE / APP's width or 63% of SHARE's, and 42% of the
  /// height. The natural size is the ceiling, so a short word is never enlarged.
  static func linkLabel(_ word: String, website: Bool, key r: CGRect) -> CGPath {
    Paint.glyphs(word, font: Paint.rounded(website ? 13 : 12, .black), center: CGPoint(x: r.midX, y: r.midY + 1),
      inside: CGSize(width: r.width * (website ? 0.74 : 0.63), height: r.height * 0.42))
  }
  private func paintLanguage(_ ctx: CGContext) {
    guard let c = layout.languageKey else { return }
    let box = linkBox(c, layout.languageSize)
    let well = box.insetBy(dx: -7, dy: -6)
    recess(ctx, CGPath(roundedRect: well, cornerWidth: well.height/2, cornerHeight: well.height/2, transform: nil), theme.dpadRecess, depth: 0.9)
    let face = box.offsetBy(dx: 0, dy: languageDown ? 2 : 0)
    paintRubber(ctx, CGPath(roundedRect: face, cornerWidth: 18, cornerHeight: 18, transform: nil), pressed: languageDown)
    // A globe remains recognisable even if the current language is unfamiliar.
    ctx.saveGState()
    let point = CGPoint(x: face.minX + 21, y: face.midY + 1)
    let globe = CGRect(x: point.x-8, y: point.y-8, width: 16, height: 16)
    let ink: UIColor = SurfacePaint.light(theme.rubber) ? .hex("#26232c") : .white
    ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(1.4)
    ctx.strokeEllipse(in: globe); ctx.strokeEllipse(in: globe.insetBy(dx: 4.5, dy: 0))
    ctx.move(to: CGPoint(x: globe.minX, y: point.y)); ctx.addLine(to: CGPoint(x: globe.maxX, y: point.y)); ctx.strokePath()
    let label = face.width < 110 ? L10n.Parts(L10n.tag).language.uppercased() : tr("Language").shownUppercased
    let word = Paint.glyphs(label, font: Paint.rounded(13, .black),
      center: CGPoint(x: face.midX+10, y: point.y), inside: CGSize(width: face.width-44, height: face.height*0.42))
    ctx.addPath(word); ctx.setFillColor(ink.cgColor); ctx.fillPath()
    ctx.restoreGState()
  }

  /// The Get Pro key: a gold pill with a star, unmistakably the one to press.
  private func paintPro(_ ctx: CGContext) {
    guard let c = layout.proKey else { return }
    let s = layout.proSize, r = CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2 + (proDown ? 2 : 0), width: s.width, height: s.height)
    // The key sits in a moulded well of the console's plastic, like a controller's own button,
    // not a button pasted on top.
    let well = CGRect(x: c.x - s.width / 2 - 7, y: c.y - s.height / 2 - 6, width: s.width + 14, height: s.height + 12)
    recess(ctx, CGPath(roundedRect: well, cornerWidth: well.height / 2, cornerHeight: well.height / 2, transform: nil), theme.dpadRecess, depth: 0.9)
    let path = CGPath(roundedRect: r, cornerWidth: s.height / 2, cornerHeight: s.height / 2, transform: nil)
    Paint.drop(ctx, path, offset: CGSize(width: 0, height: proDown ? 1 : 4), blur: proDown ? 2 : 7, color: UIColor.black.withAlphaComponent(0.45))
    Paint.linear(ctx, path, [UIColor.hex("#fff1a8"), UIColor.hex("#ffd23f"), UIColor.hex("#ffa000")], from: CGPoint(x: 0, y: r.minY), to: CGPoint(x: 0, y: r.maxY), locations: [0, 0.45, 1])
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: 2), blur: 2, color: UIColor.white.withAlphaComponent(proDown ? 0.2 : 0.7), keep: true)
    Paint.inner(ctx, path, offset: CGSize(width: 0, height: -3), blur: 4, color: UIColor.hex("#8a4b00").withAlphaComponent(0.45), keep: true)
    // The star is drawn, not translated; Pro is a name and stays as it is. GET PRO uses the Pro
    // page's own translation and shrinks evenly to stay inside the pill (English as before).
    let active = Purchases.shared.available
    let word = "★ " + (active ? "PRO" : tr("GET PRO"))
    // Star and word together, ink-centred on the face as drawn (r already carries the press).
    let g = Paint.glyphs(word, font: Paint.rounded(active ? 20 : 17, .black), center: CGPoint(x: r.midX, y: r.midY), fit: r.width - 2 * max(12, s.height * 0.32))
    ctx.addPath(g)
    ctx.setFillColor(UIColor.hex("#4a2a00").cgColor)
    ctx.fillPath()
  }
  private func paintMenu(_ ctx: CGContext) {
    let r = layout.menuRadius, c = layout.menu
    let circle = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
    paintRubber(ctx, circle, pressed: menuDown)
    // A gear, engraved.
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
    ctx.setFillColor(theme.print.shade(0.25).cgColor)
    ctx.fillPath(using: .evenOdd)
  }
  private func paintStick(_ ctx: CGContext, _ i: Int) {
    guard let c = i == 0 ? layout.leftStick : layout.rightStick else { return }
    paintStickCap(ctx, center: c, well: layout.stickWell, cap: layout.stickCap, value: stickValues[i], held: pressed.buttons[10 + i] > 0.5)
  }
  /// A stick's cap in its well, the built-in one or a part's.
  private func paintStickCap(_ ctx: CGContext, center c: CGPoint, well: CGFloat, cap capRadius: CGFloat, value v: CGPoint, held: Bool) {
    let travel = well - capRadius * 0.92
    let cap = CGPoint(x: c.x + v.x * travel, y: c.y + v.y * travel), r = capRadius
    let circle = CGPath(ellipseIn: CGRect(x: cap.x - r, y: cap.y - r, width: r * 2, height: r * 2), transform: nil)
    Paint.drop(ctx, circle, offset: CGSize(width: 0, height: 7), blur: 10, color: UIColor.black.withAlphaComponent(0.6))
    Kit.lookRim(ctx,circle,theme.stickRim)
    let s = theme.stick
    Paint.radial(ctx, circle, [s.shade(1.2), s.shade(0.3), s], center: CGPoint(x: cap.x - r * 0.25, y: cap.y - r * 0.35), radius: r * 1.3)
    // The concave top with its grip ring.
    let top = CGPath(ellipseIn: CGRect(x: cap.x - r * 0.7, y: cap.y - r * 0.7, width: r * 1.4, height: r * 1.4), transform: nil)
    Paint.radial(ctx, top, [s.shade(-0.3), s.shade(0.6)], center: CGPoint(x: cap.x, y: cap.y - r * 0.1), radius: r * 0.75)
    Paint.inner(ctx, top, offset: CGSize(width: 0, height: 3), blur: 4, color: UIColor.black.withAlphaComponent(0.7))
    ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.08).cgColor)
    ctx.setLineWidth(1.4)
    for k in 0..<24 {
      let a = CGFloat(k) * .pi / 12
      ctx.move(to: CGPoint(x: cap.x + cos(a) * r * 0.74, y: cap.y + sin(a) * r * 0.74))
      ctx.addLine(to: CGPoint(x: cap.x + cos(a) * r * 0.94, y: cap.y + sin(a) * r * 0.94))
    }
    ctx.strokePath()
    Kit.lookRim(ctx,circle,theme.stickRim)
    if held { Kit.heldLight(ctx, circle, s) }
    if theme.controlFX != .none && animation, hypot(v.x, v.y) > 0.05, let glow = theme.controlAccent.first {
      ctx.addPath(circle)
      ctx.setStrokeColor(glow.cgColor)
      ctx.setLineWidth(3)
      ctx.setShadow(offset: .zero, blur: 12, color: glow.cgColor)
      ctx.strokePath()
    }
  }
  private func paintLight(_ ctx: CGContext) {
    let r = lightRect, color = UIColor.hex(linkStatus.colorHex)
    let dot = CGPath(ellipseIn: r, transform: nil)
    if linkStatus.light != .off { Paint.drop(ctx, dot, offset: .zero, blur: 10, color: color) }
    Paint.radial(ctx, dot, [color.shade(0.6), color, color.shade(-0.4)], center: CGPoint(x: r.midX - 2, y: r.midY - 2), radius: r.width)
    Paint.inner(ctx, dot, offset: CGSize(width: 0, height: 1), blur: 1.5, color: UIColor.black.withAlphaComponent(0.5), keep: true)
  }

  // MARK: Effects

  private func configureLight() {
    lightLayer.setNeedsDisplay()
    lightLayer.removeAnimation(forKey: "blink")
    guard linkStatus.light == .connecting else { return }
    let blink = CABasicAnimation(keyPath: "opacity")
    blink.fromValue = 1
    blink.toValue = 0.25
    blink.duration = 0.6
    blink.autoreverses = true
    blink.repeatCount = .infinity
    lightLayer.keep(blink, forKey: "blink")
  }
  private var effectsOn: Bool { animation && theme.fx != .none && !UIAccessibility.isReduceMotionEnabled }
  private func configureFX() {
    fx.sublayers?.forEach { $0.removeFromSuperlayer() }
    pressLight.sublayers?.forEach { $0.removeFromSuperlayer() }
    var t = mapping
    guard let outline = layout.bodyPath().copy(using: &t) else { return }
    finishFX.configure(theme: theme, outline: outline, size: bounds.size, enabled: effectsOn, scale: contentScaleFactor, layout: mapping, width: layout.size.width)
    bodyEffectLayer.mask = FinishEffectLayer.shellMask(outline: outline, size: bounds.size, scale: contentScaleFactor)
  }
  #if DEBUG
  /// Tests: the layers round a press's light and what the presses so far put where.
  struct PressLightProbe {
    let fittings: CGFloat, light: CGFloat, caps: [CGFloat], screen: CGFloat
    /// Sparks and pixel bits in the press layer, and any left in the look's own layer under the fittings.
    let pressed: Int, underFittings: Int
    /// The press light's mask, and the shell and each flap it joins, in points.
    let outline: CGPath?, parts: [CGPath]
  }
  var pressLightProbe: PressLightProbe {
    var controls: [PartLayer?] = faces + [dpad] + sticks + [select, start, menu, languagePart, proPart, websitePart, sharePart]
    controls += partLayers.values.map { Optional($0) }
    if layout.triggerStyle == .inner { controls += triggers.map { Optional($0) } }
    let caps = controls.compactMap { $0 }.filter { $0.superlayer === layer }.map(\.zPosition)
    return PressLightProbe(fittings: fittings.zPosition, light: pressLight.zPosition, caps: caps, screen: screen.layer.zPosition,
      pressed: pressLight.sublayers?.count ?? 0, underFittings: fx.sublayers?.filter { $0 is CAEmitterLayer || $0.animation(forKey: "burst") != nil }.count ?? 0,
      outline: (pressLight.mask as? CAShapeLayer)?.path,
      parts: ([layout.bodyPath()] + flaps().map { layout.shoulderPath(left: $0.left, trigger: $0.trigger) }).compactMap { path in var m = mapping; return path.copy(using: &m) })
  }
  #endif
  /// Where a press's light may go, in points: the shell and the flaps behind it (the glow's
  /// silhouette), so a bumper's sparks show on the bumper and run onto the shell. A true union:
  /// where a flap runs behind the shell the light is neither doubled nor cut out, whichever way
  /// each outline winds.
  private func pressOutline() -> CGPath {
    var m = mapping
    let outline = flaps().reduce(layout.bodyPath()) { $0.union(layout.shoulderPath(left: $1.left, trigger: $1.trigger)) }
    return outline.copy(using: &m) ?? outline
  }
  /// Sparks start under the pressed cap and spread over the button pad, the wells and the shell
  /// (`pressLight`); every cap and the screen stay on top.
  private func burst(at point: CGPoint, color: UIColor, radius: CGFloat) {
    guard effectsOn else { return }
    let sparks = CAEmitterLayer()
    sparks.emitterPosition = point
    sparks.emitterShape = .circle
    sparks.emitterSize = CGSize(width: radius * 2, height: radius * 2)
    sparks.renderMode = .additive
    let cell = CAEmitterCell()
    cell.contents = Self.spark
    cell.birthRate = theme.fx == .crystal ? 120 : 220
    cell.lifetime = 0.45
    cell.velocity = radius * 4
    cell.velocityRange = radius * 2
    cell.emissionRange = .pi * 2
    cell.scale = theme.fx == .crystal ? 0.5 : 0.35
    cell.scaleSpeed = -0.6
    cell.alphaSpeed = -2.2
    cell.color = color.cgColor
    sparks.emitterCells = [cell]
    pressLight.addSublayer(sparks)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { sparks.birthRate = 0 }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
      sparks.removeFromSuperlayer()
    }
  }
  private static let spark: CGImage? = {
    let size = CGSize(width: 24, height: 24)
    return UIGraphicsImageRenderer(size: size).image { r in
      Paint.radial(r.cgContext, CGPath(ellipseIn: CGRect(origin: .zero, size: size), transform: nil), [.white, UIColor.white.withAlphaComponent(0)], center: CGPoint(x: 12, y: 12), radius: 12)
    }.cgImage
  }()
  private func configureAttract() {
    attractLayers.forEach { $0.removeFromSuperlayer() }
    attractLayers = []
    guard attract, bounds.width > 0 else { return }
    if scansOnSelect, layout.hasSelect, layout.kind != .console {
      // One light on the whole controller before a game: a lime ring round SCAN QR that breathes
      // (steady with Reduce Motion), where the face buttons used to light in turn.
      // The light pipe runs round the key's well (3 units out), clear of SCAN QR's printed name.
      let ring = Kit.scanRing(layout.pill(layout.select, length: layout.pillLength + 6, thickness: layout.pillThickness + 6, angle: layout.pillAngle), mapping: mapping, unit: scale, glow: layout.scanGlow)
      fx.addSublayer(ring)
      attractLayers.append(ring)
      return
    }
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    for (n, position) in [0, 1, 2, 3].enumerated() {
      guard let c = layout.facePositions[position], let f = faces[position] else { continue }
      let r = layout.faceButtonRadius * scale, center = c.applying(mapping)
      let glow = CAShapeLayer()
      glow.path = UIBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)).cgPath
      glow.fillColor = UIColor.white.withAlphaComponent(0.35).cgColor
      glow.shadowPath = glow.path
      glow.shadowColor = theme.buttons[position].cgColor
      glow.shadowOpacity = 1
      glow.shadowRadius = 14
      glow.shadowOffset = .zero
      glow.opacity = 0
      glow.zPosition = f.zPosition + 0.5
      let pulse = CAKeyframeAnimation(keyPath: "opacity")
      pulse.values = [0, 0.9, 0, 0]
      pulse.keyTimes = [0, 0.07, 0.24, 1]
      pulse.duration = 3.6
      pulse.beginTime = CACurrentMediaTime() + 0.6 + Double(n) * 0.32
      pulse.repeatCount = .infinity
      glow.keep(pulse, forKey: "attract")
      fx.addSublayer(glow)
      attractLayers.append(glow)
    }
  }

  // MARK: Touch

  private func design(_ p: CGPoint) -> CGPoint { p.applying(mapping.inverted()) }
  private func target(_ point: CGPoint) -> Target? {
    let p = design(point)
    if layout.parts != nil {
      // The kit's targets in its order: part buttons, the middle, D-pads and sticks, shoulders.
      guard let t = layout.partTargets.first(where: { $0.contains(p) }) else { return nil }
      if let id = t.control { return .part(id) }
      if t.id == "options" { return .menu }
      return StandardControls.index(t.id).map { .button($0) }
    }
    func within(_ c: CGPoint?, _ r: CGFloat) -> Bool { c.map { hypot(p.x - $0.x, p.y - $0.y) <= r } ?? false }
    if let c = layout.languageKey, linkBox(c, layout.languageSize).insetBy(dx: -5, dy: -8).contains(p) { return .language }
    if layout.hasMenuKey, layout.menuHit(16).contains(p) { return .menu }
    if let c = layout.proKey, CGRect(x: c.x - layout.proSize.width / 2 - 12, y: c.y - layout.proSize.height / 2 - 12, width: layout.proSize.width + 24, height: layout.proSize.height + 24).contains(p) { return .pro }
    // The contact strip and the three blue, teal and black keys have separate touch areas.
    if let c = layout.websiteKey, linkBox(c, layout.websiteSize).insetBy(dx: -2, dy: -8).contains(p) { return .website }
    if let c = layout.shareKey, linkBox(c, layout.shareSize).insetBy(dx: -2, dy: -8).contains(p) { return .share }
    if layout.contactBox?.contains(p) == true { return .contact }
    for (i, c) in [layout.leftStick, layout.rightStick].enumerated() where within(c, layout.stickWell * 1.15) { return .stick(i) }
    for position in 0..<4 where within(layout.facePositions[position], layout.faceButtonRadius * (layout.kind == .compact ? 1.12 : 1.22)) { return .button(faceIndex(position)) }
    if dpad != nil, within(layout.dpad, layout.dpadHitRadius) { return .dpad }
    if layout.menuHit(8).contains(p) { return .button(8) }
    if layout.menuHit(9).contains(p) { return .button(9) }
    if layout.triggers && layout.triggerStyle == .inner {
      for left in [true, false] where layout.innerTriggerPath(left: left).boundingBoxOfPath.insetBy(dx: -10, dy: -10).contains(p) { return .button(left ? 6 : 7) }
    }
    guard layout.kind != .console && layout.kind != .compact else { return nil }
    // Shoulders and top triggers: over the grips' tops, generous toward the edges.
    for left in [true, false] {
      if layout.triggers && layout.triggerStyle == .stacked, layout.shoulderHit(left: left, trigger: true).contains(p) { return .button(left ? 6 : 7) }
      if layout.shoulderHit(left: left, trigger: false).contains(p) { return .button(left ? 4 : 5) }
    }
    return nil
  }
  /// The D-pad buttons (12 up, 13 down, 14 left, 15 right) for a touch at `angle` degrees from the
  /// centre (0 right, 90 down): eight directions in play; four in menus (the console shape),
  /// where a diagonal would also press left or right, which changes a setting.
  static func dpadDirections(angle: CGFloat, console: Bool) -> Set<Int> {
    if console { return [[15], [13], [14], [12]][Int(((angle + 360 + 45).truncatingRemainder(dividingBy: 360)) / 90)] }
    let sector = Int(((angle + 360 + 22.5).truncatingRemainder(dividingBy: 360)) / 45)
    return [[15], [15, 13], [13], [13, 14], [14], [14, 12], [12], [12, 15]][sector]
  }
  /// Menus: a thumb rocking up and down crosses the left or right side of the cross, so once a
  /// finger has pressed up or down, its left and right are ignored until it lifts.
  static func menuDirections(_ set: Set<Int>, vertical: inout Bool) -> Set<Int> {
    if !set.isDisjoint(with: [12, 13]) { vertical = true }
    return vertical ? set.subtracting([14, 15]) : set
  }
  private func stick(_ i: Int, _ point: CGPoint) -> CGPoint {
    guard let c = i == 0 ? layout.leftStick : layout.rightStick else { return .zero }
    return TouchStick.vector(design(point), center: c, radius: layout.stickWell)
  }
  // A slightly off-center landing can click. Any real movement cancels that
  // possibility permanently, even if the thumb returns to its starting point.
  private func clickGeometry(_ target: Target) -> (Int,CGPoint,CGFloat)? {
    switch target {
    case .stick(let i) where layout.kind != .compact:
      guard let center = i == 0 ? layout.leftStick : layout.rightStick else { return nil }
      return (10+i,center,layout.stickWell)
    case .part(let id):
      guard let pc = layout.partControl(id), pc.kind == .stick, let i = StandardControls.index(pc.control.press) else { return nil }
      return (i,pc.center,pc.radius ?? 0)
    default: return nil
    }
  }
  override func touchesBegan(_ list: Set<UITouch>, with event: UIEvent?) {
    for t in list {
      let p = t.location(in: self)
      guard let target = target(p) else { continue }
      if target == .menu {
        menuDown = true
        menu.setNeedsDisplay()
        PressFeedback.press(.small)
      }
      if target == .pro {
        proDown = true
        proPart?.setNeedsDisplay()
        PressFeedback.press(.button)
      }
      if target == .language { languageDown = true; languagePart?.setNeedsDisplay(); PressFeedback.press(.small) }
      if target == .contact { PressFeedback.press(.small) }
      if target == .website || target == .share {
        if target == .website { websiteDown = true; websitePart?.setNeedsDisplay() } else { shareDown = true; sharePart?.setNeedsDisplay() }
        PressFeedback.press(.small)
      }
      var touch = Touch(target: target, point: p, began: t.timestamp)
      let isStick: Bool
      switch target {
      case .stick: isStick = true
      case .part(let id): isStick = layout.partControl(id)?.kind == .stick
      default: isStick = false
      }
      if case .button(let i) = target, (6...7).contains(i), MotionSettings.analogTrigger {
        touch.triggerY = design(p).y
      }
      if isStick {
        touch.tick = MotionSettings.centerTick
        if target == .stick(0), MotionSettings.relativeStick, let c = layout.leftStick {
          let at = design(p)
          if hypot(at.x-c.x,at.y-c.y) <= layout.stickWell * 0.35 { touch.origin = at }
        }
        guard !touches.values.contains(where: { $0.target == target }) else { continue }
        if let (click,c,r) = clickGeometry(target) {
          let start = design(p), previous = lastTap.removeValue(forKey: click)
          if touch.origin != nil || hypot(start.x-c.x,start.y-c.y) <= r * 0.20 {
            touch.click = click; touch.landing = start; touch.slop = r * 0.04
            if let previous, t.timestamp - previous <= 0.3 {
              touch.held = true
              pulses[click] = nil
            }
          }
        }
      }
      touches[ObjectIdentifier(t)] = touch
    }
    update(at: list.map { $0.timestamp * 1000 }.max())
  }
  override func touchesMoved(_ list: Set<UITouch>, with event: UIEvent?) {
    for t in list {
      let key = ObjectIdentifier(t), p = t.location(in: self)
      guard var touch = touches[key] else { continue }
      if touch.landing != nil {
        for sample in event?.coalescedTouches(for: t) ?? [t] {
          if !touch.quiet(design(sample.location(in:self))) { touch.landing = nil; break }
        }
      }
      switch touch.target {
      case .button(let i) where i < 4:
        // Roll across the face buttons; slide off to let go.
        if case .button(let n)? = target(p), n < 4 { touch.target = .button(n) }
        else if let c = layout.facePositions[[2, 1, 3, 0][i]], hypot(design(p).x - c.x, design(p).y - c.y) > layout.faceButtonRadius * 2.2 { touches.removeValue(forKey: key); continue }
      case .dpad:
        if hypot(design(p).x - layout.dpad.x, design(p).y - layout.dpad.y) > layout.dpadArm * 2.2 { touches.removeValue(forKey: key); continue }
      case .part(let id):
        guard let c = layout.partControl(id) else { break }
        let d = hypot(design(p).x - c.center.x, design(p).y - c.center.y)
        if c.kind == .button {
          // Roll across a part's buttons as across the face buttons; slide off to let go.
          if case .part(let next)? = target(p), layout.partControl(next)?.kind == .button { touch.target = .part(next) }
          else if d > c.cap * 2.2 { touches.removeValue(forKey: key); continue }
        } else if c.kind == .dpad, d > c.arm * 2.2 { touches.removeValue(forKey: key); continue }
      default: break
      }
      touch.point = p
      touches[key] = touch
    }
    update(at: list.map { $0.timestamp * 1000 }.max())
  }
  override func touchesEnded(_ list: Set<UITouch>, with event: UIEvent?) { finishTouches(list, cancelled: false) }
  override func touchesCancelled(_ list: Set<UITouch>, with event: UIEvent?) { finishTouches(list, cancelled: true) }
  private func finishTouches(_ list: Set<UITouch>, cancelled: Bool) {
    let now = CACurrentMediaTime()
    for t in list {
      let key = ObjectIdentifier(t)
      guard let touch = touches.removeValue(forKey: key) else { continue }
      if touch.target == .menu {
        menuDown = false
        menu.setNeedsDisplay()
        if !cancelled, target(t.location(in: self)) == .menu { onMenu?() }
      }
      if touch.target == .pro {
        proDown = false
        proPart?.setNeedsDisplay()
        if !cancelled, target(t.location(in: self)) == .pro { onPro?() }
      }
      if touch.target == .language {
        languageDown = false; languagePart?.setNeedsDisplay()
        if !cancelled, target(t.location(in: self)) == .language { onLanguage?() }
      }
      if touch.target == .website {
        websiteDown = false; websitePart?.setNeedsDisplay()
        if !cancelled, target(t.location(in: self)) == .website { onWebsite?() }
      }
      if touch.target == .share {
        shareDown = false; sharePart?.setNeedsDisplay()
        if !cancelled, target(t.location(in: self)) == .share { onShare?(self) }
      }
      if !cancelled, touch.target == .contact, target(t.location(in: self)) == .contact { onContact?() }
      if !cancelled, !touch.held, let click = touch.click, t.timestamp - touch.began < 0.22,
         touch.quiet(design(t.location(in:self))) {
        pulses[click] = now + 0.09
        lastTap[click] = t.timestamp
      }
    }
    update(at: list.map { $0.timestamp * 1000 }.max())
    if !pulses.isEmpty {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.update() }
    }
  }


  private func update(at: Double? = nil) {
    var c = Controls()
    c.at = at
    var dirs = Set<Int>(), sticksNow: [CGPoint] = [.zero, .zero]
    var extras = Set<String>(), crosses = [String: Set<Int>]()
    for (key, touch) in touches {
      if touch.held, let click = touch.click { c.buttons[click] = 1 }
      switch touch.target {
      case .part(let id):
        guard let pc = layout.partControl(id) else { break }
        switch pc.kind {
        case .button: if let i = StandardControls.index(pc.control.sends) { c.buttons[i] = 1 } else { extras.insert(id) }
        case .dpad:
          let set = directions(touch.point, center: pc.center, arm: pc.arm, owner: key)
          crosses[id, default: []].formUnion(set)
          // A second D-pad can stand in for the right stick: full push in the pressed directions.
          for i in set { if pc.control.sends == "dpad" { c.buttons[i] = 1 } else { c.axes[i == 14 || i == 15 ? 2 : 3] += i == 12 || i == 14 ? -1 : 1 } }
        case .stick:
          let v: CGPoint = touch.landing != nil ? .zero : partStick(pc, touch.point), base = pc.control.sends == "stick.right" ? 2 : 0
          c.axes[base] += v.x; c.axes[base + 1] += v.y
          sticksNow[base / 2] = v
        }
      case .button(let i):
        let value = touch.triggerY.map { Double(min(1, max(0, 1-(design(touch.point).y-$0)/100))) } ?? 1
        c.buttons[i] = max(c.buttons[i],value)
      case .dpad:
        var set = directions(touch.point, center: layout.dpad, arm: layout.dpadArm, owner: key)
        if console, var vertical = touches[key]?.vertical {
          set = Self.menuDirections(set, vertical: &vertical)
          touches[key]?.vertical = vertical
        }
        dirs.formUnion(set)
      case .stick(let i):
        let v: CGPoint = touch.landing != nil ? .zero : touch.origin.map { TouchStick.vector(design(touch.point), center:$0, radius:layout.stickWell) } ?? stick(i,touch.point)
        if touch.tick {
          if hypot(v.x,v.y) > 0.5 { touches[key]?.away = true }
          if touch.away && v == .zero { touches[key]?.away = false; Haptics.shared.tick() }
        }
        sticksNow[i] = v
        c.axes[i * 2] = v.x
        c.axes[i * 2 + 1] = v.y
      case .menu, .language, .pro, .website, .share, .contact: break
      }
    }
    let now = CACurrentMediaTime()
    pulses = pulses.filter { $0.value > now }
    for (i, _) in pulses { c.buttons[i] = 1 }
    for i in dirs { c.buttons[i] = 1 }
    for i in [12,14] where c.buttons[i] > 0 && c.buttons[i+1] > 0 {
      c.buttons[i] = 0; c.buttons[i+1] = 0; dirs.remove(i); dirs.remove(i+1)
    }
    extraPulses = extraPulses.filter { $0.value > now }
    extras.formUnion(extraPulses.keys)
    if layout.parts != nil { for i in [0, 2] { let m = max(1, hypot(c.axes[i], c.axes[i + 1])); c.axes[i] /= m; c.axes[i + 1] /= m } }
    // Feel and look follow the change.
    let before = pressed
    if dirs != dpadDirections {
      if !dirs.subtracting(dpadDirections).isEmpty { PressFeedback.press(.dpad) }
      for d in dirs.subtracting(dpadDirections) { pixelBurst(dpad: d) }
      dpadDirections = dirs
      dpad?.setNeedsDisplay()
    }
    // A part button that sends a gamepad button sparks where it is, not where that button's slot would be.
    let partButtons = layout.parts?.controls.filter { $0.kind == .button } ?? []
    for i in 0..<12 where (c.buttons[i] > 0.5) != (before.buttons[i] > 0.5) {
      let down = c.buttons[i] > 0.5
      if down { PressFeedback.press(i < 4 ? .button : i < 8 ? .shoulder : .small) } else if i < 4 { Haptics.shared.play(.release) }
      pressed.buttons[i] = c.buttons[i]
      redraw(button: i)
      let parts = partButtons.filter { StandardControls.index($0.control.sends) == i }
      if down { if parts.isEmpty { burst(button: i); pixelBurst(button: i) } else { parts.forEach(partBurst) } }
    }
    // Part D-pads and the buttons with no gamepad button of their own.
    for (id, set) in crosses where !set.subtracting(partCrosses[id] ?? []).isEmpty {
      PressFeedback.press(.dpad)
      if pixelFX != .off, let pc = layout.partControl(id) {
        for d in set.subtracting(partCrosses[id] ?? []) {
          let angle: CGFloat = [12: -.pi / 2, 13: .pi / 2, 14: .pi, 15: 0][d] ?? 0
          PixelBurst.emit(in: pressLight, at: CGPoint(x: pc.center.x + cos(angle) * pc.arm * 0.72, y: pc.center.y + sin(angle) * pc.arm * 0.72).applying(mapping),
            color: theme.buttons[[12: 0, 15: 1, 13: 2, 14: 3][d] ?? 0], style: pixelFX, unit: scale)
        }
      }
    }
    partCrosses = crosses
    let extrasBefore = heldExtras
    heldExtras = layout.parts?.controls.map(\.id).filter { extras.contains($0) } ?? []
    for id in heldExtras where !extrasBefore.contains(id) { PressFeedback.press(.button); if let pc = layout.partControl(id) { partBurst(pc) } }
    if extrasBefore.contains(where: { !heldExtras.contains($0) }) { Haptics.shared.play(.release) }
    for i in 0..<2 where sticksNow[i] != stickValues[i] {
      let wasEdge = hypot(stickValues[i].x, stickValues[i].y) > 0.97, isEdge = hypot(sticksNow[i].x, sticksNow[i].y) > 0.97
      if isEdge && !wasEdge { Haptics.shared.play(.edge) }
      if stickValues[i] == .zero && sticksNow[i] != .zero { Haptics.shared.play(.release) }
      stickValues[i] = sticksNow[i]
      sticks[i]?.setNeedsDisplay()
    }
    pressed = c
    refreshParts()
    onInput?(c)
    if heldExtras != extrasBefore { onParts?(heldExtras) }
  }
  private func redraw(button i: Int) {
    switch i {
    case 0, 1, 2, 3: if let position = [2, 1, 3, 0][safe: i] { faces[position]?.setNeedsDisplay() }
    case 4, 5: shoulders[safe: i - 4]?.setNeedsDisplay(); if BodyGlow.seeThrough(theme) { backing.setNeedsDisplay() }
    case 6, 7:
      triggers[safe: i - 6]?.setNeedsDisplay(); if BodyGlow.seeThrough(theme) { backing.setNeedsDisplay() }
      // Its bumper's shadow follows it.
      if layout.triggerStyle == .stacked { shoulders[safe: i - 6]?.setNeedsDisplay() }
    case 8: select.setNeedsDisplay()
    case 9: start.setNeedsDisplay()
    case 10, 11: sticks[safe: i - 10]??.setNeedsDisplay()
    default: break
    }
  }
  /// Pixel FX: the pressed control throws pixel-art bits in its own colour.
  private func pixelBurst(button i: Int) {
    guard pixelFX != .off else { return }
    var at: CGPoint?, color = theme.accent.first ?? UIColor(white: 0.92, alpha: 1)
    if i < 4, let position = [2, 1, 3, 0][safe: i], let c = layout.facePositions[position] { at = c; color = theme.buttons[position] }
    else if i == 6 || i == 7, layout.triggers, layout.triggerStyle == .inner { let b = layout.innerTriggerPath(left: i == 6).boundingBoxOfPath; at = CGPoint(x: b.midX, y: b.midY) }
    else if i >= 4 && i < 8 { at = layout.shoulderLabel(left: i % 2 == 0, trigger: i >= 6) }
    else if i == 8 { at = layout.select } else if i == 9 { at = layout.start }
    else if i == 10 { at = layout.leftStick } else if i == 11 { at = layout.rightStick }
    guard let at else { return }
    PixelBurst.emit(in: pressLight, at: at.applying(mapping), color: color, style: pixelFX, unit: scale)
  }
  /// Each D-pad direction throws its bits in one of the face buttons' colours.
  private func pixelBurst(dpad d: Int) {
    guard pixelFX != .off, dpad != nil else { return }
    let angle: CGFloat = [12: -.pi / 2, 13: .pi / 2, 14: .pi, 15: 0][d] ?? 0, c = layout.dpad, a = layout.dpadArm * 0.72
    let color = theme.buttons[[12: 0, 15: 1, 13: 2, 14: 3][d] ?? 0]
    PixelBurst.emit(in: pressLight, at: CGPoint(x: c.x + cos(angle) * a, y: c.y + sin(angle) * a).applying(mapping), color: color, style: pixelFX, unit: scale)
  }
  private func burst(button i: Int) {
    guard effectsOn else { return }
    if i < 4, let position = [2, 1, 3, 0][safe: i], let c = layout.facePositions[position] {
      burst(at: c.applying(mapping), color: theme.buttons[position], radius: layout.faceButtonRadius * scale)
    } else if i == 6 || i == 7, layout.triggers, layout.triggerStyle == .inner, let glow = theme.accent.first {
      // Inner triggers sit beside the screen, so the burst goes there, under the finger.
      let b = layout.innerTriggerPath(left: i == 6).boundingBoxOfPath
      burst(at: CGPoint(x: b.midX, y: b.midY).applying(mapping), color: glow, radius: 22 * scale)
    } else if i >= 4 && i < 8, let glow = theme.accent.first {
      burst(at: layout.shoulderLabel(left: i % 2 == 0, trigger: i >= 6).applying(mapping), color: glow, radius: 20 * scale)
    }
  }
  /// Shows buttons as pressed without sending input (screenshots of pressed states and effects).
  /// Lets go of buttons shown pressed (captures and the demo).
  func showReleased(_ buttons: [Int]) {
    if buttons.contains(16) { menuDown = false; menu.setNeedsDisplay() }
    for i in buttons where i >= 0 && i < 16 { pressed.buttons[i] = 0 }
    dpadDirections.subtract(buttons)
    dpad?.setNeedsDisplay()
    for i in buttons where i < 12 { redraw(button: i) }
  }
  func showPressed(_ buttons: [Int]) {
    if buttons.contains(16) { menuDown = true; menu.setNeedsDisplay() }
    for i in buttons where i >= 0 && i < 16 { pressed.buttons[i] = 1 }
    dpadDirections = Set(buttons.filter { (12...15).contains($0) })
    dpad?.setNeedsDisplay()
    for i in buttons where i < 12 {
      redraw(button: i)
      burst(button: i)
      pixelBurst(button: i)
    }
    for d in buttons where (12...15).contains(d) { pixelBurst(dpad: d) }
  }
  func reset() {
    let hadExtras = !heldExtras.isEmpty
    heldExtras = []; extraPulses = [:]; partCrosses = [:]; partDrawn = [:]
    partLayers.values.forEach { $0.setNeedsDisplay() }
    touches.removeAll()
    pulses.removeAll(); lastTap.removeAll()
    dpadDirections = []
    stickValues = [.zero, .zero]
    menuDown = false
    if languageDown { languageDown = false; languagePart?.setNeedsDisplay() }
    if proDown || websiteDown || shareDown {
      proDown = false; websiteDown = false; shareDown = false
      proPart?.setNeedsDisplay(); websitePart?.setNeedsDisplay(); sharePart?.setNeedsDisplay()
    }
    pressed = Controls()
    (shoulders + triggers + faces.compactMap { $0 } + [dpad].compactMap { $0 } + sticks.compactMap { $0 } + [select, start, menu]).forEach { $0.setNeedsDisplay() }
    onInput?(Controls())
    if hadExtras { onParts?([]) }
  }
  private final class AccessibleButton: UIAccessibilityElement {
    var action: (() -> Void)?
    override func accessibilityActivate() -> Bool { guard let action else { return false }; action(); return true }
  }
  private func accessiblePress(_ index: Int) {
    pulses[index] = CACurrentMediaTime()+0.1
    update(at:ProcessInfo.processInfo.systemUptime*1000)
    DispatchQueue.main.asyncAfter(deadline:.now()+0.11) { [weak self] in self?.update() }
  }
  private func buildAccessibility() {
    var elements = [UIAccessibilityElement]()
    // In the menu the buttons work the menu: the game's names for them are neither printed nor spoken.
    let captions = layout.kind == .console ? [:] : self.captions
    for position in 0..<4 {
      guard let c = layout.facePositions[position] else { continue }
      let r = layout.faceButtonRadius, e = AccessibleButton(accessibilityContainer: self)
      let id = CompactPad.faceIDs[position]
      let own = faceLegend(position), caption = captions[id].flatMap { $0.caseInsensitiveCompare(own.name) == .orderedSame ? nil : $0 }
      // "Button A", or the shape's own name ("Cross"), then what the game calls it. In the menu
      // the two keys are OK and Back.
      e.accessibilityLabel = menuIcon(position)?.shownName ?? own.spokenName + (caption.map { ", " + $0 } ?? "")
      e.action = { [weak self] in self?.accessiblePress([3,1,0,2][position]) }
      e.accessibilityIdentifier = ["face.north", "face.east", "face.south", "face.west"][position]
      e.accessibilityFrameInContainerSpace = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2).applying(mapping)
      e.accessibilityTraits = .button
      elements.append(e)
    }
    if dpad != nil {
      for (i,pair) in zip(["up","down","left","right"],layout.dpadHits).enumerated() {
        let (name,rect) = pair, e = AccessibleButton(accessibilityContainer: self)
        e.accessibilityLabel = Self.dpadName(name, side: nil) + (captions["dpad"].map { ", "+$0 } ?? "")
        e.action = { [weak self] in self?.accessiblePress(12+i) }
        e.accessibilityIdentifier = "dpad." + name
        e.accessibilityFrameInContainerSpace = rect.applying(mapping)
        e.accessibilityTraits = .button
        elements.append(e)
      }
    }
    for c in layout.parts?.controls ?? [] {
      switch c.kind {
      case .button:
        let e = AccessibleButton(accessibilityContainer: self), own = partLegend(c)
        // Its printed name ("Button C", "Cross"), else what the part is ("Nine buttons 7"); then what the game calls it.
        let name = own.name.isEmpty ? tr(PartsChoice.partNames[c.control.part] ?? "Button") + " \(c.control.slot)" : own.spokenName
        e.accessibilityLabel = name + (captions[c.target].map { ", " + $0 } ?? "")
        e.accessibilityIdentifier = c.target
        e.accessibilityFrameInContainerSpace = CGRect(x: c.center.x - c.cap, y: c.center.y - c.cap, width: c.cap * 2, height: c.cap * 2).applying(mapping)
        e.accessibilityTraits = .button
        let target = c.target, extra = StandardControls.index(c.control.sends) == nil
        e.action = { [weak self] in
          guard let self else { return }
          if !extra, let i = StandardControls.index(target) { return accessiblePress(i) }
          extraPulses[c.id] = CACurrentMediaTime() + 0.1
          update(at: ProcessInfo.processInfo.systemUptime * 1000)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { [weak self] in self?.update() }
        }
        elements.append(e)
      case .dpad:
        let side: String? = c.target == "dpad" ? nil : c.control.side == "left" ? "left" : "right"
        for d in c.directions {
          let e = AccessibleButton(accessibilityContainer: self), name = String(d.id.split(separator: ".").last ?? "")
          e.accessibilityLabel = Self.dpadName(name, side: side) + (captions[c.target].map { ", " + $0 } ?? "")
          e.accessibilityIdentifier = d.id
          e.accessibilityFrameInContainerSpace = CGRect(x: d.center.x - d.size / 2, y: d.center.y - d.size / 2, width: d.size, height: d.size).applying(mapping)
          e.accessibilityTraits = .button
          let button = d.button, steers = c.control.sends == "stick.right"
          if !steers { e.action = { [weak self] in self?.accessiblePress(button) } }
          elements.append(e)
        }
      case .stick:
        let e = UIAccessibilityElement(accessibilityContainer: self), id = c.target
        e.accessibilityLabel = captions[id] ?? (id == "stick.left" ? tr("Left stick") : tr("Right stick"))
        e.accessibilityIdentifier = id; e.accessibilityTraits = .allowsDirectInteraction
        e.accessibilityFrameInContainerSpace = CGRect(x: c.center.x - c.radius!, y: c.center.y - c.radius!, width: c.radius! * 2, height: c.radius! * 2).applying(mapping)
        elements.append(e)
      }
    }
    if layout.hasMenuKey {
      let m = AccessibleButton(accessibilityContainer: self)
      m.action = { [weak self] in self?.onMenu?() }
      m.accessibilityLabel = tr("Menu")
      m.accessibilityIdentifier = "Controller options"
      m.accessibilityFrameInContainerSpace = layout.menuHit(16).applying(mapping)
      m.accessibilityTraits = .button
      elements.append(m)
    }
    if let c = layout.languageKey {
      let button = AccessibleButton(accessibilityContainer: self)
      button.action = { [weak self] in self?.onLanguage?() }
      button.accessibilityLabel = tr("Language")
      button.accessibilityValue = L10n.nativeName(L10n.tag)
      button.accessibilityIdentifier = "language"
      button.accessibilityTraits = .button
      button.accessibilityFrameInContainerSpace = linkBox(c, layout.languageSize).insetBy(dx: -5, dy: -8).applying(mapping)
      elements.insert(button, at: 0)
    }
    if let c = layout.proKey {
      let pro = AccessibleButton(accessibilityContainer: self)
      pro.action = { [weak self] in self?.onPro?() }
      pro.accessibilityLabel = Purchases.shared.available ? tr("Pro is active") : tr("Get Pro")
      pro.accessibilityIdentifier = "get-pro"
      pro.accessibilityFrameInContainerSpace = CGRect(x: c.x - layout.proSize.width / 2, y: c.y - layout.proSize.height / 2, width: layout.proSize.width, height: layout.proSize.height).applying(mapping)
      pro.accessibilityTraits = .button
      elements.insert(pro, at: 0)
    }
    for (i, (c, size, id, label)) in [(layout.websiteKey, layout.websiteSize, "website-app", tr("Website and app")), (layout.shareKey, layout.shareSize, "share-link", tr("Share the app link"))].enumerated() {
      guard let c else { continue }
      let key = AccessibleButton(accessibilityContainer: self)
      key.action = { [weak self] in guard let self else { return }; if i == 0 { onWebsite?() } else { onShare?(self) } }
      key.accessibilityLabel = label; key.accessibilityIdentifier = id
      key.accessibilityFrameInContainerSpace = linkBox(c, size).applying(mapping)
      key.accessibilityTraits = .button
      elements.insert(key, at: min(elements.count, (layout.proKey == nil ? 0 : 1) + i))
    }
    if let box = layout.contactBox {
      let mail = AccessibleButton(accessibilityContainer: self)
      mail.action = { [weak self] in self?.onContact?() }
      mail.accessibilityLabel = tr("Email {0}.", ProblemReport.recipient)
      mail.accessibilityIdentifier = "console-contact"
      mail.accessibilityFrameInContainerSpace = box.applying(mapping)
      mail.accessibilityTraits = .button
      elements.append(mail)
    }
    for (i,c) in [layout.leftStick,layout.rightStick].enumerated() { if let c {
      let e = UIAccessibilityElement(accessibilityContainer:self), id = i == 0 ? "stick.left" : "stick.right"
      e.accessibilityLabel = captions[id] ?? (i == 0 ? tr("Left stick") : tr("Right stick"))
      e.accessibilityIdentifier = id; e.accessibilityTraits = .allowsDirectInteraction
      e.accessibilityFrameInContainerSpace = CGRect(x:c.x-layout.stickWell,y:c.y-layout.stickWell,width:layout.stickWell*2,height:layout.stickWell*2).applying(mapping)
      elements.append(e)
    } }
    if layout.hasStart {
      let e = AccessibleButton(accessibilityContainer:self)
      e.action = { [weak self] in self?.accessiblePress(9) }
      e.accessibilityLabel = scansOnSelect && layout.kind != .console ? tr("Enter code") : tr("Start") + (captions["menu.start"].map { ", " + $0 } ?? "")
      e.accessibilityIdentifier = "menu.start"; e.accessibilityTraits = .button
      e.accessibilityFrameInContainerSpace = layout.menuHit(9).applying(mapping); elements.append(e)
    }
    if layout.hasSelect {
      let e = AccessibleButton(accessibilityContainer:self)
      e.accessibilityLabel = disconnects ? tr("Disconnect") : scansOnSelect ? tr("Scan QR code") : tr("Select")+(captions["menu.select"].map { ", "+$0 } ?? "")
      e.accessibilityIdentifier = "menu.select"; e.accessibilityTraits = .button
      e.accessibilityFrameInContainerSpace = layout.menuHit(8).applying(mapping)
      e.action = { [weak self] in self?.accessiblePress(8) }; elements.append(e)
    }
    if layout.kind != .compact && layout.kind != .console && layout.parts?.shoulderRow != "none" {
      for (i,id) in ["shoulder.left","shoulder.right","trigger.left","trigger.right"].enumerated() where i < 2 || layout.triggers {
        let left = i%2 == 0, trigger = i >= 2, e = AccessibleButton(accessibilityContainer:self)
        e.accessibilityLabel = (trigger ? (left ? "L2" : "R2") : (left ? "L" : "R"))+(captions[id].map { ", "+$0 } ?? "")
        e.accessibilityIdentifier = id; e.accessibilityTraits = .button
        e.accessibilityFrameInContainerSpace = layout.shoulderPath(left:left,trigger:trigger).boundingBoxOfPath.applying(mapping)
        e.action = { [weak self] in self?.accessiblePress(4+i) }; elements.append(e)
      }
    }
    accessibilityElements = elements + [screen]
  }
}

extension Array {
  subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
