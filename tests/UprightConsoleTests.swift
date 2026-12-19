import UIKit
import XCTest
@testable import ControllerPlus

/// The upright Remote's settings console has the Get Pro key the landscape console has.
final class UprightConsoleTests: XCTestCase {

  // MARK: Get Pro on the upright Remote's settings console

  private func upright(_ w: CGFloat, _ h: CGFloat, top: CGFloat, bottom: CGFloat) -> ScreenFit {
    var f = ScreenFit(size: CGSize(width: w, height: h)); f.scale = 1
    f.side = 12; f.bottom = max(8, bottom); f.top = top
    return f
  }
  private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
    hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
  }

  @MainActor func testTheUprightSettingsConsoleHasGetProClearOfEveryControl() throws {
    let screens = [("iPhone SE", upright(375, 667, top: 20, bottom: 0)), ("iPhone 17", upright(402, 874, top: 62, bottom: 34)),
      ("iPhone Air", upright(420, 912, top: 68, bottom: 34)), ("iPhone 17 Pro Max", upright(440, 956, top: 62, bottom: 34)),
      ("iPhone 16e", upright(390, 844, top: 47, bottom: 34)), ("iPad mini", upright(744, 1133, top: 24, bottom: 20)),
      ("iPad Pro 13", upright(1032, 1376, top: 24, bottom: 20))]
    for (name, fit) in screens {
      let l = PadLayout.console(screen: fit, portrait: true)
      let c = try XCTUnwrap(l.proKey, name), web = try XCTUnwrap(l.websiteKey, name), share = try XCTUnwrap(l.shareKey, name)
      func well(_ p: CGPoint, _ s: CGSize) -> CGRect { CGRect(x: p.x - s.width / 2 - 7, y: p.y - s.height / 2 - 6, width: s.width + 14, height: s.height + 12) }
      let proWell = well(c, l.proSize), webWell = well(web, l.websiteSize), shareWell = well(share, l.shareSize)
      let languageWell = well(try XCTUnwrap(l.languageKey), l.languageSize)
      XCTAssertLessThan(languageWell.maxX, proWell.minX)
      XCTAssertEqual((languageWell.minX + proWell.maxX)/2, fit.size.width/2, accuracy: 0.01)
      XCTAssertEqual((webWell.minX + shareWell.maxX) / 2, fit.size.width / 2, accuracy: 0.01, "\(name): the link row centred under it")
      XCTAssertGreaterThanOrEqual(webWell.minY - proWell.maxY, 3, "\(name): the link row under Get Pro")
      XCTAssertGreaterThanOrEqual(proWell.minY - l.lcd.maxY, 8, "\(name): clear of the settings screen")
      let body = l.bodyPath()
      for w in [languageWell, proWell, webWell, shareWell] {
        // Plastic all round each well, inside the body.
        for k in 0..<120 {
          let a = CGFloat(k) * .pi / 60
          let p = CGPoint(x: w.midX + cos(a) * (w.width / 2 + PadLayout.plasticClearance), y: w.midY + sin(a) * (w.height / 2 + PadLayout.plasticClearance))
          XCTAssertTrue(body.contains(p), "\(name): a well reaches the edge at \(p)")
        }
        XCTAssertGreaterThanOrEqual(distance(l.dpad, w) - l.dpadRecess, PadLayout.plasticClearance, "\(name): clear of the D-pad")
        XCTAssertGreaterThanOrEqual(distance(l.face, w) - l.faceDish, PadLayout.plasticClearance, "\(name): clear of A and B's dish")
        let f = l.facePositions, r = l.faceButtonRadius, a = f[2]!, b = f[1]!
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), length = hypot(b.x - a.x, b.y - a.y) + r * 2.5
        let pair = l.pill(mid, length: length, thickness: r * 2.5, angle: atan2(b.y - a.y, b.x - a.x) * 180 / .pi)
        XCTAssertFalse(pair.boundingBoxOfPath.intersects(w.insetBy(dx: -PadLayout.plasticClearance, dy: -PadLayout.plasticClearance)), "\(name): clear of A and B's recess")
        for key in [l.select, l.start, l.menu] { XCTAssertGreaterThanOrEqual(key.y - w.maxY, 40, "\(name): clear of SELECT, MENU and START") }
        XCTAssertFalse(l.menuHit(16).intersects(w), "\(name): MENU's touch area")
      }
      // The controls themselves did not move or shrink for them.
      XCTAssertEqual(l.dpad, CGPoint(x: fit.side + 10 + 54, y: fit.size.height - fit.bottom - 136), "\(name)")
      XCTAssertEqual(l.face, CGPoint(x: fit.size.width - fit.side - 10 - 62, y: fit.size.height - fit.bottom - 136), "\(name)")
      XCTAssertEqual(l.dpadArm, 42); XCTAssertEqual(l.faceRadius, 23)
      XCTAssertEqual(l.menu, CGPoint(x: fit.size.width / 2, y: fit.size.height - fit.bottom - 50), "\(name)")
      XCTAssertGreaterThan(l.lcd.height, 250, "\(name): the settings list keeps a tall screen")
    }
    // A 320-point Display Zoom phone with worst-case insets keeps its 200-unit screen; the keys
    // are rows of the settings list there.
    var tiny = upright(320, 568, top: 59, bottom: 34); tiny.side = 12
    let small = PadLayout.console(screen: tiny, portrait: true)
    XCTAssertNil(small.proKey); XCTAssertNil(small.websiteKey); XCTAssertGreaterThan(small.lcd.height, 200)
  }
}
