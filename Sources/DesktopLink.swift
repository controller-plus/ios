import UIKit

/// controller.plus from the phone: a teal WEBSITE / APP key that opens the website, and a SHARE
/// key beside it that sends the link. In every settings console, and on the scanner while this
/// phone has no saved computer.
enum DesktopLink {
  static var key: String { tr("WEBSITE / APP") }
  static var shareKey: String { tr("SHARE") }
  /// Beside the keys on the scanner: where a code is for somebody who has never played, the free app
  /// for everybody else.
  static var scannerLine: String { Newcomer.here ? Newcomer.sign : tr("For all your other games: the free app for Mac, Windows and Linux.") }
  static var shareText: String { tr("Turn your phone into a gamepad: get the free Controller+ desktop app at {0}", "https://controller.plus/?ref=app-share") }
  static let openURL = URL(string: "https://controller.plus/?ref=app-open")!
  /// Its own colour: no other key is teal (the face buttons are red, yellow, blue and green).
  static let teal = UIColor.hex("#18B4C8")

  /// What the keys do; tests replace them. Events go through the app's own usage reporting,
  /// which records nothing while Usage data is off.
  @MainActor static var opener: (URL) -> Void = { UIApplication.shared.open($0) }
  @MainActor static var sharer: (String, UIView) -> Void = { text, source in presentShare(text, from: source) }
  @MainActor static var track: (String, [String: Any]) -> Void = { Analytics.shared.track($0, $1) }

  /// The scanner offers the website while this phone has no saved computer.
  static var showsOnScanner: Bool {
    #if DEBUG
    let args = ProcessInfo.processInfo.arguments
    if let i = args.firstIndex(of: "--saved-computers"), args.indices.contains(i + 1), let count = Int(args[i + 1]) { return count == 0 }
    #endif
    return ComputerStore.all().isEmpty
  }
  /// WEBSITE / APP: straight to controller.plus in the browser.
  @MainActor static func open(surface: String) {
    track("desktop_link_open", ["surface": surface])
    VisitLog.shared.leaves(for: "site")
    opener(openURL)
  }
  /// SHARE: the system share sheet with the link's sentence.
  @MainActor static func share(surface: String, from source: UIView) {
    track("desktop_link_share", ["surface": surface])
    sharer(shareText, source)
  }
  @MainActor static func presentShare(_ text: String, from source: UIView) {
    let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = source
    sheet.popoverPresentationController?.sourceRect = source.bounds
    var top = source.window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    top?.present(sheet, animated: true)
  }

  #if DEBUG
  /// UI tests: record what the keys would open or share in an element they can read, instead of
  /// leaving the app (--record-desktop-link).
  @MainActor static func recordForUITests() {
    guard ProcessInfo.processInfo.arguments.contains("--record-desktop-link") else { return }
    opener = { record("opened: " + $0.absoluteString) }
    sharer = { text, _ in record("shared: " + text) }
  }
  @MainActor private static func record(_ what: String) {
    guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow) else { return }
    let mark = window.viewWithTag(0x5EC0) ?? {
      let v = UIView(frame: CGRect(x: 0, y: 0, width: 2, height: 2)); v.tag = 0x5EC0; v.alpha = 0.02
      v.isAccessibilityElement = true; v.accessibilityIdentifier = "desktop-link-record"; window.addSubview(v); return v
    }()
    mark.accessibilityValue = what; window.bringSubviewToFront(mark)
  }
  #endif
}
