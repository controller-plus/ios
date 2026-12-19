import XCTest
@testable import ControllerPlus

final class AnalyticsEventTests: XCTestCase {
  func testOldIdentifierAndPermissionOnlyEventsAreDiscarded() {
    XCTAssertNil(AnalyticsEvent.clean(["n": "attribution", "p": ["adid": "old-id", "attStatus": "allowed"]]))
    XCTAssertNil(AnalyticsEvent.clean(["n": "attribution", "p": ["attStatus": "denied"]]))
  }
  func testOldTokenKeepsOnlySupportedField() {
    let event: [String: Any] = ["n": "attribution", "t": 1, "s": 3, "p": ["adservicesToken": "token", "attStatus": "allowed", "adid": "old-id"]]
    let clean = AnalyticsEvent.clean(event)!
    XCTAssertEqual(clean["p"] as? [String: String], ["adservicesToken": "token"])
    XCTAssertEqual(clean["s"] as? Int, 3)
  }
  func testMalformedAttributionIsDiscarded() {
    for event: [String: Any] in [["n": "attribution"], ["n": "attribution", "p": "invalid"], ["n": "attribution", "p": ["adservicesToken": 1]], ["n": "attribution", "p": ["adservicesToken": ""]]] {
      XCTAssertNil(AnalyticsEvent.clean(event))
    }
  }
  func testUsageAndPurchaseEventsRemainIntact() {
    for name in ["join", "practice_minutes", "purchase"] {
      let event: [String: Any] = ["n": name, "t": 1, "p": ["product": "pro"]]
      XCTAssertEqual(AnalyticsEvent.clean(event) as NSDictionary?, event as NSDictionary)
    }
  }
}
