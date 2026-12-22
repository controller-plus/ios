import UIKit

@main @MainActor final class AppDelegate: UIResponder, UIApplicationDelegate {
  override init() {
    // Launch time is measured from here to the first display refresh.
    AppPerformance.launchStart = CACurrentMediaTime()
    super.init()
  }
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    L10n.prepareInterface()
    Analytics.language = { L10n.tag }
    // Relays come from controller.plus's directory; fetch it when the saved copy is too old.
    RelayDirectory.shared.refreshIfStale()
    return true
  }
  // UIKit asks this before the first window is laid out, including on a locked phone.
  func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
    Orientation.mask(for: window?.traitCollection ?? UITraitCollection(userInterfaceIdiom: UIDevice.current.userInterfaceIdiom))
  }
  func application(
    _ application: UIApplication, configurationForConnecting session: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    let c = UISceneConfiguration(name: "Default", sessionRole: session.role)
    c.delegateClass = SceneDelegate.self
    return c
  }
}
/// Observe contact only. All events still go to UIKit unchanged.
@MainActor private final class ControllerWindow: UIWindow {
  override func sendEvent(_ event: UIEvent) {
    if event.type == .touches, let touches = event.allTouches,
       let controller = rootViewController as? GameViewController {
      if touches.contains(where: { $0.phase == .began }) { controller.controllerTouchBegan() }
      if touches.contains(where: { $0.phase == .ended || $0.phase == .cancelled }),
         !touches.contains(where: { $0.phase == .began || $0.phase == .moved || $0.phase == .stationary }) {
        controller.controllerTouchEnded()
      }
    }
    super.sendEvent(event)
  }
}

@MainActor final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  // The launch snapshot is landscape on phones. Once there is a scene, the
  // saved Remote and a tablet's Follow device setting can still use portrait.
  @available(iOS 27.0, *)
  func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
    Orientation.mask(for: windowScene.traitCollection)
  }
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions
  ) {
    guard let scene = scene as? UIWindowScene else { return }
    let window = ControllerWindow(windowScene: scene)
    let controller = GameViewController()
    window.backgroundColor = .black
    window.rootViewController = controller
    self.window = window
    window.makeKeyAndVisible()
    controller.prepareFirstLayout(in: scene)
    // Opened by a link while the app was not running.
    if !open(options.userActivities), let url = options.urlContexts.first?.url,
      let link = JoinLink.invitation(url.absoluteString), let incoming = URL(string: link) {
      controller.openLink(incoming)
    }
    #if DEBUG
    openLinkForUITests()
    #endif
  }
  func sceneWillEnterForeground(_ scene: UIScene) { RelayDirectory.shared.refreshIfStale() }
  /// Opened by a link while the app was running or in the background.
  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) { open([userActivity]) }
  /// A link the phone hands to the app. The camera scanned a computer or game code,
  /// or someone tapped a shared link. It joins exactly as a code scanned in the app does.
  /// Anything else the system hands over is ignored.
  @discardableResult func open(_ activities: Set<NSUserActivity>) -> Bool {
    guard let url = activities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb && $0.webpageURL != nil })?.webpageURL,
      let controller = window?.rootViewController as? GameViewController
    else { return false }
    guard let link = JoinLink.invitation(url.absoluteString), let incoming = URL(string: link) else { return false }
    controller.openLink(incoming)
    return true
  }
  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if let url = contexts.first?.url, let link = JoinLink.invitation(url.absoluteString), let incoming = URL(string: link) {
      (window?.rootViewController as? GameViewController)?.openLink(incoming)
    }
  }
  #if DEBUG
  /// UI tests: --open-link <url> hands the link over the way the system hands over a universal
  /// link: at launch, or with --open-link-delay <seconds> while the app is open.
  private func openLinkForUITests() {
    let args = ProcessInfo.processInfo.arguments
    guard let i = args.firstIndex(of: "--open-link"), args.indices.contains(i + 1), let url = URL(string: args[i + 1]),
      ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    else { return }
    let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
    activity.webpageURL = url
    guard let d = args.firstIndex(of: "--open-link-delay"), args.indices.contains(d + 1), let seconds = Double(args[d + 1]) else {
      open([activity])
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      guard let self, let scene = window?.windowScene else { return }
      self.scene(scene, continue: activity)
    }
  }
  #endif
}
