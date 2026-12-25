import Foundation

/// A phone that remembers no computer and has never been in a game. Whoever holds it has not seen a
/// code yet, so every screen that asks for one says where it is: controller.plus, opened on a computer,
/// shows a game with its QR code. Nothing needs to be installed there.
enum Newcomer {
  static let key = "played-once"
  static var here: Bool { !UserDefaults.standard.bool(forKey: key) && DesktopLink.showsOnScanner }
  /// A game or a computer was ready to play: from now on the short words are enough.
  static func played() {
    if !UserDefaults.standard.bool(forKey: key) { UserDefaults.standard.set(true, forKey: key) }
  }

  /// Under SCAN QR CODE on the controller's own screen.
  static var home: String { tr("Open controller.plus on your computer") }
  /// Over the camera.
  static var scan: String { tr("Open controller.plus on your computer. Point your phone at the QR code on that page.") }
  /// Beside WEBSITE / APP under the camera: the key opens the page that shows where the code is.
  static var sign: String { tr("No QR code? See where to find it.") }
  /// ENTER CODE, and its answer to a code nobody has.
  static var type: String { tr("Open controller.plus on your computer. Type the code under the QR code on that page.") }
  static var notFound: String { tr("Code not found. Open controller.plus on your computer. Use the code under the QR code on that page.") }
  /// The camera's answer to a QR code of something else (S2).
  static var otherCode: String { tr("This is not a Controller+ code. Open controller.plus on your computer and scan the code on that page.") }
}
