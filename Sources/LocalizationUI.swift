import UIKit

/// How translated words are shown: case changes in the app's language, the pixel face only when
/// it has every letter the language needs, and right-to-left text without mirroring the
/// controller (its keys sit where the hardware has them).
extension L10n {
  /// Both bundled LCD weights cover every shipped catalog, including the combining
  /// signs in them. Preserve a readable fallback for new translations on older builds.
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
    guard let regular = UIFont(name: "Silkscreen-Regular", size: 12),
          let bold = UIFont(name: "Silkscreen-Bold", size: 12) else { return false }
    let covered = (CTFontCopyCharacterSet(regular as CTFont) as CharacterSet)
      .intersection(CTFontCopyCharacterSet(bold as CTFont) as CharacterSet)
    for value in catalog.values {
      for scalar in value.unicodeScalars {
        let properties = scalar.properties
        if properties.isVariationSelector { continue }
        if properties.isAlphabetic || properties.numericType != nil ||
            properties.generalCategory == .nonspacingMark || properties.generalCategory == .spacingMark {
          if !covered.contains(scalar) { return false }
        }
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

extension L10n {
  /// English names shown in capitals untranslated: the finishes and effects the app names in
  /// English everywhere, and the names this language's translations keep (Windows, Wi-Fi). Only
  /// those whose capitals differ from English ones (in Turkish, the names with an i).
  /// Kept per language, as the app's language can change while it runs (`L10n.choose`).
  static var englishNames: [String] {
    let catalog = current
    guard catalog.tag != "en" else { return [] }
    namesLock.lock(); defer { namesLock.unlock() }
    if let names = namesByTag[catalog.tag] { return names }
    let names = Set(catalog.keptNames).union(PadTheme.all.map(\.name)).union(ControllerLook.effectIDs.map(\.capitalized))
      .filter { $0.uppercased(with: catalog.locale) != $0.uppercased() }.sorted()
    namesByTag[catalog.tag] = names
    return names
  }
  private static let namesLock = NSLock()
  private static var namesByTag: [String: [String]] = [:]
  /// Whether the language writes the capital of i as İ (Turkish, Azerbaijani). Silkscreen draws
  /// small letters as capitals with a dotless i, which is right for English and for text a game
  /// or computer sends; the app's own words get the dot (capitals, or the font's Turkish forms).
  static var dotsSmallI: Bool { let catalog = current; return catalog.tag != "en" && "i".uppercased(with: catalog.locale) == "İ" }
  /// Asks the font for the language's own letter forms ('locl'): Turkish Silkscreen then dots
  /// its small i.
  static let languageKey = NSAttributedString.Key(kCTLanguageAttributeName as String)
  /// A pixel-face page: the app's own words, `own`, in the language's letter forms except the
  /// English names and addresses in them, then `english` (a support log, report diagnostics) as
  /// written. The string itself is unchanged, so what is copied or mailed is what was written.
  static func pixelPage(_ own: String, english: String = "", attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
    pixelPage([(own, true), (english, false)], attributes: attributes)
  }
  /// The same for a page that alternates the app's words with English as written (a label, then
  /// a diagnostic value).
  static func pixelPage(_ parts: [(text: String, own: Bool)], attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
    let page = NSMutableAttributedString(string: parts.map(\.text).joined(), attributes: attributes)
    guard dotsSmallI, pixelFaceFits else { return page }
    var at = 0
    for part in parts {
      if part.own {
        for run in ownLetterRuns(part.text, names: englishNames) {
          let r = NSRange(run, in: part.text)
          page.addAttribute(languageKey, value: tag, range: NSRange(location: at + r.location, length: r.length))
        }
      }
      at += (part.text as NSString).length
    }
    return page
  }
  /// A computer's, game's or other player's name alone in capitals, by the name rule
  /// (`Catalog.nameIsTheLanguages`): in Turkish "Mini PC" reads MINI PC, and "Kaan adlı kişinin
  /// MacBook Pro'su" KAAN ADLI KİŞİNİN MACBOOK PRO'SU.
  static func nameCapitals(_ name: String) -> String { current.nameCapitals(name, keeping: englishNames) }
  /// `text` in parts for a page, with each of `names` in it by the name rule (`Catalog.parts`).
  static func parts(_ text: String, own: Bool, names: [String]) -> [Part] { current.parts(text, own: own, names: names) }
  /// A name on a game surface, which paints in English capitals (`Catalog.surfaceName`).
  static func surfaceName(_ name: String) -> String { current.surfaceName(name, keeping: englishNames) }
  /// The player's own name as a part of a page: the phone's language (`Catalog.playerPart`).
  static func playerPart(_ name: String) -> Part { current.playerPart(name) }
  /// The player's own name alone in capitals: "Elif" reads ELİF in Turkish (`Catalog.playerPart`).
  static func playerCapitals(_ name: String) -> String { current.playerCapitals(name, keeping: englishNames) }
  /// Typed text in the app language's capitals: şiir reads ŞİİR in Turkish (`Catalog.typedCapitals`).
  static func typedCapitals(_ text: String) -> String { current.typedCapitals(text) }
}

extension String {
  /// Capitals for display, by the app language's rules (Turkish i → İ), with English names and
  /// web addresses in English capitals (CLASSIC, WINDOWS'TA); English as before.
  var shownUppercased: String { L10n.isEnglish ? uppercased() : L10n.capitals(self, locale: L10n.locale, keeping: L10n.englishNames) }
  /// The same for the app's line with names in it (a computer's, a game's, another player's):
  /// each name by the name rule, so Turkish "Forgot {0}" with Mini PC reads UNUTULDU: MINI PC.
  func shownUppercased(naming names: [String]) -> String {
    names.isEmpty || L10n.isEnglish ? shownUppercased : L10n.current.ownCapitals(self, naming: names, keeping: L10n.englishNames)
  }
  /// The app's own sentences for pixel type. In Turkish and Azerbaijani they reach Silkscreen in
  /// capitals, where İ and I are told apart and English names keep English capitals; elsewhere
  /// unchanged. Never for text a game or computer sends: that keeps English capitals.
  var pixelShown: String { L10n.dotsSmallI && L10n.pixelFaceFits ? shownUppercased : self }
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
