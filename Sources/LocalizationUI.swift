import UIKit

/// How translated words are shown: case changes in the app's language, the pixel face only when
/// it has every letter the language needs, and right-to-left text without mirroring the
/// controller (its keys sit where the hardware has them).
extension L10n {
  /// Whether Silkscreen draws every letter and digit of the current language's catalog. When it
  /// does not (Cyrillic, Greek, CJK, Indic, Arabic, Thai, Vietnamese…), all pixel type uses one
  /// system face instead of mixing pixel and fallback glyphs inside a word.
  private static let coverageLock = NSLock()
  private static var coverage: [String: Bool] = [:]
  static var pixelFaceFits: Bool {
    let catalog = current
    coverageLock.lock(); defer { coverageLock.unlock() }
    if let result = coverage[catalog.tag] { return result }
    let result = fits(catalog)
    coverage[catalog.tag] = result
    return result
  }
  private static func fits(_ catalog: Catalog) -> Bool {
    if catalog.tag == "en" { return true }
    guard let face = UIFont(name: "Silkscreen-Regular", size: 12) else { return false }
    let covered = CTFontCopyCharacterSet(face as CTFont) as CharacterSet
    for value in catalog.values {
      for scalar in value.unicodeScalars where scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
        if !covered.contains(scalar) { return false }
      }
    }
    return true
  }
  /// At launch and on an explicit change, right-to-left languages keep the controller's
  /// physical layout (views left to right) while their sentences read right to left; text input
  /// follows the language.
  @MainActor static func prepareInterface() {
    let direction: UISemanticContentAttribute = isRightToLeft ? .forceRightToLeft : .forceLeftToRight
    UIView.appearance().semanticContentAttribute = .forceLeftToRight
    UITextField.appearance().semanticContentAttribute = direction
    UITextView.appearance().semanticContentAttribute = direction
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

/// A searchable list, separate from the controller's left/right menu. Names remain readable
/// in their own script even after an accidental switch to another language.
@MainActor final class LanguagePicker: UITableViewController, UISearchBarDelegate {
  struct Option {
    let tag: String?, name: String, detail: String, keywords: String
    init(_ choice: String?) {
      tag = choice
      let code = choice ?? L10n.load(nil).tag
      name = choice == nil ? tr("Auto") : L10n.nativeName(code)
      let localized = L10n.locale.localizedString(forIdentifier: code) ?? code
      detail = choice == nil ? L10n.nativeName(code) : (localized.caseInsensitiveCompare(name) == .orderedSame ? code : localized)
      keywords = [name, detail, code, Locale(identifier: "en").localizedString(forIdentifier: code) ?? code].joined(separator: " ")
    }
    func matches(_ query: String) -> Bool {
      query.isEmpty || keywords.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")) != nil
    }
  }
  private let options: [Option] = [Option(nil)] + L10n.tags.filter {
    $0 == "en" || L10n.catalogURL($0, in: .main) != nil
  }.map { Option($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  private var shown = [Option]()
  var changed: (() -> Void)?
  override func viewDidLoad() {
    super.viewDidLoad()
    title = tr("Language")
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(close))
    let search = UISearchBar(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 52))
    search.placeholder = tr("Language")
    search.searchTextField.accessibilityIdentifier = "language.search"
    search.autocorrectionType = .no
    search.autocapitalizationType = .none
    search.delegate = self
    tableView.tableHeaderView = search
    tableView.keyboardDismissMode = .onDrag
    tableView.accessibilityIdentifier = "language.list"
    tableView.rowHeight = UITableView.automaticDimension
    tableView.estimatedRowHeight = 60
    shown = options
    if let selected = L10n.choice, let index = shown.firstIndex(where: { $0.tag == selected }) {
      shown.insert(shown.remove(at: index), at: 1)
    }
  }
  @objc private func close() { dismiss(animated: true) }
  func searchBar(_ searchBar: UISearchBar, textDidChange text: String) {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    shown = options.filter { $0.matches(query) }
    tableView.reloadData()
    tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
  }
  func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }
  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { shown.count }
  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "language") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "language")
    let option = shown[indexPath.row]
    var content = cell.defaultContentConfiguration()
    content.text = option.name
    content.textProperties.font = .preferredFont(forTextStyle: .headline)
    content.secondaryText = option.detail
    content.secondaryTextProperties.color = .secondaryLabel
    content.image = option.tag == nil ? UIImage(systemName: "iphone") : nil
    cell.contentConfiguration = content
    cell.accessibilityIdentifier = "language." + (option.tag ?? "auto")
    cell.accessoryType = option.tag == L10n.choice ? .checkmark : .none
    return cell
  }
  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: false)
    let tag = shown[indexPath.row].tag
    guard tag != L10n.choice else { return close() }
    guard L10n.choose(tag) else { return }
    L10n.prepareInterface()
    changed?()
    close()
  }
}
