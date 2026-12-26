import UIKit
import XCTest
@testable import ControllerPlus

/// controller.plus from the phone: a teal WEBSITE / APP key and a SHARE key beside it, in every
/// settings console and on the scanner while no computer is saved.
final class DesktopLinkTests: XCTestCase {
  func testTheWordsLinksAndColourAreExactlyTheOnesAgreed() {
    XCTAssertEqual(DesktopLink.key, "WEBSITE / APP")
    XCTAssertEqual(DesktopLink.shareKey, "SHARE")
    XCTAssertEqual(DesktopLink.shareText, "Turn your phone into a gamepad: get the free Controller+ desktop app at https://controller.plus/?ref=app-share")
    XCTAssertEqual(DesktopLink.openURL.absoluteString, "https://controller.plus/?ref=app-open")
    XCTAssertEqual(DesktopLink.teal, UIColor.hex("#18B4C8"))
  }

  @MainActor func testOpenAndShareUseExactlyThoseAndCountEachWithItsSurface() {
    let saved = (DesktopLink.opener, DesktopLink.sharer, DesktopLink.track)
    defer { (DesktopLink.opener, DesktopLink.sharer, DesktopLink.track) = saved }
    var opened: [URL] = [], shared: [String] = [], events: [(String, [String: Any])] = []
    DesktopLink.opener = { opened.append($0) }; DesktopLink.sharer = { text, _ in shared.append(text) }
    DesktopLink.track = { events.append(($0, $1)) }
    DesktopLink.open(surface: "settings"); DesktopLink.share(surface: "scanner", from: UIView())
    XCTAssertEqual(opened, [DesktopLink.openURL]); XCTAssertEqual(shared, [DesktopLink.shareText])
    XCTAssertEqual(events.map(\.0), ["desktop_link_open", "desktop_link_share"])
    XCTAssertEqual(events.map { $0.1["surface"] as? String }, ["settings", "scanner"])
  }

  @MainActor func testTheScannerOffersItOnlyWithoutASavedComputer() throws {
    try XCTSkipUnless(ComputerStore.all().isEmpty, "this simulator has saved computers")
    XCTAssertTrue(DesktopLink.showsOnScanner)
    let computer = RememberedComputer(id: "desktop-link-" + UUID().uuidString, name: "Studio Mac", os: "macOS", host: "127.0.0.1",
      port: 49639, path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date())
    ComputerStore.save(computer, secret: String(repeating: "s", count: 43))
    defer { ComputerStore.remove(computer.id) }
    XCTAssertFalse(DesktopLink.showsOnScanner)
  }

  private func fit(_ w: CGFloat, _ h: CGFloat, side: CGFloat = 0, bottom: CGFloat = 0) -> ScreenFit {
    let width = max(940, 450 * w / h)
    var f = ScreenFit(size: CGSize(width: width, height: width * h / w)); f.scale = h / f.size.height
    f.side = max(12, side / f.scale); f.bottom = max(8, bottom / f.scale)
    return f
  }
  private func well(_ c: CGPoint, _ s: CGSize) -> CGRect { CGRect(x: c.x - s.width / 2 - 7, y: c.y - s.height / 2 - 6, width: s.width + 14, height: s.height + 12) }
  /// Landscape: the row sits under Language, clear of it, the D-pad's recess and the screen, on
  /// the body; the name moved above MENU.
  func testLanguageAndProClearTheLinksAndGameButtons() throws {
    for (name, s) in [("17 Pro", fit(874, 402, side: 58, bottom: 21)), ("Pro Max", fit(956, 440, side: 58, bottom: 21)), ("16e", fit(844, 390, side: 47, bottom: 21)),
                      ("Pixel-like", fit(915, 412)), ("SE", fit(667, 375)), ("iPad", fit(1180, 820, bottom: 20))] {
      let l = PadLayout.console(screen: s)
      let pro = try XCTUnwrap(l.proKey), web = try XCTUnwrap(l.websiteKey, name), share = try XCTUnwrap(l.shareKey, name)
      let language = try XCTUnwrap(l.languageKey)
      XCTAssertEqual(l.languageSize, l.websiteSize)
      XCTAssertEqual(pro, l.menu)
      XCTAssertGreaterThan(well(pro,l.proSize).minX, l.lcd.maxX)
      XCTAssertLessThan(well(pro,l.proSize).maxY, l.face.y - l.faceDish)
      let languageWell = well(language, l.languageSize), webWell = well(web, l.websiteSize), shareWell = well(share, l.shareSize)
      XCTAssertEqual(web.y, share.y); XCTAssertLessThan(web.x, share.x, "\(name): SHARE right beside WEBSITE / APP")
      XCTAssertEqual((webWell.minX + shareWell.maxX) / 2, language.x, accuracy: 0.01, "\(name): the row is centred under Language")
      XCTAssertGreaterThanOrEqual(shareWell.minX - webWell.maxX, 3, "\(name): two wells")
      XCTAssertGreaterThanOrEqual(webWell.minY - languageWell.maxY, 3, "\(name): under Language's well")
      XCTAssertLessThan(l.shareSize.width, l.websiteSize.width, "SHARE is the smaller key")
      let recessTop = l.dpad.y - l.dpadRecess
      for w in [webWell, shareWell] {
        XCTAssertGreaterThanOrEqual(recessTop - w.maxY, PadLayout.plasticClearance - 0.01, "\(name): clear of the D-pad")
        XCTAssertLessThan(w.maxX, l.lcd.minX, "\(name): clear of the screen")
        XCTAssertGreaterThanOrEqual(w.minX, l.bounds.minX + PadLayout.plasticClearance, "\(name): plastic at the edge")
        XCTAssertTrue(l.bodyPath().contains(CGPoint(x: w.minX - 6, y: w.maxY)), "\(name): on the body")
      }
      XCTAssertEqual(l.brand.x, l.menu.x, accuracy: 0.01, "\(name)")
      XCTAssertLessThan(l.brand.y + l.brandSize * 0.6, l.menu.y - l.menuRadius, "\(name): the name sits above MENU")
      XCTAssertTrue(l.bodyPath().contains(CGPoint(x: l.brand.x + 60, y: l.brand.y)), "\(name): the name stays on the body")
    }
  }
}

/// The two words fit their keys with room to spare, in English and every catalog: the measured
/// ink shrinks evenly into a deliberately smaller content area, centred, pressed or not, and a
/// short word keeps its natural size.
final class LinkKeyFitTests: XCTestCase {
  private static let overlong = ("WEBSITE AND DESKTOP APPLICATION", "SHARE THE LINK NOW")
  private static let short = ("WEB", "JA")
  /// (language, WEBSITE / APP, SHARE) for English and every catalog shipped in the app.
  private func words() throws -> [(String, String, String)] {
    var urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Localization") ?? []
    urls += Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
    var seen = Set<String>(), out = [("en", "WEBSITE / APP", "SHARE")]
    for url in urls where url.lastPathComponent.hasPrefix("cp-") {
      let tag = String(url.deletingPathExtension().lastPathComponent.dropFirst(3))
      guard seen.insert(tag).inserted, let table = L10n.Catalog.table(try Data(contentsOf: url)) else { continue }
      let catalog = L10n.Catalog(tag: tag, table: table)
      out.append((tag, catalog.text("WEBSITE / APP"), catalog.text("SHARE")))
    }
    XCTAssertGreaterThanOrEqual(out.count, 61, "English and every shipped catalog")
    return out + [("overlong", Self.overlong.0, Self.overlong.1), ("short", Self.short.0, Self.short.1)]
  }

  func testTheConsoleWordsKeepClearOfTheRoundEndsInEveryLanguage() throws {
    let l = PadLayout.console(screen: ScreenFit(size: CGSize(width: 940, height: 432)))
    for (tag, web, share) in try words() {
      for (word, website, size, part) in [(web, true, l.websiteSize, 0.74), (share, false, l.shareSize, 0.63)] {
        for down: CGFloat in [0, 2] {
          let key = CGRect(x: 300, y: 200 + down, width: size.width, height: size.height)
          let box = ControllerPad.linkLabel(word, website: website, key: key).boundingBoxOfPath
          let name = "\(tag) \(word) down \(down)"
          XCTAssertLessThanOrEqual(box.width, size.width * part + 0.01, name)
          XCTAssertGreaterThanOrEqual(box.minX - key.minX, size.width * (1 - part) / 2 - 0.01, name + ": clear of the left end")
          XCTAssertGreaterThanOrEqual(key.maxX - box.maxX, size.width * (1 - part) / 2 - 0.01, name + ": clear of the right end")
          XCTAssertLessThanOrEqual(box.height, size.height * 0.42 + 0.01, name)
          // Never enlarged, never stretched: the natural ink at most, in its own proportions.
          let natural = Paint.glyphs(word, font: Paint.rounded(website ? 13 : 12, .black), center: .zero).boundingBoxOfPath
          // The letters sit centred; accents (a cedilla, an İ's dot) hang outside the centring, so the
          // ink's own middle sits off by where the natural ink's middle sits from the letters' (0).
          XCTAssertEqual(box.midX, key.midX, accuracy: 0.01, name); XCTAssertEqual(box.midY, key.midY + 1 + natural.midY * box.width / natural.width, accuracy: 0.01, name)
          XCTAssertLessThanOrEqual(box.width, natural.width + 0.01, name)
          XCTAssertEqual(box.width / box.height, natural.width / natural.height, accuracy: 0.01, name)
        }
      }
    }
    let english = ControllerPad.linkLabel("WEBSITE / APP", website: true, key: CGRect(origin: .zero, size: l.websiteSize)).boundingBoxOfPath
    XCTAssertLessThanOrEqual(english.width, 112 * 0.74 + 0.01, "English shrinks too")
    for (word, website, size) in [(Self.short.0, true, l.websiteSize), (Self.short.1, false, l.shareSize)] {
      let box = ControllerPad.linkLabel(word, website: website, key: CGRect(origin: .zero, size: size)).boundingBoxOfPath
      let natural = Paint.glyphs(word, font: Paint.rounded(website ? 13 : 12, .black), center: .zero).boundingBoxOfPath
      XCTAssertEqual(box.width, natural.width, accuracy: 0.01, "\(word) keeps its natural size"); XCTAssertEqual(box.height, natural.height, accuracy: 0.01)
    }
  }

  /// The scanner's real keys at their real sizes, down to very narrow ones, in the pixel face and
  /// the system face other scripts fall back to.
  @MainActor func testTheScannerWordsSitInsideTheirKeysWithVisiblePadding() throws {
    for (tag, web, share) in try words() {
      for word in [web, share] {
        for font in [Theme.pixel(10, bold: true), UIFont.monospacedSystemFont(ofSize: 10, weight: .heavy)] {
          for width: CGFloat in [44, 60, 96, 196] {
            let key = KeyButton(word, style: .teal) {}; key.hapticsOnPress = false
            key.title.font = font; key.titleInset = 5; key.fitsTitleInk = true
            key.frame = CGRect(x: 0, y: 0, width: width, height: 48); key.layoutIfNeeded()
            let name = "\(tag) \(word) \(font.fontName) \(width)"
            let face = CGRect(x: 0, y: 0, width: width, height: 48 - key.travel)
            let safe = KeyButton.titleSafeArea(face: face, radius: min(48 * 0.42, width * 0.42, 22), inset: 5)
            XCTAssertGreaterThanOrEqual(safe.minX, 9, name + ": visible padding at each end")
            let up = drawnInk(key), letters = drawnLetters(key)
            XCTAssertTrue(safe.insetBy(dx: -0.5, dy: -0.5).contains(letters), "\(name): letters \(letters) inside \(safe)")
            XCTAssertTrue(face.contains(up), "\(name): the whole ink \(up), accents too, on the face \(face)")
            XCTAssertEqual(up.minX, safe.minX + (safe.width - up.width) / 2, accuracy: 0.5, name); XCTAssertEqual(letters.midY, safe.midY, accuracy: 0.5, name)
            XCTAssertLessThanOrEqual(key.title.font.pointSize, 10.001, name + ": never enlarged")
            XCTAssertEqual(key.title.numberOfLines, 1, name)
            XCTAssertLessThanOrEqual(Paint.ink(word, font: key.title.font).advance, key.title.bounds.width + 0.01, name + ": UIKit has no reason to shrink or cut it")
            let size = key.title.font.pointSize
            key.isHighlighted = true; key.layoutIfNeeded()
            let down = drawnInk(key)
            XCTAssertEqual(key.title.font.pointSize, size, name + ": the press keeps the size")
            XCTAssertEqual(down.minX, up.minX, accuracy: 0.01, name); XCTAssertEqual(down.minY, up.minY + key.travel, accuracy: 0.01, name)
          }
        }
      }
    }
    let shortKey = KeyButton(Self.short.1, style: .dark) {}
    shortKey.title.font = Theme.pixel(10, bold: true); shortKey.titleInset = 5; shortKey.fitsTitleInk = true
    shortKey.frame = CGRect(x: 0, y: 0, width: 96, height: 48); shortKey.layoutIfNeeded()
    XCTAssertEqual(shortKey.title.font.pointSize, 10, accuracy: 0.001, "a short word keeps its natural size")
  }
  /// Where a one-line centred UILabel puts the title's ink, in the key's coordinates.
  private func drawnInk(_ key: KeyButton) -> CGRect {
    let f = key.title.font!, label = key.title.frame, ink = Paint.ink(key.title.text ?? "", font: f)
    return ink.box.offsetBy(dx: label.midX - ink.advance / 2, dy: label.midY - f.lineHeight / 2 + f.ascender)
  }
  /// The same for the title's letters without their accents (the part the key centres).
  private func drawnLetters(_ key: KeyButton) -> CGRect {
    let f = key.title.font!, text = key.title.text ?? "", ink = drawnInk(key)
    let plain = Paint.ink(text.folding(options: .diacriticInsensitive, locale: nil).precomposedStringWithCanonicalMapping, font: f).box
    let mid = ink.midY + Paint.letterMidY(text, font: f, ink: Paint.ink(text, font: f).box) - Paint.ink(text, font: f).box.midY
    return CGRect(x: ink.minX, y: mid - plain.height / 2, width: ink.width, height: plain.height)
  }
  /// Words with accents sit by their letters: PAYLAŞ's cedilla hangs below like a descender and
  /// KOD GİR's dot above, so neither word rides high or low (Kaan's Turkish scanner, 19 Dec 2026).
  func testAccentsHangOutsideTheCentring() {
    // The pixel face draws Latin-1's accents itself (Turkish's İ Ş Ğ arrive with the Turkish branch).
    let cases: [(UIFont, [(String, String, Bool)])] = [
      (Paint.rounded(12, .black), [("PAYLAŞ", "PAYLAS", true), ("KOD GİR", "KOD GIR", false), ("ÇIKIŞ", "CIKIS", true), ("AUSWÄHLEN", "AUSWAHLEN", false)]),
      (Theme.pixel(10, bold: true), [("FRANÇAIS", "FRANCAIS", true), ("AUSWÄHLEN", "AUSWAHLEN", false)])]
    for (font, words) in cases {
      for (word, letters, below) in words {
        let w = Paint.glyphs(word, font: font, center: CGPoint(x: 50, y: 20)).boundingBoxOfPath
        let l = Paint.glyphs(letters, font: font, center: CGPoint(x: 50, y: 20)).boundingBoxOfPath
        let name = "\(word) \(font.fontName)"
        XCTAssertEqual(l.midY, 20, accuracy: 0.01, name)
        if below { XCTAssertEqual(w.minY, l.minY, accuracy: 0.01, name + ": the letters' tops line up"); XCTAssertGreaterThan(w.maxY, l.maxY + 0.5, name) }
        else { XCTAssertEqual(w.maxY, l.maxY, accuracy: 0.01, name + ": the letters' feet line up"); XCTAssertLessThan(w.minY, l.minY - 0.5, name) }
      }
      for plain in ["SHARE", "WEBSITE / APP"] + (font.fontName.contains("Silkscreen") ? [] : ["共有", "공유"]) {
        let box = Paint.glyphs(plain, font: font, center: CGPoint(x: 50, y: 20)).boundingBoxOfPath
        XCTAssertEqual(box.midY, 20, accuracy: 0.01, plain + ": a word without accents is centred by its ink, as before")
      }
    }
  }
}

/// hello@controller.plus in plain sight: printed in full under every menu console's screen, one
/// tap to a plain email to it (the address alone, nothing attached), and on the Contact,
/// Connection details and Report pages with or without a mail account.
final class ContactEmailTests: XCTestCase {
  private func landscape(_ w: CGFloat, _ h: CGFloat, side: CGFloat = 0, bottom: CGFloat = 0) -> ScreenFit {
    let width = max(940, 450 * w / h)
    var f = ScreenFit(size: CGSize(width: width, height: width * h / w)); f.scale = h / f.size.height
    f.side = max(12, side / f.scale); f.bottom = max(8, bottom / f.scale)
    return f
  }
  private func upright(_ w: CGFloat, _ h: CGFloat, top: CGFloat, bottom: CGFloat) -> ScreenFit {
    var f = ScreenFit(size: CGSize(width: w, height: h)); f.scale = 1
    f.side = 12; f.bottom = max(8, bottom); f.top = top
    return f
  }
  private func disc(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2) }

  func testEveryMenuConsolePrintsTheWholeAddressUnderItsScreenClearOfEveryControl() throws {
    let consoles = [("17 Pro", landscape(874, 402, side: 58, bottom: 21), false), ("16e", landscape(844, 390, side: 47, bottom: 21), false),
      ("Pro Max", landscape(956, 440, side: 58, bottom: 21), false), ("SE", landscape(667, 375), false), ("iPad", landscape(1180, 820, bottom: 20), false),
      ("upright SE", upright(375, 667, top: 20, bottom: 0), true), ("upright 16e", upright(390, 844, top: 47, bottom: 34), true),
      ("upright Pro Max", upright(440, 956, top: 62, bottom: 34), true), ("upright 320 zoom", upright(320, 568, top: 59, bottom: 34), true)]
    let width = PadLayout.contactWidth
    for (name, fit, portrait) in consoles {
      let l = PadLayout.console(screen: fit, portrait: portrait)
      let c = try XCTUnwrap(l.contact, name), box = try XCTUnwrap(l.contactBox, name)
      XCTAssertEqual(c.x, l.lcd.midX, accuracy: 0.01, "\(name): centred under the screen")
      XCTAssertGreaterThanOrEqual(box.minY, l.lcd.maxY - 0.01, "\(name): under the screen, never on it")
      XCTAssertLessThanOrEqual(width, l.lcd.width - 16, "\(name): the address fits whole at its size")
      XCTAssertGreaterThanOrEqual(box.height * fit.scale, 20, "\(name): a finger-sized strip")
      XCTAssertTrue(l.bodyPath().contains(CGPoint(x: c.x - width / 2, y: c.y)) && l.bodyPath().contains(CGPoint(x: c.x + width / 2, y: c.y)), "\(name): printed on the body")
      for hit in [l.menuHit(8), l.menuHit(9), l.menuHit(16)] where !hit.isNull { XCTAssertFalse(hit.intersects(box), "\(name): clear of SELECT, START and MENU") }
      XCTAssertGreaterThan(box.width, width, "\(name): the whole address is the button")
      XCTAssertFalse(disc(l.dpad, l.dpadRecess).intersects(box), "\(name): clear of the D-pad")
      XCTAssertFalse(disc(l.face, l.faceDish).intersects(box), "\(name): clear of A and B")
      for (key, size) in [(l.languageKey, l.languageSize), (l.proKey, l.proSize), (l.websiteKey, l.websiteSize), (l.shareKey, l.shareSize)] {
        guard let key else { continue }
        XCTAssertFalse(CGRect(x: key.x - size.width / 2 - 7, y: key.y - size.height / 2 - 6, width: size.width + 14, height: size.height + 12).intersects(box), "\(name): clear of the console keys")
      }
      // The settings list keeps its rows (LCDScreen: min(50, glass / 7.6)): at most a tenth
      // shorter than before the strip.
      let row = min(50, (l.lcd.height - 24) / 7.6), before = min(50, (l.lcd.height + (portrait && l.proKey == nil ? 0 : PadLayout.contactRoom) - 24) / 7.6)
      XCTAssertGreaterThanOrEqual(row, before * 0.9, "\(name): menu rows")
    }
    XCTAssertGreaterThan(PadLayout.console(screen: upright(320, 568, top: 59, bottom: 34), portrait: true).lcd.height, 200, "a small phone keeps its 200-unit screen")
    // The playing pads stay as they were.
    XCTAssertNil(PadLayout.make(complete: false, twoButtons: false, analog: false).contact)
  }

  @MainActor func testTheConsoleAddressIsOneButtonThatEmailsAndThePlayingPadHasNone() throws {
    let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
    pad.setNeedsLayout(); pad.layoutIfNeeded()
    func contact() -> NSObject? { (pad.accessibilityElements as? [NSObject])?.first { ($0 as? UIAccessibilityIdentification)?.accessibilityIdentifier == "console-contact" } }
    XCTAssertNil(contact(), "no address on the playing pad")
    var emails = 0
    pad.onContact = { emails += 1 }
    pad.console = true; pad.setNeedsLayout(); pad.layoutIfNeeded()
    let element = try XCTUnwrap(contact())
    XCTAssertEqual(element.accessibilityLabel, tr("Email {0}.", "hello@controller.plus"))
    XCTAssertTrue(element.accessibilityTraits.contains(.button))
    XCTAssertTrue(element.accessibilityActivate())
    XCTAssertEqual(emails, 1)
  }

  @MainActor func testAnEmailHasTheAddressAndASubjectAndFallsBackWithoutAMailApp() async throws {
    let saved = (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener)
    defer { (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener) = saved }
    XCTAssertEqual(ProblemReport.recipient, "hello@controller.plus")
    XCTAssertEqual(SupportEmail.subject, "Controller+ iOS question · " + AppVersion.current)
    let parts = try XCTUnwrap(URLComponents(url: SupportEmail.url, resolvingAgainstBaseURL: false))
    XCTAssertEqual(parts.scheme, "mailto"); XCTAssertEqual(parts.path, "hello@controller.plus")
    XCTAssertEqual(parts.queryItems, [URLQueryItem(name: "subject", value: SupportEmail.subject)], "a subject, no text or attachment")
    XCTAssertTrue(SupportEmail.url.absoluteString.contains("Controller%2B%20iOS"), "the plus sign is no space")
    XCTAssertEqual(SupportEmail.route(canSendMail: true), .compose)
    XCTAssertEqual(SupportEmail.route(canSendMail: false), .mailApp)
    var composed = 0, opened: [URL] = [], fallbacks = 0, mailApp = false
    SupportEmail.composer = { _ in composed += 1 }
    SupportEmail.opener = { opened.append($0); return mailApp }
    let host = UIViewController()
    SupportEmail.canSendMail = { true }
    SupportEmail.start(from: host) { fallbacks += 1 }
    XCTAssertEqual(composed, 1); XCTAssertTrue(opened.isEmpty)
    SupportEmail.canSendMail = { false }
    for available in [true, false] {
      mailApp = available
      let done = expectation(description: "mail app"); done.isInverted = available
      SupportEmail.start(from: host) { fallbacks += 1; done.fulfill() }
      await fulfillment(of: [done], timeout: available ? 0.3 : 2)
    }
    XCTAssertEqual(opened, [SupportEmail.url, SupportEmail.url]); XCTAssertEqual(composed, 1)
    XCTAssertEqual(fallbacks, 1, "only a mail app that did not open shows the address with COPY EMAIL")
  }

  /// Reports that nobody wrote in tell nothing, and one tap used to be enough to send them.
  @MainActor func testEmailOpensAnUnwrittenReportForWritingFirst() throws {
    let saved = SupportEmail.canSendMail
    defer { SupportEmail.canSendMail = saved }
    SupportEmail.canSendMail = { true }
    let report = ProblemReport(app: "Controller+", version: "2.0", build: "1", os: "18.0", device: "iPhone", network: "Wi-Fi", target: "Not connected",
      hostVersion: "", route: "Not connected", player: "Not assigned", mode: "Gamepad", issue: nil, journal: ConnectionJournal())
    XCTAssertFalse(ProblemReport.written(report.body), "only the questions")
    XCTAssertFalse(ProblemReport.written(""))
    XCTAssertFalse(ProblemReport.written(String(report.body[report.body.range(of: ProblemReport.detailsMarker)!.lowerBound...])), "the questions deleted")
    XCTAssertTrue(ProblemReport.written(report.body.replacingOccurrences(of: "What happened?\n", with: "What happened?\nThe wheel turns the wrong way\n")))
    let page = SupportController(page: .report, report: report)
    page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844); page.view.layoutIfNeeded()
    func key(_ id: String) -> KeyButton? { page.view.subviews.compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == id } }
    key("report-email")?.sendActions(for: .touchUpInside)
    XCTAssertNotNil(key("report-edit-done"), "the page is open for writing")
    let editor = try XCTUnwrap(page.view.subviews.compactMap { $0 as? InsetLCD }.map(\.editor).first { $0.accessibilityIdentifier == "report-body" })
    XCTAssertTrue((editor.text as NSString).substring(to: editor.selectedRange.location).hasSuffix("\n"))
    XCTAssertEqual((editor.text as NSString).substring(to: editor.selectedRange.location).split(separator: "\n").count, 1, "the cursor is under the first question")
    key("report-edit-done")?.sendActions(for: .touchUpInside)
    XCTAssertNotNil(key("report-email"))
  }

  @MainActor func testTheSupportPagesShowTheAddressAndOfferAPlainEmail() throws {
    let saved = (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener)
    defer { (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener) = saved }
    let played = UserDefaults.standard.object(forKey: Newcomer.key)
    defer { UserDefaults.standard.set(played, forKey: Newcomer.key) }
    Newcomer.played()
    var composed = 0
    SupportEmail.composer = { _ in composed += 1 }; SupportEmail.opener = { _ in true }
    let report = ProblemReport(app: "Controller+", version: "2.0", build: "1", os: "18.0", device: "iPhone", network: "Wi-Fi", target: "Not connected",
      hostVersion: "", route: "Not connected", player: "Not assigned", mode: "Gamepad", issue: nil, journal: ConnectionJournal())
    var pages: [SupportController] = []
    func page(_ p: SupportController.Page, mail: Bool, unavailable: Bool = false) -> (keys: [String: KeyButton], header: InsetLCD) {
      SupportEmail.canSendMail = { mail }
      let vc = SupportController(page: p, report: report); vc.mailUnavailable = unavailable; pages.append(vc)
      vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844); vc.view.layoutIfNeeded()
      var keys = [String: KeyButton]()
      for case let k as KeyButton in vc.view.subviews { if let id = k.accessibilityIdentifier { keys[id] = k } }
      return (keys, vc.view.subviews.compactMap { $0 as? InsetLCD }.first { $0.accessibilityIdentifier == "support-header" }!)
    }
    for mail in [true, false] {
      let contact = page(.contact, mail: mail)
      XCTAssertEqual(contact.header.text, "hello@controller.plus")
      XCTAssertNotNil(contact.keys["contact-copy"], "COPY EMAIL stays")
      let email = try XCTUnwrap(contact.keys["contact-email"], "EMAIL with or without a mail account")
      XCTAssertEqual(email.title.text, tr("EMAIL"))
      let details = page(.details, mail: mail)
      XCTAssertTrue(details.header.text.contains("hello@controller.plus"))
      XCTAssertNotNil(details.keys["support-email"]); XCTAssertNotNil(details.keys["support-report"], "Report a problem stays separate")
      let problem = page(.report, mail: mail)
      XCTAssertTrue(problem.header.text.contains("hello@controller.plus"), "the report names the address even without a mail account")
      XCTAssertEqual(problem.keys["report-email"] != nil, mail)
    }
    let missing = page(.contact, mail: false, unavailable: true)
    XCTAssertEqual(missing.header.heading, tr("Mail could not open")); XCTAssertEqual(missing.header.text, "hello@controller.plus")
    SupportEmail.canSendMail = { true }
    page(.contact, mail: true).keys["contact-email"]?.sendActions(for: .touchUpInside)
    XCTAssertEqual(composed, 1, "EMAIL opens the plain compose sheet")
  }
}

final class LanguageKeyTests: XCTestCase {
  @MainActor func testChangeAndReturnToPhoneLanguage() throws {
    let before = L10n.choice
    defer { L10n.choose(before) }
    XCTAssertFalse(L10n.choose("../unknown"))
    XCTAssertTrue(L10n.choose("tr"))
    XCTAssertEqual(L10n.tag, "tr")
    XCTAssertEqual(tr("Language"), "Dil")
    XCTAssertTrue(LanguagePicker.Option("tr").matches("turkce"))
    XCTAssertTrue(LanguagePicker.Option("tr").matches("Turkish"))
    XCTAssertEqual(DesktopLink.shareKey, tr("SHARE"))
    XCTAssertTrue(L10n.choose("ar"))
    XCTAssertTrue(L10n.isRightToLeft)
    XCTAssertTrue(L10n.choose("en"))
    XCTAssertFalse(L10n.isRightToLeft)
    XCTAssertEqual(DesktopLink.shareKey, "SHARE")
    XCTAssertTrue(L10n.choose(nil))
    XCTAssertNil(L10n.choice)
    XCTAssertEqual(L10n.tag, L10n.load(nil).tag)
  }
  @MainActor func testPickerSearchAndSelection() throws {
    let saved = L10n.choice
    defer { L10n.choose(saved) }
    XCTAssertTrue(L10n.choose("en"))
    let picker = LanguagePicker(style: .insetGrouped)
    picker.loadViewIfNeeded()
    let bar = try XCTUnwrap(picker.tableView.tableHeaderView as? UISearchBar)
    XCTAssertEqual(picker.tableView(picker.tableView, numberOfRowsInSection: 0), L10n.tags.count + 1)
    picker.searchBar(bar, textDidChange: "Türkçe")
    XCTAssertEqual(picker.tableView(picker.tableView, numberOfRowsInSection: 0), 1)
    let row = IndexPath(row: 0, section: 0)
    XCTAssertEqual(picker.tableView(picker.tableView, cellForRowAt: row).accessibilityIdentifier, "language.tr")
    var redraws = 0
    picker.changed = { redraws += 1 }
    picker.tableView(picker.tableView, didSelectRowAt: row)
    XCTAssertEqual(redraws, 1)
    XCTAssertEqual(L10n.choice, "tr")
    XCTAssertEqual(tr("Language"), "Dil")
    for tag in L10n.tags { XCTAssertEqual(L10n.load(tag).tag, tag) }
  }
  @MainActor func testConsoleUsesLanguageAndOnlyOneBack() {
    let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
    pad.console = true
    pad.layoutIfNeeded()
    let keys = (pad.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertFalse(keys.contains { $0.accessibilityIdentifier == "Controller options" })
    var requested = 0
    pad.onLanguage = { requested += 1 }
    XCTAssertTrue(keys.first { $0.accessibilityIdentifier == "language" }?.accessibilityActivate() == true)
    XCTAssertEqual(requested, 1)
    XCTAssertEqual(keys.filter { $0.accessibilityIdentifier == "get-pro" }.count, 1)
  }
  /// SPACE and ENTER are what A and B press in the game. In the menu they are OK and Back.
  @MainActor func testTheMenuLeavesOutTheGamesNamesForTheButtons() {
    let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
    pad.captions = ["face.south": "Space", "face.east": "Enter", "dpad": "Arrows", "menu.start": "Enter"]
    pad.layoutIfNeeded()
    func spoken() -> [String] { (pad.accessibilityElements ?? []).compactMap { ($0 as? UIAccessibilityElement)?.accessibilityLabel } }
    let names = ["Space", "Enter", "Arrows"]
    for name in names { XCTAssertTrue(spoken().contains { $0.contains(name) }, name) }
    pad.console = true; pad.layoutIfNeeded()
    for name in names { XCTAssertFalse(spoken().contains { $0.contains(name) }, "\(spoken())") }
  }
}
