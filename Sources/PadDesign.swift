import UIKit
import CoreText

/// The screen a drawn controller fills, in design units. The drawing covers all of it, edge to
/// edge; controls keep clear of the sides (the Dynamic Island or notch, which the safe area
/// marks) and of the home bar at the bottom.
struct ScreenFit: Equatable {
  var size = CGSize(width: 1000, height: 450)
  /// Design units per point is 1 / scale.
  var scale: CGFloat = 1
  /// Room the controls leave at the left and right edges, and at the bottom.
  var side: CGFloat = 12, bottom: CGFloat = 8
  var top: CGFloat = 0
  /// The Dynamic Island in design units, on iPhones that have one (nil everywhere else).
  var island: CGRect?
  /// Corner radius of the screen itself, in design units (0 on screens with square corners).
  var corner: CGFloat = 0
  /// A phone screen that is nearly square: the opened iPhone Duo's inner display (2853 x 2007)
  /// and its outer one. Ordinary iPhones are 16:9 or longer; iPads are not phones.
  var squarePhone = false
  /// How far (points) the design canvas sits below the view's top: 0 when it fills the view, and
  /// on a screen squarer than the fit's smallest aspect, half the glass left over (it is centred).
  var offset: CGFloat = 0
  @MainActor static func isSquarePhone(_ size: CGSize, idiom given: UIUserInterfaceIdiom? = nil) -> Bool {
    let idiom = given ?? UIDevice.current.userInterfaceIdiom
    return idiom == .phone && min(size.width, size.height) > 1 && max(size.width, size.height) / min(size.width, size.height) < 1.6
  }
  /// A gamepad keeps a real pad's proportions (Kaan, 11 November 2026): on a screen squarer than
  /// 16:9 (an iPad, the opened Duo) its canvas stays 16:9, fills the width and sits centred, the
  /// glass above and below it empty, instead of stretching the grips to the screen's height.
  /// Phones fill their screen as before. The SDK's PAD_MIN_ASPECT.
  static let padMinAspect: CGFloat = 16 / 9

  /// The design size that fills `view`: `height` units tall, never narrower than `minWidth` (a
  /// squarer screen such as an iPhone SE gets a taller canvas instead). With `minAspect`, a view
  /// squarer than that gets a canvas of that shape across its full width, centred (`offset`).
  static func fitting(_ view: UIView, height: CGFloat, minWidth: CGFloat = 940, minAspect: CGFloat = 0) -> ScreenFit {
    let b = view.bounds.size
    guard b.width > 1, b.height > 1 else { return ScreenFit(size: CGSize(width: max(minWidth, height * 2.2), height: height)) }
    let centred = b.width / b.height < minAspect, aspect = max(b.width / b.height, minAspect)
    let width = max(minWidth, height * aspect)
    var fit = ScreenFit(size: CGSize(width: width, height: width / aspect))
    fit.scale = centred ? b.width / fit.size.width : b.height / fit.size.height
    fit.offset = centred ? (b.height - fit.size.height * fit.scale) / 2 : 0
    let insets = view.safeAreaInsets, k = 1 / fit.scale
    let island = Island.rect(in: view)
    // Controls clear the island itself (plus a little air) rather than the whole safe area, so
    // they sit closer to the edges where the thumbs are; on other phones the safe area decides.
    // The closed iPhone Duo has a round camera in one corner instead, up to 66 pt from the edge. What
    // reaches into the corners (the wheel, the flight stick, a menu) starts beside it; the gamepad's
    // round grips leave the corner empty, so it keeps its size.
    let cornerCamera = island != nil && minAspect == 0 && b.height < 500 && b.width / b.height < 1.6
    let sidePoints = cornerCamera ? 70 : island.map { $0.minX < b.width / 2 ? $0.maxX + 10 : b.width - $0.minX + 10 } ?? max(insets.left, insets.right)
    fit.side = max(12, sidePoints * k)
    // A centred canvas leaves the home bar (and the status bar) in the empty glass around it.
    fit.bottom = max(8, max(0, insets.bottom - fit.offset) * k)
    fit.top = max(0, insets.top - fit.offset) * k
    fit.island = island.map { CGRect(x: $0.minX * k, y: ($0.minY - fit.offset) * k, width: $0.width * k, height: $0.height * k) }
    fit.corner = (insets.bottom > 0 || insets.left > 0 || insets.right > 0) ? 52 * k : 0
    return fit
  }
}

/// The Dynamic Island on iPhones that have one. In landscape it sits at the middle of the edge
/// that was the top of the phone; iPhones with the island report a side safe area of 59 pt or
/// more there, notched ones less, so the notch never gets the island's shape.
enum Island {
  static func rect(in view: UIView) -> CGRect? {
    guard UIDevice.current.userInterfaceIdiom == .phone, let window = view.window, let scene = window.windowScene else { return nil }
    var orientation = scene.effectiveGeometry.interfaceOrientation
    let insets = window.safeAreaInsets, w = window.bounds
    // Mid-rotation the scene can still report portrait while the window is already landscape:
    // assume the usual landscape until the rotation settles and the controller lays out again.
    if !orientation.isLandscape && w.width > w.height { orientation = .landscapeRight }
    guard orientation.isLandscape, w.width > w.height, max(insets.left, insets.right) >= 56 else { return nil }
    // 126 x 37 pt, 11 pt in from the edge, in window coordinates; then into this view's.
    let size = CGSize(width: 37, height: 126), gap: CGFloat = 11
    let x = orientation == .landscapeRight ? gap : w.width - gap - size.width
    let r = CGRect(x: x, y: w.midY - size.height / 2, width: size.width, height: size.height)
    return view.convert(r, from: window)
  }
}

/// Geometry of the drawn controller, in design units. The controller is a whole piece of
/// hardware inside the screen: its outline stays within `bounds` (clear of the island, the
/// screen's corners and the home bar), with black around it. Two grips hold the D-pad and the
/// face buttons near the sides where the thumbs are; the top dips gently between the shoulders
/// and the bottom arches gently between the grips. L and R peek over the grips. On a screen
/// squarer than 16:9 the pad keeps a 16:9 canvas, centred. Everything on screen is drawn from these
/// numbers: no bitmaps. The browser controller (SDK `gamepad-layout.mjs`) uses the same numbers.
struct CompactPad: Equatable {
  static let faceIDs = ["face.north", "face.east", "face.south", "face.west"]
  var move = "stick"
  var labels: [String: String] = [:]
  var start = false
  /// The pad without its names.
  var controls: CompactPad { CompactPad(move: move, labels: labels.mapValues { _ in "" }, start: start) }
  static func of(_ view: [String: Any]) -> CompactPad? {
    guard view["layout"] as? String == "compact", let buttons = view["buttons"] as? [[String: Any]],
      (1...4).contains(buttons.count) else { return nil }
    var labels: [String: String] = [:]
    for button in buttons {
      guard let id = button["id"] as? String, faceIDs.contains(id), labels[id] == nil else { return nil }
      labels[id] = SurfaceModel.string(button["label"], 12)
    }
    return CompactPad(move: view["move"] as? String == "dpad" ? "dpad" : "stick", labels: labels, start: view["start"] as? Bool == true)
  }
}

struct PadLayout: Equatable {
  /// classic and complete are the playing pads; console is the big-screen shape the controller
  /// takes while a menu is open.
  enum Kind: Equatable { case classic, complete, console, compact, practice }
  /// Where L2 and R2 sit on the dual-stick pad: inside the shell beside the screen (the default,
  /// hard to press by accident), along the top edge next to L and R, or not at all.
  enum Triggers: String, CaseIterable { case inner, stacked, off
    var title: String { ["inner": "Beside the screen", "stacked": "Above the shoulders", "off": "Hidden"][rawValue] ?? "Inner" }
    /// The title on screen (`title` stays English: it names the setting's option in reports).
    var shownTitle: String { tr(title) }
    static var saved: Triggers {
      get { Triggers(rawValue: UserDefaults.standard.string(forKey: "controller.triggers") ?? "") ?? .inner }
      set { UserDefaults.standard.set(newValue.rawValue, forKey: "controller.triggers") }
    }
  }
  /// One grip of the outline: its top (where the shoulder sits), the point where it touches the
  /// safe side edge, and the point where it touches the bottom edge. The outline runs through all
  /// three with tangent curves, so a grip is shaped without scaling any control.
  struct Grip: Equatable { var peak: CGPoint, side: CGPoint, base: CGPoint }
  /// Plastic left between a control's recess and the outline.
  static let plasticClearance: CGFloat = 6
  var kind: Kind
  var screen: ScreenFit
  var size: CGSize { screen.size }
  var dpad: CGPoint, dpadArm: CGFloat, dpadRecess: CGFloat
  var face: CGPoint, faceSpread: CGFloat, faceRadius: CGFloat, faceDish: CGFloat
  var twoButtons: Bool
  var twoButtonOffsets = CGSize(width:62,height:40)
  /// How far the top and the bottom key stand from the middle. nil: as far as the two at the sides.
  /// More makes a tall diamond for a narrow place, and its dish an oval.
  var faceRise: CGFloat?
  var faceDishBox: CGRect {
    let up = faceDish + (faceRise.map { $0 - faceSpread } ?? 0)
    return CGRect(x: face.x - faceDish, y: face.y - up, width: faceDish * 2, height: up * 2)
  }
  var leftStick: CGPoint?, rightStick: CGPoint?, stickWell: CGFloat, stickCap: CGFloat
  var lcd: CGRect
  var brand: CGPoint, brandSize: CGFloat
  var select: CGPoint, start: CGPoint, menu: CGPoint
  var triggers: Bool
  var triggerStyle = Triggers.inner
  /// The silhouette (playing pads): the left and right grips, the bridge's dip between the
  /// shoulders and the waist between the grips.
  var grips: [Grip] = []
  var topDip: CGFloat = 0, waist: CGFloat = 0
  /// The menu console's corner radius.
  var bodyRadius: CGFloat = 84
  var portraitConsole = false
  /// The menu console while a game's own list is on it: no SELECT, no keys of the app's own menu, and
  /// the small round key is the phone's MENU.
  var gameConsole = false
  /// The menu console has no MENU key of its own (B is its way back), except under a game's list.
  var hasMenuKey: Bool { kind != .console || gameConsole }
  /// The menu console's dedicated Get Pro key (nil on the playing pads).
  var proKey: CGPoint?
  var languageKey: CGPoint?
  var languageSize: CGSize {
    // Display Zoom can leave room only between Select and Start. Use a globe and the
    // language code there, while the Language row remains available in the list.
    if portraitConsole && proKey == nil { return CGSize(width: min(112, max(66, size.width - 244)), height: 36) }
    return websiteSize
  }
  /// The menu console's WEBSITE / APP key (teal: opens controller.plus) and the SHARE key
  /// beside it, in their own row.
  var websiteKey: CGPoint?, shareKey: CGPoint?
  /// The menu console's printed contact address, centred under the screen in a strip of its own
  /// (nil on the playing pads). Tapping it writes to that address.
  var contact: CGPoint?, contactHeight: CGFloat = 0
  static let contactRoom: CGFloat = 22, contactSize: CGFloat = 14
  /// The printed address's width at its size.
  static let contactWidth = Paint.glyphs(ProblemReport.recipient, font: Paint.rounded(contactSize, .bold), center: .zero, tracking: 0.3).boundingBoxOfPath.width
  /// Where a tap on the printed address lands: the words and a margin, the strip's height.
  var contactBox: CGRect? {
    contact.map { let w = min(lcd.width, Self.contactWidth + 32); return CGRect(x: $0.x - w / 2, y: $0.y - contactHeight / 2, width: w, height: contactHeight) }
  }
  var websiteSize: CGSize { CGSize(width: 112, height: 36) }
  var shareSize: CGSize { CGSize(width: 56, height: 36) }
  /// The row's two key centres, centred on `x`: wells 7 units wider each side, 4 units apart.
  static func linkRow(centre x: CGFloat, y: CGFloat) -> (website: CGPoint, share: CGPoint) {
    let left = x - (126 + 4 + 70) / 2
    return (CGPoint(x: left + 63, y: y), CGPoint(x: left + 126 + 4 + 35, y: y))
  }
  var compact: CompactPad?
  var proSize: CGSize { CGSize(width: 136, height: 44) }
  /// A controller built from parts (GamepadParts.swift): its controls are the parts' own, the
  /// built-in slots (D-pad, face buttons, sticks) stay empty, and the middle comes from it too.
  var parts: PartsGeometry?
  /// Its touch targets in hit order, made once per layout.
  var partTargets: [PartsTarget] = []

  /// Where hardware may go: the screen less an 8-unit margin, the island's side reservation and
  /// the home bar.
  var bounds: CGRect {
    if let b = parts?.bounds { return CGRect(x: b.left, y: b.top, width: b.right - b.left, height: b.bottom - b.top) }
    let side = max(8, screen.side), bottom = max(8, screen.bottom)
    if kind == .compact { return CGRect(x: side, y: dpad.y - 204, width: size.width - side * 2, height: 408) }
    let top = portraitConsole ? max(8,screen.top+6) : 8
    return CGRect(x: side, y: top, width: size.width - side * 2, height: size.height - bottom - top)
  }
  /// Whether the pad has a D-pad (the stick pad puts its stick where the D-pad would be).
  var hasDpad: Bool { parts == nil && (leftStick == nil || kind == .complete) }
  var hasShoulders: Bool { ![.console, .compact, .practice].contains(kind) && parts?.shoulderRow != "none" }

  static func compact(_ config: CompactPad, screen s: ScreenFit) -> PadLayout {
    let g = ControllerGeometry.compact(width: s.size.width, height: s.size.height, side: s.side, bottom: s.bottom,
      positions: CompactPad.faceIDs.indices.filter { config.labels[CompactPad.faceIDs[$0]] != nil })
    return PadLayout(kind: .compact, screen: s, dpad: g.move, dpadArm: 100, dpadRecess: 126,
      face: g.face, faceSpread: 96, faceRadius: g.radius, faceDish: 160, twoButtons: false,
      leftStick: config.move == "dpad" ? nil : g.move, rightStick: nil, stickWell: 126, stickCap: 74,
      lcd: g.lcd, brand: CGPoint(x: s.size.width / 2, y: g.move.y - 146), brandSize: 23,
      select: .zero, start: CGPoint(x: s.size.width / 2 + 55, y: g.move.y + 114),
      menu: CGPoint(x: s.size.width / 2 - (config.start ? 44 : 0), y: g.move.y + 110), triggers: false, compact: config)
  }
  var hasSelect: Bool { parts.map { $0.select != nil } ?? (kind != .compact && !gameConsole) }
  var hasStart: Bool { parts.map { $0.start != nil } ?? (kind != .compact || compact?.start == true) }

  /// The screen and the hardware's room, as the parts layout takes them.
  static func partsScreen(_ s: ScreenFit) -> PartsScreen {
    let side = max(8, s.side), bottom = max(8, s.bottom)
    return PartsScreen(width: s.size.width, height: s.size.height, scale: s.scale, side: s.side, bottom: s.bottom,
      bounds: (side, 8, s.size.width - side, s.size.height - bottom))
  }
  /// A controller built from parts, on the grip or the compact body. A built-in combination
  /// without names or colours of its own is today's layout (nil here: the caller makes that).
  static func parts(_ choice: PartsChoice, compactBody: Bool, start: Bool, triggers: Triggers = .saved, screen s: ScreenFit) -> PadLayout? {
    let style = triggers == .stacked ? "stacked" : triggers == .off ? "off" : "inner"
    var builtIn: BuiltInNumbers?
    if !compactBody, let named = choice.namedLayout {
      guard choice.names != nil || choice.colors != nil else { return nil }
      let l = make(complete: named == "full", twoButtons: named == "two", analog: named == "stick", triggers: triggers, screen: s)
      builtIn = BuiltInNumbers(kind: l.kind == .complete ? "complete" : "classic", twoButtons: l.twoButtons,
        dpad: l.dpad, recess: l.dpadRecess, arm: l.dpadArm, face: l.face, dish: l.faceDish, faceRadius: l.faceButtonRadius, spread: l.faceSpread,
        faces: l.facePositions, leftStick: l.leftStick, rightStick: l.rightStick, well: l.stickWell, cap: l.stickCap,
        lcd: PartsBox(x: l.lcd.minX, y: l.lcd.minY, w: l.lcd.width, h: l.lcd.height), brand: l.brand, brandSize: l.brandSize,
        select: l.select, start: l.start, menu: l.menu, menuRadius: l.menuRadius, pillLength: l.pillLength, pillThickness: l.pillThickness,
        grips: l.grips.map { PartsGeometry.Grip(peak: $0.peak, side: $0.side, base: $0.base) }, topDip: l.topDip, waist: l.waist,
        triggers: l.triggers, triggerStyle: l.triggerStyle.rawValue,
        innerTriggers: l.triggers && l.triggerStyle == .inner ? [l.innerTrigger(left: true).center, l.innerTrigger(left: false).center] : nil)
    }
    guard let g = PartsGeometry.layout(choice, screen: partsScreen(s), triggerStyle: style, compact: compactBody, start: start, builtIn: builtIn) else { return nil }
    let w = s.size.width
    var l = PadLayout(kind: g.kind == .compact ? .compact : g.kind == .complete ? .complete : .classic, screen: s,
      dpad: CGPoint(x: w / 2, y: compactBody ? (g.bounds.top + g.bounds.bottom) / 2 : 0), dpadArm: 0, dpadRecess: 0,
      face: .zero, faceSpread: 0, faceRadius: 0, faceDish: 0, twoButtons: false,
      leftStick: nil, rightStick: nil, stickWell: 0, stickCap: 0,
      lcd: g.lcd.cg, brand: g.brand, brandSize: g.brandSize,
      select: g.select ?? .zero, start: g.start ?? .zero, menu: g.menu, triggers: g.triggers)
    l.triggerStyle = g.triggerStyle == "inner" ? .inner : .stacked
    l.grips = g.grips.map { Grip(peak: $0.peak, side: $0.side, base: $0.base) }
    l.topDip = g.topDip; l.waist = g.waist
    l.parts = g
    l.partTargets = g.targets()
    if g.nameGap != PadLayout.centreNameGap(l.kind) { l.closedNameGap = g.nameGap }
    return l
  }
  /// The part control that holds the element `index` of a parts layout, by its id.
  func partControl(_ id: String) -> PlacedPartControl? { parts?.controls.first { $0.id == id } }

  static func make(complete: Bool, twoButtons: Bool, analog: Bool, triggers: Triggers = .saved, screen s: ScreenFit = ScreenFit()) -> PadLayout {
    let w = s.size.width, h = s.size.height, edge = s.side + 10, floor = h - s.bottom
    var l: PadLayout
    if complete {
      // Sticks and face buttons in the upper row by the edges, D-pad and right stick lower and
      // inward, the screen and SELECT / MENU / START between them. The lower row clears the
      // bottom edge; the screen cluster sits a little higher, so START's name stays clear of
      // the right stick's well on narrow (safe-area) screens.
      let top = max(202, h * 0.45), low = min(floor - 90, top + 160)
      let left = CGPoint(x: edge + 84 + 4, y: top), face = CGPoint(x: w - edge - 132 - 4, y: top)
      // 9 units above the sticks' row and 93 tall, as in the SDK: a clear gap under the screen.
      let lcd = CGRect(x: w / 2 - 80, y: top - 93, width: 160, height: 93)
      l = PadLayout(
        kind: .complete, screen: s,
        dpad: CGPoint(x: left.x + 160, y: low), dpadArm: 62, dpadRecess: 80,
        face: face, faceSpread: 84, faceRadius: 42, faceDish: 132, twoButtons: false,
        leftStick: left, rightStick: CGPoint(x: face.x - 174, y: low), stickWell: 84, stickCap: 52,
        lcd: lcd, brand: CGPoint(x: w / 2, y: lcd.minY - 22), brandSize: 21,
        // SELECT and START larger and further apart, MENU between them (the SDK's numbers).
        select: CGPoint(x: w / 2 - 59, y: lcd.maxY + 28), start: CGPoint(x: w / 2 + 59, y: lcd.maxY + 28), menu: CGPoint(x: w / 2, y: lcd.maxY + 29),
        triggers: triggers != .off)
      l.triggerStyle = triggers
      // SELECT, MENU and START find their spot on this screen (the SDK's placeCenterKeys).
      l.placeCenterKeys(cx: w / 2, screenBottom: lcd.maxY)
    } else {
      let cy = min(floor - 152, max(250, h * 0.56))
      var dpad = CGPoint(x: edge + 140, y: cy), face = CGPoint(x: w - edge - 150, y: cy)
      // The screen takes the room between the two clusters.
      let room = (face.x - 164) - (dpad.x + 154)
      let lw = min(236, room), lh = min(160, lw * 0.68)
      let lcd = CGRect(x: w / 2 - lw / 2, y: max(98, h * 0.43 - lh / 2), width: lw, height: lh)
      var select = CGPoint(x: w / 2 - 70, y: lcd.maxY + 44), start = CGPoint(x: w / 2 + 70, y: lcd.maxY + 44)
      // On a narrow canvas SELECT and START close in under the smaller screen, and below 180
      // units the clusters move 4 units out, so the keys keep their sizes.
      if lw < 200 {
        let shift = min(15, (200 - lw) / 2)
        select.x += shift; start.x -= shift
        if lw < 180 { dpad.x -= 4; face.x += 4 }
      }
      l = PadLayout(
        kind: .classic, screen: s,
        dpad: dpad, dpadArm: 112, dpadRecess: 140,
        face: face, faceSpread: 92, faceRadius: 46, faceDish: 150, twoButtons: twoButtons,
        leftStick: analog ? dpad : nil, rightStick: nil, stickWell: 122, stickCap: 74,
        lcd: lcd, brand: CGPoint(x: w / 2, y: lcd.minY - 26), brandSize: 26,
        select: select, start: start, menu: CGPoint(x: w / 2, y: lcd.maxY + 38),
        triggers: false)
    }
    l.shapeShell()
    return l
  }

  /// The menu shape: a big screen in the middle, the D-pad on the left and A / B on the right,
  /// so settings are large and still driven by the controller's own buttons.
  /// `game`: a game's own list is on it. It has only the keys that list uses, and more glass.
  static func console(screen s: ScreenFit = ScreenFit(), portrait: Bool = false, game: Bool = false) -> PadLayout {
    let w = s.size.width, h = s.size.height, edge = s.side + 10, floor = h - s.bottom
    if portrait {
      let top = max(12,s.top+12)
      // Under the screen: Get Pro in a row of its own, then WEBSITE / APP and SHARE. The screen
      // gives up those rows' height; the D-pad, A/B and the bottom keys stay put. Only while the
      // screen keeps 200 units (a 320-point Display Zoom phone keeps its taller screen; both are
      // rows of the settings list too).
      let wells = floor-196, links = wells-10-24, row = links-24-4-28
      let keys = row-28-10-top-28 >= 200
      var l = PadLayout(kind:.console,screen:s,
        dpad:CGPoint(x:edge+54,y:floor-136),dpadArm:42,dpadRecess:58,
        face:CGPoint(x:w-edge-62,y:floor-136),faceSpread:30,faceRadius:23,faceDish:60,twoButtons:true,
        leftStick:nil,rightStick:nil,stickWell:0,stickCap:0,
        lcd:CGRect(x:edge,y:top+28,width:w-2*edge,height:keys ? row-28-10-top-28 : floor-220-top-28),
        brand:CGPoint(x:w/2,y:top+10),brandSize:11,
        select:CGPoint(x:70,y:floor-50),start:CGPoint(x:w-70,y:floor-50),
        menu:CGPoint(x:w/2,y:floor-50),triggers:false)
      l.twoButtonOffsets = CGSize(width:30,height:22); l.bodyRadius = 28; l.portraitConsole = true
      // The printed contact address: the screen gives up a strip at its foot for it, or, where
      // the screen is already at its 200 units, it sits in the plastic above the D-pad's row.
      if keys {
        l.lcd.size.height -= contactRoom
        l.contact = CGPoint(x: l.lcd.midX, y: l.lcd.maxY + 16); l.contactHeight = 28
      } else {
        l.contact = CGPoint(x: l.lcd.midX, y: (l.lcd.maxY + l.dpad.y - l.dpadRecess) / 2); l.contactHeight = 22
      }
      if keys {
        l.proKey = CGPoint(x:w/2+66,y:row)
        l.languageKey = CGPoint(x:w/2-78,y:row)
        (l.websiteKey, l.shareKey) = { let r = PadLayout.linkRow(centre: w/2, y: links); return (r.website, r.share) }()
      }
      if !keys { l.languageKey = CGPoint(x: l.menu.x, y: l.menu.y + 5) }
      return l
    }
    let cy = h * 0.5 + 10
    let dpad = CGPoint(x: edge + 104, y: cy), face = CGPoint(x: w - edge - 116, y: cy)
    let lcd = CGRect(x: dpad.x + 100 + 18, y: 20, width: (face.x - 112 - 18) - (dpad.x + 100 + 18), height: floor - 16 - 20 - contactRoom)
    var l = PadLayout(
      kind: .console, screen: s,
      dpad: dpad, dpadArm: 76, dpadRecess: 100,
      face: face, faceSpread: 62, faceRadius: 42, faceDish: 112, twoButtons: true,
      leftStick: nil, rightStick: nil, stickWell: 0, stickCap: 0,
      lcd: lcd, brand: CGPoint(x: dpad.x, y: cy - 100 - 44), brandSize: 20,
      select: CGPoint(x: dpad.x, y: min(floor - 34, cy + 100 + 40)), start: CGPoint(x: face.x, y: min(floor - 34, cy + 112 + 30)), menu: CGPoint(x: face.x, y: cy - 112 - 40),
      triggers: false)
    // A and B's paired recess reaches past their circular dish: their column (with MENU and
    // START) and the screen move 6 units left (the screen keeps its size), leaving plastic at
    // the right edge.
    l.face.x -= 6
    l.lcd.origin.x -= 6
    l.menu.x -= 6
    l.start.x -= 6
    if game {
      l.gameConsole = true
      l.lcd.size.height += contactRoom
      return l
    }
    // The contact address is printed on the plastic between the screen and the console's edge.
    l.contact = CGPoint(x: l.lcd.midX, y: (l.lcd.maxY + floor) / 2); l.contactHeight = floor - l.lcd.maxY - 4
    // Language is always in the left column. Pro takes the duplicate Back position.
    let language = CGPoint(x: dpad.x, y: max(44, l.brand.y - 44))
    l.languageKey = language
    (l.websiteKey, l.shareKey) = PadLayout.linkRow(centre: language.x, y: language.y + 56)
    l.brand = CGPoint(x: l.menu.x, y: l.menu.y - l.menuRadius - 22)
    l.proKey = l.menu
    return l
  }

  /// How far the edges between the grips curve inward, as a share of the span between the grips'
  /// peaks (top) and between their bases (bottom), and at most how many units: a mild, natural
  /// arc like a real pad's, the same on every layout (Kaan, 11 November 2026: never a deep dip or
  /// a pinched waist). At most a third of the old 14-unit dip and a quarter of the old 62-unit
  /// waist. The SDK's TOP_DIP, WAIST_RISE, MOST_DIP and MOST_RISE.
  static let topDipShare: CGFloat = 0.007, waistRiseShare: CGFloat = 0.024, mostDip: CGFloat = 4.5, mostRise: CGFloat = 15
  /// The bounded shell: each grip's peak, side and base, the bridge's gentle dip and the waist's
  /// gentle arch. The waist drops (only it) until the lower wells keep their plastic border on
  /// narrow screens.
  private mutating func shapeShell() {
    let b = bounds, full = kind == .complete, top: CGFloat = full ? 58 : 64
    let leftRow = full ? (leftStick ?? dpad) : dpad
    grips = [
      Grip(peak: CGPoint(x: full ? leftRow.x + 42 : dpad.x, y: top), side: CGPoint(x: b.minX, y: leftRow.y), base: CGPoint(x: dpad.x, y: b.maxY)),
      Grip(peak: CGPoint(x: face.x, y: top), side: CGPoint(x: b.maxX, y: face.y), base: CGPoint(x: full ? (rightStick ?? face).x : face.x, y: b.maxY)),
    ]
    let left = grips[0], right = grips[1]
    topDip = max(left.peak.y, right.peak.y) + min(Self.mostDip, abs(right.peak.x - left.peak.x) * Self.topDipShare)
    waist = b.maxY - min(Self.mostRise, abs(right.base.x - left.base.x) * Self.waistRiseShare)
    if full { while waist < b.maxY - 8, lowerWellsCrossBody() { waist += 1 } }
  }
  /// Whether the D-pad's recess or the right stick's well (with its plastic border) leaves the body.
  private func lowerWellsCrossBody() -> Bool {
    let body = bodyPath()
    var wells: [(CGPoint, CGFloat)] = [(dpad, dpadRecess)]
    if let c = rightStick { wells.append((c, stickWell)) }
    for (c, r) in wells {
      let d = r + Self.plasticClearance + 0.1
      for k in 0..<180 {
        let a = CGFloat(k) * .pi / 90
        if !body.contains(CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)) { return true }
      }
    }
    return false
  }

  /// L2 / R2 inside the shell, either side of the screen's top corners. They rise a little
  /// when a narrow screen brings the face buttons' dish close, so R2 and its recess keep clear.
  func innerTrigger(left: Bool) -> (center: CGPoint, angle: CGFloat) {
    if let t = parts?.partTriggers?[left ? 0 : 1] { return (t.center, t.angle) }
    // L2 / R2 slightly longer and larger than they were (as in the SDK).
    let length: CGFloat = 90, thickness: CGFloat = 36, dx = lcd.width / 2 + 52, angle = innerTriggerAngle(left: false)
    var y = lcd.minY - 2, k = 0
    while k < 20, dishGap(CGPoint(x: size.width / 2 + dx, y: y), length: length, thickness: thickness, angle: angle) < 0 { y -= 1; k += 1 }
    k = 0
    // The visible recess is 6 units wider than the key on every side.
    while k < 20, dishGap(CGPoint(x: size.width / 2 + dx, y: y), length: length + 12, thickness: thickness + 12, angle: angle) < 2 { y -= 1; k += 1 }
    return (CGPoint(x: size.width / 2 + (left ? -1 : 1) * dx, y: y), innerTriggerAngle(left: left))
  }
  /// How far a rotated pill (a segment with round caps) stays outside the face dish.
  private func dishGap(_ c: CGPoint, length: CGFloat, thickness: CGFloat, angle: CGFloat) -> CGFloat {
    let a = -angle * .pi / 180, dx = face.x - c.x, dy = face.y - c.y
    let x = dx * cos(a) - dy * sin(a), y = dx * sin(a) + dy * cos(a)
    return hypot(max(0, abs(x) - (length - thickness) / 2), y) - thickness / 2 - faceDish
  }
  func innerTriggerPath(left: Bool) -> CGPath {
    let t = innerTrigger(left: left)
    return pill(t.center, length: 90, thickness: 36, angle: t.angle)
  }
  /// L2 and R2 dip toward the screen, following the shell's top edge down from the grips, as a
  /// real pad's buttons sit. Never the other way: tipped up toward the middle they look drawn.
  func innerTriggerAngle(left: Bool) -> CGFloat { left ? 8 : -8 }
  /// A shoulder is a large flap behind the shell (Kaan: blend L and R in like real buttons). Its
  /// outer edge is the grip's own upper curve stretched upward by T, so it wraps down the outer
  /// side, thinning to nothing where the grip meets the safe edge; along the top it follows the
  /// bridge toward the middle and ends in a thick rounded end. T is how far it stands above the
  /// grip's top. A top trigger is a taller flap behind its bumper.
  struct Flap { var T: CGFloat, end: CGPoint, te: CGFloat, cap: CGFloat, innerX: CGFloat, labelDx: CGFloat, top: CGFloat }
  func shoulderFlap(left: Bool, trigger: Bool) -> Flap {
    guard grips.count == 2 else { return Flap(T: 0, end: .zero, te: 0, cap: 0, innerX: left ? 0 : size.width, labelDx: 0, top: 0) }
    let g = grips[left ? 0 : 1], py = g.peak.y, stacked = triggers && triggerStyle == .stacked
    let T = trigger ? py - 10 : stacked ? py - 30 : min(42, py - 18)
    let end = bridgePoint(left: left, u: trigger ? 0.44 : 0.5), te = T * (trigger ? 0.6 : 0.7), cap = te * 0.9, sign: CGFloat = left ? 1 : -1
    return Flap(T: T, end: end, te: te, cap: cap, innerX: end.x + sign * cap, labelDx: abs(end.x - g.peak.x) * (trigger ? 0.06 : 0.22), top: py - T)
  }
  /// How deep a flap's lit top face is, above its darker front face (thinner on a thin flap).
  func flapDepth(_ f: Flap) -> CGFloat { min(15, f.T * 0.36) }
  /// The shell's top edge from a grip's peak (u = 0) to the dip in the middle (u = 1).
  func bridgePoint(left: Bool, u: CGFloat) -> CGPoint {
    let peak = grips[left ? 0 : 1].peak, mid = size.width / 2, s = mid - peak.x, v = 1 - u
    let P = [peak, CGPoint(x: peak.x + s * 0.35, y: peak.y), CGPoint(x: mid - s * 0.25, y: topDip), CGPoint(x: mid, y: topDip)]
    let a = v * v * v, b = 3 * v * v * u, c = 3 * v * u * u, d = u * u * u
    return CGPoint(x: a * P[0].x + b * P[1].x + c * P[2].x + d * P[3].x, y: a * P[0].y + b * P[1].y + c * P[2].y + d * P[3].y)
  }
  /// The bridge's height at x (between the peak and the middle).
  func bridgeY(left: Bool, x: CGFloat) -> CGFloat {
    let toward: CGFloat = size.width / 2 >= grips[left ? 0 : 1].peak.x ? 1 : -1
    var lo: CGFloat = 0, hi: CGFloat = 1
    for _ in 0..<40 { let m = (lo + hi) / 2; if (bridgePoint(left: left, u: m).x - x) * toward < 0 { lo = m } else { hi = m } }
    return bridgePoint(left: left, u: (lo + hi) / 2).y
  }
  /// The flap's outline. Its lower part runs inside the shell, which hides it.
  func flapPath(left: Bool, trigger: Bool) -> CGPath {
    let p = CGMutablePath()
    guard grips.count == 2 else { return p }
    let k: CGFloat = 0.5522847498307936, g = grips[left ? 0 : 1], f = shoulderFlap(left: left, trigger: trigger), sign: CGFloat = left ? 1 : -1
    let px = g.peak.x, py = g.peak.y, sx = g.side.x, sy = g.side.y, b = sy - py + f.T, top = py - f.T
    let q = CGPoint(x: f.end.x, y: f.end.y - f.te), dq = abs(q.x - px)
    let r = CGPoint(x: q.x + sign * f.cap, y: bridgeY(left: left, x: q.x + sign * f.cap) + 12)
    p.move(to: CGPoint(x: sx + sign * 12, y: sy + 10))
    p.addLine(to: CGPoint(x: sx, y: sy))
    // Up the outer side: the grip's quarter, stretched up by T.
    p.addCurve(to: CGPoint(x: px, y: top), control1: CGPoint(x: sx, y: sy - b * k), control2: CGPoint(x: px + (sx - px) * k, y: top))
    // Along the top toward the middle, following the bridge's fall.
    p.addCurve(to: q, control1: CGPoint(x: px + sign * dq * 0.4, y: top), control2: CGPoint(x: q.x - sign * dq * 0.35, y: q.y))
    // A thick rounded end that turns down into the shell.
    p.addCurve(to: r, control1: CGPoint(x: q.x + sign * f.cap * k, y: q.y), control2: CGPoint(x: r.x, y: r.y - (r.y - q.y) * k))
    p.addLine(to: CGPoint(x: px + sign * dq * 0.3, y: py + 60))
    p.closeSubpath()
    return p
  }
  /// L / R: a flap behind each grip.
  func bumperPath(left: Bool) -> CGPath { flapPath(left: left, trigger: false) }
  /// L2 / R2 over the bumpers (the "Top" placement): a taller flap behind the bumper's.
  func topTriggerPath(left: Bool) -> CGPath { flapPath(left: left, trigger: true) }
  /// Where a finger presses a shoulder: a strip from past the screen's edge to the flap's inner
  /// end, a little deeper than the flap, never over that side's controls (a touch on the face
  /// dish's rim is not R). Stacked: L2 / R2 above y = 32, L / R below.
  func shoulderHit(left: Bool, trigger: Bool) -> CGRect {
    if let parts { return parts.shoulderHit(left: left, trigger: trigger).cg }
    let edge = shoulderFlap(left: left, trigger: false).innerX
    let x = left ? -20 : edge, width = left ? edge + 20 : size.width - edge + 20
    var wells: [(CGPoint, CGFloat)] = [(face, faceDish)]
    for c in [leftStick, rightStick].compactMap({ $0 }) { wells.append((c, stickWell)) }
    if hasDpad { wells.append((dpad, dpadRecess)) }
    var bottom = (grips.isEmpty ? 64 : grips[left ? 0 : 1].peak.y) + 36
    for (c, r) in wells {
      let dx = max(x - c.x, c.x - (x + width), 0)
      if dx < r { bottom = min(bottom, c.y - sqrt(r * r - dx * dx) - 2) }
    }
    if triggers && triggerStyle == .inner {
      let r = innerTriggerPath(left:left).boundingBoxOfPath.insetBy(dx:-10,dy:-10)
      bottom = min(bottom,r.minY-2)
    }
    if triggers && triggerStyle == .stacked {
      return trigger ? CGRect(x: x, y: -20, width: width, height: 52) : CGRect(x: x, y: 32, width: width, height: max(0, bottom - 32))
    }
    return CGRect(x: x, y: -20, width: width, height: bottom + 20)
  }
  /// The shoulder (or top trigger) a finger presses, as drawn.
  func shoulderPath(left: Bool, trigger: Bool) -> CGPath {
    trigger ? (triggerStyle == .inner ? innerTriggerPath(left: left) : topTriggerPath(left: left)) : bumperPath(left: left)
  }
  /// Where a shoulder's name is printed: a bumper's on its front face (between the crease and the
  /// shell), a top trigger's on the band it shows above its bumper, a little further out.
  func shoulderLabel(left: Bool, trigger: Bool) -> CGPoint {
    if trigger && triggerStyle == .inner { return innerTrigger(left: left).center }
    guard grips.count == 2 else { return .zero }
    let f = shoulderFlap(left: left, trigger: trigger), g = grips[left ? 0 : 1], sign: CGFloat = left ? 1 : -1
    let x = g.peak.x + sign * f.labelDx, along = f.labelDx / max(1, abs(f.end.x - g.peak.x))
    let thick = f.T + (f.te - f.T) * along, edge = bridgeY(left: left, x: x)
    return CGPoint(x: x, y: trigger ? edge - thick + flapDepth(f) / 2 : edge - (thick - flapDepth(f)) / 2)
  }
  /// The size a shoulder's name is printed at: as large as its face allows.
  func shoulderLabelSize(left: Bool, trigger: Bool) -> CGFloat {
    guard grips.count == 2 else { return 18 }
    let f = shoulderFlap(left: left, trigger: trigger), along = f.labelDx / max(1, abs(f.end.x - grips[left ? 0 : 1].peak.x))
    let face = trigger ? flapDepth(f) : f.T + (f.te - f.T) * along - flapDepth(f)
    return min(trigger ? 17 : 22, face * (trigger ? 1.25 : 0.95))
  }

  /// Face buttons by position: north, east, south, west (a two-button pad uses east and south).
  var facePositions: [CGPoint?] {
    if parts != nil { return [nil, nil, nil, nil] }
    if let compact {
      return ControllerGeometry.compact(width: size.width, height: size.height, side: screen.side, bottom: screen.bottom,
        positions: CompactPad.faceIDs.indices.filter { compact.labels[CompactPad.faceIDs[$0]] != nil }).positions
    }
    if twoButtons && kind == .practice {
      return [nil, CGPoint(x: face.x + twoButtonOffsets.width, y: face.y - twoButtonOffsets.height),
        CGPoint(x: face.x - twoButtonOffsets.width, y: face.y - twoButtonOffsets.height), nil]
    }
    if twoButtons {
      return [nil, CGPoint(x: face.x + twoButtonOffsets.width, y: face.y - twoButtonOffsets.height),
        CGPoint(x: face.x - twoButtonOffsets.width, y: face.y + twoButtonOffsets.height), nil]
    }
    let rise = faceRise ?? faceSpread
    return [
      CGPoint(x: face.x, y: face.y - rise), CGPoint(x: face.x + faceSpread, y: face.y),
      CGPoint(x: face.x, y: face.y + rise), CGPoint(x: face.x - faceSpread, y: face.y),
    ]
  }
  /// How far round a face button a touch still counts, in radii.
  var faceReach: CGFloat { kind == .compact ? 1.12 : kind == .practice ? 1.3 : 1.22 }
  var faceButtonRadius: CGFloat { twoButtons && kind != .practice ? faceRadius * 1.18 : faceRadius }

  /// The body: the two grips joined by a gently dipped bridge and a gently arched waist, or the
  /// menu's rounded handheld. Outer quarters are ellipse arcs (the tangent constant k); the bridge
  /// and the waist meet the centre with horizontal tangents and the same curve, top and bottom.
  func bodyPath() -> CGPath {
    let b = bounds
    guard kind != .console, grips.count == 2 else {
      let r = min(bodyRadius, b.width / 2, b.height / 2)
      return CGPath(roundedRect: b, cornerWidth: r, cornerHeight: r, transform: nil)
    }
    let left = grips[0], right = grips[1], k: CGFloat = 0.5522847498307936, mid = size.width / 2
    let p = CGMutablePath(), dip = CGPoint(x: mid, y: topDip)
    var span = mid - left.peak.x
    p.move(to: left.peak)
    p.addCurve(to: dip, control1: CGPoint(x: left.peak.x + span * 0.35, y: left.peak.y), control2: CGPoint(x: mid - span * 0.25, y: topDip))
    span = mid - right.peak.x
    p.addCurve(to: right.peak, control1: CGPoint(x: mid - span * 0.25, y: topDip), control2: CGPoint(x: right.peak.x + span * 0.35, y: right.peak.y))
    // The right grip: peak, side, base.
    let (x, y, sx, sy, bx, by) = (right.peak.x, right.peak.y, right.side.x, right.side.y, right.base.x, right.base.y)
    p.addCurve(to: right.side, control1: CGPoint(x: x + (sx - x) * k, y: y), control2: CGPoint(x: sx, y: sy - (sy - y) * k))
    p.addCurve(to: right.base, control1: CGPoint(x: sx, y: sy + (by - sy) * k), control2: CGPoint(x: bx + (sx - bx) * k, y: by))
    // The waist between the grips.
    let rs = right.base.x - mid, ls = mid - left.base.x
    p.addCurve(to: CGPoint(x: mid, y: waist), control1: CGPoint(x: right.base.x - rs * 0.35, y: b.maxY), control2: CGPoint(x: mid + rs * 0.25, y: waist))
    p.addCurve(to: left.base, control1: CGPoint(x: mid - ls * 0.25, y: waist), control2: CGPoint(x: left.base.x + ls * 0.35, y: b.maxY))
    // The left grip: base, side, peak.
    let (lx, ly, lsx, lsy, lbx, lby) = (left.peak.x, left.peak.y, left.side.x, left.side.y, left.base.x, left.base.y)
    p.addCurve(to: left.side, control1: CGPoint(x: lbx + (lsx - lbx) * k, y: lby), control2: CGPoint(x: lsx, y: lsy + (lby - lsy) * k))
    p.addCurve(to: left.peak, control1: CGPoint(x: lsx, y: lsy - (lsy - ly) * k), control2: CGPoint(x: lx + (lsx - lx) * k, y: ly))
    p.closeSubpath()
    return p
  }
  /// The body's outline, for edge light.
  func outlinePath() -> CGPath { bodyPath() }
  func dpadPath(center: CGPoint? = nil, arm: CGFloat? = nil) -> CGPath {
    let a = arm ?? dpadArm, h = a * 0.355, c = center ?? dpad, k = h * 0.32
    let p = CGMutablePath()
    let pts: [CGPoint] = [
      CGPoint(x: -h, y: -a), CGPoint(x: h, y: -a), CGPoint(x: h, y: -h), CGPoint(x: a, y: -h), CGPoint(x: a, y: h), CGPoint(x: h, y: h),
      CGPoint(x: h, y: a), CGPoint(x: -h, y: a), CGPoint(x: -h, y: h), CGPoint(x: -a, y: h), CGPoint(x: -a, y: -h), CGPoint(x: -h, y: -h),
    ].map { CGPoint(x: c.x + $0.x, y: c.y + $0.y) }
    p.move(to: CGPoint(x: (pts[11].x + pts[0].x) / 2, y: (pts[11].y + pts[0].y) / 2))
    for i in 0..<12 {
      let corner = pts[i], next = pts[(i + 1) % 12]
      let inner = [2, 5, 8, 11].contains(i)
      p.addArc(tangent1End: corner, tangent2End: next, radius: inner ? k * 0.8 : k)
    }
    p.closeSubpath()
    return p
  }
  func pill(_ c: CGPoint, length: CGFloat, thickness: CGFloat, angle: CGFloat) -> CGPath {
    let rect = CGRect(x: -length / 2, y: -thickness / 2, width: length, height: thickness)
    var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle * .pi / 180)
    return CGPath(roundedRect: rect, cornerWidth: thickness / 2, cornerHeight: thickness / 2, transform: &t)
  }
  /// SELECT and START lean like a classic pad's; their names sit straight below them along
  /// the same lean, centred on the key.
  var pillAngle: CGFloat { -22 }
  var pillLength: CGFloat { kind == .compact ? 68 : kind == .complete ? 64 : 74 }
  var pillThickness: CGFloat { kind == .complete ? 25 : 26 }
  var selectPath: CGPath { pill(select, length: pillLength, thickness: pillThickness, angle: pillAngle) }
  var startPath: CGPath { pill(start, length: pillLength, thickness: pillThickness, angle: pillAngle) }
  /// The centre of a key's printed name: below the key along its lean.
  /// The full pad's SELECT, MENU and START, as in the SDK: as low and as far apart as looks right
  /// (dx 59...66, dy 28...35 from the screen's centre line and bottom edge), never closer than the
  /// minimum, and only while each key's name and caption stay clear of the other controls.
  mutating func placeCenterKeys(cx: CGFloat, screenBottom: CGFloat) {
    var best: (dx: CGFloat, dy: CGFloat, score: CGFloat)?
    for dyStep in stride(from: 35, through: 28, by: -1) {
      for dxStep in stride(from: 66, through: 59, by: -1) {
        let dx = CGFloat(dxStep), dy = CGFloat(dyStep)
        let s = CGPoint(x: cx - dx, y: screenBottom + dy), e = CGPoint(x: cx + dx, y: screenBottom + dy)
        guard nameClearance(s, well: dpad, radius: dpadRecess) >= 4 else { continue }
        if let right = rightStick, nameClearance(e, well: right, radius: stickWell) < 4 { continue }
        guard captionClear(s), captionClear(e) else { continue }
        let score = (dy - 28) / 7 + (dx - 59) / 7
        if best == nil || score > best!.score { best = (dx, dy, score) }
      }
    }
    let dx = best?.dx ?? 59, dy = best?.dy ?? 28
    select = CGPoint(x: cx - dx, y: screenBottom + dy); start = CGPoint(x: cx + dx, y: screenBottom + dy)
    menu = CGPoint(x: cx, y: screenBottom + dy + 1)
    // Where the keys had to take the closest spot (a notched phone), START's name can meet the
    // right stick's well at the design's gap: there the gap closes only as far as keeps both names
    // clear, never under the gap they had before the keys sat in wells.
    func crowded() -> Bool {
      nameClearance(select, well: dpad, radius: dpadRecess) < 4 || rightStick.map { nameClearance(start, well: $0, radius: stickWell) < 4 } == true
    }
    while nameGap > Self.minNameGap && crowded() { closedNameGap = nameGap - 0.5 }
  }
  /// How far a key's printed name (about 32 x 7.5 units, along the lean) stays outside a round well.
  func nameClearance(_ key: CGPoint, well: CGPoint, radius: CGFloat) -> CGFloat {
    let a = pillAngle * .pi / 180, at = labelCenter(below: key, gap: nameGap)
    var closest = CGFloat.infinity
    for i in stride(from: CGFloat(-16), through: 16, by: 0.5) { for j in [CGFloat(-3.75), 3.75] {
      let p = CGPoint(x: at.x + i * cos(a) - j * sin(a), y: at.y + i * sin(a) + j * cos(a))
      closest = min(closest, hypot(p.x - well.x, p.y - well.y))
    } }
    return closest - radius
  }
  private func captionClear(_ key: CGPoint) -> Bool {
    let box = CGRect(x: key.x - 21, y: key.y + 43, width: 42, height: 12)
    var circles: [(CGPoint, CGFloat)] = facePositions.compactMap { $0 }.map { ($0, faceButtonRadius) }
    circles.append((dpad, dpadArm))
    if let s = leftStick { circles.append((s, stickWell)) }
    if let s = rightStick { circles.append((s, stickWell)) }
    return circles.allSatisfy { c, r in hypot(max(box.minX - c.x, c.x - box.maxX, 0), max(box.minY - c.y, c.y - box.maxY, 0)) >= r }
  }
  /// How far below a pill's edge its printed name is centred: past the key's 3-unit well and
  /// SCAN QR's light round it, so the light never touches the letters (Kaan, 18 Dec 2026). On a
  /// screen too tight for that (the keys took their closest spot) it closes only as far as keeps
  /// the names clear, never under `minNameGap` (the SDK's keyNameGap).
  var nameGap: CGFloat { closedNameGap ?? Self.centreNameGap(kind) }
  static func centreNameGap(_ kind: Kind) -> CGFloat { PartsGeometry.centreNameGap(complete: kind == .complete) }
  /// The closest a name may come to its key: where it sat before the keys had wells.
  static let minNameGap = PartsGeometry.minNameGap
  /// Set where the design's gap had to close (placeCenterKeys, and a parts layout's own).
  var closedNameGap: CGFloat?
  /// How far SCAN QR's glow reaches past its light pipe (whose outer edge is 4 units past the key):
  /// 3.5 units, less where the name had to come closer, so the glow always ends at least half a
  /// unit above the name's capitals (Kaan, 18 Dec 2026: the light must not touch the text).
  var scanGlow: CGFloat { min(3.5, max(1, nameGap - 8)) }
  /// The size of SELECT's, MENU's and START's printed names (and what they read before a game).
  var keyNameSize: CGFloat { kind == .complete ? 10 : 11 }
  func labelCenter(below c: CGPoint, gap: CGFloat) -> CGPoint {
    let a = pillAngle * .pi / 180, d = pillThickness / 2 + gap
    return CGPoint(x: c.x - sin(a) * d, y: c.y + cos(a) * d)
  }
  var dpadHits: [CGRect] {
    let side = max(dpadArm * 0.7,44 / max(screen.scale,0.001)), reach = max(dpadArm * 0.66,side)
    return [(0.0,-1.0),(0,1),(-1,0),(1,0)].map { dx,dy in CGRect(x:dpad.x+dx*reach-side/2,y:dpad.y+dy*reach-side/2,width:side,height:side) }
  }
  var dpadHitRadius: CGFloat { max(dpadRecess,dpadHits.map { hypot(abs($0.midX-dpad.x)+$0.width/2,abs($0.midY-dpad.y)+$0.height/2) }.max() ?? 0) }
  var menuRadius: CGFloat { kind == .compact ? 23 : kind == .complete ? 18 : 20 }
  func menuHit(_ id: Int) -> CGRect {
    if id == 8 && !hasSelect || id == 9 && !hasStart { return .null }
    if parts != nil {
      let name = id == 8 ? "menu.select" : id == 9 ? "menu.start" : "options"
      if case .rect(let r)? = partTargets.first(where: { $0.id == name })?.shape { return r.cg }
      return .null
    }
    let half = max(menuRadius * 1.5,22 / max(screen.scale,0.001)), c = id == 8 ? select : id == 9 ? start : menu
    let a = menu.x - menuRadius, b = menu.x + menuRadius
    var left = c.x - (id == 16 ? half : max(pillLength + 16,half * 2) / 2)
    var right = c.x + (id == 16 ? half : max(pillLength + 16,half * 2) / 2)
    if kind != .console && kind != .compact { if id == 8 { right = min(right,a) } else if id == 9 { left = max(left,b) } else { left = max(left,a); right = min(right,b) } }
    let top = max(0,c.y - half), bottom = min(size.height,c.y + half)
    return CGRect(x:left,y:top,width:right-left,height:bottom-top)
  }

  /// The browser's caption slots, in the same design units as the controls.
  var captionBoxes: [String: CGRect] {
    if let parts { return parts.captionBoxes().mapValues(\.cg) }
    var out: [String: CGRect] = [:]
    for (i, c) in facePositions.enumerated() { if let c { let r = faceButtonRadius; out[CompactPad.faceIDs[i]] = CGRect(x:c.x-r*0.9,y:c.y+r+7,width:r*1.8,height:18) } }
    if hasDpad { out["dpad"] = CGRect(x:dpad.x-70,y:dpad.y+(kind == .complete ? -dpadRecess-25 : dpadRecess+8),width:140,height:16) }
    for (i,c) in [leftStick,rightStick].enumerated() { if let c { out[i == 0 ? "stick.left" : "stick.right"] = CGRect(x:c.x-75,y:c.y+(i == 1 ? -stickWell-25 : stickWell+8),width:150,height:16) } }
    if hasShoulders {
      for left in [true,false] {
        let c = shoulderLabel(left:left,trigger:false), side = left ? "left" : "right", x = c.x+(left ? 24 : -104)
        let y = max(bridgeY(left:left,x:x),bridgeY(left:left,x:x+80))+6
        // As tall as a face button's caption: a key name here was printed at about half that size.
        out["shoulder."+side] = CGRect(x:x,y:y,width:80,height:18)
        if triggers { let t = shoulderLabel(left:left,trigger:true); out["trigger."+side] = triggerStyle == .inner ? CGRect(x:t.x-38,y:t.y+24,width:76,height:18) : CGRect(x:x,y:y+22,width:80,height:18) }
      }
      out["menu.select"] = CGRect(x:select.x-21,y:select.y+43,width:42,height:12)
      out["menu.start"] = CGRect(x:start.x-21,y:start.y+43,width:42,height:12)
    }
    return out
  }
}

/// A finish palette for the drawn controller.
struct PadTheme {
  /// Animated effects. `sheen` is a slow gloss sweep for plain plastics; galaxy, lava,
  /// synthwave, aurora and rainbow animate inside the body or round its edge.
  enum FX: String, Equatable { case none, neon, crystal, afterglow, indigo, sheen, galaxy, lava, synthwave, aurora, rainbow }
  /// A surface pattern moulded into the body: wood, carbon weave, camo patches, camo in square
  /// pixels (`digital`), or polished metal (its light is FinishEffectLayer's, and follows the tilt).
  enum Texture: Equatable { case none, wood, carbon, camo, digital, metal }
  var id: String, name: String, pro: Bool, fx: FX
  var bodyTop: UIColor, bodyBottom: UIColor, rimLight: UIColor
  var dish: UIColor, dpadRecess: UIColor, dpad: UIColor
  /// Face colours by position: north, east, south, west.
  var buttons: [UIColor], labels: [UIColor]
  var rubber: UIColor, print: UIColor, bumper: UIColor, stick: UIColor
  var bezel: UIColor, lcdBack: UIColor, lcdInk: UIColor, lcdGlow: Bool
  var accent: [UIColor]
  /// Two-tone bodies: the left grip in one colour, the right in another.
  var split: [UIColor]? = nil
  var texture: Texture = .none
  /// Camo: the patches' colours (their alpha included). Metal: its light and its shadow.
  var pattern: [UIColor]? = nil
  /// Gold keys: the buttons and D-pad glint in this colour as the phone tilts (nil: plain keys).
  var keyMetal: UIColor? = nil

  var bodyID: String? = nil, buttonsID: String? = nil, screenID: String? = nil
  var buttonFX: FX? = nil
  var buttonAccent: [UIColor]? = nil
  var controlFX: FX { buttonFX ?? fx }
  var controlAccent: [UIColor] { buttonAccent ?? accent }
  var bodyFX: FX? = nil
  var materialFX: FX { bodyFX ?? fx }
  var mixed = false
  var buttonRims: [UIColor?] = [nil,nil,nil,nil]
  var dpadRim: UIColor? = nil, stickRim: UIColor? = nil
  /// Matte (LookColour): no sheen sweep, a softer highlight and edge light, a weaker and slower
  /// metal light, and a fine fixed grain. Glossy is the look as designed.
  var matte = false
  /// The + in the logo when the accent slot has the player's own colour (nil: as designed).
  var plus: UIColor? = nil
  /// The colour slots the player recoloured (LookColour.slots), so a part drawn its own way for
  /// Classic (the Remote's mould) shows the colour instead.
  var ownColours: Set<String> = []

  /// Shelf order comes from the shared finish catalogue.
  static let all: [PadTheme] = shelves.flatMap(\.finishes)
  static func named(_ id: String) -> PadTheme { all.first { $0.id == id } ?? classic }

  static let classic = PadTheme(
    id: "classic", name: "Classic", pro: false, fx: .none,
    bodyTop: .hex("#dedcd6"), bodyBottom: .hex("#b9b6ae"), rimLight: .white.withAlphaComponent(0.7),
    dish: .hex("#a8a3b6"), dpadRecess: .hex("#c6c3bd"), dpad: .hex("#26262b"),
    buttons: [.hex("#3f6fd9"), .hex("#d93a3f"), .hex("#f2b51d"), .hex("#2f9b55")],
    labels: [.white, .white, .hex("#4a3605"), .white],
    rubber: .hex("#6c6976"), print: .hex("#625e76"), bumper: .hex("#cfccc6"), stick: .hex("#2a2a30"),
    bezel: .hex("#4a4856"), lcdBack: .hex("#a9b88d"), lcdInk: .hex("#1f3020"), lcdGlow: false, accent: [])
  static let neon = PadTheme(
    id: "neon", name: "Neon", pro: true, fx: .neon,
    bodyTop: .hex("#1d1c26"), bodyBottom: .hex("#0d0c12"), rimLight: .hex("#7df9ff").withAlphaComponent(0.35),
    dish: .hex("#15141c"), dpadRecess: .hex("#16151d"), dpad: .hex("#0b0b10"),
    buttons: [.hex("#1fd4ff"), .hex("#ff3ea5"), .hex("#ffb020"), .hex("#5cff7a")],
    labels: [.white, .white, .hex("#2a1800"), .hex("#062a10")],
    rubber: .hex("#24222e"), print: .hex("#8c88a8"), bumper: .hex("#22212c"), stick: .hex("#121118"),
    bezel: .hex("#08080c"), lcdBack: .hex("#03070a"), lcdInk: .hex("#5ff3ff"), lcdGlow: true,
    accent: [.hex("#22d3ee"), .hex("#a855f7"), .hex("#f472b6"), .hex("#22d3ee")])
  static let crystal = PadTheme(
    id: "crystal", name: "Crystal", pro: true, fx: .crystal,
    bodyTop: .hex("#9fb4c8").withAlphaComponent(0.55), bodyBottom: .hex("#3c4a5a").withAlphaComponent(0.7), rimLight: .white.withAlphaComponent(0.85),
    dish: .hex("#2c3846").withAlphaComponent(0.6), dpadRecess: .hex("#56677a").withAlphaComponent(0.5), dpad: .hex("#1d2530"),
    buttons: [.hex("#6ea8ff"), .hex("#ff6b81"), .hex("#ffd166"), .hex("#5ee0a0")],
    labels: [.white, .white, .hex("#4a3605"), .hex("#06311e")],
    rubber: .hex("#33404e"), print: .hex("#c4d3e2"), bumper: .hex("#8ea3b8").withAlphaComponent(0.7), stick: .hex("#1d2530"),
    bezel: .hex("#1a222c"), lcdBack: .hex("#0d1a24"), lcdInk: .hex("#bfe8ff"), lcdGlow: true,
    accent: [.hex("#bfe8ff"), .white])
  static let afterglow = PadTheme(
    id: "afterglow", name: "Afterglow", pro: true, fx: .afterglow,
    bodyTop: .hex("#43246b"), bodyBottom: .hex("#e2603a"), rimLight: .hex("#ffd2a8").withAlphaComponent(0.7),
    dish: .hex("#2a1640"), dpadRecess: .hex("#5a2e6e"), dpad: .hex("#1c1024"),
    buttons: [.hex("#8ec5ff"), .hex("#ff5c7a"), .hex("#ffc857"), .hex("#7ee8a2")],
    labels: [.hex("#0f2440"), .white, .hex("#4a3000"), .hex("#0a3018")],
    rubber: .hex("#2a1736"), print: .hex("#ffd9c0"), bumper: .hex("#5b2d78"), stick: .hex("#1c1024"),
    bezel: .hex("#1a0d22"), lcdBack: .hex("#1a0b14"), lcdInk: .hex("#ffb38a"), lcdGlow: true,
    accent: [.hex("#ff8a4c"), .hex("#ff4f8b"), .hex("#a855f7")])
  static let indigo = PadTheme(
    id: "indigo", name: "Indigo", pro: true, fx: .indigo,
    bodyTop: .hex("#3a3c9a"), bodyBottom: .hex("#22236a"), rimLight: .hex("#c7c9ff").withAlphaComponent(0.6),
    dish: .hex("#2a2b78"), dpadRecess: .hex("#30318a"), dpad: .hex("#14143a"),
    buttons: [.hex("#e7e6ff"), .hex("#b9b6ff"), .hex("#e7e6ff"), .hex("#b9b6ff")],
    labels: [.hex("#2a2b78"), .hex("#2a2b78"), .hex("#2a2b78"), .hex("#2a2b78")],
    rubber: .hex("#1d1e55"), print: .hex("#b9bbf5"), bumper: .hex("#4a4cb0"), stick: .hex("#14143a"),
    bezel: .hex("#141540"), lcdBack: .hex("#0c0d2a"), lcdInk: .hex("#c9cbff"), lcdGlow: true,
    accent: [.hex("#8b8dff"), .hex("#e0e1ff")])
}

/// Painting helpers for modeled plastic: gradients, inner shadows, gloss.
enum Paint {
  static let space = CGColorSpaceCreateDeviceRGB()
  /// Pixels per point of the context being painted. A shadow's offset and blur are measured in
  /// points (the context's base space), whatever the painter's own transform. A part layer sets
  /// it to its contents scale; every other drawing that paints inner shadows calls `begin`.
  static var base: CGFloat = 1
  /// Takes the scale of a context at the start of its drawing, before any painter transform,
  /// when its transform is exactly points to pixels (a view's own draw, or a view drawn into an
  /// image of any scale).
  static func begin(_ ctx: CGContext) { base = max(0.01, hypot(ctx.ctm.a, ctx.ctm.b)) }
  #if DEBUG
  /// Pixel checks paint the inner shadows' casting frame in place, as before, to compare.
  static var framesInPlace = false
  #endif
  static func gradient(_ colors: [UIColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: locations)!
  }
  static func linear(_ ctx: CGContext, _ path: CGPath, _ colors: [UIColor], from: CGPoint, to: CGPoint, locations: [CGFloat]? = nil) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient(colors, locations), start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
  }
  static func radial(_ ctx: CGContext, _ path: CGPath, _ colors: [UIColor], center: CGPoint, radius: CGFloat, locations: [CGFloat]? = nil) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    // Past its end a gradient that fades to nothing paints nothing: it is not painted there at
    // all (a body's highlight would otherwise visit every pixel of the body for nothing).
    let fades = colors.last.map { $0.cgColor.alpha == 0 } ?? false
    ctx.drawRadialGradient(gradient(colors, locations), startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: fades ? [] : [.drawsAfterEndLocation])
    ctx.restoreGState()
  }
  /// A shadow cast inside the path (a recess, or the inside edge of a lit rim).
  ///
  /// `keep` is for a shadow whose outline is fixed for a layout (a body's moulded edges, a well, a
  /// screen bezel). How much of it lands on each pixel depends only on the outline, the offset,
  /// the blur and where the outline lies on the pixel grid, never on its colour: that coverage is
  /// worked out once and kept, and painting the part again (another finish, a highlight in the
  /// finish list) lays the colour through it instead of blurring a frame again. A shadow that
  /// moves with a control (a stick's cap) or changes its blur (a pedal's glow) is not kept.
  static func inner(_ ctx: CGContext, _ path: CGPath, offset: CGSize, blur: CGFloat, color: UIColor, keep: Bool = false) {
    #if DEBUG
    let inPlace = framesInPlace
    #else
    let inPlace = false
    #endif
    // The grey picture's base space is its own pixels, upright. A UIKit or Core Animation
    // context's is points, upside down (its transform turns y over), so there a shadow's
    // vertical offset points the other way.
    let flipped = ctx.ctm.d < 0
    if keep, !inPlace, let coverage = Kept.coverage(ctx, "inner", [path], [offset.width, offset.height, blur], {
      cast($0, path, offset: offset, blur: blur, color: .white, inPlace: false, scale: base, turn: flipped)
    }) {
      return coverage.lay(color, on: ctx)
    }
    cast(ctx, path, offset: offset, blur: blur, color: color, inPlace: inPlace, scale: 1, turn: false)
  }
  /// The inner shadow, painted. `scale` turns its offset and blur from points into the units of a
  /// context whose base space is device pixels (a coverage being kept), and `turn` turns its
  /// vertical offset over for one whose base space is upright where the painter's was not.
  private static func cast(_ ctx: CGContext, _ path: CGPath, offset: CGSize, blur: CGFloat, color: UIColor, inPlace: Bool, scale: CGFloat, turn: Bool) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let box = path.boundingBoxOfPath.insetBy(dx: -blur * 4 - abs(offset.width) * 2, dy: -blur * 4 - abs(offset.height) * 2)
    // The frame that casts the shadow is drawn well off to the side and only its shadow is
    // brought back. Drawn in place, the frame's own antialiased edge, under the path's
    // antialiased clip, left a one-pixel dark line just inside every inner-shadowed edge.
    // The frame moves in the painter's units, its shadow's offset is in points: the move is a
    // whole number of points (`base` pixels each) to the right of the whole frame.
    // Core Graphics places a shadow a whole number of pixels away, a half pixel rounding away
    // from zero; far from its caster such a tie can round the other way. The offset is settled
    // to whole pixels here, by the same rule, so the shadow lands where it always did.
    var shadow = offset
    if !inPlace {
      let m = ctx.ctm, linear = CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: 0, ty: 0)
      let away = ((box.applying(linear).width + 64) / base).rounded(.up)
      let move = CGPoint(x: away * base, y: 0).applying(linear.inverted())
      ctx.translateBy(x: move.x, y: move.y)
      shadow = CGSize(width: (offset.width * base).rounded(.toNearestOrAwayFromZero) / base - away,
        height: (offset.height * base).rounded(.toNearestOrAwayFromZero) / base)
    }
    ctx.setShadow(offset: CGSize(width: shadow.width * scale, height: shadow.height * scale * (turn ? -1 : 1)), blur: blur * scale, color: color.cgColor)
    ctx.addRect(box)
    ctx.addPath(path)
    ctx.setFillColor(UIColor.black.cgColor)
    ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
  }
  /// Coverage that depends only on a layout's fixed outlines (an inner shadow, the grain's dots),
  /// kept per place on the pixel grid: drawn once in white over black in a grey picture of its
  /// own, then laid on in any colour. The last few dozen are kept, up to `budget` bytes.
  enum Kept {
    final class Coverage {
      let tag: String, paths: [CGPath], numbers: [CGFloat], ctm: CGAffineTransform, base: CGFloat
      /// Where it lies, in device pixels, and how much of each pixel it covers.
      let rect: CGRect, mask: CGImage
      init(tag: String, paths: [CGPath], numbers: [CGFloat], ctm: CGAffineTransform, base: CGFloat, rect: CGRect, mask: CGImage) {
        self.tag = tag; self.paths = paths; self.numbers = numbers; self.ctm = ctm; self.base = base; self.rect = rect; self.mask = mask
      }
      /// Lays `color` (with its own opacity) through the coverage, as the drawing itself would have.
      func lay(_ color: UIColor, on ctx: CGContext) {
        ctx.saveGState()
        ctx.concatenate(ctx.ctm.inverted())
        ctx.clip(to: rect, mask: mask)
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
        ctx.restoreGState()
      }
    }
    static let budget = 48 << 20
    private static var kept: [Coverage] = [], bytes = 0
    #if DEBUG
    /// How many coverages have been worked out (tests: once per outline and place).
    private(set) static var made = 0
    /// Tests compare with painting afresh.
    static var off = false
    static func forget() { kept = []; bytes = 0 }
    #endif
    /// The coverage of `draw`'s white drawing over the pixels `paths` can reach, in `ctx` as it
    /// is now (its transform and clip); nil when it cannot be kept (a turned transform, nothing
    /// on screen), and the caller then paints as usual. `tag` and `numbers` name the drawing.
    static func coverage(_ ctx: CGContext, _ tag: String, _ paths: [CGPath], _ numbers: [CGFloat], _ draw: (CGContext) -> Void) -> Coverage? {
      let m = ctx.ctm, base = Paint.base
      #if DEBUG
      if off { return nil }
      #endif
      guard m.b == 0, m.c == 0, m.a != 0, m.d != 0 else { return nil }
      if let hit = kept.lastIndex(where: { $0.ctm == m && $0.base == base && $0.tag == tag && $0.numbers == numbers && $0.paths == paths }) {
        let coverage = kept.remove(at: hit); kept.append(coverage); return coverage
      }
      // Only pixels inside the outlines and inside the context's clip can be touched.
      let reach = paths.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.applying(m)
        .intersection(ctx.boundingBoxOfClipPath.applying(m))
      guard !reach.isNull, reach.width >= 0.5, reach.height >= 0.5 else { return nil }
      let rect = reach.insetBy(dx: -1, dy: -1).integral, w = Int(rect.width), h = Int(rect.height)
      guard w * h <= budget / 2, let grey = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
      // The same transform, with the grey picture's corner at the rect's corner (whole pixels,
      // so every edge falls on the pixel grid exactly where it does in `ctx`).
      grey.concatenate(CGAffineTransform(a: m.a, b: 0, c: 0, d: m.d, tx: m.tx - rect.minX, ty: m.ty - rect.minY))
      draw(grey)
      guard let mask = grey.makeImage() else { return nil }
      let coverage = Coverage(tag: tag, paths: paths, numbers: numbers, ctm: m, base: base, rect: rect, mask: mask)
      kept.append(coverage); bytes += w * h
      #if DEBUG
      made += 1
      #endif
      while bytes > budget, kept.count > 1 { bytes -= Int(kept[0].rect.width * kept[0].rect.height); kept.removeFirst() }
      return coverage
    }
  }
  /// A shadow cast outside the path only (the shape itself is not filled).
  /// A shadow cast by `path`. With `on`, it falls only on those parts: a body's shadow never
  /// falls on the screen around the controller, which is where its glow is.
  static func drop(_ ctx: CGContext, _ path: CGPath, offset: CGSize, blur: CGFloat, color: UIColor, on: CGPath? = nil) {
    ctx.saveGState()
    let box = path.boundingBoxOfPath.insetBy(dx: -blur * 4 - abs(offset.width) * 2, dy: -blur * 4 - abs(offset.height) * 2)
    ctx.addRect(box)
    ctx.addPath(path)
    ctx.clip(using: .evenOdd)
    if let on { ctx.addPath(on); ctx.clip() }
    ctx.setShadow(offset: offset, blur: blur, color: color.cgColor)
    ctx.addPath(path)
    ctx.setFillColor(UIColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
  }
  /// Narrows the clip to everything outside `path`.
  static func clipOutside(_ ctx: CGContext, _ path: CGPath?) {
    guard let path else { return }
    ctx.addRect(path.boundingBoxOfPath.insetBy(dx: -4000, dy: -4000))
    ctx.addPath(path)
    ctx.clip(using: .evenOdd)
  }
  /// Text as a glyph path, centred on its visible ink (so letters sit dead centre).
  /// `tracking` spaces the letters (design units), for printed labels that must read at a glance.
  /// `fit` (design units) narrows a translated word that is wider than its place; English is never changed.
  static func glyphs(_ text: String, font: UIFont, center: CGPoint, tracking: CGFloat = 0, fit: CGFloat = 0) -> CGPath {
    let path = outline(text, font: font, tracking: tracking)
    let box = path.boundingBoxOfPath, midY = letterMidY(text, font: font, tracking: tracking, ink: box)
    var move = CGAffineTransform(translationX: center.x - box.midX, y: center.y - midY)
    if fit > 0, box.width > fit, !L10n.isEnglish {
      let k = fit / box.width
      move = CGAffineTransform(translationX: -box.midX, y: -midY).concatenating(CGAffineTransform(scaleX: k, y: k)).concatenating(CGAffineTransform(translationX: center.x, y: center.y))
    }
    return path.copy(using: &move) ?? path
  }
  /// `text`'s ink, centred on `center` and shrunk evenly (never stretched, never enlarged) until
  /// it fits `inside` on both axes, in every language including English. The opt-in variant of
  /// `glyphs(fit:)` for keys whose words must stay clear of their round ends.
  static func glyphs(_ text: String, font: UIFont, center: CGPoint, inside: CGSize) -> CGPath {
    let path = outline(text, font: font)
    guard !path.isEmpty else { return path }
    let box = path.boundingBoxOfPath, k = inkScale(box.size, inside: inside)
    var move = CGAffineTransform(translationX: -box.midX, y: -letterMidY(text, font: font, ink: box)).concatenating(CGAffineTransform(scaleX: k, y: k)).concatenating(CGAffineTransform(translationX: center.x, y: center.y))
    return path.copy(using: &move) ?? path
  }
  /// A name on a round key of radius `r`, centred on `c` and never wider than 1.65 r, as in the
  /// browser: a long one gets a little smaller, then narrower.
  static func keyName(_ text: String, font: UIFont, center c: CGPoint, radius r: CGFloat) -> CGPath {
    let path = glyphs(text, font: font, center: c), width = path.isEmpty ? 0 : path.boundingBoxOfPath.width
    guard width > r * 1.65 else { return path }
    let k = r * 1.65 / width
    var fit = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: k, y: max(k, 0.75)).translatedBy(x: -c.x, y: -c.y)
    return path.copy(using: &fit) ?? path
  }
  /// Where `text`'s ink is centred up and down: the middle of its letters without their accents, so
  /// a Ş's cedilla or an İ's dot hangs outside the centring like a descender instead of lifting or
  /// dropping the word (PAYLAŞ sat high on SHARE). `ink` is the text's own ink box, set the same way.
  static func letterMidY(_ text: String, font: UIFont, tracking: CGFloat = 0, ink: CGRect) -> CGFloat {
    let letters = text.folding(options: .diacriticInsensitive, locale: nil).precomposedStringWithCanonicalMapping
    guard letters != text, !letters.isEmpty else { return ink.midY }
    let base = outline(letters, font: font, tracking: tracking)
    return base.isEmpty ? ink.midY : base.boundingBoxOfPath.midY
  }
  /// The even scale (at most 1) that brings an ink box of `size` inside `inside` on both axes.
  static func inkScale(_ size: CGSize, inside: CGSize) -> CGFloat {
    guard size.width > 0, size.height > 0 else { return 1 }
    return max(0.01, min(1, inside.width / size.width, inside.height / size.height))
  }
  /// The ink of `text` set in `font` on one line, in UIKit's downward y with the baseline at 0 and
  /// the line starting at x 0, and the line's advance width.
  static func ink(_ text: String, font: UIFont) -> (box: CGRect, advance: CGFloat) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let path = outline(text, font: font)
    return (path.isEmpty ? .zero : path.boundingBoxOfPath, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
  }
  private static func outline(_ text: String, font: UIFont, tracking: CGFloat = 0) -> CGPath {
    var attributes: [NSAttributedString.Key: Any] = [.font: font]
    if tracking != 0 { attributes[.kern] = tracking }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
      let count = CTRunGetGlyphCount(run)
      var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
      CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
      CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
      let attributes = CTRunGetAttributes(run) as NSDictionary
      let runFont = attributes[kCTFontAttributeName as String] as! CTFont
      for i in 0..<count {
        guard let g = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
        // Core Text draws upwards; flip into UIKit's downward y.
        path.addPath(g, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: positions[i].x, ty: -positions[i].y))
      }
    }
    return path
  }
  static func rounded(_ size: CGFloat, _ weight: UIFont.Weight = .heavy) -> UIFont {
    let base = UIFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
  }
}

extension UIColor {
  func shade(_ amount: CGFloat) -> UIColor {
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    return UIColor(hue: h, saturation: s, brightness: max(0, min(1, b * (1 + amount))), alpha: a)
  }
  func mix(_ other: UIColor, _ t: CGFloat) -> UIColor {
    var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
    getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
    other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
    return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
  }
}

// MARK: Stick captions

/// Something printed or pressed that a caption keeps clear of, in design units: a round well or
/// button, or a straight-edged shape (a key along its lean, a printed name, a box).
enum PrintedShape: Equatable {
  case circle(CGPoint, CGFloat)
  case polygon([CGPoint])

  static func box(_ r: CGRect) -> PrintedShape {
    .polygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)])
  }
  /// A pill `length` x `thickness` centred on `c` and turned by `degrees`: SELECT's and START's wells, L2's and R2's inside the body.
  static func capsule(_ c: CGPoint, _ length: CGFloat, _ thickness: CGFloat, _ degrees: CGFloat) -> PrintedShape {
    let r = thickness / 2, reach = max(0, length / 2 - r)
    let ends = (0...8).map { i -> CGPoint in let a = (-90 + CGFloat(i) * 22.5) * .pi / 180; return CGPoint(x: reach + r * cos(a), y: r * sin(a)) }
    let a = degrees * .pi / 180, cs = cos(a), sn = sin(a)
    return .polygon((ends + ends.map { CGPoint(x: -$0.x, y: -$0.y) }).map { CGPoint(x: c.x + $0.x * cs - $0.y * sn, y: c.y + $0.x * sn + $0.y * cs) })
  }
  static func oval(_ r: CGRect) -> PrintedShape {
    .polygon((0..<32).map { let a = CGFloat($0) * .pi / 16; return CGPoint(x: r.midX + cos(a) * r.width / 2, y: r.midY + sin(a) * r.height / 2) })
  }
  /// A w x h box centred on `c` and turned by `degrees`, as SELECT and START lean with their names.
  static func turned(_ c: CGPoint, _ w: CGFloat, _ h: CGFloat, _ degrees: CGFloat) -> PrintedShape {
    let a = degrees * .pi / 180, cs = cos(a), sn = sin(a)
    return .polygon([(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)].map { CGPoint(x: c.x + $0.0 * cs - $0.1 * sn, y: c.y + $0.0 * sn + $0.1 * cs) })
  }
  /// The stretch of x it covers between the heights y0 and y1 (nil when it lies wholly above or below).
  func span(_ y0: CGFloat, _ y1: CGFloat) -> ClosedRange<CGFloat>? {
    switch self {
    case .circle(let c, let r):
      let dy = max(0, y0 - c.y, c.y - y1)
      guard dy < r else { return nil }
      let half = (r * r - dy * dy).squareRoot()
      return (c.x - half)...(c.x + half)
    case .polygon(let p):
      var xs: [CGFloat] = []
      for (i, a) in p.enumerated() {
        let b = p[(i + 1) % p.count]
        if a.y >= y0 && a.y <= y1 { xs.append(a.x) }
        for y in [y0, y1] where (a.y - y) * (b.y - y) < 0 { xs.append(a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)) }
      }
      guard let lo = xs.min(), let hi = xs.max() else { return nil }
      return lo...hi
    }
  }
  /// Whether it overlaps a rectangle (touching is not overlapping). Polygons here are convex.
  func meets(_ r: CGRect) -> Bool {
    switch self {
    case .circle(let c, let radius):
      let dx = max(r.minX - c.x, c.x - r.maxX, 0), dy = max(r.minY - c.y, c.y - r.maxY, 0)
      return dx * dx + dy * dy < radius * radius
    case .polygon:
      guard let s = span(r.minY, r.maxY) else { return false }
      return s.upperBound > r.minX && s.lowerBound < r.maxX
    }
  }
}

/// One line of a stick's caption as the pad prints it: centred on `center`, at `size`, in a stretch
/// `room` wide (squeezed to it only when nothing smaller was left, which no shipped caption needs).
struct CaptionLine: Equatable {
  var text: String, center: CGPoint, size: CGFloat, room: CGFloat
}

extension PadLayout {
  /// How far a stick's caption keeps from the printed names, keys and wells round it, and from the body's edge.
  static let captionClearance: CGFloat = 4
  /// The pixel face's size whose capitals stand as tall as the printed SELECT, MENU and START: a
  /// stick's caption shrinks no smaller before it takes a second line.
  var captionFloor: CGFloat {
    let printed = Paint.rounded(keyNameSize, .bold).capHeight, pixel = SurfacePaint.font(100, true).capHeight / 100
    return pixel > 0 ? printed / pixel : keyNameSize
  }
  /// A stick's centre and well, for its caption.
  private func captionStick(_ id: String) -> (center: CGPoint, well: CGFloat)? {
    if let parts {
      guard let c = parts.controls.first(where: { $0.kind == .stick && $0.target == id }) else { return nil }
      return (c.center, parts.pods[c.element].well)
    }
    return (id == "stick.left" ? leftStick : id == "stick.right" ? rightStick : nil).map { ($0, stickWell) }
  }
  /// What is printed or pressed on the plastic: the face buttons (and their dish unless `dish` is
  /// false: their own captions sit in it), the D-pad's and the sticks' wells, the screen, SELECT,
  /// MENU and START with the longest name each prints, L3 and R3, the shoulders' names, L2 and R2
  /// inside the body and the brand; with `captions`, every caption's place but `id`'s.
  func printedShapes(besides id: String, dish: Bool = true, captions: Bool = true) -> [PrintedShape] {
    var out: [PrintedShape] = []
    func ink(_ path: CGPath) { let b = path.boundingBoxOfPath; if !b.isNull && b.width > 0 { out.append(.box(b)) } }
    if let parts {
      for e in parts.pods {
        if dish && e.dish > 0 { out.append(.circle(e.center, e.dish)) }
        if let plate = e.plate, dish { out.append(.box(CGRect(x: e.center.x - plate.half, y: e.center.y - plate.half, width: plate.half * 2, height: plate.half * 2))) }
        if e.type == .dpad { out.append(.circle(e.center, e.recess)) }
        if e.type == .stick { out.append(.circle(e.center, e.well)) }
      }
      for c in parts.controls where c.kind == .button {
        if c.radius != nil { out.append(.circle(c.center, c.cap)) } else if let w = c.width { out.append(.box(CGRect(x: c.center.x - w / 2, y: c.center.y - w / 2, width: w, height: w))) }
      }
    } else {
      if dish && faceDish > 0 { out.append(faceRise == nil ? .circle(face, faceDish) : .oval(faceDishBox)) }
      for c in facePositions.compactMap({ $0 }) { out.append(.circle(c, faceButtonRadius)) }
      if hasDpad { out.append(.circle(dpad, dpadRecess)) }
      for c in [leftStick, rightStick].compactMap({ $0 }) { out.append(.circle(c, stickWell)) }
    }
    out.append(.box(lcd.insetBy(dx: -8, dy: -8)))
    let brandInk = Paint.glyphs("Controller", font: Paint.rounded(brandSize, .heavy), center: .zero).boundingBoxOfPath
    let plusWidth = Paint.glyphs("+", font: Paint.rounded(brandSize * 1.05, .black), center: .zero).boundingBoxOfPath.width
    let brandWidth = brandInk.width + brandSize * 0.08 + plusWidth
    out.append(.box(CGRect(x: brand.x - brandWidth / 2, y: brand.y - brandInk.height / 2 - brandSize * 0.05, width: brandWidth, height: brandInk.height + brandSize * 0.1)))
    if kind != .console {
      for (key, isSelect, shown) in [(select, true, hasSelect), (start, false, hasStart)] where shown {
        // The key in its well, and the widest name it prints (SCAN QR, ENTER CODE...) along its lean.
        out.append(.capsule(key, pillLength + 6, pillThickness + 6, pillAngle))
        let names: [(String, CGFloat)] = isSelect ? [(tr("SELECT"), keyNameSize), (tr("SCAN QR"), keyNameSize), (tr("BACK"), keyNameSize), (tr("DISCONNECT"), 9)]
          : [(tr("START"), keyNameSize), (tr("ENTER CODE"), keyNameSize)]
        var w: CGFloat = 0, h: CGFloat = 0
        for (name, size) in names {
          let b = Paint.glyphs(name, font: Paint.rounded(size, .bold), center: .zero, tracking: 0.5, fit: 66).boundingBoxOfPath
          w = max(w, b.width); h = max(h, b.height)
        }
        out.append(.turned(labelCenter(below: key, gap: nameGap), w, h, pillAngle))
      }
      out.append(.circle(menu, menuRadius + 3))
      ink(Paint.glyphs(tr("MENU"), font: Paint.rounded(keyNameSize, .bold), center: CGPoint(x: menu.x, y: menu.y + menuRadius + (kind == .complete ? 11 : 13)), tracking: 0.5, fit: menuRadius * 2 + 24))
    }
    if hasShoulders && grips.count == 2 {
      for left in [true, false] {
        for trigger in triggers ? [false, true] : [false] {
          ink(Paint.glyphs((left ? "L" : "R") + (trigger ? "2" : ""), font: Paint.rounded(shoulderLabelSize(left: left, trigger: trigger), .black), center: shoulderLabel(left: left, trigger: trigger)))
        }
        if triggers && triggerStyle == .inner { let t = innerTrigger(left: left); out.append(.capsule(t.center, 90 + 12, 36 + 12, t.angle)) }
      }
    }
    if kind == .complete, parts == nil {
      for (word, c) in [("L3", leftStick), ("R3", rightStick)] {
        if let c { ink(Paint.glyphs(word, font: Paint.rounded(11, .heavy), center: CGPoint(x: c.x + stickWell * 0.82, y: c.y + stickWell * 0.86))) }
      }
    }
    for c in parts?.controls ?? [] where c.kind == .stick && c.control.press != nil {
      let r = c.radius ?? 0
      ink(Paint.glyphs(c.control.press == "stick.right.press" ? "R3" : "L3", font: Paint.rounded(11, .heavy), center: CGPoint(x: c.center.x + r * 0.82, y: c.center.y + r * 0.86)))
    }
    if captions { for (other, box) in captionBoxes where other != id && !other.hasPrefix("stick.") { out.append(.box(box)) } }
    return out
  }
  /// The body's outline as rings of points, its curves in short straight steps.
  static func outline(_ path: CGPath) -> [[CGPoint]] {
    var rings: [[CGPoint]] = [], ring: [CGPoint] = []
    path.applyWithBlock { e in
      let p = e.pointee.points, s = ring.last ?? .zero
      switch e.pointee.type {
      case .moveToPoint: if ring.count > 2 { rings.append(ring) }; ring = [p[0]]
      case .addLineToPoint: ring.append(p[0])
      case .addQuadCurveToPoint:
        for i in 1...24 { let t = CGFloat(i) / 24, u = 1 - t; ring.append(CGPoint(x: u * u * s.x + 2 * u * t * p[0].x + t * t * p[1].x, y: u * u * s.y + 2 * u * t * p[0].y + t * t * p[1].y)) }
      case .addCurveToPoint:
        for i in 1...32 {
          let t = CGFloat(i) / 32, u = 1 - t
          ring.append(CGPoint(x: u * u * u * s.x + 3 * u * u * t * p[0].x + 3 * u * t * t * p[1].x + t * t * t * p[2].x,
                              y: u * u * u * s.y + 3 * u * u * t * p[0].y + 3 * u * t * t * p[1].y + t * t * t * p[2].y))
        }
      case .closeSubpath: break
      @unknown default: break
      }
    }
    if ring.count > 2 { rings.append(ring) }
    return rings
  }
  /// How far the body (`outline`) reaches either side of x at the heights y0, y1 and between, `margin` inside its edge.
  static func bodySpan(_ outline: [[CGPoint]], x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, margin: CGFloat) -> ClosedRange<CGFloat>? {
    var lo = -CGFloat.infinity, hi = CGFloat.infinity
    for y in [y0, (y0 + y1) / 2, y1] {
      var xs: [CGFloat] = []
      for ring in outline {
        for i in ring.indices {
          let a = ring[i], b = ring[(i + 1) % ring.count]
          if (a.y > y) != (b.y > y) { xs.append(a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)) }
        }
      }
      xs.sort()
      guard let k = stride(from: 0, to: xs.count - 1, by: 2).first(where: { x >= xs[$0] && x <= xs[$0 + 1] }) else { return nil }
      lo = max(lo, xs[k] + margin); hi = min(hi, xs[k + 1] - margin)
    }
    return lo < hi ? lo...hi : nil
  }
  /// The clear stretch of the band y0...y1 that holds x, else the widest one that reaches into
  /// `near` (the stick's own width), inside `within` and at least `gap` from every shape.
  static func clearSpan(around x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, within: ClosedRange<CGFloat>, shapes: [PrintedShape], gap: CGFloat, near: ClosedRange<CGFloat>? = nil) -> ClosedRange<CGFloat>? {
    let blocked = shapes.compactMap { $0.span(y0 - gap, y1 + gap) }.map { ($0.lowerBound - gap, $0.upperBound + gap) }.sorted { $0.0 < $1.0 }
    var free: [ClosedRange<CGFloat>] = [], at = within.lowerBound
    for (lo, hi) in blocked where at < within.upperBound {
      if lo > at { free.append(at...min(lo, within.upperBound)) }
      at = max(at, hi)
    }
    if at < within.upperBound { free.append(at...within.upperBound) }
    free = free.filter { f in f.upperBound - f.lowerBound > 1 && (near.map { f.upperBound > $0.lowerBound && f.lowerBound < $0.upperBound } ?? true) }
    return free.first { $0.contains(x) } ?? free.max { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }
  }
  /// `word` on `lines` lines, or nil when it has too few breaks. Without `spaces`, it breaks only
  /// where a " · " stands (dropped at the break), grouping the pieces so the widest line is
  /// shortest. With `spaces`, used only when the dots give fewer lines: each piece on a line of its
  /// own, then the widest line broken between its words where that leaves the longer half shortest.
  static func captionBreaks(_ word: String, lines: Int, spaces: Bool, width: (String) -> CGFloat) -> [String]? {
    if lines == 1 { return spaces ? nil : [word] }
    let pieces = word.components(separatedBy: " · ").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    if !spaces {
      guard pieces.count >= lines else { return nil }
      var best: [String]?, bestWidth = CGFloat.greatestFiniteMagnitude
      func choose(_ from: Int, _ left: Int, _ done: [String]) {
        if left == 1 {
          let all = done + [pieces[from...].joined(separator: " · ")], w = all.map(width).max() ?? 0
          if w < bestWidth - 0.01 { best = all; bestWidth = w }
          return
        }
        for to in (from + 1)...(pieces.count - left + 1) { choose(to, left - 1, done + [pieces[from..<to].joined(separator: " · ")]) }
      }
      choose(0, lines, [])
      return best
    }
    guard pieces.count < lines else { return nil }
    var out = pieces
    while out.count < lines {
      guard let i = out.indices.filter({ out[$0].contains(" ") }).max(by: { width(out[$0]) < width(out[$1]) }) else { return nil }
      let words = out[i].split(separator: " ").map(String.init)
      guard words.count > 1 else { return nil }
      func longer(_ k: Int) -> CGFloat { max(width(words[..<k].joined(separator: " ")), width(words[k...].joined(separator: " "))) }
      let cut = (1..<words.count).min { longer($0) < longer($1) }!
      out[i] = words[..<cut].joined(separator: " "); out.insert(words[cut...].joined(separator: " "), at: i + 1)
    }
    return out
  }
  /// The most lines a stick's caption takes: past three it would read as a paragraph.
  static let captionMostLines = 3
  /// A stick's caption, printed in the clear stretch beside its stick: above the lower stick, below
  /// the upper one, as before, now bounded by the printed names, keys and wells round it and the
  /// body's edge as this layout places them, instead of a fixed 150 units. One line shrinks no
  /// smaller than the printed names; then it breaks into two lines at a " · " (the break that
  /// leaves the longer line shortest), then three; then between words as well; only then smaller.
  /// A person's own words are never cut. `width` measures a line at a size (the pixel face).
  func stickCaption(_ id: String, _ word: String, width: (String, CGFloat) -> CGFloat) -> [CaptionLine] {
    guard let box = captionBoxes[id] else { return [] }
    let base = box.height * 0.8, last = box.height * 0.48, floor = min(base, max(last, captionFloor)), gap = Self.captionClearance
    // A line's height for its size: the earlier box held one line at the base size.
    let lead = box.height / base
    let earlier = [CaptionLine(text: word, center: CGPoint(x: box.midX, y: box.midY), size: max(last, min(base, base * box.width / max(1, width(word, base)))), room: box.width)]
    guard let stick = captionStick(id) else { return earlier }
    let above = box.midY < stick.center.y, shapes = printedShapes(besides: id), body = Self.outline(bodyPath())
    let reach = (stick.center.x - stick.well)...(stick.center.x + stick.well)
    // The clear stretch for the line `i` places from the stick (0 nearest), lines `step` apart.
    func span(_ i: Int, _ step: CGFloat) -> ClosedRange<CGFloat>? {
      let near = above ? box.maxY - CGFloat(i) * step : box.minY + CGFloat(i) * step
      let y0 = above ? near - step : near, y1 = above ? near : near + step
      guard let inside = Self.bodySpan(body, x: stick.center.x, y0, y1, margin: gap) else { return nil }
      return Self.clearSpan(around: stick.center.x, y0, y1, within: inside, shapes: shapes, gap: gap, near: reach)
    }
    // The lines at a size, read from the top, each centred on the stick as far as its stretch
    // allows; nil if one does not fit (or, with `squeeze`, only if one has no stretch at all).
    func place(_ lines: [String], _ size: CGFloat, squeeze: Bool = false) -> [CaptionLine]? {
      let step = size * lead
      var out: [CaptionLine] = []
      for (j, text) in lines.enumerated() {
        let i = above ? lines.count - 1 - j : j
        guard let s = span(i, step) else { return nil }
        let room = s.upperBound - s.lowerBound, w = width(text, size)
        if w > room && !squeeze { return nil }
        let half = min(w, room) / 2, y = above ? box.maxY - (CGFloat(i) + 0.5) * step : box.minY + (CGFloat(i) + 0.5) * step
        out.append(CaptionLine(text: text, center: CGPoint(x: min(max(stick.center.x, s.lowerBound + half), s.upperBound - half), y: y), size: size, room: room))
      }
      return out
    }
    // The largest size from `top` down to `bottom`, in quarter steps, at which the lines fit.
    func fit(_ lines: [String], _ top: CGFloat, _ bottom: CGFloat) -> [CaptionLine]? {
      var size = top
      while size >= bottom - 0.001 { if let placed = place(lines, size) { return placed }; size -= 0.25 }
      return nil
    }
    var ways: [[String]] = []
    for spaces in [false, true] {
      for n in (spaces ? 2 : 1)...Self.captionMostLines {
        if let way = Self.captionBreaks(word, lines: n, spaces: spaces, width: { width($0, base) }), !ways.contains(way) { ways.append(way) }
      }
    }
    for lines in ways { if let placed = fit(lines, base, floor) { return placed } }
    // Nothing fits at the printed names' size: the largest size below it, then squeezed into the stretch.
    if let placed = ways.compactMap({ fit($0, floor - 0.25, last) }).max(by: { $0[0].size < $1[0].size }) { return placed }
    for lines in ways.reversed() { if let placed = place(lines, last, squeeze: true) { return placed } }
    return earlier
  }
  /// Where a caption in a fixed place is centred across: its place's middle, moved sideways only as
  /// far as it takes for its `ink` (as printed in the middle) to clear `shapes` beside it, at most
  /// half its place's width. Touching (half a unit) is not overlapping: L2's and R2's captions sit
  /// against their wells by design.
  static func captionCenterX(_ box: CGRect, ink: CGRect, shapes: [PrintedShape]) -> CGFloat {
    let spans = shapes.compactMap { $0.span(ink.minY + 0.5, ink.maxY - 0.5) }
    func clear(_ dx: CGFloat) -> Bool { !spans.contains { $0.upperBound > ink.minX + dx + 0.5 && $0.lowerBound < ink.maxX + dx - 0.5 } }
    if clear(0) { return box.midX }
    for d in 1...max(1, Int(box.width / 2) * 4) { for dx in [-CGFloat(d) / 4, CGFloat(d) / 4] where clear(dx) { return box.midX + dx } }
    return box.midX
  }
}
