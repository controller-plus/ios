import UIKit
import XCTest
@testable import ControllerPlus

/// controller.plus from the phone: a teal WEBSITE / APP key and a SHARE key beside it, in every
/// settings console and on the scanner while no computer is saved.
final class DesktopLinkTests: XCTestCase {
  func testTheWordsLinksAndColourAreExactlyTheOnesAgreed() {
    XCTAssertEqual(DesktopLink.key, "WEBSITE / APP")
    XCTAssertEqual(DesktopLink.shareKey, "SHARE")
    XCTAssertEqual(DesktopLink.scannerLine, "No computer yet? Get the free app for Mac, Windows and Linux.")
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
  /// Landscape: the row sits under Get Pro, clear of it, the D-pad's recess and the screen, on
  /// the body; the name moved above MENU.
  func testTheRowSitsUnderGetProClearOfEverything() throws {
    for (name, s) in [("17 Pro", fit(874, 402, side: 58, bottom: 21)), ("Pro Max", fit(956, 440, side: 58, bottom: 21)), ("16e", fit(844, 390, side: 47, bottom: 21)),
                      ("Pixel-like", fit(915, 412)), ("SE", fit(667, 375)), ("iPad", fit(1180, 820, bottom: 20))] {
      let l = PadLayout.console(screen: s)
      let pro = try XCTUnwrap(l.proKey), web = try XCTUnwrap(l.websiteKey, name), share = try XCTUnwrap(l.shareKey, name)
      let proWell = well(pro, l.proSize), webWell = well(web, l.websiteSize), shareWell = well(share, l.shareSize)
      XCTAssertEqual(web.y, share.y); XCTAssertLessThan(web.x, share.x, "\(name): SHARE right beside WEBSITE / APP")
      XCTAssertEqual((webWell.minX + shareWell.maxX) / 2, pro.x, accuracy: 0.01, "\(name): the row is centred under Get Pro")
      XCTAssertGreaterThanOrEqual(shareWell.minX - webWell.maxX, 3, "\(name): two wells")
      XCTAssertGreaterThanOrEqual(webWell.minY - proWell.maxY, 3, "\(name): under Get Pro's well")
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
      for (key, size) in [(l.proKey, l.proSize), (l.websiteKey, l.websiteSize), (l.shareKey, l.shareSize)] {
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

  @MainActor func testAPlainEmailGoesToTheAddressAloneAndFallsBackWithoutAMailApp() async {
    let saved = (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener)
    defer { (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener) = saved }
    XCTAssertEqual(ProblemReport.recipient, "hello@controller.plus")
    XCTAssertEqual(SupportEmail.url.absoluteString, "mailto:hello@controller.plus", "no subject, body or attachment")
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

  @MainActor func testTheSupportPagesShowTheAddressAndOfferAPlainEmail() throws {
    let saved = (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener)
    defer { (SupportEmail.canSendMail, SupportEmail.composer, SupportEmail.opener) = saved }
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
