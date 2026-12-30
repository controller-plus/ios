import UIKit

struct SurfaceStroke {
  var points: [CGPoint], color: String, width: CGFloat, stroke: Int?, sentUpTo = 0
}

/// One view, two retained drawing layers, and accessibility elements for the painted controls.
/// No text fields, keyboard views, scroll views, or system input methods are used.
final class GameSurfaceView: UIView {
  var hasLCD: Bool {
    func contains(_ node: SurfaceNode) -> Bool { node.type == "lcd" || node.children.contains(where:contains) }
    return desc.map { contains($0.root) } ?? false
  }
  /// The game asks for typed text on this screen.
  var hasKeyboard: Bool {
    func contains(_ node: SurfaceNode) -> Bool { node.type == "keyboard" || node.children.contains(where:contains) }
    return desc.map { contains($0.root) } ?? false
  }
  var notice: LCDNotice? { didSet { noticeScreen.notice = notice; setNeedsLayout(); rebuildAccessibility() } }
  var disconnects = false { didSet { disconnectKey.isHidden = !disconnects || !hasLCD; setNeedsLayout(); rebuildAccessibility() } }
  var onDisconnect: (() -> Void)?
  var onDetails: (() -> Void)?
  /// Independent of app focus: stale private state must never keep accepting game actions.
  var connectionSuspended = false { didSet {
    guard oldValue != connectionSuspended else { return }
    if connectionSuspended {
      // Release the host immediately. A finger still resting on a key can only lift it.
      let down = pointers.filter { $0.value.isCap }.mapValues { $0.id }
      cancelTouches()
      localPresses = down
      timer?.invalidate(); timer = nil
    }
    setNeedsLayout(); rebuildAccessibility(); redraw()
  } }
  private let noticeScreen = LCDScreen()
  private let noticeGlass = UIView()
  private lazy var disconnectKey = KeyButton(tr("DISCONNECT"),style:.dark) { [weak self] in self?.onDisconnect?() }
  var onEvent: ((String, [String: Any]) -> Void)?, onMenu: (() -> Void)?
  var onButton: ((Int, Bool) -> Void)?
  var onTimedButton: ((Int, Bool, Double?) -> Void)?
  private(set) var raw: [String: Any] = [:]
  private var lcdText: String { layout?.parts.contains { $0.node.type == "keyboard" && $0.node.inputEvent != nil } == true ? text.displayValue : text.value }
  private var touchAt: Double?
  var onGameAction: (() -> Void)?
  private var revealed = Set<String>()
  private var elementsByID: [String: Element] = [:]
  private let trackpad = SurfaceTrackpad()
  var theme = PadTheme.classic { didSet { if oldValue.id != theme.id { keyImages.removeAll(); shell.setNeedsDisplay(); redraw() } } }
  var playerLanguage = SurfaceKeyboard.shared.preferredLayout(L10n.keyboardLanguages) {
    didSet {
      guard playerLanguage != oldValue, let desc, keyboardRequest(desc.root) != nil else { return }
      resetBoard()
      updateLayout()
      redraw()
    }
  }
  /// Only the bundled older-desktop adapter uses its original 256-character text limit.
  var localTextLimit: Int?
  private(set) var desc: SurfaceDescription?, layout: SurfaceLayout?
  private(set) var text = KeyboardState(), strokes: [SurfaceStroke] = [], drawing: SurfaceStroke?
  private(set) var toggles: [String: String] = [:], page = "letters", language: String?
  private var strokeID = 0, flashSeen = Set<String>(), flash: SurfaceFlash?, flashAt: Double = 0, tipStart: Double = 0, receivedAt: Double = 0
  private var fit = ScreenFit(), signature = "", timer: Timer?, paused = false
  private var mapping = CGAffineTransform.identity
  func design(_ point: CGPoint) -> CGPoint { point.applying(mapping.inverted()) }
  private let shell = PartLayer(), live = PartLayer()
  /// One painted image per key place and state, replaced when what it shows changes (a live badge
  /// such as a timer must not pile up an image for every value it has shown).
  private var keyImages: [String: (look: String, image: UIImage)] = [:]
  private var pointers: [AnyHashable: Target] = [:]
  // IDs only. These contacts cannot run a command, even if pairing finishes before lift.
  private var localPresses: [AnyHashable: String] = [:]
  func isKeyDown(_ id: String) -> Bool {
    localPresses.values.contains(id) || pointers.values.contains { $0.id == id }
  }
  /// The keyboard's keys under a finger. A letter that Shift renamed stays down until its finger lifts.
  func boardKeysDown(_ part: SurfacePart) -> Set<String> {
    let held = pointers.values.filter { $0.kind == .board }
    guard !held.isEmpty else { return [] }
    return Set(boardHits(part).compactMap { key,rect in
      let now = Target(kind:.board,node:part.node,rect:rect,id:part.path + "/" + key.id,board:key,sheet:"\(language ?? "")/\(page)")
      return held.contains { $0.id == now.id || $0.renamed(now) } ? now.id : nil
    })
  }
  /// The glow round the body, as the gamepad has it.
  private let glow = BodyGlowLayer()
  private var accent: (source: Target, pointer: AnyHashable?, selected: String?)?
  /// The touch targets of the round MENU and quick keys beside each LCD: the accent chooser stays clear of them.
  private var roundKeys: [CGRect] {
    var out: [CGRect] = []
    for part in layout?.parts ?? [] where part.node.type == "lcd" && part.menu {
      let g = SurfacePaint.lcdGeometry(part.rect,quick:part.node.quick,minimum:part.node.keyMinimum)
      let s = g.quick != nil ? g.targetSize : max(g.radius*2+20,44/max(fit.scale,0.001))
      out.append(CGRect(x:g.menu.x-s/2,y:g.menu.y-s/2,width:s,height:s))
      if let quick = g.quick { out.append(CGRect(x:quick.x-s/2,y:quick.y-s/2,width:s,height:s)) }
    }
    return out
  }
  private var alternateKeys: [(key: BoardKey,rect:CGRect)] {
    guard let accent else { return [] }
    return SurfaceKeyboard.alternates(accent.source.board!,rect:accent.source.rect,bounds:CGRect(origin:.zero,size:fit.size),minimum:44/max(fit.scale,0.001),avoid:roundKeys)
  }
  /// Whether a glass of this screen says something of its own.
  var hasWords: Bool {
    func says(_ n: SurfaceNode) -> Bool { n.type == "lcd" && !(n.title.isEmpty && n.text.isEmpty && n.sub.isEmpty) || n.children.contains(where: says) }
    return desc.map { says($0.root) } == true
  }
  func openAlternates(_ source: Target, pointer: AnyHashable? = nil) { accent = (source,pointer,nil); rebuildAccessibility();redraw() }
  private let keyboard = SurfaceKeyboard.shared
  /// Gestures: holds being timed, touches whose hold already fired, and a tap waiting for its pair.
  private var holdTimers: [AnyHashable: Timer] = [:], held: Set<AnyHashable> = []
  private var pendingTap: (id: String, timer: Timer, fire: () -> Void)?
  private var accessibleReleases: [Int: DispatchWorkItem] = [:]
  #if DEBUG
  var captureTime: Double?
  var captureEvents: [[String: Any]] = [] { didSet { rebuildAccessibility() } }
  #endif
  private var now: Double {
    #if DEBUG
    if let captureTime { return receivedAt + captureTime }
    #endif
    return CACurrentMediaTime()
  }
  override init(frame: CGRect) {
    super.init(frame: frame)
    isMultipleTouchEnabled = true; backgroundColor = .black
    shell.painter = { [weak self] ctx in guard let self, let layout = self.layout else { return }; SurfacePaint.shell(ctx, layout, self.fit, self.theme) }
    live.painter = { [weak self] ctx in self?.paint(ctx) }
    layer.addSublayer(glow); layer.addSublayer(shell); layer.addSublayer(live)
    noticeGlass.isUserInteractionEnabled = false; noticeGlass.layer.cornerRadius = 7
    noticeGlass.accessibilityIdentifier = "surface-notice-glass"
    noticeScreen.layer.cornerRadius = 7; noticeScreen.clipsToBounds = true
    noticeGlass.isHidden = true
    addSubview(noticeGlass); addSubview(noticeScreen); addSubview(disconnectKey)
    noticeScreen.isHidden = true; disconnectKey.isHidden = true
    disconnectKey.title.font = Theme.pixel(9,bold:true); disconnectKey.accessibilityIdentifier = "surface-disconnect"
    noticeScreen.onStatus = { [weak self] in self?.onDetails?() }
    trackpad.onEvent = { [weak self] name, payload in self?.onEvent?(name,payload) }
    trackpad.onChanged = { [weak self] in self?.redraw() }
    isAccessibilityElement = false
    registerForTraitChanges([UITraitSceneCaptureState.self]) { (view: GameSurfaceView, _: UITraitCollection) in
      view.captureStateChanged()
    }
    NotificationCenter.default.addObserver(self, selector: #selector(captureStateChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(suspend), name: UIApplication.willResignActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  deinit { timer?.invalidate(); NotificationCenter.default.removeObserver(self) }
  override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { timer?.invalidate(); timer = nil; cancelTouches() } else { captureStateChanged(); redraw() } }
  override var isHidden: Bool { didSet { if isHidden { timer?.invalidate(); timer = nil; cancelTouches() } else { noticeScreen.noticeView.setNeedsLayout(); redraw() } } }
  @objc func suspend() { paused = true; timer?.invalidate(); timer = nil; cancelTouches() }
  @objc func resume() { paused = false; noticeScreen.noticeView.setNeedsLayout(); redraw() }
  private var screenCaptured: Bool {
    traitCollection.sceneCaptureState == .active || (window?.screen ?? UIScreen.main).isCaptured
  }
  func secretCovered(_ part: SurfacePart) -> Bool {
    part.node.secret && (paused || connectionSuspended || screenCaptured || !revealed.contains(part.path) && !pointers.values.contains { $0.kind == .reveal && $0.id == part.path })
  }
  @objc private func captureStateChanged() {
    if screenCaptured { revealed = [] }
    rebuildAccessibility()
    live.setNeedsDisplay()
    // Replace a retained revealed frame as soon as capture starts, even on an otherwise idle LCD.
    live.displayIfNeeded()
  }
  func stop() { timer?.invalidate(); timer = nil; cancelTouches(); drawing = nil }
  func cancelTouches() {
    // Detach timers and contacts before invoking application callbacks.
    let old = Array(pointers.values), accessible = Set(accessibleReleases.keys)
    accessibleReleases.values.forEach { $0.cancel() }; accessibleReleases.removeAll()
    accent = nil; revealed = []; pointers.removeAll(); localPresses.removeAll(); clearGestures()
    SurfaceSteps.run([
      { self.trackpad.cancel() },
      { if let target = old.first(where: { $0.kind == .draw }) { self.finishDrawing(target.node) } }
    ] + Set(old.compactMap { $0.key?.button }).union(accessible).map { index in { self.buttonInput(index,false) } })
    rebuildAccessibility(); live.setNeedsDisplay()
  }
  private func keyboardRequest(_ node: SurfaceNode) -> String? {
    if node.type == "keyboard" { return node.language }
    for child in node.children { if let tag = keyboardRequest(child) { return tag } }
    return nil
  }
  private func resetBoard() {
    cancelTouches()
    text.commit()
    text.shift = false
    language = nil
    page = "letters"
  }
  @discardableResult func show(_ input: Any?) -> Bool {
    guard let next = SurfaceModel.normalize(input) else { return false }
    let fresh = desc?.id != next.id, wasTurn = desc?.turn?.you == true
    if !fresh {
      if let previous = desc, keyboardRequest(previous.root) != keyboardRequest(next.root) { resetBoard() }
      var buttons: [String: Int] = [:], pads: [String:SurfaceNode] = [:]
      func walk(_ node: SurfaceNode, _ path: [Int]) {
        if node.type == "trackpad", node.enabled { pads[path.map(String.init).joined(separator:".")] = node }
        for key in node.keys where !key.disabled {
          if let button = key.button { buttons[path.map(String.init).joined(separator:".") + "/" + key.id] = button }
        }
        for (index, child) in node.children.enumerated() { walk(child,path + [index]) }
      }
      walk(next.root,[])
      if pointers.values.contains(where: { p in
        if p.kind == .pad {
          guard let n = pads[p.id] else { return true }
          return n.event != p.node.event || n.clickEvent != p.node.clickEvent || n.scrollEvent != p.node.scrollEvent || n.touchEvent != p.node.touchEvent
        }
        return p.key?.button != nil && buttons[p.id] != p.key?.button
      }) { cancelTouches() }
    }
    if fresh {
      cancelTouches()
      pointers.removeAll(); clearGestures(); text = KeyboardState(); strokes = []; drawing = nil; strokeID = 0; toggles = [:]; page = "letters"; language = nil
      func walk(_ n: SurfaceNode) { for key in n.keys { if let toggle = key.toggle, key.selected { toggles[toggle] = key.id } }; n.children.forEach(walk) }
      walk(next.root); tipStart = CACurrentMediaTime()
    }
    timer?.invalidate(); timer = nil
    desc = next; receivedAt = CACurrentMediaTime()
    raw = input as? [String: Any] ?? [:]
    func flashes(_ n: SurfaceNode) { if let f = n.flash, !flashSeen.contains(f.id) { flashSeen.insert(f.id); flash = f; flashAt = receivedAt }; n.children.forEach(flashes) }
    flashes(next.root)
    if next.turn?.you == true && !wasTurn { Haptics.shared.play(.button) }
    updateLayout(); redraw(); return true
  }
  private func buttonInput(_ index: Int, _ down: Bool) { onButton?(index,down); onTimedButton?(index,down,touchAt) }
  /// Patches replace display fields only; geometry, pointers, text and paper keep their state.
  @discardableResult func patch(_ input: Any?) -> Bool {
    guard let merged = SurfaceModel.patched(raw,input), let next = SurfaceModel.normalize(merged),
      let patch = input as? [String: Any] else { return false }
    let changedKeys = patch["keys"] as? [String: [String: Any]] ?? [:]
    func visit(_ n: SurfaceNode) {
      for k in n.keys {
        if changedKeys[k.id]?.keys.contains("selected") == true, let group = k.toggle {
          if k.selected { toggles[group] = k.id } else if toggles[group] == k.id { toggles.removeValue(forKey:group) }
        }
      }
      if let id = n.id, let fields = (patch["parts"] as? [String: [String: Any]])?[id], fields.keys.contains("flash") {
        if let f = n.flash, !flashSeen.contains(f.id) { flashSeen.insert(f.id); flash = f; flashAt = now }
        else if n.flash == nil { flash = nil }
      }
      n.children.forEach(visit)
    }
    visit(next.root)
    raw = merged; desc = next
    updateLayout(); redraw(); return true
  }
  /// The game's picture. A phone that only watches (`watching`) shows it as it is now; one that draws
  /// takes it once, for the strokes made before it joined, and keeps its own from there.
  func shared(_ shared: [String: Any], watching: Bool = false) {
    guard drawing == nil, let canvas = shared["canvas"] as? [[String: Any]] else { return }
    if (watching || strokes.isEmpty) && !canvas.isEmpty {
      strokes = canvas.compactMap { s in
        guard let raw = s["points"] as? [[Double]] else { return nil }
        let points = raw.compactMap { p -> CGPoint? in guard p.count == 2, p.allSatisfy({ $0.isFinite }) else { return nil }; return CGPoint(x: max(0,min(1,p[0])),y:max(0,min(1,p[1]))) }
        return SurfaceStroke(points: points, color: SurfaceModel.color(s["color"]) ?? "#292d37", width: SurfaceModel.number(s["width"],1,24,4), stroke: SurfaceModel.integer(s["stroke"]))
      }
      // IDs must stay unique after a reconnect, so undo refers to the new stroke only.
      strokeID = max(strokeID, strokes.compactMap(\.stroke).max() ?? 0)
      redraw()
    } else if !strokes.isEmpty && canvas.isEmpty { strokes = []; redraw() }
  }
  override func layoutSubviews() { super.layoutSubviews(); updateLayout() }
  override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
  private func updateLayout() {
    guard let desc, bounds.width > 1, bounds.height > 1 else { return }
    let turned = bounds.height > bounds.width, safe = safeAreaInsets
    let insets = turned ? UIEdgeInsets(top:safe.right,left:safe.top,bottom:safe.left,right:safe.bottom) : safe
    var next = SurfaceModel.fit(width: bounds.width, height: bounds.height, side: max(insets.left,insets.right), bottom: insets.bottom)
    next.squarePhone = ScreenFit.isSquarePhone(bounds.size)
    let nextMapping = turned ? CGAffineTransform(a:0,b:next.scale,c:-next.scale,d:0,tx:bounds.width,ty:0)
      : CGAffineTransform(scaleX:next.scale,y:next.scale)
    if let island = Island.rect(in: self) { next.island = island.applying(nextMapping.inverted()) }
    let nextLayout = SurfaceModel.layout(desc,next,top:insets.top)
    // Static content depends on geometry, type, and tray shape, never timer/entry values.
    let sig = "\(next)|\(nextMapping)|\(theme.id)|" + nextLayout.parts.map { p in "\(p.node.type):\(p.rect):\(p.node.shape):\(p.node.columns ?? 0):\(p.node.keys.count):\(p.node.quick?.id ?? ""):\(p.menu)" }.joined(separator:"|")
    let changed = sig != signature
    fit = next; mapping = nextMapping; layout = nextLayout
    if changed {
      signature = sig; keyImages.removeAll()
      var m = mapping
      glow.show([SurfacePaint.plate(nextLayout)].compactMap { $0.copy(using:&m) },size:bounds.size,unit:next.scale,theme:theme)
      for layer in [shell,live] { layer.mapping = mapping; layer.frame = bounds; layer.contentsScale = window?.screen.scale ?? UIScreen.main.scale; layer.setNeedsDisplay() }
    }
    rebuildAccessibility(); redraw()
    // Status occupies existing LCD glass, above every live readout and private cover.
    // The surface geometry, menu key and all game controls keep their exact frames.
    noticeScreen.isHidden = notice == nil || !hasLCD
    noticeGlass.isHidden = notice == nil || !hasLCD
    disconnectKey.isHidden = !disconnects || !hasLCD
    if let part = nextLayout.parts.filter({ $0.node.type == "lcd" }).max(by: { $0.rect.width*$0.rect.height < $1.rect.width*$1.rect.height }) {
      let glass = SurfacePaint.lcdGeometry(part.rect,withMenu:part.menu,quick:part.node.quick,minimum:part.node.keyMinimum).glass.applying(CGAffineTransform(scaleX:next.scale,y:next.scale))
      func place(_ view: UIView, _ rect: CGRect) {
        view.bounds = CGRect(origin:.zero,size:rect.size)
        view.center = turned ? CGPoint(x:bounds.width-rect.midY,y:rect.midX) : CGPoint(x:rect.midX,y:rect.midY)
        view.transform = turned ? CGAffineTransform(rotationAngle:.pi/2) : .identity
      }
      let keyHeight: CGFloat = disconnects ? min(44,glass.height*0.42) : 0
      place(noticeGlass,glass); noticeGlass.backgroundColor = theme.lcdBack
      place(noticeScreen,CGRect(x:glass.minX,y:glass.minY,width:glass.width,height:max(1,glass.height-keyHeight)))
      noticeScreen.style = LCDScreen.Style(back:theme.lcdBack,ink:theme.lcdInk,glow:theme.lcdGlow)
      noticeScreen.isHidden = notice == nil
      place(disconnectKey,CGRect(x:glass.midX-min(116,glass.width-8)/2,y:glass.maxY-keyHeight,width:min(116,glass.width-8),height:keyHeight))
    }
  }
  func boardKeys(_ part: SurfacePart) -> [(key: BoardKey, rect: CGRect)] {
    if language == nil { language = keyboard.languages(part.node,player:playerLanguage).first ?? "en" }
    return keyboard.keys(part.node,rect:part.rect,language:language ?? "en",player:playerLanguage,page:page,shift:text.shift)
  }
  /// What a letter key prints: the painter draws key words in English capitals, so a layout's
  /// letters arrive in that layout's capitals first. The Turkish layout's i and ı then print as İ
  /// and I, never as two I keys; the English layout's i prints I on a Turkish phone too. Screen
  /// readers keep the key's own letter (`boardLook`).
  static func printedLetters(_ key: BoardKey, _ label: String, language: String?) -> String {
    key.kind == "char" ? key.text.uppercased(with:Locale(identifier:language ?? "en")) : label
  }
  private func boardLook(_ k: BoardKey, _ n: SurfaceNode) -> SurfaceKey {
    var look = SurfaceKey(id:k.id,disabled:!n.enabled)
    switch k.kind {
    case "char": look.label = n.charset == "letters" ? k.text.uppercased(with: Locale(identifier:language ?? "en")) : k.text
    case "enter": look.label = n.inputEvent == nil ? n.submitLabel : tr("ENTER"); look.color = desc?.accent ?? "#2f9b55"
    case "delete", "shift": look.icon = k.kind
    case "page": look.label = page == "letters" ? (n.charset == "text" ? "?123" : String(UnicodeScalar(0x2192)!)) : "ABC"
    case "language": look.icon = "globe"
    default: break
    }
    return look
  }
  private func paintKey(_ ctx: CGContext, _ key: SurfaceKey, _ r: CGRect, _ shape: String, _ down: Bool, _ selected: Bool = false) {
    guard r.width > 0, r.height > 0 else { return }
    // Everything the painter draws: a live badge (a timer, a count) or a new fill repaints.
    let look = "\(key.label)|\(key.icon ?? "")|\(key.color ?? "")|\(key.tool ?? "")|\(key.size ?? 0)|\(key.disabled)|\(key.fill)|\(key.badge ?? "")|\(key.badgeTone ?? "")|\(key.labelSize)"
    let slot = "\(key.id)|\(r)|\(shape)|\(down)|\(selected)"
    let pad: CGFloat = 22
    let image: UIImage
    if let cached = keyImages[slot], cached.look == look { image = cached.image }
    else {
      let format = UIGraphicsImageRendererFormat(); format.scale = UIScreen.main.scale; format.opaque = false
      image = UIGraphicsImageRenderer(size:CGSize(width:(r.width + pad * 2) * fit.scale,height:(r.height + pad * 2) * fit.scale),format:format).image { context in context.cgContext.scaleBy(x:fit.scale,y:fit.scale); SurfacePaint.key(context.cgContext,key,CGRect(x:pad,y:pad,width:r.width,height:r.height),theme,shape:shape,pressed:down,selected:selected) }
      if keyImages.count > 400 { keyImages.removeAll() }; keyImages[slot] = (look, image)
    }
    if let cg = image.cgImage {
      ctx.saveGState(); ctx.translateBy(x:r.minX - pad,y:r.maxY + pad); ctx.scaleBy(x:1,y:-1); ctx.draw(cg,in:CGRect(x:0,y:0,width:r.width + pad * 2,height:r.height + pad * 2)); ctx.restoreGState()
    }
  }
  private func paint(_ ctx: CGContext) {
    guard let desc, let layout else { return }
    let time = now
    var blink = Int(time / 0.48) % 2 == 0
    #if DEBUG
    if captureTime != nil { blink = true }
    #endif
    var glowTime = time
    #if DEBUG
    if let captureTime { glowTime = captureTime }
    #endif
    if desc.turn?.you == true { SurfacePaint.turnGlow(ctx,layout,desc.turn!.color,glowTime / 0.38) }
    let board = layout.parts.first { $0.node.type == "keyboard" }?.node
    if flash != nil && time - flashAt > 1.4 { flash = nil }
    for part in layout.parts {
      let n = part.node, r = part.rect
      switch n.type {
      case "lcd":
        let tip = n.tips.isEmpty ? "" : n.tips[max(0,Int((time - tipStart) / 4.5)) % n.tips.count]
        let entry = n.entry && board != nil ? lcdText.map(String.init) : nil
        if connectionSuspended {
          var offline = SurfaceNode(type:"lcd")
          offline.title = notice?.code ?? "N3"; offline.text = tr("CONTROLS PAUSED")
          SurfacePaint.lcd(ctx,r,theme,offline,SurfacePaint.Live(menu:part.menu))
        }
        else if secretCovered(part) { SurfacePaint.secretCover(ctx,r,theme,n.cover,part.menu,quick:n.quick,minimum:n.keyMinimum) }
        else { SurfacePaint.lcd(ctx,r,theme,n,SurfacePaint.Live(turn:desc.turn,menu:part.menu,blink:blink,entry:entry,slots:board?.slots,tip:tip,timerLeft:n.timer.map { SurfaceModel.timerLeft($0,receivedAt:receivedAt,now:time) },flash:flash,flashAge:time - flashAt)) }
        if part.menu { let g = SurfacePaint.lcdGeometry(r,quick:n.quick,minimum:n.keyMinimum); SurfacePaint.menu(ctx,g,theme,pointers.values.contains { $0.kind == .menu });if let quick = n.quick { SurfacePaint.quickKey(ctx,g,theme,quick,isKeyDown(quick.id)) } }
      case "keys":
        let grid = SurfaceModel.keyGrid(n,r), label = n.shape == "screen" ? SurfacePaint.gridLabel(grid) : 0
        for (key,rect) in grid { var look = key; look.labelSize = label; look.disabled = connectionSuspended || key.disabled || key.send.map { toggles[$0] == nil } == true; paintKey(ctx,look,rect,n.shape,isKeyDown(part.path + "/" + key.id),key.toggle.map { toggles[$0] == key.id } ?? key.selected) }
      case "keyboard":
        let down = boardKeysDown(part)
        for (key,rect) in boardKeys(part) where key.kind != "gap" { var look = boardLook(key,n); look.disabled = look.disabled || connectionSuspended; look.label = Self.printedLetters(key,look.label,language:language); paintKey(ctx,look,rect,"square",down.contains(part.path + "/" + key.id) || isKeyDown(part.path + "/" + key.id)) }
      case "trackpad":
        SurfacePaint.trackpadTouches(ctx,r,trackpad.fingers.values.map(\.at),dragging:trackpad.dragging)
      case "canvas":
        SurfacePaint.strokes(ctx,r,strokes + (drawing.map { [$0] } ?? []))
        if !n.enabled { SurfacePaint.paperNote(ctx,r,"") } else if let ink = n.ink, ink.value <= 0 { SurfacePaint.paperNote(ctx,r,L10n.current.capitals("Out of ink")) }
      default: break
      }
    }
    for (key,rect) in alternateKeys {
      SurfacePaint.fill(ctx,SurfacePaint.rr(rect,6),theme.bodyTop.withAlphaComponent(1))
      var look = boardLook(key,accent!.source.node); look.label = Self.printedLetters(key,look.label,language:language)
      paintKey(ctx,look,rect,"square",accent?.selected == key.text)
    }
  }
  private func redraw() {
    updateLiveAccessibility()
    live.setNeedsDisplay()
    guard timer == nil, !paused, !connectionSuspended, !isHidden, window != nil, let desc, let layout else { return }
    #if DEBUG
    if captureTime != nil { return }
    #endif
    // Static surfaces sleep. Smooth glow/flash runs at 30 Hz, timers at 10 Hz; entry cursors
    // and rotating tips wake only at their next visible transition.
    let time = now
    var delay: Double?
    if desc.turn?.you == true || (flash != nil && time - flashAt <= 1.4) { delay = 1 / 30 }
    for p in layout.parts where p.node.type == "lcd" {
      if let t = p.node.timer, SurfaceModel.timerLeft(t,receivedAt:receivedAt,now:time) > 0 { delay = min(delay ?? 1,0.1) }
      if p.node.entry { delay = min(delay ?? 1,0.48 - time.truncatingRemainder(dividingBy:0.48) + 0.001) }
      if p.node.tips.count > 1 { delay = min(delay ?? 5,4.5 - max(0,time - tipStart).truncatingRemainder(dividingBy:4.5) + 0.001) }
    }
    if let delay { timer = Timer.scheduledTimer(withTimeInterval:max(0.01,delay),repeats:false) { [weak self] _ in guard let self else { return }; self.timer = nil; self.redraw() } }
  }
  enum TargetKind { case menu, quick, key, board, draw, reveal, pad, alternate, alternates }
  struct Target {
    var kind: TargetKind, node: SurfaceNode, rect: CGRect, id: String, key: SurfaceKey? = nil, board: BoardKey? = nil, sheet = ""
    var isCap: Bool { kind == .key || kind == .board || kind == .quick }
    /// The same letter key with another letter: Shift turns itself off after one, under a finger that is already on the next.
    func renamed(_ now: Target) -> Bool {
      board?.kind == "char" && now.board?.kind == "char" && kind == .board && now.kind == .board && sheet == now.sheet && rect == now.rect
    }
  }
  private func keyHits(_ n: SurfaceNode, _ r: CGRect) -> [(key:SurfaceKey,rect:CGRect)] {
    let grid = SurfaceModel.keyGrid(n,r), hits = ControllerGeometry.touchRects(grid.map(\.rect),minimum:44/max(fit.scale,0.001),bounds:r,slop:8)
    return grid.enumerated().map { i,k in (k.key,hits[i]) }
  }
  private func boardHits(_ part: SurfacePart) -> [(key:BoardKey,rect:CGRect)] {
    let grid = boardKeys(part), hits = ControllerGeometry.touchRects(grid.map(\.rect),minimum:44/max(fit.scale,0.001),bounds:part.rect,slop:3.5)
    return grid.enumerated().map { i,k in (k.key,hits[i]) }
  }
  func target(_ p: CGPoint) -> Target? { hit(p, includePausedKeys: false) }
  private func hit(_ p: CGPoint, includePausedKeys: Bool) -> Target? {
    guard let layout else { return nil }
    if !connectionSuspended, let accent {
      for (key,rect) in alternateKeys where rect.contains(p) { return Target(kind:.alternate,node:accent.source.node,rect:rect,id:"alternate:"+key.text,board:key) }
    }
    for part in layout.parts {
      let n = part.node, r = part.rect
      if n.type == "lcd" {
        let g = SurfacePaint.lcdGeometry(r,withMenu:part.menu,quick:n.quick,minimum:n.keyMinimum)
        if part.menu && g.quick == nil && hypot(p.x - g.menu.x,p.y - g.menu.y) <= max(g.radius + 10,22/max(fit.scale,0.001)) { return Target(kind:.menu,node:n,rect:CGRect(x:g.menu.x - g.radius,y:g.menu.y - g.radius,width:g.radius * 2,height:g.radius * 2),id:"menu") }
        if part.menu, let quick = n.quick, let center = g.quick {
          let menuRect = CGRect(x:g.menu.x-g.targetSize/2,y:g.menu.y-g.targetSize/2,width:g.targetSize,height:g.targetSize)
          if menuRect.contains(p) { return Target(kind:.menu,node:n,rect:menuRect,id:"menu") }
          let rect = CGRect(x:center.x-g.targetSize/2,y:center.y-g.targetSize/2,width:g.targetSize,height:g.targetSize)
          if (!connectionSuspended || includePausedKeys) && rect.contains(p) { return Target(kind:.quick,node:n,rect:rect,id:quick.id,key:quick) }
        }
        if connectionSuspended { continue }
        if n.secret && g.glass.insetBy(dx:-4,dy:-4).contains(p) { return Target(kind:.reveal,node:n,rect:g.glass,id:part.path) }
      } else if connectionSuspended && !(includePausedKeys && (n.type == "keys" || n.type == "keyboard")) { continue }
      else if n.type == "keys", r.insetBy(dx:-6,dy:-6).contains(p) {
        let best = keyHits(n,r).filter { $0.rect.contains(p) }.min { hypot(p.x - $0.rect.midX,p.y - $0.rect.midY) < hypot(p.x - $1.rect.midX,p.y - $1.rect.midY) }
        if let best, !best.key.disabled, !(best.key.send.map { toggles[$0] == nil } ?? false) { return Target(kind:.key,node:n,rect:best.rect,id:part.path + "/" + best.key.id,key:best.key) }
      } else if n.type == "canvas", r.insetBy(dx:-4,dy:-4).contains(p), n.enabled, (n.ink?.value ?? 1) > 0 { return Target(kind:.draw,node:n,rect:r,id:part.path) }
      else if n.type == "trackpad", n.enabled, r.insetBy(dx:-4,dy:-4).contains(p) { return Target(kind:.pad,node:n,rect:r,id:part.path) }
      else if n.type == "keyboard", n.enabled, r.insetBy(dx:-4,dy:-4).contains(p) {
        for (key,rect) in boardHits(part) where key.kind != "gap" && rect.contains(p) { return Target(kind:.board,node:n,rect:rect,id:part.path + "/" + key.id,board:key,sheet:"\(language ?? "")/\(page)") }
      }
    }
    return nil
  }
  func activate(_ target: Target) {
    guard !connectionSuspended || target.kind == .menu else { return }
    let n = target.node
    switch target.kind {
    case .menu: onMenu?()
    case .quick: if let key = n.quick, let event = key.event { cancelTouches(); onEvent?(event,key.payload) }
    case .alternate:
      let source = accent?.source, pointer = accent?.pointer; accent = nil
      if let pointer { pointers.removeValue(forKey:pointer); holdTimers.removeValue(forKey:pointer)?.invalidate() }
      // The choice types as a board key however the chooser was opened (a held key or the spoken control).
      if var source { source.kind = .board; source.board = target.board; activate(source) }
    case .alternates: openAlternates(target)
    case .key:
      guard let k = target.key else { return }
      if let event = k.event, let board = layout?.parts.first(where: { $0.node.type == "keyboard" && $0.node.inputEvent == event }), let key = k.payload["key"] as? String {
        let result = keyboard.live(text,BoardKey(kind:["Backspace":"delete","Enter":"enter"][key] ?? key));text = result.0;if let payload = result.1 { onEvent?(board.node.inputEvent!,payload) };rebuildAccessibility();redraw();return
      }
      if let group = k.toggle { toggles[group] = k.id }
      let canvas = layout?.parts.first { $0.node.type == "canvas" }?.node
      if k.tool == "undo", let canvas, let last = strokes.popLast() {
        if let id = last.stroke { strokes.removeAll { $0.stroke == id } }
        onEvent?(canvas.undoEvent ?? "undo",["stroke":last.stroke as Any? ?? NSNull()])
      } else if k.tool == "clear", let canvas { strokes = []; onEvent?(canvas.clearEvent ?? "clear",[:]) }
      else if let event = k.event, let group = k.send {
        if let picked = layout?.parts.flatMap({ $0.node.keys }).first(where: { $0.toggle == group && $0.id == toggles[group] }) { var payload = k.payload; payload["target"] = picked.value ?? picked.id; onEvent?(event,payload) }
      } else if let event = k.event, k.gestures.contains("double") {
        // A tap waits briefly for a second tap on the same key: that pair is a double tap.
        if let pending = pendingTap, pending.id == k.id {
          pending.timer.invalidate(); pendingTap = nil
          var payload = k.payload; payload["gesture"] = "double"; onEvent?(event,payload)
        } else {
          if let pending = pendingTap { pending.timer.invalidate(); pending.fire() }
          let payload = k.payload, fire: () -> Void = { [weak self] in self?.onEvent?(event,payload) }
          let timer = Timer.scheduledTimer(withTimeInterval:0.28,repeats:false) { [weak self] _ in Task { @MainActor in self?.pendingTap = nil; fire() } }
          pendingTap = (k.id,timer,fire)
        }
      } else if let event = k.event { onEvent?(event,k.payload) }
    case .board:
      guard let k = target.board else { return }
      if let event = n.inputEvent, !["page","language"].contains(k.kind) {
        let result = keyboard.live(text,k);text = result.0;if let payload = result.1 { onEvent?(event,payload) }
      } else if k.kind == "enter" {
        let value = text.value.trimmingCharacters(in:.whitespacesAndNewlines)
        if !value.isEmpty { onEvent?(n.submitEvent,["text":value]); text = KeyboardState() }
      } else if k.kind == "page" { page = page == "letters" ? "symbols" : "letters" }
      else if k.kind == "language" {
        let languages = keyboard.languages(n,player:playerLanguage), index = languages.firstIndex(of:language ?? "") ?? -1
        text = keyboard.apply(text,k); language = languages[(index + 1) % languages.count]; page = "letters"
      } else { text = keyboard.apply(text,k,maxLength:localTextLimit ?? n.slots ?? n.maxLength) }
    case .draw, .reveal, .pad: break
    }
    rebuildAccessibility(); redraw()
  }
  private func norm(_ p: CGPoint, _ r: CGRect) -> CGPoint {
    func round(_ n: CGFloat) -> CGFloat { (max(0,min(1,n)) * 1000).rounded() / 1000 }
    return CGPoint(x:round((p.x - r.minX) / max(1,r.width)),y:round((p.y - r.minY) / max(1,r.height)))
  }
  private func toolValue(_ tool: String) -> Any? {
    for part in layout?.parts ?? [] { for k in part.node.keys { if k.tool == tool, let group = k.toggle, toggles[group] == k.id { return k.value } } }
    return nil
  }
  func beginDrawing(_ p: CGPoint, _ target: Target) {
    guard drawing == nil else { return }
    strokeID += 1
    drawing = SurfaceStroke(points:[norm(p,target.rect)],color:toolValue("color") as? String ?? "#292d37",width:(toolValue("width") as? Double).map { CGFloat($0) } ?? 4,stroke:strokeID)
  }
  func moveDrawing(_ points: [CGPoint], _ target: Target) {
    guard var d = drawing else { return }
    for p in points { let q = norm(p,target.rect); if let last = d.points.last, hypot(q.x - last.x,q.y - last.y) >= 0.004 { d.points.append(q) } }
    drawing = d
    if d.points.count - d.sentUpTo >= 16 { sendStroke(target.node,final:false) }; redraw()
  }
  private func sendStroke(_ node: SurfaceNode, final: Bool) {
    guard !connectionSuspended else { return }
    guard var d = drawing else { return }
    let points = Array(d.points.dropFirst(max(0,d.sentUpTo - 1)))
    guard !points.isEmpty, points.count > 1 || final else { return }
    for i in stride(from:0,to:points.count,by:19) {
      let chunk = Array(points[i..<min(i + 20,points.count)]).map { [Double($0.x),Double($0.y)] }
      onEvent?(node.event,["points":chunk,"color":d.color,"width":Double(d.width),"stroke":d.stroke ?? 0])
    }
    d.sentUpTo = d.points.count; drawing = d
  }
  func finishDrawing(_ node: SurfaceNode) { if drawing != nil { sendStroke(node,final:true); if let drawing { strokes.append(drawing) }; drawing = nil; rebuildAccessibility(); redraw() } }
  private func point(_ t: UITouch) -> CGPoint { design(t.location(in:self)) }
  func beginTouch(_ id: AnyHashable, at p: CGPoint) {
    guard !paused, let target = hit(p, includePausedKeys: true) else { return }
    if connectionSuspended && target.isCap {
      localPresses[id] = target.id
      PressFeedback.press(target.kind == .board ? .small : .button)
      redraw()
      return
    }
    if target.kind == .draw { guard drawing == nil else { return }; beginDrawing(p,target) }
    else if target.kind == .pad { trackpad.scale = fit.scale; trackpad.begin(id,node:target.node,point:p) }
    else if target.kind != .reveal { PressFeedback.press(target.kind == .board ? .small : .button) }
    if let index = target.key?.button, !pointers.values.contains(where:{ $0.key?.button == index }) { buttonInput(index,true) }
    // Count one accepted press or stroke, never movement samples, text or repeats.
    if target.kind == .key || target.kind == .draw { onGameAction?() }
    pointers[id] = target
    if target.kind == .board, target.board?.alt.isEmpty == false {
      holdTimers[id] = Timer.scheduledTimer(withTimeInterval:0.45,repeats:false) { [weak self] _ in
        guard let self, self.pointers[id]?.id == target.id else { return }; self.openAlternates(target,pointer:id)
      }
    } else if target.kind == .board && target.node.inputEvent != nil || target.key?.repeats == true {
      activate(target); held.insert(id)
      if target.board?.kind == "delete" || target.key?.repeats == true {
        holdTimers[id] = Timer.scheduledTimer(withTimeInterval:0.4,repeats:false) { [weak self] _ in
          guard let self, self.pointers[id]?.id == target.id, !self.paused, !self.connectionSuspended else { return }
          self.activate(target)
          self.holdTimers[id] = Timer.scheduledTimer(withTimeInterval:0.06,repeats:true) { [weak self] timer in
            guard let self, self.pointers[id]?.id == target.id, !self.paused, !self.connectionSuspended else { timer.invalidate(); return };self.activate(target)
          }
        }
      }
    }
    // A key that also has a hold action sends it after 450 ms held; the release then sends nothing.
    if target.kind == .key, let k = target.key, let event = k.event, k.gestures.contains("hold") {
      holdTimers[id] = Timer.scheduledTimer(withTimeInterval:0.45,repeats:false) { [weak self] _ in
        Task { @MainActor in
          guard let self, self.pointers[id]?.id == target.id else { return }
          self.held.insert(id)
          // A tap still waiting for its pair goes out first: tap, then hold, is both.
          if let pending = self.pendingTap { pending.timer.invalidate(); self.pendingTap = nil; pending.fire() }
          PressFeedback.press(.button)
          var payload = k.payload; payload["gesture"] = "hold"; self.onEvent?(event,payload)
        }
      }
    }
    rebuildAccessibility(); redraw()
  }
  /// Drops timed holds and a waiting tap (touches cancelled, or a new surface).
  private func clearGestures() {
    holdTimers.values.forEach { $0.invalidate() }; holdTimers = [:]; held = []
    pendingTap?.timer.invalidate(); pendingTap = nil
  }
  func endTouch(_ id: AnyHashable, at p: CGPoint, cancelled: Bool = false) {
    if localPresses.removeValue(forKey: id) != nil { redraw(); return }
    guard let old = pointers.removeValue(forKey:id) else { return }
    holdTimers.removeValue(forKey:id)?.invalidate()
    let wasHeld = held.remove(id) != nil
    if accent?.pointer == id {
      let chosen = accent?.selected, source = accent!.source; accent = nil
      if !cancelled { var choice = source; choice.kind = .board; if let chosen { choice.board = BoardKey(kind:"char",text:chosen) };activate(choice) }
      rebuildAccessibility();redraw();return
    }
    if let index = old.key?.button { if !pointers.values.contains(where:{ $0.key?.button == index }) { buttonInput(index,false) } }
    else if wasHeld { rebuildAccessibility(); redraw(); return }
    else if old.kind == .pad { if !cancelled { trackpad.move(id,point:p) }; trackpad.end(id,cancelled:cancelled) }
    else if old.kind == .draw { finishDrawing(old.node) }
    else if !cancelled, let now = target(p) { if now.id == old.id { activate(old) } else if old.renamed(now) { activate(now) } }
    rebuildAccessibility(); redraw()
  }
  func moveTouch(_ id: AnyHashable, at point: CGPoint) {
    if accent?.pointer == id { let hit = target(point); accent?.selected = hit?.kind == .alternate ? hit?.board?.text : nil;redraw() }
  }
  private func samplePadContacts(_ event: UIEvent?) {
    for t in event?.allTouches ?? [] where pointers[ObjectIdentifier(t)]?.kind == .pad {
      trackpad.move(ObjectIdentifier(t),point:point(t))
    }
  }
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    samplePadContacts(event)
    for t in touches { touchAt = t.timestamp*1000; beginTouch(ObjectIdentifier(t),at:point(t)) }; touchAt = nil
  }
  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    for t in touches {
      guard let target = pointers[ObjectIdentifier(t)] else { continue }
      moveTouch(ObjectIdentifier(t),at:point(t))
      if accent?.pointer == AnyHashable(ObjectIdentifier(t)) { continue }
      if held.contains(ObjectIdentifier(t)), self.target(point(t))?.id != target.id { holdTimers.removeValue(forKey:ObjectIdentifier(t))?.invalidate() }
      if target.kind == .draw { moveDrawing((event?.coalescedTouches(for:t) ?? [t]).map(point),target) }
      if target.kind == .pad { for sample in event?.coalescedTouches(for:t) ?? [t] { trackpad.move(ObjectIdentifier(t),point:point(sample)) } }
    }
  }
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    samplePadContacts(event)
    for t in touches { touchAt = t.timestamp*1000; endTouch(ObjectIdentifier(t),at:point(t)) }; touchAt = nil
  }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    for t in touches { touchAt = t.timestamp*1000; endTouch(ObjectIdentifier(t),at:point(t),cancelled:true) }; touchAt = nil
  }

  private final class Element: UIAccessibilityElement {
    var activate: (() -> Void)?
    override func accessibilityActivate() -> Bool { guard let activate else { return false }; activate(); return true }
  }
  /// A keyboard's own key (not a letter) as VoiceOver says it.
  static func boardKeyName(_ kind: String) -> String {
    switch kind {
    case "delete": return tr("Delete")
    case "shift": return tr("Shift")
    case "page": return tr("Page")
    case "language": return tr("Language")
    case "space": return tr("Space")
    default: return kind.capitalized
    }
  }
  private func lcdLabel(_ part: SurfacePart) -> String {
    if connectionSuspended { return notice.map { ($0.code ?? "")+" · "+$0.text } ?? tr("Reconnecting. Controls paused.") }
    let n = part.node
    if secretCovered(part) { return n.cover }
    let title = n.title.isEmpty ? desc?.turn.map { $0.you ? tr("YOUR TURN") : tr("{0}'S TURN", $0.name) } ?? "" : n.title
    let tip = n.sub.isEmpty && !n.tips.isEmpty ? tr("Tip: {0}", n.tips[max(0,Int((now-tipStart)/4.5)) % n.tips.count]) : ""
    let meter = n.meter.map { tr("{0}: {1} of {2}", $0.label, $0.value, $0.max) } ?? ""
    let activeFlash = flash != nil && now-flashAt <= 1.4 ? flash!.text : ""
    return [title,n.text,n.sub,tip,meter,activeFlash].filter { !$0.isEmpty }.joined(separator:". ")
  }
  /// Values follow the pixels without announcing every second of a countdown.
  private func updateLiveAccessibility() {
    guard let layout else { return }
    for p in layout.parts where p.node.type == "lcd" {
      let rect = SurfacePaint.lcdGeometry(p.rect,withMenu:p.menu,quick:p.node.quick,minimum:p.node.keyMinimum).glass
      let id = p.node.secret ? "surface.secret" : "surface.lcd"
      if let e = elementsByID[id+"|\(rect)"] { e.accessibilityLabel = lcdLabel(p); e.accessibilityValue = connectionSuspended || secretCovered(p) ? "" : p.node.entry ? lcdText : p.node.text }
      if let timer = p.node.timer, !connectionSuspended, !secretCovered(p) {
        elementsByID["surface.timer.\(p.path)|\(rect)"]?.accessibilityValue = tr("{0} seconds remaining", Int(ceil(SurfaceModel.timerLeft(timer,receivedAt:receivedAt,now:now))))
      }
    }
  }
  private func rebuildAccessibility() {
    guard let layout else { return }
    let noticePath = notice == nil ? nil : layout.parts.filter { $0.node.type == "lcd" }.max(by: { $0.rect.width*$0.rect.height < $1.rect.width*$1.rect.height })?.path
    var elements: [UIAccessibilityElement] = []
    var activeIDs = Set<String>()
    func element(_ label: String, _ id: String, _ rect: CGRect, _ traits: UIAccessibilityTraits, _ action: (() -> Void)? = nil) -> Element {
      let key = id+"|\(rect)"
      let e = elementsByID[key] ?? Element(accessibilityContainer:self); elementsByID[key] = e; activeIDs.insert(key)
      e.accessibilityLabel = label; e.accessibilityIdentifier = id; e.accessibilityFrameInContainerSpace = rect.applying(mapping); e.accessibilityTraits = traits; e.activate = action
      e.accessibilityValue = nil; e.accessibilityCustomActions = nil
      elements.append(e); return e
    }
    func button(_ label: String, _ id: String, _ target: Target, disabled: Bool = false, selected: Bool = false) {
      var traits: UIAccessibilityTraits = .button
      let unavailable = disabled || connectionSuspended && target.kind != .menu
      if unavailable { traits.insert(.notEnabled) }; if selected { traits.insert(.selected) }
      _ = element(label,id,target.rect,traits) { [weak self] in guard let self, !disabled, !self.connectionSuspended || target.kind == .menu else { return }; PressFeedback.press(target.kind == .board ? .small : .button); if let button = target.key?.button { self.accessibleReleases[button]?.cancel(); self.buttonInput(button,true)
        // A finger that still holds the same key keeps it down.
        let release = DispatchWorkItem { [weak self] in guard let self, self.accessibleReleases.removeValue(forKey:button) != nil, !self.pointers.values.contains(where:{ $0.key?.button == button }) else { return }; self.buttonInput(button,false) }
        self.accessibleReleases[button] = release; DispatchQueue.main.asyncAfter(deadline:.now() + 0.1,execute:release) } else { self.activate(target) } }
    }
    for part in layout.parts {
      let n = part.node, r = part.rect
      if n.type == "lcd" {
        if part.path == noticePath {
          if part.menu {
            let g = SurfacePaint.lcdGeometry(r,quick:n.quick,minimum:n.keyMinimum), rect = CGRect(x:g.menu.x-g.radius,y:g.menu.y-g.radius,width:g.radius*2,height:g.radius*2)
            button(tr("Menu"),"surface.menu",Target(kind:.menu,node:n,rect:g.quick == nil ? rect : CGRect(x:g.menu.x-g.targetSize/2,y:g.menu.y-g.targetSize/2,width:g.targetSize,height:g.targetSize),id:"menu"))
          if let key = n.quick, let center = g.quick { let qr = CGRect(x:center.x-g.targetSize/2,y:center.y-g.targetSize/2,width:g.targetSize,height:g.targetSize);button(key.label,"surface.quick."+key.id,Target(kind:.quick,node:n,rect:qr,id:key.id,key:key)) }
          }
          continue
        }
        let covered = secretCovered(part)
        let glass = SurfacePaint.lcdGeometry(r,withMenu:part.menu,quick:n.quick,minimum:n.keyMinimum).glass
        let e = element(lcdLabel(part),n.secret ? "surface.secret" : "surface.lcd",glass,.staticText)
        e.accessibilityValue = connectionSuspended || covered ? "" : n.entry ? lcdText : n.text
        if let timer = n.timer, !connectionSuspended, !covered {
          let timerElement = element(tr("Time remaining"),"surface.timer.\(part.path)",glass,.staticText)
          timerElement.accessibilityValue = tr("{0} seconds remaining", Int(ceil(SurfaceModel.timerLeft(timer,receivedAt:receivedAt,now:now))))
        }
        if n.secret && !connectionSuspended {
          _ = element(covered ? tr("Reveal secret") : tr("Hide secret"),"surface.secret-toggle",glass,.button) { [weak self] in
            guard let self, !self.screenCaptured, !self.paused, !self.connectionSuspended else { return }
            if self.revealed.contains(part.path) { self.revealed.remove(part.path) } else { self.revealed.insert(part.path) }
            self.rebuildAccessibility(); self.redraw()
          }
        }
        if part.menu {
          let g = SurfacePaint.lcdGeometry(r,quick:n.quick,minimum:n.keyMinimum), rect = CGRect(x:g.menu.x - g.radius,y:g.menu.y - g.radius,width:g.radius * 2,height:g.radius * 2)
          button(tr("Menu"),"surface.menu",Target(kind:.menu,node:n,rect:g.quick == nil ? rect : CGRect(x:g.menu.x-g.targetSize/2,y:g.menu.y-g.targetSize/2,width:g.targetSize,height:g.targetSize),id:"menu"))
          if let key = n.quick, let center = g.quick { let qr = CGRect(x:center.x-g.targetSize/2,y:center.y-g.targetSize/2,width:g.targetSize,height:g.targetSize);button(key.label,"surface.quick."+key.id,Target(kind:.quick,node:n,rect:qr,id:key.id,key:key)) }
        }
      } else if n.type == "keys" {
        for (key,rect) in keyHits(n,r) {
          let label = !key.label.isEmpty ? key.label : key.icon ?? key.tool ?? key.id
          button(label,"surface.key." + key.id,Target(kind:.key,node:n,rect:rect,id:part.path + "/" + key.id,key:key),disabled:key.disabled || key.send.map { toggles[$0] == nil } == true,selected:key.toggle.map { toggles[$0] == key.id } ?? key.selected)
          if let badge = key.badge { elements.last?.accessibilityValue = badge }
          // VoiceOver: a key's hold and double tap are actions in the rotor.
          if let event = key.event, !key.gestures.isEmpty, !key.disabled {
            elements.last?.accessibilityCustomActions = key.gestures.map { gesture in
              UIAccessibilityCustomAction(name: gesture == "hold" ? tr("Hold") : tr("Double tap")) { [weak self] _ in
                guard self?.connectionSuspended == false else { return false }
                var payload = key.payload; payload["gesture"] = gesture; self?.onEvent?(event,payload); return true
              }
            }
          }
        }
      } else if n.type == "trackpad" {
        _ = element(tr("Trackpad"),"surface.trackpad",r,[.allowsDirectInteraction])
      } else if n.type == "canvas" {
        let e = element(tr("Drawing paper"),"surface.paper",r,[.allowsDirectInteraction]); e.accessibilityValue = tr("{0} strokes", strokes.count)
      } else if n.type == "keyboard" {
        for (key,rect) in boardHits(part) where key.kind != "gap" {
          let label = key.kind == "char" ? boardLook(key,n).label : key.kind == "enter" ? (n.inputEvent == nil ? n.submitLabel : tr("Enter")) : Self.boardKeyName(key.kind)
          button(label,"surface.board." + key.id,Target(kind:.board,node:n,rect:rect,id:part.path + "/" + key.id,board:key),disabled:!n.enabled)
          if !key.alt.isEmpty { button(tr("Alternates for {0}", key.text),"surface.alternates."+key.id,Target(kind:.alternates,node:n,rect:rect,id:part.path+"/"+key.id,board:key),disabled:!n.enabled) }
        }
      }
    }
    if let accent { for (key,rect) in alternateKeys { button(key.text,"surface.alternate."+key.text,Target(kind:.alternate,node:accent.source.node,rect:rect,id:"alternate:"+key.text,board:key)) } }
    #if DEBUG
    if ProcessInfo.processInfo.arguments.contains("--surface-test") {
      let e = element("Surface test events","surface.events",CGRect(x:fit.size.width / 2,y:fit.size.height - 4,width:1,height:1),.staticText)
      if let data = try? JSONSerialization.data(withJSONObject:captureEvents,options:.sortedKeys) { e.accessibilityValue = String(decoding:data,as:UTF8.self) }
    }
    #endif
    accessibilityElements = elements + (notice == nil || !hasLCD ? [] : [noticeScreen]) + (disconnects && hasLCD ? [disconnectKey] : [])
    elementsByID = elementsByID.filter { activeIDs.contains($0.key) }
  }
}
