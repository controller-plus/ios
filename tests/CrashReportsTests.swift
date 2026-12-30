import UIKit
import XCTest
@testable import ControllerPlus

/// Answers every analytics POST locally with 202 and keeps what was sent.
private final class CrashReportsProtocol: URLProtocol {
  static var bodies: [[String: Any]] = []
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    var data = request.httpBody ?? Data()
    if data.isEmpty, let stream = request.httpBodyStream {
      stream.open(); defer { stream.close() }
      var buffer = [UInt8](repeating: 0, count: 4096)
      while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
    }
    DispatchQueue.main.sync { Self.bodies.append((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]) }
    client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 202, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data())
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

/// Settings › Crash reports (Kaan, 21 Dec 2026: off by default). The app health records start off
/// on every install, upgrades included, and are sent only after the player turns them on. Turning
/// them off deletes the ones not sent yet; Usage data off turns them off until the player turns
/// them on again. Product events keep following Usage data alone.
@MainActor final class CrashReportsTests: XCTestCase {
  private var suite = "", defaults: UserDefaults!, session: URLSession!, endpoint: URL?

  override func setUp() async throws {
    suite = "crash-reports-" + UUID().uuidString
    defaults = UserDefaults(suiteName: suite)!
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [CrashReportsProtocol.self]
    session = URLSession(configuration: config)
    endpoint = Analytics.endpoint
    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    CrashReportsProtocol.bodies = []
  }
  override func tearDown() async throws {
    session.invalidateAndCancel()
    defaults.removePersistentDomain(forName: suite)
    Analytics.endpoint = endpoint
  }
  private func make() -> Analytics {
    Analytics(defaults: defaults, session: session, launchArguments: [], attributionToken: { "campaign-token" },
              reportMilestone: { _, _ in }, clock: { 1000 })
  }
  private func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertTrue(condition(), what)
  }
  private func names(_ events: [[String: Any]]) -> [String] { events.compactMap { $0["n"] as? String } }
  private func health(_ events: [[String: Any]]) -> [String] { names(events).filter { $0.hasPrefix("perf_") } }
  private var saved: [[String: Any]] { defaults.array(forKey: "analytics.queue") as? [[String: Any]] ?? [] }
  private func measuring(_ a: Analytics) -> AppPerformance {
    let perf = AppPerformance(analytics: a, defaults: defaults, now: { 50 })
    perf.applicationState = { .inactive }
    perf.screen = { "wheel" }
    perf.start()
    return perf
  }
  /// One connected game: a round trip, then the game ends (a perf_link when measuring).
  private func play(_ perf: AppPerformance) { perf.roundTrip(40, route: "local"); perf.disconnected() }
  private let future = 9e9

  func testCrashReportsStartOffOnANewInstall() {
    let a = make()
    a.start()
    XCTAssertTrue(a.enabled, "Usage data keeps its own default")
    XCTAssertFalse(a.healthEnabled)
    XCTAssertFalse(a.healthCollecting)
    XCTAssertNil(defaults.object(forKey: "analytics.health"), "nothing is saved until the player chooses")
    let perf = measuring(a)
    defer { perf.stop() }
    XCTAssertFalse(perf.launchPending, "no launch time is measured")
    play(perf)
    perf.received([ExitReport(cause: .crash, signal: 11, windowStart: future, windowEnd: future + 1)])
    a.track("perf_frames", ["frames": 100, "late": 3])
    a.track("join")
    XCTAssertEqual(health(a.pendingEvents), [])
    XCTAssertEqual(names(a.pendingEvents).last, "join", "product events are recorded as before")
  }

  func testAnUpgradeStartsWithCrashReportsOffAndDeletesTheHealthRecordsAnOlderReleaseQueued() {
    // What a 1.21 install leaves: Usage data on (never saved) and health records queued under it.
    let older: [[String: Any]] = [
      ["n": "join", "t": 1, "s": 1, "v": "1.21.0", "g": "olderprocess"],
      ["n": "perf_link", "t": 2, "s": 2, "v": "1.21.0", "g": "olderprocess", "p": ["route": "local", "samples": 3, "rid": "oldrecord1"]],
      ["n": "perf_exit", "t": 3, "s": 3, "v": "1.21.0", "g": "olderprocess", "p": ["cause": "crash", "signal": 11, "rid": "oldrecord2"]],
    ]
    defaults.set(older, forKey: "analytics.queue")
    defaults.set(3, forKey: "analytics.seq")
    defaults.set(String(repeating: "c", count: 32), forKey: "analytics.install")
    let a = make()
    a.start()
    XCTAssertTrue(a.enabled)
    XCTAssertFalse(a.healthEnabled)
    XCTAssertEqual(names(a.pendingEvents), ["join", "app_open"])
    XCTAssertEqual(names(saved), ["join"], "deleted on disk too, before anything can be sent")
    // Control: the same queue with Crash reports on keeps its records.
    defaults.set(older, forKey: "analytics.queue")
    defaults.set(true, forKey: "analytics.health")
    let b = make()
    b.start()
    XCTAssertEqual(health(b.pendingEvents), ["perf_link", "perf_exit"])
  }

  func testTurningCrashReportsOnMeasuresAndSendsFromThatMomentOn() async throws {
    let a = make()
    a.start()
    let perf = measuring(a)
    defer { perf.stop() }
    play(perf)
    XCTAssertEqual(health(a.pendingEvents), [])
    let before = Date().timeIntervalSince1970
    a.healthEnabled = true
    XCTAssertTrue(a.healthCollecting)
    XCTAssertEqual(defaults.object(forKey: "analytics.health") as? Bool, true)
    let since = try XCTUnwrap(a.healthSince)
    XCTAssertGreaterThanOrEqual(since, before - 1)
    // The measuring already started follows the switch at once; the launch is long past.
    XCTAssertFalse(perf.launchPending)
    play(perf)
    // The OS's reports from before the switch stay unsent.
    perf.received([ExitReport(cause: .crash, signal: 11, windowStart: since - 3600, windowEnd: since - 60)])
    perf.received([ExitReport(cause: .crash, signal: 11, windowStart: since + 5, windowEnd: since + 10)])
    XCTAssertEqual(health(a.pendingEvents).filter { $0 != "perf_frames" && $0 != "perf_visit" }, ["perf_link", "perf_exit"])
    a.flush()
    await until("sent") { a.pendingEvents.isEmpty }
    let sent = CrashReportsProtocol.bodies.flatMap { $0["events"] as? [[String: Any]] ?? [] }
    XCTAssertEqual(health(sent).filter { $0 != "perf_frames" && $0 != "perf_visit" }, ["perf_link", "perf_exit"])
    let relaunch = make()
    relaunch.start()
    XCTAssertTrue(relaunch.healthEnabled, "the choice is kept")
  }

  func testTurningCrashReportsOffDeletesTheHealthRecordsNotSentYet() {
    let a = make()
    a.start()
    a.healthEnabled = true
    let perf = measuring(a)
    defer { perf.stop() }
    play(perf)
    a.track("join")
    a.saveNow()
    a.waitForSaves()
    XCTAssertEqual(health(saved), ["perf_link"])
    a.healthEnabled = false
    XCTAssertFalse(a.healthCollecting)
    XCTAssertEqual(defaults.object(forKey: "analytics.health") as? Bool, false)
    XCTAssertEqual(health(a.pendingEvents), [])
    XCTAssertEqual(names(a.pendingEvents).last, "join", "the other events stay")
    a.waitForSaves()
    XCTAssertEqual(health(saved), [], "deleted on disk too")
    XCTAssertEqual(names(saved).last, "join")
    play(perf)
    perf.received([ExitReport(cause: .crash, signal: 11, windowStart: future, windowEnd: future + 1)])
    a.track("perf_link", ["route": "relay", "samples": 1])
    XCTAssertEqual(health(a.pendingEvents), [], "nothing is measured or recorded any more")
    let relaunch = make()
    relaunch.start()
    XCTAssertFalse(relaunch.healthEnabled)
    XCTAssertEqual(health(relaunch.pendingEvents), [])
  }

  func testUsageDataOffTurnsCrashReportsOffUntilThePlayerTurnsThemOnAgain() {
    let a = make()
    a.start()
    var changes: [Bool] = []
    a.onHealthChange = { changes.append($0) }
    a.healthEnabled = true
    a.track("perf_link", ["route": "local", "samples": 1, "rid": "linkrecord"])
    XCTAssertEqual(health(a.pendingEvents), ["perf_link"])
    a.enabled = false
    XCTAssertFalse(a.healthEnabled)
    XCTAssertEqual(defaults.object(forKey: "analytics.health") as? Bool, false)
    XCTAssertTrue(a.pendingEvents.isEmpty)
    a.healthEnabled = true
    XCTAssertFalse(a.healthEnabled, "it cannot be turned on without Usage data")
    XCTAssertEqual(defaults.object(forKey: "analytics.health") as? Bool, false)
    a.enabled = true
    XCTAssertFalse(a.healthEnabled, "Usage data back on leaves it off")
    let relaunch = make()
    relaunch.start()
    XCTAssertFalse(relaunch.healthEnabled)
    a.healthEnabled = true
    XCTAssertTrue(a.healthEnabled)
    XCTAssertEqual(changes, [true, false, true], "health measuring follows each change once")
  }

  /// The row sits under Usage data in ABOUT, and with Usage data off it says what to do first.
  func testTheCrashReportsRowSitsUnderUsageDataAndAsksForItFirst() throws {
    let shared = Analytics.shared, usage = shared.enabled
    let health = UserDefaults.standard.object(forKey: "analytics.health"), language = L10n.choice, mode = ControllerMode.saved
    defer {
      shared.enabled = usage
      if let health { UserDefaults.standard.set(health, forKey: "analytics.health") } else { UserDefaults.standard.removeObject(forKey: "analytics.health") }
      L10n.choose(language); ControllerMode.saved = mode
    }
    XCTAssertTrue(L10n.choose("en"))
    ControllerMode.saved = .gamepad
    let c = GameViewController(); c.loadViewIfNeeded()
    defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
    c.render(["kind": "gamepad", "modes": ["gamepad"]]); c.view.layoutIfNeeded()
    c.pad.onMenu?()
    let menu = try c.pad.screen.openList("Help and more")
    let titles = menu.rows.map(\.title)
    let usageRow = try XCTUnwrap(titles.firstIndex(of: "Usage data")), row = try XCTUnwrap(titles.firstIndex(of: "Crash reports"))
    XCTAssertEqual(row, usageRow + 1)
    XCTAssertEqual(menu.rows[row].help, "Crashes, launch time, smoothness and connection speed. Needs Usage data.")
    XCTAssertTrue(menu.rows[row].adjustable)
    shared.enabled = false
    menu.rows[row].action(1)
    XCTAssertFalse(shared.healthEnabled)
    XCTAssertEqual(c.pad.screen.noticeView.accessibilityLabel, "TURN ON USAGE DATA FIRST")
    shared.enabled = true
    let off = menu.rows[row].value?()
    menu.rows[row].action(1)
    XCTAssertTrue(shared.healthEnabled)
    XCTAssertNotEqual(menu.rows[row].value?(), off)
    menu.rows[row].action(1)
    XCTAssertFalse(shared.healthEnabled)
    XCTAssertEqual(menu.rows[row].value?(), off)
  }

  /// Every catalog carries the new words, and the old Usage data texts that named crashes are gone.
  func testEveryCatalogHasTheCrashReportsWords() throws {
    let keys = ["Crash reports", "Crashes, launch time, smoothness and connection speed. Needs Usage data.",
                "Off unless you turn it on. Sends crash reports, launch time, smoothness and connection speed with the random install ID, so problems can be found and fixed. Needs Usage data. Turning it off deletes reports not yet sent.",
                "Turn on Usage data first", "A random ID links usage, purchases and install source.",
                "A random install ID links app activity, purchases and install sources. Turn this off to stop sending reports."]
    let gone = ["A random ID links usage, purchases, install source, crashes and performance.",
                "A random install ID links app activity, purchases, install sources, crash reports and performance data. Turn this off to stop sending reports."]
    var checked = 0
    for tag in L10n.tags where tag != "en" {
      let url = try XCTUnwrap(L10n.catalogURL(tag, in: .main), tag)
      let catalog = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: String], tag)
      for key in keys { XCTAssertFalse((catalog[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(tag): \(key)") }
      for key in gone { XCTAssertNil(catalog[key], "\(tag): \(key)") }
      XCTAssertNotEqual(catalog["Crash reports"], catalog["Usage data"], tag)
      checked += 1
    }
    XCTAssertEqual(checked, 60)
  }

  /// The real menu, drawn in every language on the smallest phone held both ways: the row's name
  /// stays on one line, narrowed no more than the menu's other rows, and its help within three
  /// lines, neither squeezed nor cut; the message for Usage data off fits one page of the glass.
  func testTheCrashReportsWordsFitTheGlassInEveryLanguage() throws {
    let language = L10n.choice, mode = ControllerMode.saved
    defer { L10n.choose(language); ControllerMode.saved = mode }
    func natural(_ line: LCDScreen.InkLine) -> CGFloat {
      (line.text as NSString).size(withAttributes: [.font: Theme.pixel(line.size, bold: line.bold)]).width
    }
    func squashless(_ s: String) -> String { s.filter { !$0.isWhitespace } }
    var smallest: (CGFloat, String) = (1, ""), report: [String] = []
    for tag in L10n.tags {
      XCTAssertTrue(L10n.choose(tag), tag)
      XCTAssertTrue(L10n.pixelFaceFits, tag)
      for (kind, size) in [(ControllerMode.gamepad, CGSize(width: 667, height: 375)), (.remote, CGSize(width: 375, height: 667))] {
        ControllerMode.saved = kind
        let c = GameViewController(); c.loadViewIfNeeded()
        defer { c.session.close() }
        c.view.frame = CGRect(origin: .zero, size: size)
        c.render(["kind": "gamepad", "modes": [kind.rawValue]]); c.view.layoutIfNeeded()
        c.pad.onMenu?()
        let screen = c.pad.screen, first = try XCTUnwrap(screen.menu, tag)
        let w = screen.bounds.width, h = screen.bounds.height, l = min(50, h / 7.6), pad = max(6, w * 0.025)
        let base = min(l * 0.52, (w - pad * 2) / 17), footer = h - l * 2.1
        let helpArea = CGRect(x: pad, y: footer + l * 0.15, width: w - pad * 2, height: l * 1.12)
        // A long name is narrowed once it is at its smallest size, as the menu's other rows already
        // are in some languages on the smallest phones: the new row is never narrowed more than the
        // narrowest row the menu already shows in that language.
        var narrowest: CGFloat = 1, menu = first
        for list in ["", "Controls", "Look", "Sound and vibration", "Help and more"] {
          if !list.isEmpty {
            screen.menu = first; menu = try screen.openList(list)
          }
          for (index, other) in menu.rows.enumerated() where other.title != "Crash reports" {
            menu.cursor = index
            screen.setNeedsDisplay(); screen.layer.displayIfNeeded()
            let name = "\(index + 1) \(other.shownTitle.shownUppercased(naming: other.names))"
            if let line = screen.paintedLines.first(where: { $0.text == name }) { narrowest = min(narrowest, line.rect.width / natural(line)) }
          }
        }
        for title in ["Usage data", "Crash reports"] {
          let index = try XCTUnwrap(menu.rows.firstIndex { $0.title == title }, tag)
          let row = menu.rows[index], at = "\(tag) \(kind.rawValue) \(title)"
          menu.cursor = index
          screen.setNeedsDisplay(); screen.layer.displayIfNeeded()
          let painted = screen.paintedLines
          let name = "\(index + 1) \(row.shownTitle.shownUppercased(naming: row.names))"
          let line = try XCTUnwrap(painted.first { $0.text == name }, "\(at): one line, whole")
          let width = line.rect.width / natural(line)
          if title == "Crash reports" {
            XCTAssertGreaterThanOrEqual(width, narrowest - 0.001, "\(at): narrowed to \(width), more than the menu's narrowest row \(narrowest)")
          }
          let help = painted.filter { abs($0.box.minY - helpArea.minY) < 0.01 && abs($0.box.height - helpArea.height) < 0.01 }
          XCTAssertEqual(squashless(help.map(\.text).joined()), squashless(try XCTUnwrap(row.shownHelp, at).shownUppercased), "\(at): help whole")
          XCTAssertLessThanOrEqual(help.count, 3, at)
          for part in help { XCTAssertGreaterThanOrEqual(part.rect.width, natural(part) - 0.5, "\(at): help squeezed: \(part.text)") }
          let shrink = min(line.size / base, (help.map(\.size).min() ?? 0) / (base * 0.78))
          if shrink < smallest.0 { smallest = (shrink, at) }
          report.append(String(format: "%@ name %.2f width %.2f (narrowest row %.2f) help %ld lines %.2f", at, line.size / base, width, narrowest, help.count, (help.map(\.size).min() ?? 0) / (base * 0.78)))
        }
        screen.say(tr("Turn on Usage data first"), seconds: 3)
        screen.layoutIfNeeded(); screen.noticeView.setNeedsLayout(); screen.noticeView.layoutIfNeeded()
        XCTAssertFalse(screen.noticeView.isHidden, tag)
        XCTAssertEqual(screen.noticeView.pages.count, 1, "\(tag) \(kind.rawValue): \(screen.noticeView.pages)")
      }
    }
    print("CRASH REPORTS FIT\n" + report.joined(separator: "\n") + "\nsmallest \(smallest)")
  }
}
