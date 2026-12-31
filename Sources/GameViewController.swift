import Darwin
import CoreMotion
import GameController
import UIKit

@MainActor final class GameViewController: UIViewController, UITextFieldDelegate {
  private let feedbackPlayer = FeedbackPlayer()
  private let playReview = PlayReview()
  private var touchingController = false
  func controllerTouchBegan() { touchingController = true; playReview.cancel(); bay.hold() }
  func controllerTouchEnded() {
    touchingController = false
    // The window sees the lift before the LCD. Let the words tapped keep their action until then.
    DispatchQueue.main.async { [weak self] in
      guard let self, !touchingController, bay.offersPractice else { return }
      bay.touched()
    }
  }
  private var liveGameControls: Bool {
    guard session.ready, !inputPaused, !connectionBlocksSurface, settingsMenu == nil,
          presentedViewController == nil, practice == nil, !bay.active else { return false }
    return currentKind == "gamepad" ||
      (currentKind == "surface" && !session.isComputer && !gameSurfaceIsDesktop && gameSurface?.connectionSuspended == false)
  }
  private func played(_ input: Controls) {
    guard liveGameControls else { return }
    if input.buttons.contains(where: { $0 > 0.5 }) { VisitLog.shared.pressed() }
    playReview.game.controls(input, at: ProcessInfo.processInfo.systemUptime)
  }
  let session = ControllerSession(), pad = ControllerPad(), motion = CMMotionManager()
  private let header = UILabel(), status = UILabel(), content = UIView(), toolbar = UIStackView(),
    cover = UIView()
  private var lastViewHint: String?
  private var feedbackGame = "", warnedFeedback = Set<String>()
  private var gameModes = GameModeSelection()
  private var modeReporter = ControllerModeReporter()
  private var currentKind = "entry", currentKey = "", latest = [String: Any](),
    latestView = [String: Any](), selectedDial = 0, lastButtons = [Double]()
  private lazy var bay = PairingBay(screen: pad.screen)
  /// A menu on the controller's LCD (settings, computers) while it is open.
  private var savedThrottle = 0.0
  private var savedRemotePage = RemoteMotionGlass.Page.phone
  private var announcedMode = ""
  private var settingsMenu: LCDMenu?, menuPrevious = Controls(), previewPixels = false
  /// The list a game has open (its view's `menu`) while the phone shows it on the menu pad. Under the
  /// phone's own menu it is nil; it comes back from the game's view when that one closes.
  private var gameMenu: GameMenu?
  let lookStore = LookStore()
  private var lookPreviewTimer: Timer?
  private(set) var previewingLook = false
  /// A Pro look chosen in the phone's own menu without Pro. It stays on the controller while the
  /// menu is open; closing the menu offers it once on the Get Pro page. A forced exit drops it.
  private(set) var menuCandidate: ControllerLook?
  /// The look the open Get Pro page is deciding: kept if Pro arrives before the page closes,
  /// otherwise the last kept look comes back. The id ties the page's close to its own decision.
  private(set) var mixDecision: ControllerLook?
  private var mixDecisionID = 0
  /// Set while a computer's settings are applied: its look choices are timed previews.
  private var applyingComputerSettings = false
  /// Where the next Pro page was opened from, for the paywall's own report: a mix or the finish list.
  private var proSource: String?
  /// A Pro sound pack being tried in settings by someone without Pro.
  private var previewSound: PressFeedback.Sound?
  private var surface: (any ControlSurface)?, motionLink: FrameLink?
  private var gameSurface: GameSurfaceView?
  private var gameSurfaceIsDesktop = false
  private var legacyDesktopTyping = false
  private var surfaceNeedsView = false
  private let surfaceStatus = SurfaceStatusPanel()
  private let originStrip = SurfaceOriginStrip()
  /// True while the app is not in front (Control Center, Siri, the app switcher): input pauses.
  private var inputPaused = false, playing = false, cellularHinted = false, joinPending = false
  private var joinField = UITextField(), nameField = UITextField(), tilt = false, tiltValue: Double?,
    controlsTimer: Timer?
  private var pendingNameJoin: (raw: String, method: String)?
  private var temporaryNotice: LCDNotice?
  private var temporaryNoticeDeadline: TimeInterval = 0
  private var selectWasDown = false
  private var physical = PhysicalPad()
  private var welcomeTimer: Timer?, motionStatusTimer: Timer?
  private var motionDenied = false
  private var motionSamples = MotionSamples()
  /// The look's light follows the phone (LookTilt.swift), from the same motion manager.
  private let lookTilt = LookTiltDriver()
  /// Device motion runs for the look alone: no tilt steering, wheel, flight stick or Remote.
  private var lookMotion = false
  private let remoteMotion = RemoteMotionStream()
  private var remoteMotionEpoch = 0, lastRemoteSample = -Double.infinity, remoteMotionBegan = 0.0
  private var lastConnectionLine = "Not connected · —"
  private let motionQueue: OperationQueue = {
    let queue = OperationQueue(); queue.name = "Controller+.motion"; queue.maxConcurrentOperationCount = 1; queue.qualityOfService = .userInteractive; return queue
  }()
  private var viewRevision = 0, pendingViewResult: (id: String, status: String, revision: Int)?
  private var receiptLink: FrameLink?
  override func viewDidLoad() {
    super.viewDidLoad()
    #if DEBUG
    let launchArgs = ProcessInfo.processInfo.arguments
    if let i = launchArgs.firstIndex(of:"--remote-v2-test"), launchArgs.indices.contains(i+1) {
      RemoteSettings.motionEnabled = launchArgs[i+1] != "off"
    }
    if let i = launchArgs.firstIndex(of:"--initial-mode"), launchArgs.indices.contains(i+1), let mode = ControllerMode(rawValue:launchArgs[i+1]) { ControllerMode.saved = mode }
    // Choose the hardware before the first layout. A busy simulator can show the launch
    // screen after a delayed capture action, replacing the round with a connected pad.
    let capturePractice = launchArgs.contains { ["--practice", "--practice-game", "--practice-bot", "--practice-result"].contains($0) }
    if capturePractice, let i = launchArgs.firstIndex(of: "--screen"), launchArgs.indices.contains(i + 1),
       let mode = ControllerMode(rawValue: launchArgs[i + 1]) {
      ControllerMode.saved = mode
      didOpenLaunchScreen = true
    }
    if launchArgs.contains("--reset-look") {
      for key in ["controller-look","controller-looks","controller-skin"] { UserDefaults.standard.removeObject(forKey:key) }
    }
    if launchArgs.contains("--fresh-name") { UserDefaults.standard.removeObject(forKey:"player-name") }
    #if DEBUG
    // Captures of a returning player's home: one remembered computer, or none.
    if let i = launchArgs.firstIndex(of:"--seed-computer"), launchArgs.indices.contains(i+1) {
      ComputerStore.save(RememberedComputer(id:"capture-computer",name:launchArgs[i+1],os:"macos",host:"127.0.0.1",port:1,path:"/",fingerprint:"",origin:"",lastUsed:Date()),secret:"capture")
    }
    if launchArgs.contains("--forget-computers") { ComputerStore.all().forEach { ComputerStore.remove($0.id) } }
    #endif
    // UI tests look codes up at a loopback stub; release builds always ask controller.plus.
    if let i = launchArgs.firstIndex(of:"--join-code-origin"), launchArgs.indices.contains(i+1),
      let host = URL(string:launchArgs[i+1])?.host, ["127.0.0.1","localhost"].contains(host) { JoinCode.origin = launchArgs[i+1] }
    #endif
    #if DEBUG
    if launchArgs.contains("--racket-centre-capture") {
      DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in self?.captureRacketCentre() }
    }
    #endif
    Analytics.shared.start()
    Newcomer.remember(newInstall: Analytics.shared.firstRun)
    VisitLog.shared.opened(newInstall: Analytics.shared.firstRun)
    AppPerformance.shared.screen = { [weak self] in self?.metricScreen ?? "unknown" }
    AppPerformance.shared.start()
    session.onRoundTrip = { [weak self] ms in
      guard let self else { return }
      AppPerformance.shared.roundTrip(ms, route: session.metricRoute)
    }
    session.onReconnect = { AppPerformance.shared.reconnected() }
    view.backgroundColor = .black
    content.backgroundColor = .black
    header.text = "Controller+"
    header.textColor = UIColor.hex("#f0e7d6")
    header.font = .systemFont(ofSize: 24, weight: .heavy)
    status.text = tr("Not connected")
    status.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
    status.textColor = UIColor.hex("#b3c59e")
    toolbar.axis = .horizontal
    toolbar.spacing = 12
    let scanButton = KeyButton("", symbol: "qrcode.viewfinder", style: .dark) { [weak self] in self?.scan() }
    scanButton.accessibilityLabel = tr("Scan QR code")
    let optionsButton = KeyButton("", symbol: "gearshape.fill", style: .dark) { [weak self] in self?.options() }
    optionsButton.accessibilityLabel = tr("Controller options")
    toolbar.addArrangedSubview(scanButton)
    toolbar.addArrangedSubview(optionsButton)
    toolbar.distribution = .fillEqually
    for v in [content, header, status, toolbar, cover] { view.addSubview(v) }
    pad.screen.onStatus = { [weak self] in self?.showConnectionDetails() }
    surfaceStatus.lcd.addAction(UIAction { [weak self] _ in self?.showConnectionDetails() },for:.touchUpInside)
    cover.backgroundColor = .black
    cover.isHidden = true
    bay.onScan = { [weak self] in self?.scan() }
    bay.onEnterCode = { [weak self] in self?.enterCode() }
    bay.onLeave = { [weak self] in self?.leave(considerReview: true) }
    bay.onComputers = { [weak self] in self?.showComputers() }
    bay.onSettings = { [weak self] in self?.options() }
    bay.onPractice = { [weak self] in self?.startPractice() }
    bay.onHelp = { [weak self] in self?.showSupport(.contact) }
    session.onIssue = { [weak self] issue in self?.updateIssue(issue) }
    pad.onMenu = { [weak self] in self?.menuKey() }
    pad.onPro = { [weak self] in self?.showPro() }
    pad.onParts = { [weak self] held in self?.partKeys(held) }
    pad.onLanguage = { [weak self] in self?.showLanguage() }
    pad.onWebsite = { [weak self] in self?.showSupport(.computer) }
    pad.onShare = { DesktopLink.share(surface: "settings", from: $0) }
    pad.onContact = { [weak self] in self?.emailUs() }
    #if DEBUG
    DesktopLink.recordForUITests()
    #endif
    session.onComputers = { [weak self] message in
      guard let self else { return }
      refreshBayComputers()
      if let message { status.text = message; showNotice(message,seconds:4) }
    }
    pad.onInput = { [weak self] c in
      // Off the screen (the wheel or flight stick is in its place) the pad has no say: a key of its list that is
      // let go late, by VoiceOver or by a slow thumb, would put the other controller's gas or throttle to zero.
      guard let self, pad.superview != nil else { return }
      guard !inputPaused, presentedViewController == nil else { return }
      let outbound = linkPresses.route(c, paused: padLinkPaused)
      if consumeDisconnect(c) { return }
      // The controller's own buttons drive its menus; in a game they go to the game.
      if settingsMenu != nil { return proPageOpen ? () : menuInput(c) }
      if bay.active && bay.mode == .pair { return homeInput(c) }
      if practice != nil { return practiceInput(c) }
      guard let outbound else { return }
      menuPrevious = c
      if gameMenu != nil { return sendMenuKeys(Self.gameMenuKeys(outbound, checkAtBottom: pad.labelSet.confirmsAtBottom)) }
      played(outbound)
      session.controls.axes = outbound.axes
      if tilt, let tiltValue { session.controls.axes[0] = tiltValue }
      session.controls.buttons = outbound.buttons
      session.sendInput(at:c.at)
    }
    // Mobile data: orange bezel dots and a short reminder.
    session.onNetwork = { [weak self] kind in
      guard let self else { return }
      if kind == "cellular" { remindCellular() }
    }
    session.onConnection = { [weak self] text in
      guard let self else { return }
      lastConnectionLine = text
      pad.connectionText = text + (session.issue.map { " · " + $0.code } ?? "")
      status.text = session.issue?.shownSummary ?? text
    }
    session.onStatus = { [weak self] text, english in self?.status.text = text; if self?.bay.active == true, self?.settingsMenu == nil { self?.bay.say(text, names: self?.session.issue.flatMap { $0.shownSummary == text ? $0.names : nil } ?? []) }; if english.contains("Reconnecting") || english.contains("L3") { self?.feedbackPlayer.stop() } }
    feedbackPlayer.result = { [weak self] result in self?.session.event("feedback-result", result) }
    session.onLinkStatus = { [weak self] status in
      guard let self else { return }
      pad.linkStatus = practice == nil ? status : ControllerLinkStatus()
    }
    session.onReady = { [weak self] ready in
      self?.playReview.pause()
      if ready { self?.stopPractice(returnHome: false) }
      if !ready { self?.modeReporter.joined() }
      if ready, Newcomer.played(), Newcomer.asks { self?.firstGame = true }
      (self?.surface as? WheelView)?.dropGas()
      self?.logConnection(ready)
      if ready, self?.joinPending == true {
        self?.joinPending = false
        Analytics.shared.track("join", VisitLog.shared.joined(route: self?.session.joinRoute ?? "direct"))
        Analytics.shared.milestone(.joined)
      }
      Analytics.shared.playing(ready)
      if !ready { AppPerformance.shared.disconnected() }
      self?.playing = ready
      if ready, self?.session.network == "cellular" { self?.remindCellular() }
      self?.updateIdleTimer()
      self?.feedbackPlayer.setActive(ready)
      if !ready {
        self?.pauseInputDelivery()
        if self?.gameSurface != nil { self?.surfaceNeedsView = true }
      }
      self?.refreshSurfaceConnection()
      self?.refreshDisconnectKeys()
    }
    session.onPlayer = { [weak self] id in
      guard let self else { return }
      showPlayer(GamepadInstruments.playerLabel(in: latestView), Self.playerName(id))
      updateRemoteTitle()
    }
    session.onFrame = { [weak self] type, frame in self?.frame(type, frame) }
    session.onWelcomeBack = { [weak self] in self?.showWelcomeBack($0) }
    session.onNotice = { [weak self] text, names in self?.showNotice(text, names: names) }
    session.onHostPresence = { [weak self] present in
      guard let self else { return }
      pad.disconnects = present == false
      gameSurface?.disconnects = present == false
      surfaceStatus.disconnects = present == false
      if present == false { playReview.pause(); feedbackPlayer.stop() }
      if let present { VisitLog.shared.host(present: present) }
      refreshSurfaceConnection()
    }
    motionStatusTimer = Timer.scheduledTimer(withTimeInterval:0.4,repeats:true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        self.reportMotionState()
        VisitLog.shared.see(self.visitScreen)
      }
    }
    session.settings.rows = { [weak self] in self?.controllerSettings().compactMap(\.report) ?? [] }
    session.settings.apply = { [weak self] in self?.applyControllerSettings($0) }
    session.settings.onConsentNeeded = { [weak self] in self?.askSettingsConsent($0) }
    applySavedSkin(using: .shared)
    showEntry()
    // The open settings list follows Pro too (its Get Pro row becomes Pro is active, and back).
    Purchases.shared.onChanged = { [weak self] in self?.proArrived(); self?.applySavedSkin(using: .shared); self?.session.settings.changed(); self?.refreshSettingsMenu() }
    Purchases.shared.onProofChanged = { [weak self] proof in self?.session.submitEntitlement(proof) }
    Purchases.shared.listen()
    Task { await Purchases.shared.restoreState() }
    NotificationCenter.default.addObserver(
      self, selector: #selector(inactive), name: UIApplication.willResignActiveNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(active), name: UIApplication.didBecomeActiveNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(foreground), name: UIApplication.willEnterForegroundNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(terminating), name: UIApplication.willTerminateNotification,
      object: nil)
    lookTilt.onLight = { [weak self] light in self?.pad.setLight(light) }
    pad.onShinyChange = { [weak self] in self?.refreshLookTilt() }
    NotificationCenter.default.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
      Task { @MainActor in self?.refreshLookTilt() }
    }
    NotificationCenter.default.addObserver(
      forName: .GCControllerDidConnect, object: nil, queue: .main
    ) { [weak self] _ in Task { @MainActor in self?.physicalControllers() } }
    NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.physical = PhysicalPad(); self?.session.neutral(); self?.pad.reset() } }
    physicalControllers()
    applyPadStyle()
    // The player's own Button letters choice (letters or shapes) shows from the first frame,
    // before any game says otherwise.
    applyLabels()
    #if DEBUG
    if ProcessInfo.processInfo.arguments.contains("--store-assets") { startStoreAssetCapture() }
    #endif
    // Screenshot entry points (launch arguments; people cannot pass these).
    let launch = ProcessInfo.processInfo.arguments
    if let at = launch.firstIndex(of: "--skin"), launch.count > at + 1 { pad.skinName = PadTheme.named(launch[at + 1]).id }
    #if DEBUG
    // Screenshot regression checks can hide only the shell pass; control lights stay enabled.
    if launch.contains("--body-effects-hidden") { pad.bodyEffectLayer.isHidden = true }
    #endif
    if launch.contains("--complete") { pad.completeControls = true }
    if launch.contains("--gas-springs") { MotionSettings.gasStays = false } else if launch.contains("--free") { MotionSettings.gasStays = true }
    if launch.contains("--two-buttons") { pad.twoButtons = true }
    if launch.contains("--analog") { pad.analog = true }
    // --parts left,right,shoulders: a built controller, for screenshots of the real screen.
    if let at = launch.firstIndex(of: "--parts"), launch.count > at + 1 {
      let bits = launch[at + 1].split(separator: ",").map(String.init)
      if bits.count == 3, let choice = PartsChoice.normalize(["left": bits[0], "right": bits[1], "shoulders": bits[2]]) { pad.parts = .init(choice: choice) }
    }
    if launch.contains("--show-controller") { showPad() }
    if launch.contains("--render-icons") { IconArt.writeAll() }
    #if DEBUG
    if capturePractice { startPractice(capture: launch) }
    #endif
    // Captures: --pose steer=-0.4,gas=0.85 (wheel) or roll=0.3,pitch=0.1,throttle=0.95 (flight).
    if let at = launch.firstIndex(of: "--pose"), launch.count > at + 1 {
      let values = Dictionary(launch[at + 1].split(separator: ",").compactMap { pair -> (String, Double)? in
        let kv = pair.split(separator: "=")
        return kv.count == 2 ? (String(kv[0]), Double(kv[1]) ?? 0) : nil
      }, uniquingKeysWith: { $1 })
      // --pose-after <seconds>: once a game's own view has arrived.
      let after = launch.firstIndex(of: "--pose-after").flatMap { launch.indices.contains($0 + 1) ? Double(launch[$0 + 1]) : nil } ?? 0.6
      DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in self?.applyPose(values) }
    }
    // The app preview's choreography, recorded from the app's own rendering.
    if launch.contains("--demo") && !launch.contains("surface") && Self.demoView(launch) == nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.runDemo() } }
    if let at = launch.firstIndex(of: "--press"), launch.count > at + 1 {
      let buttons = launch[at + 1].split(separator: ",").compactMap { Int($0) }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in self?.pad.showPressed(buttons) }
    }
    if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "--join"),
      ProcessInfo.processInfo.arguments.count > i + 1
    {
      join(ProcessInfo.processInfo.arguments[i + 1])
    }
  }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { Orientation.mask(for: traitCollection) }
  override var prefersHomeIndicatorAutoHidden: Bool { true }
  override var prefersStatusBarHidden: Bool { padScreen }
  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    // A restored controller can change the allowed orientations while a sheet is
    // open. Request a correction only if this scene actually needs it.
    if let orientation = view.window?.windowScene?.effectiveGeometry.interfaceOrientation,
       !supportedInterfaceOrientations.contains(UIInterfaceOrientationMask(rawValue: 1 << orientation.rawValue)) {
      applyOrientation()
    }
    presentJoinNameIfNeeded()
    scheduleViewResult()
    // Captures of the island on the other edge.
    if ProcessInfo.processInfo.arguments.contains("--landscape-left") {
      view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeLeft))
    }
    // Screenshot and UI-test entry points: --screen scanner|options|code|waiting|gamepad.
    let args = ProcessInfo.processInfo.arguments
    // --demo car|car-held|car-boost|car-drift|slalom|menu: a game's own view on the chosen screen, or alone.
    defer { showDemoView(args) }
    guard !didOpenLaunchScreen, let i = args.firstIndex(of: "--screen"), args.count > i + 1, presentedViewController == nil else { return }
    didOpenLaunchScreen = true
    switch args[i + 1] {
    #if DEBUG
    case "surface":
      if gameSurface == nil { captureSurface(args) }
    #endif
    case "scanner": scan()
    case "options":
      options()
      #if DEBUG
      if let i = args.firstIndex(of: "--menu-group"), args.indices.contains(i+1) { openGroup(args[i+1]) }
      #endif
    case "code": bay.setMode(.code)
    case "waiting": currentKind = "waiting"; pad.attract = true; showController(bay: .waiting("Bumper Circuit", isName: true))
    case "gamepad": showPlayer(nil, "PLAYER 1"); pad.connectionText = "SAME WI-FI · 3 MS"; showPad()
    case "computers": showComputers()
    case "pro": showPro()
    case "reconnect": if let last = ComputerStore.all().first { connect(last) }
    case "guide": showGuide()
    case "pad": ControllerMode.saved = .gamepad; showPlayer(nil, "PLAYER 1"); pad.connectionText = "SAME WI-FI · 3 MS"; showPad()
    case "wheel": ControllerMode.saved = .wheel; showPad()
    case "flight": ControllerMode.saved = .flight; showPad()
    #if DEBUG
    case "remote": ControllerMode.saved = .remote; showPad()
    case "details": showConnectionDetails()
    case "report": showReport()
    case "contact": showSupport(.contact)
    case "computer": showSupport(.computer)
    case "worked": askIfItWorked()
    case "version": showSupport(.version)
    #endif
    default: break
    }
    #if DEBUG
    if let i = args.firstIndex(of: "--status-code"), args.indices.contains(i+1) {
      session.record("Connecting · attempt 1 · trying the direct connection at 192.168.1.20")
      session.record("Direct connection did not answer after 2500 ms.", code: "L2")
      if let n = args.firstIndex(of:"--notice-text"), args.indices.contains(n+1),
        let issue = ConnectionIssue.notice(["code":args[i+1],"text":args[n+1],"level":"info"]) {
        session.showIssue(issue)
      } else { session.showIssue(.make(args[i+1],computer:"Living room computer",attempt:3,ping:180)) }
    }
    if let remote = surface as? RemoteView {
      if args.contains("--remote-labels") {
        remote.configure(view:["buttons":[["id":"face.south","label":"Swing"],["id":"face.east","label":"Lob"]]])
      }
      if let i = args.firstIndex(of:"--remote-hint"), args.indices.contains(i+1) {
        motionStatusTimer?.invalidate(); session.showIssue(nil)
        remote.hasMotion = args[i+1] == "motion"
      }
    }
    // The capture flag leaves time for UI automation to attach after launch.
    if args.contains("--welcome-back") { showNotice("Welcome back, Player", seconds:8, identifier:"welcome-back") }
    if let i = args.firstIndex(of: "--support-page"), args.indices.contains(i+1), presentedViewController == nil {
      if args[i+1] == "report" { showReport() } else if args[i+1] == "contact" { showSupport(.contact) } else if args[i+1] == "update" { askToUpdate(["minimum":"2.0.0","game":"Living room game"]) } else { showConnectionDetails() }
    }
    #endif
    #if DEBUG
    if let i = args.firstIndex(of: "--light-state"), args.indices.contains(i + 1) {
      let sample = args[i + 1]
      let state: ControllerLinkStatus.State = sample == "off" ? .off : sample == "connecting" ? .connecting : sample == "lost" ? .lost : sample == "slow" ? .slow : .connected
      let ms: Double? = ["fast": 6, "70ms": 70, "mobile": 140, "mobile-fast": 30, "slow": 300][sample]
      showPlayer(nil, "KAAN")
      pad.hint = ""
      pad.connectionText = ["off": "NOT CONNECTED", "connecting": "CONNECTING…", "lost": "CONNECTED ELSEWHERE", "slow": "CONNECTION SLOW", "70ms": "DIRECT · 70 MS", "mobile": "VIA SERVER · 140 MS", "mobile-fast": "SAME WI-FI · 30 MS"][sample] ?? "SAME WI-FI · 6 MS"
      pad.linkStatus = ControllerLinkStatus(state: state, roundTrip: ms, cellular: sample.hasPrefix("mobile"))
    }
    if args.contains("--worst-lcd") {
      showPlayer(nil, String(repeating:"W",count:24))
      pad.connectionText = "Developer server · Mobile data · 9999 ms"
      pad.hint = "A long game name and network name remain complete"
      pad.instruments = GamepadInstruments(["kind":"gamepad","instruments":["lcd":[String(repeating:"W",count:20),"LONG GAME NAME 12345","SCORE 9999 LAP 9999"]]])
    }
    #endif
  }
  // The launch orientation is fixed before iOS can read the saved mode. Only
  // a different first layout needs to wait for UIKit to finish turning the scene.
  private var awaitingLaunchLayout = false
  func prepareFirstLayout(in scene: UIWindowScene) {
    let target = Orientation.initialMask(for: scene.traitCollection, device: UIDevice.current.orientation)
    let current = scene.effectiveGeometry.interfaceOrientation
    guard target != .all, !target.contains(UIInterfaceOrientationMask(rawValue: 1 << current.rawValue)) else { return }
    awaitingLaunchLayout = true
    view.alpha = 0
    setNeedsUpdateOfSupportedInterfaceOrientations()
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { [weak self] _ in
      self?.showFirstLayout()
    }
    // Constrained windows can ignore a geometry request without a transition.
    DispatchQueue.main.asyncAfter(deadline: .now()+0.65) { [weak self] in self?.showFirstLayout() }
  }
  private func showFirstLayout() {
    guard awaitingLaunchLayout else { return }
    awaitingLaunchLayout = false
    UIView.performWithoutAnimation { view.layoutIfNeeded(); view.alpha = 1 }
  }
  /// Turning the phone over moves the Dynamic Island to the other edge at the same size.
  override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
    super.viewWillTransition(to: size, with: coordinator)
    coordinator.animate(alongsideTransition: nil) { [weak self] _ in
      self?.lookTilt.orientation = self?.view.window?.windowScene?.interfaceOrientation ?? .landscapeRight
      self?.pad.orientationChanged()
      self?.gameSurface?.setNeedsLayout()
      (self?.surface as? DrawnSurface)?.orientationChanged()
      self?.showFirstLayout()
    }
  }
  private func applyOrientation() {
    setNeedsUpdateOfSupportedInterfaceOrientations()
    view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: supportedInterfaceOrientations))
  }
  /// Pads show full screen: the home (with the pairing bay), the gamepad and "waiting".
  private var padScreen: Bool { ["entry", "gamepad", "waiting", "surface"].contains(currentKind) }
  /// The LCD of the controller on screen: the pad's, or the wheel's or flight's.
  private var lcd: LCDScreen { pad.console ? pad.screen : (surface?.screen ?? pad.screen) }
  /// The interface orientation the controller was last drawn for (the island's edge).
  private var drawnOrientation: UIInterfaceOrientation?
  private var didOpenLaunchScreen = false
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if let o = view.window?.windowScene?.effectiveGeometry.interfaceOrientation, o != drawnOrientation {
      drawnOrientation = o
      gameSurface?.setNeedsLayout()
      pad.orientationChanged()
      (surface as? DrawnSurface)?.orientationChanged()
    }
    let safe = view.safeAreaInsets
    header.frame = CGRect(x: max(18, safe.left), y: safe.top + 6, width: 150, height: 30)
    toolbar.frame = CGRect(
      x: view.bounds.width - safe.right - 165, y: safe.top + 3, width: 150, height: 34)
    header.isHidden = padScreen
    status.isHidden = padScreen
    toolbar.isHidden = padScreen
    status.frame = CGRect(
      x: 20, y: view.bounds.height - safe.bottom - 25, width: view.bounds.width - 40, height: 22)
    // The controller fills the whole screen, edge to edge; it keeps its own controls clear of
    // the island or notch and the home bar.
    content.transform = .identity
    content.frame = padScreen ? view.bounds : CGRect(
      x: safe.left, y: safe.top + 48,
      width: view.bounds.width - safe.left - safe.right,
      height: view.bounds.height - safe.top - safe.bottom - 82)
    let turnedGame = gameSurface != nil && settingsMenu == nil && view.bounds.height > view.bounds.width
    if turnedGame {
      // The entire controller turns together, including its LCD and any bundled
      // status rail. UIKit applies the inverse transform to touches for us.
      content.bounds = CGRect(x:0,y:0,width:view.bounds.height,height:view.bounds.width)
      content.center = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
      content.transform = CGAffineTransform(rotationAngle:.pi/2)
    }
    if padScreen && gameSurface == nil && surface?.mode != .remote && Orientation.largeScreen(traitCollection) && Orientation.followsDevice && view.bounds.height > view.bounds.width {
      content.frame = ControllerGeometry.letterbox(content.frame,aspect:940/450)
    }
    pad.frame = content.bounds
    surface?.frame = content.bounds
    surfaceStatus.isHidden = gameSurface?.hasLCD != false || settingsMenu != nil
    let insets = turnedGame ? UIEdgeInsets(top:safe.right,left:safe.top,bottom:safe.left,right:safe.bottom) : safe
    refreshOriginStrip()
    // The origin strip sits outside the game's drawing, inside the safe area; the game's
    // screen starts below it and keeps the rest of the space.
    var gameTop: CGFloat = 0
    if gameSurface != nil, !originStrip.isHidden {
      let left = max(12,insets.left), right = max(12,insets.right)
      let width = min(560,content.bounds.width-left-right)
      originStrip.frame = CGRect(x:(content.bounds.width-width)/2,y:max(6,insets.top),width:width,height:SurfaceOriginStrip.height)
      gameTop = originStrip.frame.maxY + 4
    }
    if let gameSurface, !gameSurface.hasLCD {
      let left = max(12,insets.left), right = max(12,insets.right)
      let width = min(760,content.bounds.width-left-right), top = gameTop > 0 ? gameTop : max(8,insets.top)
      surfaceStatus.frame = CGRect(x:(content.bounds.width-width)/2,y:top,width:width,height:84)
      gameSurface.frame = CGRect(x:0,y:surfaceStatus.frame.maxY+8,width:content.bounds.width,height:max(1,content.bounds.height-surfaceStatus.frame.maxY-8))
    } else { gameSurface?.frame = CGRect(x:0,y:gameTop,width:content.bounds.width,height:max(1,content.bounds.height-gameTop)) }
    if let scroll = content.subviews.first as? UIScrollView {
      scroll.frame = content.bounds
      if let stack = scroll.subviews.first as? UIStackView {
        let width = min(620, scroll.bounds.width - 36)
        stack.frame = CGRect(
          x: (scroll.bounds.width - width) / 2, y: 18, width: width,
          height: stack.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
          ).height)
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: stack.frame.maxY + 30)
      }
    }
    cover.frame = view.bounds
    view.bringSubviewToFront(toolbar)
    view.bringSubviewToFront(header)
    if let guide = view.subviews.first(where:{ $0 is AppGuide }) { view.bringSubviewToFront(guide) }
    if !cover.isHidden { view.bringSubviewToFront(cover) }
  }
  private func makeButton(_ title: String, style: KeyButton.Style = .plastic, _ action: @escaping () -> Void) -> KeyButton {
    let b = KeyButton(title.shownUppercased, style: style, action: action)
    b.heightAnchor.constraint(equalToConstant: 52).isActive = true
    return b
  }
  private func label(_ text: String, size: CGFloat = 17) -> UILabel {
    let l = UILabel()
    l.text = text
    l.numberOfLines = 0
    l.textColor = UIColor.hex("#ddd8c8")
    l.font = Theme.rounded(size, size > 25 ? .heavy : .medium)
    return l
  }
  private func stack(_ title: String) -> UIStackView {
    removeSurface()
    content.subviews.forEach { $0.removeFromSuperview() }
    let scroll = UIScrollView()
    let s = UIStackView()
    s.axis = .vertical
    s.spacing = 17
    scroll.addSubview(s)
    content.addSubview(scroll)
    if !title.isEmpty { s.addArrangedSubview(label(title, size: 34)) }
    view.setNeedsLayout()
    return s
  }
  private func field(_ placeholder: String) -> UITextField {
    let f = UITextField()
    f.placeholder = placeholder
    f.borderStyle = .none
    f.backgroundColor = Theme.lcd
    f.textColor = Theme.lcdText
    f.tintColor = Theme.lcdText
    f.font = Theme.pixel(15)
    f.layer.cornerRadius = 12
    f.layer.borderWidth = 2
    f.layer.borderColor = UIColor.black.withAlphaComponent(0.6).cgColor
    f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10))
    f.leftViewMode = .always
    f.attributedPlaceholder = NSAttributedString(string: placeholder.shownUppercased, attributes: [.foregroundColor: Theme.lcdDim])
    // Typed in the app's language: a Turkish i keeps its dot in the pixel face.
    if L10n.dotsSmallI { f.defaultTextAttributes[L10n.languageKey] = L10n.tag }
    f.heightAnchor.constraint(equalToConstant: 48).isActive = true
    f.autocorrectionType = .no
    f.autocapitalizationType = .none
    return f
  }
  private func showEntry() {
    pad.screen.noticesSuspended = false
    removeGameSurface()
    currentKind = "entry"
    nameField.text = PlayerName.clean(UserDefaults.standard.string(forKey:"player-name") ?? "Player")
    showPlayer(nil, "CONTROLLER+")
    pad.connectionText = tr("READY TO PAIR")
    pad.linkStatus = ControllerLinkStatus()
    refreshBayComputers()
    showController(bay: .pair)
    pad.attract = true
  }
  /// The controller full screen in the chosen mode (gamepad, wheel or flight), with the pairing
  /// bay on its LCD when given. Every mode is the home screen's controller too, so a wheel can be
  /// tried before any game is joined.
  private func showController(bay mode: PairingBay.Mode?) {
    let want = ControllerMode.saved
    if want == .gamepad {
      savedThrottle = (surface as? FlightView)?.throttle ?? 0
      removeSurface()
      content.subviews.forEach { if $0 !== pad { $0.removeFromSuperview() } }
      if pad.superview !== content { content.addSubview(pad) }
    } else if surface?.mode != want, settingsMenu == nil && gameMenu == nil || !pad.console {
      // An open menu keeps its console; the chosen controller comes back when it closes.
      installSurface(want)
    }
    bay.attach(lcd)
    if let mode {
      if !bay.active || bay.mode != mode { bay.show(mode) }
      lcd.flash()
    } else if bay.active {
      bay.hide()
    }
    refreshLCDNotice()
    view.setNeedsLayout()
  }
  private func removeGameSurface() {
    legacyDesktopTyping = false
    gameSurface?.stop()
    gameSurfaceIsDesktop = false
    gameSurface?.removeFromSuperview()
    surfaceStatus.removeFromSuperview()
    originStrip.removeFromSuperview()
    let steers = tilt && gameSurface != nil && surface == nil
    gameSurface = nil
    // Tilt steering rested while the game's own screen was up.
    if steers { tilt = false; toggleMotion() }
    refreshLookTilt()
  }
  /// Every game-drawn screen shows its real origin and a local DISCONNECT, except one from a
  /// remembered computer this phone authenticated, and local previews with no connection.
  private func refreshOriginStrip() {
    let origin = session.closed || session.settingsPeer != nil ? "" : session.originLabel
    originStrip.show(origin: gameSurface == nil || settingsMenu != nil ? "" : origin, typing: gameSurface?.hasKeyboard == true)
  }
  @discardableResult private func showGameSurface(_ v: [String: Any], freshPlayableView: Bool = true) -> Bool {
    guard SurfaceModel.normalize(v["surface"]) != nil else { return false }
    if gameSurface == nil {
      removeSurface()
      releaseLookMotion()
      motion.stopDeviceMotionUpdates()
      tiltValue = nil
      view.endEditing(true)
      if bay.active { bay.hide() }
      pad.attract = false
      content.subviews.forEach { $0.removeFromSuperview() }
      selectedDial = 0
      let drawn = GameSurfaceView()
      drawn.onEvent = { [weak self] name, payload in
        guard let self else { return }
        VisitLog.shared.pressed()
        if name == "surface-switch" { Analytics.shared.track("mode_change",["mode":payload["to"] as? String ?? "","source":"surface-quick"]) }
        if gameSurfaceIsDesktop {
          if name == "desktop-typing" {
            gameSurface?.cancelTouches()
            legacyDesktopTyping.toggle()
            _ = showGameSurface(["surface":LegacyDesktopSurface.make(latestView,typing:legacyDesktopTyping)])
            return
          }
          for (event,value) in LegacyDesktopSurface.events(name,payload) { session.event(event,value) }
        } else if latestView["kind"] as? String == "keypad", name == "legacy-select", let index = payload["index"] as? Int, (0..<4).contains(index) {
          selectedDial = index
          session.event("select",["index":index])
          if let adapted = LegacyPrivateSurface.make(latestView,shared:latest,selectedDial:selectedDial) { _ = showGameSurface(["surface":adapted],freshPlayableView:false) }
        } else if latestView["kind"] as? String == "keypad", name == "legacy-dial", let value = payload["value"] as? Int, (0...9).contains(value) {
          session.event("dial",["index":selectedDial,"value":value])
        } else { session.event(name,payload) }
      }
      drawn.onGameAction = { [weak self] in
        guard let self, self.liveGameControls else { return }
        self.playReview.game.action(at: ProcessInfo.processInfo.systemUptime)
      }
      drawn.onMenu = { [weak self] in self?.options() }
      drawn.onDisconnect = { [weak self] in self?.leave(considerReview: true) }
      drawn.onDetails = { [weak self] in self?.showConnectionDetails() }
      drawn.disconnects = session.hostPresent == false
      drawn.onTimedButton = { [weak self] index, down, at in
        guard let self, session.controls.buttons.indices.contains(index) else { return }
        session.controls.buttons[index] = down ? 1 : 0
        session.sendInput(force:true,at:at)
      }
      content.addSubview(drawn)
      content.addSubview(surfaceStatus)
      content.addSubview(originStrip)
      originStrip.onDisconnect = { [weak self] in self?.leave(considerReview: true) }
      surfaceStatus.onMenu = { [weak self] in self?.options() }
      surfaceStatus.onSelect = { [weak self] in
        guard let self else { return }
        if disconnectAvailable { leave(considerReview: true); return }
        guard session.ready, gameSurface?.connectionSuspended == false else { return }
        let current = session.generation
        session.controls.buttons[8] = 1; session.sendInput(force:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { [weak self] in
          guard let self, session.generation == current else { return }
          session.controls.buttons[8] = 0; session.sendInput(force:true)
        }
      }
      surfaceStatus.disconnects = session.hostPresent == false
      gameSurface = drawn
    }
    currentKind = "surface"
    gameSurface?.localTextLimit = latestView["kind"] as? String == "desktop" ? 256 : nil
    gameSurface?.theme = pad.theme
    _ = gameSurface?.show(v["surface"])
    refreshOriginStrip(); view.setNeedsLayout()
    // Cancelling the old surface must release its mouse before changing event adapters.
    gameSurfaceIsDesktop = latestView["kind"] as? String == "desktop"
    if freshPlayableView, session.ready, !connectionBlocksSurface { surfaceNeedsView = false }
    gameSurface?.shared(latest, watching: watchesDrawing)
    refreshLCDNotice()
    if settingsMenu != nil {
      gameSurface?.isHidden = true
      if pad.superview !== content { content.addSubview(pad) }
    }
    setNeedsStatusBarAppearanceUpdate()
    view.setNeedsLayout()
    applyOrientation()
    return true
  }
  #if DEBUG
  private func captureSurface(_ args: [String]) {
    let name = args.firstIndex(of: "--demo").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } ?? "artist"
    guard let url = Bundle.main.url(forResource: "surface-demos", withExtension: "json"),
      let data = try? Data(contentsOf: url), let demos = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let demo = demos[name] as? [String: Any], let v = demo["view"] as? [String: Any] else { return }
    latest = demo["state"] as? [String: Any] ?? [:]
    render(v)
    gameSurface?.playerLanguage = "en"
    // Deterministic evidence: one second into the demo, with the flash still visible.
    if !args.contains("--surface-live") { gameSurface?.captureTime = 1.15 }
    if args.contains("--surface-test") {
      session.captureEventSink = { [weak self] frame in self?.gameSurface?.captureEvents.append(frame) }
      session.captureInputSink = { [weak self] frame in self?.gameSurface?.captureEvents.append(frame) }
    }
  }
  #endif
  // MARK: Captures and demo

  private func applyPose(_ v: [String: Double]) {
    if let wheel = surface as? WheelView { wheel.pose(steer: v["steer"], gas: v["gas"], brake: v["brake"]) }
    if let flight = surface as? FlightView { flight.pose(roll: v["roll"], pitch: v["pitch"], throttle: v["throttle"]) }
  }
  /// Captures: what a game's own view makes of the controller. --screen wheel --demo car (car-held holds
  /// both keys, car-boost and car-drift one), --screen flight --demo slalom, and --demo menu for the menu pad.
  private static func demoView(_ args: [String]) -> [String: Any]? {
    guard let i = args.firstIndex(of: "--demo"), args.indices.contains(i + 1) else { return nil }
    let drift: [String: Any] = ["button": "face.west", "label": "DRIFT", "look": "tire"]
    let boost: [String: Any] = ["button": "face.south", "label": "BOOST", "look": "boost", "needs": 0.3]
    let dash: [String: Any] = ["lcd": ["128 KM/H", "BOOST READY"], "rpm": 0.55, "charge": ["face.south": 0.74]]
    let car: [String: Any] = ["kind": "gamepad", "title": "Car Demo", "cockpit": ["left": drift, "right": boost], "instruments": dash]
    switch args[i + 1] {
    case "car", "car-held", "car-boost", "car-drift": return car
    case "slalom":
      let up: [String: Any] = ["button": "face.north", "label": "BOOST", "look": "boost"]
      let fire: [String: Any] = ["button": "face.south", "label": "FIRE", "look": "fire"], steady: [String: Any] = ["button": "face.west", "label": "STEADY"]
      let cockpit: [String: Any] = ["left": up, "right": [fire, steady]]
      let sky: [String: Any] = ["lcd": ["340 KM/H", "RING 4 OF 12"], "attitude": ["roll": 14.0, "pitch": 6.0]]
      return ["kind": "gamepad", "title": "Sky Slalom", "cockpit": cockpit, "instruments": sky]
    case "menu":
      let rows: [[String: Any]] = [["label": "RESUME"], ["label": "RESET CAR"], ["label": "CHANGE VIEW", "value": "BEHIND"]]
      let menu: [String: Any] = ["title": "PAUSED", "rows": rows, "at": 1]
      return car.merging(["menu": menu]) { $1 }
    default: return nil
    }
  }
  private var didShowDemo = false
  private func showDemoView(_ args: [String]) {
    guard !didShowDemo, let demo = Self.demoView(args) else { return }
    didShowDemo = true
    // The controller's name would stand on its display for the first seconds.
    announcedMode = ControllerMode.saved == .gamepad ? tr("Game controller") : tr(ControllerMode.saved.title)
    render(demo)
    showPlayer(nil, "PLAYER 1")
    pad.connectionText = "SAME WI-FI · 3 MS"
    pad.linkStatus = ControllerLinkStatus(state: .connected, roundTrip: 3)
    // The keys are there once the wheel has its size.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
      guard let wheel = self?.surface as? WheelView else { return }
      wheel.layoutIfNeeded()
      if args.contains("car-held") || args.contains("car-drift") { wheel.demoPress(2, true) }
      if args.contains("car-held") || args.contains("car-boost") { wheel.demoPress(0, true) }
    }
  }
  private var demoTimer: Timer?
  /// Gamepad presses, then the wheel (steering, gas building through the shift lights, a brake),
  /// flight into the afterburner with FIRE, the dual-stick pad, and settings on the big screen.
  private func runDemo() {
    var steps: [(Double, () -> Void)] = []
    func mode(_ m: ControllerMode, skin: String, complete: Bool = false) {
      ControllerMode.saved = m
      pad.completeControls = complete
      pad.skinName = skin
      showPlayer(nil, "PLAYER 1")
      pad.connectionText = "DIRECT · 4 MS"
      pad.linkStatus = ControllerLinkStatus(state: .connected, roundTrip: 4)
      showPad()
    }
    func tap(_ at: Double, _ i: Int) {
      steps.append((at, { [weak self] in
        guard let self else { return }
        if let w = surface as? WheelView { w.demoPress(i, true) } else if let f = surface as? FlightView { f.demoPress(i, true) } else { pad.showPressed([i]) }
      }))
      steps.append((at + 0.22, { [weak self] in
        guard let self else { return }
        if let w = surface as? WheelView { w.demoPress(i, false) } else if let f = surface as? FlightView { f.demoPress(i, false) } else { pad.showReleased([i]) }
      }))
    }
    steps.append((0, { mode(.gamepad, skin: "classic") }))
    for (k, i) in [0, 1, 2, 3].enumerated() { tap(0.7 + Double(k) * 0.32, i) }
    for (k, i) in [12, 15, 13, 14].enumerated() { tap(2.1 + Double(k) * 0.22, i) }
    steps.append((3.2, { mode(.wheel, skin: "classic") }))
    tap(5.2, 5)
    tap(6.2, 4)
    steps.append((8.0, { mode(.flight, skin: "classic") }))
    for k in 0..<4 { tap(10.8 + Double(k) * 0.35, 0) }
    steps.append((12.6, { mode(.gamepad, skin: "classic", complete: true) }))
    tap(13.1, 6)
    tap(13.5, 7)
    tap(13.9, 0)
    steps.append((14.6, { [weak self] in self?.options() }))
    for k in 0..<4 { steps.append((15.1 + Double(k) * 0.35, { [weak self] in self?.lcd.move(1) })) }
    steps.append((16.8, { [weak self] in self?.closeSettings() }))
    // The finale: Pro finishes, named as Pro in the overlay (App Store 2.3.2).
    steps.append((17.1, { mode(.gamepad, skin: "neon") }))
    for (k, i) in [1, 2, 3].enumerated() { tap(17.5 + Double(k) * 0.3, i) }
    steps.append((18.6, { mode(.wheel, skin: "afterglow") }))
    steps.sort { $0.0 < $1.0 }
    let start = CACurrentMediaTime()
    var next = 0
    demoTimer?.invalidate()
    demoTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] timer in
      Task { @MainActor in
        guard let self else { return timer.invalidate() }
        let t = CACurrentMediaTime() - start
        while next < steps.count && steps[next].0 <= t { steps[next].1(); next += 1 }
        // Continuous motion while the wheel or flight is showing.
        if let w = self.surface as? WheelView, (t >= 3.2 && t < 8) || t >= 18.6 {
          let u = t - 3.2
          let braking = u > 3.4 && u < 4.1
          w.pose(steer: 0.6 * sin(u * 1.5), gas: braking ? 0 : min(1, max(0, (u - 0.3) / 2.4)), brake: braking ? 0.85 : 0)
        }
        if let f = self.surface as? FlightView, t >= 8, t < 12.6 {
          let u = t - 8
          f.pose(roll: 0.55 * sin(u * 1.3), pitch: 0.35 * sin(u * 0.9 + 0.5), throttle: min(1, u / 2.6))
        }
        if t > 21.5 { timer.invalidate() }
      }
    }
  }

  // MARK: Practice

  private(set) var practice: PracticeGame?
  private var practiceLink: FrameLink?
  private var canPractice: Bool {
    currentKind == "entry" && session.closed && !session.ready && !joinPending && pendingNameJoin == nil
  }

  private func startPractice(capture: [String] = []) {
    guard canPractice, settingsMenu == nil else { return }
    playReview.cancel()
    if practice != nil { stopPractice(returnHome: false) }
    guard let game = PracticeGame(mode: ControllerMode.saved, labels: pad.labelSet, feedback: feedbackPlayer) else { return }
    #if DEBUG
    if !capture.isEmpty { game.capture(capture) }
    #endif
    practice = game
    paintPracticeKeys()
    physical.hold()
    menuPrevious = Controls()
    bay.hide()
    pad.attract = false
    pad.linkStatus = ControllerLinkStatus()
    refreshDisconnectKeys()
    pad.selectCloses = true
    lcd.clearMessage()
    lcd.practice = game
    game.onChoice = { [weak self] in self?.practiceLayout() }
    practiceLayout()
    resendThrottle()
    practiceLink = FrameLink(fps: 120) { [weak self] now in
      guard let self, let game = practice, !inputPaused, settingsMenu == nil, presentedViewController == nil else { return }
      guard game.advance(to: now) else { return }
      lcd.setNeedsDisplay()
      if let drawn = surface as? DrawnSurface { drawn.big.charge = game.charge(of: drawn.cockpit) }
    }
    updateIdleTimer()
  }

  /// The games show the player's own keys: the pad's caps by position, or the Remote's two.
  private func paintPracticeKeys() {
    if let remote = surface as? RemoteView { practice?.setCaps { remote.capColor($0) } }
    else { practice?.setCaps { pad.theme.buttons[[2, 1, 3, 0][$0]] } }
  }

  private func practiceLayout() {
    guard let game = practice else { return }
    switch game.mode {
    case .gamepad: pad.practiceSticks = game.sticks
    case .wheel, .flight: surface?.cockpit = game.cockpit
    case .remote: surface?.setNeedsLayout()
    }
    view.setNeedsLayout()
  }

  private func practiceInput(_ c: Controls) {
    if practice?.input(c) == true { stopPractice() }
  }

  private func stopPractice(returnHome: Bool = true) {
    guard let game = practice else { return }
    practiceLink?.stop()
    practiceLink = nil
    game.finish()
    Analytics.shared.practicing(false)
    feedbackPlayer.stop()
    pad.screen.practice = nil
    surface?.screen.practice = nil
    pad.selectCloses = false
    pad.practiceSticks = nil
    surface?.cockpit = nil
    if let drawn = surface as? DrawnSurface { drawn.big.charge = drawn.instruments.charge }
    surface?.reset()
    surface?.setNeedsLayout()
    practice = nil
    physical.hold()
    menuPrevious = Controls()
    refreshDisconnectKeys()
    if returnHome && currentKind == "entry" {
      bay.attach(lcd)
      bay.show(.pair)
      pad.attract = true
    }
    updateIdleTimer()
    view.setNeedsLayout()
  }

  /// Swaps the controller while the settings menu stays open on the new one's LCD.
  private func switchModeLive() {
    session.neutral()
    pad.reset()
    surface?.reset()
    guard isViewLoaded, padScreen else { return }
    if settingsMenu == nil {
      if currentKind != "surface" { showController(bay: bay.active ? bay.mode : nil) }
      if practice != nil { startPractice() }
      refreshGameMenu()
      return
    }
    guard settingsMenu?.title == "Menu" else { return }
    Analytics.shared.track("mode_change", ["mode": ControllerMode.saved.rawValue])
    // The menu stays on the big screen; the chosen controller appears when it closes.
    let cursor = settingsMenu?.cursor ?? 0
    let menu = makeMenu()
    menu.cursor = min(cursor, menu.rows.count - 1)
    openMenu(menu)
  }
  /// The home's keys (Kaan, 18 Dec 2026): SELECT is SCAN QR (handled with the other keys that
  /// belong to the phone), START is ENTER CODE, and the accept key plays on the computer this
  /// phone used last, or scans when it remembers none: A, or Cross with shapes, the key the LCD
  /// draws beside PLAY ON. On the Remote it is the main key, whose letter is A for both letter
  /// choices. MENU opens everything else.
  private func homeInput(_ c: Controls) {
    if c.buttons.indices.contains(where: { c.buttons[$0] > 0.5 && menuPrevious.buttons[$0] <= 0.5 }) { playReview.cancel(); bay.touched() }
    let was = menuPrevious
    menuPrevious = c
    func pressed(_ i: Int) -> Bool { c.buttons[i] > 0.5 && was.buttons[i] <= 0.5 }
    if pressed(surface is RemoteView || pad.labelSet.confirmsAtBottom ? 0 : 1) {
      if let last = ComputerStore.all().first { connect(last) } else { scan() }
    } else if pressed(9) {
      enterCode()
    }
  }
  /// Somebody's first game on this phone is running, or ended without the question.
  private var firstGame = false
  /// After somebody's first game, one question on the controller's own screen. Without Usage data
  /// nobody would read the answer.
  private func askAfterFirstGame() {
    guard firstGame else { return }
    firstGame = false
    if Analytics.shared.enabled { askIfItWorked() }
  }
  private func askIfItWorked() {
    let question = LCDMenu(title: "Did it work?", rows: [
      LCDMenu.Row(title: "Yes, it did", tone: .primary, help: "Thank you. Have fun!") { [weak self] _ in VisitLog.shared.worked(true); self?.closeSettings() },
      LCDMenu.Row(title: "No", help: "Tell us what went wrong. It takes a minute.") { [weak self] _ in VisitLog.shared.worked(false); self?.closeSettings(); self?.showReport() },
      LCDMenu.Row(title: "Skip", help: "Back to the controller.") { [weak self] _ in self?.closeSettings() }], footer: "A choose · B close") { [weak self] in self?.closeSettings() }
    question.asks = true
    openMenu(question)
  }
  /// MENU opens the menu; in the menu the same key is BACK: one step back, as B is.
  private func menuKey() {
    guard !proPageOpen else { return }
    if settingsMenu != nil { lcd.goBack() } else { options() }
  }
  /// What the home knows about remembered computers: how many, and the one played on last.
  private func refreshBayComputers() {
    let list = ComputerStore.all()
    bay.computers = list.count
    bay.lastComputer = list.first?.name
  }
  /// D-pad (or stick) up and down pick a row, left and right change a choice, A or START accepts
  /// it and moves on (or opens a row that is not a choice), B or SELECT goes back.
  private func menuInput(_ c: Controls) {
    let was = menuPrevious
    menuPrevious = c
    func pressed(_ i: Int) -> Bool { c.buttons[i] > 0.5 && was.buttons[i] <= 0.5 }
    func pushed(_ axis: Int, _ sign: Double) -> Bool { c.axes[axis] * sign > 0.6 && was.axes[axis] * sign <= 0.6 }
    // The key printed A (or Cross) accepts: the bottom button unless B is printed there.
    let confirm = pad.labelSet.confirmsAtBottom ? 0 : 1, cancel = pad.labelSet.confirmsAtBottom ? 1 : 0
    let screen = lcd
    if pressed(12) || pushed(1, -1) { screen.move(-1) }
    if pressed(13) || pushed(1, 1) { screen.move(1) }
    if pressed(14) || pushed(0, -1) { screen.adjust(-1); screen.hold(-1) }
    if pressed(15) || pushed(0, 1) { screen.adjust(1); screen.hold(1) }
    // Letting go of left or right ends a held bar's steps.
    if c.buttons[14] <= 0.5 && c.buttons[15] <= 0.5 && abs(c.axes[0]) <= 0.6 && (was.buttons[14] > 0.5 || was.buttons[15] > 0.5 || abs(was.axes[0]) > 0.6) { screen.hold(0) }
    if pressed(confirm) || pressed(9) { screen.confirm() }
    if pressed(cancel) || pressed(8) { screen.goBack() }
  }
  private func showComputers() {
    session.neutral()
    guard padScreen else { return legacyComputers() }
    let list = ComputerStore.all()
    var rows = list.map { computer in
      var row = LCDMenu.Row(title: computer.name, value: { Self.lastPlayed(computer.lastUsed) }, adjustable: false) { [weak self] _ in self?.computerMenu(computer) }
      row.label = computer.name; row.names = [computer.name]
      return row
    }
    rows.append(LCDMenu.Row(title: "Scan a new one", tone: .primary) { [weak self] _ in self?.closeSettings(); self?.scan() })
    rows.append(LCDMenu.Row(title: "Back") { [weak self] _ in self?.returnToLookRow("My computers") })
    openMenu(LCDMenu(title: list.isEmpty ? "No computers yet" : "My computers", rows: rows, footer: "A play · B back") { [weak self] in self?.returnToLookRow("My computers") })
  }
  private func computerMenu(_ computer: RememberedComputer) {
    let menu = LCDMenu(title: computer.name, rows: [
      LCDMenu.Row(title: "PLAY", tone: .primary) { [weak self] _ in self?.closeSettings(); self?.connect(computer) },
      LCDMenu.Row(title: "Forget", tone: .danger) { [weak self] _ in
        guard let self else { return }
        // Forgetting the computer this phone is on ends that connection: back to the home screen,
        // not a controller that reaches nothing.
        let connected = !session.closed && session.computerID == computer.id
        session.unpair(computer.id)
        ComputerStore.remove(computer.id)
        if connected { leave() }
        refreshBayComputers()
        lcd.say(tr("Forgot {0}", computer.name), names: [computer.name])
        showComputers()
      },
      LCDMenu.Row(title: "Back") { [weak self] _ in self?.showComputers() },
    ], footer: computer.os.uppercased()) { [weak self] in self?.showComputers() }
    menu.label = computer.name; menu.names = [computer.name]
    openMenu(menu)
  }
  private static func lastPlayed(_ date: Date) -> String {
    let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
    return days == 0 ? tr("Today") : days == 1 ? tr("1 day") : tr("{0} days", days)
  }
  private func openMenu(_ menu: LCDMenu) {
    playReview.game.pause()
    playReview.cancel()
    gameSurface?.cancelTouches()
    settingsMenu = menu
    practice?.suspend()
    gameMenu = nil
    refreshDisconnectKeys()
    menuPrevious = Controls()
    letGo()
    pad.reset()
    pad.attract = false
    enterConsole()
    lcd.noticesSuspended = true
    lcd.clearMessage()
    lcd.menu = menu
    lcd.flash()
    applyOrientation()
  }
  /// A list opens or closes, the phone's own or a game's. Nothing held before it counts after it, on the
  /// phone or on a connected gamepad, and the game hears a controller at rest at once.
  private func letGo() {
    physical.hold()
    tiltValue = nil
    session.neutral()
  }
  /// Menus get a big screen: the controller turns into the console shape; wheel and flight hand
  /// over to it until the menu closes. `game`: the list on it is the game's own.
  private func enterConsole(game: Bool = false) {
    guard padScreen, !pad.console || pad.gameConsole != game else { return }
    if let gameSurface {
      gameSurface.isHidden = true
      if pad.superview !== content { content.addSubview(pad) }
      bay.attach(pad.screen)
      view.setNeedsLayout()
      view.layoutIfNeeded()
    }
    if surface != nil {
      savedThrottle = (surface as? FlightView)?.throttle ?? 0
      surface?.reset()
      surface?.isHidden = true
      if pad.superview !== content { content.addSubview(pad) }
      bay.attach(pad.screen)
      view.setNeedsLayout()
      view.layoutIfNeeded()
    }
    UIView.transition(with: pad, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.pad.gameConsole = game; self.pad.console = true }
  }
  private func closeSettings() {
    guard settingsMenu != nil else { return }
    // A held Pro look that is not being decided on the Get Pro page goes, without a notice
    // (a scan, a disconnect, a join). A list that previews its highlight (the finishes) leaves
    // nothing behind when it closes.
    if menuCandidate != nil {
      menuCandidate = nil
      if mixDecision == nil { previewingLook = false; show(look: keptLook) }
    } else if settingsMenu?.onHighlight != nil { show(look: mixDecision ?? keptLook) }
    settingsMenu = nil; menuGroup = nil
    refreshDisconnectKeys()
    defer { scheduleViewResult(); applyOrientation() }
    if previewPixels, !Purchases.shared.available {
      pad.pixelFX = .off
      lcd.say(tr("Button sparks is part of Pro"))
    }
    previewPixels = false
    if let pack = previewSound, !Purchases.shared.available { lcd.say(tr("{0} sounds are part of Pro", tr(pack.title))) }
    previewSound = nil
    session.settings.changed()
    lcd.menu = nil
    lcd.noticesSuspended = false
    letGo()
    // The game has its own list open: that takes the screen back.
    if wantedGameMenu != nil { return refreshGameMenu() }
    leaveConsole()
  }
  /// The console goes, and the chosen controller stands there again.
  private func leaveConsole() {
    if pad.console { UIView.transition(with: pad, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.pad.console = false; self.pad.gameConsole = false } }
    if currentKind == "surface", let gameSurface {
      pad.removeFromSuperview()
      gameSurface.theme = pad.theme
      gameSurface.isHidden = false
      view.setNeedsLayout()
      return
    }
    if padScreen && (surface?.mode ?? .gamepad) != ControllerMode.saved { showController(bay: bay.active ? bay.mode : nil) }
    if let surface, surface.mode == ControllerMode.saved {
      surface.isHidden = false
      pad.removeFromSuperview()
      bay.attach(surface.screen)
      resendThrottle()
    }
    // Reuse the practice game when the mode did not change.
    if let practice {
      if practice.mode != ControllerMode.saved { startPractice() }
      else {
        practice.setLabels(pad.labelSet)
        paintPracticeKeys()
        lcd.practice = practice
        practiceLayout()
      }
    }
    if bay.active { bay.refresh() }
    if currentKind == "entry", practice == nil { pad.attract = true }
    view.setNeedsLayout()
  }

  // MARK: A game's own list

  /// The list the phone should show now: the game's own open one, on every controller but the Remote,
  /// while the game and the connection are there.
  private var wantedGameMenu: GameMenu? {
    guard currentKind == "gamepad", practice == nil, ControllerMode.saved != .remote, !connectionBlocksSurface else { return nil }
    return GameMenu(latestView)
  }
  /// Follows the game: opens its list on the menu pad, keeps rows and the chosen one in step, and brings
  /// the controller back when it closes. Opening and closing let go of every key and pedal.
  private func refreshGameMenu() {
    // The phone's own menu is in front; closing it comes back here.
    guard settingsMenu == nil else { return }
    guard let list = wantedGameMenu else {
      guard gameMenu != nil else { return }
      gameMenu = nil
      letGo()
      pad.screen.menu = nil
      pad.screen.noticesSuspended = false
      leaveConsole()
      UIAccessibility.post(notification: .screenChanged, argument: nil)
      return
    }
    guard list != gameMenu else { return }
    let opens = gameMenu == nil, moved = gameMenu?.at != list.at
    gameMenu = list
    if opens {
      // Another shape was chosen in the phone's menu while the Remote waited behind it. It goes now, not when
      // the list closes: its motion would go on under the list.
      if surface is RemoteView { removeSurface() }
      letGo()
      pad.reset()
      pad.attract = false
      enterConsole(game: true)
      pad.screen.noticesSuspended = true
      pad.screen.clearMessage()
    }
    let menu = LCDMenu(list) { [weak self] row in
      // The phone shows the row as chosen at once; what it does is up to the game.
      self?.gameMenu?.at = row
      self?.session.event("menu", ["row": row])
    }
    pad.screen.menu = menu
    if opens {
      pad.screen.flash()
      UIAccessibility.post(notification: .screenChanged, argument: nil)
    } else if moved {
      UIAccessibility.post(notification: .announcement, argument: [menu.spoken(list.at), list.rows[list.at].help].compactMap { $0 }.joined(separator: ", "))
    }
  }
  /// What the menu pad sends while a game's list is on it: the check is button 0 and the back arrow
  /// button 1 wherever they stand on this phone, START is 9 and the arrows are 12 to 15. Nothing else.
  static func gameMenuKeys(_ c: Controls, checkAtBottom: Bool) -> Controls {
    var out = Controls()
    out.at = c.at
    for i in [9, 12, 13, 14, 15] { out.buttons[i] = c.buttons[i] }
    out.buttons[0] = c.buttons[checkAtBottom ? 0 : 1]
    out.buttons[1] = c.buttons[checkAtBottom ? 1 : 0]
    return out
  }
  private func sendMenuKeys(_ keys: Controls) {
    played(keys)
    session.controls.axes = keys.axes
    session.controls.buttons = keys.buttons
    session.sendInput(at: keys.at)
  }
  /// In the older drawing view everybody but the artist watches: the game's picture is the whole one.
  private var watchesDrawing: Bool { latestView["kind"] as? String == "drawing" && latestView["artist"] as? Bool != true }
  /// The throttle lever stays where the player left it while the menu, Control Center or a dropped
  /// connection lets go of everything, so the game gets its position again afterwards. Only the flight
  /// stick on the screen speaks for its lever.
  private func resendThrottle() {
    if settingsMenu == nil, gameMenu == nil, let flight = surface as? FlightView, !flight.isHidden, flight.superview != nil { flight.restoreThrottle(flight.throttle) }
  }
  private func legacyComputers() {
    let panel = ComputersPanel()
    panel.modalPresentationStyle = .overFullScreen
    panel.modalTransitionStyle = .crossDissolve
    panel.onPlay = { [weak self] c in self?.connect(c) }
    panel.onForget = { [weak self] c in self?.session.unpair(c.id) }
    panel.onScan = { [weak self] in self?.scan() }
    panel.onCode = { [weak self] in
      guard let self else { return }
      if currentKind != "entry" { leave(considerReview: false) }
      bay.setMode(.code)
    }
    (presentedViewController ?? self).present(panel, animated: true)
  }
  /// One tap back to a computer this phone remembers.
  func connect(_ computer: RememberedComputer) {
    stopPractice()
    playReview.reset()
    VisitLog.shared.trying(.again, desktop: true)
    joinPending = true
    refreshDisconnectKeys()
    do {
      if let secret = ComputerStore.secret(for: computer.id) { feedbackPlayer.connect(try Pairing(remembered: computer, secret: secret)) }
      try session.connect(to: computer, name: nameField.text ?? "Player")
      gameModes = GameModeSelection(); endGameMode()
      resetFeedbackWarnings()
      currentKey = ""
      if bay.active { bay.say(tr("CONNECTING TO {0}", computer.name), seconds: 3, names: [computer.name]) }
    } catch {
      joinPending = false
      refreshDisconnectKeys()
      session.showIssue(.make("S3"))
      Theme.warning()
    }
  }
  /// The game that picked a shape for its own play is over: the player's own shape comes back.
  private func endGameMode() {
    guard let gameMode = ControllerMode.game else { return }
    ControllerMode.game = nil
    guard gameMode != ControllerMode.own else { return }
    session.neutral(); pad.reset(); surface?.reset()
    if isViewLoaded, padScreen, settingsMenu == nil, currentKind != "surface" { showController(bay: bay.active ? bay.mode : nil) }
    refreshGameMenu()
    refreshSettingsMenu()
    applyOrientation()
  }
  private func leave(considerReview: Bool = false) {
    // Only the player's own exit is a break. A lost host or a new scan is not.
    let eligible = considerReview && liveGameControls && playReview.game.qualifies(at: ProcessInfo.processInfo.systemUptime)
    playReview.reset()
    feedbackPlayer.setActive(false)
    VisitLog.shared.left()
    session.close()
    latestView["menu"] = nil; refreshGameMenu()
    // Leaving from the menu (the Remote's MENU → DISCONNECT, or the Disconnect row) lands on the
    // home screen, never on a menu left open over it.
    closeSettings()
    endGameMode()
    temporaryNotice = nil; welcomeTimer?.invalidate()
    pad.screen.clearMessage(); surface?.screen.clearMessage()
    joinPending = false; latest = [:]; currentKey = ""
    latestView = [:]
    resetFeedbackWarnings()
    gameModes = GameModeSelection(); surfaceNeedsView = false
    session.showIssue(nil)
    updateIssue(nil)
    pad.cockpit = nil; pad.instruments = GamepadInstruments(); pad.playerColor = nil
    applyLabels()
    gameWantsComplete = false
    applyPadStyle()
    showEntry()
    if considerReview { askAfterFirstGame() }
    if eligible, let scene = view.window?.windowScene {
      playReview.afterLeaving(scene: scene) { [weak self, weak scene] in
        guard let self, let scene, let window = viewIfLoaded?.window else { return false }
        return window.isKeyWindow && window.windowScene === scene && !inputPaused && !playing &&
          session.closed && !joinPending && pendingNameJoin == nil && currentKind == "entry" &&
          bay.active && bay.mode == .pair && settingsMenu == nil && practice == nil &&
          !proPageOpen && presentedViewController == nil && !isBeingDismissed
      }
    }
  }
  /// "PLAYER 2" on the glass; `english` for problem reports.
  private static func playerName(_ id: String, english: Bool = false) -> String {
    if id.count > 1, id.first == "p", let n = Int(id.dropFirst()) { return english ? "PLAYER \(n)" : tr("PLAYER {0}", n) }
    return id.uppercased()
  }
  private func scan() {
    playReview.cancel()
    guard presentedViewController == nil else { return }
    session.neutral()
    pad.reset()
    let qr = QRScanner()
    qr.onScan = { [weak self] text in
      Analytics.shared.track("qr_scan")
      Analytics.shared.milestone(.scanned)
      self?.join(text, method: "qr")
    }
    qr.onIssue = { [weak self] code in
      guard let self else { return }
      // Each new problem counts once.
      if session.issue?.code != code { Analytics.shared.track("status_code", ["code": code]) }
      session.showIssue(.make(code))
    }
    qr.onReport = { [weak self] in self?.showReport() }
    qr.onCode = { [weak self] link in self?.joinByCode(link) }
    qr.onWebsite = { [weak self] in self?.showSupport(.computer) }
    // No computer yet: the scanner offers the free app's website and its link.
    qr.showsDesktopApp = DesktopLink.showsOnScanner
    qr.modalPresentationStyle = .fullScreen
    present(qr, animated: true)
  }

  /// The menu's Enter code row, START at home and YOUR COMPUTERS' ENTER CODE key (the scanner opens
  /// its own, over the camera). BACK goes one step back: to the menu's row when it came from there.
  private func enterCode(backToMenu: Bool = false) {
    guard presentedViewController == nil else { return }
    let panel = JoinCodeController()
    panel.onJoin = { [weak self, weak panel] link in
      panel?.dismiss(animated:true) { self?.joinByCode(link) }
    }
    if backToMenu { panel.onBack = { [weak self] in self?.returnToLookRow("Enter code") } }
    panel.modalPresentationStyle = .fullScreen
    present(panel,animated:true)
  }
  /// A link found by its code goes exactly where a scanned QR code's link goes.
  func joinByCode(_ link: String) {
    playReview.cancel()
    Analytics.shared.milestone(.scanned)
    join(link, method: "code")
  }
  /// A link the phone handed to this app: its camera scanned a computer's controller.plus code, or
  /// someone tapped a shared one. It goes where a code scanned in the app goes, and what is open
  /// closes first, as it does before the app's own scanner: menus, the guide, practice, panels. A
  /// link that is not a join link leaves everything as it is and says so (S2).
  func openLink(_ url: URL) {
    playReview.reset()
    let link = url.absoluteString
    guard (try? Pairing(link)) != nil else {
      session.showIssue(.make("S2"))
      Theme.warning()
      return
    }
    // A panel still opening or closing: try again once it has settled.
    if let presented = presentedViewController, presented.isBeingPresented || presented.isBeingDismissed {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.openLink(url) }
      return
    }
    closeSettings()
    view.subviews.compactMap { $0 as? AppGuide }.forEach { $0.dismissGuide() }
    if practice != nil { stopPractice() }
    // This link replaces a join still waiting for the first name, which must not come back
    // when the name panel closes.
    pendingNameJoin = nil
    let go = { [weak self] in
      guard let self else { return }
      session.neutral()
      pad.reset()
      // Usage data: a scan like the app's own scanner's, marked as arriving by link.
      JoinLink.track("qr_scan", ["via": "link"])
      Analytics.shared.milestone(.scanned)
      join(link, method: "link")
    }
    if presentedViewController != nil { dismiss(animated: false) { go() } } else { go() }
  }
  func join(_ raw: String, method: String = "link") {
    stopPractice()
    playReview.reset()
    let pairing: Pairing
    do { pairing = try Pairing(raw) } catch {
      session.showIssue(.make("S2"))
      Theme.warning()
      return
    }
    let way: VisitLog.Way = method == "qr" ? .qr : method == "code" ? .code : .link
    let desktop = pairing.fingerprint != nil || pairing.computerAddress != nil
    // A first game join asks for a name. Pairing with a computer (its code carries the computer's
    // certificate) and coming back to a kept seat never wait for it.
    if (UserDefaults.standard.string(forKey:"player-name") ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
      !ControllerSession.skipsNamePrompt(raw) {
      VisitLog.shared.trying(way, desktop: desktop, asks: true)
      pendingNameJoin = (raw,method)
      refreshDisconnectKeys()
      presentJoinNameIfNeeded()
      return
    }
    VisitLog.shared.trying(way, desktop: desktop)
    joinPending = true
    refreshDisconnectKeys()
    do {
      feedbackPlayer.connect(try Pairing(raw))
      try session.join(raw, name: nameField.text ?? "Player", method: method)
      gameModes = GameModeSelection(); endGameMode()
      resetFeedbackWarnings()
      UserDefaults.standard.set(nameField.text, forKey: "player-name")
      currentKey = ""
    } catch {
      joinPending = false
      refreshDisconnectKeys()
      session.showIssue(.make("S2"))
      Theme.warning()
    }
  }
  private func showPad() {
    currentKind = "gamepad"
    pad.attract = false
    showPlayer(GamepadInstruments.playerLabel(in: latestView), session.displayPlayerID.isEmpty ? tr("CLASSIC") : Self.playerName(session.displayPlayerID))
    showController(bay: nil)
    updateRemoteTitle()
  }
  /// Wheel and flight take the pad's place; the pad keeps the state and mirrors it to them.
  private func installSurface(_ mode: ControllerMode) {
    removeSurface()
    content.subviews.forEach { $0.removeFromSuperview() }
    let next: any ControlSurface
    switch mode {
    case .remote: next = RemoteView()
    case .wheel: next = WheelView()
    default: next = FlightView()
    }
    next.screen.onStatus = { [weak self] in self?.showConnectionDetails() }
    next.screen.diagnosticCode = session.issue?.code
    next.screen.notice = pad.screen.notice
    if let remote = next as? RemoteView {
      remote.selectedPage = savedRemotePage
      remote.statusCode = session.issue?.code
      remote.onDisconnect = { [weak self] in self?.leave(considerReview: true) }
      remote.onScan = { [weak self] in self?.scan() }
      remote.onToggleMotion = { [weak self] in self?.toggleRemoteMotion() }
      remote.configure(view: latestView["kind"] as? String == "remote" ? latestView : [:])
      remoteMotion.setHand(remote.hand)
      remoteMotion.setAutoCentre(latestView["kind"] as? String == "remote" && latestView["autoCentre"] as? Bool == true)
      remote.onAim = { [weak self] pointer, t in
        guard let self else { return }
        session.controls.axes[2] = pointer[0]; session.controls.axes[3] = pointer[1]
        session.controls.motion = nil; session.sendInput(at: t)
      }
      remote.onCenter = { [weak self, weak remote] in
        guard let self, let remote else { return }
        if let practice { practice.center(); return }
        let event = remoteMotion.center(at: ProcessInfo.processInfo.systemUptime*1000)
        session.controls.axes[2] = 0; session.controls.axes[3] = 0
        let display = remoteMotion.display
        session.controls.motion = remote.hasMotion ? display.output?.motion : nil
        if remote.hasMotion, let output = display.output { remote.sample(output,history:display.history) }
        session.sendInput(force: true)
        session.event(event.name, event.payload)
        lcd.say(tr("Forward centered"), seconds: 1)
      }
    }
    next.onMenu = { [weak self] in self?.options() }
    // Input first: restoring the throttle sends it, so after the settings close the game has the
    // lever's position again instead of the neutral input the open settings sent.
    next.onInput = { [weak self] c in self?.surfaceInput(c) }
    (next as? DrawnSurface)?.onDisconnect = { [weak self] in self?.leave(considerReview: true) }
    if let flight = next as? FlightView { flight.restoreThrottle(savedThrottle) }
    pad.mirror = next
    content.addSubview(next)
    surface = next
    // A replacement surface needs this orientation even if the window has not just rotated.
    (next as? DrawnSurface)?.orientationChanged()
    updateRemoteTitle()
    startSurfaceMotion()
    applyOrientation()
    view.setNeedsLayout()
  }
  /// On the home SELECT is SCAN QR.
  private func consumeScan(_ c: Controls) -> Bool {
    let down = c.buttons[8] > 0.5, fresh = down && !selectWasDown
    selectWasDown = down
    guard fresh, currentKind == "entry", !session.ready, settingsMenu == nil, practice == nil else { return false }
    scan(); return true
  }
  /// The Gamepad's SELECT belongs to the phone while the game is absent; never forward it as game input.
  /// Only the key that says DISCONNECT leaves: the wheel and the flight stick have their own way out
  /// (`onDisconnect`), and a connected gamepad has no such key.
  private func consumeDisconnect(_ c: Controls) -> Bool {
    let fresh = c.buttons[8] > 0.5 && !selectWasDown
    if consumeScan(c) { return true }
    guard disconnectAvailable, fresh else { return false }
    leave(considerReview: true); return true
  }
  /// In menus the paddles (bumpers) move, A or START picks, B goes back; tilt, pedals and
  /// throttle never change a value. Otherwise input goes to the game.
  private func surfaceInput(_ c: Controls) {
    let outbound = linkPresses.route(c, paused: padLinkPaused, lever: surface?.mode == .flight ? 7 : nil)
    if consumeScan(c) { return }
    guard !inputPaused, presentedViewController == nil else { return }
    // Under a game's own list the wheel or flight stick is out of sight and sends nothing.
    if gameMenu != nil { return }
    if settingsMenu == nil, practice != nil { return practiceInput(c) }
    if settingsMenu == nil, bay.active && bay.mode == .pair { return homeInput(c) }
    if settingsMenu != nil {
      var m = Controls()
      m.buttons = c.buttons
      m.buttons[12] = max(c.buttons[12], c.buttons[4])
      m.buttons[13] = max(c.buttons[13], c.buttons[5])
      m.buttons[6] = 0
      m.buttons[7] = 0
      menuInput(m)
      return
    }
    menuPrevious = c
    guard let outbound else { return }
    // Allow active steering while holding a pedal, never unattended motion.
    if c.at != nil || touchingController { played(outbound) }
    if surface?.mode == .remote {
      session.controls.axes[0] = outbound.axes[0]; session.controls.axes[1] = outbound.axes[1]
    } else { session.controls.axes = outbound.axes }
    session.controls.buttons = outbound.buttons
    session.sendInput(at:c.at)
  }
  private func removeSurface() {
    guard let current = surface else { return }
    if let remote = current as? RemoteView { savedRemotePage = remote.selectedPage }
    // Nothing of it goes on: a throttle that keeps its place would reach the game from the next controller.
    current.onInput = nil
    current.reset()
    session.neutral()
    if current.mode == .remote { session.clearMotionIssue() }
    remoteMotionEpoch += 1
    remoteMotion.pause()
    current.removeFromSuperview()
    surface = nil
    pad.mirror = nil
    motionLink?.stop()
    motionLink = nil
    motion.stopDeviceMotionUpdates()
    if tilt {
      tilt = false
      toggleMotion()
    }
    refreshLookTilt()
  }
  /// Tilt for the wheel and flight. Pulled, not pushed: every display frame (up to 120 Hz) reads
  /// the newest fused sample, turns it into the controller's state, moves the drawn wheel and
  /// sends, all in the same frame. Nothing queues behind a busy main thread, so the wheel can
  /// never trail the hands or replay stale readings.
  private func startSurfaceMotion() {
    releaseLookMotion()
    motionLink?.stop()
    motion.stopDeviceMotionUpdates()
    motionSamples = MotionSamples()
    motionDenied = false
    defer { reportMotionState() }
    guard let surface else { return }
    if surface.mode == .remote { startRemoteMotion(); return }
    guard surface.mode == .wheel ? MotionSettings.tiltSteering : MotionSettings.tiltFlight else { return }
    let fake = ProcessInfo.processInfo.arguments.contains("--fake-tilt")
    if !fake {
      guard motion.isDeviceMotionAvailable else { return }
      motion.deviceMotionUpdateInterval = 1 / 100
      let samples = motionSamples
      motion.startDeviceMotionUpdates(to:motionQueue) { [weak samples] data,error in samples?.update(data,error) }
    }
    let began = CACurrentMediaTime()
    // Reusing an old display sample must not keep a turn alive.
    var usedStamp = -Double.infinity
    motionLink = FrameLink(fps: 120) { [weak self] now in
      guard let self, let surface = self.surface, !self.inputPaused, self.settingsMenu == nil, self.gameMenu == nil else { return }
      if fake {
        // Simulator captures and tests: a steady sweep about level, through the sensor's path.
        let level = levelAngle(self.view.window?.windowScene?.interfaceOrientation ?? .landscapeRight) * .pi / 180
        let t = now - began, a = level + sin(t * 0.9) * 0.45, up = 0.55 + sin(t * 0.6) * 0.2
        surface.motion(CMAcceleration(x: cos(a) * 0.8, y: sin(a) * 0.8, z: -up))
      } else if let sample = self.motionSamples.latest.data, ProcessInfo.processInfo.systemUptime - sample.timestamp < 0.4 {
        guard sample.timestamp > usedStamp else { return }
        usedStamp = sample.timestamp
        (surface as? DrawnSurface)?.touchAt = sample.timestamp*1000
        surface.motion(sample.gravity)
        (surface as? DrawnSurface)?.touchAt = nil
      } else {
        (surface as? WheelView)?.loseMotion()
        (surface as? FlightView)?.loseMotion()
      }
    }
  }
  /// Once per launch, a quiet line on the controller's screen; the orange mark stays.
  private func remindCellular() {
    guard !cellularHinted, settingsMenu == nil, padScreen else { return }
    cellularHinted = true
    // After the "connected" message, not on top of it.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
      guard let self, settingsMenu == nil, gameMenu == nil else { return }
      lcd.say(tr("On mobile data · Wi-Fi is faster"), seconds: 3)
    }
  }
  /// A game that needs a newer Controller+: say which version and offer the App Store.
  private weak var updatePanel: SupportController?
  private func askToUpdate(_ f: [String: Any]) {
    // The link is never taken from the server (a hostile one could send anything): Update always
    // opens Controller+'s own update page. The game's name is shown as plain, short text.
    let minimum = (f["minimum"] as? String).flatMap { $0.range(of: #"^\d{1,4}\.\d{1,4}\.\d{1,4}$"#, options: .regularExpression) != nil ? $0 : nil } ?? "a newer version"
    guard updatePanel == nil else { return }  // one update prompt at a time
    var kept = String.UnicodeScalarView(), marks = 0
    for scalar in (f["game"] as? String ?? "This game").unicodeScalars {
      if scalar.properties.isWhitespace { kept.append(" "); marks = 0; continue }  // tabs, line breaks, separators
      switch scalar.properties.generalCategory {
      case .control, .format: continue
      case .nonspacingMark, .spacingMark, .enclosingMark:
        marks += 1
        if marks <= 2 { kept.append(scalar) }
      default:
        marks = 0
        kept.append(scalar)
      }
    }
    let game = String(String(kept).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40))
    Analytics.shared.track("update_prompt", ["minimum": minimum])
    let panel = SupportController(page:.details,report:problemReport())
    panel.noticeTitle = tr("Update Controller+")
    let request = minimum == "a newer version" ? "\(game) needs a newer Controller+ app." : "\(game) needs Controller+ \(minimum) or newer."
    // The game's name is the game's own: shown as sent, in a translated sentence.
    let shownGame = f["game"] is String ? game : tr("This game")
    let shownRequest = minimum == "a newer version" ? tr("{0} needs a newer Controller+ app.", shownGame) : tr("{0} needs Controller+ {1} or newer.", shownGame, minimum)
    panel.notice = ConnectionIssue(code:"V1",text:request+" This phone has \(AppVersion.current).",action:"Get the latest app, then join again.",
      shownText:shownRequest+" "+tr("This phone has {0}.", AppVersion.current),shownAction:tr("Get the latest app, then join again."),
      names:f["game"] is String ? [game] : [])
    panel.onReport = { [weak self] in self?.showReport() }
    panel.modalPresentationStyle = .fullScreen
    updatePanel = panel
    session.neutral(); surface?.reset(); pad.reset()
    // Replace an existing system prompt so a required update is never dropped.
    if let other = presentedViewController as? UIAlertController {
      other.dismiss(animated:false) { [weak self] in self?.present(panel,animated:true) }
    } else { (presentedViewController ?? self).present(panel,animated:true) }
  }
  private func frame(_ type: String, _ f: [String: Any]) {
    if type == "welcome" {
      stopPractice(returnHome: false)
      pad.linkStatus = session.linkStatus
      session.submitEntitlement(Purchases.shared.proof)
      reportMotionState()
      reportControlMode(force:true)
      showPlayer(nil, session.displayPlayerID.isEmpty ? tr("PLAYER") : Self.playerName(session.displayPlayerID))
      updateRemoteTitle()
      if bay.active { bay.connected(pad.player, isName: pad.playerIsName) }
      if currentKind == "entry" { showPad() }
      return
    }
    if type == "state" {
      latest = f["game"] as? [String: Any] ?? [:]
      gameSurface?.shared(latest, watching: watchesDrawing)
      if latestView["kind"] as? String == "keypad", let adapted = LegacyPrivateSurface.make(latestView,shared:latest,selectedDial:selectedDial) {
        _ = showGameSurface(["surface":adapted],freshPlayableView:false)
      }
      return
    }
    if type == "view", let v = f["view"] as? [String: Any] { render(v) }
    if type == "surface-patch", gameSurface?.patch(f["patch"]) == true { latestView["surface"] = gameSurface?.raw }
    if type == "update-required" { askToUpdate(f) }
    if type == "haptic" {
      let cue: [String:Any] = ["mode":"rumble","low":min(1,max(0,f["intensity"] as? Double ?? 0.5)),"high":0.0,"durationMs":120.0]
      warnForFeedback(feedbackPlayer.channels(for:cue)); feedbackPlayer.play(cue)
    }
    if type == "feedback" { warnForFeedback(feedbackPlayer.channels(for:f)); feedbackPlayer.play(f) }
    if type == "feedback-catalog" { feedbackPlayer.register(f["entries"]) }
  }
  func render(_ incoming: [String: Any], receipt: Bool = true) {
    stopPractice(returnHome: false)
    // The desktop app's own words (its deck, trackpad, keyboard and hints) in the phone's language.
    let desk = DesktopWords.localized(incoming), v = desk.view
    if receipt {
      viewRevision += 1
      pendingViewResult = nil
      receiptLink?.stop(); receiptLink = nil
    }
    var resultStatus = "shown"
    defer {
      if resultStatus == "unsupported" {
        session.neutral(); pad.reset(); surface?.reset(); session.showIssue(.make("V3"))
      } else if session.issue?.code == "V3" { session.showIssue(nil) }
      if receipt, let id = v["id"] as? String, (1...64).contains(id.utf16.count) {
        pendingViewResult = (id,resultStatus,viewRevision); scheduleViewResult()
      }
    }
    let supported = ["surface","gamepad","remote","waiting","choices","secret-role","drawing","keypad","desktop"]
    guard supported.contains(v["kind"] as? String ?? "waiting") else {
      if let legacy = v["legacy"] as? [String:Any], supported.contains(legacy["kind"] as? String ?? ""), legacy["kind"] as? String != "surface" {
        resultStatus = "fallback"; render(legacy,receipt:false)
      } else { resultStatus = "unsupported" }
      return
    }
    if session.issue?.code == "V3", v["kind"] as? String != "surface" || SurfaceModel.normalize(v["surface"]) != nil {
      session.showIssue(nil)
    }
    let surfaceID = (v["surface"] as? [String:Any])?["id"] as? String
    let game = (v["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      ?? (v["legacy"] as? [String:Any])?["title"] as? String
      ?? surfaceID?.split(separator:"/").first.map(String.init)
    if let game, game != feedbackGame { feedbackGame = game; warnedFeedback.removeAll() }
    defer {
      if resultStatus != "unsupported" { warnForFeedback(v["feedback"] as? [String] ?? []) }
    }
    if (latestView["kind"] as? String) != (v["kind"] as? String)
      || (latestView["phase"] as? String) != (v["phase"] as? String)
    {
      // A gas that stays ends with the round, or the next car drives off by itself.
      (surface as? WheelView)?.dropGas()
      session.neutral()
      pad.reset()
      // The throttle has no spring: its lever still stands where it was, so the game gets it again.
      resendThrottle()
    }
    let partsBefore = effectiveParts()
    latestView = v
    // A list the game closed goes first, so the rest of the view finds its controller; one it opened
    // comes last, over the controller that is there by then.
    if gameMenu != nil, wantedGameMenu == nil { refreshGameMenu() }
    if currentKind == "gamepad" {
      showPlayer(GamepadInstruments.playerLabel(in: v), session.displayPlayerID.isEmpty ? tr("CLASSIC") : Self.playerName(session.displayPlayerID))
      updateRemoteTitle()
    }
    defer { reportControlMode(); announceMode(v) }
    defer { refreshGameMenu() }
    pad.cockpit = Cockpit(v)
    pad.instruments = GamepadInstruments(v)
    // Like the label it belongs to the view: a phone that reconnects keeps it, leaving the game ends it.
    pad.playerColor = BodyGlow.player(v["playerColor"])
    let kind = v["kind"] as? String ?? "waiting"
    if gameModes.endsEarlierGame(v) { endGameMode() }
    let chosenMode = gameModes.mode(for:v,current:ControllerMode.saved)
    if chosenMode != ControllerMode.saved {
      session.neutral(); pad.reset(); surface?.reset()
      // The game's choice lasts for this game only: the player's own shape is never overwritten.
      ControllerMode.game = chosenMode == ControllerMode.own ? nil : chosenMode
      Analytics.shared.track("mode_change",["mode":chosenMode.rawValue,"source":"game"])
      if padScreen && settingsMenu == nil { showController(bay:bay.active ? bay.mode : nil) }
      refreshSettingsMenu()
      applyOrientation()
    }
    if kind != "gamepad" { pad.faceLabels = nil }
    if kind == "remote" {
      applyLabels()
      removeGameSurface()
      if !ControllerMode.ownChosen && ControllerMode.game == nil { ControllerMode.game = .remote }
      if settingsMenu != nil {
        currentKind = "gamepad"; pad.attract = false
        if bay.active { bay.hide() }
        refreshSettingsMenu()
        return
      }
      if ControllerMode.saved != .remote { showPad(); return }
      if currentKind != "gamepad" || surface?.mode != .remote { showPad() }
      (surface as? RemoteView)?.configure(view: v)
      remoteMotion.setHand((surface as? RemoteView)?.hand ?? RemoteSettings.hand)
      remoteMotion.setAutoCentre(latestView["kind"] as? String == "remote" && latestView["autoCentre"] as? Bool == true)
      return
    }
    if let adapted = LegacyPrivateSurface.make(v,shared:latest,selectedDial:selectedDial) {
      if !showGameSurface(["surface":adapted]) { resultStatus = "unsupported" }
      return
    }
    if kind == "desktop" {
      if !showGameSurface(["surface":LegacyDesktopSurface.make(v,typing:legacyDesktopTyping)]) { resultStatus = "unsupported" }
      return
    }
    if !ControllerMode.ownChosen, ControllerMode.game == nil,
      v["motion"] as? String == "remote",
      surface?.mode != .remote {
      ControllerMode.game = .remote
      if padScreen { showController(bay: bay.active ? bay.mode : nil) }
    }
    if kind == "surface" {
      if showGameSurface(v) { return }
      // Unknown versions retain the last usable view, or use a supplied legacy view.
      if let legacy = v["legacy"] as? [String: Any], supported.contains(legacy["kind"] as? String ?? ""), legacy["kind"] as? String != "surface" {
        resultStatus = "fallback"; render(legacy,receipt:false)
      } else { resultStatus = "unsupported" }
      return
    }
    removeGameSurface()
    if kind == "gamepad" {
      let wasComplete = pad.completeControls
      gameWantsComplete = v["completeControls"] as? Bool ?? false
      applyPadStyle()
      applyLabels()
      // The part rows say what the pad shows now.
      if wasComplete != pad.completeControls || partsBefore != effectiveParts() { refreshSettingsMenu(); session.settings.changed() }
      let newPad = currentKind != kind
      if newPad || (surface?.mode ?? .gamepad) != ControllerMode.saved {
        if settingsMenu == nil { showPad() }
        else {
          currentKind = "gamepad"; pad.attract = false
          if bay.active { bay.hide() }
          refreshSettingsMenu()
        }
      }
      // Readouts resend the whole view up to 20 times a second: set the hint only when it changes
      // (or the gamepad is new), so local messages on the LCD are not overwritten.
      let hint = v["hint"] as? String ?? tr("READY")
      if newPad || hint != lastViewHint { pad.hintFromGame = v["hint"] is String && !desk.ownHint; pad.hint = hint; lastViewHint = hint }
      return
    }
    if kind == "waiting" {
      currentKind = kind
      pad.attract = true
      showController(bay: .waiting(v["title"] as? String ?? tr("Your game"), isName: v["title"] is String))
      if let text = v["text"] as? String, !text.isEmpty { bay.say(text, seconds: 4, fromGame: true) }
    }
  }
  private func announceMode(_ v: [String:Any]) {
    let kind = v["kind"] as? String ?? ""
    guard kind != "waiting" else { return }
    let id = (v["surface"] as? [String:Any])?["id"] as? String ?? ""
    let label: String
    // The game's own name for its mode or screen is the game's words: English capitals, as its
    // LCD lines are (a Turkish phone shows MINI GOLF, never MİNİ GOLF), as on Android. A key
    // profile's name is a name from elsewhere: capitals by the name rule. The app's words take
    // its language's.
    var name: String?, fromGame = false
    if id == "desktop/trackpad" { label = tr("Trackpad") }
    else if id == "desktop/keyboard" { label = tr("Keyboard") }
    else if id.hasPrefix("deck/") { label = tr("Button deck") }
    else if ["gamepad","remote"].contains(kind) {
      let profile = v["profileName"] as? String ?? ((v["captions"] as? [String:Any]) != nil ? (v["hint"] as? String).flatMap { $0.hasSuffix(" preset active.") ? String($0.dropLast(15)) : nil } : nil)
      if let mode = v["modeName"] as? String { label = mode; fromGame = true }
      else { name = profile; label = profile.map { tr("Keys and mouse · {0}", $0) } ?? (ControllerMode.saved == .gamepad ? tr("Game controller") : tr(ControllerMode.saved.title)) }
    } else if let title = v["title"] as? String ?? id.split(separator:"/").first.map(String.init) {
      label = title; fromGame = true
    } else { label = tr("Game screen") }
    guard !label.isEmpty, label != announcedMode else { return }
    announcedMode = label
    // A screen with words on its glass says itself what it is: a notice on top would hide them.
    if kind == "surface", gameSurface?.hasWords == true { UIAccessibility.post(notification:.announcement,argument:label); return }
    showNotice(label,seconds:2.6,identifier:"controller-mode",names:name.map { [$0] } ?? [],fromGame:fromGame)
  }
  private static let lookRows = [
    ("look-body","Body","The shell's colour and material. Choose Own colour to use a swatch. Mixing parts needs Pro."),
    ("look-buttons","Buttons","The four face colours, D-pad and sticks. Choose Own colours to set each face colour. Mixing parts needs Pro."),
    ("look-screen","Screen","The LCD's glass and ink. The screen keeps its own bezel. Mixing parts needs Pro."),
    ("look-effect","Effect","Light and motion on the body, under the controls. None removes the effect. Mixing parts needs Pro.")]

  /// `quiet`: a step of a colour bar, reported once when its page closes (showSlotColour).
  func chooseLook(_ next: ControllerLook, proAvailable: Bool? = nil, quiet: Bool = false) {
    guard next.valid else { return }
    lookPreviewTimer?.invalidate();lookPreviewTimer=nil
    let locked=next.needsPro && !(proAvailable ?? Purchases.shared.available)
    // Chosen in the phone's menu, a locked look is held until the menu closes; a computer's
    // choice (or one made with no menu open) is the four-second preview.
    let held=locked && settingsMenu != nil && !applyingComputerSettings
    // Any new choice replaces a held look; one from outside the menu also ends an open decision.
    menuCandidate=held ? next : nil
    if !held { mixDecision=nil }
    previewingLook=locked;pad.look=next;gameSurface?.theme=pad.theme
    if held {
      proSource=nil
      if !quiet { Analytics.shared.track("look_mix_preview",next.fields) }
    } else if locked {
      proSource = next.finish == "mix" ? "mix" : nil
      if !quiet { Analytics.shared.track("look_mix_preview",next.fields) }
      lookPreviewTimer=Timer(timeInterval:4,repeats:false) { [weak self] _ in
        MainActor.assumeIsolated { self?.finishLookPreview() }
      }
      if let lookPreviewTimer {RunLoop.main.add(lookPreviewTimer,forMode:.common)}
    } else {
      lookStore.commit(next);proSource=nil
      if !quiet { Analytics.shared.track("look_mix_set",next.fields) }
    }
    refreshSettingsMenu();lcd.setNeedsDisplay();view.setNeedsLayout();session.settings.changed()
  }
  /// The player leaves the menu (Back, Close, MENU or the options key) with a held Pro look:
  /// the Get Pro page opens once for it. Every other way out goes through closeSettings, which
  /// puts the kept look back without a page.
  func playerClosesMenu() {
    guard settingsMenu != nil else { return }
    guard let candidate=menuCandidate, !Purchases.shared.available, !proPageOpen else { return closeSettings() }
    menuCandidate=nil;mixDecision=candidate;mixDecisionID+=1
    closeSettings()
    show(look:candidate)
    proSource="mix";showPro()
  }
  /// Pro arrived (a purchase, a restore or an approval): a held or offered look is kept, once.
  func proArrived(proAvailable: Bool? = nil) {
    guard proAvailable ?? Purchases.shared.available, let look=mixDecision ?? menuCandidate else { return }
    mixDecision=nil;menuCandidate=nil
    previewingLook=false;lookPreviewTimer?.invalidate();lookPreviewTimer=nil
    pad.look=look;gameSurface?.theme=pad.theme;lookStore.commit(look)
    Analytics.shared.track("look_mix_set",look.fields)
    refreshSettingsMenu();lcd.setNeedsDisplay();view.setNeedsLayout();session.settings.changed()
  }
  /// The Get Pro page that was deciding a look closed. Without Pro the last kept look comes back;
  /// a close that belongs to an older decision, or comes twice, changes nothing.
  func resolveMixDecision(_ id: Int, proAvailable: Bool? = nil) {
    guard id == mixDecisionID, mixDecision != nil else { return }
    if proAvailable ?? Purchases.shared.available { return proArrived(proAvailable:true) }
    mixDecision=nil;previewingLook=false
    show(look:keptLook)
    // The finish list was built with the held Mix in it: list the kept finishes again.
    if settingsMenu?.onHighlight != nil { showFinishes() } else { refreshSettingsMenu() }
    lcd.setNeedsDisplay();session.settings.changed()
  }
  private var proPageOpen: Bool { view.subviews.contains { $0 is ProView } }
  func finishLookPreview() {
    guard previewingLook, menuCandidate == nil, mixDecision == nil else{return}
    let mixed=pad.look.finish == "mix", name=pad.theme.name
    previewingLook=false;lookPreviewTimer?.invalidate();lookPreviewTimer=nil
    pad.look=keptLook
    gameSurface?.theme=pad.theme;refreshSettingsMenu()
    lcd.say(tr("{0} is part of Pro.", mixed ? tr("Mix and match") : name)+"\n"+tr("MENU → GET PRO"),seconds:4)
    session.settings.changed();view.setNeedsLayout()
  }
  private func returnToLookRow(_ title:String) {
    let menu = makeMenu()
    menu.cursor=menu.rows.firstIndex { $0.title==title } ?? 0;openMenu(menu)
  }
  private func showOwnColours(_ id:String) {
    if id == "look-body" {
      func current()->Int {ControllerLook.swatches.firstIndex { $0[0]==self.pad.look.body } ?? -1}
      var row=LCDMenu.Row(title:"Colour",value:{let at=current();return at<0 ? tr("Choose") : tr(ControllerLook.swatches[at][1])},help:"Left and right choose a body colour. Keeping a mix needs Pro.") { [weak self] delta in
        guard let self else{return};let at=(current()+(delta<0 ? -1 : 1)+16)%16
        var next=pad.look;next.body=ControllerLook.swatches[at][0];chooseLook(next)
      }
      row.swatches={ControllerLook.swatches.map { .hex($0[0]) }};row.selectedSwatch=current
      openMenu(LCDMenu(title:"Own colour",rows:[row],footer:"< > colour · B back") { [weak self] in self?.returnToLookRow("Body") })
    } else {
      let initial=pad.look.theme.buttons.map(\.lookHex)
      let positions=["Top","Right","Bottom","Left"]
      let rows=positions.enumerated().map { index,title in
        func current()->String { let colours=self.pad.look.buttons.split(separator:",").map(String.init);return colours.count==4 ? colours[index] : initial[index] }
        var row=LCDMenu.Row(title:title,value:{ ControllerLook.swatches.first { $0[0]==current() }.map { tr($0[1]) } ?? tr("Own colour") },help:"Left and right choose a colour for the \(title.lowercased()) face button.") { [weak self] delta in
          guard let self else{return};var colours=pad.look.buttons.split(separator:",").map(String.init)
          if colours.count != 4 {colours=initial}
          let at=ControllerLook.swatches.firstIndex { $0[0]==colours[index] } ?? 0
          colours[index]=ControllerLook.swatches[(at+(delta<0 ? -1 : 1)+16)%16][0]
          var next=pad.look;next.buttons=colours.joined(separator:",");chooseLook(next)
        }
        row.helpLabel=[tr("Left and right choose a colour for the top face button."),tr("Left and right choose a colour for the right face button."),
          tr("Left and right choose a colour for the bottom face button."),tr("Left and right choose a colour for the left face button.")][index]
        row.swatches={ControllerLook.swatches.map { .hex($0[0]) }};row.selectedSwatch={ControllerLook.swatches.firstIndex{$0[0]==current()} ?? -1};return row
      }
      openMenu(LCDMenu(title:"Own colours",rows:rows,footer:"< > colour · B back") { [weak self] in self?.returnToLookRow("Buttons") })
    }
  }
  // MARK: The look's own colours (LookColour)
  // COLOURS lists the four slots with a swatch each; a slot's page has three bars and Reset. B
  // steps out one page at a time, and the controller around the glass is the preview.
  private static let slotNames = ["body":"Body","buttons":"Buttons","dpad":"D-pad","accent":"Accent"]
  private static let slotHelp = ["body":"The controller's body and its pattern.","buttons":"The four round buttons.","dpad":"The D-pad and the sticks.","accent":"The + in the logo and the effect's light."]
  /// The look as designed: what each slot starts from and goes back to.
  private var designedTheme: PadTheme { var look=pad.look;look.colours="";return look.theme }
  private func slotNow(_ slot:String)->String { LookColour.parse(pad.look.colours)[slot] ?? designedTheme.slotColour(slot) }
  /// A colour equal to the slot's own is not kept: Reset and "back to where it was" are the same.
  private func setSlot(_ slot:String,_ colour:String?,quiet:Bool=false) {
    var colours=LookColour.parse(pad.look.colours)
    colours[slot]=colour.flatMap { $0 == designedTheme.slotColour(slot) ? nil : $0 }
    var next=pad.look;next.colours=LookColour.format(colours)
    chooseLook(next,proAvailable:Purchases.shared.available,quiet:quiet)
  }
  private func showColourPage(at slot:String?=nil) {
    let rows=LookColour.slots.map { slot -> LCDMenu.Row in
      var row=LCDMenu.Row(title:Self.slotNames[slot]!,value:{ [weak self] in LookColour.parse(self?.pad.look.colours ?? "")[slot] == nil ? "" : tr("Own colour") },
        help:Self.slotHelp[slot],adjustable:false) { [weak self] _ in self?.showSlotColour(slot) }
      row.swatch={ [weak self] in .hex(self?.slotNow(slot) ?? "#000000") }
      return row
    }
    let menu=LCDMenu(title:"Colours",rows:rows,footer:"A choose · B back") { [weak self] in self?.returnToLookRow("Colours") }
    menu.cursor=slot.flatMap { LookColour.slots.firstIndex(of:$0) } ?? 0
    openMenu(menu)
  }
  private func showSlotColour(_ slot:String) {
    var hsl=LookColour.hsl(slotNow(slot))
    let start=pad.look.colours
    func bar(_ bar:LookColour.Bar,_ title:String,_ help:String)->LCDMenu.Row {
      var row=LCDMenu.Row(title:title,value:{ bar == .hue ? "\(hsl[0])°" : "\(hsl[bar == .strength ? 1 : 2])%" },help:help,adjustable:true) { [weak self] delta in
        guard let self else{return}
        hsl=LookColour.stepBar(bar,hsl,delta)
        setSlot(slot,hsl == LookColour.hsl(designedTheme.slotColour(slot)) ? nil : LookColour.hexOfHsl(hsl[0],hsl[1],hsl[2]),quiet:true)
      }
      row.bar={ (LookColour.barStops(bar,hsl).map { UIColor.hex($0) },LookColour.barAt(bar,hsl)) }
      row.repeats=true
      return row
    }
    let reset=LCDMenu.Row(title:"Reset",help:"Go back to the original colour.",adjustable:false) { [weak self] _ in
      guard let self else{return}
      setSlot(slot,nil,quiet:true);hsl=LookColour.hsl(slotNow(slot))
    }
    let rows=[bar(.hue,"Colour","Left and right change the colour."),bar(.strength,"Strength","From grey to the full colour."),bar(.light,"Brightness","From dark to light."),reset]
    openMenu(LCDMenu(title:Self.slotNames[slot]!,rows:rows,footer:"< > change · B back") { [weak self] in
      guard let self else{return}
      // The page's changes were quiet: the look is reported once, as it is now.
      if pad.look.colours != start { Analytics.shared.track(pad.look.needsPro && !Purchases.shared.available ? "look_mix_preview" : "look_mix_set",pad.look.fields) }
      showColourPage(at:slot)
    })
  }
  private func saveCurrentLook() {
    let look=pad.look
    if lookStore.saved.count==6 {
      let rows=lookStore.saved.map { slot in
        var row=LCDMenu.Row(title:slot.name,help:"Replace this saved look. The other five stay saved.",adjustable:false) { [weak self] _ in self?.nameLook(look,replacing:slot.id) }
        row.label=slot.name;return row
      }
      openMenu(LCDMenu(title:"Replace a look",rows:rows,footer:"A choose · B cancel") { [weak self] in self?.returnToLookRow("Save this look") })
    } else {nameLook(look)}
  }
  private func nameLook(_ look:ControllerLook,replacing:String?=nil) {
    guard presentedViewController==nil else{return}
    let panel=JoinNameController();panel.namingLook=true;panel.renaming=true
    panel.initialName=replacing.flatMap { id in lookStore.saved.first { $0.id==id }?.name } ?? tr("My look")
    panel.onFinish={ [weak self,weak panel] name in
      guard let self else{return}
      if let name,lookStore.save(look,name:name,replacing:replacing) { Analytics.shared.track("look_saved",look.fields) }
      panel?.dismiss(animated:true) { self.returnToLookRow("Save this look");self.session.settings.changed() }
    }
    present(panel,animated:true)
  }

  func applySavedSkin(using purchases: Purchases) {
    defer { gameSurface?.theme = pad.theme }
    pad.animation = UserDefaults.standard.object(forKey: "controller-effects") as? Bool ?? true
    let launch = ProcessInfo.processInfo.arguments
    if purchases.available {
      pad.pixelFX = PixelFX(rawValue: UserDefaults.standard.string(forKey: "controller-pixel-fx") ?? "") ?? .off
    } else if !previewPixels { pad.pixelFX = .off }
    if let at = launch.firstIndex(of: "--pixel"), launch.count > at + 1 { pad.pixelFX = PixelFX(rawValue: launch[at + 1]) ?? .off }
    #if DEBUG
    // Captures of Button sparks: keep pressing keys so a screenshot catches the bits in the air.
    if launch.contains("--press-demo") {
      var n = 0
      Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
        Task { @MainActor in
          guard let self else { return }
          let keys = [0, 1, 2, 3, 12, 15, 13, 14]
          self.pad.showReleased(keys)
          self.pad.showPressed([keys[n % keys.count]])
          n += 1
        }
      }
    }
    #endif
    if let at = launch.firstIndex(of: "--skin"), launch.count > at + 1 { pad.skinName = PadTheme.named(launch[at + 1]).id; return }
    if !previewingLook {
      pad.look = savedLook(allowed: purchases.available || purchases.checkingSavedLook)
    }
    // The finish list keeps showing its highlighted finish (Pro bought from its own Pro page).
    if let menu = settingsMenu { menu.onHighlight?(menu.cursor) }
  }
  /// The look this phone keeps: the saved one, or Classic while a saved Pro look has no Pro.
  private var keptLook: ControllerLook { savedLook(allowed: Purchases.shared.available) }
  private func savedLook(allowed: Bool) -> ControllerLook {
    let saved = lookStore.committed
    return saved.needsPro && !allowed ? .matched("classic") : saved
  }
  /// Paints a look on the controller without saving it.
  private func show(look: ControllerLook) {
    guard pad.look != look else { return }
    pad.look = look
    gameSurface?.theme = pad.theme
    view.setNeedsLayout()
  }
  private func applyLabels() {
    let preference = UserDefaults.standard.string(forKey: "controller-labels") ?? "auto"
    // Letters the computer or game sets (a computer that swaps A and B) say what each button now
    // sends, so they win over the player's own lettering. With shapes shown they are drawn as
    // the shapes of those buttons.
    pad.faceLabels = latestView["kind"] as? String == "gamepad" ? FaceLabels.of(latestView["faceLabels"]) : nil
    // The player's choice, or for Follow the game what the view suggests: "standard", "classic"
    // or "playstation" (a computer whose games see a PlayStation controller).
    let before = pad.labelSet
    pad.labelSet = FaceLabelSet.active(preference: preference, suggested: latestView["labels"])
    // A motion notice on screen names the Remote's keys: keep it true to what they now show.
    if before != pad.labelSet, let code = session.issue?.code, code.hasPrefix("M") { session.showIssue(.make(code, keys: remoteKeyNames)) }
  }
  /// What the Remote's two keys are called in hints and help: A and B, or Cross and Circle.
  private var remoteKeyNames: (a: String, b: String) {
    let keys = FaceLabels.menuKeys(pad.labelSet)
    return (keys.confirm, keys.cancel)
  }
  private func showLanguage() {
    guard presentedViewController == nil, !proPageOpen else { return }
    let picker = LanguagePicker(style: .insetGrouped)
    picker.changed = { [weak self] in
      guard let self else { return }
      gameSurface?.playerLanguage = SurfaceKeyboard.shared.preferredLayout(L10n.keyboardLanguages)
      pad.refreshLayout()
      if let menu = settingsMenu {
        let here = menu.title == menuTitle && menu.rows.indices.contains(menu.cursor) ? menu.rows[menu.cursor].title : "Language"
        let fresh = makeMenu()
        fresh.cursor = fresh.rows.firstIndex { $0.title == here } ?? 0
        openMenu(fresh)
      }
      lcd.setNeedsDisplay()
      view.setNeedsLayout()
    }
    let navigation = UINavigationController(rootViewController: picker)
    navigation.modalPresentationStyle = .formSheet
    present(navigation, animated: true)
  }

  /// The menu on the controller's LCD, opened with the MENU key.
  /// The open list of the menu, nil on its first page.
  private var menuGroup: String?
  private func options() {
    guard !proPageOpen else { return }
    if settingsMenu != nil { return playerClosesMenu() }
    guard padScreen else { return legacyOptions() }
    menuGroup = nil
    let menu = makeMenu()
    // Before a game the cursor starts on Scan QR code, the top row. In a game or practice it starts
    // on Shape, never on End practice or Disconnect: pressing A out of habit must not end anything.
    menu.cursor = joining ? 0 : menu.rows.firstIndex { $0.title == "Shape" } ?? 0
    openMenu(menu)
  }
  /// The computer's or game's own name this phone is connected to, if it has one.
  private var connectedOwnName: String? {
    if let id = session.computerID, let c = ComputerStore.all().first(where: { $0.id == id }) { return c.name }
    return (latestView["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
  }
  /// What this phone is connected to, for the Disconnect row.
  private var connectedName: String { connectedOwnName ?? "Game" }
  /// The same name on the glass: a computer's or game's own name, else "Game" in the app's language.
  private var shownConnectedName: String { connectedOwnName ?? tr("Game") }
  /// The LCD and remote reports are made from these same choices and setters.
  func controllerSettings(proAvailable: Bool? = nil) -> [ControllerSetting] {
    let pro = { proAvailable ?? Purchases.shared.available }
    let onOff = [["on", "On"], ["off", "Off"]]
    func choice(_ id: String, _ title: String, _ help: String, _ options: [[String]],
      read: @escaping () -> String, write: @escaping (String) -> Void) -> ControllerSetting {
      ControllerSetting(id: id, title: title, help: help, options: options, read: read, write: { [weak self] value in
        write(value)
        self?.controllerSettingChanged(id)
      })
    }
    var rows = [choice("mode", "Shape", "Gamepad, wheel, flight stick or one-handed motion Remote.",
      ControllerMode.allCases.map { [$0.rawValue, $0.title] }, read: { ControllerMode.saved.rawValue },
      write: { ControllerMode.saved = ControllerMode(rawValue: $0)! })]
    if ControllerMode.saved == .gamepad {
      var layout = choice("layout", "Layout", "Follow the game uses its layout. Choose Two sticks, D-pad, One stick or Two buttons to arrange the controls yourself.",
        PadStyle.choices.map { [$0.rawValue, $0.title] }, read: { PadStyle.saved.rawValue },
        write: { PadStyle.saved = PadStyle(rawValue: $0)! })
      // "Your own" stays on this phone: a computer is told the nearest built-in layout, and one
      // that knows parts reads the three part rows after it.
      layout.reportedValue = { [weak self] in PadStyle.saved == .parts ? self?.effectiveParts().nearestLayout ?? "auto" : PadStyle.saved.rawValue }
      layout.display = { tr(PadStyle.saved.title) }
      rows.append(layout)
      let parts = PartsChoice.partIDs.map { [$0, PartsChoice.partNames[$0]!] }
      for (id, title, side) in [("part-left", "Left side", "left"), ("part-right", "Right side", "right")] {
        var row = choice(id, title, PartsChoice.help[id]!, parts, read: { [weak self] in self?.effectiveParts().part(side) ?? "none" },
          write: { [weak self] in self?.chooseParts(side, $0) })
        row.display = { [weak self] in PartsChoice.partShort[self?.effectiveParts().part(side) ?? ""].map(tr) ?? "" }
        rows.append(row)
      }
      var shoulders = choice("part-shoulders", "Shoulders", PartsChoice.help["part-shoulders"]!, PartsChoice.shoulderIDs.map { [$0, PartsChoice.shoulderNames[$0]!] },
        read: { [weak self] in self?.effectiveParts().shoulders ?? "lr" }, write: { [weak self] in self?.chooseParts("shoulders", $0) })
      shoulders.display = { [weak self] in PartsChoice.shoulderShort[self?.effectiveParts().shoulders ?? ""].map(tr) ?? "" }
      rows.append(shoulders)
      if effectiveParts().shoulders == "lr-triggers" {
        rows.append(choice("triggers", "Trigger position", "Put L2 and R2 beside the screen or above the shoulders, or hide them.",
          PadLayout.Triggers.allCases.map { [$0.rawValue, $0.title] }, read: { PadLayout.Triggers.saved.rawValue },
          write: { PadLayout.Triggers.saved = PadLayout.Triggers(rawValue: $0)! }))
      }
    }
    var finish = choice("finish", "Finish", "Choose a whole finish, or choose each part below. Your saved looks come first.",
      lookStore.saved.map { [$0.id,$0.name] } + PadTheme.all.map { [$0.id,$0.name] } + [["mix","Mix"]],
      read: { [weak self] in self?.pad.look.finish ?? "classic" }, write: { [weak self] next in
        guard let self, next != "mix", let candidate = pad.look.applying(["finish":next],saved:lookStore.saved) else { return }
        chooseLook(candidate,proAvailable:pro())
      })
    finish.namedOptions = true
    finish.permitted = { id in id == "mix" || id.hasPrefix("saved-") || !PadTheme.named(id).pro || pro() }
    finish.display = { [weak self] in guard let self else { return "Classic" }; return (pad.look.finish == "mix" ? tr("Mix") : pad.theme.name) + (previewingLook ? " *" : "") }
    finish.reportedValue = { [weak self] in
      guard let self else{return "classic"}
      if pad.look.finish=="mix" || !pad.look.needsPro || pro() {return pad.look.finish}
      return ControllerLook.free.contains(lookStore.committed.finish) ? lookStore.committed.finish : "classic"
    }
    finish.looks = { [weak self] in self?.lookStore.saved.map(\.metadata) ?? [] }
    rows.append(finish)
    for (id,title,help) in Self.lookRows {
      var opts=pad.look.options(id)
      if id == "look-body" || id == "look-buttons" { opts.append(["own",id == "look-body" ? "Own colour…" : "Own colours…"]) }
      var row=choice(id,title,help,opts,read:{ [weak self] in self?.pad.look[id] ?? "" },write:{ [weak self] value in
        guard let self else{return}
        if value == "own" { showOwnColours(id); return }
        guard ControllerLook.valid(id,value) else{return}
        var next=pad.look;next[id]=value;chooseLook(next,proAvailable:pro())
      })
      row.custom = id == "look-body" ? "color" : id == "look-buttons" ? "colors4" : nil
      row.display = { [weak self] in guard let self else{return ""};return pad.look.shownOption(id) }
      rows.append(row)
    }
    // Your own colour for each part, and the surface (LookColour). On the wire "designed" is the
    // look's own colours; on the glass the row opens the COLOURS page (menuRow).
    var colours=choice("look-colours","Colours","Change the colour of the body, buttons, D-pad or accent. Your own colours need Pro.",
      [[LookColour.designed,"As designed"]]+(pad.look.colours.isEmpty ? [] : [[pad.look.colours,"Your own colours"]]),
      read:{ [weak self] in self?.pad.look.coloursValue ?? LookColour.designed },write:{ [weak self] value in
        guard let self else{return}
        var next=pad.look;next.colours=value == LookColour.designed ? "" : value
        guard next.valid else{return};chooseLook(next,proAvailable:pro())
      })
    colours.custom="slots"
    colours.display={ [weak self] in tr(self?.pad.look.colours.isEmpty != false ? "As designed" : "Your own colours") }
    rows.append(colours)
    var surface=choice("look-surface","Surface","Glossy shines and catches the light as you tilt. Matte is soft, with a fine grain. Matte needs Pro.",
      [["glossy","Glossy"],["matte","Matte"]],read:{ [weak self] in self?.pad.look.surface ?? "glossy" },write:{ [weak self] value in
        guard let self, LookColour.surfaces.contains(value) else{return}
        var next=pad.look;next.surface=value;chooseLook(next,proAvailable:pro())
      })
    surface.permitted={ $0 == "glossy" || pro() }
    rows.append(surface)
    rows.append(choice("look-surprise","Surprise me","Try a random body, buttons, screen and effect. Keeping a mix needs Pro.",[["random","Surprise me"]],read:{"random"},write:{ [weak self] _ in
      guard let self else { return }
      Analytics.shared.track("look_surprise");chooseLook(.surprise(surface:pad.look.surface),proAvailable:pro())
    }))
    rows.append(choice("look-save","Save this look","Name this look and keep it on this phone. You can save up to six.",[["save","Save this look"]],read:{"save"},write:{ [weak self] _ in self?.saveCurrentLook() }))
    var effects = choice("effects", "Effects", "Moving light on the controller body. Needs Pro on this phone.", onOff,
      read: { [weak self] in self?.pad.animation == true ? "on" : "off" },
      write: { [weak self] in self?.pad.animation = $0 == "on"; UserDefaults.standard.set($0 == "on", forKey: "controller-effects") })
    effects.tone = .pro
    rows.append(effects)
    var pixels = choice("pixel-fx", "Button sparks", "Presses scatter pixels, stars, hearts or coins over the body. Needs Pro on this phone.",
      PixelFX.allCases.map { [$0.rawValue, $0.title] }, read: { [weak self] in self?.pad.pixelFX.rawValue ?? "off" },
      write: { [weak self] next in
        guard let self else { return }
        pad.pixelFX = PixelFX(rawValue: next) ?? .off
        if next != "off" && !pro() { previewPixels = true } else { UserDefaults.standard.set(next, forKey: "controller-pixel-fx") }
      })
    pixels.tone = .pro
    pixels.permitted = { $0 == "off" || pro() }
    pixels.display = { [weak self] in
      let fx = self?.pad.pixelFX ?? .off
      return tr(fx.title) + (fx != .off && !pro() ? " *" : "")
    }
    rows.append(pixels)
    // Sound packs: Click and Retro are free; the others are Pro and can be tried here.
    var sound = choice("button-sound", "Button sound", "A sound on every press. Silent mode mutes it. Extra sound packs need Pro on this phone.",
      PressFeedback.Sound.allCases.map { [$0.rawValue, $0.title] }, read: { [weak self] in (self?.previewSound ?? PressFeedback.effectiveSound(pro: pro())).rawValue },
      write: { [weak self] next in
        guard let self, let pack = PressFeedback.Sound(rawValue: next) else { return }
        if pack.pro && !pro() {
          previewSound = pack
          KeySounds.shared.play(.button, preview: pack)
        } else {
          previewSound = nil
          PressFeedback.sound = pack
          KeySounds.shared.play(.button)
        }
      })
    sound.permitted = { !(PressFeedback.Sound(rawValue: $0)?.pro ?? false) || pro() }
    sound.display = { [weak self] in
      let pack = self?.previewSound ?? PressFeedback.effectiveSound(pro: pro())
      return tr(pack.title) + (pack.pro && !pro() ? " *" : "")
    }
    rows.append(sound)
    rows.append(choice("button-haptics", "Button vibration", "A short vibration each time you press a button.",
      PressFeedback.hapticNames.enumerated().map { [String($0.offset), $0.element] }, read: { String(PressFeedback.haptics) },
      write: { PressFeedback.haptics = Int($0)!; Haptics.shared.play(.button) }))
    rows.append(choice("game-rumble", "Game rumble", "Vibration the game sends: a crash, a hit, an alert.", onOff,
      read: { [weak self] in self?.feedbackPlayer.vibration == true ? "on" : "off" },
      write: { [weak self] in self?.feedbackPlayer.vibration = $0 == "on" }))
    rows.append(choice("game-sounds", "Game sounds", "Sounds the game plays on your phone.", onOff,
      read: { [weak self] in self?.feedbackPlayer.sound == true ? "on" : "off" },
      write: { [weak self] in self?.feedbackPlayer.sound = $0 == "on" }))
    // The Shapes option is also how this phone tells a computer that it can draw them.
    rows.append(choice("labels", "Button letters", "Xbox puts A at the bottom, Nintendo puts B there, PlayStation shows shapes. Only the print changes.",
      FaceLabelChoice.options,
      read: { UserDefaults.standard.string(forKey: "controller-labels") ?? "auto" },
      write: { UserDefaults.standard.set($0, forKey: "controller-labels") }))
    let smoothing = choice("smoothing", "Smoothing", "Steadies small hand shakes. More is calmer but a little slower.",
      MotionSettings.smoothingNames.enumerated().map { [String($0.offset), $0.element] }, read: { String(MotionSettings.smoothing) },
      write: { MotionSettings.smoothing = Int($0)! })
    switch ControllerMode.saved {
    case .wheel:
      rows.append(choice("steering", "Steering", "Steer by tilting the phone, or by dragging the rim.", [["tilt", "Tilt"], ["drag", "Drag"]],
        read: { MotionSettings.tiltSteering ? "tilt" : "drag" }, write: { MotionSettings.tiltSteering = $0 == "tilt" }))
      rows.append(choice("gas", "Gas pedal", "Stays: it holds where you leave it, so your right thumb is free. Returns: it goes back to zero when you let go, and the buttons move to your left thumb.",
        [["stays", "Stays"], ["springs", "Returns"]], read: { MotionSettings.gasStays ? "stays" : "springs" }, write: { [weak self] in
          MotionSettings.gasStays = $0 == "stays"
          (self?.surface as? WheelView)?.refreshGeometry()
        }))
      rows.append(choice("wheel-turn", "Wheel turn", "How far you turn the phone for full lock.",
        [60, 90, 135, 180].map { [String($0), "\($0)\u{b0}"] }, read: { String(Int(MotionSettings.wheelRange)) },
        write: { MotionSettings.wheelRange = Double($0)! }))
      rows.append(smoothing)
      rows.append(choice("dead-zone", "Dead zone", "Ignores tiny turns near straight ahead.",
        [["0", "Off"]] + [2, 5, 8].map { ["0.0\($0)", L10n.percent($0)] },
        read: { MotionSettings.deadzone == 0 ? "0" : String(MotionSettings.deadzone) }, write: { MotionSettings.deadzone = Double($0)! }))
    case .flight:
      rows.append(choice("flying", "Flying", "Fly by tilting the phone, or by dragging the instrument.", [["tilt", "Tilt"], ["drag", "Drag"]],
        read: { MotionSettings.tiltFlight ? "tilt" : "drag" }, write: { MotionSettings.tiltFlight = $0 == "tilt" }))
      rows.append(choice("pitch", "Pitch", "Inverted swaps climbing and diving.", [["normal", "Normal"], ["inverted", "Inverted"]],
        read: { MotionSettings.invertPitch ? "inverted" : "normal" }, write: { MotionSettings.invertPitch = $0 == "inverted" }))
      rows.append(choice("sensitivity", "Sensitivity", "How far you tilt for a full turn.", [["60", "Low"], ["40", "Normal"], ["25", "High"]],
        read: { String(Int(MotionSettings.flightRange)) }, write: { MotionSettings.flightRange = Double($0)! }))
      rows.append(smoothing)
      rows.append(choice("flight-trigger", tr("Throttle") + " R2", "R2", onOff,
        read: { MotionSettings.triggerThrottle ? "on" : "off" }, write: { MotionSettings.triggerThrottle = $0 == "on" }))
    case .remote:
      rows.append(choice("remote-motion", "Motion", "Turn motion on or off. MOTION on the controller also retries stopped readings. Drag on the glass to aim.",
        onOff, read: { RemoteSettings.motionEnabled ? "on" : "off" }, write: { RemoteSettings.motionEnabled = $0 == "on" }))
      rows.append(choice("hand", "Hand", "Choose the hand that holds the phone. Mirrors the thumb controls.",
        [["right", "Right hand"], ["left", "Left hand"]], read: { [weak self] in RemoteSettings.hasHand ? RemoteSettings.hand : self?.latestView["hand"] as? String ?? "right" }, write: { RemoteSettings.hand = $0 }))
      let keys = remoteKeyNames
      let shownKeys = (a: FaceShape.shownName(keys.a), b: FaceShape.shownName(keys.b))
      var buttons = choice("buttons", "Remote buttons", "One large \(keys.a) button, or \(keys.a) and \(keys.b) beside your thumb.",
        [["one", "One"], ["two", "Two"]], read: { [weak self] in (RemoteSettings.hasButtons ? RemoteSettings.buttons : (self?.latestView["buttons"] as? [Any])?.count ?? 2) == 1 ? "one" : "two" }, write: { RemoteSettings.buttons = $0 == "one" ? 1 : 2 })
      buttons.shownHelp = tr("One large {0} button, or {0} and {1} beside your thumb.", shownKeys.a, shownKeys.b)
      rows.append(buttons)
      var stick = choice("stick", "Remote stick", "Add a thumbstick beside \(keys.a) and \(keys.b).",
        onOff, read: { [weak self] in (RemoteSettings.hasStick ? RemoteSettings.stick : self?.latestView["stick"] as? Bool ?? false) ? "on" : "off" }, write: { RemoteSettings.stick = $0 == "on" })
      stick.shownHelp = tr("Add a thumbstick beside {0} and {1}.", shownKeys.a, shownKeys.b)
      rows.append(stick)
    case .gamepad:
      rows.append(choice("stick-origin", "Left stick", "Left stick", [["fixed","Normal"],["relative","Drag"]],
        read: { MotionSettings.relativeStick ? "relative" : "fixed" }, write: { MotionSettings.relativeStick = $0 == "relative" }))
      rows.append(choice("stick-tick", tr("Center") + " · " + tr("Button vibration"), "Center", onOff,
        read: { MotionSettings.centerTick ? "on" : "off" }, write: { MotionSettings.centerTick = $0 == "on" }))
      rows.append(choice("trigger-drag", "L2 / R2 · " + tr("Drag"), "L2 / R2", onOff,
        read: { MotionSettings.analogTrigger ? "on" : "off" }, write: { MotionSettings.analogTrigger = $0 == "on" }))
      rows.append(choice("steering", "Tilt steering", "Tilt the phone to move the left stick.", onOff,
        read: { [weak self] in self?.tilt == true ? "on" : "off" },
        write: { [weak self] value in
          guard let self, tilt != (value == "on") else { return }
          toggleMotion()
        }))
    }
    if ControllerMode.saved == .remote {
      let ids = ["hand", "buttons", "stick", "remote-motion"]
      let remote = rows.filter { ids.contains($0.id) }
      rows.removeAll { ids.contains($0.id) }; rows.insert(contentsOf: remote, at: 1)
    }
    return rows
  }
  /// Computers whose settings panel the player declined in this run; asked again next launch.
  private var declinedSettings = Set<String>()
  /// Local, app-drawn consent: only the player's Allow here lets a remembered computer read and
  /// change the saved settings. Not now keeps every choice on this phone as it is.
  private func askSettingsConsent(_ id: String) {
    guard !declinedSettings.contains(id) else { return }
    let name = ComputerStore.all().first(where: { $0.id == id })?.name ?? tr("Your computer")
    let ask = UIAlertController(title: tr("Settings"), message: tr("Let {0} change this phone's controller settings?", name), preferredStyle: .alert)
    ask.addAction(UIAlertAction(title: tr("Not now"), style: .cancel) { [weak self] _ in self?.declinedSettings.insert(id) })
    ask.addAction(UIAlertAction(title: tr("Allow"), style: .default) { [weak self] _ in self?.session.allowComputerSettings(id) })
    var top: UIViewController = self
    while let next = top.presentedViewController { top = next }
    top.present(ask, animated: true)
  }
  func applyControllerSettings(_ raw: Any?) {
    guard let set = raw as? [String: Any] else { return }
    // Resolve look parts together, before writing any of them. Unknown rows remain ignored.
    let lookKeys = ["finish"] + ControllerLook.fieldIDs
    applyingComputerSettings = true; defer { applyingComputerSettings = false }
    if lookKeys.contains(where: { set[$0] != nil }), let next=pad.look.applying(set,saved:lookStore.saved) {
      let options=controllerSettings().first { $0.id=="finish" }?.report?["options"] as? [[String]] ?? []
      let finishAllowed=(set["finish"] as? String).map { id in options.contains { $0[0]==id } } ?? true
      if finishAllowed { chooseLook(next) }
    }
    // Mode and layout may expose further choices in this same update.
    let order = ["mode", "layout", "part-left", "part-right", "part-shoulders", "triggers", "effects", "button-sound", "button-haptics", "game-rumble", "game-sounds", "labels",
      "stick-origin", "stick-tick", "trigger-drag", "flight-trigger",
      "steering", "gas", "wheel-turn", "flying", "pitch", "sensitivity", "smoothing", "dead-zone", "hand", "buttons", "stick", "remote-motion", "look-surprise", "look-save"]
    for id in order {
      guard let value = set[id], let row = controllerSettings().first(where: { $0.id == id }) else { continue }
      // A computer setting a part row to what the pad already shows changes nothing: it does not
      // make the layout the player's own (as on Android).
      if id.hasPrefix("part-"), value as? String == row.read() { continue }
      _ = row.apply(value, fromComputer: true)
    }
  }
  private func cycleControllerSetting(_ id: String) { controllerSettings().first(where: { $0.id == id })?.row.action(1) }
  private func controllerSettingChanged(_ id: String) {
    switch id {
    case "mode": switchModeLive(); applyOrientation(); reportControlMode()
    case "layout", "part-left", "part-right", "part-shoulders": applyPadStyle(); refreshSettingsMenu()
    case "triggers": pad.refreshLayout()
    case "wheel-turn": (surface as? DrawnSurface)?.refreshGeometry()
    case "labels": applyLabels(); refreshSettingsMenu()
    case "hand", "buttons", "stick":
      session.neutral()
      (surface as? RemoteView)?.configure(view: latestView["kind"] as? String == "remote" ? latestView : [:])
      remoteMotion.setHand((surface as? RemoteView)?.hand ?? RemoteSettings.hand)
      remoteMotion.setAutoCentre(latestView["kind"] as? String == "remote" && latestView["autoCentre"] as? Bool == true)
      if id == "hand" { reportControlMode() }
    case "finish", "look-body", "look-buttons", "look-screen", "look-effect": gameSurface?.theme = pad.theme; view.setNeedsLayout()
    case "steering", "flying", "remote-motion":
      (surface as? WheelView)?.loseMotion()
      (surface as? FlightView)?.loseMotion()
      if surface != nil { startSurfaceMotion() }
    case "flight-trigger":
      if let flight = surface as? FlightView { flight.restoreThrottle(flight.throttle) }
    default: break
    }
    lcd.setNeedsDisplay()
    session.settings.changed()
    reportMotionState()
  }
  private func refreshSettingsMenu() {
    guard let menu = settingsMenu, menu.title == menuTitle else { return }
    let title = menu.rows.indices.contains(menu.cursor) ? menu.rows[menu.cursor].title : "Shape", place = menu.cursor
    menu.rows = menuRows()
    // A row whose title changed (Get Pro once Pro is active) keeps its place.
    menu.cursor = menu.rows.firstIndex(where: { $0.title == title }) ?? (menu.rows.indices.contains(place) ? place : 0)
    lcd.setNeedsDisplay()
  }
  /// Listed controller modes are ordinary game events, also repeated once per welcome.
  private func reportControlMode(force: Bool = false) {
    let suggestedHand = latestView["kind"] as? String == "remote" && latestView["hand"] as? String == "left" ? "left" : "right"
    let hand = RemoteSettings.hasHand ? RemoteSettings.hand : suggestedHand
    guard let payload = modeReporter.next(ready: session.ready, kind: latestView["kind"] as? String ?? "",
      supported: (latestView["modes"] as? [Any] ?? []).compactMap { $0 as? String },
      mode: ControllerMode.saved.rawValue, hand: hand, force: force) else { return }
    session.event("controller-mode", payload)
  }
  /// The finish list. The controller repaints in the highlighted finish as the highlight moves,
  /// free or Pro, and nothing is saved until A: A keeps a finish this phone may keep and opens
  /// the Pro page for one it may not; B (or closing the menu) puts the kept look back.
  func showFinishes() {
    guard let setting = controllerSettings().first(where: { $0.id == "finish" }) else { return }
    // A four-second preview ends here, without its notice. A Pro look held in this menu stays:
    // it is the list's Mix.
    lookPreviewTimer?.invalidate(); lookPreviewTimer = nil; previewingLook = menuCandidate != nil
    let kept = menuCandidate ?? keptLook, slots = lookStore.saved
    show(look: kept)
    func look(_ id: String) -> ControllerLook? { id == "mix" ? kept : kept.applying(["finish": id], saved: slots) }
    let menu = PadTheme.finishMenu(selected: { [weak self] in (self?.menuCandidate ?? self?.keptLook)?.finish ?? "classic" }, saved: slots,
      highlight: { [weak self] id in
        guard let self, let next = look(id) else { return }
        show(look: next)
      }, choose: { [weak self] id in
        guard let self, let next = look(id) else { return }
        if next.needsPro && !Purchases.shared.available {
          proSource = next.finish == "mix" ? "mix" : "finish"
          // Mix is the held look: the page decides it. A Pro finish is only shown there.
          showPro(offeringHeld: id == "mix")
          return
        }
        _ = setting.apply(id)
        // A saved look is a mix: list it again with its own Mix row marked.
        if id.hasPrefix("saved-") { showFinishes() }
        lcd.setNeedsDisplay()
      }, back: { [weak self] in
        guard let self else { return }
        show(look: menuCandidate ?? keptLook)
        returnToLookRow("Finish")
      })
    openMenu(menu)
  }
  /// On the home before a game, with nothing being practised.
  private var joining: Bool { currentKind == "entry" && practice == nil && !session.ready }
  /// The first page holds what people open the menu for. Everything else sits in four short
  /// lists, one press away, so no list is longer than a dozen rows.
  private static let menuGroups: [(id: String, title: String, sections: [String], help: String)] = [
    ("PLAY","Controls",["PLAY"],"Choose your buttons and sticks, their letters and how tilting works."),
    ("LOOK","Look",["LOOK"],"The body, buttons, screen and effects of your controller."),
    ("FEEL","Sound and vibration",["FEEL"],"What you hear and feel when you press a button."),
    ("HELP","Help and more",["CONNECTION","ABOUT"],"Your name, the guide, how to contact us, connection details and privacy.")]
  private var menuTitle: String { menuGroup.flatMap { id in Self.menuGroups.first { $0.id == id }?.title } ?? "Menu" }
  private func makeMenu() -> LCDMenu {
    let menu = LCDMenu(title: menuTitle, rows: menuRows(), footer: "< > change · B close") { [weak self] in self?.leaveGroup() }
    menu.isMain = menuGroup == nil
    return menu
  }
  private func openGroup(_ id: String) { menuGroup = id; openMenu(makeMenu()) }
  private func leaveGroup() {
    guard menuGroup != nil else { return playerClosesMenu() }
    let title = menuTitle; menuGroup = nil
    let menu = makeMenu()
    menu.cursor = menu.rows.firstIndex { $0.title == title } ?? 0
    openMenu(menu)
  }
  private func menuRows() -> [LCDMenu.Row] {
    let all = settingRows()
    func plain(_ rows: [LCDMenu.Row]) -> [LCDMenu.Row] { rows.map { var row = $0; row.section = ""; return row } }
    if let group = Self.menuGroups.first(where: { $0.id == menuGroup }) {
      return plain(group.sections.flatMap { section in all.filter { $0.section == section && !["Shape","Close"].contains($0.title) } })
    }
    return plain(all.filter { $0.section.isEmpty } + all.filter { $0.title == "Shape" }) + Self.menuGroups.map { group in
      LCDMenu.Row(title: group.title, value: group.id == "LOOK" ? { [weak self] in self?.pad.theme.name ?? "" } : nil, help: group.help, adjustable: false) { [weak self] _ in self?.openGroup(group.id) }
    }
  }
  private func settingRows() -> [LCDMenu.Row] {
    let onOff = { (on: Bool) in on ? tr("On") : tr("Off") }
    var rows: [LCDMenu.Row] = [], top: [LCDMenu.Row] = []
    // The ways in and out come first, under no heading: leave what you are connected to, then
    // scan. Before a game the rows the home's old list had follow (Kaan, 18 Dec 2026: the menu
    // was hard to find a way through). Practice has its own keys, PRACTICE and BACK, and no row
    // here (Kaan, 31 Dec 2026).
    if currentKind != "entry" {
      var disconnect = LCDMenu.Row(title: "Disconnect from " + connectedName, tone: .danger, help: "Leave this game or computer and go back to pairing.", adjustable: false) { [weak self] _ in
        self?.closeSettings()
        self?.leave(considerReview: true)
      }
      disconnect.label = tr("Disconnect from {0}", shownConnectedName); disconnect.names = connectedOwnName.map { [$0] } ?? []
      top.append(disconnect)
    }
    top.append(LCDMenu.Row(title: "Scan QR code", tone: .primary, help: "Join a game or computer by scanning the QR code on its screen.") { [weak self] _ in
      self?.closeSettings()
      self?.scan()
    })
    // Something to do with the computer, so it stands with the ways in and out. A game has no use for it.
    if currentKind != "entry", session.isComputer {
      top.append(LCDMenu.Row(title: "Mouse & keys", help: "Ask the computer to let this phone use its mouse and keyboard.") { [weak self] _ in
        guard let self else { return }
        session.event("desktop-mode", ["enabled": true])
        pad.hintFromGame = false; pad.hint = tr("Approve on your computer")
        lcd.say(tr("Approve this phone on your computer"), seconds: 4)
      })
    }
    let computers = ComputerStore.all().count
    if joining {
      top.append(LCDMenu.Row(title: "Enter code", help: "Type the code shown under the QR on your computer or game.") { [weak self] _ in
        self?.closeSettings()
        self?.enterCode(backToMenu: true)
      })
      if computers > 0 {
        top.append(LCDMenu.Row(title: "My computers", value: { "\(ComputerStore.all().count)" }, help: "Computers this phone remembers: play or forget them.", adjustable: false) { [weak self] _ in self?.showComputers() })
      }
    }
    // Pro right above the first setting, where the cursor starts: impossible to miss.
    rows.append(LCDMenu.Row(title: "Language", value: { L10n.nativeName(L10n.tag) }, adjustable: false) { [weak self] _ in self?.showLanguage() })
    rows.append(LCDMenu.Row(title: Purchases.shared.available ? "Pro is active" : "Get Pro", tone: .pro, help: "Every finish and effect, the Pro network, and support for Controller+.", adjustable: false) { [weak self] _ in self?.showPro() })
    rows.append(LCDMenu.Row(title: "Website / app", help: "controller.plus: the free app for Mac, Windows and Linux.", adjustable: false) { [weak self] _ in self?.showSupport(.computer) })
    rows += controllerSettings().flatMap { setting -> [LCDMenu.Row] in
      if setting.id == "part-left" || setting.id == "part-right" { return sideRows(setting) }
      return [menuRow(setting)]
    }
    var nameRow = LCDMenu.Row(title: "Name", value: { UserDefaults.standard.string(forKey: "player-name") ?? tr("Player") }, help: "Shown to the game and the other players.", adjustable: false) { [weak self] _ in
      guard let self else { return }
      askName(from: self) { [weak self] in self?.lcd.setNeedsDisplay() }
    }
    // The player's own name, in the phone's language (ELİF, never ELIF).
    nameRow.valueIsPlayerName = true
    rows.append(nameRow)
    if Orientation.largeScreen(traitCollection) {
      rows.append(LCDMenu.Row(title: "Orientation", value: { Orientation.followsDevice ? tr("Device") : tr("Landscape") }, help: "Always landscape, or follow how you hold the device.") { [weak self] _ in
        Orientation.followsDevice.toggle()
        self?.applyOrientation()
      })
    }
    rows.append(LCDMenu.Row(title: "Connection details", help: "Recent connection steps, times and support codes.") { [weak self] _ in self?.showConnectionDetails() })
    rows.append(LCDMenu.Row(title: "Report a problem", help: "Email hello@controller.plus with details and an optional screenshot.") { [weak self] _ in self?.showReport() })
    rows.append(LCDMenu.Row(title: "Contact & desktop app", help: "hello@controller.plus · Play computer games with the desktop app.") { [weak self] _ in self?.showSupport(.contact) })
    if !(joining && computers > 0) {
      rows.append(LCDMenu.Row(title: "My computers", value: { "\(ComputerStore.all().count)" }, help: "Computers this phone remembers: play or forget them.", adjustable: false) { [weak self] _ in self?.showComputers() })
    }
    rows.append(LCDMenu.Row(title: "Guide", help: "A quick tour of Controller+, then every setting explained.") { [weak self] _ in self?.showGuide() })
    rows.append(LCDMenu.Row(title: "Usage data", value: { onOff(Analytics.shared.enabled) }, help: "A random ID links usage, purchases and install source.") { _ in
      Analytics.shared.enabled.toggle()
    })
    // App health has its own switch: off until the player turns it on, and only with Usage data.
    rows.append(LCDMenu.Row(title: "Crash reports", value: { onOff(Analytics.shared.healthEnabled) }, help: "Crashes, launch time, smoothness and connection speed. Needs Usage data.") { [weak self] _ in
      guard Analytics.shared.enabled else { self?.lcd.say(tr("Turn on Usage data first"), seconds: 3); return }
      Analytics.shared.healthEnabled.toggle()
    })
    // The version games compare against: a page with the version line, the address and COPY.
    rows.append(LCDMenu.Row(title: "Version", value: { AppVersion.current }, help: "This app's version. A game can ask for a newer one.", adjustable: false) { [weak self] _ in
      self?.showSupport(.version)
    })
    rows.append(LCDMenu.Row(title: "Close", help: "Back to the controller.") { [weak self] _ in self?.playerClosesMenu() })
    let sections = ["PLAY","LOOK","FEEL","CONNECTION","ABOUT"]
    rows = rows.map { row in
      var row = row
      let name = row.title.lowercased()
      row.section = ["finish","body","buttons","screen","effect","colours","surface","surprise me","save this look","effects","button sparks","lcd","orientation"].contains(name) ? "LOOK" :
        name.contains("sound") || name.contains("rumble") || name == "button vibration" ? "FEEL" :
        name.contains("scan") || name.contains("disconnect") || name.contains("connection") || name.contains("problem") || name.contains("computer") || name.contains("contact") || name == "name" ? "CONNECTION" :
        name.contains("pro") || ["website / app","guide","usage data","crash reports","version","close"].contains(name) ? "ABOUT" : "PLAY"
      return row
    }
    return top + sections.flatMap { section in rows.filter { $0.section == section } }
  }
  /// One setting as its LCD row.
  private func menuRow(_ setting: ControllerSetting) -> LCDMenu.Row {
    if setting.id == "look-colours" {
      // The glass opens the COLOURS page; a computer sets all four at once.
      var row=setting.row;row.adjustable=false;row.value=nil
      row.action={ [weak self] _ in self?.showColourPage() };return row
    }
    if setting.id == "look-surprise" || setting.id == "look-save" {
      var row=setting.row;row.adjustable=false;row.value=nil
      row.action={ _ in _ = setting.apply(setting.id == "look-save" ? "save" : "random") };return row
    }
    if setting.id == "layout" {
      // From "Your own", right goes to the first layout and left to the last.
      var row = setting.row
      row.action = { delta in
        let options = PadStyle.choices.map(\.rawValue), i = options.firstIndex(of: PadStyle.saved.rawValue)
        _ = setting.apply(i.map { options[($0 + (delta < 0 ? -1 : 1) + options.count) % options.count] } ?? (delta < 0 ? options.last! : options[0]))
      }
      return row
    }
    guard setting.id == "finish" else { return setting.row }
    var row = setting.row
    row.adjustable = false
    row.action = { [weak self] _ in self?.showFinishes() }
    return row
  }
  /// A side is chosen as its first part and the one under it: two rows for the report's one (where
  /// "Nine buttons over stick" is a part of its own). The second is there when something fits under.
  func sideRows(_ setting: ControllerSetting) -> [LCDMenu.Row] {
    let side = setting.id == "part-left" ? "left" : "right"
    let now: () -> (first: String, second: String) = { [weak self] in self?.effectiveParts().sideChoice(side) ?? (first: "none", second: "none") }
    func pick(_ title: String, _ help: String, ids: @escaping () -> [String], value: @escaping () -> String, part: @escaping (String) -> String?) -> LCDMenu.Row {
      LCDMenu.Row(title: title, value: { PartsChoice.partShort[value()].map(tr) ?? "" }, help: help) { delta in
        let list = ids(), i = list.firstIndex(of: value()) ?? 0
        if let id = part(list[(i + (delta < 0 ? -1 : 1) + list.count) % list.count]) { _ = setting.apply(id) }
      }
    }
    var rows = [pick(setting.title, setting.help, ids: { PartsChoice.firstIDs }, value: { now().first }, part: { PartsChoice.pairPart($0, now().second) })]
    if !PartsChoice.under(now().first).isEmpty {
      rows.append(pick(side == "left" ? "Left second part" : "Right second part", PartsChoice.help[setting.id + "-2"]!,
        ids: { ["none"] + PartsChoice.under(now().first) }, value: { now().second }, part: { PartsChoice.pairPart(now().first, $0) }))
    }
    return rows
  }
  /// Every setting explained in plain words, over the controller.
  /// The guide: a tour with the controllers drawn live, then every setting explained.
  /// The screen for health summaries, by the feed's fixed names.
  var metricScreen: String {
    var top = presentedViewController
    while let next = top?.presentedViewController { top = next }
    if let top {
      if top is QRScanner { return "scanner" }
      if top is JoinCodeController || top is JoinNameController { return "code" }
      if let page = top as? SupportController { return page.page == .computer ? "computer" : "support" }
      return "menu"
    }
    if view.subviews.contains(where: { $0 is ProView }) { return "pro" }
    if view.subviews.contains(where: { $0 is AppGuide }) { return "guide" }
    if settingsMenu != nil { return "menu" }
    if practice != nil { return "practice" }
    if gameSurface != nil { return gameSurfaceIsDesktop ? "desktop" : "game" }
    if bay.active { return "home" }
    return ControllerMode.saved.rawValue
  }
  /// The same screens for Usage data's visits, where the name question and each of a computer's own
  /// pages count by themselves.
  private var visitScreen: String {
    let screen = metricScreen
    if screen == "code", presentedViewController is JoinNameController { return "name" }
    guard screen == "desktop" else { return screen }
    let page = (latestView["surface"] as? [String: Any])?["id"] as? String ?? ""
    return page == "desktop/trackpad" ? "trackpad" : page == "desktop/keyboard" ? "keyboard" : page.hasPrefix("deck/") ? "deck" : screen
  }
  /// The connection's own callback, for Usage data: the game answers, the line is down for now, or it
  /// is over. A game the player leaves has been told about before its connection closes.
  private func logConnection(_ ready: Bool) {
    if ready { VisitLog.shared.ready(mode: ControllerMode.saved.rawValue) }
    // The reason goes on the screen right after the connection has closed.
    else if session.closed { DispatchQueue.main.async { VisitLog.shared.ended() } }
    else { VisitLog.shared.dropped() }
  }
  private func showGuide() {
    guard !view.subviews.contains(where: { $0 is AppGuide }) else { return }
    let guide = AppGuide(pro: Purchases.shared.available, scan: currentKind == "entry", labels: pad.labelSet)
    guide.onPro = { [weak self] in self?.showPro() }
    guide.onScan = { [weak self] in
      self?.closeSettings()
      self?.scan()
    }
    guide.onClose = { [weak self] in self?.lcd.setNeedsDisplay() }
    guide.present(in: view)
    #if DEBUG
    let args = ProcessInfo.processInfo.arguments
    if let i = args.firstIndex(of: "--guide-page"), args.count > i + 1, let page = Int(args[i + 1]) { guide.open(page: page) }
    #endif
  }
  /// The game asks for the complete pad (computers do); the player's Layout setting wins.
  private var gameWantsComplete = false
  private func applyPadStyle() {
    let style = PadStyle.saved
    // A game's parts with Follow the game, or the player's own; on the compact body when the view
    // asks for it. A built-in combination without names or colours of its own is today's layout.
    let compactView = style == .auto && latestView["layout"] as? String == "compact"
    var parts = style == .parts ? OwnParts.saved : style == .auto ? PartsChoice.normalize(latestView["parts"]) : nil
    let named = parts.flatMap { !compactView && $0.names == nil && $0.colors == nil ? $0.namedLayout : nil }
    if named != nil { parts = nil }
    let shown = named.flatMap(PadStyle.init(rawValue:)) ?? style
    pad.completeControls = shown == .auto ? gameWantsComplete : shown == .full
    pad.twoButtons = shown == .two
    pad.analog = shown == .stick
    pad.compact = style == .auto && parts == nil && named == nil ? CompactPad.of(latestView) : nil
    pad.parts = parts.map { ControllerPad.PartsRequest(choice: $0, compactBody: compactView, start: latestView["start"] as? Bool == true) }
    pad.captions = latestView["captions"] as? [String: String] ?? [:]
  }
  /// The left part, right part and shoulder row the pad shows now, whoever chose them.
  func effectiveParts() -> PartsChoice {
    let style = PadStyle.saved
    if style == .parts, let own = OwnParts.saved { return own }
    if style != .auto { return PartsChoice.named[style.rawValue] ?? PartsChoice.named["classic"]! }
    if let asked = PartsChoice.normalize(latestView["parts"]) {
      return latestView["layout"] as? String == "compact" ? PartsChoice(left: asked.left, right: asked.right, shoulders: "none") : asked.bare
    }
    if latestView["layout"] as? String == "compact", let compact = CompactPad.of(latestView) {
      return PartsChoice(left: compact.move == "dpad" ? "dpad" : "stick", right: compact.labels.count > 2 ? "buttons-4" : "buttons-2", shoulders: "none")
    }
    return PartsChoice.named[gameWantsComplete ? "full" : "classic"]!
  }
  /// A part row changed: the combination becomes the player's own, starting from what is shown.
  private func chooseParts(_ side: String, _ value: String) {
    var next = effectiveParts().bare
    if side == "left" { next.left = value } else if side == "right" { next.right = value } else { next.shoulders = value }
    if let named = next.namedLayout, let style = PadStyle(rawValue: named) { PadStyle.saved = style } else { OwnParts.saved = next; PadStyle.saved = .parts }
  }
  private var heldParts: [String] = [], partsTimer: Timer?
  private var linkPresses = LinkPresses()
  private func pauseInputDelivery() {
    linkPresses.pause()
    partsTimer?.invalidate()
    partsTimer = nil
    heldParts.removeAll()
  }
  private var padLinkPaused: Bool {
    connectionBlocksSurface || gameSurface?.connectionSuspended == true || (bay.active && bay.mode == .pair)
  }
  /// Part buttons with no gamepad button of their own travel as one list (part-keys), sent on every
  /// change and repeated every 400 ms while one is held, with the input frame, so the computer's
  /// input watchdog sees the phone alive. An empty list is always sent.
  private func partKeys(_ contacts: [String]) {
    let playing = !inputPaused && presentedViewController == nil && settingsMenu == nil && practice == nil && !padLinkPaused
    let held = linkPresses.parts(contacts, paused: !playing)
    partsTimer?.invalidate(); partsTimer = nil
    if !playing && !contacts.isEmpty { return }
    heldParts = held
    session.event("part-keys", ["held": held])
    guard !held.isEmpty else { return }
    partsTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, !self.heldParts.isEmpty else { return }
        self.session.sendInput(force: true)
        self.session.event("part-keys", ["held": self.heldParts])
      }
    }
  }
  /// The full-screen settings panel, for screens that do not show the controller.
  private func legacyOptions() {
    session.neutral()
    pad.reset()
    let panel = OptionsPanel()
    panel.modalPresentationStyle = .overFullScreen
    panel.modalTransitionStyle = .crossDissolve
    let names = ["classic": "Classic", "classic_dual": "Classic Dual", "indigo": "Indigo", "crystal": "Crystal", "afterglow": "Afterglow"]
    panel.skins = ["classic", "classic_dual", "indigo", "crystal", "afterglow"].map { id in
      OptionsPanel.SkinChoice(id: id, name: names[id] ?? id, image: id + ".png", locked: !id.hasPrefix("classic") && !Purchases.shared.available)
    }
    panel.currentSkin = { [weak self] in self?.pad.skinName ?? "classic" }
    panel.chooseSkin = { [weak self, weak panel] id in
      guard let self else { return }
      if id.hasPrefix("classic") || Purchases.shared.available {
        applyControllerSettings(["finish": id == "classic_dual" ? "classic" : id])
      } else {
        panel?.dismiss(animated: true) { self.showPro() }
      }
    }
    let labelNames = Dictionary(uniqueKeysWithValues: FaceLabelChoice.options.map { ($0[0], $0[1]) })
    let onOff = { (on: Bool) in on ? tr("On") : tr("Off") }
    var tiles = [
      SettingTile(tr("Sound"), read: { [weak self] in onOff(self?.feedbackPlayer.sound == true) }, change: { [weak self] in self?.cycleControllerSetting("game-sounds") }),
      SettingTile(tr("Vibration"), read: { [weak self] in onOff(self?.feedbackPlayer.vibration == true) }, change: { [weak self] in self?.cycleControllerSetting("game-rumble") }),
      SettingTile(tr("Tilt steering"), read: { [weak self] in onOff(self?.tilt == true) }, change: { [weak self] in self?.cycleControllerSetting("steering") }),
      SettingTile(tr("Effects"), read: { [weak self] in onOff(self?.pad.animation == true) }, change: { [weak self] in self?.cycleControllerSetting("effects") }),
      SettingTile(tr("Button letters"), read: { tr(labelNames[UserDefaults.standard.string(forKey: "controller-labels") ?? "auto"] ?? "Follow the game") }, change: { [weak self] in
        self?.cycleControllerSetting("labels")
      }),
      SettingTile(tr("Name"), read: { UserDefaults.standard.string(forKey: "player-name") ?? tr("Player") }, change: { [weak self, weak panel] in
        guard let self, let panel else { return }
        askName(from: panel) { panel.tiles.forEach { $0.refresh() } }
      }),
    ]
    if !pad.completeControls {
      tiles.append(SettingTile(tr("Buttons"), read: { [weak self] in
        let shapes = self?.pad.labelSet == .playstation
        return self?.pad.twoButtons == true ? (shapes ? tr("Cross") + " / " + tr("Circle") : "A / B") : (shapes ? tr("Four shapes") : "A B X Y")
      }, change: { [weak self] in self?.applyControllerSettings(["layout": self?.pad.twoButtons == true ? "classic" : "two"]) }))
      tiles.append(SettingTile(tr("Left control"), read: { [weak self] in self?.pad.analog == true ? tr("Analog stick") : tr("D-pad") }, change: { [weak self] in self?.applyControllerSettings(["layout": self?.pad.analog == true ? "classic" : "stick"]) }))
    }
    if Orientation.largeScreen(traitCollection) {
      tiles.append(SettingTile(tr("Orientation"), read: { Orientation.followsDevice ? tr("Follow device") : tr("Landscape") }, change: { [weak self] in
        Orientation.followsDevice.toggle()
        self?.applyOrientation()
      }))
    }
    tiles.insert(SettingTile(tr("Shape"), read: { tr(ControllerMode.saved.title) }, change: { [weak self] in
      self?.cycleControllerSetting("mode")
    }), at: 0)
    switch ControllerMode.saved {
    case .wheel:
      tiles.insert(SettingTile(tr("Steering"), read: { MotionSettings.tiltSteering ? tr("Turn the phone") : tr("Drag the wheel") }, change: { [weak self] in self?.cycleControllerSetting("steering") }), at: 1)
      tiles.insert(SettingTile(tr("Wheel turn"), read: { tr("{0}° lock to lock", Int(MotionSettings.wheelRange)) }, change: {
        self.cycleControllerSetting("wheel-turn")
      }), at: 2)
    case .flight:
      tiles.insert(SettingTile(tr("Flying"), read: { MotionSettings.tiltFlight ? tr("Tilt the phone") : tr("Drag the dial") }, change: { [weak self] in self?.cycleControllerSetting("flying") }), at: 1)
      tiles.insert(SettingTile(tr("Pitch"), read: { MotionSettings.invertPitch ? tr("Inverted") : tr("Normal") }, change: { [weak self] in self?.cycleControllerSetting("pitch") }), at: 2)
    case .remote:
      for id in ["hand", "buttons", "stick"] {
        if let choice = controllerSettings().first(where: { $0.id == id }) {
          tiles.append(SettingTile(choice.row.shownTitle, read: { choice.row.value?() ?? "" }, change: { choice.row.action(1) }))
        }
      }
    case .gamepad: break
    }
    panel.tiles = tiles
    var actions = [
      OptionsPanel.Action(title: tr("MOUSE & KEYS"), style: .plastic) { [weak self] in
        guard let self else { return }
        session.event("desktop-mode", ["enabled": true])
        status.text = tr("Approve this phone on your computer.")
        pad.hintFromGame = false; pad.hint = tr("APPROVE ON YOUR COMPUTER")
      },
      OptionsPanel.Action(title: tr("DETAILS"), style: .plastic) { [weak self] in self?.showConnectionDetails() },
      OptionsPanel.Action(title: tr("REPORT"), style: .plastic) { [weak self] in self?.showReport() },
      OptionsPanel.Action(title: tr("CONTACT"), style: .plastic) { [weak self] in self?.showSupport(.contact) },
      OptionsPanel.Action(title: tr("COMPUTERS"), style: .plastic) { [weak self] in self?.showComputers() },
      OptionsPanel.Action(title: "PRO", style: .yellow) { [weak self] in self?.showPro() },
    ]
    if currentKind != "entry" {
      actions.append(OptionsPanel.Action(title: tr("LEAVE"), style: .red) { [weak self] in self?.leave(considerReview: true) })
    }
    panel.actions = actions
    present(panel, animated: true)
  }
  private func presentJoinNameIfNeeded() {
    guard pendingNameJoin != nil, viewIfLoaded?.window != nil, presentedViewController == nil else { return }
    let panel = JoinNameController()
    panel.onFinish = { [weak self, weak panel] raw in
      guard let self, let pending = pendingNameJoin else { return }
      pendingNameJoin = nil
      guard let raw else { refreshDisconnectKeys(); VisitLog.shared.left(); panel?.dismiss(animated:true); return }
      let name = PlayerName.clean(raw)
      UserDefaults.standard.set(name,forKey:"player-name"); nameField.text = name
      panel?.dismiss(animated:true) { [weak self] in self?.join(pending.raw,method:pending.method) }
    }
    panel.modalPresentationStyle = .fullScreen
    present(panel,animated:true)
  }
  func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
    guard textField.markedTextRange == nil, let r = Range(range,in:textField.text ?? "") else { return true }
    return (textField.text ?? "").replacingCharacters(in:r,with:string).utf16.count <= 24
  }
  private func showWelcomeBack(_ name: String) {
    // The player's own name, in the phone's language; the app's English Player keeps English capitals.
    showNotice(tr("Welcome back, {0}", name), identifier:"welcome-back", names: L10n.playerPart(name).own ? [] : [name])
  }
  private func resetFeedbackWarnings() { feedbackGame = ""; warnedFeedback.removeAll() }
  private func warnForFeedback(_ channels: [String]) {
    let missing = ["rumble","sound"].filter { channel in
      channels.contains(channel) && !warnedFeedback.contains(channel)
        && !(channel == "rumble" ? feedbackPlayer.vibration : feedbackPlayer.sound)
    }
    guard !missing.isEmpty else { return }
    warnedFeedback.formUnion(missing)
    let lines = missing.map { $0 == "rumble" ? tr("RUMBLE IS OFF") : tr("SOUND IS OFF") }
    showNotice((lines+[tr("MENU > {0} TO TURN ON", tr("Sound and vibration").shownUppercased)]).joined(separator:"\n"),identifier:"game-feedback-off")
  }
  /// `names` are the names in the app's words (other players', a game's): capitals by the name rule.
  /// `fromGame`: the words are a computer's or game's own (shown as sent, in English capitals).
  private func showNotice(_ text: String, seconds: Double = 3.5, identifier: String = "controller-notice", names: [String] = [], fromGame: Bool = false) {
    welcomeTimer?.invalidate()
    var notice = LCDNotice(text:text,identifier:identifier,names:names); notice.fromGame = fromGame
    temporaryNotice = notice
    temporaryNoticeDeadline = CACurrentMediaTime()+seconds
    refreshLCDNotice()
    UIAccessibility.post(notification:.announcement,argument:text)
    welcomeTimer = Timer.scheduledTimer(withTimeInterval:seconds,repeats:false) { [weak self] _ in
      Task { @MainActor in self?.expireTemporaryNotice() }
    }
  }
  private func expireTemporaryNotice() {
    guard let temporaryNotice, CACurrentMediaTime() >= temporaryNoticeDeadline else { return }
    func visibleReadouts(_ view: UIView) -> [LCDNoticeView] {
      guard !view.isHidden, view.alpha > 0.01 else { return [] }
      return (view as? LCDNoticeView).map { [$0] } ?? view.subviews.flatMap(visibleReadouts)
    }
    let readers = visibleReadouts(view).filter { $0.notice == temporaryNotice }
    guard !readers.isEmpty, readers.allSatisfy({ $0.hasReadAllPages }) else { return }
    self.temporaryNotice = nil; refreshLCDNotice()
  }
  private func refreshLCDNotice() {
    let issue = session.issue
    let advisory = issue?.code.hasPrefix("M") == true
    let note = advisory ? temporaryNotice ?? issue.map(LCDNotice.init) : issue.map(LCDNotice.init) ?? temporaryNotice
    pad.screen.notice = note
    surface?.screen.notice = note
    gameSurface?.notice = note
    surfaceStatus.notice = note
    func connectReader(_ view: UIView) {
      if let reader = view as? LCDNoticeView { reader.onReadThrough = { [weak self] in self?.expireTemporaryNotice() } }
      view.subviews.forEach(connectReader)
    }
    connectReader(view)
    refreshSurfaceConnection()
    refreshDisconnectKeys()
  }
  private var disconnectAvailable: Bool {
    session.hostPresent == false || currentKind != "entry" && session.closed && session.linkStatus.light == .lost
  }
  private func refreshDisconnectKeys() {
    pad.disconnects = disconnectAvailable
    bay.offersPractice = canPractice && settingsMenu == nil && practice == nil
    let action = bay.offersPractice ? bay.onPractice : nil
    pad.practiceKey.open = surface == nil ? action : nil
    surface?.practiceKey.open = action
    pad.scansOnSelect = currentKind == "entry" && !session.ready && settingsMenu == nil && practice == nil
    gameSurface?.disconnects = disconnectAvailable
    surfaceStatus.disconnects = disconnectAvailable
  }
  private var connectionBlocksSurface: Bool {
    (!session.closed && (!session.ready || !session.networkAvailable)) || session.hostPresent == false || session.linkStatus.light == .lost
      || ["N1","N2","N3","N5","N6","N7","G1","G2","J1","V3"].contains(session.issue?.code ?? "")
  }
  private func refreshSurfaceConnection() {
    // Presence or a pong cannot reauthorize a departed private screen. A fresh
    // playable view clears this latch. Local previews have no active session.
    if connectionBlocksSurface, gameSurface != nil, !gameSurfaceIsDesktop { surfaceNeedsView = true }
    let suspended = surfaceNeedsView || connectionBlocksSurface
    if suspended { pauseInputDelivery() }
    if suspended && gameSurface?.notice == nil {
      let note = LCDNotice(.make(session.ready ? "G1" : "N3"))
      gameSurface?.notice = note; surfaceStatus.notice = note
    }
    let release = suspended && gameSurface?.connectionSuspended == false
    gameSurface?.connectionSuspended = suspended
    surfaceStatus.connectionSuspended = suspended
    if release { session.neutral() }
    if linkWasPaused != suspended { (surface as? WheelView)?.dropGas() }
    if linkWasPaused, !suspended { resendThrottle() }
    linkWasPaused = suspended
    refreshGameMenu()
  }
  private var linkWasPaused = false
  /// Draw first, then report on the next display frame. A hidden controller cannot claim shown.
  private func scheduleViewResult() {
    receiptLink?.stop(); receiptLink = nil
    guard pendingViewResult != nil, settingsMenu == nil, !inputPaused, viewIfLoaded?.window != nil else { return }
    var drawn = false
    receiptLink = FrameLink(fps:60) { [weak self] _ in
      guard let self, let result = self.pendingViewResult, result.revision == self.viewRevision else {
        self?.receiptLink?.stop(); self?.receiptLink = nil; return
      }
      guard self.settingsMenu == nil, !self.inputPaused, self.viewIfLoaded?.window != nil else {
        self.receiptLink?.stop(); self.receiptLink = nil; return
      }
      if !drawn {
        self.view.layoutIfNeeded()
        func display(_ layer: CALayer) { layer.displayIfNeeded(); layer.sublayers?.forEach(display) }
        display(self.content.layer)
        drawn = true
        return
      }
      self.receiptLink?.stop(); self.receiptLink = nil
      self.pendingViewResult = nil
      self.session.viewResult(result.id,result.status)
    }
  }
  private func reportMotionState() {
    #if DEBUG
    if let testState = remoteTestStatus, let remote = surface as? RemoteView {
      let state: RemoteMotionStatus = RemoteSettings.motionEnabled ? testState : .off
      remote.motionStatus = state
      session.reportMotion(MotionState(tilt:state == .live ? "on" : state.rawValue,receiving:state == .live))
      return
    }
    #endif
    let enabled: Bool
    if let surface { enabled = surface.mode == .remote ? RemoteSettings.motionEnabled : (surface.mode == .wheel ? MotionSettings.tiltSteering : MotionSettings.tiltFlight) }
    else { enabled = tilt && gameSurface == nil }
    let latest = motionSamples.latest
    if let error = latest.error, error.domain == CMErrorDomain,
      [Int(CMErrorNotAuthorized.rawValue),Int(CMErrorMotionActivityNotAuthorized.rawValue)].contains(error.code) { motionDenied = true }
    let state: String = !enabled ? "off" : motionDenied ? "denied" : !motion.isDeviceMotionAvailable ? "unavailable" : "on"
    let remoteMode = surface?.mode == .remote
    let receiving = state == "on" && !inputPaused && motion.isDeviceMotionActive && latest.data.map {
      ProcessInfo.processInfo.systemUptime-$0.timestamp < (remoteMode ? 1.2 : 0.4) && (remoteMode || screenAngle($0.gravity) != nil)
    } == true
    if surface == nil, tilt, !receiving, tiltValue != nil {
      tiltValue = nil
      if !inputPaused, settingsMenu == nil, gameSurface == nil {
        session.controls.axes[0] = 0; session.sendInput(force:true)
      }
    }
    session.reportMotion(MotionState(tilt:state,receiving:receiving))
    if let remote = surface as? RemoteView {
      remote.motionStatus = receiving ? .live : state == "off" ? .off : motionDenied ? .denied : state == "unavailable" ? .unavailable
        : ProcessInfo.processInfo.systemUptime-remoteMotionBegan > 1.2 ? .stale : .waiting
      if !receiving, session.controls.motion != nil {
        session.controls.motion = nil; session.controls.axes[2] = 0; session.controls.axes[3] = 0; session.sendInput(force: true)
      }
      if motionDenied, session.issue == nil || session.issue?.code.hasPrefix("M") == true { session.showIssue(.make("M2", keys: remoteKeyNames)) }
      else if state == "unavailable", session.issue == nil { session.showIssue(.make("M3", keys: remoteKeyNames)) }
      else if state == "on", !receiving, !inputPaused, ProcessInfo.processInfo.systemUptime-remoteMotionBegan > 1.2, session.issue == nil { session.showIssue(.make("M4", keys: remoteKeyNames)) }
      else if receiving, session.issue?.code.hasPrefix("M") == true { session.showIssue(nil) }
    }
  }
  private func askName(from host: UIViewController, done: @escaping () -> Void) {
    let panel = JoinNameController()
    panel.initialName = UserDefaults.standard.string(forKey:"player-name") ?? "Player"
    panel.renaming = true
    panel.onFinish = { [weak self, weak panel] raw in
      if let raw {
        let name = PlayerName.clean(raw)
        UserDefaults.standard.set(name,forKey:"player-name")
        self?.nameField.text = name; self?.session.rename(name); self?.updateRemoteTitle()
      }
      panel?.dismiss(animated:true,completion:done)
    }
    panel.modalPresentationStyle = .fullScreen
    host.present(panel,animated:true)
  }
  /// The Get Pro page, over everything: the finishes on a live controller, the Pro network,
  /// supporting Controller+, and the store's price.
  /// Opened while a Pro look is held in the menu (Get Pro, or the list's Mix), the page decides
  /// that look, as closing the menu would.
  private func showPro(offeringHeld: Bool = true) {
    guard !proPageOpen else { return }
    if offeringHeld, let candidate = menuCandidate, !Purchases.shared.available {
      menuCandidate = nil; mixDecision = candidate; mixDecisionID += 1; proSource = "mix"
    }
    let page = ProView()
    if let proSource { page.source = proSource; self.proSource = nil }
    page.previewLook = mixDecision
    let decision = mixDecisionID
    page.onClose = { [weak self] in self?.resolveMixDecision(decision); self?.lcd.setNeedsDisplay(); self?.applyOrientation() }
    page.present(in: view)
    applyOrientation()
  }
  /// Captures only (the simulator has no store prices): --fake-price "$8.99".
  private static var capturePrice: String? {
    let a = ProcessInfo.processInfo.arguments
    guard let i = a.firstIndex(of: "--fake-price"), a.count > i + 1 else { return nil }
    return a[i + 1]
  }
  private func buyPro() {
    lcd.say(tr("Opening the App Store"), seconds: 2)
    Task { [self] in
      do {
        let bought = try await Purchases.shared.buy()
        lcd.say(bought ? tr("Pro unlocked. Thank you!") : tr("Not bought"), seconds: 3)
        if bought { showPro() }
      } catch { lcd.say(error.localizedDescription, seconds: 4) }
    }
  }
  private func restorePro() {
    lcd.say(tr("Checking your purchases"), seconds: 2)
    Task { [self] in
      do {
        try await Purchases.shared.restore()
        lcd.say(Purchases.shared.entitled ? tr("Pro restored") : tr("No Pro purchase found"), seconds: 3)
        if Purchases.shared.entitled { showPro() }
      } catch { lcd.say(error.localizedDescription, seconds: 4) }
    }
  }
  private func toggleMotion() {
    releaseLookMotion()
    defer { refreshLookTilt() }
    tilt.toggle()
    tiltValue = nil
    motionSamples = MotionSamples()
    motionDenied = false
    defer { reportMotionState() }
    if !tilt {
      motion.stopDeviceMotionUpdates()
      session.controls.axes[0] = 0
      if !inputPaused, settingsMenu == nil { session.sendInput(force:true) }
      return
    }
    guard motion.isDeviceMotionAvailable else {
      status.text = tr("Motion sensors are not available here.")
      return
    }
    motion.deviceMotionUpdateInterval = 1 / 30
    motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
      guard let self else { return }
      motionSamples.update(data,error)
      reportMotionState()
      guard let data else { return }
      if lookFollows { lookTilt.feed(data.gravity) }
      guard !inputPaused, settingsMenu == nil, gameMenu == nil, presentedViewController == nil else { return }
      guard tilt, surface == nil, gameSurface == nil,
        ProcessInfo.processInfo.systemUptime-data.timestamp < 0.4, let angle = screenAngle(data.gravity) else { return }
      let level = levelAngle(view.window?.windowScene?.interfaceOrientation ?? .landscapeRight)
      let degrees = wrapDegrees(angle-level-MotionSettings.wheelCentre)
      let raw = max(-1, min(1, degrees / max(10, MotionSettings.wheelRange/2)))
      let dz = MotionSettings.deadzone
      steer(abs(raw) <= dz ? 0 : (raw < 0 ? -1 : 1) * (abs(raw)-dz)/(1-dz), at:data.timestamp*1000)
    }
  }
  /// The phone was turned: the Gamepad steers with it.
  func steer(_ value: Double, at: Double?) {
    tiltValue = value
    session.controls.axes[0] = value
    if touchingController { played(session.controls) }
    session.sendInput(at:at)
  }
  private func physicalControllers() {
    for controller in GCController.controllers() {
      controller.extendedGamepad?.valueChangedHandler = { [weak self, weak controller] g, _ in
        Task { @MainActor in
          guard let self, let controller, GCController.controllers().contains(where: { $0 === controller }) else { return }
          var c = Controls()
          c.axes = [
            Double(g.leftThumbstick.xAxis.value), -Double(g.leftThumbstick.yAxis.value),
            Double(g.rightThumbstick.xAxis.value), -Double(g.rightThumbstick.yAxis.value),
          ]
          let faces: [Float] = [g.buttonA.value, g.buttonB.value, g.buttonX.value, g.buttonY.value]
          let shoulders: [Float] = [
            g.leftShoulder.value, g.rightShoulder.value, g.leftTrigger.value, g.rightTrigger.value,
          ]
          let menu: [Float] = [
            g.buttonOptions?.value ?? 0, g.buttonMenu.value, g.leftThumbstickButton?.value ?? 0,
            g.rightThumbstickButton?.value ?? 0,
          ]
          let directions: [Float] = [
            g.dpad.up.value, g.dpad.down.value, g.dpad.left.value, g.dpad.right.value,
          ]
          c.buttons = (faces + shoulders + menu + directions).map { Double($0) }
          self.physicalInput(c)
        }
      }
    }
  }
  /// A gamepad connected to the phone does what the drawn controls do: it drives the open menu, the home, practice or the game.
  /// On a game's own list it is the menu pad and sends nothing else: the bottom button is the check, the right one is back.
  func physicalInput(_ raw: Controls) {
    let c = physical.route(raw)
    guard !inputPaused, presentedViewController == nil else { return }
    if consumeScan(c) { return }
    if settingsMenu != nil { return proPageOpen ? () : menuInput(c) }
    if bay.active && bay.mode == .pair { return homeInput(c) }
    if practice != nil { return practiceInput(c) }
    guard gameSurface?.connectionSuspended != true else { return session.neutral() }
    menuPrevious = c
    if gameMenu != nil { return sendMenuKeys(Self.gameMenuKeys(physical.arrows(c), checkAtBottom: true)) }
    session.controls.axes = c.axes
    session.controls.buttons = c.buttons
    played(session.controls)
    // A gamepad reports all of itself each time: the back key that closed a menu, let go later, must not pull the
    // flight stick's lever to zero.
    (surface as? FlightView)?.keepThrottle(in: &session.controls)
    session.sendInput()
  }
  /// A shiny look on the controller follows the phone's tilt while the app is in front, effects are
  /// on and Reduce Motion is off; otherwise it rests on its still look and the sensors stay off.
  private var lookFollows: Bool {
    surface == nil && gameSurface == nil && !inputPaused && pad.shiny && pad.animation && !UIAccessibility.isReduceMotionEnabled
  }
  private func refreshLookTilt() {
    let follow = lookFollows && motion.isDeviceMotionAvailable
    lookTilt.orientation = view.window?.windowScene?.interfaceOrientation ?? .landscapeRight
    guard follow else {
      if lookMotion { lookMotion = false; motion.stopDeviceMotionUpdates() }
      lookTilt.stop()
      return
    }
    // Tilt steering already runs the sensors, and its handler feeds the look.
    guard !tilt, !lookMotion else { return }
    lookMotion = true
    motion.deviceMotionUpdateInterval = 1 / 30
    motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
      guard let self, let data, self.presentedViewController == nil else { return }
      self.lookTilt.feed(data.gravity)
    }
  }
  /// Another use of the sensors takes them over: the look rests until refreshLookTilt.
  private func releaseLookMotion() {
    lookMotion = false
    lookTilt.stop()
  }
  /// Losing focus (Control Center, Notification Center, Siri, the app switcher appearing):
  /// cover private views and release every control, but keep the connection, so play resumes
  /// the moment the app is back in front instead of reconnecting.
  @objc private func inactive() {
    touchingController = false
    playReview.pause()
    inputPaused = true
    refreshLookTilt()
    practice?.suspend()
    bay.hold()
    cover.isHidden = false
    currentKey = ""
    pad.reset()
    surface?.reset()
    remoteMotion.setPaused(true)
    gameSurface?.suspend()
    session.neutral()
  }
  @objc private func active() {
    inputPaused = false
    bay.touched()
    defer { refreshLookTilt() }
    if surface?.mode == .remote { remoteMotion.setPaused(false) }
    resendThrottle()
    gameSurface?.resume()
    cover.isHidden = true
    refreshLCDNotice()
    updateIdleTimer()
    scheduleViewResult()
  }
  @objc private func background() {
    VisitLog.shared.closed(on: visitScreen)
    playReview.reset()
    feedbackPlayer.setActive(false)
    releaseLookMotion()
    motionLink?.stop()
    motionLink = nil
    motion.stopDeviceMotionUpdates()
    remoteMotionEpoch += 1
    remoteMotion.pause()
    reportMotionState()
    session.suspend()
  }
  @objc private func terminating() {
    VisitLog.shared.closed(on: visitScreen)
    Analytics.shared.closing()
  }
  @objc private func foreground() {
    VisitLog.shared.opened()
    session.resumeConnection()
    Task { await Purchases.shared.restoreState() }
    if tilt, gameSurface == nil {
      tilt = false
      toggleMotion()
    }
    if surface != nil { startSurfaceMotion() }
    refreshLookTilt()
  }
  /// Keeps the screen awake while playing: steering by tilt alone never touches the screen, so
  /// auto-lock would otherwise dim and lock the phone mid-race.
  private func updateIdleTimer() {
    UIApplication.shared.isIdleTimerDisabled = playing || practice != nil
  }
  /// The pad's player line: the game's label for this player (a name from elsewhere: capitals by
  /// the name rule), else the app's `words`.
  private func showPlayer(_ label: String?, _ words: @autoclosure () -> String) {
    pad.playerIsName = label != nil
    pad.player = label ?? words()
  }
  private func updateRemoteTitle() {
    guard let remote = surface as? RemoteView else { return }
    let player = session.displayPlayerID.isEmpty ? "" : " · " + session.displayPlayerID.uppercased()
    let label = GamepadInstruments.playerLabel(in: latestView), name = PlayerName.clean(nameField.text ?? tr("Player"))
    // The game's label for the player is a name from elsewhere (the name rule), and so is the
    // app's English Player; the player's own name is their own words, in the app's language.
    remote.screen.playerIsName = label != nil || !L10n.playerPart(name).own
    remote.screen.player = label ?? (name + player)
  }
  private func updateIssue(_ issue: ConnectionIssue?) {
    VisitLog.shared.status(issue?.code)
    if let issue, !issue.code.hasPrefix("M") {
      temporaryNotice = nil; welcomeTimer?.invalidate()
      pad.screen.clearMessage(); surface?.screen.clearMessage()
    }
    refreshLCDNotice()
    pad.screen.diagnosticCode = issue?.code
    surface?.screen.diagnosticCode = issue?.code
    (surface as? RemoteView)?.statusCode = issue?.code
    pad.connectionText = lastConnectionLine + (issue.map { " · " + $0.code } ?? "")
    view.setNeedsLayout()
  }
  func problemReport() -> ProblemReport {
    var machine = utsname(); uname(&machine)
    let capacity = MemoryLayout.size(ofValue: machine.machine)
    let model = withUnsafePointer(to: &machine.machine) { ptr in
      ptr.withMemoryRebound(to: CChar.self, capacity: capacity) { String(cString: $0) }
    }
    let network = ["wifi": "Wi-Fi", "cellular": "Mobile data", "ethernet": "Ethernet", "unknown": "None or unknown", "other": "Other"][session.network] ?? "Unknown"
    return ProblemReport(app: "Controller+", version: AppVersion.current, build: AppVersion.build,
      os: UIDevice.current.systemVersion, device: ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? model,
      network: network, target: session.ready ? session.targetName : "Not connected",
      hostVersion: session.hostVersion, route: session.ready ? session.routeName : "Not connected",
      player: session.displayPlayerID.isEmpty ? "Not assigned" : Self.playerName(session.displayPlayerID, english: true),
      mode: ControllerMode.saved.title, issue: session.issue, journal: session.journal)
  }
  private func showConnectionDetails() { showSupport(.details) }
  /// The address printed under the menu console's screen: an email to it, or the Contact page with
  /// the address and COPY EMAIL when this phone has no mail app. Before the first game the Contact
  /// page comes first: whoever writes then is most often looking for the code, and it says where that is.
  private func emailUs() {
    if Newcomer.here { showSupport(.contact); return }
    session.neutral(); surface?.reset(); pad.reset()
    SupportEmail.start(from: presentedViewController ?? self) { [weak self] in self?.showSupport(.contact, mailUnavailable: true) }
  }
  private func showSupport(_ page: SupportController.Page, mailUnavailable: Bool = false) {
    session.neutral(); surface?.reset(); pad.reset()
    let controller = SupportController(page: page, report: problemReport())
    if page == .details, session.canRetryDirect {
      controller.onRetryDirect = { [weak self] in self?.session.retryDirect() }
    }
    controller.mailUnavailable = mailUnavailable
    controller.onReport = { [weak self] in self?.showReport() }
    controller.onScan = { [weak self] in self?.closeSettings(); self?.scan() }
    controller.modalPresentationStyle = .fullScreen
    (presentedViewController ?? self).present(controller, animated: true)
  }
  private func showReport() {
    if let presented = presentedViewController {
      presented.dismiss(animated: true) { [weak self] in self?.showReport() }
      return
    }
    session.neutral(); surface?.reset(); pad.reset()
    closeSettings()
    // Restore the controller before taking the optional, app-only screenshot.
    DispatchQueue.main.asyncAfter(deadline: .now()+0.35) { [weak self] in
      guard let self, presentedViewController == nil else { return }
      view.layoutIfNeeded()
      let screenshot: UIImage? = padScreen ? UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
        self.view.drawHierarchy(in: self.view.bounds, afterScreenUpdates: true)
      } : nil
      let controller = SupportController(page: .report, report: problemReport(), screenshot: screenshot)
      controller.modalPresentationStyle = .fullScreen
      present(controller, animated: true)
    }
  }
  private func startRemoteMotion() {
    remoteMotionEpoch += 1
    let epoch = remoteMotionEpoch
    lastRemoteSample = -.infinity
    remoteMotionBegan = ProcessInfo.processInfo.systemUptime
    remoteMotion.setHand((surface as? RemoteView)?.hand ?? RemoteSettings.hand)
    remoteMotion.setAutoCentre(latestView["kind"] as? String == "remote" && latestView["autoCentre"] as? Bool == true)
    remoteMotion.restart()
    session.controls.motion = nil
    guard RemoteSettings.motionEnabled else {
      practice?.center()
      remoteMotion.setPaused(true)
      (surface as? RemoteView)?.motionStatus = .off
      session.clearMotionIssue(); session.sendInput(force:true)
      return
    }
    remoteMotion.setPaused(false)
    #if DEBUG
    let testing = remoteTestStatus != nil
    if let testStatus = remoteTestStatus {
      session.clearMotionIssue()
      (surface as? RemoteView)?.motionStatus = testStatus
      if testStatus != .live { return }
      // Feed the same adapter used by CoreMotion. This injector is absent from Release.
      for i in 0...400 { injectRemoteTestSample(at:remoteMotionBegan-4+Double(i)/100,index:i) }
    }
    #else
    let testing = false
    #endif
    guard motion.isDeviceMotionAvailable || testing else {
      if session.issue == nil { session.showIssue(.make("M3", keys: remoteKeyNames)) }
      return
    }
    motion.deviceMotionUpdateInterval = 1.0 / 100.0
    let stream = remoteMotion, samples = motionSamples
    motion.showsDeviceMovementDisplay = false
    let reference = RemoteMotionReference.preferred(available: CMMotionManager.availableAttitudeReferenceFrames())
    if !testing { motion.startDeviceMotionUpdates(using: reference, to: motionQueue) { [weak self] data, error in
      samples.update(data, error)
      guard let data else { return }
      let events = stream.update(data)
      if !events.isEmpty {
        Task { @MainActor in
          guard let self, self.remoteMotionEpoch == epoch, !self.inputPaused, self.presentedViewController == nil, self.surface?.mode == .remote else { return }
          for event in events {
            if let game = self.practice {
              if self.settingsMenu == nil, event.name == "swing" { game.swing(power: event.payload["power"] as? Double ?? 0) }
            } else {
              self.session.event(event.name, event.payload)
              (self.surface as? RemoteView)?.gesture(event)
            }
          }
        }
      }
    } }
    motionLink = FrameLink(fps: 120) { [weak self] _ in
      guard let self, let remote = self.surface as? RemoteView else { return }
      let paused = self.inputPaused || self.presentedViewController != nil || self.settingsMenu != nil
      self.remoteMotion.setPaused(paused)
      guard !paused else { return }
      #if DEBUG
      if testing {
        let now = ProcessInfo.processInfo.systemUptime
        self.injectRemoteTestSample(at:now,index:400+Int((now-self.remoteMotionBegan)*25))
      }
      #endif
      let display = self.remoteMotion.display
      let now = ProcessInfo.processInfo.systemUptime
      guard let fresh = display.output, now*1000-fresh.t < 1_200 else {
        if now-self.remoteMotionBegan > 1.2 {
          self.remoteMotion.pause()
          if remote.hasMotion { self.practice?.center() }
          remote.motionStatus = .stale
          if self.session.controls.motion != nil {
            self.session.controls.motion = nil; self.session.controls.axes[2] = 0; self.session.controls.axes[3] = 0; self.session.sendInput(force:true)
          }
        }
        return
      }
      guard let output = display.output, output.t != self.lastRemoteSample else { return }
      self.lastRemoteSample = output.t
      if let game = self.practice {
        if let gravity = self.motionSamples.latest.data?.gravity {
          game.tilt(gravity, orientation: self.view.window?.windowScene?.interfaceOrientation ?? .portrait)
        }
        return
      }
      self.session.controls.axes[2] = output.pointer[0]; self.session.controls.axes[3] = output.pointer[1]
      self.session.controls.motion = output.motion
      if self.touchingController { self.played(self.session.controls) }
      remote.sample(output,history:display.history)
      self.session.sendInput(at: output.t)
    }
  }
  /// The physical key and MENU share one saved preference. Retry stops the old sampler
  /// and clears stale output before starting a new CoreMotion subscription.
  func toggleRemoteMotion() {
    guard let remote = surface as? RemoteView else { return }
    if remote.motionStatus == .denied {
      if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      return
    }
    RemoteSettings.motionEnabled = !(RemoteSettings.motionEnabled && [.live,.waiting].contains(remote.motionStatus))
    #if DEBUG
    remoteTestRetried = remote.motionStatus == .stale
    #endif
    startSurfaceMotion()
    session.settings.changed()
  }

  #if DEBUG
  private func captureRacketCentre() {
    let destination=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
    for size in [CGSize(width:390,height:844),CGSize(width:844,height:390)] {
      for name in ["lit","arrow","dark"] {
        let remote=RemoteView(frame:CGRect(origin:.zero,size:size));remote.testSafeAreaInsets = .zero
        remote.configure(view:["stick":true,"buttons":[["id":"face.south","label":"Swing"],["id":"face.east","label":"Feed"]]])
        remote.screen.player="PLAYER";remote.screen.gameLines=["TOP UP SCREEN TO YOU","FACE TV, TAP CENTER","FOREHAND"]
        var detector=RemoteMotion()
        let neutral=[Double(2).squareRoot()/2,0.0,0.0,Double(2).squareRoot()/2]
        _=detector.sample(t:0,orientation:neutral,gyro:[0,0,0],accel:[0,0,0])
        let yaw=name == "arrow" ? 25.0 * .pi/180 : 0
        let tilt=name == "dark" ? 50.0 * .pi/180 : .pi/2
        let pose=RemoteMotion.multiply([0,0,sin(yaw/2),cos(yaw/2)],[sin(tilt/2),0,0,cos(tilt/2)])
        if let output=detector.sample(t:10,orientation:pose,gyro:[0,0,0],accel:[0,0,0]) {remote.sample(output)}
        func update(_ view:UIView){view.setNeedsLayout();view.layoutIfNeeded();view.setNeedsDisplay();view.layer.displayIfNeeded();view.subviews.forEach(update)}
        update(remote)
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        let image=UIGraphicsImageRenderer(size:size,format:format).image {remote.layer.render(in:$0.cgContext)}
        try? image.pngData()?.write(to:destination.appendingPathComponent("ios-\(Int(size.width))x\(Int(size.height))-\(name).png"))
      }
    }
  }
  private var remoteTestRetried = false
  private var remoteTestStatus: RemoteMotionStatus? {
    let args = ProcessInfo.processInfo.arguments
    guard let index = args.firstIndex(of:"--remote-v2-test"), args.indices.contains(index+1) else { return nil }
    let state = RemoteMotionStatus(rawValue:args[index+1])
    return state == .off || state == .stale && remoteTestRetried ? .live : state
  }
  private func injectRemoteTestSample(at t: Double, index: Int) {
    // Captures: --remote-hold <degrees> holds the phone upright and still, turned that far from the
    // direction it was in when the Remote began.
    let args = ProcessInfo.processInfo.arguments
    if let i = args.firstIndex(of:"--remote-hold"), args.indices.contains(i+1), let degrees = Double(args[i+1]) {
      let half = index < 400 ? 0 : degrees * .pi/360, up = Double.pi/4
      let q = RemoteMotion.multiply([0,0,sin(half),cos(half)],[sin(up),0,0,cos(up)])
      _ = remoteMotion.update(timestamp:t,quaternion:CMQuaternion(x:q[0],y:q[1],z:q[2],w:q[3]),rotationRate:CMRotationRate(),userAcceleration:CMAcceleration())
      return
    }
    let f = Double(index)/400
    let yaw = Double.pi/4*f, pitch = Double.pi/6*f, roll = Double.pi/9*f
    let q = RemoteMotion.multiply([0,0,sin(yaw/2),cos(yaw/2)],
      RemoteMotion.multiply([sin(pitch/2),0,0,cos(pitch/2)],[0,sin(roll/2),0,cos(roll/2)]))
    _ = remoteMotion.update(timestamp:t,quaternion:CMQuaternion(x:q[0],y:q[1],z:q[2],w:q[3]),
      rotationRate:CMRotationRate(x:1.5*sin(f*8),y:2*cos(f*10),z:2.5*sin(f*12)),
      userAcceleration:CMAcceleration(x:0.4*cos(f*9),y:0.6*sin(f*13),z:0.8*cos(f*11)))
  }
  func injectRemoteMotionForTesting(t: Double, orientation q: [Double], gyro: [Double], accel: [Double]) {
    guard q.count == 4, gyro.count == 3, accel.count == 3 else { return }
    _ = remoteMotion.update(timestamp:t/1000,quaternion:CMQuaternion(x:q[0],y:q[1],z:q[2],w:q[3]),
      rotationRate:CMRotationRate(x:gyro[0],y:gyro[1],z:gyro[2]),
      userAcceleration:CMAcceleration(x:accel[0],y:accel[1],z:accel[2]))
    let display = remoteMotion.display
    if let output = display.output { (surface as? RemoteView)?.sample(output,history:display.history) }
  }
  #endif

}

#if DEBUG
// A capture-only control channel. The exported pixels come from the app's own native content
// view, detached from SpringBoard so iPad windowing and system transitions cannot enter them.
// This code and its file-polling channel are absent from Release builds.
extension GameViewController {
  private func startStoreAssetCapture() {
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("StoreAssets", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var lastID = "", busy = false
    Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, !busy,
          let data = try? Data(contentsOf: directory.appendingPathComponent("command.json")),
          let command = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let id = command["id"] as? String, id != lastID else { return }
        lastID = id; busy = true
        @MainActor func finish(_ error: String? = nil) {
          let result: [String: Any] = ["id": id, "error": error ?? "", "playerID": self.session.playerID,
            "content": "native UIView layer; no system framebuffer", "debugOnly": true]
          if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("done.json"), options: .atomic)
          }
          busy = false
        }
        if let link = command["join"] as? String { self.join(link) }
        if let mode = command["mode"] as? String, let value = ControllerMode(rawValue: mode) {
          self.removeGameSurface()
          ControllerMode.saved = value
          self.pad.completeControls = command["complete"] as? Bool ?? true
          self.pad.skinName = (command["skin"] as? String).map { PadTheme.named($0).id } ?? "classic"
          self.showPad()
        }
        if let pose = command["pose"] as? [String: Double] { self.applyPose(pose) }
        if let buttons = command["buttons"] as? [Int] {
          self.pad.showReleased(Array(0..<16))
          self.pad.showPressed(buttons)
          var controls = Controls()
          for i in buttons where controls.buttons.indices.contains(i) { controls.buttons[i] = 1 }
          self.pad.onInput?(controls)
        }
        if command["options"] as? Bool == true { self.options() }
        if command["closeOptions"] as? Bool == true { self.closeSettings() }
        let width = max(320, min(3840, command["width"] as? Int ?? 2868))
        let height = max(320, min(3840, command["height"] as? Int ?? 1320))
        let scale = max(1, min(3, command["scale"] as? Double ?? 3))
        let name = (command["name"] as? String ?? "capture").filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let frames = max(1, min(900, command["frames"] as? Int ?? 1))
        let actions = command["actions"] as? [[String: Any]] ?? []
        let folder = frames > 1 ? directory.appendingPathComponent(name, isDirectory: true) : directory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var frame = 0
        @MainActor func next() {
          for action in actions where action["frame"] as? Int == frame {
            if let buttons = action["buttons"] as? [Int] {
              self.pad.showReleased(Array(0..<16)); self.pad.showPressed(buttons)
              var c = Controls()
              for i in buttons where c.buttons.indices.contains(i) { c.buttons[i] = 1 }
              self.pad.onInput?(c)
            }
            if let pose = action["pose"] as? [String: Double] { self.applyPose(pose) }
          }
          self.view.layoutIfNeeded()
          let original = self.content.frame, parent = self.content.superview
          let index = parent?.subviews.firstIndex(of: self.content) ?? 0
          self.content.removeFromSuperview()
          self.content.frame = CGRect(x: 0, y: 0, width: Double(width) / scale, height: Double(height) / scale)
          for child in self.content.subviews { child.frame = self.content.bounds }
          func layout(_ v: UIView) {
            v.setNeedsLayout(); v.layoutIfNeeded(); v.setNeedsDisplay(); v.layer.displayIfNeeded()
            for child in v.subviews { layout(child) }
          }
          layout(self.content)
          let format = UIGraphicsImageRendererFormat(); format.scale = scale; format.opaque = true
          let image = UIGraphicsImageRenderer(size: self.content.bounds.size, format: format).image { context in
            UIColor.black.setFill(); context.fill(self.content.bounds)
            self.content.layer.render(in: context.cgContext)
          }
          let target = folder.appendingPathComponent(frames > 1 ? String(format: "%05d.png", frame) : name + ".png")
          do { try image.pngData()?.write(to: target, options: .atomic) }
          catch { finish(error.localizedDescription); return }
          self.content.frame = original
          parent?.insertSubview(self.content, at: index)
          self.view.setNeedsLayout()
          frame += 1
          if frame < frames { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30.0) { next() } }
          else { finish() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (command["settle"] as? Double ?? 0.3)) { next() }
      }
    }
  }
}
#endif
