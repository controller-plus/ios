import UIKit
import XCTest
import CoreText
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

  // MARK: Captions beside the controls

  private let keys = DesktopWords.List(
    words: ["Space": "Space", "Arrows": "Arrows (key label)", "Mouse": "Mouse (stick mode)", "Ctrl": "Ctrl (key label)",
            "Shift": "Shift (key label)", "Esc": "Esc"],
    templates: ["Tap {0}": "Tap {0} (stick press)"])
  private let germanKeys = L10n.Catalog(tag: "de", table: [
    "Space": "Leertaste", "Arrows (key label)": "Pfeiltasten", "Mouse (stick mode)": "Maus", "Ctrl (key label)": "Strg",
    "Shift (key label)": "Umschalt", "Esc": "Esc", "Tap {0} (stick press)": "Tippe {0}"])

  /// The desktop prints a key's name beside a control ("Space" under A): the app's own words take the
  /// language's capitals, everything else keeps English ones, and nothing changes without one.
  func testCaptionsBesideTheControlsTakeTheLanguagesWordsAndKeepTheRest() {
    XCTAssertEqual(DesktopWords.caption("Space", list: keys, catalog: germanKeys), "LEERTASTE")
    XCTAssertEqual(DesktopWords.caption("Arrows", list: keys, catalog: germanKeys), "PFEILTASTEN")
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Q", list: keys, catalog: germanKeys), "MAUS · TIPPE Q")
    XCTAssertEqual(DesktopWords.caption("2× Space", list: keys, catalog: germanKeys), "2× LEERTASTE")
    XCTAssertEqual(DesktopWords.caption("Ctrl+C", list: keys, catalog: germanKeys), "STRG+C")
    // The template holds the whole combination, so a language may put the key first.
    XCTAssertEqual(DesktopWords.caption("Tap Ctrl+Shift", list: keys, catalog: germanKeys), "TIPPE STRG+UMSCHALT")
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Bksp · 2× Esc", list: keys, catalog: germanKeys), "MAUS · TIPPE BKSP · 2× ESC")
    // Letters, names that stay English and a person's own keys: exactly as sent. English: as sent.
    for sent in ["Q", "WASD", "Alt", "Wheel up", "M-click · 2× Esc", "Ctrl++", "Tap"] {
      XCTAssertEqual(DesktopWords.caption(sent, list: keys, catalog: germanKeys), sent, sent)
    }
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Q", list: keys, catalog: english), "Mouse · Tap Q")
    // Turkish capitals for its words, English ones for the English it keeps (SHIFT, never SHİFT).
    let turkish = L10n.Catalog(tag: "tr", table: ["Space": "Boşluk", "Shift (key label)": "Shift", "Mouse (stick mode)": "Fare",
                                                  "Tap {0} (stick press)": "Dokun: {0}"])
    XCTAssertEqual(DesktopWords.caption("Shift", list: keys, catalog: turkish), "SHIFT")
    XCTAssertEqual(DesktopWords.caption("Space", list: keys, catalog: turkish), "BOŞLUK")
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Insert", list: keys, catalog: turkish), "FARE · DOKUN: INSERT")
  }

  func testADesktopViewsCaptionsAreTranslatedAndAGamesStayAsSent() {
    let captions = ["face.south": "Space", "stick.right": "Mouse · Tap Q", "shoulder.left": "Q", "dpad": "Arrows"]
    let desk = DesktopWords.localized(["kind": "gamepad", "desktop": true, "captions": captions], list: keys, catalog: germanKeys)
    XCTAssertEqual(desk.view["captions"] as? [String: String],
                   ["face.south": "LEERTASTE", "stick.right": "MAUS · TIPPE Q", "shoulder.left": "Q", "dpad": "PFEILTASTEN"])
    let game = DesktopWords.localized(["kind": "gamepad", "captions": captions], list: keys, catalog: germanKeys)
    XCTAssertEqual(game.view["captions"] as? [String: String], captions)
    let inEnglish = DesktopWords.localized(["kind": "gamepad", "desktop": true, "captions": captions], list: keys, catalog: english)
    XCTAssertEqual(inEnglish.view["captions"] as? [String: String], captions)
  }

  /// What the desktop's built-in presets print beside the controls (presetCaptions in its
  /// web/preset-model.mjs; scripts/desktop_words checks the list covers every word of them).
  static let builtInCaptions: [[String: String]] = [
    ["face.south": "Space", "face.east": "Enter", "face.west": "Ctrl", "face.north": "Alt", "shoulder.left": "Q", "shoulder.right": "E",
     "menu.select": "Esc", "menu.start": "Enter", "dpad": "Arrows", "stick.left": "Arrows"],
    ["face.south": "Space", "face.east": "E", "face.west": "R", "face.north": "F", "shoulder.left": "Q", "shoulder.right": "Shift",
     "trigger.left": "R-click", "trigger.right": "Click", "menu.select": "Tab", "menu.start": "Esc", "dpad": "WASD", "stick.left": "WASD",
     "stick.right": "Mouse"],
    ["face.south": "Z", "face.east": "X", "face.west": "A", "face.north": "S", "shoulder.left": "Q", "shoulder.right": "W",
     "menu.select": "Shift", "menu.start": "Enter", "dpad": "Arrows", "stick.left": "Arrows"],
    // A person's own: a stick that scrolls and a tap that presses a key, on either stick.
    ["stick.left": "Scroll · Tap Space", "stick.right": "Mouse · Tap Q · 2× Esc"],
    ["stick.left": "Mouse · Tap Q · 2× Esc", "stick.right": "Scroll · Tap Space"]]

  func testTheBuiltInPresetsCaptionsFromTheShippedFiles() throws {
    let (shipped, words, templates) = try shippedList()
    for word in ["Arrows", "Click", "Ctrl", "Enter", "Esc", "Mouse", "R-click", "Scroll", "Shift", "Space", "Tab"] { XCTAssertNotNil(words[word], word) }
    XCTAssertNotNil(templates["Tap {0}"])
    func catalog(_ tag: String) throws -> L10n.Catalog {
      L10n.Catalog(tag: tag, table: try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: resources.appendingPathComponent("cp-\(tag).json")))))
    }
    let german = try catalog("de"), french = try catalog("fr"), turkish = try catalog("tr")
    XCTAssertEqual(DesktopWords.caption("Space", list: shipped, catalog: german), "LEERTASTE")
    XCTAssertEqual(DesktopWords.caption("Ctrl", list: shipped, catalog: german), "STRG")
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Q", list: shipped, catalog: german), "MAUS · TIPPE Q")
    XCTAssertEqual(DesktopWords.caption("Arrows", list: shipped, catalog: french), "FLÈCHES")
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Q", list: shipped, catalog: french), "SOURIS · TOUCHE Q")
    // In the register of the language's own instructions, the key first where its "Press {0}" puts it first.
    XCTAssertEqual(DesktopWords.caption("Mouse · Tap Q", list: shipped, catalog: try catalog("ja")), "マウス · Qをタップ")
    XCTAssertEqual(DesktopWords.caption("Tap Space", list: shipped, catalog: try catalog("hi")), "स्पेस टैप करें")
    XCTAssertEqual(DesktopWords.caption("Esc", list: shipped, catalog: french), "ÉCHAP")
    XCTAssertEqual(DesktopWords.caption("Enter", list: shipped, catalog: french), "ENTRÉE")
    XCTAssertEqual(DesktopWords.caption("Shift", list: shipped, catalog: turkish), "SHIFT")
    XCTAssertEqual(DesktopWords.caption("Scroll", list: shipped, catalog: turkish), "KAYDIR")
    XCTAssertEqual(DesktopWords.caption("Alt", list: shipped, catalog: german), "Alt")
  }

  /// Every language's captions fit their places as ControllerPad draws them (its face, size and
  /// squeeze, in each language): shrunk to a little over half of the starting size at most, and then
  /// at most 2% narrower (no one can see it; German RECHTSKLICK in the inner L2 slot), on each
  /// layout that prints captions. A stick's caption fits the clear stretch beside its stick on one
  /// line or two, never smaller than the printed SELECT, MENU and START.
  func testEveryLanguagesCaptionsFitTheirPlaces() throws {
    let (shipped, _, _) = try shippedList()
    let layouts = [PadLayout.make(complete: true, twoButtons: false, analog: false, triggers: .inner),
                   PadLayout.make(complete: true, twoButtons: false, analog: false, triggers: .stacked),
                   PadLayout.make(complete: false, twoButtons: false, analog: true, triggers: .inner),
                   PadLayout.make(complete: false, twoButtons: true, analog: false, triggers: .stacked)]
    let language = L10n.choice
    defer { L10n.choose(language) }
    var problems = Set<String>(), measured = 0
    for tag in L10n.tags where tag != "en" {
      XCTAssertTrue(L10n.choose(tag), tag)
      for captions in Self.builtInCaptions {
        for (id, sent) in captions {
          let word = DesktopWords.caption(sent, list: shipped).uppercased()
          for layout in layouts {
            guard let rect = layout.captionBoxes[id] else { continue }
            if id.hasPrefix("stick.") {
              for line in layout.stickCaption(id, word, width: { SurfacePaint.textWidth($0, $1, true) }) {
                let width = SurfacePaint.textWidth(line.text, line.size, true)
                measured += 1
                if width > line.room / 0.98 || line.size < layout.captionFloor - 0.01 {
                  problems.insert("\(tag) \(id): \(line.text) is \(Int(width)) wide at \(line.size) in \(Int(line.room))")
                }
              }
              continue
            }
            let base = rect.height * 0.8
            let size = max(rect.height * 0.45, min(base, base * rect.width / max(1, SurfacePaint.textWidth(word, base, true))))
            let width = SurfacePaint.textWidth(word, size, true)
            measured += 1
            if width > rect.width / 0.98 { problems.insert("\(tag) \(id): \(word) is \(Int(width)) wide in \(Int(rect.width))") }
          }
        }
      }
    }
    XCTAssertGreaterThan(measured, 1000)
    XCTAssert(problems.isEmpty, problems.sorted().joined(separator: "\n"))
  }

  /// No caption is printed over a printed name (SELECT, MENU, START, L3, R3, the shoulders', the
  /// brand), a key, a button, a well or another caption, and a stick's stays on the body: the
  /// built-in presets and a person's own long captions, in the languages with the longest words and
  /// in Arabic, on the 6.9-inch iPhone, the smallest landscape iPhone and the default canvas, with
  /// L2 and R2 inside and on top.
  @MainActor func testCaptionsKeepClearOfThePrintedNamesKeysAndEachOther() throws {
    let (shipped, _, _) = try shippedList()
    let language = L10n.choice
    defer { L10n.choose(language) }
    let screens: [(String, ScreenFit)] = [("default", ScreenFit())] + [("6.9", CGSize(width: 874, height: 402)), ("SE", CGSize(width: 667, height: 375))].map { name, size in
      (name, ScreenFit.fitting(UIView(frame: CGRect(origin: .zero, size: size)), height: 450, minWidth: 940, minAspect: ScreenFit.padMinAspect))
    }
    var problems = [String](), checked = 0
    for tag in ["en", "fi", "fr", "fr-CA", "de", "ru", "ml", "ja", "ar"] {
      XCTAssertTrue(L10n.choose(tag), tag)
      for (screen, fit) in screens {
        for triggers in [PadLayout.Triggers.inner, .stacked] {
          for (named, complete, two, analog) in [("full", true, false, false), ("stick", false, false, true), ("two", false, true, false), ("classic", false, false, false)] {
            let layout = PadLayout.make(complete: complete, twoButtons: two, analog: analog, triggers: triggers, screen: fit)
            let body = layout.bodyPath()
            for captions in Self.builtInCaptions {
              var drawn: [(String, CGRect)] = []
              for (id, sent) in captions.sorted(by: { $0.key < $1.key }) {
                guard let rect = layout.captionBoxes[id] else { continue }
                let word = DesktopWords.caption(sent, list: shipped).uppercased()
                if id.hasPrefix("stick.") {
                  for line in layout.stickCaption(id, word, width: { SurfacePaint.textWidth($0, $1, true) }) {
                    let r = SurfacePaint.labelInk(line.text, line.center.x, line.center.y, line.size, pixel: true, maxWidth: line.room)
                    drawn.append((id, r))
                    for corner in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)] where !body.contains(corner) {
                      problems.append("\(tag) \(screen) \(named) \(triggers) \(id) '\(line.text)' leaves the body")
                      break
                    }
                  }
                } else {
                  let base = rect.height * 0.8, size = max(rect.height * 0.45, min(base, base * rect.width / max(1, SurfacePaint.textWidth(word, base, true))))
                  let ink = SurfacePaint.labelInk(word, rect.midX, rect.midY, size, pixel: true, maxWidth: rect.width)
                  let x = PadLayout.captionCenterX(rect, ink: ink, shapes: layout.printedShapes(besides: id, dish: !id.hasPrefix("face."), captions: false))
                  drawn.append((id, ink.offsetBy(dx: x - rect.midX, dy: 0)))
                }
              }
              for (i, (id, ink)) in drawn.enumerated() {
                checked += 1
                // Touching (half a unit) is not overlapping: L2's and R2's captions sit against their wells by design.
                let r = ink.insetBy(dx: 0.5, dy: 0.5)
                for shape in layout.printedShapes(besides: id, dish: !id.hasPrefix("face."), captions: false) where shape.meets(r) {
                  problems.append("\(tag) \(screen) \(named) \(triggers) \(id) at \(r.integral) meets \(shape)")
                }
                for (other, o) in drawn[(i + 1)...] where other != id && o.insetBy(dx: 0.5, dy: 0.5).intersects(r) {
                  problems.append("\(tag) \(screen) \(named) \(triggers) \(id) meets the caption of \(other)")
                }
              }
            }
          }
        }
      }
    }
    XCTAssertGreaterThan(checked, 3000)
    XCTAssert(problems.isEmpty, Array(Set(problems)).sorted().prefix(80).joined(separator: "\n"))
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
