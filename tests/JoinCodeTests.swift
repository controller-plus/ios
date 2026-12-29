import Network
import UIKit
import XCTest
@testable import ControllerPlus

/// ENTER CODE (JOIN-CODE-CONTRACT section 4): the code's rules, the lookup at controller.plus (here
/// a loopback stub on 127.0.0.1:49612), every LCD message, usage events and where a found link goes.
final class JoinCodeTests: XCTestCase {
  /// Nothing listens on 49641: joining it only starts connecting, which the tests then close.
  static let link = "http://127.0.0.1:49641/#v=1&room=CODEJOIN&token=local-join-code-placeholder"
  private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
  /// The short words of somebody who has played before; a newcomer's are in NewcomerTests.
  private var playedBefore: Any?
  override func setUp() { playedBefore = UserDefaults.standard.object(forKey: Newcomer.key); Newcomer.played() }
  override func tearDown() { UserDefaults.standard.set(playedBefore, forKey: Newcomer.key) }

  // MARK: The code

  func testTheAlphabetHasNoLookalikes() {
    XCTAssertEqual(JoinCode.alphabet, "ABCDEFGHJKMNPQRTUVWXY23456789")
    XCTAssertEqual(JoinCode.alphabet.count, 29)
    XCTAssertEqual(Set(JoinCode.alphabet).count, 29)
    // 0/O and 1/I/L read as each other; the pixel font draws S and Z like 5 and 2.
    for lookalike in "0O1ILSZ" { XCTAssertFalse(JoinCode.alphabet.contains(lookalike), String(lookalike)) }
    XCTAssertTrue(JoinCode.alphabet.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) })
  }
  func testCodesAreCapitalsWithoutSpacesOrDashes() {
    let typed = ["k7qx4m", "K7Q-X4M", " k7q x4m ", "K7Q\u{2013}X4M", "k-7-q-x-4-m", "K7Q.X4M!", "\tK7QX4M\n"]
    for raw in typed { XCTAssertEqual(JoinCode.normalized(raw), "K7QX4M", raw) }
    // Only plain letters and digits: accented, full-width and other scripts' letters are dropped,
    // so a hardware keyboard or another layout cannot slip a lookalike in.
    XCTAssertEqual(JoinCode.normalized("\u{00C4}BC"), "BC")
    XCTAssertEqual(JoinCode.normalized("\u{00DF}"), "")
    XCTAssertEqual(JoinCode.normalized("\u{FF2B}7"), "7")
    XCTAssertEqual(JoinCode.normalized("\u{041A}\u{0410}"), "")
    XCTAssertEqual(JoinCode.normalized(""), "")
    // A typed S counts as 5 and a typed Z as 2, whatever its case.
    XCTAssertEqual(JoinCode.normalized("sSzZ"), "5522")
    XCTAssertEqual(JoinCode.normalized("k7s-x2z"), "K75X22")
    XCTAssertTrue(JoinCode.isValid(JoinCode.normalized("abs2zm")))
    XCTAssertTrue(JoinCode.isValid("K7QX4M"))
    XCTAssertTrue(JoinCode.isValid(String(JoinCode.alphabet.prefix(6))))
    XCTAssertTrue(JoinCode.isValid(String(JoinCode.alphabet.suffix(6))))
    for wrong in ["K7QX4", "K7QX4MM", "", "k7qx4m", "K7Q X4M", "C093C0", "ABCDEO", "ABCDE1", "ABCDEI", "ABCDEL", "ABCDES", "ABCDEZ"] {
      XCTAssertFalse(JoinCode.isValid(wrong), wrong)
    }
  }
  func testTheLookupAsksControllerPlusForTheCodeOnly() throws {
    XCTAssertEqual(JoinCode.defaultOrigin, "https://controller.plus")
    XCTAssertEqual(JoinCode.endpoint("K7QX4M", origin: JoinCode.defaultOrigin)?.absoluteString, "https://controller.plus/api/join-codes/K7QX4M")
    XCTAssertEqual(JoinCode.endpoint("K7QX4M", origin: "https://controller.plus/old/path?x=1#y")?.absoluteString, "https://controller.plus/api/join-codes/K7QX4M")
    XCTAssertNil(JoinCode.endpoint("k7qx4m", origin: JoinCode.defaultOrigin), "only a normalized, valid code is sent")
    XCTAssertNil(JoinCode.endpoint("C093C0", origin: JoinCode.defaultOrigin))
    XCTAssertNil(JoinCode.endpoint("K7QX4M", origin: "ftp://controller.plus"))
    XCTAssertNil(JoinCode.endpoint("K7QX4M", origin: "not a url"))
    XCTAssertEqual(JoinCode.timeout, 5)
  }

  // MARK: What controller.plus's answers mean

  func testServerAnswersMeanWhatTheContractSays() {
    func body(_ object: Any) -> Data { try! JSONSerialization.data(withJSONObject: object) }
    XCTAssertEqual(JoinCode.outcome(status: 200, data: body(["link": Self.link]), error: nil), .found(Self.link))
    for bad in [body(["link": ""]), body(["link": 3]), body(["url": Self.link]), body([Self.link]), Data("not json".utf8), Data(),
      body(["link": "http://127.0.0.1/#" + String(repeating: "a", count: 4100)])] {
      XCTAssertEqual(JoinCode.outcome(status: 200, data: bad, error: nil), .unavailable)
    }
    XCTAssertEqual(JoinCode.outcome(status: 200, data: nil, error: nil), .unavailable)
    for status in [400, 404, 410] { XCTAssertEqual(JoinCode.outcome(status: status, data: body([:]), error: nil), .notFound, "\(status)") }
    XCTAssertEqual(JoinCode.outcome(status: 429, data: nil, error: nil), .limited)
    for status in [nil, 0, 201, 204, 301, 302, 401, 403, 500, 502, 503] {
      XCTAssertEqual(JoinCode.outcome(status: status, data: body(["link": Self.link]), error: nil), .unavailable, "\(String(describing: status))")
    }
    for code: URLError.Code in [.notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
      .dnsLookupFailed, .secureConnectionFailed, .dataNotAllowed, .internationalRoamingOff] {
      XCTAssertEqual(JoinCode.outcome(status: nil, data: nil, error: URLError(code)), .offline, "\(code)")
    }
    XCTAssertEqual(JoinCode.outcome(status: nil, data: nil, error: URLError(.cancelled)), .cancelled)
    XCTAssertEqual(JoinCode.outcome(status: nil, data: nil, error: CancellationError()), .cancelled)
  }

  // MARK: Real requests against a loopback stub of controller.plus

  func testRealLookupsAgainstALoopbackStub() async throws {
    let stub = try JoinCodeStub(port: 49612)
    defer { stub.stop() }
    let saved = JoinCode.origin
    JoinCode.origin = "http://127.0.0.1:49612"
    defer { JoinCode.origin = saved }
    let found = await JoinCode.lookup("K7QX4M")
    XCTAssertEqual(found, .found(Self.link))
    let request = try XCTUnwrap(stub.requests.first)
    XCTAssertTrue(request.hasPrefix("GET /api/join-codes/K7QX4M HTTP/1.1\r\n"), request)
    XCTAssertTrue(request.lowercased().contains("accept: application/json"))
    XCTAssertFalse(request.lowercased().contains("cookie:"))
    let notFound = await JoinCode.lookup("ABCDEF"), limited = await JoinCode.lookup("MANY23")
    let broken = await JoinCode.lookup("BRKN55"), junk = await JoinCode.lookup("JUNK22")
    XCTAssertEqual(notFound, .notFound)
    XCTAssertEqual(limited, .limited)
    XCTAssertEqual(broken, .unavailable)
    XCTAssertEqual(junk, .unavailable)
    // An invalid code is never sent.
    let before = stub.requests.count
    let local = await JoinCode.lookup("C093C0")
    XCTAssertEqual(local, .notFound); XCTAssertEqual(stub.requests.count, before)
    // A server that never answers: the phone gives up after five seconds and calls it no internet.
    let start = Date()
    let hung = await JoinCode.lookup("HANG99")
    XCTAssertEqual(hung, .offline)
    XCTAssertGreaterThan(Date().timeIntervalSince(start), 4.5)
    XCTAssertLessThan(Date().timeIntervalSince(start), 8)
    // Nothing listening (no route to controller.plus): no internet, at once.
    JoinCode.origin = "http://127.0.0.1:49613"
    let refusedAt = Date()
    let refused = await JoinCode.lookup("K7QX4M")
    XCTAssertEqual(refused, .offline)
    XCTAssertLessThan(Date().timeIntervalSince(refusedAt), 4)
  }

  // MARK: The panel

  @MainActor private func panel(_ outcome: JoinCode.Outcome? = nil) -> (JoinCodeController, Probe) {
    let probe = Probe()
    let controller = JoinCodeController()
    controller.joinDelay = 0
    controller.lookup = { code in
      await MainActor.run { probe.asked.append(code) }
      return outcome ?? .notFound
    }
    controller.onJoin = { probe.joined.append($0) }
    controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    controller.view.layoutIfNeeded()
    return (controller, probe)
  }
  @MainActor final class Probe { var asked: [String] = [], joined: [String] = [] }
  @MainActor private func type(_ c: JoinCodeController, _ text: String) { for ch in text { c.cells.insertText(String(ch)) } }
  @MainActor private func settle(_ c: JoinCodeController, _ probe: Probe? = nil) async {
    for _ in 0..<300 where c.isChecking || (c.joined && (probe?.joined.isEmpty ?? false)) { try? await Task.sleep(for: .milliseconds(10)) }
  }

  @MainActor func testTheControllerKeysTypeIntoSixCells() throws {
    let (c, probe) = panel()
    let cells = c.cells, board = c.keyboard
    // The controller's own keys: no system keyboard, text field or editable text anywhere.
    XCTAssertFalse(descendants(c.view).contains { $0 is UITextField })
    XCTAssertFalse(descendants(c.view).contains { ($0 as? UITextView)?.isEditable == true })
    XCTAssertTrue(c.canBecomeFirstResponder, "a hardware keyboard reaches the panel itself")
    // A number row above the letters, DELETE at the end; the seven characters codes never use dimmed and dead.
    XCTAssertEqual(CodeKeyboard.rows, ["1234567890", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"])
    XCTAssertEqual(board.keys.map { $0.title.text ?? "" }.joined(), CodeKeyboard.rows.joined())
    for key in board.keys {
      let character = try XCTUnwrap(key.title.text)
      let usable = !"01ILOSZ".contains(character)
      XCTAssertEqual(key.isEnabled, usable, character)
      XCTAssertEqual(key.alpha, usable ? 1 : 0.45, accuracy: 0.01, character)
      XCTAssertEqual(key.accessibilityIdentifier, "join-code-key-char:" + character)
      if !usable { XCTAssertEqual(key.accessibilityHint, "Codes never use this character.") }
      XCTAssertEqual(key.title.font.fontName, Theme.pixel(12).fontName, "\(character): the regular weight keeps 4, W, 2 and Z apart")
    }
    XCTAssertEqual(board.keys.filter(\.isEnabled).count, 29)
    XCTAssertEqual(board.delete.accessibilityLabel, "Delete"); XCTAssertTrue(board.delete.isEnabled)
    func press(_ character: String) throws {
      try XCTUnwrap(board.keys.first { $0.title.text == character }).sendActions(for: .touchUpInside)
    }
    XCTAssertEqual(c.header.text, "TYPE THE CODE UNDER THE QR")
    XCTAssertFalse(c.join.isEnabled)
    for character in ["K", "7", "Q", "X", "4"] { try press(character) }
    XCTAssertEqual(cells.code, "K7QX4")
    XCTAssertFalse(c.join.isEnabled, "JOIN waits for all six")
    XCTAssertEqual(cells.accessibilityValue, "K 7 Q X 4, 5 of 6")
    c.hardwareKey("\r", code: .keyboardReturnOrEnter)
    XCTAssertTrue(probe.asked.isEmpty, "RETURN waits for all six too")
    try press("M")
    XCTAssertEqual(cells.code, "K7QX4M"); XCTAssertTrue(c.join.isEnabled)
    XCTAssertEqual(cells.accessibilityValue, "K 7 Q X 4 M")
    try press("Y")
    XCTAssertEqual(cells.code, "K7QX4M", "a seventh character does not go in")
    board.delete.sendActions(for: .touchUpInside)
    XCTAssertEqual(cells.code, "K7QX4"); XCTAssertFalse(c.join.isEnabled)
    for _ in 0..<8 { board.delete.sendActions(for: .touchUpInside) }
    XCTAssertEqual(cells.code, ""); XCTAssertEqual(cells.accessibilityValue, "Empty")
    // The same rules for anything else that types: capitals, no spaces or dashes, no lookalikes.
    cells.insertText("k7q-x 4m")
    XCTAssertEqual(cells.code, "K7QX4M")
    c.setCode("")
    for lookalike in ["0", "O", "o", "1", "I", "i", "L", "l"] { cells.insertText(lookalike) }
    XCTAssertEqual(cells.code, "", "lookalikes never go in")
    cells.insertText("s"); cells.insertText("Z")
    XCTAssertEqual(cells.code, "52", "S counts as 5 and Z as 2")
    c.setCode("")
    cells.insertText("C093C0")
    XCTAssertEqual(cells.code, "C93C")
    c.setCode("  zz-0zz-Ozz-zz ")
    XCTAssertEqual(cells.code, "222222")
    // A hardware keyboard: letters and digits type, lookalikes are refused, DELETE deletes.
    c.setCode("")
    XCTAssertTrue(c.hardwareKey("q", code: .keyboardQ)); XCTAssertTrue(c.hardwareKey("2", code: .keyboard2))
    XCTAssertTrue(c.hardwareKey("o", code: .keyboardO))
    XCTAssertEqual(cells.code, "Q2")
    XCTAssertTrue(c.hardwareKey("s", code: .keyboardS)); XCTAssertTrue(c.hardwareKey("Z", code: .keyboardZ))
    XCTAssertEqual(cells.code, "Q252", "a hardware keyboard's S types 5 and its Z types 2")
    cells.deleteBackward(); cells.deleteBackward()
    XCTAssertTrue(c.hardwareKey("", code: .keyboardDeleteOrBackspace)); XCTAssertEqual(cells.code, "Q")
    XCTAssertFalse(c.hardwareKey(" ", code: .keyboardSpacebar), "a key the code does not use goes on to the system")
    XCTAssertTrue(probe.asked.isEmpty, "typing never asks; only JOIN does")
  }

  func testTheShapeOfACodeSaysOnlyWhatItIsMadeOf() {
    XCTAssertEqual(["482915", "KXQWMB", "K7QX4M"].map(JoinCode.shape), ["digits", "letters", "mixed"])
  }
  @MainActor func testEachAnswerShowsTheContractsWordsAndOnlyThreeAreCounted() async {
    var events: [(String, [String: Any])] = []
    let saved = JoinCode.track
    JoinCode.track = { events.append(($0, $1)) }
    defer { JoinCode.track = saved }
    let cases: [(JoinCode.Outcome, String, String?)] = [
      (.notFound, "CODE NOT FOUND. CHECK IT ON YOUR COMPUTER.", "miss"),
      (.limited, "TOO MANY TRIES. WAIT A MINUTE.", "limited"),
      (.offline, "NO INTERNET. SCAN THE QR INSTEAD.", nil),
      (.unavailable, "CAN'T CHECK THE CODE RIGHT NOW. SCAN THE QR INSTEAD.", nil),
    ]
    for (outcome, words, counted) in cases {
      events.removeAll()
      let (c, probe) = panel(outcome)
      type(c, "k7q-x4m")
      c.submit()
      XCTAssertEqual(c.header.text, "CHECKING THE CODE…")
      XCTAssertFalse(c.join.isEnabled)
      await settle(c)
      XCTAssertEqual(probe.asked, ["K7QX4M"], "\(outcome): the normalized code is what is asked")
      XCTAssertEqual(c.header.text, words)
      XCTAssertTrue(probe.joined.isEmpty)
      XCTAssertTrue(c.join.isEnabled, "the person can try again")
      XCTAssertEqual(events.map(\.0), counted == nil ? [] : ["join_code"])
      // A code that was not found also says what it looked like, never what it was.
      let looks: [String: AnyHashable] = counted == "miss" ? ["len": 6, "shape": "mixed"] : [:]
      if let counted { XCTAssertEqual(events.first?.1 as? [String: AnyHashable], looks.merging(["result": counted]) { a, _ in a }) }
      // A changed code is a new attempt: the LCD asks for it again.
      c.cells.deleteBackward()
      XCTAssertEqual(c.header.text, "TYPE THE CODE UNDER THE QR")
    }
    events.removeAll()
    let (c, probe) = panel(.found(Self.link))
    type(c, "K7QX4M"); c.submit()
    await settle(c, probe)
    XCTAssertEqual(probe.joined, [Self.link])
    XCTAssertEqual(c.header.text, "COMPUTER FOUND. JOINING…")
    XCTAssertEqual(events.map(\.0), ["join_code"])
    XCTAssertEqual(events.first?.1 as? [String: String], ["result": "ok"])
    XCTAssertFalse(c.join.isEnabled); XCTAssertTrue(c.joined)
    c.cells.insertText("A"); XCTAssertEqual(c.cells.code, "K7QX4M", "found: the code stays as it was")
    for (_, props) in events { XCTAssertFalse(props.values.contains { "\($0)".contains("K7QX4M") }, "the code never goes into usage data") }
  }

  @MainActor func testCodesThatCannotExistCannotBeTypedOrAskedFor() async {
    var events: [String] = []
    let saved = JoinCode.track
    JoinCode.track = { events.append(($1["result"] as? String) ?? "") }
    defer { JoinCode.track = saved }
    let (c, probe) = panel(.found(Self.link))
    type(c, "C093C0")
    XCTAssertEqual(c.cells.code, "C93C", "the keys cannot type 0, O, 1, I or L")
    type(c, "sZ")
    XCTAssertEqual(c.cells.code, "C93C52", "S and Z arrive as 5 and 2")
    c.setCode("C93C")
    XCTAssertFalse(c.join.isEnabled)
    c.submit()
    await settle(c)
    XCTAssertTrue(probe.asked.isEmpty); XCTAssertTrue(probe.joined.isEmpty); XCTAssertEqual(events, [])
    XCTAssertEqual(c.header.text, "TYPE THE CODE UNDER THE QR")
  }

  @MainActor func testAFoundLinkGetsTheScannersParsing() async {
    var events: [String] = []
    let saved = JoinCode.track
    JoinCode.track = { events.append(($1["result"] as? String) ?? "") }
    defer { JoinCode.track = saved }
    for wrong in ["https://example.com/", "http://127.0.0.1:49641/#v=2&room=CODEJOIN&token=local-join-code-placeholder", "javascript:alert(1)"] {
      let (c, probe) = panel(.found(wrong))
      type(c, "K7QX4M"); c.submit()
      await settle(c)
      XCTAssertTrue(probe.joined.isEmpty, wrong)
      XCTAssertEqual(c.header.text, "CAN'T CHECK THE CODE RIGHT NOW. SCAN THE QR INSTEAD.")
    }
    XCTAssertEqual(events, [], "a link no scan would accept is not a found code")
    let named = "http://127.0.0.1:49641/#v=1&room=CODEJOIN&token=local-join-code-placeholder&name=Bumper%20Circuit"
    XCTAssertEqual(JoinCode.name(in: named), "Bumper Circuit")
    XCTAssertNil(JoinCode.name(in: Self.link))
    XCTAssertEqual(JoinCode.Message.joining("Bumper Circuit"), "JOINING BUMPER CIRCUIT…")
    let (c, probe) = panel(.found(named))
    type(c, "K7QX4M"); c.submit()
    await settle(c, probe)
    XCTAssertEqual(c.header.text, "JOINING BUMPER CIRCUIT…"); XCTAssertEqual(probe.joined, [named])
  }

  @MainActor func testCheckingLocksTheCodeAndBackCancelsIt() async {
    let gate = Gate()
    let c = JoinCodeController(); c.joinDelay = 0
    var joined: [String] = []
    c.onJoin = { joined.append($0) }
    c.lookup = { _ in await gate.wait() }
    c.loadViewIfNeeded()
    type(c, "K7QX4M"); c.submit()
    XCTAssertTrue(c.isChecking)
    c.cells.insertText("A"); c.cells.deleteBackward()
    XCTAssertEqual(c.cells.code, "K7QX4M", "the code being checked cannot change")
    c.submit()
    XCTAssertFalse(c.join.isEnabled)
    c.back.sendActions(for: .touchUpInside)
    XCTAssertFalse(c.isChecking)
    gate.open(.found(Self.link))
    try? await Task.sleep(for: .milliseconds(80))
    XCTAssertTrue(joined.isEmpty, "BACK means no join, even if the answer arrives later")
    XCTAssertEqual(c.header.text, "CHECKING THE CODE…")
  }
  @MainActor func testBackDuringJoiningCancelsTheJoin() async {
    let c = JoinCodeController(); c.joinDelay = 0.2
    var joined: [String] = []
    c.onJoin = { joined.append($0) }
    c.lookup = { _ in .found(Self.link) }
    c.loadViewIfNeeded()
    type(c, "K7QX4M"); c.submit()
    for _ in 0..<100 where !c.joined { try? await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(c.header.text, "COMPUTER FOUND. JOINING…")
    c.back.sendActions(for: .touchUpInside)
    XCTAssertTrue(c.leaving)
    try? await Task.sleep(for: .milliseconds(400))
    XCTAssertTrue(joined.isEmpty, "BACK while it says JOINING means no join")
  }
  /// Holds a lookup's answer until the test opens it.
  final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<JoinCode.Outcome, Never>?, opened: JoinCode.Outcome?
    func wait() async -> JoinCode.Outcome {
      await withCheckedContinuation { continuation in
        lock.lock()
        if let opened { lock.unlock(); continuation.resume(returning: opened); return }
        waiting = continuation; lock.unlock()
      }
    }
    func open(_ outcome: JoinCode.Outcome) {
      lock.lock(); let held = waiting; waiting = nil; opened = outcome; lock.unlock()
      held?.resume(returning: outcome)
    }
  }

  // MARK: Layout above the phone's keyboard

  func testThePanelAndItsKeysFitEveryScreenTogether() {
    struct Screen { let size: CGSize, safe: UIEdgeInsets }
    var screens: [Screen] = []
    for (size, top, bottom) in [(CGSize(width: 375, height: 667), CGFloat(20), CGFloat(0)), (CGSize(width: 402, height: 874), 62, 34),
      (CGSize(width: 440, height: 956), 62, 34), (CGSize(width: 390, height: 844), 47, 34)] {
      screens.append(Screen(size: size, safe: UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)))
      let side: CGFloat = top > 20 ? 62 : 0
      screens.append(Screen(size: CGSize(width: size.height, height: size.width), safe: UIEdgeInsets(top: 0, left: side, bottom: bottom > 0 ? 21 : 0, right: side)))
    }
    for size in [CGSize(width: 820, height: 1180), CGSize(width: 1032, height: 1376), CGSize(width: 744, height: 1133)] {
      screens.append(Screen(size: size, safe: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0)))
      screens.append(Screen(size: CGSize(width: size.height, height: size.width), safe: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0)))
    }
    for screen in screens {
      let l = JoinCodeLayout(size: screen.size, safe: screen.safe), name = "\(screen.size)"
      XCTAssertGreaterThanOrEqual(l.shell.minX, screen.safe.left, name)
      XCTAssertLessThanOrEqual(l.shell.maxX, screen.size.width - screen.safe.right, name)
      XCTAssertGreaterThanOrEqual(l.shell.minY, screen.safe.top, name)
      XCTAssertLessThanOrEqual(l.shell.maxY, screen.size.height - screen.safe.bottom, name)
      let parts = [l.header, l.cells, l.back, l.join, l.keyboard]
      for (i, part) in parts.enumerated() {
        XCTAssertTrue(l.shell.insetBy(dx: 10, dy: 8).contains(part), "\(name): \(part) outside \(l.shell)")
        for other in parts.dropFirst(i + 1) { XCTAssertFalse(part.intersects(other), "\(name): \(part) / \(other)") }
      }
      // The keys sit right under the panel: no empty gap between them.
      let panelBottom = max(l.cells.maxY, l.back.maxY, l.join.maxY)
      XCTAssertGreaterThanOrEqual(l.keyboard.minY, panelBottom, name)
      XCTAssertLessThanOrEqual(l.keyboard.minY - panelBottom, 14 * l.scale + 0.5, name)
      // Keys at least 44 points tall and wide enough for a thumb; the shell hugs its parts.
      let rowH = (l.keyboard.height - 3 * l.keyGap) / 4, unit = (l.keyboard.width - 9 * l.keyGap) / 10
      XCTAssertGreaterThanOrEqual(rowH, 44 - 0.01, name)
      XCTAssertGreaterThanOrEqual(unit, 27, name)
      XCTAssertLessThanOrEqual(unit, rowH * 1.5 + 1, name)
      XCTAssertLessThanOrEqual(l.shell.maxY - l.keyboard.maxY, 26 * l.scale + 0.5, name)
      for key in [l.back, l.join] { XCTAssertGreaterThanOrEqual(key.width, 84, name); XCTAssertGreaterThanOrEqual(key.height, 44, name) }
      XCTAssertGreaterThanOrEqual(l.header.height, 46, name)
      XCTAssertGreaterThanOrEqual(l.cells.height, 52, name)
      XCTAssertGreaterThanOrEqual(l.cells.width / l.cells.height, 3.3, name)
      XCTAssertLessThanOrEqual(l.cells.width / l.cells.height, 4.01, name)
      XCTAssertEqual(l.wide, screen.size.width > screen.size.height, name)
      // Phones keep the base sizes; a tablet's panel grows with its screen, never past 1.4 times.
      let tablet = min(screen.size.width, screen.size.height) >= 700
      if tablet { XCTAssertGreaterThan(l.scale, 1.05, name) } else { XCTAssertEqual(l.scale, 1, name) }
      XCTAssertLessThanOrEqual(l.scale, 1.4, name)
    }
  }
  @MainActor func testTheCodeKeysLabelsFitOnTheSmallestPhone() {
    for size in [CGSize(width: 667, height: 375), CGSize(width: 375, height: 667)] {
      let c = JoinCodeController(); c.loadViewIfNeeded()
      c.view.frame = CGRect(origin: .zero, size: size); c.view.setNeedsLayout(); c.view.layoutIfNeeded()
      c.keyboard.layoutIfNeeded()
      for key in c.keyboard.keys + [c.keyboard.delete] {
        key.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(key.frame.height, 44 - 0.01, "\(size)")
        XCTAssertGreaterThanOrEqual(key.title.bounds.width, key.title.intrinsicContentSize.width * key.title.minimumScaleFactor, "\(size) clips \(key.title.text ?? "")")
        XCTAssertGreaterThanOrEqual(key.title.font.pointSize, 11, "\(size)")
      }
      XCTAssertTrue(c.view.bounds.contains(c.keyboard.frame), "\(size)")
    }
  }

  @MainActor func testCellsShowTheirCharactersInsideTheirGlass() throws {
    let c = JoinCodeController(); c.loadViewIfNeeded()
    for size in [CGSize(width: 667, height: 375), CGSize(width: 375, height: 667), CGSize(width: 956, height: 440)] {
      c.view.frame = CGRect(origin: .zero, size: size); c.view.setNeedsLayout(); c.view.layoutIfNeeded()
      c.setCode("WM8WM8"); c.cells.layoutIfNeeded()
      let glyphs = descendants(c.cells).compactMap { $0 as? UILabel }
      XCTAssertEqual(glyphs.count, 6)
      XCTAssertEqual(glyphs.compactMap(\.text), ["W", "M", "8", "W", "M", "8"])
      for glyph in glyphs {
        let box = try XCTUnwrap(glyph.superview)
        XCTAssertTrue(box.bounds.contains(glyph.frame), "\(size)")
        XCTAssertGreaterThanOrEqual(glyph.bounds.width, ceil(glyph.intrinsicContentSize.width * glyph.minimumScaleFactor), "\(size): W fits its cell")
        // The smallest phone held sideways keeps everything at its minimum; its code still reads at 15 points.
        XCTAssertGreaterThanOrEqual(glyph.font.pointSize, size == CGSize(width: 667, height: 375) ? 15 : 18, "\(size)")
        XCTAssertEqual(glyph.font.fontName, "Silkscreen-Regular", "\(size): the regular weight keeps 4, W, 2 and Z apart")
      }
    }
  }

  // MARK: Where ENTER CODE lives

  @MainActor func testTheScannerOffersEnterCodeWhereThePasteKeyWas() throws {
    let scanner = QRScanner()
    scanner.onCode = { _ in }
    scanner.loadViewIfNeeded()
    scanner.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    scanner.view.setNeedsLayout(); scanner.view.layoutIfNeeded()
    let key = scanner.codeKey
    XCTAssertEqual(key.title.text, "ENTER CODE")
    XCTAssertFalse(key.isHidden)
    XCTAssertEqual(key.accessibilityLabel, "Enter code")
    XCTAssertEqual(key.frame.maxX, scanner.view.bounds.midX - 6, accuracy: 0.5, "the bottom row's left key, where PASTE A LINK was")
    XCTAssertGreaterThan(key.frame.minY, scanner.view.bounds.height - 100)
    let titles = descendants(scanner.view).compactMap { ($0 as? KeyButton)?.title.text?.uppercased() }
    XCTAssertFalse(titles.contains { $0.contains("PASTE") }, "\(titles)")
    let without = QRScanner(); without.loadViewIfNeeded()
    XCTAssertTrue(without.codeKey.isHidden)
  }
  @MainActor func testThePairingMenuAndComputersOfferEnterCodeNotPaste() throws {
    let screen = LCDScreen(), bay = PairingBay(screen: screen)
    var opened = 0
    bay.onEnterCode = { opened += 1 }
    bay.show(.pair)
    // The home's glass says what to do in big words; ENTER CODE is START, and a row in the menu.
    XCTAssertEqual(screen.prompt?.title, "Scan QR code")
    XCTAssertNil(screen.menu)
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.pad.onMenu?()
    let rows = c.pad.screen.menu?.rows.map(\.title) ?? []
    XCTAssertEqual(Array(rows.prefix(2)), ["Scan QR code", "Enter code"], "\(rows)")
    XCTAssertFalse(rows.contains { $0.lowercased().contains("paste") }, "\(rows)")
    bay.show(.code)
    XCTAssertEqual(opened, 1); XCTAssertEqual(bay.mode, .pair)
    let computers = ComputersPanel(); computers.loadViewIfNeeded()
    let titles = descendants(computers.view).compactMap { ($0 as? KeyButton)?.title.text }
    XCTAssertTrue(titles.contains("ENTER CODE"), "\(titles)")
    XCTAssertFalse(titles.contains { $0.uppercased().contains("PASTE") })
    for code in ["S1", "S4"] {
      let issue = ConnectionIssue.make(code)
      XCTAssertFalse((issue.text + issue.action).lowercased().contains("paste"), code)
      XCTAssertTrue(issue.action.contains("ENTER CODE"), code)
    }
  }
  @MainActor func testAFoundLinkGoesWhereScannedLinksGo() throws {
    let defaults = UserDefaults.standard, savedName = defaults.object(forKey: "player-name")
    defaults.set("Ada", forKey: "player-name")
    defer { defaults.set(savedName, forKey: "player-name") }
    let byCode = GameViewController(); byCode.loadViewIfNeeded(); defer { byCode.session.close() }
    let byScan = GameViewController(); byScan.loadViewIfNeeded(); defer { byScan.session.close() }
    byCode.joinByCode(Self.link)
    byScan.join(Self.link, method: "qr")
    let code = try XCTUnwrap(byCode.session.pairing), scan = try XCTUnwrap(byScan.session.pairing)
    XCTAssertEqual(code.endpoint, scan.endpoint)
    XCTAssertEqual(code.room, "CODEJOIN"); XCTAssertEqual(code.room, scan.room)
    XCTAssertEqual(code.token, scan.token)
    XCTAssertEqual(code.origin, scan.origin)
    XCTAssertEqual(code.fingerprint, scan.fingerprint)
    XCTAssertEqual(code.endpoint.absoluteString, "ws://127.0.0.1:49641/ws")
  }
}

/// A loopback HTTP/1.1 server that answers /api/join-codes/<CODE> the way controller.plus does.
final class JoinCodeStub: @unchecked Sendable {
  private let listener: NWListener
  private let queue = DispatchQueue(label: "join-code-stub")
  private let lock = NSLock()
  private var seen: [String] = [], held: [NWConnection] = []
  var requests: [String] { lock.lock(); defer { lock.unlock() }; return seen }
  init(port: UInt16) throws {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
    parameters.allowLocalEndpointReuse = true
    listener = try NWListener(using: parameters)
    let ready = DispatchSemaphore(value: 0)
    listener.stateUpdateHandler = { state in
      if case .ready = state { ready.signal() }
      if case .failed = state { ready.signal() }
    }
    listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
    listener.start(queue: queue)
    guard ready.wait(timeout: .now() + 5) == .success, listener.state == .ready else {
      listener.cancel(); throw URLError(.cannotConnectToHost)
    }
  }
  func stop() {
    listener.cancel()
    lock.lock(); let open = held; held.removeAll(); lock.unlock()
    open.forEach { $0.cancel() }
  }
  private func serve(_ connection: NWConnection) {
    connection.start(queue: queue)
    read(connection, Data())
  }
  private func read(_ connection: NWConnection, _ sofar: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, done, error in
      guard let self else { return }
      let all = sofar + (data ?? Data())
      guard let head = String(data: all, encoding: .utf8), head.contains("\r\n\r\n") else {
        if done || error != nil { connection.cancel() } else { self.read(connection, all) }
        return
      }
      self.lock.lock(); self.seen.append(head); self.lock.unlock()
      let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? ""
      switch path {
      case "/api/join-codes/K7QX4M": self.answer(connection, 200, #"{"link":"\#(JoinCodeTests.link)"}"#)
      case "/api/join-codes/MANY23": self.answer(connection, 429, #"{"error":"too_many"}"#)
      case "/api/join-codes/BRKN55": self.answer(connection, 500, "{}")
      case "/api/join-codes/JUNK22": self.answer(connection, 200, "<html>not json</html>")
      case "/api/join-codes/HANG99": self.lock.lock(); self.held.append(connection); self.lock.unlock()
      default: self.answer(connection, 404, "{}")
      }
    }
  }
  private func answer(_ connection: NWConnection, _ status: Int, _ body: String) {
    let reason = [200: "OK", 404: "Not Found", 429: "Too Many Requests", 500: "Internal Server Error"][status] ?? "Status"
    let payload = Data(body.utf8)
    let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
    connection.send(content: Data(head.utf8) + payload, completion: .contentProcessed { _ in connection.cancel() })
  }
}
