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
@MainActor final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions
  ) {
    guard let scene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: scene)
    let controller = GameViewController()
    window.backgroundColor = .black
    window.rootViewController = controller
    window.makeKeyAndVisible()
    self.window = window
    if let url = options.userActivities.first?.webpageURL { controller.join(url.absoluteString) }
  }
  func sceneWillEnterForeground(_ scene: UIScene) { RelayDirectory.shared.refreshIfStale() }
  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    if let url = userActivity.webpageURL {
      (window?.rootViewController as? GameViewController)?.join(url.absoluteString)
    }
  }
  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    if let url = contexts.first?.url {
      (window?.rootViewController as? GameViewController)?.join(url.absoluteString)
    }
  }
}
