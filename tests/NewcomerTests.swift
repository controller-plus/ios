import UIKit
import XCTest
@testable import ControllerPlus

/// Somebody who has just installed the app has no code and no computer in it. Every screen that asks
/// for a code tells them where it is, until they have been in a game.
final class NewcomerTests: XCTestCase {
  private var before: Any?
  override func setUpWithError() throws {
    before = UserDefaults.standard.object(forKey: Newcomer.key)
    UserDefaults.standard.removeObject(forKey: Newcomer.key)
    try XCTSkipUnless(ComputerStore.all().isEmpty, "this simulator has saved computers")
  }
  override func tearDown() { UserDefaults.standard.set(before, forKey: Newcomer.key) }

  @MainActor func testEveryScreenThatAsksForACodeSaysWhereItIsUntilTheFirstGame() {
    XCTAssertTrue(Newcomer.here)
    let screen = LCDScreen(frame: CGRect(x: 0, y: 0, width: 300, height: 140)), bay = PairingBay(screen: screen)
    bay.show(.pair)
    XCTAssertEqual(screen.prompt?.title, "Scan QR code")
    XCTAssertEqual(screen.prompt?.detail, "Open controller.plus on your computer")
    XCTAssertEqual(DesktopLink.scannerLine, "No QR code? See where to find it.")
    XCTAssertEqual(JoinCode.Message.prompt, "OPEN CONTROLLER.PLUS ON YOUR COMPUTER. TYPE THE CODE UNDER THE QR CODE ON THAT PAGE.")
    XCTAssertEqual(JoinCode.Message.notFound, "CODE NOT FOUND. OPEN CONTROLLER.PLUS ON YOUR COMPUTER. USE THE CODE UNDER THE QR CODE ON THAT PAGE.")
    XCTAssertEqual(ConnectionIssue.make("S2").action, "Open controller.plus on your computer. Point your phone at the QR code on that page.")

    Newcomer.played()
    XCTAssertFalse(Newcomer.here)
    bay.refresh()
    XCTAssertEqual(screen.prompt?.detail, "on your game or computer")
    XCTAssertEqual(DesktopLink.scannerLine, "For all your other games: the free app for Mac, Windows and Linux.")
    XCTAssertEqual(JoinCode.Message.prompt, "TYPE THE CODE UNDER THE QR")
    XCTAssertEqual(JoinCode.Message.notFound, "CODE NOT FOUND. CHECK IT ON YOUR COMPUTER.")
    XCTAssertEqual(ConnectionIssue.make("S2").action, "Scan the code on the game or computer screen.")
  }

  /// The address in the menu opens this page before the first game: most who write then look for the code.
  @MainActor func testTheContactPageSaysWhereTheCodeIsUntilTheFirstGame() {
    let report = ProblemReport(app: "Controller+", version: "2.0", build: "1", os: "18.0", device: "iPhone", network: "Wi-Fi", target: "Not connected",
      hostVersion: "", route: "Not connected", player: "Not assigned", mode: "Gamepad", issue: nil, journal: ConnectionJournal())
    func header(mailUnavailable: Bool = false) -> [String] {
      let page = SupportController(page: .contact, report: report); page.mailUnavailable = mailUnavailable
      page.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390); page.view.layoutIfNeeded()
      let glasses = page.view.subviews.compactMap { $0 as? InsetLCD }
      XCTAssertTrue(glasses.contains { $0.text.contains("hello@controller.plus") }, "the address stays on the page")
      XCTAssertTrue(page.view.subviews.contains { $0.accessibilityIdentifier == "contact-email" }, "and an email one tap away")
      let top = glasses.first { $0.accessibilityIdentifier == "support-header" }
      return [top?.heading ?? "", top?.text ?? ""]
    }
    XCTAssertEqual(header(), ["Scan QR code", "Open controller.plus on your computer. Point your phone at the QR code on that page."])
    XCTAssertEqual(header(mailUnavailable: true), ["Mail could not open", "hello@controller.plus"], "an address that opened nothing is there to copy")
    Newcomer.played()
    XCTAssertEqual(header(), ["Contact & desktop app", "hello@controller.plus"])
  }

  /// Only an install that kept its first game from the start is asked about it: an older one may
  /// have played before the app remembered that.
  func testOnlyAnInstallThatKeptItsFirstGameFromTheStartIsAskedAboutIt() {
    let kept = UserDefaults.standard.object(forKey: Newcomer.fromTheStart)
    defer { UserDefaults.standard.set(kept, forKey: Newcomer.fromTheStart) }
    UserDefaults.standard.removeObject(forKey: Newcomer.fromTheStart)
    Newcomer.remember(); XCTAssertFalse(Newcomer.asks); XCTAssertTrue(Newcomer.here, "it still says where the code is")
    Newcomer.remember(newInstall: true); XCTAssertTrue(Newcomer.asks)
    Newcomer.remember(); XCTAssertTrue(Newcomer.asks, "the next starts change nothing")
  }

  func testAPhoneWithASavedComputerIsNoNewcomer() {
    let computer = RememberedComputer(id: "newcomer-" + UUID().uuidString, name: "Studio Mac", os: "macOS", host: "127.0.0.1",
      port: 49639, path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date())
    ComputerStore.save(computer, secret: String(repeating: "s", count: 43))
    defer { ComputerStore.remove(computer.id) }
    XCTAssertFalse(Newcomer.here)
  }

  /// The longest words on the smallest glass: the whole sentence shows, in every language and on
  /// every size of phone, upright and sideways.
  @MainActor func testTheCodePagesWordsFitItsGlassInEveryLanguage() {
    let language = L10n.choice; defer { L10n.choose(language) }
    let screens: [(CGSize, UIEdgeInsets)] = [
      (CGSize(width: 667, height: 375), .zero), (CGSize(width: 375, height: 667), UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)),
      (CGSize(width: 852, height: 393), UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)),
      (CGSize(width: 393, height: 852), UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)),
    ]
    for tag in L10n.tags {
      XCTAssertTrue(L10n.choose(tag))
      for (size, safe) in screens {
        let glass = InsetLCD(frame: JoinCodeLayout(size: size, safe: safe).header)
        glass.textSize = 12; glass.fitsText = true
        for words in [JoinCode.Message.prompt, JoinCode.Message.notFound] {
          glass.text = words; glass.setNeedsLayout(); glass.layoutIfNeeded()
          XCTAssertLessThanOrEqual(glass.editor.contentSize.height, glass.editor.bounds.height + 1, "\(tag) \(size): \(words)")
        }
      }
    }
  }

  /// The strip over the camera opens nothing when tapped, so it offers no DETAILS, and its words are
  /// larger for the row they get. A game's screen, which opens them, keeps the mark.
  @MainActor func testTheScannersStripIsAllInstruction() throws {
    func strip(_ opens: Bool) throws -> (size: CGFloat, labels: [String], view: LCDNoticeView) {
      let screen = LCDScreen(frame: CGRect(x: 0, y: 0, width: 480, height: 58))
      if opens { screen.onStatus = {} }
      screen.say(Newcomer.scan, seconds: .infinity); screen.layoutIfNeeded()
      let notice = screen.noticeView; notice.layoutIfNeeded()
      let shown = notice.subviews.compactMap { $0 as? UILabel }.filter { !$0.isHidden && !($0.text ?? "").isEmpty }
      XCTAssertEqual(notice.pages.count, 1)
      return (try XCTUnwrap(shown.map(\.font.pointSize).max()), shown.compactMap(\.text), notice)
    }
    let scanner = try strip(false), game = try strip(true)
    XCTAssertEqual(scanner.labels, ["OPEN CONTROLLER.PLUS ON YOUR COMPUTER. POINT YOUR PHONE AT THE QR CODE ON THAT PAGE."])
    XCTAssertTrue(game.labels.contains("DETAILS >")); XCTAssertGreaterThan(scanner.size, game.size)
    XCTAssertNil(scanner.view.accessibilityHint); XCTAssertNil(scanner.view.accessibilityCustomActions)
    XCTAssertFalse(scanner.view.accessibilityTraits.contains(.button)); XCTAssertTrue(game.view.accessibilityTraits.contains(.button))
  }

  /// EMAIL opens the report for writing for as long as nobody has written in it: the mail sheet
  /// would send the bare questions with one tap.
  @MainActor func testAnUnwrittenReportNeverReachesTheMailSheet() throws {
    let saved = SupportEmail.canSendMail
    defer { SupportEmail.canSendMail = saved }
    SupportEmail.canSendMail = { true }
    let report = ProblemReport(app: "Controller+", version: "2.0", build: "1", os: "18.0", device: "iPhone", network: "Wi-Fi", target: "Not connected",
      hostVersion: "", route: "Not connected", player: "Not assigned", mode: "Gamepad", issue: nil, journal: ConnectionJournal())
    let page = SupportController(page: .report, report: report)
    page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844); page.view.layoutIfNeeded()
    func key(_ id: String) -> KeyButton? { page.view.subviews.compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == id } }
    let header = try XCTUnwrap(page.view.subviews.compactMap { $0 as? InsetLCD }.first { $0.accessibilityIdentifier == "support-header" })
    XCTAssertEqual(header.text, "Open controller.plus on your computer. Point your phone at the QR code on that page.")
    for _ in 1...3 {
      key("report-email")?.sendActions(for: .touchUpInside)
      XCTAssertNotNil(key("report-edit-done"), "open for writing, every time")
      XCTAssertEqual(header.heading, "What happened?")
      key("report-edit-done")?.sendActions(for: .touchUpInside)
      XCTAssertNotNil(key("report-email"))
    }
  }
}
