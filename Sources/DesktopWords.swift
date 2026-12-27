import Foundation

/// The Controller+ desktop app's own words, in the phone's language.
///
/// The desktop app (macOS, Windows and Linux) writes its deck, trackpad and keyboard surfaces,
/// its hints and its built-in deck names and key labels in English. `Localization/desktop-words.json`
/// lists them, generated from the three desktop runtimes, each with the catalog key that holds
/// its translation. A string in a view from the desktop app that is exactly one of them is shown
/// in the phone's language. A template's value is too when it is itself one of them (a built-in
/// preset: "Arrows and Space: ready to play."); any other value (an app's name, a person's own
/// preset) stays as sent. Everything else stays exactly as sent: a game's words, a person's own
/// deck names and labels, and words from a desktop version this list does not know. English
/// shows what was sent.
enum DesktopWords {
  struct List {
    /// The desktop app's word → the catalog key of its translation.
    let words: [String: String]
    let templates: [Template]
    init(words: [String: String], templates: [String: String]) {
      self.words = words
      self.templates = templates.compactMap { Template($0.key, key: $0.value) }.sorted { $0.english < $1.english }
    }
    static let empty = List(words: [:], templates: [:])
    static func parse(_ data: Data) -> List? {
      guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let words = o["words"] as? [String: String], let templates = o["templates"] as? [String: String] else { return nil }
      return List(words: words, templates: templates)
    }
  }
  /// "{0} in front": the literal parts must match exactly; each placeholder takes the rest.
  struct Template {
    let english: String, key: String
    private let pattern: NSRegularExpression, slots: [Int]
    init?(_ english: String, key: String) {
      var regex = "^", slots = [Int](), rest = english[...]
      while let open = rest.range(of: "{") {
        guard let close = rest[open.upperBound...].firstIndex(of: "}"), let n = Int(rest[open.upperBound..<close]) else { return nil }
        regex += NSRegularExpression.escapedPattern(for: String(rest[..<open.lowerBound])) + "(.+?)"
        slots.append(n); rest = rest[rest.index(after: close)...]
      }
      regex += NSRegularExpression.escapedPattern(for: String(rest)) + "$"
      guard !slots.isEmpty, let pattern = try? NSRegularExpression(pattern: regex, options: [.dotMatchesLineSeparators]) else { return nil }
      self.english = english; self.key = key; self.pattern = pattern; self.slots = slots
    }
    /// The values in their placeholder order, when `text` is this template filled in.
    func values(_ text: String) -> [String]? {
      let ns = text as NSString
      guard let m = pattern.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
      var values = [String](repeating: "", count: (slots.max() ?? 0) + 1)
      for (i, slot) in slots.enumerated() { values[slot] = ns.substring(with: m.range(at: i + 1)) }
      return values
    }
  }

  /// The shipped list, read once from the app bundle (empty when missing or broken).
  static let shipped: List = {
    guard let url = Bundle.main.url(forResource: "desktop-words", withExtension: "json", subdirectory: "Localization")
        ?? Bundle.main.url(forResource: "desktop-words", withExtension: "json"),
      let data = try? Data(contentsOf: url) else { return .empty }
    return List.parse(data) ?? .empty
  }()

  private static let numbered: Set<String> = ["Audio {0}", "Games {0}", "Scenes {0}"]
  /// `text` in the catalog's language when it is exactly one of the desktop app's own strings,
  /// else nil. `capitals`: drawn in capitals on a surface, so the language's capitals come now
  /// (Turkish İ) and a template's values keep English ones.
  static func translate(_ text: String, list: List = shipped, catalog: L10n.Catalog = L10n.current, capitals: Bool = false) -> String? {
    guard catalog.tag != "en", !text.isEmpty else { return nil }
    if let own = word(text, list: list, catalog: catalog) { return capitals ? catalog.surfaceCapitals(own) : own }
    for t in list.templates {
      guard let values = t.values(text) else { continue }
      // The desktop app numbers these pages. "Games Only" or "Scenes left" is somebody's own name.
      if numbered.contains(t.english), !values[0].allSatisfy(\.isNumber) { continue }
      guard catalog.text(t.key) != t.key else { return nil }
      // A value that is itself one of the app's words (a built-in preset's name) takes the
      // language with the rest; any other value stays as sent, in English capitals.
      let shown = values.map { value in word(value, list: list, catalog: catalog) ?? (capitals ? value.uppercased() : value) }
      return capitals ? catalog.surfaceCapitals(catalog.format(t.key, shown)) : catalog.format(t.key, shown)
    }
    return nil
  }
  /// The translation of exactly one of the app's words. A key the catalog lacks comes back as
  /// itself, and a translation that is the English word ("Esc") changes nothing: either way the
  /// string is shown as sent.
  private static func word(_ text: String, list: List, catalog: L10n.Catalog) -> String? {
    guard let key = list.words[text] else { return nil }
    let own = catalog.text(key)
    return own == key ? nil : own
  }
  /// A key or mouse name the desktop prints beside a control ("Space", "Arrows", "Mouse · Tap Q",
  /// "2× Space", "Ctrl+C") with each of the app's own words in the language's capitals and every
  /// other part (a letter, a key this list does not know) in English capitals. A caption with none
  /// of the app's words, and every caption in English, stays exactly as sent.
  static func caption(_ text: String, list: List = shipped, catalog: L10n.Catalog = L10n.current) -> String {
    guard catalog.tag != "en", !text.isEmpty else { return text }
    return captionWords(text, list, catalog) ?? text
  }
  private static func captionWords(_ text: String, _ list: List, _ catalog: L10n.Catalog) -> String? {
    if let own = word(text, list: list, catalog: catalog) { return catalog.surfaceCapitals(own) }
    // Each part of "Mouse · Tap Q" on its own, "2× " as it is, "Tap {0}" as a template (its key in
    // the language when it is one of the words), then each key of "Ctrl+C". Nothing changes
    // unless a part does.
    if let joined = captionParts(text, " · ", list, catalog) { return joined.isEmpty ? nil : joined }
    if text.hasPrefix("2× ") { return captionWords(String(text.dropFirst(3)), list, catalog).map { "2× " + $0 } }
    for t in list.templates {
      guard let values = t.values(text) else { continue }
      guard catalog.text(t.key) != t.key else { return nil }
      return catalog.surfaceCapitals(catalog.format(t.key, values.map { captionWords($0, list, catalog) ?? $0.uppercased() }))
    }
    if let joined = captionParts(text, "+", list, catalog) { return joined.isEmpty ? nil : joined }
    return nil
  }
  /// nil when `text` has no such parts, "" when none of its parts changes.
  private static func captionParts(_ text: String, _ join: String, _ list: List, _ catalog: L10n.Catalog) -> String? {
    let parts = text.components(separatedBy: join)
    guard parts.count > 1, !parts.contains(where: \.isEmpty) else { return nil }
    let shown = parts.map { captionWords($0, list, catalog) }
    guard shown.contains(where: { $0 != nil }) else { return "" }
    return zip(parts, shown).map { $1 ?? $0.uppercased() }.joined(separator: join)
  }
  /// The words a phone shows for a moment when the desktop switched its preset for a game: the
  /// built-in preset's name in the language, the game's name as sent ("Rocket League · Retro").
  static func modeName(_ text: String, list: List = shipped, catalog: L10n.Catalog = L10n.current) -> String? {
    guard catalog.tag != "en" else { return nil }
    if let own = word(text, list: list, catalog: catalog) { return own }
    guard let cut = text.range(of: " · ", options: .backwards), let own = word(String(text[cut.upperBound...]), list: list, catalog: catalog) else { return nil }
    return String(text[..<cut.upperBound]) + own
  }

  struct Localized { let view: [String: Any]; let ownHint: Bool }
  /// A view from the desktop app with its own words in the phone's language: the surface's
  /// LCD lines, key labels, badges and meter, the captions beside the controller's controls, the
  /// view's title, its mode name and its hint (`ownHint`: the hint is now the app's words, in the
  /// language's capitals). A view from a game is returned as it is.
  static func localized(_ view: [String: Any], list: List = shipped, catalog: L10n.Catalog = L10n.current) -> Localized {
    guard catalog.tag != "en", view["desktop"] as? Bool == true || view["kind"] as? String == "desktop" else { return Localized(view: view, ownHint: false) }
    var next = view, ownHint = false
    if let title = view["title"] as? String, let own = translate(title, list: list, catalog: catalog) { next["title"] = own }
    if let hint = view["hint"] as? String, let own = translate(hint, list: list, catalog: catalog) { next["hint"] = own; ownHint = true }
    if let mode = view["modeName"] as? String, let own = modeName(mode, list: list, catalog: catalog) { next["modeName"] = own }
    if let surface = view["surface"] as? [String: Any] { next["surface"] = surfaceWords(surface, list, catalog) }
    if let captions = view["captions"] as? [String: String] { next["captions"] = captions.mapValues { caption($0, list: list, catalog: catalog) } }
    return Localized(view: next, ownHint: ownHint)
  }
  /// The fields a surface draws as words. Ids, events and payloads are never words.
  private static let drawn: Set<String> = ["title", "text", "sub", "label", "badge"]
  private static func surfaceWords(_ value: Any, _ list: List, _ catalog: L10n.Catalog) -> Any {
    if let array = value as? [Any] { return array.map { surfaceWords($0, list, catalog) } }
    guard var d = value as? [String: Any] else { return value }
    for (key, v) in d where key != "payload" {
      if drawn.contains(key), let s = v as? String { d[key] = translate(s, list: list, catalog: catalog, capitals: true) ?? s }
      else if v is [String: Any] || v is [Any] { d[key] = surfaceWords(v, list, catalog) }
    }
    return d
  }
}
