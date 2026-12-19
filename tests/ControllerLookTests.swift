import UIKit
import XCTest
@testable import ControllerPlus

final class ControllerLookTests: XCTestCase {
  private let phones = [CGSize(width:320,height:568),CGSize(width:375,height:667),CGSize(width:375,height:812),CGSize(width:390,height:844),CGSize(width:402,height:874),CGSize(width:440,height:956),CGSize(width:768,height:1024),CGSize(width:1032,height:1376)]
  @MainActor func testRemoteAllowsPortraitAndLandscape() {
    let previous = ControllerMode.saved; defer { ControllerMode.saved = previous }
    ControllerMode.saved = .remote
    XCTAssertEqual(Orientation.mask(for:UITraitCollection(userInterfaceIdiom:.phone)),.allButUpsideDown)
    XCTAssertEqual(Orientation.mask(for:UITraitCollection(userInterfaceIdiom:.pad)),.all)
  }
  @MainActor func testEveryActiveControlHasSixteenPointsOfRoundedDeckClearance() {
    for size in phones+[CGSize(width:1376,height:1032),CGSize(width:600,height:400)] { for left in [false,true] { for stick in [false,true] { for buttons in [1,2] {
      let safe = size.height <= 667 ? UIEdgeInsets(top:20,left:0,bottom:0,right:0) : UIEdgeInsets(top:59,left:0,bottom:34,right:0)
      let l = RemoteLayout(size:size,safe:safe,left:left,hasStick:stick,buttons:buttons)
      let outline = UIBezierPath(roundedRect:l.deck,cornerRadius:l.deckRadius)
      var controls = [l.a]; if buttons == 2 { controls.append(l.b) }; if stick { controls.append(l.stick) }
      XCTAssertTrue(l.shell.contains(l.deck),"\(size) \(left) \(stick) \(buttons)")
      for (index,control) in controls.enumerated() {
        XCTAssertGreaterThanOrEqual(control.width,44,"\(size) \(left) \(stick) \(buttons)")
        // Probe the whole inflated circumference, including the curved deck corners.
        for angle in stride(from:0.0,to:Double.pi*2,by:Double.pi/90) {
          let rim: CGFloat = stick && index == controls.count-1 ? 6 : 10
          let radius = control.width/2+rim*l.scale+16
          XCTAssertTrue(outline.contains(CGPoint(x:control.midX+CGFloat(cos(angle))*radius,y:control.midY+CGFloat(sin(angle))*radius)),"\(size) \(left) \(stick) \(buttons) \(angle)")
        }
      }
      if stick {
        XCTAssertGreaterThanOrEqual(hypot(l.a.midX-l.stick.midX,l.a.midY-l.stick.midY)-(l.a.width+l.stick.width)/2,10)
      }
      for (i,key) in controls.enumerated() { for (j,other) in controls.enumerated() where j > i {
        let rims: CGFloat = (stick && i == controls.count-1 ? 6 : 10)+(stick && j == controls.count-1 ? 6 : 10)
        XCTAssertGreaterThanOrEqual(hypot(key.midX-other.midX,key.midY-other.midY)-(key.width+other.width)/2,(rims+4)*l.scale-0.001)
      } }
      let fixed = [l.lcd,l.center,l.menu,l.view,l.motion,l.aim], parts = fixed+controls
      for (i,part) in parts.enumerated() {
        XCTAssertTrue(l.shell.contains(part))
        // Circular controls were checked above; compact packs can overlap their bounding boxes.
        if i < fixed.count {
          for other in parts.dropFirst(i+1) { XCTAssertFalse(part.intersects(other),"\(size) \(part) / \(other)") }
        }
      }
      for glass in [l.lcd,l.aim] { XCTAssertFalse(l.deck.intersects(glass)) }
    } } } }
  }
  @MainActor func testMirroringPreservesEveryMarginAndLCDSize() {
    for size in phones+[CGSize(width:1376,height:1032),CGSize(width:600,height:400)] { for stick in [false,true] { for buttons in [1,2] {
      let r = RemoteLayout(size:size,safe:.zero,left:false,hasStick:stick,buttons:buttons)
      let l = RemoteLayout(size:size,safe:.zero,left:true,hasStick:stick,buttons:buttons)
      for (a,b) in zip([r.lcd,r.aim,r.center,r.menu,r.view,r.motion,r.a,r.b,r.stick,r.deck],[l.lcd,l.aim,l.center,l.menu,l.view,l.motion,l.a,l.b,l.stick,l.deck]) {
        XCTAssertEqual(a.width,b.width,accuracy:0.00001)
        XCTAssertEqual(a.minX,size.width-b.maxX,accuracy:0.00001)
        XCTAssertEqual(a.minY,b.minY,accuracy:0.00001)
      }
    } } }
  }
  @MainActor func testSafeAreaMirroringStaysCentredOnTheUsableShell() {
    for size in [CGSize(width:390,height:844),CGSize(width:1376,height:1032)] {
      let safe = UIEdgeInsets(top:30,left:59,bottom:21,right:0)
      let r = RemoteLayout(size:size,safe:safe,left:false,hasStick:true)
      let l = RemoteLayout(size:size,safe:safe,left:true,hasStick:true)
      for (right,left) in zip([r.lcd,r.aim,r.a,r.b,r.stick,r.deck],[l.lcd,l.aim,l.a,l.b,l.stick,l.deck]) {
        XCTAssertEqual(right.midX+left.midX,r.shell.midX*2,accuracy:0.00001)
        XCTAssertTrue(l.shell.contains(left)); XCTAssertTrue(r.shell.contains(right))
      }
    }
  }
  @MainActor func testSupportPanelsKeepDocumentsKeysAndKeyboardApartInBothOrientations() {
    for portrait in phones.dropFirst() { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] { for editing in [false,true] {
      for count in editing ? [3] : [1,2,4,5,6] {
        let safe = size.width > size.height ? UIEdgeInsets(top:0,left:59,bottom:21,right:59) : UIEdgeInsets(top:59,left:0,bottom:34,right:0)
        let l = SupportPanelLayout(size:size,safe:safe,actions:count,editing:editing)
        var parts = [l.header,l.document,l.up,l.down]+l.keys
        if editing { parts.append(l.keyboard) }
        for (i,part) in parts.enumerated() {
          XCTAssertTrue(l.shell.contains(part),"\(size) \(editing) \(part) outside \(l.shell)")
          XCTAssertGreaterThan(part.width,0); XCTAssertGreaterThan(part.height,0)
          for other in parts.dropFirst(i+1) { XCTAssertFalse(part.intersects(other),"\(size) \(editing) \(part) / \(other)") }
        }
        for key in [l.up,l.down]+l.keys { XCTAssertGreaterThanOrEqual(key.width,44); XCTAssertEqual(key.height,44) }
      }
    } } }
  }
  @MainActor func testEveryNoticeFitsItsLCDWithoutClipping() {
    let codes = ["S":1...4,"J":1...7,"L":1...5,"N":1...7,"R":1...5,"D":1...6,"V":1...3,"M":1...5,"C":1...1,"G":1...2].flatMap { prefix,numbers in numbers.map { prefix+String($0) } }
    let longNotice = ConnectionIssue.notice(["code":"X42","text":String(String(repeating:"Long game notice. ",count:9).prefix(160)),"level":"info"])!
    for size in phones {
      let safe = size.height <= 667 ? UIEdgeInsets(top:20,left:0,bottom:0,right:0) : UIEdgeInsets(top:59,left:0,bottom:34,right:0)
      let layout = RemoteLayout(size:size,safe:safe,left:false,hasStick:true)
      for issue in codes.map({ ConnectionIssue.make($0,computer:"WWWWWWWWWWWWWWWWWWWWWWWW",attempt:9999,ping:9999) })+[longNotice] {
        let key = LCDNoticeKey(frame:layout.lcd); key.show(issue); key.layoutIfNeeded(); key.readout.layoutIfNeeded()
        XCTAssertEqual(key.readout.pages.joined(),issue.lcdText.uppercased(),"\(size) \(issue.code)")
        XCTAssertLessThanOrEqual(key.readout.body.sizeThatFits(key.readout.body.bounds.size).height,key.readout.body.bounds.height+0.5,"\(size) \(issue.code)")
      }
    }
  }
  @MainActor func testLCDScrollKeysReachTheEndWithoutChangingTheDocument() {
    let lcd = InsetLCD(frame:CGRect(x:0,y:0,width:300,height:180))
    let text = (0..<100).map { "STEP \($0) · Connection details" }.joined(separator:"\n")
    lcd.text = text; lcd.showsPosition = true; lcd.layoutIfNeeded()
    for _ in 0..<100 { lcd.move(1) }
    XCTAssertGreaterThan(lcd.editor.contentSize.height,lcd.editor.bounds.height)
    XCTAssertGreaterThan(lcd.editor.contentOffset.y,0)
    XCTAssertEqual(lcd.editor.contentOffset.y,max(0,lcd.editor.contentSize.height-lcd.editor.bounds.height),accuracy:1)
    for _ in 0..<100 { lcd.move(-1) }
    XCTAssertEqual(lcd.editor.contentOffset.y,0,accuracy:0.01); XCTAssertEqual(lcd.text,text)
  }
}
