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
  /// A piece of a line or page: the app's own words, `own` (in the language's capitals and letter
  /// forms), or English as written (in English ones).
  typealias Part = (text: String, own: Bool)
  /// The letters of the name rule (`Catalog.nameIsTheLanguages`), by language: the letters of the
  /// language that English lacks.
  static let nameLetters: [String: Set<Character>] = ["tr": Set("ıİğĞşŞ"), "az": Set("ıİğĞşŞəƏ")]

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
  static var keyboardLanguages: [String] {
    if let choice { return [choice] }
    return Locale.preferredLanguages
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

  /// Right-to-left text moves a sign that ends a Latin word to the word's other side, so the app's
  /// name would read +Controller. A left-to-right mark after it keeps the plus in its place. The
  /// Android app keeps the same rule.
  static func latinInOrder(_ value: String) -> String {
    value.replacingOccurrences(of: "(controller\\+)", with: "$1\u{200E}", options: [.regularExpression, .caseInsensitive])
  }

  /// One language's words. English is the empty table: every message falls back to its key.
  final class Catalog {
    let tag: String
    let isRightToLeft: Bool
    let locale: Locale
    private let table: [String: String]
    /// Keys case-folded, for source text shown in capitals whose catalog entry was written in
    /// sentence case (or the other way round).
    private let folded: [String: String]
    /// The English names this language's translations keep as written (Windows, Wi-Fi,
    /// PlayStation), where its capitals differ from English ones: they stay in English capitals.
    let keptNames: [String]
    /// The letters a name needs to take this language's capitals (`nameIsTheLanguages`); nil in
    /// the languages that do not check names.
    private let nameRuleLetters: Set<Character>?
    init(tag: String, table: [String: String]) {
      self.tag = tag
      isRightToLeft = L10n.rightToLeft.contains(Parts(tag).language)
      let table = isRightToLeft ? table.mapValues(L10n.latinInOrder) : table
      self.table = table
      nameRuleLetters = L10n.nameLetters[Parts(tag).language]
      locale = Locale(identifier: tag)
      var folded: [String: String] = [:]
      for (key, value) in table where !value.isEmpty { folded[key.lowercased()] = folded[key.lowercased()] ?? value }
      self.folded = folded
      keptNames = L10n.namesKept(in: table, locale: locale)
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
        return Self.isAllCaps(english) ? L10n.capitals(other, locale: locale, keeping: keptNames) : other
      }
      return english
    }
    /// `english` in this language and in its capitals (Turkish için → İÇİN), English names kept
    /// English: for the app's own words where everything is drawn in capitals.
    func capitals(_ english: String) -> String {
      tag == "en" ? english.uppercased() : L10n.capitals(text(english), locale: locale, keeping: keptNames)
    }
    static func isAllCaps(_ s: String) -> Bool {
      s.contains { $0.isLetter } && s == s.uppercased() && s != s.lowercased()
    }
    /// The app's own words on a game surface (the trackpad's LCD, an older game's ink keys), given
    /// translated: `surfaceCapitals(tr("Blue"))`. The surface paints every text in capitals by
    /// English rules, which is right for a game's words and wrong for this language's (Turkish
    /// için would read ICIN), so they arrive in this language's capitals. A game's value in a
    /// template goes in already in capitals (`tr("Draw: {0}", word.uppercased())`) and stays in
    /// English ones. English is left as written: the painter makes the same capitals, and
    /// VoiceOver reads it as text.
    func surfaceCapitals(_ translated: String) -> String {
      tag == "en" ? translated : L10n.capitals(translated, locale: locale, keeping: keptNames)
    }
    /// The app's own words in this language's capitals, with the English names in them (`kept`,
    /// else the catalog's) and web or mail addresses in English ones, and each of `names` (a
    /// computer's, a game's or another player's name put in the line) by the name rule: Turkish
    /// "Unutuldu: Mini PC" reads UNUTULDU: MINI PC. English as before.
    func ownCapitals(_ text: String, naming names: [String] = [], keeping kept: [String]? = nil) -> String {
      if nameRuleLetters != nil, !names.isEmpty { return capitals(of: parts(text, own: true, names: names), keeping: kept) }
      return tag == "en" ? text.uppercased() : L10n.capitals(text, locale: locale, keeping: kept ?? keptNames)
    }

    /// The name rule, the same as the Android app's (`L10n.nameIsTheLanguages` there). A name
    /// that comes from elsewhere (a computer's, a game's, another player's name sent by a game)
    /// takes this language's capitals only when it holds a letter of the language that English
    /// lacks, and English capitals otherwise. On a Turkish phone "Kaan adlı kişinin MacBook Pro'su"
    /// reads KAAN ADLI KİŞİNİN MACBOOK PRO'SU, and "Mini PC" and "Gaming Rig" stay MINI PC and
    /// GAMING RIG, never MİNİ PC. The letters (`L10n.nameLetters`): Turkish ı İ ğ Ğ ş Ş;
    /// Azerbaijani those and ə Ə. Only the languages whose capitals differ from English ones check;
    /// every other language capitalizes a name as it does its own words.
    ///
    /// The rule holds wherever the name is drawn: alone (`nameCapitals`), inside the app's own
    /// line (`ownCapitals(_:naming:)`: CONNECTING TO {0}, Forgot {0}), and on a page that marks
    /// English parts (`parts`), where a name with such a letter is marked as the language's and
    /// one without as English. The player's own name is not such a name: it is the person's own
    /// words and follows the phone's language.
    func nameIsTheLanguages(_ name: String) -> Bool {
      guard let letters = nameRuleLetters else { return true }
      return name.contains(where: letters.contains)
    }
    /// A name alone in capitals, by the name rule (`nameIsTheLanguages`).
    func nameCapitals(_ name: String, keeping kept: [String]? = nil) -> String {
      nameIsTheLanguages(name) ? ownCapitals(name, keeping: kept) : name.uppercased()
    }
    /// A name as a part of a line or page, by the name rule (`nameIsTheLanguages`).
    func namePart(_ name: String) -> L10n.Part { (name, nameIsTheLanguages(name)) }
    /// A name on a game surface, which paints every text in capitals by English rules: a name the
    /// rule gives this language's capitals arrives in them (KAAN ADLI KİŞİNİN MACBOOK PRO'SU), any
    /// other as written, for the painter's English capitals (MINI PC) and for VoiceOver.
    func surfaceName(_ name: String, keeping kept: [String]? = nil) -> String {
      nameRuleLetters != nil && nameIsTheLanguages(name) ? ownCapitals(name, keeping: kept) : name
    }
    /// `text` in parts: each of `names` in it, as a whole word, by the name rule, and the rest the
    /// app's own words (`own`) or English as written (a support log, report diagnostics). In a
    /// language that does not check names, one part.
    func parts(_ text: String, own: Bool, names: [String]) -> [L10n.Part] {
      guard let letters = nameRuleLetters else { return [(text, own)] }
      // Only a name the rule draws otherwise than the words around it needs a part of its own;
      // the longest first, so a name inside a longer one never splits it.
      let split = Set(names.filter { !$0.isEmpty && $0.contains(where: letters.contains) != own }).sorted { $0.count > $1.count }
      var out: [L10n.Part] = [], at = text.startIndex
      while !split.isEmpty, at < text.endIndex {
        var next: Range<String.Index>?
        for name in split {
          var from = at
          while from < text.endIndex, let found = text.range(of: name, range: from..<text.endIndex) {
            if L10n.isWholeWord(found, in: text) {
              if next == nil || found.lowerBound < next!.lowerBound { next = found }
              break
            }
            from = text.index(after: found.lowerBound)
          }
        }
        guard let found = next else { break }
        if at < found.lowerBound { out.append((String(text[at..<found.lowerBound]), own)) }
        out.append((String(text[found]), !own))
        at = found.upperBound
      }
      if at < text.endIndex || out.isEmpty { out.append((String(text[at...]), own)) }
      return out
    }
    /// `parts` in capitals: the app's own words (and the names the rule gives this language) in
    /// this language's, the rest in English ones.
    func capitals(of parts: [L10n.Part], keeping kept: [String]? = nil) -> String {
      parts.map { $0.own ? ownCapitals($0.text, keeping: kept) : $0.text.uppercased() }.joined()
    }
    /// The player's own name (Settings, Name) as a part. It is the person's own words, typed on
    /// this phone in their language, so it follows the phone's language wherever the app shows it
    /// (the name editor, the Remote's player line, Welcome back, the Name row), with the catalog's
    /// English names in it kept English as in the app's words: common Turkish names have only the
    /// dotted i (Emir, Elif, Ali, Deniz), and "Elif" reads ELİF, never ELIF; "Elif'in iPhone'u"
    /// reads ELİF'İN IPHONE'U. Player, the English name the app gives a player who gives none
    /// (`PlayerName.clean`, the name editor's SKIP), is not their words and keeps English capitals,
    /// as the Android app's nicknames do. A game's label for the player is a name from elsewhere:
    /// the name rule (`nameIsTheLanguages`).
    func playerPart(_ name: String) -> L10n.Part { (name, name != "Player") }
    /// The player's own name alone in capitals (`playerPart`).
    func playerCapitals(_ name: String, keeping kept: [String]? = nil) -> String { capitals(of: [playerPart(name)], keeping: kept) }
    /// The player line in capitals: a name from elsewhere (`isName`: a game's label for the
    /// player, or the app's English Player) by the name rule, else the app's words or the player's
    /// own name in this language's capitals.
    func playerLine(_ player: String, isName: Bool, keeping kept: [String]? = nil) -> String {
      isName ? nameCapitals(player, keeping: kept) : ownCapitals(player, keeping: kept)
    }
    /// Text the person typed, in this language's capitals where a surface draws it in capitals:
    /// they type in their own language, so a Turkish phone shows şiir as ŞİİR. English as before.
    func typedCapitals(_ text: String) -> String { tag == "en" ? text.uppercased() : text.uppercased(with: locale) }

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
  /// `text` in capitals by the language's rules (Turkish i → İ), except English names in it and
  /// web or mail addresses, which keep English capitals: "Classic" → CLASSIC and "Windows'ta" →
  /// WINDOWS'TA in Turkish, never CLASSİC or WİNDOWS'TA. A name counts only as a whole word.
  static func capitals(_ text: String, locale: Locale, keeping names: [String]) -> String {
    let shown = text.uppercased(with: locale)
    guard shown != text.uppercased() else { return shown }
    let kept = englishParts(of: text, names: names)
    guard !kept.isEmpty else { return shown }
    var out = "", at = text.startIndex
    for r in kept {
      out += text[at..<r.lowerBound].uppercased(with: locale) + text[r].uppercased()
      at = r.upperBound
    }
    return out + text[at...].uppercased(with: locale)
  }
  /// The parts of a translated text that stay English as written, in order and not overlapping:
  /// the names (whole words only) and web or mail addresses.
  static func englishParts(of text: String, names: [String]) -> [Range<String.Index>] {
    var kept: [Range<String.Index>] = []
    for name in names where !name.isEmpty {
      var from = text.startIndex
      while from < text.endIndex, let found = text.range(of: name, range: from..<text.endIndex) {
        if isWholeWord(found, in: text) { kept.append(found) }
        from = found.upperBound
      }
    }
    if text.contains(".") || text.contains("@") {
      for match in address.matches(in: text, range: NSRange(text.startIndex..., in: text)) { if let r = Range(match.range, in: text) { kept.append(r) } }
    }
    var merged: [Range<String.Index>] = []
    for r in kept.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      if let last = merged.last, r.lowerBound <= last.upperBound {
        merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound)
      } else { merged.append(r) }
    }
    return merged
  }
  /// Whether `range` of `text` is a whole word there: no letter or digit right before or after it.
  static func isWholeWord(_ range: Range<String.Index>, in text: String) -> Bool {
    let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
    let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
    return !(before?.isLetter ?? false) && !(before?.isNumber ?? false) && !(after?.isLetter ?? false) && !(after?.isNumber ?? false)
  }
  /// Where a page in the pixel face draws the language's own letter forms (the Turkish i keeps
  /// its dot): the app's words, `own`, minus the English names and addresses in them. The text
  /// after `own` (a support log, report diagnostics) stays English as written.
  static func ownLetterRuns(_ own: String, names: [String]) -> [Range<String.Index>] {
    var runs: [Range<String.Index>] = [], at = own.startIndex
    for r in englishParts(of: own, names: names) {
      if at < r.lowerBound { runs.append(at..<r.lowerBound) }
      at = r.upperBound
    }
    if at < own.endIndex { runs.append(at..<own.endIndex) }
    return runs
  }
  /// A whole percentage as the language writes it, with Western digits like every number in the
  /// app: 40% in English, %40 in Turkish, 40 % in French.
  static func percent(_ value: Int, tag: String = L10n.tag) -> String {
    let format = NumberFormatter()
    format.numberStyle = .percent
    format.maximumFractionDigits = 0
    format.locale = Locale(identifier: tag + "@numbers=latn")
    return format.string(from: NSNumber(value: Double(value) / 100)) ?? "\(value)%"
  }
  /// A mail address, or a web address such as controller.plus/privacy.
  private static let address = try! NSRegularExpression(pattern:
    #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|(?:https?://)?(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}(?:/[A-Za-z0-9._~/?#=&%-]*)?"#)
  /// Words a translation keeps exactly as its English source writes them and that start with or
  /// hold a capital (names: Windows, Wi-Fi, iPhone), when the language's capitals of them differ
  /// from English ones. Empty for every other language.
  static func namesKept(in table: [String: String], locale: Locale) -> [String] {
    guard "i".uppercased(with: locale) != "I" else { return [] }
    func words(_ s: String) -> Set<String> {
      var found = Set<String>(), word = ""
      let characters = Array(s)
      for (i, c) in characters.enumerated() {
        let joins = (c == "-" || c == ".") && !word.isEmpty && i + 1 < characters.count && characters[i + 1].isLetter
        if c.isLetter || c.isNumber || joins { word.append(c) } else { if !word.isEmpty { found.insert(word) }; word = "" }
      }
      if !word.isEmpty { found.insert(word) }
      return found
    }
    var names = Set<String>()
    for (english, value) in table where !value.isEmpty {
      for word in words(value).intersection(words(english))
      where word.contains(where: \.isUppercase) && word.uppercased(with: locale) != word.uppercased() { names.insert(word) }
    }
    return names.sorted()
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

extension String {
  /// Each paragraph's last two words held together with a no-break space, so a box that wraps never
  /// ends on one word (the scanner's NO COMPUTER YET? box ended with LINUX. by itself). A paragraph
  /// of two words, or a last pair too long for a narrow LCD line, is left free.
  var keepingLastWordsTogether: String {
    split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
      guard let gap = line.lastIndex(of: " "), line.index(after: gap) < line.endIndex,
        let first = line[..<gap].lastIndex(of: " ").map({ line.index(after: $0) }), first < gap,
        line.distance(from: first, to: line.endIndex) <= 18
      else { return String(line) }
      return line[..<gap] + "\u{A0}" + line[line.index(after: gap)...]
    }.joined(separator: "\n")
  }
}

/// The words in the app's language: `tr("Scan QR")`. See `L10n`.
func tr(_ english: String) -> String { L10n.current.text(english) }
/// A message with values: `tr("Next {0}/{1}", page, pages)`.
func tr(_ template: String, _ values: Any...) -> String {
  L10n.current.format(template, values.map(L10n.describe))
}
