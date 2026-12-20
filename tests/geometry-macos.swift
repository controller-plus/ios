#if os(macOS) || os(iOS)
import Foundation
import XCTest
#if os(iOS)
@testable import ControllerPlus
#endif

final class ControllerGeometryTests: XCTestCase {
  func testLongBadgesKeepRoomForTheName() {
    XCTAssertFalse(ControllerGeometry.inlineBadge(width:79,pillWidth:77,gap:12))
    XCTAssertFalse(ControllerGeometry.inlineBadge(width:112,pillWidth:110,gap:10))
    XCTAssertTrue(ControllerGeometry.inlineBadge(width:800,pillWidth:77,gap:12))
    for width in [24.0,30,62,79,132,300,800] { for pill in [12.0,24,60,120] { for gap in [10.0,12] {
      let inline = ControllerGeometry.inlineBadge(width:width,pillWidth:pill,gap:gap)
      let room = inline ? width-pill-gap : width
      XCTAssertGreaterThanOrEqual(room,24)
      if inline { XCTAssertGreaterThanOrEqual(room,width*0.45) }
    } } }
  }
  func testCompactReferenceAndEveryButtonSubsetFits() {
    let reference = ControllerGeometry.compact(width:940,height:450,side:12,bottom:8,positions:[0,1,2,3])
    XCTAssertEqual(reference.move,CGPoint(x:174,y:225)); XCTAssertEqual(reference.face,CGPoint(x:758,y:225))
    XCTAssertEqual(reference.lcd,CGRect(x:378,y:109,width:184,height:88))
    XCTAssertEqual(reference.positions.compactMap { $0 },[CGPoint(x:758,y:129),CGPoint(x:854,y:225),CGPoint(x:758,y:321),CGPoint(x:662,y:225)])
    for (width,height,inset,bottom) in [(667.0,375.0,0.0,0.0),(932,430,62,21),(1024,768,0,20),(768,1024,0,20)] {
      let box = width < height ? ControllerGeometry.letterbox(CGRect(x:0,y:0,width:width,height:height),aspect:940/450) : CGRect(x:0,y:0,width:width,height:height)
      let w = max(940,450*box.width/box.height), h = w*box.height/box.width, scale = box.width/w
      for mask in 1..<16 {
        let ids = (0..<4).filter { mask & (1 << $0) != 0 }
        let g = ControllerGeometry.compact(width:w,height:h,side:max(12,inset/scale),bottom:max(8,bottom/scale),positions:ids)
        XCTAssertEqual(g.positions.compactMap { $0 }.count,ids.count)
        let bounds = CGRect(x:0,y:0,width:w,height:h)
        XCTAssertTrue(bounds.contains(CGRect(x:12,y:g.move.y-204,width:w-24,height:408)))
        XCTAssertTrue(bounds.contains(g.lcd))
        for (i,c) in g.positions.enumerated() { if let c {
          XCTAssertTrue(bounds.contains(CGRect(x:c.x-g.radius-12,y:c.y-g.radius-12,width:(g.radius+12)*2,height:(g.radius+12)*2)))
          for other in g.positions.dropFirst(i+1).compactMap({ $0 }) { XCTAssertGreaterThan(hypot(c.x-other.x,c.y-other.y),g.radius*2*1.12) }
        } }
      }
    }
  }
  func testPortraitTabletUsesOneLandscapeScale() {
    let outer = CGRect(x:0,y:30,width:768,height:974), fitted = ControllerGeometry.letterbox(outer,aspect:940/450)
    XCTAssertEqual(fitted.width/fitted.height,940/450,accuracy:0.000001)
    XCTAssertEqual(fitted.midX,outer.midX); XCTAssertEqual(fitted.midY,outer.midY)
    XCTAssertTrue(outer.contains(fitted)); XCTAssertGreaterThan(fitted.minY,outer.minY)
  }
  func testWrappedWordsStayCompleteAtEverySize() {
    let texts = ["A baker shares twelve slices equally between three friends. How many slices does each friend get?","Four slices for each friend",String(repeating:"W",count:512),"One\nTwo\nThree\nFour"]
    for text in texts { for (width,height) in [(80.0,18.0),(180,200),(600,220),(40,9)] {
      let fit = ControllerGeometry.fitWrappedText(text,width:width,height:height,size:34,maxLines:2) { CGFloat($0.count)*$1*0.6 }
      XCTAssertLessThanOrEqual(fit.lines.count,2); XCTAssertLessThanOrEqual(fit.height,height+0.000001)
      XCTAssertTrue(fit.lines.allSatisfy { CGFloat($0.count)*fit.size*0.6*fit.scaleX <= width+0.001 })
      XCTAssertEqual(fit.lines.joined(separator:" ").split(whereSeparator: { $0.isWhitespace }).joined(separator:" "),text.split(whereSeparator: { $0.isWhitespace }).joined(separator:" "))
    } }
  }
  func testLongNamesWrapAtCharacterBoundariesWithoutDistortingLetters() {
    let name = "MMMMWWWWMMMMWWWWMMMMWWWW"
    for width in [80.0,160,300,600] {
      let fit = ControllerGeometry.fitWrappedText(name,width:width,height:300,size:40,breakLongWords:true) { CGFloat($0.count)*$1*0.6 }
      XCTAssertEqual(fit.scaleX,1)
      XCTAssertEqual(fit.lines.joined(),name)
      XCTAssertLessThanOrEqual(fit.height,300)
    }
  }
  func testWheelSweepAtPhoneAndTabletSizes() {
    for (width,height) in [(667.0,375.0),(740,360),(844,390),(852,393),(874,402),(915,412),(932,430),(1024,768),(1366,1024)] {
      let w = max(940,460 * width / height), h = w * height / width, scale = height / h
      for bottom in [8.0,21 / scale] { for lock in [10.0,45,67.5,90] {
        let fit = ControllerGeometry.wheel(182,designY:306 + max(0,(h-460)/2),bezelBottom:124,floor:h-bottom,lock:lock)
        XCTAssertLessThanOrEqual(fit.radius,182)
        XCTAssertGreaterThanOrEqual(fit.y-fit.above,130-0.000001)
        XCTAssertLessThanOrEqual(fit.y+fit.below,h-bottom+0.000001)
        for turn in stride(from:-lock,through:lock,by:0.5) { for paddle in [196.0,-16] {
          let y = fit.y + sin((paddle+turn) * .pi / 180) * (fit.radius+20)
          XCTAssertGreaterThanOrEqual(y-18,130-0.000001)
          XCTAssertLessThanOrEqual(y+18,h-bottom+0.000001)
        } }
      } }
    }
  }
  func testWheelKeepsItsRadiusWhenThereIsRoom() {
    let fit = ControllerGeometry.wheel(118,designY:400,bezelBottom:124,floor:700)
    XCTAssertEqual(fit.radius,118);XCTAssertEqual(fit.y,400)
  }
  func testTouchSlopNeverOverlapsNeighbours() {
    let rects = [CGRect(x:10,y:10,width:30,height:30),CGRect(x:60,y:10,width:30,height:30),CGRect(x:10,y:60,width:80,height:30)]
    let hits = ControllerGeometry.touchRects(rects,minimum:44,bounds:CGRect(x:0,y:0,width:100,height:100),slop:8)
    for (i,r) in hits.enumerated() {
      XCTAssertTrue(r.contains(CGPoint(x:rects[i].midX,y:rects[i].midY)))
      for s in hits.dropFirst(i+1) { XCTAssertFalse(r.insetBy(dx:0.0001,dy:0.0001).intersects(s)) }
    }
  }
}

/// The scanner on every screen (`ScannerLayout`): phones keep exactly the layout they have always had;
/// a bigger screen gets the phone's layout scaled up by one factor from its size alone.
final class ScannerLayoutTests: XCTestCase {
  typealias Insets = ScannerLayout.Insets
  /// The layout every phone had before the factor, as QRScanner computed it (kept here word for word).
  private func phoneLayout(_ b: CGSize, _ safe: Insets, desktop: Bool, settingsShown: Bool) -> [String: CGRect] {
    let side = min(b.height - safe.top - safe.bottom - 170, b.width * 0.5, 320)
    let win = CGRect(x: b.width / 2 - side / 2, y: (b.height - side) / 2, width: side, height: side)
    var issue = CGRect(x: b.width / 2 - min(480, b.width - 80) / 2, y: win.midY - (settingsShown ? 58 : 30), width: min(480, b.width - 80), height: 60)
    let top = max(safe.top, 12) + 4
    let screenWidth = min(480, b.width - safe.left - safe.right - 100)
    let screen = CGRect(x: b.width / 2 - screenWidth / 2 + 22, y: top, width: screenWidth, height: 58)
    let close = CGRect(x: max(safe.left, 16) + 4, y: top - 4, width: 54, height: 46)
    let bottom = b.height - max(safe.bottom, 12) - 48
    let keyWidth = min(300, (b.width - safe.left - safe.right - 44) / 2)
    let code = CGRect(x: b.width / 2 - keyWidth - 6, y: bottom, width: keyWidth, height: 44)
    let report = CGRect(x: b.width / 2 + 6, y: bottom, width: keyWidth, height: 44)
    let settingsWidth = min(200, win.width - 28)
    let settings = CGRect(x: win.midX - settingsWidth / 2, y: win.midY + 14, width: settingsWidth, height: 44)
    var line = CGRect.zero, website = CGRect.zero, share = CGRect.zero
    func keys(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
      let shareWidth = min(96, width * 0.34)
      website = CGRect(x: x, y: y, width: width - shareWidth - 8, height: 48)
      share = CGRect(x: x + width - shareWidth, y: y, width: shareWidth, height: 48)
    }
    if b.width > b.height {
      let left = win.maxX + 24, width = min(300, b.width - max(safe.right, 16) - 16 - left)
      line = CGRect(x: left, y: win.midY - 62, width: width, height: 68)
      keys(left, win.midY + 14, width)
      if desktop {
        let start = max(safe.left, 16) + 16
        issue = CGRect(x: start, y: issue.minY, width: min(480, left - 12 - start), height: issue.height)
      }
    } else {
      let width = min(360, b.width - max(safe.left, 16) - max(safe.right, 16)), top = win.maxY + (bottom - win.maxY - 130) / 2
      line = CGRect(x: b.width / 2 - width / 2, y: top, width: width, height: 68)
      keys(b.width / 2 - width / 2, top + 78, width)
    }
    return ["window": win, "screen": screen, "close": close, "code": code, "report": report, "settings": settings, "issue": issue,
            "line": line, "website": website, "share": share]
  }
  private func frames(_ l: ScannerLayout) -> [String: CGRect] {
    ["window": l.window, "screen": l.screen, "close": l.close, "code": l.code, "report": l.report, "settings": l.settings, "issue": l.issue,
     "line": l.desktopLine, "website": l.website, "share": l.share]
  }
  /// Every iPhone screen in points, sideways with its safe area (the scanner hides the status bar), and
  /// upright as the Remote's scanner shows it.
  static let phones: [(CGSize, Insets)] = {
    let sideways: [(CGFloat, CGFloat, CGFloat)] = [(667, 375, 0), (812, 375, 50), (844, 390, 47), (852, 393, 59), (874, 402, 62),
                                                   (896, 414, 48), (912, 420, 62), (926, 428, 47), (932, 430, 59), (956, 440, 62)]
    var all: [(CGSize, Insets)] = []
    for (w, h, notch) in sideways {
      all.append((CGSize(width: w, height: h), Insets(top: 0, left: notch, bottom: notch > 0 ? 21 : 0, right: notch)))
      all.append((CGSize(width: h, height: w), Insets(top: notch, left: 0, bottom: notch > 0 ? 34 : 0, right: 0)))
    }
    return all
  }()
  func testEveryPhoneKeepsExactlyItsLayout() {
    for (size, safe) in Self.phones {
      XCTAssertEqual(ScannerLayout.scale(for: size), 1, "\(size)")
      for desktop in [false, true] { for settingsShown in [false, true] {
        let l = ScannerLayout(size: size, safe: safe, desktop: desktop, settingsShown: settingsShown), old = phoneLayout(size, safe, desktop: desktop, settingsShown: settingsShown)
        XCTAssertEqual(l.scale, 1)
        for (name, rect) in frames(l) { XCTAssertEqual(rect, old[name], "\(size) desktop \(desktop) settings \(settingsShown): \(name)") }
      } }
    }
  }
  func testTheFactorComesFromTheScreenAloneAndStopsAtTwice() {
    let cases: [(CGFloat, CGFloat, CGFloat)] = [(1376, 1032, 2), (1366, 1024, 2), (1210, 834, 1210.0 / 640), (1180, 820, 1180.0 / 640),
                                                (1133, 744, 744.0 / 440), (1158, 756, 756.0 / 440), (1024, 768, 1024.0 / 640), (951, 669, 951.0 / 640),
                                                (678, 466, 466.0 / 440)]
    for (w, h, k) in cases {
      XCTAssertEqual(ScannerLayout.scale(for: CGSize(width: w, height: h)), k, accuracy: 0.0001, "\(w) x \(h)")
      XCTAssertEqual(ScannerLayout.scale(for: CGSize(width: h, height: w)), k, accuracy: 0.0001, "\(h) x \(w): turning it round changes nothing")
    }
    XCTAssertEqual(ScannerLayout.scale(for: CGSize(width: 3000, height: 2000)), ScannerLayout.largest)
    XCTAssertEqual(ScannerLayout.scale(for: CGSize(width: 320, height: 480)), 1, "a small screen is never shrunk")
  }
  /// iPads (13, 12.9, 11, 10.9, 9.7 inches and both minis) and the iPhone Duo opened and closed, both ways
  /// round, with and without the free app's module and OPEN SETTINGS.
  func testBigScreensScaleThePhonesLayoutAndKeepEveryPartApartAndOnScreen() {
    let screens: [(CGFloat, CGFloat, Insets)] = [(1376, 1032, Insets(top: 24, left: 0, bottom: 20, right: 0)), (1366, 1024, Insets(top: 24, left: 0, bottom: 20, right: 0)),
                                                 (1210, 834, Insets(top: 24, left: 0, bottom: 20, right: 0)), (1180, 820, Insets(top: 24, left: 0, bottom: 20, right: 0)),
                                                 (1024, 768, Insets(top: 20, left: 0, bottom: 0, right: 0)), (1133, 744, Insets(top: 24, left: 0, bottom: 20, right: 0)),
                                                 (951, 669, Insets(top: 0, left: 0, bottom: 20, right: 0)), (678, 466, Insets(top: 0, left: 47, bottom: 21, right: 47)),
                                                 // As the simulators report them with the scanner's status bar hidden (iPad mini A20 Pro too).
                                                 (1376, 1032, Insets(top: 0, left: 0, bottom: 20, right: 0)), (1158, 756, Insets(top: 0, left: 0, bottom: 20, right: 0)),
                                                 (951, 669, Insets(top: 0, left: 0, bottom: 34, right: 0)), (678, 466, Insets(top: 0, left: 84, bottom: 34, right: 0))]
    for (w, h, insets) in screens { for upright in [false, true] { for desktop in [false, true] { for settingsShown in [false, true] {
      let size = upright ? CGSize(width: min(w, h), height: max(w, h)) : CGSize(width: max(w, h), height: min(w, h))
      let safe = upright ? Insets(top: max(insets.top, insets.left), left: 0, bottom: max(insets.bottom, 20), right: 0) : insets
      let l = ScannerLayout(size: size, safe: safe, desktop: desktop, settingsShown: settingsShown), k = l.scale, name = "\(size) desktop \(desktop)"
      XCTAssertGreaterThan(k, 1, name)
      let screen = CGRect(origin: .zero, size: size)
      var parts = [l.window, l.screen, l.close, l.code, l.report]
      if desktop { parts += [l.desktopLine, l.website, l.share] }
      for p in parts { XCTAssertTrue(screen.contains(p), "\(name): \(p) on the screen") }
      for (i, a) in parts.enumerated() { for b in parts.dropFirst(i + 1) {
        XCTAssertFalse(a.insetBy(dx: 0.01, dy: 0.01).intersects(b), "\(name): \(a) and \(b) apart")
      } }
      // Inside the safe area: nothing under the home indicator or a camera housing.
      let safeArea = CGRect(x: safe.left, y: safe.top, width: size.width - safe.left - safe.right, height: size.height - safe.top - safe.bottom)
      for p in parts { XCTAssertTrue(safeArea.insetBy(dx: -0.01, dy: -0.01).contains(p), "\(name): \(p) in the safe area \(safeArea)") }
      // Everything at the phone's sizes times the factor: the keys, the strip and the module.
      XCTAssertEqual(l.code.height, 44 * k, accuracy: 0.001, name); XCTAssertEqual(l.screen.height, 58 * k, accuracy: 0.001, name)
      XCTAssertEqual(l.close.width, 54 * k, accuracy: 0.001, name); XCTAssertEqual(l.desktopLine.height, 68 * k, accuracy: 0.001, name)
      XCTAssertEqual(l.website.height, 48 * k, accuracy: 0.001, name)
      // The camera window stays a phone's at least, and the room it is given is used.
      XCTAssertGreaterThanOrEqual(l.window.width, 200 * k, name)
      if desktop {
        if size.width > size.height {
          // Side by side, centred together between the margins (16 points inside the safe area, at least 32 from an edge).
          let start = (max(safe.left / k, 16) + 16) * k, end = size.width - (max(safe.right / k, 16) + 16) * k
          XCTAssertEqual(l.window.minX - start, end - l.desktopLine.maxX, accuracy: 1, "\(name): the window and the module centred together")
          XCTAssertGreaterThanOrEqual(l.window.minX, start - 0.01, name); XCTAssertLessThanOrEqual(l.desktopLine.maxX, end + 0.01, name)
        } else {
          // One over the other with even room above, between and below.
          let above = l.window.minY - l.screen.maxY, between = l.desktopLine.minY - l.window.maxY, below = l.code.minY - l.website.maxY
          XCTAssertEqual(above, between, accuracy: 1, name); XCTAssertEqual(between, below, accuracy: 1, name)
        }
      }
      // The bottom keys side by side in the middle of the room between the margins.
      let start = (max(safe.left / k, 16) + 16) * k, end = size.width - (max(safe.right / k, 16) + 16) * k
      XCTAssertEqual((l.code.minX + l.report.maxX) / 2, (start + end) / 2, accuracy: 0.5, "\(name): the keys centred")
      // The strip keeps clear of the close key.
      XCTAssertGreaterThanOrEqual(l.screen.minX, l.close.maxX, name)
    } } } }
  }
}

#if os(macOS)
@main struct GeometryTestRunner {
  static func main() {
    var passed = true
    for suite in [ControllerGeometryTests.defaultTestSuite, ScannerLayoutTests.defaultTestSuite] {
      suite.run()
      passed = passed && suite.testRun?.hasSucceeded == true
    }
    exit(passed ? 0 : 1)
  }
}
#endif

#endif
