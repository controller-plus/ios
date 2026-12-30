import XCTest
@testable import ControllerPlus

/// Usage data's visits and games. The Android app has the same cases (VisitLogTest.kt).
@MainActor final class VisitLogTests: XCTestCase {
  private var now = 100.0, sent: [(name: String, fields: [String: Any])] = []
  private func make() -> VisitLog { VisitLog(send: { [unowned self] in sent.append(($0, $1)) }, now: { [unowned self] in now }) }
  private func fields(_ name: String, _ index: Int = 0, line: UInt = #line) -> [String: Any] {
    let all = sent.filter { $0.name == name }
    guard all.indices.contains(index) else { XCTFail("no \(name) \(index)", line: line); return [:] }
    return all[index].fields
  }
  private func check(_ got: [String: Any], _ wanted: [String: AnyHashable], line: UInt = #line) {
    var rest = got
    if let rid = rest.removeValue(forKey: "rid") { XCTAssertTrue(PerfLimits.isRid(rid as? String ?? ""), line: line) }
    XCTAssertEqual(rest as? [String: AnyHashable], wanted, line: line)
  }

  func testAFirstVisitThatOnlyLooksAround() {
    let log = make()
    log.opened(newInstall: true)
    for screen in ["home", "home", "scanner", "scanner", "home", "nonsense"] { log.see(screen); now += 2 }
    log.closed(on: "home")
    check(fields("visit_end"), ["s": 12, "last": "home", "first": true, "joins": 0, "path": "home>scanner>home"])
    // A second report of the same end adds nothing, and the next visit is not the first.
    log.closed(on: "home"); XCTAssertEqual(sent.count, 1)
    log.opened(newInstall: true); log.closed(on: "menu")
    check(fields("visit_end", 1), ["s": 0, "last": "menu", "first": false, "joins": 0, "path": "menu"])
  }
  func testALongPathKeepsItsStartAndItsEnd() {
    let log = make()
    log.opened()
    for i in 0..<30 { log.see(i % 2 == 0 ? "home" : "menu") }
    log.closed(on: "guide")
    let path = (fields("visit_end")["path"] as? String ?? "").split(separator: ">")
    XCTAssertEqual(path.count, VisitLog.longestPath)
    XCTAssertEqual(path.prefix(3), ["home", "menu", "home"]); XCTAssertEqual(path.last, "guide")
  }
  func testAKeyThatOpensTheWebsiteIsTheLastStep() {
    let log = make()
    log.opened(newInstall: true); log.see("scanner"); log.leaves(for: "site"); now += 1
    log.closed(on: "scanner")
    check(fields("visit_end"), ["s": 1, "last": "site", "first": true, "joins": 0, "path": "scanner>site"])
    log.opened(); log.leaves(for: "site"); now += 60; log.closed(on: "home")
    XCTAssertEqual(fields("visit_end", 1)["last"] as? String, "home", "a minute later the app was closed, not left for the site")
  }
  func testAScanThatWorksAndAGameThatIsLeft() {
    let log = make()
    log.opened(); log.trying(.qr, desktop: false); now += 0.8412
    log.ready(mode: "gamepad")
    check(log.joined(route: "relay"), ["route": "relay", "kind": "game", "by": "qr", "ms": 841])
    log.see("wheel"); log.pressed(); now += 90
    log.left(); now += 1; log.closed(on: "home")
    check(fields("play_end"), ["mode": "wheel", "kind": "game", "s": 90, "why": "left", "back": 0, "input": true])
    XCTAssertEqual(fields("visit_end")["joins"] as? Int, 1)
    XCTAssertTrue(sent.allSatisfy { $0.name != "join_fail" })
  }
  /// "Did it work?" is about the game that has just ended, and only that one.
  func testAnAnswerNamesTheGameThatHasJustEnded() {
    let log = make()
    log.opened(newInstall: true); log.worked(true)
    XCTAssertTrue(sent.isEmpty, "there was no game to answer for")
    log.trying(.qr, desktop: true); log.ready(mode: "gamepad"); _ = log.joined(route: "direct"); log.see("flight"); now += 30
    log.left(); log.worked(false)
    check(fields("worked"), ["mode": "flight", "kind": "desktop", "yes": false])
  }
  /// The page that shows how to play on a computer is a step of a visit.
  func testTheComputerPageIsAStep() {
    let log = make()
    log.opened(newInstall: true); log.see("scanner"); log.see("computer"); now += 5
    log.closed(on: "computer")
    check(fields("visit_end"), ["s": 5, "last": "computer", "first": true, "joins": 0, "path": "scanner>computer"])
  }
  func testATryThatNeverGetsInSaysWhatThePhoneShowed() {
    let log = make()
    log.opened(); log.trying(.code, desktop: true); now += 4; log.status("N6"); now += 8; log.status("N1"); log.status(nil); now += 3
    log.trying(.qr, desktop: true)
    check(fields("join_fail"), ["by": "code", "kind": "desktop", "code": "N1", "s": 15])
    now += 2; log.closed(on: "home")
    check(fields("join_fail", 1), ["by": "qr", "kind": "desktop", "code": "none", "s": 2])
    // Told once. Back in front the same try may still get in, and the time away does not count.
    now += 500; log.opened(); now += 1.5; log.closed(on: "home"); XCTAssertEqual(sent.filter { $0.name == "join_fail" }.count, 2)
    now += 500; log.opened(); now += 0.25; log.ready(mode: "gamepad")
    check(log.joined(route: "local"), ["route": "local", "kind": "desktop", "by": "qr", "ms": 250])
  }
  func testTheNameQuestionIsAStepOfItsOwn() {
    let log = make()
    log.opened(); log.trying(.qr, desktop: false, asks: true); now += 20
    log.trying(.qr, desktop: false); now += 1; log.ready(mode: "gamepad")
    check(log.joined(route: "relay"), ["route": "relay", "kind": "game", "by": "qr", "ms": 1000])
    XCTAssertTrue(sent.isEmpty, "answering is not a failed try")
    log.left(); sent.removeAll(); log.trying(.link, desktop: false, asks: true); now += 7; log.left()
    check(fields("join_fail"), ["by": "link", "kind": "game", "code": "name", "s": 7])
  }
  func testABrokenConnectionThatComesBack() {
    let log = make()
    log.trying(.again, desktop: true); log.ready(mode: "remote"); _ = log.joined(route: "local"); now += 30
    log.dropped(); log.status("N3"); now += 10; log.ready(mode: "remote"); log.status(nil); now += 5
    log.ended()
    check(fields("play_end"), ["mode": "remote", "kind": "desktop", "s": 35, "why": "closed", "back": 1, "input": false])
  }
  func testAConnectionThatStaysBrokenWasLostNotLeft() {
    let log = make()
    log.ready(mode: "flight"); now += 30; log.dropped(); log.status("N5"); now += 40; log.left()
    check(fields("play_end"), ["mode": "flight", "kind": "game", "s": 30, "why": "lost", "back": 0, "input": false, "code": "N5"])
  }
  func testAGameThatWentAwayWasClosedNotLeft() {
    let log = make()
    log.ready(mode: "gamepad"); now += 10; log.host(present: true); now += 10
    log.host(present: false); now += 60; log.host(present: true); now += 5
    log.host(present: false); now += 100; log.closed(on: "gamepad"); log.left()
    check(fields("play_end"), ["mode": "gamepad", "kind": "game", "s": 25, "why": "closed", "back": 1, "input": false])
    XCTAssertEqual(sent.filter { $0.name == "play_end" }.count, 1)
  }
  func testLeavingTheAppEndsTheGameAndComingBackStartsAnother() {
    let log = make()
    log.opened(); log.trying(.qr, desktop: true); log.ready(mode: "gamepad"); _ = log.joined(route: "local"); log.see("trackpad"); now += 12
    log.closed(on: "trackpad"); log.dropped(); now += 300
    log.opened(); log.ready(mode: "gamepad"); log.see("trackpad"); now += 3; log.closed(on: "trackpad")
    check(fields("play_end"), ["mode": "trackpad", "kind": "desktop", "s": 12, "why": "app", "back": 0, "input": false])
    check(fields("play_end", 1), ["mode": "trackpad", "kind": "desktop", "s": 3, "why": "app", "back": 0, "input": false])
    // Something pressed before the app was put away still counts afterwards, and never for the next game.
    log.opened(); log.ready(mode: "trackpad"); log.pressed(); log.closed(on: "trackpad")
    log.opened(); log.ready(mode: "trackpad"); log.ended()
    XCTAssertEqual(fields("play_end", 3)["input"] as? Bool, true)
    log.trying(.qr, desktop: false); log.ready(mode: "gamepad"); _ = log.joined(route: "relay"); log.left()
    XCTAssertEqual(fields("play_end", 4)["input"] as? Bool, false)
    XCTAssertEqual(fields("visit_end", 1)["joins"] as? Int, 0, "the same game again is not a new join")
  }
}

/// A connection that answers only what the test hands it.
private final class QuietSocket: SessionCandidate, @unchecked Sendable {
  private let lock = NSLock()
  private var frames = [String](), over = false
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  func answer(_ frame: String) { lock.withLock { frames.append(frame) } }
  func resume() {}
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) { completionHandler(nil) }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) { lock.withLock { over = true } }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while true {
      let (done, frame) = lock.withLock { (over, frames.isEmpty ? nil : frames.removeFirst()) }
      if done { throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled) }
      if let frame { return .string(frame) }
      try await Task.sleep(for: .milliseconds(2))
    }
  }
}

/// The same records, from the app's own controller screen and connection.
@MainActor final class VisitWiringTests: XCTestCase {
  private var sent: [(name: String, fields: [String: Any])] = [], sockets: [QuietSocket] = []
  private func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(4)) }
    XCTAssertTrue(condition(), what)
  }
  private func value<T: Equatable>(_ name: String, _ field: String, as type: T.Type = T.self) -> T? { sent.last { $0.name == name }?.fields[field] as? T }
  private let link = "https://controller.plus/j#v=1&room=ABCD2345&token=" + String(repeating: "t", count: 32) + "&local=192.0.2.4:49631"
  private let welcome = #"{"v":1,"type":"welcome","role":"player","playerId":"p1","connection":{"route":"developer"}}"#

  func testTheControllersOwnConnectionTellsHowItWent() async throws {
    let log = VisitLog.shared, name = UserDefaults.standard.string(forKey: "player-name")
    UserDefaults.standard.set("Silver Tiger", forKey: "player-name")
    defer { VisitLog.shared = log; UserDefaults.standard.set(name, forKey: "player-name") }
    VisitLog.shared = VisitLog(send: { [unowned self] in sent.append(($0, $1)) })
    let controller = GameViewController()
    controller.loadViewIfNeeded()
    controller.session.socketFactory = { [unowned self] _, _ in sockets.append(QuietSocket()); return sockets.last! }
    addTeardownBlock { @MainActor in controller.session.close() }

    // A game answers, then goes away. Scanning the next code ends it: it was closed, not left.
    controller.join(link, method: "qr")
    sockets.last?.answer(welcome)
    await until("the game answers") { controller.session.ready }
    sockets.last?.answer(#"{"v":1,"type":"state","room":{"host":false}}"#)
    await until("the game goes away") { controller.session.hostPresent == false }
    controller.join(link, method: "code")
    XCTAssertEqual(value("play_end", "why"), "closed"); XCTAssertEqual(value("play_end", "kind"), "game")
    XCTAssertEqual(value("play_end", "input"), false)

    // This one never answers, and the app is put away.
    controller.perform(NSSelectorFromString("background"))
    XCTAssertEqual(value("join_fail", "by"), "code"); XCTAssertNotNil(value("join_fail", "code", as: String.self))
    XCTAssertEqual(value("visit_end", "joins"), 1); XCTAssertEqual(sent.filter { $0.name == "play_end" }.count, 1)

    // Back in front it answers after all, and then the game refuses the phone: over, with the reason.
    controller.perform(NSSelectorFromString("foreground"))
    sockets.last?.answer(welcome)
    await until("the same try gets in") { controller.session.ready }
    sockets.last?.answer(#"{"v":1,"type":"error","code":"room_closed"}"#)
    await until("the game ends it") { sent.filter { $0.name == "play_end" }.count == 2 }
    XCTAssertEqual(value("play_end", "why"), "closed"); XCTAssertEqual(value("play_end", "code"), controller.session.issue?.code)
    controller.perform(NSSelectorFromString("background"))
    XCTAssertEqual(sent.map(\.name), ["play_end", "join_fail", "visit_end", "play_end", "visit_end"])
  }
}
