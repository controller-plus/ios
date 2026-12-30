import UIKit
import XCTest
@testable import ControllerPlus

/// The opened iPhone Duo's nearly square display: deck keys and the Pro page use it; other
/// phones and iPads keep their layouts.
final class SquarePhoneLayoutTests: XCTestCase {
  private func demo(_ name: String) throws -> [String: Any] {
    let url = try XCTUnwrap(Bundle.main.url(forResource: "surface-demos", withExtension: "json"))
    let demos = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    return try XCTUnwrap(((demos[name] as? [String: Any])?["view"] as? [String: Any])?["surface"] as? [String: Any], name)
  }
  private func deckKeys(_ surface: [String: Any], _ fit: ScreenFit) throws -> [CGRect] {
    let desc = try XCTUnwrap(SurfaceModel.normalize(surface))
    let layout = SurfaceModel.layout(desc, fit)
    let part = try XCTUnwrap(layout.parts.filter { $0.node.type == "keys" && $0.node.shape == "screen" }.first)
    return SurfaceModel.keyGrid(part.node, part.rect).map(\.rect)
  }
  /// The same deck on an ordinary phone, an iPad and the Duo's inner display.
  @MainActor func testDeckKeysFillTheOpenedDuoAndNothingElseChanges() throws {
    for name in ["deck-everyday", "deck-shortcuts", "deck-zoom", "deck"] {
      let surface = try demo(name)
      // An ordinary iPhone in landscape and an iPad: the keys fill the body, a little taller than
      // wide at most and never wider than a word needs.
      for (w, h, phone) in [(874.0, 402.0, true), (1180.0, 820.0, false)] {
        var fit = SurfaceModel.fit(width: w, height: h, side: 0, bottom: 0)
        fit.squarePhone = ScreenFit.isSquarePhone(CGSize(width: w, height: h), idiom: phone ? .phone : .pad)
        XCTAssertFalse(fit.squarePhone)
        for r in try deckKeys(surface, fit) { XCTAssertLessThanOrEqual(r.height, r.width * 1.1 + 0.01); XCTAssertLessThanOrEqual(r.width, r.height * 1.75 + 0.01, "\(name) \(w)x\(h)") }
      }
      // The Duo, opened: 2853 x 2007 pixels at 3x.
      var duo = SurfaceModel.fit(width: 951, height: 669, side: 0, bottom: 0)
      duo.squarePhone = ScreenFit.isSquarePhone(CGSize(width: 951, height: 669), idiom: .phone)
      XCTAssertTrue(duo.squarePhone)
      var plain = duo; plain.squarePhone = false
      let before = try deckKeys(surface, plain), after = try deckKeys(surface, duo)
      let area = { (rects: [CGRect]) in rects.reduce(CGFloat(0)) { $0 + $1.width * $1.height } }
      XCTAssertGreaterThanOrEqual(area(after), area(before) - 0.01, "\(name): the keys use more of the opened Duo")
      for r in after { XCTAssertLessThanOrEqual(r.height, r.width * 1.25 + 0.01, "\(name): at most a quarter taller than wide") }
      // Every key stays inside its row and clear of the others.
      let desc = try XCTUnwrap(SurfaceModel.normalize(surface)), layout = SurfaceModel.layout(desc, duo)
      let part = try XCTUnwrap(layout.parts.first { $0.node.type == "keys" && $0.node.shape == "screen" })
      for (i, r) in after.enumerated() {
        XCTAssertTrue(part.rect.insetBy(dx: -0.01, dy: -0.01).contains(r), "\(name): key \(i) leaves its tray")
        for other in after.dropFirst(i + 1) { XCTAssertFalse(r.insetBy(dx: 0.5, dy: 0.5).intersects(other), "\(name): keys overlap") }
      }
      // Keys still read in order, row by row.
      for (a, b) in zip(after, after.dropFirst()) { XCTAssertTrue(b.minY > a.minY + 1 || (abs(b.minY - a.minY) < 1 && b.minX > a.minX), "\(name): reading order") }
    }
  }
  @MainActor func testOnlyNearlySquarePhonesCount() {
    XCTAssertTrue(ScreenFit.isSquarePhone(CGSize(width: 951, height: 669), idiom: .phone), "Duo inner")
    XCTAssertTrue(ScreenFit.isSquarePhone(CGSize(width: 466, height: 678), idiom: .phone), "Duo outer")
    for size in [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 440, height: 956), CGSize(width: 320, height: 568)] {
      XCTAssertFalse(ScreenFit.isSquarePhone(size, idiom: .phone), "\(size)")
    }
    XCTAssertFalse(ScreenFit.isSquarePhone(CGSize(width: 1180, height: 820), idiom: .pad))
    XCTAssertFalse(ScreenFit.isSquarePhone(CGSize(width: 1376, height: 1032), idiom: .pad))
  }
  /// Pro on the opened Duo: the controller and benefits on the leading side; plans, terms, Get
  /// Pro and the account links follow each other on the trailing side with no large empty band.
  @MainActor func testProUsesTheOpenedDuo() throws {
    let duo = CGSize(width: 951, height: 669), safe = UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 0)
    let page = ProView(frame: CGRect(origin: .zero, size: duo)); page.layoutIfNeeded(); page.arrange(safe: safe)
    func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
    func frame(_ id: String) throws -> CGRect {
      let view = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == id && !$0.isHidden }, id)
      return view.convert(view.bounds, to: page)
    }
    let plans = try Purchases.productIDs.map { try frame("pro-plan-" + $0) }, buy = try frame("pro-buy")
    let links = try ["pro-restore", "pro-terms", "pro-privacy"].map(frame), pad = try XCTUnwrap(descendants(page).first { $0 is ControllerPad })
    let hero = pad.convert(pad.bounds, to: page)
    XCTAssertLessThan(hero.maxX, plans[0].minX, "controller leads, plans trail")
    XCTAssertGreaterThan(hero.width, duo.width * 0.3, "a large live controller")
    XCTAssertLessThan(buy.minY - plans[2].maxY, 200, "Get Pro follows the plans and terms")
    for link in links { XCTAssertGreaterThan(link.minY, buy.maxY); XCTAssertLessThanOrEqual(link.maxY, duo.height - safe.bottom) }
    XCTAssertGreaterThanOrEqual(buy.height, 52)
  }
}
