import XCTest
import CoreText
#if canImport(UIKit)
import UIKit
private typealias TestFont = UIFont
#else
import AppKit
private typealias TestFont = NSFont
#endif
@testable import ControllerPlus

/// The app's words in other languages: which catalog a phone's languages choose, English as the
/// fallback for every message, placeholders that may move, and values that are never rewritten.
final class LocalizationTests: XCTestCase {
  private func pick(_ preferred: [String], have: Set<String> = Set(L10n.tags)) -> String {
    L10n.resolve(preferred: preferred) { have.contains($0) }
  }

  func testEveryContractLanguageChoosesItself() {
    for tag in L10n.tags { XCTAssertEqual(pick([tag]), tag, tag) }
    XCTAssertEqual(L10n.tags.count, 61)
    XCTAssertEqual(Set(L10n.tags).count, 61)
  }

  func testEnglishInAnyRegionIsEnglish() {
    for id in ["en", "en-US", "en-GB", "en-AU", "en-IN", "en_CA", "en-001"] { XCTAssertEqual(pick([id, "de"]), "en", id) }
  }

  func testChineseScriptsAndHongKong() {
    XCTAssertEqual(pick(["zh-Hans-CN"]), "zh-Hans")
    XCTAssertEqual(pick(["zh-CN"]), "zh-Hans")
    XCTAssertEqual(pick(["zh-SG"]), "zh-Hans")
    XCTAssertEqual(pick(["zh"]), "zh-Hans")
    XCTAssertEqual(pick(["zh-Hant-TW"]), "zh-Hant")
    XCTAssertEqual(pick(["zh-TW"]), "zh-Hant")
    XCTAssertEqual(pick(["zh-Hant-HK"]), "zh-Hant-HK")
    XCTAssertEqual(pick(["zh-HK"]), "zh-Hant-HK")
    XCTAssertEqual(pick(["zh-Hant-MO"]), "zh-Hant-HK")
    XCTAssertEqual(pick(["yue-Hant-HK"]), "zh-Hant-HK")
    // A missing Hong Kong catalog falls to Taiwan's Traditional Chinese, never to Simplified.
    XCTAssertEqual(pick(["zh-Hant-HK"], have: ["zh-Hant", "zh-Hans"]), "zh-Hant")
    XCTAssertEqual(pick(["zh-Hant-TW"], have: ["zh-Hans"]), "en")
  }

  func testSpanishPortugueseAndFrenchRegions() {
    XCTAssertEqual(pick(["es-ES"]), "es")
    XCTAssertEqual(pick(["es"]), "es")
    for id in ["es-MX", "es-US", "es-419", "es-AR", "es-CO", "es_CL"] { XCTAssertEqual(pick([id]), "es-419", id) }
    XCTAssertEqual(pick(["es-MX"], have: ["es"]), "es")
    XCTAssertEqual(pick(["pt-BR"]), "pt-BR")
    XCTAssertEqual(pick(["pt"]), "pt-BR")
    XCTAssertEqual(pick(["pt-PT"]), "pt-PT")
    XCTAssertEqual(pick(["pt-AO"]), "pt-PT")
    XCTAssertEqual(pick(["pt-PT"], have: ["pt-BR"]), "pt-BR")
    XCTAssertEqual(pick(["fr-CA"]), "fr-CA")
    XCTAssertEqual(pick(["fr-FR"]), "fr")
    XCTAssertEqual(pick(["fr-BE"]), "fr")
    XCTAssertEqual(pick(["fr-CA"], have: ["fr"]), "fr")
  }

  func testOldAndAlternativeLanguageCodes() {
    XCTAssertEqual(pick(["nb-NO"]), "nb")
    XCTAssertEqual(pick(["no"]), "nb")
    XCTAssertEqual(pick(["nn-NO"]), "nb")
    XCTAssertEqual(pick(["in-ID"]), "id")
    XCTAssertEqual(pick(["id"]), "id")
    XCTAssertEqual(pick(["iw-IL"]), "he")
    XCTAssertEqual(pick(["he"]), "he")
    XCTAssertEqual(pick(["tl-PH"]), "fil")
    XCTAssertEqual(pick(["fil"]), "fil")
    XCTAssertEqual(pick(["pa-Arab-PK", "ur"]), "ur")
    XCTAssertEqual(pick(["pa-Guru-IN"]), "pa")
    XCTAssertEqual(pick(["sr-Cyrl-RS"]), "sr")
    XCTAssertEqual(pick(["de-DE@rg=chzzzz"]), "de")
    XCTAssertEqual(pick(["de-u-co-phonebk"]), "de")
  }

  func testUnsupportedLanguageTriesTheNextPreferredThenEnglish() {
    XCTAssertEqual(pick(["gd-GB", "cy", "de-AT", "fr"]), "de")
    XCTAssertEqual(pick(["gd-GB", "cy"]), "en")
    XCTAssertEqual(pick([]), "en")
    // A supported language whose catalog is not in the bundle yet is skipped.
    XCTAssertEqual(pick(["ja-JP", "ko-KR"], have: ["ko"]), "ko")
    XCTAssertEqual(pick(["ja-JP"], have: []), "en")
  }

  func testEnglishPassesEveryMessageThrough() {
    let en = L10n.Catalog(tag: "en", table: ["SCAN QR": "should not be used"])
    XCTAssertEqual(en.text("SCAN QR"), "SCAN QR")
    XCTAssertEqual(en.format("Next {0}/{1}", ["2", "5"]), "Next 2/5")
    XCTAssertFalse(en.isRightToLeft)
    XCTAssertEqual(L10n.describe(3), "3")
    XCTAssertEqual(L10n.describe(2.0), "2")
  }

  func testMissingKeysFallBackToEnglishOneByOne() {
    let de = L10n.Catalog(tag: "de", table: ["Back": "Zurück", "Empty": ""])
    XCTAssertEqual(de.text("Back"), "Zurück")
    XCTAssertEqual(de.text("Forward"), "Forward")
    XCTAssertEqual(de.text("Empty"), "Empty")
    XCTAssertEqual(de.text(""), "")
  }

  func testCapitalsFindASentenceCaseEntryInTheLanguagesOwnCase() {
    let tr = L10n.Catalog(tag: "tr", table: ["Edit": "düzenle"])
    XCTAssertEqual(tr.text("EDIT"), "DÜZENLE")
    let tr2 = L10n.Catalog(tag: "tr", table: ["Link": "bağlantı i"])
    XCTAssertEqual(tr2.text("LINK"), "BAĞLANTI İ")
    XCTAssertEqual(tr2.text("Link"), "bağlantı i")
  }

  func testPlaceholdersMayMoveAndABrokenTemplateIsNotUsed() {
    let ja = L10n.Catalog(tag: "ja", table: [
      "Page {0} of {1}": "{1}ページ中{0}ページ",
      "Waiting for {0} to let you in.": "{1}を待っています",
      "{0} removed this phone.": "このスマホは削除されました",
      "PLAYED {0} DAYS AGO": "{0}日前 {0}",
    ])
    XCTAssertEqual(ja.format("Page {0} of {1}", ["2", "5"]), "5ページ中2ページ")
    XCTAssertEqual(ja.format("Waiting for {0} to let you in.", ["Desk"]), "Waiting for Desk to let you in.")
    XCTAssertEqual(ja.format("{0} removed this phone.", ["Desk"]), "Desk removed this phone.")
    XCTAssertEqual(ja.format("PLAYED {0} DAYS AGO", ["3"]), "3日前 3")
    XCTAssertEqual(L10n.placeholders("{1} and {0} and {1}"), [0, 1])
    XCTAssertEqual(L10n.placeholders("{} {x} {123} {"), [])
  }

  func testValuesAreNeverSearchedOrRewritten() {
    let de = L10n.Catalog(tag: "de", table: ["{0} · connected": "{0} · verbunden", "Back": "Zurück", "{1}": "x"])
    // A value that looks like a placeholder, a key or a template stays exactly as given.
    XCTAssertEqual(de.format("{0} · connected", ["{1}"]), "{1} · verbunden")
    XCTAssertEqual(de.format("{0} · connected", ["Back"]), "Back · verbunden")
    XCTAssertEqual(de.format("{0} · connected", ["{0} · connected"]), "{0} · connected · verbunden")
    XCTAssertEqual(L10n.fill("{0}{1}", ["{1}", "a"], isolate: false), "{1}a")
    // A placeholder with no value stays as written; extra values are ignored.
    XCTAssertEqual(L10n.fill("{0} {2}", ["a", "b"], isolate: false), "a {2}")
    XCTAssertEqual(L10n.fill("{0}", ["a", "b"], isolate: false), "a")
  }

  func testRightToLeftIsolatesValuesOnly() {
    for tag in ["ar", "fa", "he", "ur"] { XCTAssertTrue(L10n.Catalog(tag: tag, table: [:]).isRightToLeft, tag) }
    for tag in ["en", "de", "ja", "zh-Hant-HK", "pa"] { XCTAssertFalse(L10n.Catalog(tag: tag, table: [:]).isRightToLeft, tag) }
    let ar = L10n.Catalog(tag: "ar", table: ["Slow connection: ping {0} ms.": "اتصال بطيء: {0} مللي ثانية."])
    XCTAssertEqual(ar.format("Slow connection: ping {0} ms.", ["120"]), "اتصال بطيء: \u{2068}120\u{2069} مللي ثانية.")
    // Untranslated English inside Arabic keeps the English and still isolates the value.
    XCTAssertEqual(ar.format("Match code {0}", ["4821"]), "Match code \u{2068}4821\u{2069}")
    // Plain lookups carry no marks.
    XCTAssertEqual(ar.text("Back"), "Back")
  }

  /// Laid out right to left, the app's name keeps its plus after the last letter: never +Controller.
  func testTheAppsNameKeepsItsPlusInRightToLeftText() throws {
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let style = NSMutableParagraphStyle(); style.baseWritingDirection = .rightToLeft
    for tag in ["ar", "fa", "he", "ur"] {
      let words = L10n.Catalog(tag: tag, table: try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: resources.appendingPathComponent("Localization/cp-\(tag).json")))))
      var seen = 0
      for value in words.values where value.range(of: "Controller+") != nil && value.utf16.count < 90 {
        for line in value.components(separatedBy: "\n") {
          let text = line as NSString, name = text.range(of: "Controller+"); if name.location == NSNotFound { continue }
          let laid = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: TestFont.systemFont(ofSize: 20), .paragraphStyle: style]))
          let r = CTLineGetOffsetForStringIndex(laid, NSMaxRange(name) - 2, nil), plus = CTLineGetOffsetForStringIndex(laid, NSMaxRange(name) - 1, nil)
          XCTAssertGreaterThan(plus, r, "\(tag): \(line)"); seen += 1
        }
      }
      XCTAssertGreaterThan(seen, 20, tag)
    }
    XCTAssertEqual(L10n.Catalog(tag: "de", table: ["Quit Controller+": "Controller+ beenden"]).text("Quit Controller+"), "Controller+ beenden")
  }

  /// On an Arabic, Hebrew, Persian or Urdu phone the LCD lays the app's own words out right to left, and a game's
  /// own lines in their own direction: the car game's "83 KM/H G3 TILT ON" read "KM/H G3 TILT ON 83" and its
  /// "NITRO [####]" read "[####] NITRO".
  @MainActor func testAGamesLinesKeepTheirOwnDirectionOnARightToLeftPhone() {
    let language = L10n.choice
    defer { L10n.choose(language) }
    /// Where the line's first character is drawn, from the line's left edge, laid out as the LCD lays it out.
    func firstCharacterX(_ s: String, game: Bool) -> CGFloat {
      let direction = CTWritingDirection(rawValue: Int8(LCDScreen.writingDirection(game: game).rawValue))!
      let style = withUnsafePointer(to: direction) { value in
        var setting = CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: value)
        return CTParagraphStyleCreate(&setting, 1)
      }
      let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 12, nil),
        NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style]
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes) as CFAttributedString)
      return CTLineGetOffsetForStringIndex(line, 0, nil)
    }
    for tag in ["ar", "he", "fa", "ur"] {
      XCTAssertTrue(L10n.choose(tag), tag)
      XCTAssertEqual(LCDScreen.writingDirection(game: false), .rightToLeft, tag)
      XCTAssertEqual(LCDScreen.writingDirection(game: true), .natural, tag)
      XCTAssertEqual(firstCharacterX("83 KM/H G3 TILT ON", game: true), 0, accuracy: 0.5, tag)
      XCTAssertGreaterThan(firstCharacterX("83 KM/H G3 TILT ON", game: false), 40, tag)   // what the takes showed
      XCTAssertEqual(firstCharacterX("NITRO [####]", game: true), 0, accuracy: 0.5, tag)
      // A game that writes in the phone's language still reads right to left.
      XCTAssertGreaterThan(firstCharacterX("1 لاعب", game: true), 10, tag)
    }
    XCTAssertTrue(L10n.choose("en"))
    XCTAssertEqual(LCDScreen.writingDirection(game: false), .natural)
  }

  func testCatalogFilesAreFlatStringDictionaries() {
    let data = Data(#"{"Back":"Zurück","Count":3,"Nested":{"a":"b"},"Next {0}":"Weiter {0}"}"#.utf8)
    XCTAssertEqual(L10n.Catalog.table(data), ["Back": "Zurück", "Next {0}": "Weiter {0}"])
    XCTAssertNil(L10n.Catalog.table(Data("[1,2]".utf8)))
    XCTAssertNil(L10n.Catalog.table(Data("not json".utf8)))
  }

  /// The wheel prints a word under each pedal, and a language names both in one script: Tamil and Marathi printed
  /// an English GAS beside their own BRAKE. (The LCD's gauges share the GAS word.)
  func testTheWheelsPedalsAreNamedInOneScript() throws {
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    func latin(_ text: String) -> Bool {
      text.filter(\.isLetter).allSatisfy { c in c.unicodeScalars.first.map { $0.value < 0x250 || (0x1E00...0x1EFF).contains($0.value) } ?? true }
    }
    for tag in L10n.tags where tag != "en" {
      let table = try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: resources.appendingPathComponent("Localization/cp-\(tag).json"))), tag)
      let brake = try XCTUnwrap(table["BRAKE"], tag), gas = try XCTUnwrap(table["GAS"], tag)
      XCTAssertEqual(latin(gas), latin(brake), "\(tag): BRAKE \(brake), GAS \(gas)")
    }
    XCTAssertFalse(latin("கேஸ்")); XCTAssertFalse(latin("गॅस")); XCTAssertTrue(latin("ƏYLƏC")); XCTAssertTrue(latin("PHANH"))
  }

  func testUnspacedScriptsWrapBetweenGraphemesAndSpacedTextIsUnchanged() {
    XCTAssertEqual(ControllerGeometry.wrapUnits("SCAN QR  code").map(\.text), ["SCAN", "QR", "code"])
    XCTAssertTrue(ControllerGeometry.wrapUnits("SCAN QR code").allSatisfy { !$0.glue })
    for text in ["二维码扫描请对准电脑", "コントローラーを接続します", "สแกนคิวอาร์โค้ดบนคอมพิวเตอร์"] {
      let units = ControllerGeometry.wrapUnits(text)
      XCTAssertGreaterThan(units.count, 1, text)
      XCTAssertEqual(units.map(\.text).joined(), text)
      XCTAssertFalse(units[0].glue)
      XCTAssertTrue(units.dropFirst().allSatisfy(\.glue))
      // Narrow room: every line is whole graphemes and the lines join back with no added spaces.
      let fit = ControllerGeometry.fitWrappedText(text, width: 40, height: 400, size: 10) { s, size in CGFloat(s.count) * size }
      XCTAssertGreaterThan(fit.lines.count, 1, text)
      XCTAssertEqual(fit.lines.joined(), text)
    }
    // A family emoji or an accented letter is never split.
    let mixed = "表示👨‍👩‍👧中文é"
    XCTAssertEqual(ControllerGeometry.wrapUnits(mixed).map(\.text).joined(), mixed)
    XCTAssertEqual(ControllerGeometry.wrapUnits(mixed).map(\.text.count).reduce(0, +), mixed.count)
    // English wraps exactly as before: at spaces only.
    let english = ControllerGeometry.fitWrappedText("Click Let in next to this phone", width: 20, height: 400, size: 1) { s, _ in CGFloat(s.count) }
    XCTAssertEqual(english.lines, ["Click Let in next to", "this phone"])
  }

  func testSubmitLabelsKeepWholeCharactersWithinTheLimit() {
    // Within 10 UTF-16 units: unchanged, English included.
    for label in ["SEND", "GUESS", "GÖNDER", "TAHMİN ET", "送信", "ส่ง"] { XCTAssertEqual(L10n.whole(label, units: 10), label) }
    // Over the limit: the longest start of whole characters, never a cut mark or surrogate.
    XCTAssertEqual(L10n.whole("ABCDEFGHI👍", units: 10), "ABCDEFGHI")
    XCTAssertEqual(L10n.whole("ABCDEFGHIe\u{301}", units: 10), "ABCDEFGHI")
    let thai = "ส่งข้อความนี้", cut = L10n.whole(thai, units: 10)
    XCTAssertLessThanOrEqual(cut.utf16.count, 10)
    XCTAssertEqual(Array(cut), Array(Array(thai).prefix(cut.count)))
    XCTAssertEqual(L10n.whole("👨‍👩‍👧‍👦", units: 10), "")
  }

  func testTurkishCapitalsKeepEnglishNamesAndPercentFollowsTheLanguage() {
    let tr = L10n.Catalog(tag: "tr", table: ["Same Wi-Fi": "Aynı Wi-Fi", "Play on Windows and Linux": "Windows ve Linux'ta oyna", "Shape": "Şekil"])
    XCTAssertEqual(tr.keptNames, ["Linux", "Wi-Fi", "Windows"])
    XCTAssertEqual(tr.text("SAME WI-FI"), "AYNI WI-FI")
    let names = tr.keptNames + ["Classic", "Midnight Six"]
    func caps(_ s: String) -> String { L10n.capitals(s, locale: tr.locale, keeping: names) }
    XCTAssertEqual(caps("Classic"), "CLASSIC")
    XCTAssertEqual(caps("Midnight Six ekran"), "MIDNIGHT SIX EKRAN")
    XCTAssertEqual(caps("Windows'ta bilgisayarın için"), "WINDOWS'TA BİLGİSAYARIN İÇİN")
    XCTAssertEqual(caps("hello@controller.plus veya controller.plus/privacy için"), "HELLO@CONTROLLER.PLUS VEYA CONTROLLER.PLUS/PRIVACY İÇİN")
    XCTAssertEqual(caps("Klasik ilk Classical"), "KLASİK İLK CLASSİCAL")
    XCTAssertEqual(L10n.Catalog(tag: "de", table: ["Same Wi-Fi": "Gleiches Wi-Fi"]).keptNames, [])
    XCTAssertEqual(L10n.percent(40, tag: "tr"), "%40")
    XCTAssertEqual(L10n.percent(40, tag: "en"), "40%")
    XCTAssertTrue(L10n.percent(40, tag: "ar").contains("40"))
  }

  func testPixelFontsCoverEveryShippedCatalog() throws {
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources")
    let faces = try ["Regular", "Bold"].map { weight -> CharacterSet in
      let url = resources.appendingPathComponent("Silkscreen-\(weight).ttf")
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
      let face = try XCTUnwrap(TestFont(name: "Silkscreen-\(weight)", size: 16))
      return CTFontCopyCharacterSet(face as CTFont) as CharacterSet
    }
    let covered = faces[0].intersection(faces[1])
    for tag in L10n.tags where tag != "en" {
      let url = resources.appendingPathComponent("Localization/cp-\(tag).json")
      let entries = try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: url)))
      let locale = Locale(identifier: tag)
      let letters = Set(entries.values.joined().unicodeScalars)
      let caps = Set(entries.values.joined().uppercased(with: locale).unicodeScalars)
      let missing = letters.union(caps).filter { scalar in
        let p = scalar.properties
        return !p.isVariationSelector && !covered.contains(scalar) &&
          (p.isAlphabetic || p.numericType != nil || p.generalCategory == .nonspacingMark || p.generalCategory == .spacingMark)
      }
      XCTAssertTrue(missing.isEmpty, "\(tag) missing \(missing)")
    }
  }

  func testSilkscreenHasEveryTurkishLetterAndDotsItsSmallIOnlyInTurkishText() throws {
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let catalog = try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: resources.appendingPathComponent("Localization/cp-tr.json"))))
    for weight in ["Regular", "Bold"] {
      let url = resources.appendingPathComponent("Silkscreen-\(weight).ttf")
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
      let font = try XCTUnwrap(TestFont(name: "Silkscreen-\(weight)", size: 12))
      let covered = CTFontCopyCharacterSet(font as CTFont) as CharacterSet
      let missing = Set(catalog.values.flatMap(\.unicodeScalars).filter { ($0.properties.isAlphabetic || $0.properties.numericType != nil) && !covered.contains($0) })
      XCTAssertEqual(missing, [], weight)
      // Laid out the way the app's pages lay out text (TextKit), with and without the language.
      func glyph(_ s: String, language: String? = nil) -> String {
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if let language { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language }
        let storage = NSTextStorage(string: s, attributes: attributes), layout = NSLayoutManager()
        let box = NSTextContainer(size: CGSize(width: 400, height: 100))
        layout.addTextContainer(box); storage.addLayoutManager(layout); layout.ensureLayout(for: box)
        guard layout.numberOfGlyphs == 1 else { return "" }
        #if canImport(UIKit)
        let g = layout.glyph(at: 0)
        #else
        let g = layout.cgGlyph(at: 0)
        #endif
        return CTFontCopyGraphicsFont(font as CTFont, nil).name(for: g) as String? ?? ""
      }
      // English and a game's words keep Silkscreen's dotless small i; only text marked as
      // Turkish (the app's own words on its pages) gets the dot.
      XCTAssertEqual(glyph("i"), "i", weight)
      XCTAssertEqual(glyph("i", language: "en"), "i", weight)
      XCTAssertEqual(glyph("i", language: "tr"), "i.loclTRK", weight)
      XCTAssertEqual(glyph("ı", language: "tr"), "dotlessi", weight)
      XCTAssertEqual(glyph("I", language: "tr"), "I", weight)
      XCTAssertEqual(glyph("İ"), "Idotaccent", weight)
    }
  }

  func testTheAppsWordsOnAGameSurfaceArriveInTheLanguagesCapitals() {
    // A game surface paints in capitals by English rules: the trackpad's help and an older
    // game's ink keys arrive in Turkish capitals already; a game's word in them stays English.
    let turkish = L10n.Catalog(tag: "tr", table: ["Blue": "Mavi", "Draw: {0}": "\u{C7}iz: {0}", "Install it for Windows.": "Windows i\u{E7}in kur."])
    XCTAssertEqual(turkish.surfaceCapitals(turkish.text("Blue")), "MAV\u{130}")
    XCTAssertEqual(turkish.surfaceCapitals(turkish.format("Draw: {0}", ["kite".uppercased()])), "\u{C7}\u{130}Z: KITE")
    XCTAssertEqual(turkish.surfaceCapitals(turkish.text("Install it for Windows.")), "WINDOWS \u{130}\u{C7}\u{130}N KUR.")
    let english = L10n.Catalog(tag: "en", table: [:])
    XCTAssertEqual(english.surfaceCapitals(english.text("Blue")), "Blue")
  }

  func testOnlyTheAppsOwnWordsAreMarkedTurkishOnAPage() {
    let text = "Mac, Windows veya Linux bilgisayarına kur: controller.plus/downloads, sonra hello@controller.plus"
    let runs = L10n.ownLetterRuns(text, names: ["Linux", "Windows"]).map { String(text[$0]) }
    XCTAssertEqual(runs, ["Mac, ", " veya ", " bilgisayarına kur: ", ", sonra "])
    XCTAssertEqual(L10n.ownLetterRuns("Windows", names: ["Windows"]), [])
    XCTAssertEqual(L10n.ownLetterRuns("Kişisel bilgisayar", names: ["Windows"]).map { String("Kişisel bilgisayar"[$0]) }, ["Kişisel bilgisayar"])
    // A name inside a word is not a name: "Linuxçu" stays Turkish.
    XCTAssertEqual(L10n.ownLetterRuns("Linuxçu", names: ["Linux"]).count, 1)
  }
  /// A shipped catalog, read from the source tree (as the Silkscreen test reads the font).
  private func shipped(_ tag: String) throws -> L10n.Catalog {
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let table = try XCTUnwrap(L10n.Catalog.table(Data(contentsOf: resources.appendingPathComponent("Localization/cp-\(tag).json"))))
    return L10n.Catalog(tag: tag, table: table)
  }

  func testANameTakesTheLanguagesCapitalsOnlyWhenItHoldsALetterEnglishLacks() throws {
    // The name rule (Catalog.nameIsTheLanguages): in Turkish, a name with ı İ ğ Ğ ş Ş takes Turkish
    // capitals; any other name English ones (MINI PC, never MİNİ PC).
    let turkish = try shipped("tr")
    let kaan = "Kaan adlı kişinin MacBook Pro'su"
    // Alone: a scanned computer's name, a game's label on the player line, a menu row.
    XCTAssertEqual(turkish.nameCapitals(kaan), "KAAN ADLI KİŞİNİN MACBOOK PRO'SU")
    XCTAssertEqual(turkish.nameCapitals("Mini PC"), "MINI PC")
    XCTAssertEqual(turkish.nameCapitals("Gaming Rig"), "GAMING RIG")
    // An English name inside a Turkish one keeps English capitals, as in the app's words.
    XCTAssertEqual(turkish.nameCapitals("Kaan'ın iPhone'u"), "KAAN'IN IPHONE'U")
    // ə is Azerbaijani: a Turkish phone gives such a name English capitals.
    XCTAssertEqual(turkish.nameCapitals("Kərimin noutbuku"), "KƏRIMIN NOUTBUKU")
    // Inside the app's own line: the line in Turkish capitals, the name by the rule.
    func line(_ template: String, _ name: String) -> String { turkish.ownCapitals(turkish.format(template, [name]), naming: [name]) }
    XCTAssertEqual(line("CONNECTING TO {0}", kaan), "BAĞLANIYOR: KAAN ADLI KİŞİNİN MACBOOK PRO'SU")
    XCTAssertEqual(line("CONNECTING TO {0}", "Mini PC"), "BAĞLANIYOR: MINI PC")
    XCTAssertEqual(line("Forgot {0}", kaan), "UNUTULDU: KAAN ADLI KİŞİNİN MACBOOK PRO'SU")
    XCTAssertEqual(line("Forgot {0}", "Gaming Rig"), "UNUTULDU: GAMING RIG")
    XCTAssertEqual(line("Disconnect from {0}", "Mini PC"), "MINI PC BAĞLANTISINI KES")
    XCTAssertEqual(line("play on {0}", "Mini PC"), "MINI PC ÜZERİNDE OYNA")
    XCTAssertEqual(line("Could not reach {0} on this Wi-Fi.", "Mini PC"), "BU WI-FI AĞINDA MINI PC İLE BAĞLANTI KURULAMADI.")
    // The text keeps the name as written; without its name, the line is the app's words throughout.
    XCTAssertEqual(turkish.format("Forgot {0}", ["Mini PC"]), "Unutuldu: Mini PC")
    XCTAssertEqual(turkish.ownCapitals("Unutuldu: Mini PC"), "UNUTULDU: MİNİ PC")
    // A name counts as a whole word only, the longest first.
    XCTAssertEqual(turkish.ownCapitals("Mini Minibüs", naming: ["Mini"]), "MINI MİNİBÜS")
    XCTAssertEqual(turkish.ownCapitals("Mini PC 2 bağlı", naming: ["Mini", "Mini PC 2"]), "MINI PC 2 BAĞLI")
    // A page marks a name with such a letter as Turkish and one without as English, in the app's
    // words and in English diagnostics (the connection steps, the report's details).
    func marked(_ parts: [L10n.Part]) -> [String] { parts.map { ($0.own ? "+" : "-") + $0.text } }
    XCTAssertEqual(marked(turkish.parts("Unutuldu: Mini PC", own: true, names: ["Mini PC"])), ["+Unutuldu: ", "-Mini PC"])
    XCTAssertEqual(marked(turkish.parts("Unutuldu: " + kaan, own: true, names: [kaan])), ["+Unutuldu: " + kaan])
    XCTAssertEqual(marked(turkish.parts("Could not reach \(kaan) on this Wi-Fi. Could not reach Mini PC.", own: false, names: [kaan, "Mini PC"])),
                   ["-Could not reach ", "+" + kaan, "- on this Wi-Fi. Could not reach Mini PC."])
    XCTAssertEqual([kaan, "Mini PC"].map { turkish.namePart($0).own }, [true, false])
    XCTAssertEqual(turkish.capitals(of: turkish.parts("Unutuldu: Mini PC", own: true, names: ["Mini PC"])), "UNUTULDU: MINI PC")
    // A game surface paints in English capitals: a Turkish-lettered name arrives in Turkish ones,
    // any other as written.
    XCTAssertEqual(turkish.surfaceName(kaan), "KAAN ADLI KİŞİNİN MACBOOK PRO'SU")
    XCTAssertEqual(turkish.surfaceName("Mini PC"), "Mini PC")
    // A language whose capitals are English ones capitalizes a name as before: one part, its own.
    let german = try shipped("de")
    XCTAssertEqual(german.nameCapitals("Mini PC"), "MINI PC")
    XCTAssertTrue(german.namePart("Mini PC").own)
    XCTAssertEqual(marked(german.parts("Could not reach Mini PC.", own: false, names: ["Mini PC"])), ["-Could not reach Mini PC."])
    XCTAssertEqual(german.surfaceName("Mini PC"), "Mini PC")
    // English as before.
    let english = L10n.Catalog(tag: "en", table: [:])
    XCTAssertEqual(english.nameCapitals("Mini PC"), "MINI PC")
    XCTAssertEqual(english.nameCapitals(kaan), "KAAN ADLI KIŞININ MACBOOK PRO'SU")
    XCTAssertEqual(english.ownCapitals(english.format("CONNECTING TO {0}", ["Mini PC"]), naming: ["Mini PC"]), "CONNECTING TO MINI PC")
    XCTAssertEqual(english.ownCapitals(english.format("Forgot {0}", [kaan]), naming: [kaan]), "FORGOT KAAN ADLI KIŞININ MACBOOK PRO'SU")
    XCTAssertEqual(marked(english.parts("Forgot Mini PC", own: true, names: ["Mini PC"])), ["+Forgot Mini PC"])
    XCTAssertEqual(english.surfaceName(kaan), kaan)
  }

  func testThePlayersOwnNameFollowsThePhonesLanguage() throws {
    // The player's own name is the person's own words, typed on this phone: it takes the phone's
    // language wherever it shows (Catalog.playerPart). Common Turkish names have only the dotted
    // i, and ELIF would read as a different letter.
    let turkish = try shipped("tr")
    // The player line: the Remote shows the player's own name, with the player number while playing.
    XCTAssertEqual(turkish.playerLine("Elif · P2", isName: false), "ELİF · P2")
    XCTAssertEqual(turkish.playerLine("Emir", isName: false), "EMİR")
    // Player, the app's English name for a player who gives none, keeps English capitals; the
    // app's own word for one reads in Turkish.
    XCTAssertFalse(turkish.playerPart("Player").own)
    XCTAssertEqual(turkish.playerLine("Player · P2", isName: !turkish.playerPart("Player").own), "PLAYER · P2")
    XCTAssertEqual(turkish.playerCapitals(turkish.text("Player")), "OYUNCU")
    // A game's label for the player is the game's name for them: the name rule.
    XCTAssertEqual(turkish.playerLine("Emir", isName: true), "EMIR")
    // The Settings Name row, Welcome back, and the name editor's page (the whole name in Turkish
    // letter forms, so its i draws dotted).
    XCTAssertEqual(turkish.playerCapitals("Elif"), "ELİF")
    XCTAssertEqual(turkish.ownCapitals(turkish.format("Welcome back, {0}", ["Elif"])), "TEKRAR HOŞ GELDİN, ELİF")
    XCTAssertTrue(turkish.playerPart("Elif").own)
    XCTAssertEqual(L10n.ownLetterRuns("Elif", names: turkish.keptNames).map { String("Elif"[$0]) }, ["Elif"])
    // The catalog's English names in it stay English, as in the app's words.
    XCTAssertEqual(turkish.playerCapitals("Elif'in iPhone'u"), "ELİF'İN IPHONE'U")
    // Names from elsewhere keep the name rule: a computer's name still reads MINI PC.
    XCTAssertEqual(turkish.nameCapitals("Mini PC"), "MINI PC")
    XCTAssertEqual(turkish.ownCapitals(turkish.format("CONNECTING TO {0}", ["Mini PC"]), naming: ["Mini PC"]), "BAĞLANIYOR: MINI PC")
    // English as before.
    let english = L10n.Catalog(tag: "en", table: [:])
    XCTAssertEqual(english.playerLine("Elif · P2", isName: false), "ELIF · P2")
    XCTAssertEqual(english.playerLine("Player · P2", isName: true), "PLAYER · P2")
    XCTAssertEqual(english.playerCapitals("Elif"), "ELIF")
    XCTAssertEqual(english.ownCapitals(english.format("Welcome back, {0}", ["Elif"])), "WELCOME BACK, ELIF")
  }

  func testWhatThePlayerTypesFollowsTheLanguage() throws {
    // A game surface draws typed text in capitals: in the app's language, as the player types in
    // their own (Catalog.typedCapitals).
    XCTAssertEqual(try shipped("tr").typedCapitals("şiir"), "ŞİİR")
    XCTAssertEqual(try shipped("az").typedCapitals("şiir"), "ŞİİR")
    XCTAssertEqual(try shipped("de").typedCapitals("straße"), "STRASSE")
    // English as before.
    XCTAssertEqual(L10n.Catalog(tag: "en", table: [:]).typedCapitals("şiir"), "ŞIIR")
  }

  func testAzerbaijaniNamesAlsoCountItsSchwa() throws {
    let azerbaijani = try shipped("az")
    XCTAssertEqual(azerbaijani.nameCapitals("Kərimin noutbuku"), "KƏRİMİN NOUTBUKU")
    XCTAssertEqual(azerbaijani.nameCapitals("Mini PC"), "MINI PC")
    func line(_ template: String, _ name: String) -> String { azerbaijani.ownCapitals(azerbaijani.format(template, [name]), naming: [name]) }
    XCTAssertEqual(line("CONNECTING TO {0}", "Kərimin noutbuku"), "KƏRİMİN NOUTBUKU İLƏ BAĞLANTI QURULUR")
    XCTAssertEqual(line("CONNECTING TO {0}", "Mini PC"), "MINI PC İLƏ BAĞLANTI QURULUR")
    XCTAssertEqual(line("Forgot {0}", "Mini PC"), "MINI PC UNUDULDU")
  }

  func testAWrappedBoxKeepsItsLastTwoWordsTogether() {
    XCTAssertEqual("NO COMPUTER YET? GET THE FREE APP FOR MAC, WINDOWS AND LINUX.".keepingLastWordsTogether,
                   "NO COMPUTER YET? GET THE FREE APP FOR MAC, WINDOWS AND\u{A0}LINUX.")
    // Every paragraph on its own; two words, one word and a trailing space stay as they are.
    XCTAssertEqual("ONE TWO THREE\nFOUR FIVE SIX".keepingLastWordsTogether, "ONE TWO\u{A0}THREE\nFOUR FIVE\u{A0}SIX")
    XCTAssertEqual("TWO WORDS".keepingLastWordsTogether, "TWO WORDS")
    XCTAssertEqual("ALONE".keepingLastWordsTogether, "ALONE")
    XCTAssertEqual("ENDS WITH A SPACE ".keepingLastWordsTogether, "ENDS WITH A SPACE ")
    // Turkish: \u{DC}CRETS\u{130}Z UYGULAMAYI \u{130}ND\u{130}R. keeps its last pair; a pair longer than a short line stays free.
    XCTAssertEqual("\u{DC}CRETS\u{130}Z UYGULAMAYI \u{130}ND\u{130}R.".keepingLastWordsTogether, "\u{DC}CRETS\u{130}Z UYGULAMAYI\u{A0}\u{130}ND\u{130}R.")
    XCTAssertEqual("BIR IKI UCUNCUKELIME DORDUNCUKELIME".keepingLastWordsTogether, "BIR IKI UCUNCUKELIME DORDUNCUKELIME")
  }
}

#if canImport(UIKit)
/// Pictures of the name and text rules on the glass, Turkish beside English, drawn by the app's
/// own views: TR_NAMES_OUT=<folder> (TEST_RUNNER_TR_NAMES_OUT through xcodebuild) writes them, with
/// each screen's words in words.txt. A name from elsewhere takes Turkish capitals only with a
/// letter English lacks; the player's own name and typed text follow the app's language; a
/// keyboard layout prints its letters in its own; a game's mode name keeps English capitals.
final class TurkishGlassPictureTests: XCTestCase {
  private func descendants(_ view: UIView) -> [UIView] { view.subviews + view.subviews.flatMap(descendants) }
  @MainActor func testTurkishBesideEnglishOnTheGlass() throws {
    guard let path = ProcessInfo.processInfo.environment["TR_NAMES_OUT"] else { throw XCTSkip("TR_NAMES_OUT is not set") }
    let folder = URL(fileURLWithPath:path,isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    var words: [String] = []
    func save(_ view: UIView, _ name: String, _ shown: [String]) throws {
      func lay(_ v: UIView) { v.setNeedsLayout(); v.layoutIfNeeded(); v.setNeedsDisplay(); v.layer.displayIfNeeded(); v.subviews.forEach(lay) }
      lay(view)
      let format = UIGraphicsImageRendererFormat(); format.scale = 3; format.opaque = true
      let image = UIGraphicsImageRenderer(size:view.bounds.size,format:format).image { view.layer.render(in:$0.cgContext) }
      try XCTUnwrap(image.pngData()).write(to:folder.appendingPathComponent(name+".png"))
      words.append(name+": "+shown.joined(separator:" | "))
    }
    func painted(_ screen: LCDScreen) -> [String] { screen.setNeedsDisplay(); screen.layer.displayIfNeeded(); return screen.paintedLines.map(\.text) }
    func notice(_ screen: LCDScreen) -> [String] { screen.noticeView.layoutIfNeeded(); return screen.noticeView.isHidden ? [] : screen.noticeView.pages }
    let macbook = "Kaan adl\u{131} ki\u{15F}inin MacBook Pro'su", mini = "Mini PC"
    let language = L10n.choice, mode = ControllerMode.saved, player = UserDefaults.standard.string(forKey:"player-name")
    func computer(_ id: String, _ name: String, _ os: String, _ last: Date) -> RememberedComputer {
      RememberedComputer(id:id,name:name,os:os,host:"127.0.0.1",port:1,path:"/",fingerprint:"",origin:"",lastUsed:last)
    }
    defer {
      L10n.choose(language); ControllerMode.saved = mode
      if let player { UserDefaults.standard.set(player,forKey:"player-name") } else { UserDefaults.standard.removeObject(forKey:"player-name") }
      ComputerStore.remove("tr-names-macbook"); ComputerStore.remove("tr-names-mini")
    }
    UserDefaults.standard.set("Elif",forKey:"player-name")
    for tag in ["tr","en"] {
      XCTAssertTrue(L10n.choose(tag))
      let turkish = tag == "tr"
      ComputerStore.save(computer("tr-names-macbook",macbook,"macOS",Date()),secret:"tr-names")
      ComputerStore.save(computer("tr-names-mini",mini,"Windows",Date().addingTimeInterval(-3*86400)),secret:"tr-names")
      var open: [GameViewController] = []
      defer { open.forEach { $0.session.close() } }
      func controller(_ kind: ControllerMode, _ size: CGSize) -> GameViewController {
        ControllerMode.saved = kind
        let c = GameViewController(); c.loadViewIfNeeded(); open.append(c)
        c.view.frame = CGRect(origin:.zero,size:size); c.view.layoutIfNeeded()
        return c
      }
      let tall = CGSize(width:402,height:874), wide = CGSize(width:874,height:402)

      // The Remote's player line: the player's own name, in the app's language.
      let remoteGame = controller(.remote,tall)
      remoteGame.render(["kind":"remote"]); remoteGame.view.layoutIfNeeded()
      let remote = try XCTUnwrap(descendants(remoteGame.view).compactMap { $0 as? RemoteView }.first)
      // The mode's name shows first, over the glass (its page timer needs a window); a passing
      // notice clears it, as after its time, and leaves the player line under it.
      remoteGame.session.showIssue(.make("J5")); remoteGame.session.showIssue(nil)
      remoteGame.view.layoutIfNeeded()
      let line = painted(remote.screen)
      XCTAssertTrue(line.contains { $0.contains(turkish ? "EL\u{130}F" : "ELIF") },line.joined(separator:" | "))
      try save(remoteGame.view,"\(tag)-01-remote-player-elif",line)
      // G2 on the Remote: the game went quiet.
      remoteGame.session.closed = false; remoteGame.session.ready = true
      remoteGame.session.receiveRoomState(["room":["host":false]]); remoteGame.view.layoutIfNeeded()
      let remoteG2 = notice(remote.screen)
      XCTAssertTrue(remoteG2.joined(separator:" ").contains(turkish ? "GER\u{130} D\u{D6}NMES\u{130} BEKLEN\u{130}YOR." : "WAITING FOR IT TO RETURN."),remoteG2.joined(separator:" | "))
      try save(remoteGame.view,"\(tag)-02-remote-G2",remoteG2)

      // Computers: the home's line names the last one, and My computers lists both.
      let home = controller(.gamepad,wide)
      try save(home.view,"\(tag)-03-home-last-computer-macbook",painted(home.pad.screen))
      ComputerStore.save(computer("tr-names-mini",mini,"Windows",Date().addingTimeInterval(60)),secret:"tr-names")
      let homeMini = controller(.gamepad,wide)
      try save(homeMini.view,"\(tag)-04-home-last-computer-mini-pc",painted(homeMini.pad.screen))
      ComputerStore.save(computer("tr-names-mini",mini,"Windows",Date().addingTimeInterval(-3*86400)),secret:"tr-names")
      let list = controller(.gamepad,wide)
      list.pad.onMenu?()
      let menu = try XCTUnwrap(list.pad.screen.menu)
      menu.cursor = try XCTUnwrap(menu.rows.firstIndex { $0.title == "My computers" })
      list.pad.screen.confirm(); list.view.layoutIfNeeded()
      let rows = painted(list.pad.screen)
      XCTAssertTrue(rows.contains { $0.contains(turkish ? "KAAN ADLI K\u{130}\u{15E}\u{130}N\u{130}N" : "KAAN ADLI KI\u{15E}ININ") },rows.joined(separator:" | "))
      XCTAssertTrue(rows.contains { $0.contains("MINI PC") },rows.joined(separator:" | "))
      try save(list.view,"\(tag)-05-my-computers",rows)

      // A game's own mode name keeps English capitals; then G2 on the gamepad.
      let game = controller(.gamepad,wide)
      game.render(["kind":"gamepad","modeName":"Mini Golf"]); game.view.layoutIfNeeded()
      XCTAssertEqual(game.pad.screen.notice?.shownText,"MINI GOLF")
      try save(game.view,"\(tag)-06-mode-name-mini-golf",[game.pad.screen.notice?.shownText ?? ""]+notice(game.pad.screen))
      game.session.closed = false; game.session.ready = true
      game.session.receiveRoomState(["room":["host":false]]); game.view.layoutIfNeeded()
      try save(game.view,"\(tag)-07-gamepad-G2",[game.pad.screen.notice?.shownText ?? ""]+notice(game.pad.screen))

      // The report page: typed words in the app's language, the English and Turkish layouts.
      let report = ProblemReport(app:"Controller+",version:"1",build:"1",os:"iOS",device:"Phone",network:"Wi-Fi",target:macbook,hostVersion:"1",route:"Direct",player:"1",mode:"Gamepad",issue:nil,journal:ConnectionJournal())
      let panel = SupportController(page:.report,report:report); panel.loadViewIfNeeded()
      panel.view.frame = CGRect(origin:.zero,size:tall); panel.view.layoutIfNeeded()
      try XCTUnwrap(descendants(panel.view).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "report-edit" }).sendActions(for:.touchUpInside)
      panel.view.layoutIfNeeded()
      let editor = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? LCDDocument }.first { $0.accessibilityIdentifier == "report-body" })
      let keys = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? ReportKeyboard }.first)
      // Typed under the first question, key by key: "Tuşlar bazen gitmiyor" (the keys sometimes
      // do nothing).
      let typed = "Tu\u{15F}lar bazen gitmiyor", under = (editor.text as NSString).range(of:"\n").location
      XCTAssertNotEqual(under,NSNotFound)
      editor.selectedRange = NSRange(location:under+1,length:0)
      for letter in typed.map(String.init) { keys.onKey?(letter == " " ? BoardKey(kind:"space") : BoardKey(kind:"char",text:letter)) }
      XCTAssertTrue(editor.text.contains("\n"+typed+"\n"),editor.text)
      keys.language = "en"; panel.view.layoutIfNeeded()
      try save(panel.view,"\(tag)-08-report-typed-english-layout",[L10n.typedCapitals(typed)])
      keys.language = "tr"; panel.view.layoutIfNeeded()
      try save(panel.view,"\(tag)-09-report-typed-turkish-layout",[L10n.typedCapitals(typed)])

      // A game's keyboard (a word game asking for Turkish): typed text and both layouts.
      let surface = GameSurfaceView(frame:CGRect(origin:.zero,size:wide)); surface.playerLanguage = tag
      XCTAssertTrue(surface.show(["v":1,"id":"entry","root":["type":"column","children":[["type":"lcd","entry":true,"title":"Your word"],["type":"keyboard","charset":"text","language":"tr"]]]]))
      surface.layoutIfNeeded()
      let part = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keyboard" })
      func tap(_ match: (BoardKey) -> Bool, _ id: String) throws {
        let key = try XCTUnwrap(surface.boardKeys(part).first { match($0.key) },id), at = CGPoint(x:key.rect.midX,y:key.rect.midY)
        surface.beginTouch(id,at:at); surface.endTouch(id,at:at)
      }
      for letter in ["\u{15F}","i","i","r"] { try tap({ $0.kind == "char" && $0.text == letter },letter) }
      XCTAssertEqual(surface.text.value,"\u{15F}iir")
      XCTAssertEqual(L10n.typedCapitals(surface.text.value),turkish ? "\u{15E}\u{130}\u{130}R" : "\u{15E}IIR")
      let printed = { (letter: String) in surface.boardKeys(part).first { $0.key.kind == "char" && $0.key.text == letter }.map { GameSurfaceView.printedLetters($0.key,$0.key.text,language:surface.language) } ?? "" }
      try save(surface,"\(tag)-10-game-keyboard-turkish-layout",[L10n.typedCapitals(surface.text.value),"i key "+printed("i"),"\u{131} key "+printed("\u{131}")])
      try tap({ $0.kind == "language" },"language")
      surface.layoutIfNeeded()
      XCTAssertEqual(surface.language,"en")
      try save(surface,"\(tag)-11-game-keyboard-english-layout",[L10n.typedCapitals(surface.text.value),"i key "+printed("i")])
    }
    try words.joined(separator:"\n").write(to:folder.appendingPathComponent("words.txt"),atomically:true,encoding:.utf8)
  }
}
#endif
