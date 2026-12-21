import UIKit
import XCTest
@testable import ControllerPlus

final class RemotePlaytestTests: XCTestCase {
  func testRumbleRejectsBacklogWithoutBlockingStopOrStrongerHits() {
    var gate = GameRumbleGate()
    XCTAssertTrue(gate.allow(now: 0, milliseconds: 115, strength: 0.6))
    for n in 1...360 {
      XCTAssertFalse(gate.allow(now: Double(n)/180, milliseconds: 115, strength: 0.6))
    }
    XCTAssertTrue(gate.allow(now: 2.01, milliseconds: 170, strength: 1))
    XCTAssertTrue(gate.allow(now: 2.02, milliseconds: 0, strength: 0))
    XCTAssertTrue(gate.allow(now: 2.03, milliseconds: 95, strength: 0.4))
    XCTAssertTrue(gate.allow(now: 2.3, milliseconds: 95, strength: 0.4))
    XCTAssertTrue(gate.allow(now: 2.31, milliseconds: 250, strength: 0.4))
    XCTAssertTrue(gate.allow(now: 2.435, milliseconds: 250, strength: 0.4))
  }

  private func q(_ axis: Int, _ angle: Double) -> [Double] {
    var value = [0.0,0,0,cos(angle/2)]; value[axis] = sin(angle/2); return value
  }
  private func withFeedbackDefaults(_ body: () throws -> Void) rethrows {
    let defaults = UserDefaults.standard
    let keys = ["feedback.sound","feedback.vibration","feedback.defaults.playtest-v1"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    try body()
  }
  @MainActor func testNoisySlowRotationsNeverTeleportAxisLabels() {
    var worst: CGFloat = 0
    for size in [CGSize(width:212,height:124),CGSize(width:298,height:246),CGSize(width:370,height:290)] {
      let rect = CGRect(origin:.zero,size:size).insetBy(dx:7,dy:7)
      for axis in 0..<3 {
        var previous: RemoteMotionGlass.PhoneGeometry?
        // 60 Hz, 9 degrees/second, deterministic sensor noise of +/-0.3 degrees.
        for frame in 0...2400 {
          let degrees = Double(frame)*0.15+sin(Double(frame)*2.399)*0.3
          let pose = RemoteMotion.multiply(q((axis+1)%3,0.41),q(axis,degrees * .pi/180))
          let geometry = RemoteMotionGlass.phoneGeometry(in:rect,orientation:pose)
          if let previous {
            for i in 0..<3 {
              let oldLength = hypot(previous.tips[i].x-previous.center.x,previous.tips[i].y-previous.center.y)
              let length = hypot(geometry.tips[i].x-geometry.center.x,geometry.tips[i].y-geometry.center.y)
              if min(length,oldLength) > 8 {
                worst = max(worst,hypot(geometry.labels[i].midX-previous.labels[i].midX,
                  geometry.labels[i].midY-previous.labels[i].midY))
              }
            }
          }
          previous = geometry
        }
      }
    }
    XCTAssertLessThanOrEqual(worst,3,"A pose step below 1 degree must not teleport an axis label")
  }
  @MainActor func testPrimaryKeyIsLargestAndUnderTheHoldingThumb() {
    for size in [CGSize(width:390,height:844),CGSize(width:844,height:390),CGSize(width:320,height:568),CGSize(width:932,height:430)] {
      for left in [false,true] { for stick in [false,true] {
        let l = RemoteLayout(size:size,safe:.zero,left:left,hasStick:stick)
        // Without a stick the first of the two keys is a trigger: 150 units against the second's 80.
        XCTAssertEqual(l.a.width/l.b.width,(stick ? 124.0 : 150.0)/80,accuracy:0.001)
        XCTAssertGreaterThanOrEqual(l.b.width,44,"\(size) stick \(stick)")
        // Sideways, a trigger (two keys, no stick) is the upper key: the phone is held like a gun
        // and the thumb comes over the top edge. Everywhere else the first key is the lower one.
        if !stick && size.width > size.height { XCTAssertLessThan(l.a.midY,l.b.midY,"\(size) trigger"); XCTAssertLessThanOrEqual(l.a.minY,size.height*0.24,"\(size) trigger near the top") }
        else { XCTAssertGreaterThan(l.a.midY,l.b.midY,"\(size) stick \(stick)") }
        XCTAssertGreaterThan((left ? -1 : 1)*(l.a.midX-l.b.midX),0)
        if stick { XCTAssertLessThanOrEqual(l.stick.midY,l.b.midY) }
      } }
    }
  }
  @MainActor func testEndOnAxesFadeTheirLettersAndTipDotsWithoutChangingThePose() {
    XCTAssertEqual(RemoteMotionGlass.axisOpacity(projectedLength:8),0)
    XCTAssertEqual(RemoteMotionGlass.axisOpacity(projectedLength:22),1)
    XCTAssertEqual(RemoteMotionGlass.axisOpacity(projectedLength:15),0.5)
    var previous: CGFloat = 0
    for length in stride(from:CGFloat(0),through:30,by:0.1) {
      let opacity = RemoteMotionGlass.axisOpacity(projectedLength:length)
      XCTAssertGreaterThanOrEqual(opacity,previous); XCTAssertLessThanOrEqual(opacity-previous,0.011)
      previous = opacity
    }
  }
  @MainActor func testGameFeedbackDefaultsAndOneTimeMigrationRespectLaterChoices() {
    withFeedbackDefaults {
      let defaults = UserDefaults.standard
      for key in ["feedback.sound","feedback.vibration","feedback.defaults.playtest-v1"] { defaults.removeObject(forKey:key) }
      let fresh = FeedbackPlayer()
      XCTAssertTrue(fresh.sound); XCTAssertTrue(fresh.vibration)
      defaults.removeObject(forKey:"feedback.defaults.playtest-v1")
      defaults.set(false,forKey:"feedback.sound"); defaults.set(false,forKey:"feedback.vibration")
      let migrated = FeedbackPlayer()
      XCTAssertTrue(migrated.sound); XCTAssertTrue(migrated.vibration)
      XCTAssertTrue(defaults.bool(forKey:"feedback.defaults.playtest-v1"))
      migrated.sound = false; migrated.vibration = false
      let relaunched = FeedbackPlayer()
      XCTAssertFalse(relaunched.sound); XCTAssertFalse(relaunched.vibration)
    }
  }
  @MainActor func testFeedbackHintWarnsOncePerGameAndOnlyForDisabledChannels() {
    withFeedbackDefaults {
      let controller = GameViewController(); controller.loadViewIfNeeded()
      defer { controller.session.close() }
      UserDefaults.standard.set(false,forKey:"feedback.vibration")
      UserDefaults.standard.set(true,forKey:"feedback.sound")
      let game: [String:Any] = ["kind":"remote","title":"Racket Demo","modes":["remote"],"feedback":["rumble","sound"]]
      controller.render(game)
      XCTAssertTrue(controller.pad.screen.notice?.text.contains("RUMBLE IS OFF") == true)
      XCTAssertFalse(controller.pad.screen.notice?.text.contains("SOUND IS OFF") == true)
      func descendants(_ view: UIView) -> [UIView] { [view]+view.subviews.flatMap(descendants) }
      let remote = descendants(controller.view).compactMap { $0 as? RemoteView }.first
      XCTAssertNotNil(remote)
      XCTAssertFalse(remote?.screen.noticeView.isHidden ?? true,"The warning must be visible on Remote's LCD")
      controller.session.onNotice?("Next point", [])
      controller.render(game)
      XCTAssertEqual(controller.pad.screen.notice?.text,"Next point","Repeated readouts must not repeat the warning")
      UserDefaults.standard.set(false,forKey:"feedback.sound")
      controller.render(["kind":"gamepad","title":"Plane Demo","feedback":["rumble","sound"]])
      let warning = controller.pad.screen.notice?.text ?? ""
      XCTAssertTrue(warning.contains("RUMBLE")); XCTAssertTrue(warning.contains("SOUND"))
      XCTAssertTrue(warning.contains("MENU"))
    }
  }
  @MainActor func testLegacyRumbleAndSoundCuesWarnWithoutAHint() {
    withFeedbackDefaults {
      let controller = GameViewController(); controller.loadViewIfNeeded()
      defer { controller.session.close() }
      UserDefaults.standard.set(false,forKey:"feedback.vibration")
      UserDefaults.standard.set(false,forKey:"feedback.sound")
      controller.render(["kind":"gamepad","title":"Old game"])
      controller.session.onFrame?("feedback",["mode":"rumble","low":0.8,"high":0.3,"durationMs":160.0])
      XCTAssertTrue(controller.pad.screen.notice?.text.contains("RUMBLE IS OFF") == true)
      controller.session.onNotice?("Point", [])
      controller.session.onFrame?("haptic",["intensity":0.9])
      XCTAssertEqual(controller.pad.screen.notice?.text,"Point")
      controller.session.onFrame?("feedback",["mode":"cue","cue":"game.hit"])
      XCTAssertTrue(controller.pad.screen.notice?.text.contains("SOUND IS OFF") == true)
    }
  }
  @MainActor func testStopsSilentRumbleAndUnknownFeedbackHintsDoNotWarn() {
    withFeedbackDefaults {
      let controller = GameViewController(); controller.loadViewIfNeeded()
      defer { controller.session.close() }
      UserDefaults.standard.set(false,forKey:"feedback.vibration")
      UserDefaults.standard.set(false,forKey:"feedback.sound")
      controller.render(["kind":"gamepad","title":"Quiet game","feedback":["future-channel"]])
      for cue: [String:Any] in [["mode":"stop"],["mode":"rumble","low":0.0,"high":0.0,"durationMs":0.0],
        ["mode":"rumble","low":2.0,"high":0.5,"durationMs":160.0]] {
        controller.session.onFrame?("feedback",cue)
        XCTAssertNotEqual(controller.pad.screen.notice?.identifier,"game-feedback-off")
      }
    }
  }
}
