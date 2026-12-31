import AVFoundation
import UIKit

/// Full-screen QR viewfinder: dimmed camera, breathing corner brackets, a sweep line, an LCD
/// prompt and a success snap. Landscape-aware through AVCaptureDevice.RotationCoordinator.
final class QRScanner: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
  var onScan: ((String) -> Void)?
  var onIssue: ((String) -> Void)?
  var onReport: (() -> Void)?
  /// A join link found by the code typed under ENTER CODE: handled exactly as a scanned one.
  var onCode: ((String) -> Void)?
  private let camera = AVCaptureSession(), queue = DispatchQueue(label: "Controller+.camera")
  private let screen = LCDScreen(), issue = LCDScreen(), shade = CAShapeLayer(), brackets = CAShapeLayer(), sweep = CAGradientLayer()
  private lazy var close = KeyButton("", symbol: "arrow.uturn.backward", style: .dark) { [weak self] in self?.dismiss(animated: true) }
  /// Typing the code shown under the computer's QR, for a phone without a working camera or a
  /// person who would rather type it.
  private(set) lazy var codeKey = KeyButton(tr("ENTER CODE"), style: .dark) { [weak self] in self?.enterCode() }
  private var preview: AVCaptureVideoPreviewLayer?, scanned = false
  /// The code in view that is not ours, already refused.
  private var refused: String?
  private lazy var settingsKey = KeyButton(tr("OPEN SETTINGS"), style: .dark) {
    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
  }
  private lazy var reportKey = KeyButton(tr("REPORT A PROBLEM"), style: .dark) { [weak self] in self?.dismiss(animated:true) { [weak self] in self?.onReport?() } }
  /// While no computer is saved: the website and its link, beside the camera window.
  var showsDesktopApp = false
  private let desktopLine = InsetLCD()
  /// WEBSITE / APP: the way to a computer, drawn, over the camera. Its SCAN QR and CLOSE lead back here.
  var onWebsite: (() -> Void)?
  private lazy var websiteKey = KeyButton(DesktopLink.key, style: .teal) { [weak self] in self?.onWebsite?() }
  private lazy var shareKey: KeyButton = KeyButton(DesktopLink.shareKey, style: .dark) { [weak self] in
    guard let self else { return }; DesktopLink.share(surface: "scanner", from: self.shareKey)
  }
  private var rotation: AVCaptureDevice.RotationCoordinator?, rotationWatch: NSKeyValueObservation?
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { Orientation.mask(for: traitCollection) }
  override var prefersStatusBarHidden: Bool { true }
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    shade.fillRule = .evenOdd
    shade.fillColor = UIColor.black.withAlphaComponent(0.62).cgColor
    brackets.strokeColor = Theme.lcdText.cgColor
    brackets.fillColor = UIColor.clear.cgColor
    brackets.lineWidth = 5
    brackets.lineCap = .round
    brackets.lineJoin = .round
    brackets.shadowColor = Theme.lcdText.cgColor
    brackets.shadowOpacity = 0.9
    brackets.shadowRadius = 8
    brackets.shadowOffset = .zero
    sweep.colors = [Theme.lcdText.withAlphaComponent(0).cgColor, Theme.lcdText.withAlphaComponent(0.85).cgColor, Theme.lcdText.withAlphaComponent(0).cgColor]
    sweep.startPoint = CGPoint(x: 0, y: 0.5)
    sweep.endPoint = CGPoint(x: 1, y: 0.5)
    for l in [shade, brackets, sweep] { view.layer.addSublayer(l) }
    screen.style = LCDScreen.Style(back: Theme.lcd, ink: Theme.lcdText, glow: true)
    screen.say(Newcomer.here ? Newcomer.scan : tr("POINT THE CAMERA AT THE CODE ON YOUR COMPUTER OR GAME"), seconds: .infinity)
    codeKey.isHidden = onCode == nil
    codeKey.accessibilityIdentifier = "scanner-enter-code"; codeKey.accessibilityLabel = tr("Enter code")
    settingsKey.isHidden = true
    reportKey.isHidden = onReport == nil
    issue.isHidden = true
    desktopLine.style = LCDScreen.Style(back: Theme.lcd, ink: Theme.lcdText, glow: true)
    desktopLine.text = DesktopLink.scannerLine.shownUppercased.keepingLastWordsTogether; desktopLine.textSize = 11; desktopLine.fitsText = true
    desktopLine.isAccessibilityElement = true; desktopLine.accessibilityLabel = DesktopLink.scannerLine
    for (key, id, label) in [(websiteKey, "scanner-website-app", tr("Website and app")), (shareKey, "scanner-share-link", tr("Share the app link"))] {
      key.title.font = Theme.pixel(10, bold: true); key.titleInset = 5; key.fitsTitleInk = true
      key.accessibilityIdentifier = id; key.accessibilityLabel = label; key.isHidden = !showsDesktopApp
    }
    desktopLine.isHidden = !showsDesktopApp
    for v in [screen, issue, close, codeKey, settingsKey, reportKey, desktopLine, websiteKey, shareKey] as [UIView] { view.addSubview(v) }
    close.accessibilityLabel = tr("Close scanner")
    Task {
      let allowed = await AVCaptureDevice.requestAccess(for: .video)
      if allowed { configure() } else {
        onIssue?("S1")
        settingsKey.isHidden = false
        unavailable("S1 · " + tr("CAMERA IS OFF. ALLOW CAMERA IN SETTINGS, OR ENTER THE CODE UNDER THE QR."))
      }
    }
  }
  /// ENTER CODE opens the code's LCD over the camera. BACK returns here; a found link closes both
  /// and goes where scanned links go.
  func enterCode() {
    guard presentedViewController == nil, !scanned, onCode != nil else { return }
    let entry = JoinCodeController()
    entry.onJoin = { [weak self] link in
      guard let self else { return }
      scanned = true
      let found = onCode
      (presentingViewController ?? self).dismiss(animated: true) { found?(link) }
    }
    entry.modalPresentationStyle = .fullScreen
    present(entry, animated: true)
  }
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    // Back from the code's LCD: the camera looks again.
    guard preview != nil, !scanned else { return }
    let session = camera
    queue.async { if !session.isRunning { session.startRunning() } }
  }
  /// Where every part goes on this screen: the phone's layout, scaled up on a bigger screen.
  private var layout: ScannerLayout {
    let safe = view.safeAreaInsets
    return ScannerLayout(size: view.bounds.size, safe: .init(top: safe.top, left: safe.left, bottom: safe.bottom, right: safe.right),
                         desktop: showsDesktopApp, settingsShown: !settingsKey.isHidden)
  }
  /// The factor the parts are drawn at; they are built at 1, the phone's.
  private var drawnScale: CGFloat = 1
  /// A bigger screen draws every part `k` times larger: type, corners, key travel, lines and glow.
  private func rescale(_ k: CGFloat) {
    drawnScale = k
    brackets.lineWidth = 5 * k; brackets.shadowRadius = 8 * k
    screen.scale = k; issue.scale = k
    desktopLine.scale = k; desktopLine.textSize = 11 * k
    close.scale = k; close.travel = 3 * k
    for key in [codeKey, settingsKey, reportKey] {
      key.scale = k; key.travel = 3 * k; key.titleInset = 10 * k; key.title.font = Theme.pixel(15 * k, bold: true)
    }
    for key in [websiteKey, shareKey] {
      key.scale = k; key.travel = 3 * k
      key.title.font = Theme.pixel(10 * k, bold: true); key.titleInset = 5 * k; key.fitsTitleInk = true
    }
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let b = view.bounds, l = layout, k = l.scale, win = l.window
    if k != drawnScale { rescale(k) }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    preview?.frame = b
    shade.frame = b
    let hole = UIBezierPath(rect: b)
    hole.append(UIBezierPath(roundedRect: win, cornerRadius: 26 * k))
    shade.path = hole.cgPath
    let corner = win.width * 0.18, path = UIBezierPath()
    for (p, dx, dy) in [(CGPoint(x: win.minX, y: win.minY), 1.0, 1.0), (CGPoint(x: win.maxX, y: win.minY), -1.0, 1.0),
                        (CGPoint(x: win.minX, y: win.maxY), 1.0, -1.0), (CGPoint(x: win.maxX, y: win.maxY), -1.0, -1.0)] {
      path.move(to: CGPoint(x: p.x, y: p.y + dy * corner))
      path.addLine(to: CGPoint(x: p.x, y: p.y + dy * 12 * k))
      path.addQuadCurve(to: CGPoint(x: p.x + dx * 12 * k, y: p.y), controlPoint: p)
      path.addLine(to: CGPoint(x: p.x + dx * corner, y: p.y))
    }
    brackets.bounds = win
    brackets.position = CGPoint(x: win.midX, y: win.midY)
    brackets.path = path.cgPath
    sweep.frame = CGRect(x: win.minX + 14 * k, y: win.minY + 10 * k, width: win.width - 28 * k, height: 3 * k)
    CATransaction.commit()
    // Landscape: the NO COMPUTER YET? module beside the camera window; upright: under it, above
    // the bottom keys. Its keys: WEBSITE / APP, with the smaller SHARE right beside it.
    issue.frame = l.issue; screen.frame = l.screen; close.frame = l.close
    codeKey.frame = l.code; reportKey.frame = l.report; settingsKey.frame = l.settings
    desktopLine.frame = l.desktopLine; websiteKey.frame = l.website; shareKey.frame = l.share
    animate(win, k)
  }
  private func animate(_ win: CGRect, _ k: CGFloat) {
    brackets.removeAllAnimations()
    sweep.removeAllAnimations()
    guard !scanned, !UIAccessibility.isReduceMotionEnabled else { return }
    let breathe = CABasicAnimation(keyPath: "transform.scale")
    breathe.fromValue = 1
    breathe.toValue = 1.035
    breathe.autoreverses = true
    breathe.duration = 1.1
    breathe.repeatCount = .infinity
    breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    brackets.keep(breathe, forKey: "breathe")
    let run = CABasicAnimation(keyPath: "position.y")
    run.fromValue = win.minY + 12 * k
    run.toValue = win.maxY - 12 * k
    run.duration = 1.8
    run.autoreverses = true
    run.repeatCount = .infinity
    run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    sweep.keep(run, forKey: "sweep")
  }
  private func unavailable(_ text: String) {
    issue.isHidden = false
    issue.say(text, seconds: .infinity)
    codeKey.isHidden = onCode == nil
    reportKey.isHidden = onReport == nil
    view.setNeedsLayout()
    sweep.isHidden = true
    brackets.strokeColor = Theme.lcdDim.cgColor
  }
  private func configure() {
    guard
      let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
      let input = try? AVCaptureDeviceInput(device: device), camera.canAddInput(input)
    else {
      onIssue?("S4")
      return unavailable("S4 · " + tr("Camera scanning is not available here. Enter the code under the QR instead."))
    }
    camera.addInput(input)
    let output = AVCaptureMetadataOutput()
    guard camera.canAddOutput(output) else {
      onIssue?("S4")
      return unavailable("S4 · " + tr("Camera scanning could not start. Enter the code under the QR instead."))
    }
    camera.addOutput(output)
    output.setMetadataObjectsDelegate(self, queue: .main)
    output.metadataObjectTypes = [.qr]
    let layer = AVCaptureVideoPreviewLayer(session: camera)
    layer.videoGravity = .resizeAspectFill
    layer.frame = view.bounds
    view.layer.insertSublayer(layer, at: 0)
    preview = layer
    let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
    rotation = coordinator
    layer.connection?.videoRotationAngle = coordinator.videoRotationAngleForHorizonLevelPreview
    rotationWatch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak layer] c, _ in
      let angle = c.videoRotationAngleForHorizonLevelPreview
      DispatchQueue.main.async { layer?.connection?.videoRotationAngle = angle }
    }
    let session = camera
    queue.async { session.startRunning() }
  }
  /// The code to act on when several are in view: one of ours, wherever the camera lists it.
  static func chosen(_ codes: [String]) -> String? { codes.first { (try? Pairing($0)) != nil } ?? codes.first }
  func metadataOutput(
    _ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
    from connection: AVCaptureConnection
  ) {
    guard !scanned, presentedViewController == nil,
      let code = Self.chosen(metadataObjects.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue })
    else { return }
    do {
      let pairing = try Pairing(code)
      scanned = true
      let session = camera
      queue.async { session.stopRunning() }
      Theme.success()
      // The game's or computer's own name, else the computer's address (from `local` on a /j
      // link), by the name rule (L10n.Catalog.nameIsTheLanguages).
      let found = (JoinLink.name(in: code, limit: 64) ?? URL(string:pairing.origin)?.host).map { String($0.prefix(64)) }
      screen.say(found ?? tr("CODE FOUND"), seconds: .infinity, names: found.map { [$0] } ?? [])
      screen.flash()
      sweep.isHidden = true
      brackets.removeAllAnimations()
      brackets.strokeColor = UIColor.white.cgColor
      let snap = CABasicAnimation(keyPath: "transform.scale")
      snap.fromValue = 1.12
      snap.toValue = 1
      snap.duration = 0.25
      brackets.add(snap, forKey: "snap")
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
        self?.dismiss(animated: true) { [weak self] in self?.onScan?(code) }
      }
    } catch {
      // The camera reports what it sees many times a second: one warning for each code.
      guard code != refused else { return }
      refused = code
      screen.say("S2 · " + (Newcomer.here ? Newcomer.otherCode : tr("Not a Controller+ code. Scan the code on your game or computer screen.")), seconds: .infinity)
      onIssue?("S2")
      reportKey.isHidden = onReport == nil
      Theme.warning()
    }
  }
  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    let session = camera
    queue.async { session.stopRunning() }
  }
}

/// Phones are landscape-only; tablets and large screens follow a setting (default landscape).
enum Orientation {
  static var followsDevice: Bool {
    get { UserDefaults.standard.string(forKey: "orientation") == "device" }
    set { UserDefaults.standard.set(newValue ? "device" : "landscape", forKey: "orientation") }
  }
  static func largeScreen(_ traits: UITraitCollection) -> Bool {
    traits.userInterfaceIdiom == .pad || (traits.horizontalSizeClass == .regular && traits.verticalSizeClass == .regular)
  }
  static func initialMask(for traits: UITraitCollection, device: UIDeviceOrientation) -> UIInterfaceOrientationMask {
    if ControllerMode.saved == .remote, !largeScreen(traits) {
      return device.isLandscape ? .landscape : .portrait
    }
    return mask(for: traits)
  }
  static func mask(for traits: UITraitCollection) -> UIInterfaceOrientationMask {
    if ControllerMode.saved == .remote { return largeScreen(traits) ? .all : .allButUpsideDown }
    return largeScreen(traits) && followsDevice ? .all : .landscape
  }
}
