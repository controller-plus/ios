import XCTest
@testable import ControllerPlus

final class PlayReviewTests: XCTestCase {
  func testOnlyActiveTimeCounts() {
    var game = PlayedGame()
    XCTAssertFalse(game.qualifies(at: 3600))
    var held = Controls()
    held.buttons[0] = 1
    for second in 0...1800 {
      held.axes[0] = second.isMultiple(of: 2) ? 0.06 : -0.06
      game.controls(held, at: Double(second))
    }
    XCTAssertEqual(game.seconds, 0)
    for second in 0...599 { game.action(at: 1800 + Double(second)) }
    XCTAssertFalse(game.qualifies(at: 2399))
    game.action(at: 2400)
    XCTAssertTrue(game.qualifies(at: 2400))
    XCTAssertTrue(game.qualifies(at: 2445))
    XCTAssertFalse(game.qualifies(at: 2446))
    game.action(at: 2490)
    XCTAssertEqual(game.seconds, 0)
  }

  func testChangesAndPause() {
    var game = PlayedGame(), state = Controls()
    state.axes[0] = 0.4
    game.controls(state, at: 0)
    state.axes[0] = 0.45
    game.controls(state, at: 4)
    state.buttons[7] = 0.6
    game.controls(state, at: 6)
    XCTAssertEqual(game.seconds, 6)
    game.pause()
    game.action(at: 8)
    game.action(at: 19)
    XCTAssertEqual(game.seconds, 6)
    game.action(at: 29)
    XCTAssertEqual(game.seconds, 16)
    game.action(at: 28)
    XCTAssertEqual(game.seconds, 0)
  }

  @MainActor func testStoreRequestIsSingleUseAndCannotReturnAfterAJourneyChange() throws {
    let name = "PlayReviewTests-" + UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { prefs.removePersistentDomain(forName: name) }
    let r = PlayReview(defaults: prefs)
    let wall = 1_800_000_000.0
    let first = r.arm(at: 0)
    r.cancel()
    XCTAssertFalse(r.claim(first, at: 2, wall: wall, version: "1", idle: true))
    let stale = r.arm(at: 0)
    let current = r.arm(at: 1)
    XCTAssertFalse(r.claim(stale, at: 3, wall: wall, version: "1", idle: true))
    XCTAssertFalse(r.claim(current, at: 3, wall: wall, version: "1", idle: false))
    XCTAssertFalse(r.claim(r.arm(at: 5), at: 6, wall: wall, version: "1", idle: true))
    XCTAssertFalse(r.claim(r.arm(at: 5), at: 18, wall: wall, version: "1", idle: true))
    let token = r.arm(at: 20)
    XCTAssertTrue(r.claim(token, at: 22, wall: wall, version: "1", idle: true))
    XCTAssertFalse(r.claim(token, at: 23, wall: wall+365*86400, version: "2", idle: true))
    let next = PlayReview(defaults: prefs)
    XCTAssertFalse(next.claim(next.arm(at: 25), at: 27, wall: wall+365*86400, version: "1", idle: true))
    XCTAssertFalse(next.claim(next.arm(at: 28), at: 30, wall: wall-5, version: "2", idle: true))
    XCTAssertFalse(next.claim(next.arm(at: 32), at: 34, wall: wall+179*86400, version: "2", idle: true))
    XCTAssertTrue(next.claim(next.arm(at: 37), at: 39, wall: wall+180*86400, version: "2", idle: true))
  }

  @MainActor func testReconnectPreservesEarnedTimeButNeverTheGapOrTicket() {
    let r = PlayReview()
    for second in 0...580 { r.game.action(at: Double(second)) }
    let stale = r.arm(at: 580)
    r.pause()
    XCTAssertFalse(r.claim(stale, at: 582, wall: 1_800_000_000, version: "1", idle: true))
    r.game.action(at: 585)
    XCTAssertEqual(r.game.seconds, 580)
    r.game.action(at: 595)
    XCTAssertFalse(r.game.qualifies(at: 595))
    r.game.action(at: 605)
    XCTAssertTrue(r.game.qualifies(at: 605))
  }

  func testActualPressAndReleaseStreamEarnsPlayButReleasesAloneDoNot() {
    var g = PlayedGame(), c = Controls()
    for i in 0...120 {
      c.buttons[0] = 1
      g.controls(c, at: Double(i * 5))
      c.buttons[0] = 0
      g.controls(c, at: Double(i * 5) + 0.1)
    }
    XCTAssertTrue(g.qualifies(at: 601))
    XCTAssertFalse(g.qualifies(at: 645.05))
  }

  @MainActor func testResetDoesNotCarryPlayAcrossSessions() {
    let r = PlayReview()
    for second in 0...650 { r.game.action(at: Double(second)) }
    XCTAssertTrue(r.game.qualifies(at: 650))
    r.reset()
    XCTAssertFalse(r.game.qualifies(at: 650))
  }
}
