import XCTest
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

  func testCatalogFilesAreFlatStringDictionaries() {
    let data = Data(#"{"Back":"Zurück","Count":3,"Nested":{"a":"b"},"Next {0}":"Weiter {0}"}"#.utf8)
    XCTAssertEqual(L10n.Catalog.table(data), ["Back": "Zurück", "Next {0}": "Weiter {0}"])
    XCTAssertNil(L10n.Catalog.table(Data("[1,2]".utf8)))
    XCTAssertNil(L10n.Catalog.table(Data("not json".utf8)))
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
}
