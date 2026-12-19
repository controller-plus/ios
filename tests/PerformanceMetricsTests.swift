import XCTest
@testable import ControllerPlus

/// Deterministic checks of the health counters and the OS report classifier.
final class PerformanceMetricsTests: XCTestCase {
  private let hz = 1.0 / 60

  private func run(_ gaps: [Double], into counter: inout FrameCounter, from start: Double = 100) {
    var t = start
    counter.tick(t, target: t + hz)
    for gap in gaps { t += gap; counter.tick(t, target: t + hz) }
  }

  func testFramesCountLateSlowFrozenAndMissedRefreshes() {
    var c = FrameCounter()
    run(Array(repeating: hz, count: 100) + [0.1, 0.8, 2 * hz], into: &c)
    let f = c.fields(minimumFrames: 1)!
    XCTAssertEqual(f["frames"], 103)
    XCTAssertEqual(f["slow"], 2, "100 ms and 800 ms are over 50 ms")
    XCTAssertEqual(f["frozen"], 1, "only the 800 ms gap is 700 ms or more")
    XCTAssertEqual(f["late"], 3)
    XCTAssertEqual(f["missed"], 5 + 47 + 1)
    XCTAssertEqual(f["maxMs"], 800)
    XCTAssertEqual(f["elapsedMs"], Int(((100 + 2) * hz + 0.9) * 1000 + 0.5))
    XCTAssertLessThanOrEqual(f["late"]!, f["frames"]!)
  }

  func testPausesAreNeverCountedAsFrames() {
    var c = FrameCounter()
    run(Array(repeating: hz, count: 70), into: &c)
    c.pause()
    // Five minutes in the background, then a fresh window.
    run(Array(repeating: hz, count: 10), into: &c, from: 400)
    let f = c.fields()!
    XCTAssertEqual(f["frames"], 80)
    XCTAssertEqual(f["slow"], 0)
    XCTAssertEqual(f["maxMs"], 17)
  }

  func testTinyWindowsAreDebouncedAndBadTimestampsIgnored() {
    var c = FrameCounter()
    run(Array(repeating: hz, count: 20), into: &c)
    XCTAssertNil(c.fields(), "under 60 frames says nothing")
    c.tick(50, target: 50)       // time going backwards, with no refresh budget
    c.tick(51, target: 51 + hz)  // so the next gap has nothing to be measured against
    XCTAssertEqual(c.frames, 20)
    c.reset()
    XCTAssertNil(c.fields(minimumFrames: 1))
  }

  func testLinkSummariesCarryRouteSlowAndReconnects() {
    var l = LinkCounter()
    XCTAssertNil(l.drain(), "no samples, no summary")
    l.reconnected()
    l.route = "relay"
    for ms in [20.0, 30, 160, 149.4, .nan, -1] { l.add(ms) }
    let p = l.drain()!
    XCTAssertEqual(p["route"] as? String, "relay")
    XCTAssertEqual(p["samples"] as? Int, 4)
    XCTAssertEqual(p["totalMs"] as? Int, 20 + 30 + 160 + 149)
    XCTAssertEqual(p["maxMs"] as? Int, 160)
    XCTAssertEqual(p["slow"] as? Int, 1)
    XCTAssertEqual(p["reconnects"] as? Int, 1)
    XCTAssertEqual(l.route, "relay")
    XCTAssertEqual(l.samples, 0)
  }

  func testRoutesUseTheContractNames() {
    XCTAssertEqual(LinkRoute.name(peerRoute: "lan", socketRoute: "relay", premium: false, local: false), "local")
    XCTAssertEqual(LinkRoute.name(peerRoute: "p2p", socketRoute: "relay", premium: true, local: false), "direct")
    XCTAssertEqual(LinkRoute.name(peerRoute: "turn", socketRoute: "relay", premium: true, local: false), "relay")
    XCTAssertEqual(LinkRoute.name(peerRoute: nil, socketRoute: "relay", premium: true, local: false), "pro")
    XCTAssertEqual(LinkRoute.name(peerRoute: nil, socketRoute: "relay", premium: false, local: false), "relay")
    XCTAssertEqual(LinkRoute.name(peerRoute: nil, socketRoute: "developer", premium: false, local: false), "game")
    XCTAssertEqual(LinkRoute.name(peerRoute: nil, socketRoute: "", premium: false, local: true), "local")
    XCTAssertEqual(LinkRoute.name(peerRoute: nil, socketRoute: "", premium: false, local: false), "game")
  }

  func testVisitsBankForegroundTimeOnly() {
    var v = VisitClock()
    v.activate(10)
    v.deactivate(12.5)           // Control Center
    v.deactivate(13)             // twice is harmless
    v.activate(100)              // 87 s away is not counted
    XCTAssertEqual(v.pending(101), 3.5, accuracy: 1e-9)
    XCTAssertEqual(v.take(101), 3500)
    XCTAssertEqual(v.take(101.0001), nil, "under 1 ms is nothing")
    XCTAssertEqual(v.take(102), 1000, "still active: the checkpoint keeps counting")
    v.deactivate(103)
    XCTAssertEqual(v.take(500), 1000)
    XCTAssertNil(v.take(600))
  }

  func testExitReportsKeepOnlyContractFieldsAndValidValues() {
    let crash = ExitReport(cause: .crash, signal: 11, build: "2612181540", version: "1.21.2", windowStart: 1000, windowEnd: 2000)
    let p = crash.fields(rid: "abcDEF12_-")
    XCTAssertEqual(Set(p.keys), ["cause", "count", "rid", "signal", "affectedBuild", "affectedVersion"])
    XCTAssertEqual(p["cause"] as? String, "crash")
    XCTAssertEqual(p["count"] as? Int, 1)
    XCTAssertEqual(p["signal"] as? Int, 11)
    let odd = ExitReport(cause: .hang, count: 5000, signal: 300, durationMs: 9_999_999, build: "12a", version: "1.2", windowStart: 0, windowEnd: 1)
    let q = odd.fields(rid: "abcdefgh")
    XCTAssertEqual(q["count"] as? Int, 1000)
    XCTAssertEqual(q["durationMs"] as? Int, 3_600_000)
    XCTAssertNil(q["signal"])
    XCTAssertNil(q["affectedBuild"])
    XCTAssertNil(q["affectedVersion"])
  }

  func testExitReportsAreDedupedMergedAndFilteredByConsentTime() {
    let a = ExitReport(cause: .crash, signal: 6, build: "7", version: "1.0.0", windowStart: 100, windowEnd: 200)
    let hang = ExitReport(cause: .hang, durationMs: 1200, build: "7", windowStart: 100, windowEnd: 200)
    let merged = ExitReport.merged([a, a, hang])
    XCTAssertEqual(merged.map(\.count), [2, 1])
    let first = ExitReport.accept(merged, seen: [], notBefore: nil)
    XCTAssertEqual(first.new.count, 2)
    let again = ExitReport.accept(merged, seen: first.seen, notBefore: nil)
    XCTAssertTrue(again.new.isEmpty, "a redelivered report is never sent twice")
    let later = ExitReport(cause: .cpu, durationMs: 90_000, windowStart: 500, windowEnd: 600)
    let filtered = ExitReport.accept([hang, later], seen: [], notBefore: 300)
    XCTAssertEqual(filtered.new.map(\.cause), [.cpu], "nothing from before usage data was turned back on")
    let many = (0..<100).map { ExitReport(cause: .disk, windowStart: Double($0), windowEnd: Double($0) + 1) }
    XCTAssertEqual(ExitReport.accept(many, seen: [], notBefore: nil).seen.count, 64)
  }

  func testIdentifiersAndVersionsAreValidated() {
    let rid = PerfLimits.rid()
    XCTAssertTrue(PerfLimits.isRid(rid))
    XCTAssertNotEqual(rid, PerfLimits.rid())
    XCTAssertFalse(PerfLimits.isRid("short"))
    XCTAssertFalse(PerfLimits.isRid("has space in it"))
    XCTAssertEqual(PerfLimits.build("2612181540"), "2612181540")
    XCTAssertNil(PerfLimits.build("1234567890123456789"))
    XCTAssertNil(PerfLimits.build(""))
    XCTAssertEqual(PerfLimits.version("1.21.2"), "1.21.2")
    XCTAssertNil(PerfLimits.version("1.21"))
    XCTAssertNil(PerfLimits.version("1.2.x"))
    XCTAssertEqual(AnalyticsContext.language("zh-Hant-HK"), "zh-Hant-HK")
    XCTAssertNil(AnalyticsContext.language("tr_TR"))
    XCTAssertNil(AnalyticsContext.language(""))
  }

  func testContextFieldsUseTheContractEnums() {
    let c = AnalyticsContext(build: "42", env: "testflight", os: "ios", osMajor: 18, device: "phone")
    let p = c.fields(lang: "tr", screen: "wheel")
    XCTAssertEqual(p["build"] as? String, "42")
    XCTAssertEqual(p["lang"] as? String, "tr")
    XCTAssertEqual(p["screen"] as? String, "wheel")
    XCTAssertNil(c.fields(lang: nil, screen: "settings")["screen"], "only listed screens")
    let env = AnalyticsContext.environment()
    XCTAssertTrue(["appstore", "testflight", "debug", "simulator", "sideload", "unknown"].contains(env), env)
  }

  /// Release-style cost of the per-frame and per-ping work (prints the measured numbers).
  func testCountersStayCheapAtHighVolume() {
    var c = FrameCounter()
    let n = 1_000_000
    var t = 0.0
    let begin = ProcessInfo.processInfo.systemUptime
    for i in 0..<n {
      t += i % 997 == 0 ? 0.12 : hz
      c.tick(t, target: t + hz)
    }
    let frameNs = (ProcessInfo.processInfo.systemUptime - begin) / Double(n) * 1e9
    var l = LinkCounter()
    let begin2 = ProcessInfo.processInfo.systemUptime
    for i in 0..<n { l.add(Double(i % 300)) }
    let pingNs = (ProcessInfo.processInfo.systemUptime - begin2) / Double(n) * 1e9
    print(String(format: "PERF frame tick %.1f ns, ping sample %.1f ns (%d each)", frameNs, pingNs, n))
    XCTAssertEqual(c.fields()?["frames"], n - 1, "the first callback only starts the interval")
    XCTAssertEqual(c.fields()?["slow"], (0..<n).filter { $0 % 997 == 0 && $0 > 0 }.count)
    XCTAssertEqual(l.samples, n)
    XCTAssertLessThan(frameNs, 1000, "a frame must cost well under a microsecond")
    XCTAssertLessThan(pingNs, 1000)
  }
}
