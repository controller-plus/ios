import UIKit

/// A swipeable controller guide with live demos, LCD documents and physical keys.
final class AppGuide: UIView, UIScrollViewDelegate {
  var onClose: (() -> Void)?
  /// Opens the Get Pro page over the guide.
  var onPro: (() -> Void)?
  /// Closes the guide and opens the scanner. Nil while connected (scanning would leave).
  var onScan: (() -> Void)?

  private let pager = UIScrollView()
  private var pages: [Page] = []
  private var link: CADisplayLink?
  private let started = CACurrentMediaTime()
  private var current = 0
  private let pro: Bool
  /// The guide's controllers carry the player's own letters or shapes.
  private let labels: FaceLabelSet
  private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
  private weak var deckView: GameSurfaceView?

  init(pro: Bool, scan: Bool, labels: FaceLabelSet = .classic) {
    self.pro = pro
    self.labels = labels
    super.init(frame: .zero)
    backgroundColor = .black
    accessibilityViewIsModal = true
    pager.isPagingEnabled = true
    pager.showsHorizontalScrollIndicator = false
    pager.delegate = self
    pager.contentInsetAdjustmentBehavior = .never
    addSubview(pager)
    pages = [welcome(scan: scan), modes(), finishes(), computer(), together(), proPage(), reference()]
    for (i,page) in pages.enumerated() {
      pager.addSubview(page); page.number(i,of:pages.count)
      page.onPrevious = { [weak self] in self?.go(to:i-1) }
      page.onNext = { [weak self] in self?.go(to:i+1) }
      page.onClose = { [weak self] in self?.dismissGuide() }
    }
    updatePages()
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Layout

  override func layoutSubviews() {
    super.layoutSubviews()
    // A new size (a turned phone, a resized window) moves the pager by itself. That is not a swipe.
    pager.delegate = nil; defer { pager.delegate = self }
    pager.frame = bounds
    pager.contentSize = CGSize(width:bounds.width*CGFloat(pages.count),height:bounds.height)
    for (i,page) in pages.enumerated() {
      page.frame = CGRect(x:bounds.width*CGFloat(i),y:0,width:bounds.width,height:bounds.height)
      page.setNeedsLayout()
    }
    pager.contentOffset = CGPoint(x:bounds.width*CGFloat(current),y:0)
  }

  // MARK: Paging

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard bounds.width > 0 else { return }
    let page = max(0, min(pages.count - 1, Int((scrollView.contentOffset.x / bounds.width).rounded())))
    guard page != current else { return }
    current = page
    updatePages()
    UISelectionFeedbackGenerator().selectionChanged()
  }
  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { UIAccessibility.post(notification: .screenChanged, argument: pages[current].hardwareOnly ? nil : pages[current].header.editor) }
  /// Opens on a page without the swipe (captures).
  func open(page: Int) {
    current = max(0, min(pages.count - 1, page))
    updatePages()
    setNeedsLayout()
  }
  private func go(to page: Int) {
    guard pages.indices.contains(page) else { return }
    pager.setContentOffset(CGPoint(x:bounds.width*CGFloat(page),y:0),animated:!reduceMotion)
    if reduceMotion { scrollViewDidScroll(pager) }
    UIAccessibility.post(notification:.screenChanged,argument:pages[page].header.editor)
  }
  private func updatePages() {
    for (i,page) in pages.enumerated() { page.accessibilityElementsHidden = i != current }
  }

  // MARK: Motion

  override func didMoveToWindow() {
    super.didMoveToWindow()
    link?.invalidate()
    link = nil
    guard window != nil, !reduceMotion else { return }
    let link = CADisplayLink(target: self, selector: #selector(step))
    link.preferredFramesPerSecond = 30
    link.add(to: .main, forMode: .common)
    self.link = link
  }
  /// The pages beside the one showing move too, so a swipe lands on a page already alive.
  @objc private func step() {
    let t = CACurrentMediaTime() - started
    for i in max(0, current - 1)...min(pages.count - 1, current + 1) { pages[i].tick?(t) }
  }

  // MARK: Pages

  private typealias Page = GuideLCDPage

  /// A phone with a bezel round its screen, holding a controller.
  private final class PhoneFrame: UIView {
    let screen = UIView()
    /// When set, the content is laid out at a real phone's height and scaled to the frame, so
    /// small text (a deck's screen) sits exactly as on a phone.
    var designHeight: CGFloat?
    var content: UIView? {
      didSet { oldValue?.removeFromSuperview(); if let content { screen.addSubview(content) }; setNeedsLayout() }
    }
    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .hex("#16161b")
      layer.borderColor = UIColor.hex("#3b3b46").cgColor
      layer.borderWidth = 2
      layer.shadowColor = UIColor.black.cgColor
      layer.shadowOpacity = 0.6
      layer.shadowRadius = 22
      layer.shadowOffset = CGSize(width: 0, height: 12)
      screen.backgroundColor = .black
      screen.clipsToBounds = true
      addSubview(screen)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
      super.layoutSubviews()
      layer.cornerRadius = min(bounds.width,bounds.height) * 0.16
      let inset = max(4, min(bounds.width,bounds.height) * 0.045)
      screen.frame = bounds.insetBy(dx: inset, dy: inset)
      screen.layer.cornerRadius = max(0, layer.cornerRadius - inset * 0.8)
      guard let content else { return }
      if let h = designHeight, screen.bounds.height > 0 {
        let k = screen.bounds.height / h
        content.transform = .identity
        content.bounds = CGRect(x: 0, y: 0, width: screen.bounds.width / k, height: h)
        content.center = CGPoint(x: screen.bounds.midX, y: screen.bounds.midY)
        content.transform = CGAffineTransform(scaleX: k, y: k)
      } else {
        content.frame = screen.bounds
      }
    }
    /// The largest phone of this shape that fits in r, centred.
    static func fit(_ r: CGRect, ratio: CGFloat = 2.17) -> CGRect {
      var w = r.width, h = w / ratio
      if h > r.height { h = r.height; w = h * ratio }
      return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }
  }

  private func pad(_ skin: String, player: String, connection: String) -> ControllerPad {
    let pad = ControllerPad()
    pad.isUserInteractionEnabled = false
    pad.backgroundColor = .clear
    pad.isOpaque = false
    pad.animation = !reduceMotion
    pad.skinName = skin
    pad.labelSet = labels
    pad.player = player
    pad.connectionText = connection
    pad.linkStatus = ControllerLinkStatus(state: .connected)
    pad.isAccessibilityElement = false
    return pad
  }
  /// Presses face keys and the D-pad one after another, as a player would.
  private func presser(_ pad: ControllerPad, every: Double = 0.42, offset: Double = 0) -> (Double) -> Void {
    var held: [Int] = [], last = -10.0
    return { t in
      let u = t + offset
      if u - last >= every {
        pad.showReleased(held)
        let next = [0, 1, 2, 3, 12, 15, 13, 14, 0, 3][Int(u / every) % 10]
        pad.showPressed([next])
        held = [next]
        last = u
      } else if u - last > 0.2, !held.isEmpty {
        pad.showReleased(held)
        held = []
      }
    }
  }
  private func chip(_ title: String, on: Bool = false, action: @escaping (KeyButton) -> Void) -> KeyButton {
    let key = KeyButton(title,style:.dark,action:{})
    key.title.font = Theme.pixel(10,bold:true)
    key.addAction(UIAction { [weak key] _ in if let key { KeySounds.shared.play(.small); action(key) } },for:.touchUpInside)
    Self.light(key,on)
    return key
  }
  private static func light(_ key: KeyButton, _ on: Bool) {
    key.layer.cornerRadius = 18; key.layer.borderWidth = on ? 2 : 0
    key.layer.borderColor = UIColor.hex("#c36f8b").cgColor
    key.accessibilityTraits = on ? [.button,.selected] : .button
  }
  private func actionKey(_ title: String, action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(title,style:.magenta) { KeySounds.shared.play(.small); action() }
    key.title.font = Theme.pixel(10,bold:true); key.accessibilityLabel = title
    return key
  }

  private func welcome(scan: Bool) -> Page {
    let page = Page(eyebrow: tr("WELCOME TO CONTROLLER+"), title: tr("Your phone is a controller."),
      body: ["1. " + Newcomer.home, "2. " + tr("Press SCAN QR and point your phone at the QR code on that page."),
        "3. " + tr("Play. Friends scan the same code to join the game."), "",
        tr("For all your other games: the free app for Mac, Windows and Linux."), "controller.plus/downloads"].joined(separator: "\n"))
    let phone = PhoneFrame(), pad = pad("classic", player: tr("PLAYER {0}", 1), connection: tr("Same Wi-Fi") + " · " + tr("{0} ms", 4))
    phone.content = pad
    page.visual.addSubview(phone)
    page.arrange = { r in phone.frame = PhoneFrame.fit(r.insetBy(dx: 4, dy: 10)) }
    page.tick = presser(pad)
    if scan { page.actions = [actionKey(tr("SCAN QR")) { [weak self] in self?.closeGuide(then: self?.onScan) }] }
    return page
  }

  private func modes() -> Page {
    let page = Page(eyebrow: tr("CONTROLLER MODES"), title: tr("Four controller modes."),
      body: [tr("GAMEPAD"), tr("Buttons, D-pad and optional sticks."), "",
        tr("WHEEL"), tr("Turn to steer. Gas and brake under your thumbs."), "",
        tr("FLIGHT"), tr("Tilt or drag to fly. Use the throttle and FIRE."), "",
        tr("REMOTE"), tr("Your phone's rotation follows your hand 1:1. VIEW cycles through PHONE 3D, TURN SPEED °/s and ACCELERATION g. Tap CENTER or hold it for half a second to set forward. MOTION turns tracking on or off. Drag on the glass when motion is off. Scan QR is in MENU. Choose one or two buttons and an optional stick."), "",
        tr("Change modes in MENU > Mode. Games can pick a mode for you.")].joined(separator: "\n"))
    let phone = PhoneFrame(), gamepad = pad("classic", player: tr("GAMEPAD"), connection: tr("ANY GAME"))
    let wheel = WheelView(), flight = FlightView(), remote = RemoteView()
    for (view, name, connection) in [(wheel as any ControlSurface, tr("WHEEL"), tr("TILT TO STEER")), (flight as any ControlSurface, tr("FLIGHT"), tr("TILT TO FLY"))] {
      view.isUserInteractionEnabled = false
      view.linkStatus = ControllerLinkStatus(state: .connected)
      view.labelSet = labels
      view.effects = !reduceMotion
      view.screen.player = name
      view.screen.connection = connection
    }
    remote.isUserInteractionEnabled = false
    // The Remote's own key names are A and B; only the shapes change them.
    if labels == .playstation { remote.labelSet = labels }
    remote.linkStatus = ControllerLinkStatus(state:.connected)
    remote.screen.player = tr("REMOTE"); remote.screen.connection = tr("3D DEMO")
    remote.motionGlass.isDemonstration = true
    remote.configure(view:["hand":"right","stick":true])
    let remotePose: (Double) -> Void = { t in
      let yaw = sin(t)*0.7, pitch = 0.5+sin(t*0.7)*0.35, roll = cos(t*0.8)*0.5
      let q = RemoteMotion.multiply([0,0,sin(yaw/2),cos(yaw/2)],
        RemoteMotion.multiply([sin(pitch/2),0,0,cos(pitch/2)],[0,sin(roll/2),0,cos(roll/2)]))
      remote.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":q],events:[],t:t*1000))
    }
    remotePose(0)
    let views: [UIView] = [gamepad, wheel, flight, remote]
    phone.content = gamepad
    page.visual.addSubview(phone)
    page.arrange = { r in phone.frame = PhoneFrame.fit(r.insetBy(dx:4,dy:4),ratio:phone.content === remote ? 0.5 : 2.17) }
    var shown = 0, pinnedUntil = 0.0, now = 0.0
    let show = { [weak page] (i: Int) in
      guard i != shown else { return }
      shown = i
      phone.designHeight = i == 3 ? 844 : nil
      page?.setNeedsLayout()
      UIView.transition(with: phone.screen, duration: 0.35, options: .transitionCrossDissolve) { phone.content = views[i] }
      page?.actions.enumerated().forEach { Self.light($0.element, $0.offset == i) }
    }
    page.actions = [("gamepad", tr("Gamepad")), ("wheel", tr("Wheel")), ("flight", tr("Flight")), ("remote", tr("Remote"))].enumerated().map { i,mode in
      let key = chip(mode.1,on:i == 0) { _ in pinnedUntil = now+6; show(i) }
      key.accessibilityIdentifier = "guide-mode-"+mode.0
      return key
    }
    let press = presser(gamepad)
    page.tick = { t in
      now = t
      if t > pinnedUntil { show(Int(t / 3.2) % 4) }
      switch shown {
      case 1: wheel.pose(steer: 0.65 * sin(t * 1.6), gas: 0.55 + 0.45 * sin(t * 0.9), brake: max(0, -sin(t * 0.9)) * 0.8)
      case 2: flight.pose(roll: 0.55 * sin(t * 1.3), pitch: 0.35 * sin(t * 0.9 + 0.5), throttle: 0.6 + 0.4 * sin(t * 0.5))
      case 3: remotePose(t)
      default: press(t)
      }
    }
    if reduceMotion { wheel.pose(steer: 0.35, gas: 0.6, brake: 0); flight.pose(roll: 0.3, pitch: 0.15, throttle: 0.7) }
    return page
  }

  private func finishes() -> Page {
    let all = PadTheme.all, packs = PressFeedback.Sound.allCases.filter { $0 != .off }
    let page = Page(eyebrow: tr("FINISH + FEEDBACK"), title: tr("Make it yours."),
      body: tr("{0} finishes and {1} sound packs. Classic colours, see-through plastics, gold, wood, camo and finishes that move.", all.count, packs.count) + "\n\n"
        + tr("FINISH changes the preview. PIXEL FX changes the press effect. SOUND tries the next sound pack.") + "\n\n" + tr("Find your own look in MENU > Finish."))
    let phone = PhoneFrame(), showcase = pad("classic", player: tr("MY LOOK"), connection: "")
    phone.content = showcase
    page.visual.addSubview(phone)
    page.arrange = { r in phone.frame = PhoneFrame.fit(r.insetBy(dx:4,dy:4)) }
    // The free finishes first, then Pro: a new one every couple of seconds.
    let order = all.filter { !$0.pro } + all.filter(\.pro)
    var index = -1
    let showFinish = { [weak page] (i: Int) in
      guard i != index else { return }
      index = i
      let t = order[i % order.count]
      UIView.transition(with: phone.screen, duration: 0.4, options: .transitionCrossDissolve) { showcase.skinName = t.id }
      page?.document.heading = t.name.shownUppercased + (t.pro ? " · PRO" : " · " + tr("FREE"))
    }
    showFinish(0)
    // Button sparks: each tap picks the next style; the showcase's presses throw it.
    let styles: [PixelFX] = [.pixels, .stars, .hearts, .coins, .off]
    let pixel = chip("✦ " + tr("Button sparks")) { b in
      showcase.pixelFX = styles[((styles.firstIndex(of: showcase.pixelFX) ?? 4) + 1) % styles.count]
      b.title.text = showcase.pixelFX == .off ? tr("PIXEL FX") : tr(showcase.pixelFX.title).shownUppercased
      Self.light(b, showcase.pixelFX != .off)
    }
    let packsToTry: [PressFeedback.Sound] = [.click,.retro,.coin,.laser,.chiptune,.drums]
    var soundIndex = 0
    let sounds = chip(tr("SOUND")) { [weak page] key in
      let pack = packsToTry[soundIndex % packsToTry.count]; soundIndex += 1
      page?.document.heading = tr("{0} SOUND", tr(pack.title).shownUppercased)
      key.accessibilityValue = tr(pack.title)
      Self.hear(pack)
    }
    var finishIndex = 0
    let finish = chip(tr("FINISH")) { _ in finishIndex = (finishIndex+1)%order.count; showFinish(finishIndex) }
    page.actions = [finish,pixel,sounds]
    // The showcase presses its keys too, so Button sparks shows when it is on.
    let press = presser(showcase, every: 0.5)
    page.tick = { t in showFinish(Int(t / 2.2)); press(t) }
    return page
  }
  /// Plays a sound pack twice (a face key, then the D-pad), the Pro packs too: it is a sample.
  private static func hear(_ pack: PressFeedback.Sound) {
    KeySounds.shared.play(.button, preview: pack)
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 160_000_000)
      KeySounds.shared.play(.dpad, preview: pack)
    }
  }

  private func computer() -> Page {
    let page = Page(eyebrow: "MAC · WINDOWS · LINUX", title: tr("Play on your computer."),
      body: tr("Controller+ for Mac, Windows and Linux lets your phone control games that accept a controller or game keys. Get it at controller.plus/downloads, open it, then scan its code. Tap the keys below to try a button deck."))
    let phone = PhoneFrame(), deck = GameSurfaceView()
    phone.designHeight = 402
    deckView = deck
    deck.theme = PadTheme.named("classic")
    deck.onEvent = { _, _ in PressFeedback.press(.button) }
    func key(_ id: String, _ label: String, _ icon: String, _ color: String) -> [String: Any] {
      ["id": id, "label": label, "icon": icon, "color": color, "fill": true, "event": "deck-key"]
    }
    let keys = [
      key("a", tr("Mic off"), "mic-off", "#ef4444"), key("b", tr("Scene {0}", 1), "camera", "#3b82f6"), key("c", tr("Scene {0}", 2), "camera", "#6366f1"),
      key("d", tr("Clip"), "star", "#f59e0b"), key("e", tr("Chat"), "chat", "#8b5cf6"),
      key("f", tr("Play"), "play", "#22b46b"), key("g", tr("Next"), "skip-next", "#22b46b"), key("h", tr("Vol -"), "volume-down", "#f97316"),
      key("i", tr("Vol +"), "volume-up", "#f97316"), key("j", tr("Sound"), "speaker", "#ec4899"),
      key("k", "Steam", "gamepad", "#66c0f4"), key("l", tr("New tab"), "tab", "#14b8a6"), key("m", tr("Reload"), "refresh", "#14b8a6"),
      key("n", tr("Like"), "heart", "#d946ef"), key("o", tr("Desktop"), "home", "#64748b"),
    ]
    deck.show(["v": 1, "id": "guide-deck", "root": ["type": "column", "children": [
      ["type": "lcd", "size": 86, "title": tr("Stream deck"), "text": tr("Live"), "sub": tr("Your keys, your apps")],
      ["type": "keys", "shape": "screen", "columns": 5, "keys": keys],
    ] as [[String: Any]]] as [String: Any]] as [String: Any])
    phone.content = deck
    page.visual.addSubview(phone)
    page.arrange = { r in phone.frame = PhoneFrame.fit(r.insetBy(dx: 4, dy: 10)) }
    return page
  }

  private func together() -> Page {
    let page = Page(eyebrow: tr("UP TO {0} PHONES", 8), title: tr("Play together."),
      body: tr("Everyone scans the same code. Games can give each phone a private screen: a secret role, a hand of cards, a drawing pad. Try the demo games at controller.plus/play."))
    let players = [("brick", tr("PLAYER {0}", 1)), ("indigo", tr("PLAYER {0}", 2)), ("snow", tr("PLAYER {0}", 3)), ("afterglow", tr("PLAYER {0}", 4))]
    var phones: [PhoneFrame] = [], ticks: [(Double) -> Void] = []
    for (i, (skin, name)) in players.enumerated() {
      let phone = PhoneFrame(), p = pad(skin, player: name, connection: tr("READY"))
      p.animation = false
      phone.content = p
      page.visual.addSubview(phone)
      phones.append(phone)
      ticks.append(presser(p, every: 0.55 + Double(i) * 0.07, offset: Double(i) * 0.31))
    }
    page.arrange = { r in
      let cell = CGSize(width: (r.width - 14) / 2, height: (r.height - 14) / 2)
      for (i, phone) in phones.enumerated() {
        let box = CGRect(x: r.minX + CGFloat(i % 2) * (cell.width + 14), y: r.minY + CGFloat(i / 2) * (cell.height + 14), width: cell.width, height: cell.height)
        phone.transform = .identity
        phone.frame = PhoneFrame.fit(box.insetBy(dx: 4, dy: 4))
        phone.transform = CGAffineTransform(rotationAngle: [-0.05, 0.04, 0.03, -0.04][i])
      }
    }
    page.tick = { t in ticks.forEach { $0(t) } }
    return page
  }

  private func proPage() -> Page {
    let page = Page(eyebrow: tr("SUPPORT CONTROLLER+"), title: tr("Go Pro."),
      body: tr("Every finish and effect, Button sparks and every sound pack, and the Pro network: the closest relay worldwide, up to 120 updates a second. Pro keeps Controller+ independent."))
    let animated = PadTheme.all.filter { $0.pro && $0.fx != .none }
    let phone = PhoneFrame(), showcase = pad(animated.first?.id ?? "afterglow", player: "PRO", connection: tr("EVERY FINISH"))
    phone.content = showcase
    phone.layer.shadowColor = UIColor.hex("#ff4f8b").cgColor
    phone.layer.shadowOpacity = 0.5
    phone.layer.shadowRadius = 40
    page.visual.addSubview(phone)
    page.arrange = { r in phone.frame = PhoneFrame.fit(r.insetBy(dx: 4, dy: 10)) }
    var index = 0
    page.tick = { t in
      let i = Int(t / 2.6) % max(1, animated.count)
      guard i != index, animated.indices.contains(i) else { return }
      index = i
      UIView.transition(with: phone.screen, duration: 0.45, options: .transitionCrossDissolve) { showcase.skinName = animated[i].id }
    }
    if pro {
      page.document.text += "\n\n" + tr("You have Pro. Thank you!")
    } else {
      page.actions = [actionKey("★ " + tr("Get Pro")) { [weak self] in self?.onPro?() }]
    }
    return page
  }

  /// The full settings reference is hardware too: one LCD document with scroll keys.
  private func reference() -> Page {
    let page = Page(eyebrow:"",title:"",body:"")
    page.hardwareOnly = true; page.visual.accessibilityElementsHidden = false
    let panel = SettingsLCDPanel()
    panel.onClose = { [weak self] in self?.dismissGuide() }
    page.visual.addSubview(panel)
    page.arrange = { panel.frame = $0 }
    return page
  }

  // MARK: Presenting

  func present(in host: UIView) {
    frame = host.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    alpha = 0
    host.addSubview(self)
    UIView.animate(withDuration: 0.25) { self.alpha = 1 }
    UIAccessibility.post(notification: .screenChanged, argument: pages.first?.header.editor)
  }
  @objc func dismissGuide() { closeGuide(then: nil) }
  private func closeGuide(then action: (() -> Void)?) {
    link?.invalidate()
    link = nil
    deckView?.stop()
    UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }) { _ in
      self.removeFromSuperview()
      self.onClose?()
      action?()
    }
  }
}
