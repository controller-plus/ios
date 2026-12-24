import XCTest
@testable import ControllerPlus

/// The desktop app's own words in the phone's language (DesktopWords): only exact first-party
/// strings from the desktop app change; a game's words and a person's own labels never do.
final class DesktopWordsTests: XCTestCase {
  private let list = DesktopWords.List(
    words: ["Keyboard": "Keyboard", "Click": "Click (mouse key)", "Files": "Files", "Esc": "Esc", "Arrows and Space": "Arrows and Space"],
    templates: ["{0} in front": "{0} in front", "{0}: ready to play.": "{0}: ready to play."])
  private let german = L10n.Catalog(tag: "de", table: [
    "Keyboard": "Tastatur", "Click (mouse key)": "Klick", "Esc": "Esc", "Arrows and Space": "Pfeiltasten und Leertaste",
    "{0} in front": "{0} im Vordergrund", "{0}: ready to play.": "{0}: bereit zum Spielen."])
  private let turkish = L10n.Catalog(tag: "tr", table: ["Files": "Dosyalar", "{0} in front": "Önde: {0}", "Keyboard": "Klavye"])
  private let english = L10n.Catalog(tag: "en", table: [:])

  func testOnlyAnExactFirstPartyStringIsTranslated() {
    XCTAssertEqual(DesktopWords.translate("Keyboard", list: list, catalog: german), "Tastatur")
    // A word with its own catalog key, where the app uses the same English for something else.
    XCTAssertEqual(DesktopWords.translate("Click", list: list, catalog: german), "Klick")
    for sent in ["keyboard", "KEYBOARD", "Keyboard ", " Keyboard", "My keyboard", "Keyboard 2", ""] {
      XCTAssertNil(DesktopWords.translate(sent, list: list, catalog: german), sent)
    }
    // A key the catalog lacks, or a translation that is the English word: shown as sent.
    XCTAssertNil(DesktopWords.translate("Files", list: list, catalog: german))
    XCTAssertNil(DesktopWords.translate("Esc", list: list, catalog: german))
  }

  /// The desktop app numbers its pages of games, sounds and scenes. A key or deck a person called
  /// "Games Only" is theirs and stays as they wrote it.
  func testAPagesNumberIsTranslatedAndAPersonsOwnNameIsNot() {
    let pages = DesktopWords.List(words: [:], templates: ["Games {0}": "Games {0}", "Audio {0}": "Audio {0}", "Scenes {0}": "Scenes {0}"])
    let german = L10n.Catalog(tag: "de", table: ["Games {0}": "Spiele {0}", "Audio {0}": "Ton {0}", "Scenes {0}": "Szenen {0}"])
    XCTAssertEqual(DesktopWords.translate("Games 2", list: pages, catalog: german), "Spiele 2")
    for own in ["Games Only", "Audio Mixer", "Scenes 2 left"] { XCTAssertNil(DesktopWords.translate(own, list: pages, catalog: german), own) }
  }

  func testEnglishShowsExactlyWhatTheDesktopSent() {
    XCTAssertNil(DesktopWords.translate("Click", list: list, catalog: english))
    let view: [String: Any] = ["kind": "surface", "desktop": true, "hint": "Gamepad: ready to play.", "surface": ["root": ["type": "lcd", "title": "Keyboard"]]]
    let out = DesktopWords.localized(view, list: list, catalog: english)
    XCTAssertEqual((out.view["surface"] as? [String: Any])?["root"] as? [String: String], ["type": "lcd", "title": "Keyboard"])
    XCTAssertFalse(out.ownHint)
  }

  func testTemplatesTranslateAndKeepTheirValuesAsSent() {
    XCTAssertEqual(DesktopWords.translate("Safari in front", list: list, catalog: german), "Safari im Vordergrund")
    XCTAssertEqual(DesktopWords.translate("Studio Mac: ready to play.", list: list, catalog: german), "Studio Mac: bereit zum Spielen.")
    XCTAssertNil(DesktopWords.translate(" in front", list: list, catalog: german))
    XCTAssertNil(DesktopWords.translate("Safari in front of you", list: list, catalog: german))
    // On a surface: the language's capitals (Turkish dotted İ) and a name in English capitals.
    XCTAssertEqual(DesktopWords.translate("Files", list: list, catalog: turkish, capitals: true), "DOSYALAR")
    XCTAssertEqual(DesktopWords.translate("Finder in front", list: list, catalog: turkish, capitals: true), "ÖNDE: FINDER")
    XCTAssertEqual(DesktopWords.translate("Keyboard", list: list, catalog: turkish, capitals: true), "KLAVYE")
  }

  func testOnlyViewsFromTheDesktopAppChangeAndOnlyTheirDrawnWords() {
    let surface: [String: Any] = ["id": "desktop/keyboard", "root": ["type": "column", "children": [
      ["type": "lcd", "title": "Keyboard", "sub": "Safari in front", "meter": ["label": "Keyboard", "value": 1]],
      ["type": "keys", "keys": [
        ["id": "Keyboard", "label": "Click", "event": "Keyboard", "payload": ["key": "Keyboard", "label": "Keyboard"]],
        ["id": "mine", "label": "My own label", "badge": "Keyboard"]]]]]]
    let game = DesktopWords.localized(["kind": "surface", "surface": surface, "title": "Keyboard"], list: list, catalog: german)
    XCTAssertEqual(game.view["title"] as? String, "Keyboard")
    XCTAssertEqual(NSDictionary(dictionary: game.view["surface"] as! [String: Any]), NSDictionary(dictionary: surface))

    let desk = DesktopWords.localized(["kind": "surface", "desktop": true, "surface": surface, "title": "Keyboard"], list: list, catalog: german)
    XCTAssertEqual(desk.view["title"] as? String, "Tastatur")
    let children = ((desk.view["surface"] as? [String: Any])?["root"] as? [String: Any])?["children"] as? [[String: Any]] ?? []
    XCTAssertEqual(children.first?["title"] as? String, "TASTATUR")
    XCTAssertEqual(children.first?["sub"] as? String, "SAFARI IM VORDERGRUND")
    XCTAssertEqual((children.first?["meter"] as? [String: Any])?["label"] as? String, "TASTATUR")
    let keys = children.last?["keys"] as? [[String: Any]] ?? []
    XCTAssertEqual(keys.first?["label"] as? String, "KLICK")
    // Ids, events and payloads are never words.
    XCTAssertEqual(keys.first?["id"] as? String, "Keyboard")
    XCTAssertEqual(keys.first?["event"] as? String, "Keyboard")
    XCTAssertEqual(keys.first?["payload"] as? [String: String], ["key": "Keyboard", "label": "Keyboard"])
    XCTAssertEqual(keys.last?["label"] as? String, "My own label")
    XCTAssertEqual(keys.last?["badge"] as? String, "TASTATUR")
  }

  func testABuiltInPresetsNameInATemplateTakesTheLanguageAndAPersonsOwnStaysAsSent() {
    XCTAssertEqual(DesktopWords.translate("Arrows and Space: ready to play.", list: list, catalog: german), "Pfeiltasten und Leertaste: bereit zum Spielen.")
    XCTAssertEqual(DesktopWords.translate("Racing: ready to play.", list: list, catalog: german), "Racing: bereit zum Spielen.")
    XCTAssertEqual(DesktopWords.translate("Arrows and Space: ready to play.", list: list, catalog: german, capitals: true), "PFEILTASTEN UND LEERTASTE: BEREIT ZUM SPIELEN.")
    XCTAssertEqual(DesktopWords.translate("Racing: ready to play.", list: list, catalog: german, capitals: true), "RACING: BEREIT ZUM SPIELEN.")
    // Only an exact word: a person's preset that merely starts like a built-in one stays as sent.
    XCTAssertEqual(DesktopWords.translate("Arrows and Space 2: ready to play.", list: list, catalog: german), "Arrows and Space 2: bereit zum Spielen.")
    // The words a phone shows for a moment when the desktop switches its preset for a game.
    XCTAssertEqual(DesktopWords.modeName("Rocket League · Arrows and Space", list: list, catalog: german), "Rocket League · Pfeiltasten und Leertaste")
    XCTAssertEqual(DesktopWords.modeName("Arrows and Space", list: list, catalog: german), "Pfeiltasten und Leertaste")
    XCTAssertNil(DesktopWords.modeName("Rocket League · Racing", list: list, catalog: german))
    XCTAssertNil(DesktopWords.modeName("Rocket League · Arrows and Space", list: list, catalog: english))
    let view = DesktopWords.localized(["kind": "gamepad", "desktop": true, "hint": "Arrows and Space: ready to play.", "modeName": "Rocket League · Arrows and Space"], list: list, catalog: german)
    XCTAssertEqual(view.view["hint"] as? String, "Pfeiltasten und Leertaste: bereit zum Spielen.")
    XCTAssertEqual(view.view["modeName"] as? String, "Rocket League · Pfeiltasten und Leertaste")
    let game = DesktopWords.localized(["kind": "gamepad", "hint": "Arrows and Space: ready to play.", "modeName": "Arrows and Space"], list: list, catalog: german)
    XCTAssertEqual(game.view["hint"] as? String, "Arrows and Space: ready to play.")
    XCTAssertEqual(game.view["modeName"] as? String, "Arrows and Space")
  }

  func testTheDesktopsReadyLineInGermanAndTurkishFromTheShippedFiles() throws {
    let (shipped, _, _) = try shippedList()
    func catalog(_ tag: String) throws -> L10n.Catalog {
      L10n.Catalog(tag: tag, table: try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: resources.appendingPathComponent("cp-\(tag).json")))))
    }
    let german = try catalog("de"), turkish = try catalog("tr")
    XCTAssertEqual(DesktopWords.translate("Arrows and Space: ready to play.", list: shipped, catalog: german), "Pfeiltasten und Leertaste: bereit zum Spielen.")
    XCTAssertEqual(DesktopWords.translate("Arrows and Space: ready to play.", list: shipped, catalog: turkish, capitals: true), "OKLAR VE BOŞLUK: OYNAMAYA HAZIR.")
    XCTAssertEqual(DesktopWords.translate("Gamepad: ready to play.", list: shipped, catalog: turkish), "Oyun kolu: oynamaya hazır.")
    XCTAssertEqual(DesktopWords.translate("Mein Profil: ready to play.", list: shipped, catalog: german), "Mein Profil: bereit zum Spielen.")
    // Console names stay as sent.
    XCTAssertEqual(DesktopWords.translate("Xbox: ready to play.", list: shipped, catalog: german), "Xbox: bereit zum Spielen.")
  }

  func testATranslatedHintIsTheAppsOwnWords() {
    let ready = DesktopWords.localized(["kind": "gamepad", "desktop": true, "hint": "Gamepad: ready to play."], list: list, catalog: german)
    XCTAssertEqual(ready.view["hint"] as? String, "Gamepad: bereit zum Spielen.")
    XCTAssertTrue(ready.ownHint)
    let unknown = DesktopWords.localized(["kind": "gamepad", "desktop": true, "hint": "Something new from a later desktop."], list: list, catalog: german)
    XCTAssertEqual(unknown.view["hint"] as? String, "Something new from a later desktop.")
    XCTAssertFalse(unknown.ownHint)
  }

  // MARK: The shipped list and catalogs

  private var resources: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Localization") }
  private func shippedList() throws -> (DesktopWords.List, [String: String], [String: String]) {
    let data = try Data(contentsOf: resources.appendingPathComponent("desktop-words.json"))
    let o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let words = try XCTUnwrap(o["words"] as? [String: String]), templates = try XCTUnwrap(o["templates"] as? [String: String])
    return (try XCTUnwrap(DesktopWords.List.parse(data)), words, templates)
  }

  func testTheShippedListParsesAndEveryLanguageHasEveryKey() throws {
    let (parsed, words, templates) = try shippedList()
    XCTAssertGreaterThan(words.count, 100)
    XCTAssertEqual(parsed.templates.count, templates.count, "every template compiles")
    // Names stay English: they are never in the list.
    for name in ["Safari", "Spotify", "Steam", "Chrome", "PowerPoint", "Big Picture", "BRB", "Xbox", "PlayStation", "Nintendo"] { XCTAssertNil(words[name], name) }
    // The built-in presets' names are words.
    for preset in ["Gamepad", "Arrows and Space", "WASD and mouse", "Retro", "No controller"] { XCTAssertNotNil(words[preset], preset) }
    let keys = Set(words.values).union(templates.values)
    let files = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("cp-") }
    XCTAssertEqual(files.count, L10n.tags.count - 1)
    for file in files {
      let table = try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: file)), file.lastPathComponent)
      for key in keys {
        guard let value = table[key] else { XCTFail("\(file.lastPathComponent) lacks \(key)"); continue }
        XCTAssertEqual(L10n.placeholders(value), L10n.placeholders(key), "\(file.lastPathComponent): \(key)")
      }
    }
  }

  /// Key labels, badges and page names fit no worse than English: on two lines of a key where
  /// the longest English word (APPLICATIONS) fits at the starting size, at three fifths of that
  /// size or more, never splitting a word. Longer lines take at most twice the room of the English
  /// (an LCD line has two). Widths: a CJK or other wide character is a whole em, anything else 0.6.
  func testEveryLanguagesWordsFitTheirPlaces() throws {
    let (_, words, templates) = try shippedList()
    let keys = Set(words.values).union(templates.values)
    let lines = keys.filter { $0.count > 16 || $0.contains(".") || $0.contains("·") }, labels = keys.subtracting(lines)
    func width(_ s: String) -> Double { s.unicodeScalars.reduce(0) { $0 + (Self.wide($1) ? 1.0 : 0.6) } }
    let start = 26.0, box = width("APPLICATIONS") * start, height = 2 * start * 1.15
    func fitsKey(_ text: String) -> Bool {
      let upper = text.uppercased(), words = upper.split(separator: " ").map(String.init)
      for size in stride(from: start, through: start * 0.6, by: -0.5) {
        var count = 1, line = 0.0
        if Self.unspaced(upper) { count = Int((width(upper) * size / box).rounded(.up)) }
        else {
          guard words.allSatisfy({ width($0) * size <= box }) else { continue }
          for w in words { let ww = width(w) * size, gap = line == 0 ? 0 : width(" ") * size
            if line + gap + ww <= box { line += gap + ww } else { count += 1; line = ww } }
        }
        if count <= 2 && Double(count) * size * 1.15 <= height { return true }
      }
      return false
    }
    let files = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("cp-") }
    var problems = [String]()
    for file in files {
      let table = try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: file)))
      for key in labels { if let v = table[key], !fitsKey(v.replacingOccurrences(of: "{0}", with: "2")) { problems.append("\(file.lastPathComponent): \(v)") } }
      for key in lines { if let v = table[key], width(v) > 2 * width(key) { problems.append("\(file.lastPathComponent) line: \(v)") } }
    }
    XCTAssert(problems.isEmpty, problems.joined(separator: "\n"))
  }
  static func wide(_ u: Unicode.Scalar) -> Bool {
    switch u.value { case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6: return true; default: return false }
  }
  /// Scripts written without spaces break between characters.
  static func unspaced(_ s: String) -> Bool { s.unicodeScalars.contains { wide($0) || (0x0E00...0x0EFF).contains($0.value) || (0x1000...0x109F).contains($0.value) } }
}
