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

#if os(macOS)
@main struct GeometryTestRunner {
  static func main() {
    let suite = ControllerGeometryTests.defaultTestSuite
    suite.run()
    exit(suite.testRun?.hasSucceeded == true ? 0 : 1)
  }
}
#endif

#endif
