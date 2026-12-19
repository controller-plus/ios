import UIKit

/// How translated words are shown: case changes in the app's language, the pixel face only when
/// it has every letter the language needs, and right-to-left text without mirroring the
/// controller (its keys sit where the hardware has them).
extension L10n {
  /// Whether Silkscreen draws every letter and digit of the current language's catalog. When it
  /// does not (Cyrillic, Greek, CJK, Indic, Arabic, Thai, Vietnamese…), all pixel type uses one
  /// system face instead of mixing pixel and fallback glyphs inside a word.
  static let pixelFaceFits: Bool = {
    if isEnglish { return true }
    guard let face = UIFont(name: "Silkscreen-Regular", size: 12) else { return false }
    let covered = CTFontCopyCharacterSet(face as CTFont) as CharacterSet
    for value in current.values {
      for scalar in value.unicodeScalars where scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
        if !covered.contains(scalar) { return false }
      }
    }
    return true
  }()
  /// Run once at launch, before the first window: right-to-left languages keep the controller's
  /// physical layout (views left to right) while their sentences read right to left; text input
  /// follows the language.
  @MainActor static func prepareInterface() {
    guard isRightToLeft else { return }
    UIView.appearance().semanticContentAttribute = .forceLeftToRight
    UITextField.appearance().semanticContentAttribute = .forceRightToLeft
    UITextView.appearance().semanticContentAttribute = .forceRightToLeft
  }
  /// Where a line of reading text starts: the left edge, or the right in Arabic, Hebrew, Persian
  /// and Urdu. For prose blocks only, never for controller parts.
  static var textStart: NSTextAlignment { isRightToLeft ? .right : .left }
  /// The writing direction for text drawn by hand (`NSString.draw`).
  static var writingDirection: NSWritingDirection { isRightToLeft ? .rightToLeft : .natural }
}

extension String {
  /// Capitals for display, by the app language's rules (Turkish i → İ); English as before.
  var shownUppercased: String { L10n.isEnglish ? uppercased() : uppercased(with: L10n.locale) }
  /// Words for a screen reader from capitals on the glass ("SCAN QR" → "Scan Qr" in English as
  /// before; the app language's rules otherwise).
  var spokenCapitalized: String { L10n.isEnglish ? capitalized : capitalized(with: L10n.locale) }
}
