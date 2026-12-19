import Foundation

/// The app's words in the reader's language.
///
/// Every source-owned piece of UI text goes through `tr("English words")`, written with its
/// English literal at the call site, so the English is the key and the fallback. Catalogs are
/// flat UTF-8 JSON dictionaries (English → translation) in the app bundle, one per language:
/// `Localization/cp-<tag>.json` (or `cp-<tag>.json` at the bundle root when the build flattens
/// folders). English needs none.
///
/// Parameterized messages use `{0}`, `{1}` placeholders: `tr("Next {0}", page)`. The values are
/// put in after the template is chosen, and never searched or rewritten; a translated template
/// whose placeholders differ from the English one is ignored for the English template.
///
/// The language is the first of the person's preferred languages (the per-app language in
/// Settings comes first) that has a catalog, after regional matching (`supportedTag`), else
/// English. A choice in the app takes precedence until the player returns to Auto.
///
/// Never pass protocol keys or values, stored preferences, identifiers, analytics, logs,
/// diagnostics, key legends (A, B, L1), brand, skin, device or game names, room codes, prices,
/// user content or a game's own strings through `tr`.
enum L10n {
  /// The languages a catalog may exist for, in the shared contract's tags (`en` needs no file).
  static let tags = [
    "en", "af", "ar", "az", "bg", "bn", "ca", "cs", "da", "de", "el", "es", "es-419", "et", "fa",
    "fi", "fil", "fr", "fr-CA", "gu", "he", "hi", "hr", "hu", "id", "it", "ja", "kk", "kn", "ko",
    "lt", "lv", "ml", "mr", "ms", "nb", "ne", "nl", "or", "pa", "pl", "pt-BR", "pt-PT", "ro", "ru",
    "sk", "sl", "sr", "sv", "sw", "ta", "te", "th", "tr", "uk", "ur", "uz", "vi", "zh-Hans",
    "zh-Hant", "zh-Hant-HK",
  ]
  static let rightToLeft: Set<String> = ["ar", "fa", "he", "ur"]

  /// A BCP 47 or Apple locale identifier taken apart: "zh-Hant-HK", "es_419", "pt-BR@rg=ptzzzz".
  struct Parts: Equatable {
    var language: String, script: String?, region: String?
    init(_ identifier: String) {
      let core = identifier.split(separator: "@").first.map(String.init) ?? identifier
      var language = "", script: String?, region: String?
      for (i, raw) in core.split(whereSeparator: { $0 == "-" || $0 == "_" }).enumerated() {
        let part = String(raw)
        if i == 0 { language = part.lowercased(); continue }
        // An extension ("-u-…", "-x-…") ends the parts that choose a language.
        if part.count == 1 { break }
        if script == nil, region == nil, part.count == 4, part.allSatisfy(\.isLetter) {
          script = part.prefix(1).uppercased() + part.dropFirst().lowercased()
        } else if region == nil, (part.count == 2 && part.allSatisfy(\.isLetter)) || (part.count == 3 && part.allSatisfy(\.isNumber)) {
          region = part.uppercased()
        }
      }
      self.language = language; self.script = script; self.region = region
    }
  }

  /// The catalogs one preferred language may use, best first: its own, then a sibling of the
  /// same language and script (Hong Kong Chinese reads Taiwan's; a Portuguese reader prefers
  /// either Portuguese to English). Empty when no catalog speaks the language.
  static func candidates(for identifier: String) -> [String] {
    let p = Parts(identifier)
    switch p.language {
    case "en": return ["en"]
    case "zh":
      let traditional = p.script == "Hant" || (p.script == nil && ["TW", "HK", "MO"].contains(p.region ?? ""))
      guard traditional else { return ["zh-Hans"] }
      return ["HK", "MO"].contains(p.region ?? "") ? ["zh-Hant-HK", "zh-Hant"] : ["zh-Hant", "zh-Hant-HK"]
    case "yue":
      // Cantonese on iOS: Hong Kong's Traditional Chinese, or Simplified when written so.
      return p.script == "Hans" ? ["zh-Hans"] : ["zh-Hant-HK", "zh-Hant"]
    case "es":
      // Spain (and the African territories that use its Spanish) or no region: Spain's Spanish.
      // Every other region (Mexico, the US, Latin America, 419) reads Latin American Spanish.
      let spain = p.region == nil || ["ES", "EA", "IC", "GQ"].contains(p.region!)
      return spain ? ["es", "es-419"] : ["es-419", "es"]
    case "pt":
      // Plain "pt" is Brazilian Portuguese on Apple platforms; Portugal and the other
      // Lusophone countries outside Brazil read European Portuguese.
      let european = ["PT", "AO", "MZ", "CV", "GW", "ST", "TL", "MO", "LU", "CH", "GQ"].contains(p.region ?? "")
      return european ? ["pt-PT", "pt-BR"] : ["pt-BR", "pt-PT"]
    case "fr": return p.region == "CA" ? ["fr-CA", "fr"] : ["fr", "fr-CA"]
    case "nb", "no", "nn": return ["nb"]
    case "id", "in": return ["id"]
    case "he", "iw": return ["he"]
    case "fil", "tl": return ["fil"]
    case "mo": return ["ro"]
    // Our Punjabi is Gurmukhi; Shahmukhi (Arabic script, Pakistan) readers get their next language.
    case "pa": return p.script == "Arab" || (p.script == nil && p.region == "PK") ? [] : ["pa"]
    // Our Malay, Azerbaijani and Uzbek are Latin; the Arabic-script forms are other written languages.
    case "ms", "az", "uz": return p.script == "Arab" ? [] : [p.language]
    // Serbian readers read both scripts; the catalog is Cyrillic.
    case "sr": return ["sr"]
    default: return tags.contains(p.language) ? [p.language] : []
    }
  }

  /// The first preferred language with a catalog (`available` says which exist), else English.
  static func resolve(preferred: [String], available: (String) -> Bool) -> String {
    for identifier in preferred {
      for tag in candidates(for: identifier) where tag == "en" || available(tag) { return tag }
    }
    return "en"
  }

  // Store only an explicit choice. Auto re-evaluates the system list at each launch.
  private static let preference = "controller.interface-language"
  static var choice: String? {
    guard let saved = UserDefaults.standard.string(forKey: preference), tags.contains(saved) else { return nil }
    return saved
  }
  static func load(_ choice: String?, preferred: [String] = Locale.preferredLanguages, in bundle: Bundle = .main) -> Catalog {
    let candidates = choice.flatMap { tags.contains($0) ? [$0] : nil } ?? preferred
    let tag = resolve(preferred: candidates) { catalogURL($0, in: bundle) != nil }
    guard tag != "en", let url = catalogURL(tag, in: bundle), let data = try? Data(contentsOf: url),
      let table = Catalog.table(data) else { return Catalog(tag: "en", table: [:]) }
    return Catalog(tag: tag, table: table)
  }
  // Diagnostics and background tasks can read while the UI switches. Publish a whole table.
  private static let lock = NSLock()
  private static var active = load(choice)
  static var current: Catalog {
    lock.lock(); defer { lock.unlock() }
    return active
  }
  @discardableResult static func choose(_ tag: String?) -> Bool {
    guard tag.map(tags.contains) ?? true else { return false }
    let next = load(tag)
    if let tag, tag != next.tag { return false }
    if let tag { UserDefaults.standard.set(tag, forKey: preference) }
    else { UserDefaults.standard.removeObject(forKey: preference) }
    lock.lock(); active = next; lock.unlock()
    return true
  }
  static func nativeName(_ tag: String) -> String {
    let locale = Locale(identifier: tag)
    let name = locale.localizedString(forIdentifier: tag) ?? tag
    return name.prefix(1).uppercased(with: locale) + name.dropFirst()
  }
  static func catalogURL(_ tag: String, in bundle: Bundle) -> URL? {
    bundle.url(forResource: "cp-" + tag, withExtension: "json", subdirectory: "Localization")
      ?? bundle.url(forResource: "cp-" + tag, withExtension: "json")
  }
  static var tag: String { current.tag }
  static var isEnglish: Bool { current.tag == "en" }
  static var isRightToLeft: Bool { current.isRightToLeft }
  /// For case changes of translated words (Turkish İ, German ß): the app's language, not the phone's region.
  static var locale: Locale { current.locale }

  /// One language's words. English is the empty table: every message falls back to its key.
  final class Catalog {
    let tag: String
    let isRightToLeft: Bool
    let locale: Locale
    private let table: [String: String]
    /// Keys case-folded, for source text shown in capitals whose catalog entry was written in
    /// sentence case (or the other way round).
    private let folded: [String: String]
    init(tag: String, table: [String: String]) {
      self.tag = tag
      self.table = table
      isRightToLeft = L10n.rightToLeft.contains(Parts(tag).language)
      locale = Locale(identifier: tag)
      var folded: [String: String] = [:]
      for (key, value) in table where !value.isEmpty { folded[key.lowercased()] = folded[key.lowercased()] ?? value }
      self.folded = folded
    }
    /// A flat JSON object of strings; anything else in it is ignored.
    static func table(_ data: Data) -> [String: String]? {
      guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
      return object.compactMapValues { $0 as? String }
    }
    var count: Int { table.count }
    var values: Dictionary<String, String>.Values { table.values }

    /// The translation of `english`, or `english` itself.
    func text(_ english: String) -> String {
      if tag == "en" || english.isEmpty { return english }
      if let exact = table[english], !exact.isEmpty { return exact }
      // Capitals in the source ("SCAN QR") may have been catalogued in another case; the
      // translation is then shown in the same capitals, in the language's own case rules.
      if let other = folded[english.lowercased()] {
        return Self.isAllCaps(english) ? other.uppercased(with: locale) : other
      }
      return english
    }
    static func isAllCaps(_ s: String) -> Bool {
      s.contains { $0.isLetter } && s == s.uppercased() && s != s.lowercased()
    }

    /// `template` translated with its placeholders filled. A translation that drops, adds or
    /// misnumbers a placeholder is not used.
    func format(_ template: String, _ values: [String]) -> String {
      var chosen = text(template)
      if chosen != template, L10n.placeholders(chosen) != L10n.placeholders(template) { chosen = template }
      // Values keep their own direction inside right-to-left sentences (a name, "120 ms").
      return L10n.fill(chosen, values, isolate: isRightToLeft)
    }
  }

  /// The placeholder numbers a template uses, as a set ({0} twice is one).
  static func placeholders(_ template: String) -> Set<Int> {
    var found = Set<Int>()
    scan(template) { if case .placeholder(let n) = $0 { found.insert(n) } }
    return found
  }
  private enum Piece { case text(Substring), placeholder(Int) }
  private static func scan(_ template: String, _ each: (Piece) -> Void) {
    var rest = template[...]
    while let open = rest.firstIndex(of: "{") {
      let after = rest.index(after: open)
      if let close = rest[after...].firstIndex(of: "}"), close > after,
        rest[after..<close].count <= 2, rest[after..<close].allSatisfy({ $0.isASCII && $0.isNumber }),
        let n = Int(rest[after..<close]) {
        each(.text(rest[..<open])); each(.placeholder(n))
        rest = rest[rest.index(after: close)...]
      } else {
        each(.text(rest[...open])); rest = rest[after...]
      }
    }
    each(.text(rest))
  }
  /// Puts `values` into the template in one pass over the template only; a placeholder with no
  /// value stays as written.
  static func fill(_ template: String, _ values: [String], isolate: Bool) -> String {
    var out = ""
    scan(template) { piece in
      switch piece {
      case .text(let s): out += s
      case .placeholder(let n):
        guard values.indices.contains(n) else { out += "{\(n)}"; return }
        out += isolate ? "\u{2068}" + values[n] + "\u{2069}" : values[n]
      }
    }
    return out
  }
  /// The longest start of `text` that is whole characters (grapheme clusters) and at most `units`
  /// UTF-16 code units: an app-owned label that must fit a fixed protocol limit is never cut
  /// through a combining mark, a surrogate pair or an emoji sequence. Text within the limit is
  /// returned unchanged.
  static func whole(_ text: String, units: Int) -> String {
    var out = "", count = 0
    for character in text {
      let n = String(character).utf16.count
      if count + n > units { break }
      out.append(character); count += n
    }
    return out
  }
  /// How a value is written into a message: numbers with Western digits, as in English.
  static func describe(_ value: Any) -> String {
    switch value {
    case let s as String: return s
    case let s as Substring: return String(s)
    case let n as Int: return String(n)
    case let d as Double: return d.rounded() == d && abs(d) < 1e15 ? String(Int(d)) : String(d)
    default: return String(describing: value)
    }
  }
}

/// The words in the app's language: `tr("Scan QR")`. See `L10n`.
func tr(_ english: String) -> String { L10n.current.text(english) }
/// A message with values: `tr("Next {0}/{1}", page, pages)`.
func tr(_ template: String, _ values: Any...) -> String {
  L10n.current.format(template, values.map(L10n.describe))
}
