import CoreMotion
import UIKit
import XCTest
@testable import ControllerPlus

final class RemoteV2Tests: XCTestCase {
  func testRemoteReadsTheGyroscopeAndAccelerometerAloneNeverTheCompass() {
    // Whatever frames the phone offers: gravity for tilt and the gyroscope for heading, as a game
    // controller has. The compass-corrected frame turns its heading near computers and TVs.
    for mask in 0..<16 {
      let available = CMAttitudeReferenceFrame(rawValue: UInt(mask))
      XCTAssertEqual(RemoteMotionReference.preferred(available: available), .xArbitraryZVertical)
    }
  }
  private func quaternion(axis: Int, angle: Double) -> [Double] {
    var q = [0.0,0,0,cos(angle/2)]; q[axis] = sin(angle/2); return q
  }
  private func descendants(_ view: UIView) -> [UIView] { [view]+view.subviews.flatMap(descendants) }
  private func seed(_ stream: RemoteMotionStream) {
    for i in 0...400 {
      let f = Double(i)/400
      let q = RemoteMotion.multiply(quaternion(axis:2,angle:f * .pi/4),
        RemoteMotion.multiply(quaternion(axis:0,angle:f * .pi/6),quaternion(axis:1,angle:f * .pi/9)))
      _ = stream.update(t:Double(i)*10,orientation:q,
        gyro:[1.5*sin(f*8),2*cos(f*10),2.5*sin(f*12)],accel:[0.4*cos(f*9),0.6*sin(f*13),0.8*cos(f*11)])
    }
  }
  @MainActor func testPhoneUsesTheGameQuaternionAtUnityOnAllThreeAxes() throws {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:280,height:180))
    for axis in 0..<3 {
      let stream = RemoteMotionStream()
      _ = stream.update(t:0,orientation:[0,0,0,1],gyro:[0,0,0],accel:[0,0,0])
      for degrees in [30.0,90.0,180.0,270.0] {
        let q = quaternion(axis:axis,angle:degrees * .pi/180)
        _ = stream.update(t:degrees,orientation:q,gyro:[0.2,-0.4,0.6],accel:[-0.1,0.3,-0.5])
        let output = try XCTUnwrap(stream.latest); glass.sample(output)
        XCTAssertEqual(glass.orientation,output.motion["orientation"])
        let p = RemoteMotionGlass.project([0.43,0.86,0.075],orientation:try XCTUnwrap(glass.orientation))
        let expected = RemoteMotion.rotate(q,[0.43,0.86,0.075])
        XCTAssertEqual(p.x,0.8660254*expected[0]+0.5*expected[1],accuracy:1e-7)
        XCTAssertEqual(p.y,0.25*expected[0]-0.4330127*expected[1]-0.8660254*expected[2],accuracy:1e-7)
      }
    }
  }
  func testCenterImmediatelyRemovesOnlyHeadingAndPreservesGravity() throws {
    let stream = RemoteMotionStream(); seed(stream)
    let before = try XCTUnwrap(stream.latest?.motion["orientation"])
    let event = stream.center(at:4010)
    XCTAssertEqual(event.name,"remote-center"); XCTAssertEqual(event.payload["t"] as? Double,4010)
    let output = try XCTUnwrap(stream.latest), after = try XCTUnwrap(output.motion["orientation"])
    let forward = RemoteMotion.rotate(after,[0,1,0])
    XCTAssertEqual(atan2(forward[0],forward[1]),0,accuracy:1e-7)
    let beforeDown = RemoteMotion.rotate([-before[0],-before[1],-before[2],before[3]],[0,0,-1])
    let afterDown = RemoteMotion.rotate([-after[0],-after[1],-after[2],after[3]],[0,0,-1])
    for i in 0..<3 { XCTAssertEqual(beforeDown[i],afterDown[i],accuracy:1e-7) }
    XCTAssertNotEqual(after,[0,0,0,1],"Pitch and roll survive recentering")
    XCTAssertEqual(output.pointer,[0,0]); XCTAssertEqual(output.motion["gyro"],stream.display.history.samples.last?.gyro)
    XCTAssertEqual(stream.display.history.samples.count,401,"CENTER does not rewrite raw motion history")
  }
  /// The sensors stop in the background and start again with a new heading zero: the first reading
  /// is straight ahead, and the tilt the player centred stays. A gap alone moves nothing.
  func testSensorsThatStartAgainKeepTheTiltAndTakeANewHeading() throws {
    func turned(_ heading: Double, _ pitch: Double) -> [Double] {
      let h = heading * .pi/360, p = pitch * .pi/360
      return RemoteMotion.multiply([0,0,sin(h),cos(h)],[sin(p),0,0,cos(p)])
    }
    func read(_ m: inout RemoteMotion, _ t: Double, _ heading: Double, _ pitch: Double) throws -> [Double] {
      try XCTUnwrap(m.sample(t:t,orientation:turned(heading,pitch),gyro:[0,0,0],accel:[0,0,0])).pointer
    }
    var m = RemoteMotion()
    XCTAssertEqual(try read(&m,0,30,10),[0,0])
    XCTAssertEqual(try read(&m,1000,30,19)[1],-0.5,accuracy:1e-6, "nine degrees up")
    XCTAssertEqual(try read(&m,5000,30,10)[0],0,accuracy:1e-6, "a gap keeps the centre")
    m.restart()
    let back = try read(&m,9000,-140,19)
    XCTAssertEqual(back[0],0,accuracy:1e-6, "wherever the phone points now is straight ahead")
    XCTAssertEqual(back[1],-0.5,accuracy:1e-6, "still nine degrees above the tilt the player centred")
    // CENTER before the first reading: that reading is the centre, in both directions.
    m.restart(); _ = m.center(9500)
    XCTAssertEqual(try read(&m,9600,77,40),[0,0])
  }
  func testGraphsKeepEveryAxisAndSensorPeakWithinBoundedHistory() throws {
    let stream = RemoteMotionStream()
    for i in 0...1200 {
      _ = stream.update(t:Double(i)*5,orientation:[0,0,0,1],gyro:[Double(i%7),-Double(i%11),Double(i%13)],accel:[0.1,-0.2,0.3])
    }
    let history = stream.display.history
    XCTAssertEqual(history.samples.count,RemoteMotionHistory.capacity)
    XCTAssertGreaterThanOrEqual(try XCTUnwrap(history.samples.first?.t),2000)
    XCTAssertTrue(history.samples.contains { $0.gyro == [6,-10,12] })
    XCTAssertEqual(history.samples.last?.accel,[0.1,-0.2,0.3])
    _ = stream.update(t:6100,orientation:[.nan,0,0,1],gyro:[1,2,3],accel:[0,0,0])
    XCTAssertEqual(stream.display.history.samples.last?.t,6000)
    _ = stream.update(t:6500,orientation:[0,0,0,1],gyro:[1,2,3],accel:[0,0,0])
    XCTAssertGreaterThan(stream.display.history.samples.count,1,"Real samples on either side of a gap remain in the four-second window")
    stream.setPaused(true)
    XCTAssertTrue(stream.display.history.samples.isEmpty); XCTAssertNil(stream.latest)
  }
  @MainActor func testNoMotionClearsTheModelAndValuesOnAllThreePages() throws {
    let stream = RemoteMotionStream(); seed(stream)
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:280,height:180))
    for state in [RemoteMotionStatus.denied,.unavailable,.waiting,.off,.stale] {
      glass.sample(try XCTUnwrap(stream.latest),history:stream.display.history)
      glass.status = state
      for page in [RemoteMotionGlass.Page.phone,.rotation,.acceleration] {
        glass.page = page
        XCTAssertNil(glass.orientation); XCTAssertTrue(glass.history.samples.isEmpty)
        XCTAssertTrue(glass.accessibilityValue?.hasPrefix("No sensor values") == true)
        XCTAssertTrue(glass.accessibilityLabel?.contains(state.instruction) == true)
      }
    }
  }
  @MainActor func testUnpairedCenterEmitsEventAndRecentredGameMotionWithNoScan() throws {
    let defaults = UserDefaults.standard, keys = ["controller-mode","remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    ControllerMode.saved = .remote
    let controller = GameViewController(); controller.loadViewIfNeeded(); defer { controller.session.close() }
    let remote = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? RemoteView }.first)
    var events: [[String:Any]] = [], inputs = 0, scans = 0
    controller.session.captureEventSink = { events.append($0) }
    controller.session.captureInputSink = { _ in inputs += 1 }
    remote.onScan = { scans += 1 }
    controller.injectRemoteMotionForTesting(t:100,orientation:[0,0,0,1],gyro:[0,0,0],accel:[0,0,0])
    let q = RemoteMotion.multiply(quaternion(axis:2,angle:.pi/3),quaternion(axis:0,angle:.pi/6))
    controller.injectRemoteMotionForTesting(t:110,orientation:q,gyro:[1,2,3],accel:[0.1,0.2,0.3])
    remote.scansOnSelect = true
    let key = try XCTUnwrap(descendants(remote).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "remote-center" })
    key.sendActions(for:.touchUpInside)
    XCTAssertEqual(scans,0); XCTAssertEqual(inputs,1)
    XCTAssertEqual(events.filter { $0["event"] as? String == "remote-center" }.count,1)
    let orientation = try XCTUnwrap(controller.session.controls.motion?["orientation"])
    XCTAssertEqual(remote.motionGlass.orientation,orientation)
    let forward = RemoteMotion.rotate(orientation,[0,1,0])
    XCTAssertEqual(atan2(forward[0],forward[1]),0,accuracy:1e-7)
    XCTAssertEqual(Array(controller.session.controls.axes[2...3]),[0,0])
    // The game is gone: CENTER is still CENTER and still centres; it never leaves the room.
    var left = 0
    remote.onDisconnect = { left += 1 }
    remote.disconnects = true; key.sendActions(for:.touchUpInside)
    XCTAssertEqual(events.filter { $0["event"] as? String == "remote-center" }.count,2)
    XCTAssertEqual(left,0); XCTAssertEqual(key.title.text,"CENTER")
  }
  func testSixCenterConventionVectorsInBothHands() throws {
    let vectors: [(String,[Double],[Double])] = [
      ("upright_forward",[0.707107,0,0,0.707107],[0.707107,0,0,0.707107]),
      ("upright_turned_90",[0.5,0.5,0.5,0.5],[0.707107,0,0,0.707107]),
      ("flat_turned_90",[0,0,0.707107,0.707107],[0,0,0,1]),
      ("upright_leaning_toward_player_10",[0.766044,0,0,0.642788],[0.766044,0,0,0.642788]),
      ("upright_leaning_toward_player_turned_90",[0.541675,0.541675,0.454519,0.454519],[0.766044,0,0,0.642788]),
      ("tilted_30_turned_minus_40",[0.24321,-0.088521,-0.330366,0.907673],[0.258819,0,0,0.965926])
    ]
    for hand in ["right","left"] { for (id,q,expected) in vectors {
      let stream = RemoteMotionStream(); stream.setHand(hand)
      _ = stream.update(t:0,orientation:[0,0,0,1],gyro:[0,0,0],accel:[0,0,0])
      _ = stream.update(t:10,orientation:q,gyro:[1,-2,3],accel:[-0.1,0.2,-0.3])
      let before = try XCTUnwrap(stream.latest?.motion["orientation"])
      XCTAssertEqual(stream.center(at:20).name,"remote-center")
      let output = try XCTUnwrap(stream.latest), centered = try XCTUnwrap(output.motion["orientation"])
      for axis in 0..<4 { XCTAssertEqual(centered[axis],expected[axis],accuracy:1e-5,"\(id) / \(hand)") }
      let inverseBefore = [-before[0],-before[1],-before[2],before[3]]
      let inverseAfter = [-centered[0],-centered[1],-centered[2],centered[3]]
      for (a,b) in zip(RemoteMotion.rotate(inverseBefore,[0,0,-1]),RemoteMotion.rotate(inverseAfter,[0,0,-1])) {
        XCTAssertEqual(a,b,accuracy:1e-7,id)
      }
      XCTAssertEqual(output.pointer,[0,0]); XCTAssertEqual(output.motion["gyro"],[1,-2,3])
      XCTAssertEqual(output.motion["accel"],[-0.1,0.2,-0.3]); XCTAssertEqual(stream.display.history.samples.count,2)
      _ = stream.update(t:30,orientation:q,gyro:[0,0,0],accel:[0,0,0])
      XCTAssertEqual(stream.latest?.pointer,[0,0],"Pointer pitch still uses the physical top edge")
      for (a,b) in zip(try XCTUnwrap(stream.latest?.motion["orientation"]),expected) { XCTAssertEqual(a,b,accuracy:1e-5,id) }
    } }
  }
  func testSharedDisplayRangeStepsAndWireUnits() {
    func history(_ gyro: Double, _ accel: Double) -> RemoteMotionHistory {
      var h = RemoteMotionHistory()
      h.append(RemoteMotion.Output(pointer:[0,0],motion:["gyro":[gyro,0,-gyro],"accel":[0,accel,-accel]],events:[],t:0))
      return h
    }
    for (value,expected) in [(0.0,90.0),(90,90),(90.01,180),(180.01,360),(360.01,720),(720.01,1440),(1440.01,2880),(2880.01,5760)] {
      let radians = value * .pi/180, h = history(radians,0)
      XCTAssertEqual(h.range(rotation:true),expected); XCTAssertEqual(h.samples.last?.gyro,[radians,0,-radians])
    }
    for (value,expected) in [(0.0,0.5),(0.5,0.5),(0.51,1),(1.01,2),(2.01,5),(5.01,10),(10.01,20),(20.01,50),(50.01,100)] {
      XCTAssertEqual(history(0,value).range(rotation:false),expected)
    }
    var h = history(50,70)
    h.append(RemoteMotion.Output(pointer:[0,0],motion:["gyro":[0,0,0],"accel":[0,0,0]],events:[],t:4001))
    XCTAssertEqual(h.range(rotation:true),90); XCTAssertEqual(h.range(rotation:false),0.5)
  }
  @MainActor func testViewHasExactlyThreePagesAndNeverChangesMotionOrCenter() {
    let remote = RemoteView(); var centers = 0, toggles = 0
    remote.onCenter = { centers += 1 }; remote.onToggleMotion = { toggles += 1 }
    remote.motionStatus = .off
    for _ in 0..<2 { for page in RemoteMotionGlass.Page.allCases {
      XCTAssertEqual(remote.selectedPage,page); remote.recenter(); XCTAssertEqual(remote.selectedPage,page)
      remote.changePage(); XCTAssertEqual(remote.motionStatus,.off)
    } }
    XCTAssertEqual(remote.selectedPage,.phone); XCTAssertEqual(centers,6); XCTAssertEqual(toggles,0)
    let key = descendants(remote).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "remote-center" }
    let hold = key?.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first
    XCTAssertEqual(hold?.minimumPressDuration,0.5); XCTAssertEqual(hold?.cancelsTouchesInView,true)
    XCTAssertEqual(key?.hapticsOnPress,true,"CENTER ticks once, on the press; its action adds no second tick")
  }
  @MainActor func testPhoneAndLabelsFitFullRotationsWithoutMirroringTheObject() {
    for size in [CGSize(width:212,height:124),CGSize(width:264,height:164),CGSize(width:370,height:290)] {
      let rect = CGRect(x:7,y:7,width:size.width-14,height:size.height-14)
      for axis in 0..<3 { for angle in stride(from:0.0,to:360.0,by:15) {
        let q = quaternion(axis:axis,angle:angle * .pi/180)
        let g = RemoteMotionGlass.phoneGeometry(in:rect,orientation:q)
        XCTAssertEqual(g.center,CGPoint(x:rect.midX,y:rect.minY+22+1.35*min((rect.width-36)/2.7,(rect.height-44)/2.9)))
        for point in g.vertices+g.tips { XCTAssertTrue(rect.contains(point),"\(size) \(axis) \(angle)") }
        for (index,label) in g.labels.enumerated() {
          XCTAssertTrue(rect.contains(label))
          let tip = g.tips[index], dx = tip.x-g.center.x, dy = tip.y-g.center.y, length = hypot(dx,dy)
          XCTAssertEqual(label.midX,max(rect.minX+11,min(rect.maxX-11,tip.x+11*dx/max(11,length))),accuracy:0.001)
          XCTAssertEqual(label.midY,max(rect.minY+27,min(rect.maxY-27,tip.y+11*dy/max(11,length))),accuracy:0.001)
          XCTAssertEqual(g.labelOpacity[index],RemoteMotionGlass.axisOpacity(projectedLength:length),accuracy:0.001)
        }
      } }
    }
  }
  @MainActor func testFullSignedReadingsFitWithoutShrinkingAndMenuHasPortraitControls() throws {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:212,height:122))
    let output = RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":[100,-100,0],"accel":[100,-100,0]],events:[],t:0)
    for page in [RemoteMotionGlass.Page.rotation,.acceleration] {
      glass.page = page; glass.sample(output)
      let image = UIGraphicsImageRenderer(size:glass.bounds.size).image { _ in glass.draw(glass.bounds) }
      if ProcessInfo.processInfo.environment["REMOTE_V2_SCREENSHOTS"] == "1" {
        let directory = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("RemoteV2PolishQA")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try image.pngData()?.write(to:directory.appendingPathComponent("edge-\(page)-signed-range.png"))
      }
      let values = glass.paintedLines.filter { $0.size == 12 }
      XCTAssertEqual(values.count,3)
      XCTAssertEqual(values.first?.text,page == .rotation ? "+5729.6" : "+100.00")
      var previous: CGRect?
      for line in values {
        let width = (line.text as NSString).size(withAttributes:[.font:Theme.pixel(12)]).width
        // CSS nowrap readings may extend into the four-point column gap.
        let ink = CGRect(x:line.rect.midX-width/2,y:line.rect.minY,width:width,height:line.rect.height)
        XCTAssertTrue(glass.bounds.insetBy(dx:7,dy:7).contains(ink))
        if let previous { XCTAssertLessThanOrEqual(previous.maxX,ink.minX) }
        previous = ink
      }
    }
    for size in [CGSize(width:320,height:568),CGSize(width:390,height:844),CGSize(width:430,height:932)] {
      var fit = ScreenFit(size:size,scale:1,side:12,bottom:34)
      fit.top = 59
      let layout = PadLayout.console(screen:fit,portrait:true)
      XCTAssertGreaterThanOrEqual(layout.lcd.width,276); XCTAssertGreaterThan(layout.lcd.height,200)
      XCTAssertGreaterThan(layout.lcd.minY,fit.top)
      for hit in layout.dpadHits+[layout.menuHit(8),layout.menuHit(9),layout.menuHit(16)] {
        XCTAssertGreaterThanOrEqual(hit.width,44); XCTAssertGreaterThanOrEqual(hit.height,44)
        XCTAssertTrue(CGRect(origin:.zero,size:size).contains(hit))
      }
    }
  }
  @MainActor func testRequestedSizesHaveUsableKeysAndSeparateGlassAndGrip() {
    for portrait in [CGSize(width:320,height:568),CGSize(width:390,height:844),CGSize(width:430,height:932)] {
      for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] {
        for left in [false,true] { for stick in [false,true] { for buttons in [1,2] {
          let l = RemoteLayout(size:size,safe:.zero,left:left,hasStick:stick,buttons:buttons)
          let parts = [l.lcd,l.aim,l.center,l.view,l.menu,l.motion,l.a]+(buttons == 2 ? [l.b] : [])+(stick ? [l.stick] : [])
          for (i,part) in parts.enumerated() {
            XCTAssertTrue(l.shell.contains(part),"\(size) \(part)")
            for other in parts.dropFirst(i+1) { XCTAssertFalse(part.intersects(other),"\(size) \(part) / \(other)") }
          }
          for key in [l.center,l.view,l.menu,l.motion,l.a]+(buttons == 2 ? [l.b] : [])+(stick ? [l.stick] : []) {
            XCTAssertGreaterThanOrEqual(key.width,44); XCTAssertGreaterThanOrEqual(key.height,44)
          }
          XCTAssertGreaterThanOrEqual(l.aim.height,114,"Browser rail on a 568×320 viewport")
        } } }
      }
    }
  }
  @MainActor func testRenderRequestedSizesAndSensorStates() throws {
    let export = ProcessInfo.processInfo.environment["REMOTE_V2_SCREENSHOTS"] == "1"
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    let stream = RemoteMotionStream(); seed(stream)
    let directory = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("RemoteV2PolishQA")
    if export { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true) }
    var captures = 0
    for portrait in [CGSize(width:320,height:568),CGSize(width:390,height:844),CGSize(width:430,height:932)] {
      for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] {
        let landscape = size.width > size.height
        let safe = portrait.width == 320 ? UIEdgeInsets(top:landscape ? 0 : 20,left:0,bottom:0,right:0)
          : landscape ? UIEdgeInsets(top:0,left:59,bottom:21,right:59) : UIEdgeInsets(top:59,left:0,bottom:34,right:0)
        for hand in ["right","left"] { for stick in [false,true] { for buttons in [1,2] {
          RemoteSettings.hand = hand; RemoteSettings.stick = stick; RemoteSettings.buttons = buttons
          let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = safe
          remote.screen.player = "PLAYER 1"; remote.screen.connection = ""
          for page in RemoteMotionGlass.Page.allCases {
            remote.selectedPage = page
            remote.sample(try XCTUnwrap(stream.latest),history:stream.display.history)
            func layout(_ view: UIView) {
              view.setNeedsLayout(); view.layoutIfNeeded(); view.setNeedsDisplay(); view.layer.displayIfNeeded()
              for child in view.subviews { layout(child) }
            }
            layout(remote)
            XCTAssertTrue(remote.motionGlass.paintedLines.allSatisfy { $0.size >= 10 })
            if page != .phone {
              XCTAssertEqual(remote.motionGlass.paintedLines.filter { $0.size >= 12 }.count,3)
            }
            for line in remote.motionGlass.paintedLines {
              XCTAssertTrue(remote.motionGlass.bounds.insetBy(dx:7,dy:7).contains(line.rect),line.text)
              let measured = (line.text as NSString).boundingRect(with:line.rect.size,options:[.usesLineFragmentOrigin],
                attributes:[.font:Theme.pixel(line.size)],context:nil)
              // CSS line boxes can be shorter than the font ascent plus descent.
              XCTAssertLessThanOrEqual(measured.height,max(line.rect.height,Theme.pixel(line.size).lineHeight)+0.5,line.text)
            }
            if export {
              let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
              let image = UIGraphicsImageRenderer(size:size,format:format).image { remote.layer.render(in:$0.cgContext) }
              let name = "\(Int(size.width))x\(Int(size.height))-\(hand)-\(stick ? "stick" : "no-stick")-\(buttons)b-\(page).png"
              try image.pngData()?.write(to:directory.appendingPathComponent(name)); captures += 1
            }
          }
        } } }
        RemoteSettings.hand = "right"; RemoteSettings.stick = false; RemoteSettings.buttons = 2
        for state in [RemoteMotionStatus.off,.waiting,.denied,.unavailable,.stale] {
          let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = safe
          remote.screen.player = "PLAYER 1"; remote.motionStatus = state
          for page in RemoteMotionGlass.Page.allCases {
            remote.selectedPage = page; remote.setNeedsLayout(); remote.layoutIfNeeded()
            for child in remote.subviews { child.setNeedsLayout(); child.layoutIfNeeded() }
            // The checks read what the glass painted: paint every view (a picture is made only
            // for the export).
            func paint(_ view: UIView) { view.setNeedsDisplay(); view.layer.displayIfNeeded(); view.subviews.forEach(paint) }
            paint(remote)
            XCTAssertNil(remote.motionGlass.orientation); XCTAssertTrue(remote.motionGlass.history.samples.isEmpty)
            for line in remote.motionGlass.paintedLines {
              XCTAssertGreaterThanOrEqual(line.size,10)
              let measured = (line.text as NSString).boundingRect(with:line.rect.size,options:[.usesLineFragmentOrigin],
                attributes:[.font:Theme.pixel(line.size)],context:nil)
              // CSS line boxes can be shorter than the font ascent plus descent.
              XCTAssertLessThanOrEqual(measured.height,max(line.rect.height,Theme.pixel(line.size).lineHeight)+0.5,line.text)
              XCTAssertTrue(remote.motionGlass.bounds.insetBy(dx:7,dy:7).contains(line.rect),line.text)
            }
            if export {
              let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
              let image = UIGraphicsImageRenderer(size:size,format:format).image { remote.layer.render(in:$0.cgContext) }
              let name = "\(Int(size.width))x\(Int(size.height))-\(state)-\(page).png"
              try image.pngData()?.write(to:directory.appendingPathComponent(name)); captures += 1
            }
          }
        }
      }
    }
    if export { XCTAssertEqual(captures,234) }
  }
}
