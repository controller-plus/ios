import XCTest
import UIKit
import CoreMotion
@testable import ControllerPlus

final class PocketTests: XCTestCase {
  func testHandheldGeometryAndWholePixels() {
    let button = CockpitButton(button: 0, label: "FIRE", look: .fire)
    for fit in [ScreenFit(size: CGSize(width: 978, height: 450), scale: 0.89, side: 65, bottom: 24),
                ScreenFit(size: CGSize(width: 940, height: 529), scale: 0.71),
                ScreenFit(size: CGSize(width: 940, height: 705), scale: 1.4)] {
      for dpr: CGFloat in [2, 3] {
        let density = fit.scale * dpr
        for sticks in [false, true] {
          let pad = PadLayout.practice(screen: fit, dpr: dpr, sticks: sticks, acceptEast: true)
          let glass = pad.glass, zoom = glass.width * density / 192
          XCTAssertEqual(zoom, zoom.rounded(), accuracy: 0.0001)
          XCTAssertEqual(glass.height * density, zoom * 128, accuracy: 0.0001)
          XCTAssertTrue(pad.bounds.contains(pad.lcd))
          XCTAssertGreaterThan(pad.lcd.minX, pad.dpad.x + 98)
          let radius = sticks ? pad.stickWell : pad.faceDish
          XCTAssertLessThan(pad.lcd.maxX, pad.face.x - radius)
          XCTAssertLessThan(pad.face.x + radius, pad.bounds.maxX)
          XCTAssertGreaterThan(pad.selectPath.boundingBoxOfPath.minY, pad.lcd.maxY)
          XCTAssertLessThan(pad.brand.y + 10, pad.bounds.maxY)
          XCTAssertFalse(pad.hasShoulders)
          XCTAssertNil(pad.captionBoxes["shoulder.right"])
          let faces = pad.facePositions.compactMap { $0 }
          for (index, p) in faces.enumerated() {
            let r = pad.faceButtonRadius
            XCTAssertTrue(pad.bounds.contains(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)))
            if sticks { XCTAssertLessThan(p.y + r, pad.face.y - pad.stickWell) }
            // Kaan, 31 December 2026: not crammed at 45 degrees. Room for a thumb between any two keys,
            // and touch areas far larger than the keys that never meet.
            for other in faces.dropFirst(index + 1) {
              XCTAssertGreaterThanOrEqual(hypot(p.x - other.x, p.y - other.y), 2 * r + 24)
              XCTAssertGreaterThan(hypot(p.x - other.x, p.y - other.y), 2 * r * pad.faceReach)
            }
          }
          XCTAssertGreaterThanOrEqual(pad.faceReach, 1.3)
          if !sticks {
            // A tall diamond, 60 to 70 degrees. Its oval dish holds both grooves, leaves plastic beside
            // the picture's frame and inside the outline, and mirrors the D-pad's well.
            for (a, b) in zip(faces, faces.dropFirst() + faces.prefix(1)) {
              let lean = atan2(abs(a.y - b.y), abs(a.x - b.x)) * 180 / .pi
              XCTAssertGreaterThanOrEqual(lean, 60); XCTAssertLessThanOrEqual(lean, 70)
            }
            let dish = pad.faceDishBox, groove = pad.faceButtonRadius * 1.25
            for p in faces { XCTAssertTrue(dish.contains(CGRect(x: p.x - groove, y: p.y - groove, width: groove * 2, height: groove * 2))) }
            XCTAssertGreaterThanOrEqual(dish.minX, pad.lcd.maxX + 1.5)
            XCTAssertGreaterThan(dish.minY, pad.bounds.minY + 40); XCTAssertLessThan(dish.maxY, pad.bounds.maxY - 24)
            XCTAssertEqual(pad.faceDish, pad.dpadRecess)
            XCTAssertEqual(pad.bounds.maxX - pad.face.x, pad.dpad.x - pad.bounds.minX, accuracy: 0.0001)
          }
        }
        let home = PadLayout.make(complete: true, twoButtons: false, analog: false, screen: fit)
        XCTAssertNotNil(home.rightStick)
        for flight in [true, false] {
          let b = home.bounds
          let cockpit = Cockpit(left: [button], right: flight ? [button, button] : [button])
          let l = PracticeSurfaceLayout(bounds: b, density: density, cockpit: cockpit, flight: flight)
          XCTAssertGreaterThanOrEqual(l.display.bezel.minX - l.pods[0].maxX, 7.5)
          XCTAssertGreaterThanOrEqual(l.pods[1].minX - l.display.bezel.maxX, 7.5)
          XCTAssertLessThanOrEqual(l.pods[0].width, 250)
          for (pod, keys) in zip(l.pods, l.keys) {
            for k in keys {
              let r = k.radius
              XCTAssertTrue(pod.contains(CGRect(x: k.center.x - r, y: k.center.y - r, width: r * 2, height: r * 2)))
              XCTAssertGreaterThan(k.center.y - r, l.start.y + 40)
            }
          }
          if flight {
            XCTAssertLessThan(l.plate.maxY, b.maxY)
            XCTAssertGreaterThan(l.plate.minY, l.display.bezel.maxY)
            let right = l.keys[1]
            XCTAssertGreaterThan(right[0].center.y - right[1].center.y, right[0].radius + right[1].radius)
          } else { XCTAssertEqual(l.hub.y - l.wheelRadius, l.display.bezel.maxY + 14, accuracy: 0.0001) }
        }
      }
    }
  }

  /// PRACTICE is a cartridge in the shell's top edge: clear of L and R (and of L2 and R2 above
  /// them), above the glass, and easy to hit.
  func testTheCartridgeStandsBetweenTheShoulders() {
    for fit in [ScreenFit(size: CGSize(width: 978, height: 450), scale: 0.89, side: 65, bottom: 24),
                ScreenFit(size: CGSize(width: 940, height: 529), scale: 0.71),
                ScreenFit(size: CGSize(width: 940, height: 705), scale: 1.4)] {
      for (complete, triggers) in [(false, PadLayout.Triggers.inner), (true, .inner), (true, .stacked), (true, .off)] {
        let pad = PadLayout.make(complete: complete, twoButtons: false, analog: false, triggers: triggers, screen: fit), key = pad.cartridge
        XCTAssertGreaterThanOrEqual(key.minY, 9.99)
        XCTAssertGreaterThan(key.width, 110)
        XCTAssertGreaterThan(key.height - PadLayout.cartridgeFoot, 24)
        XCTAssertEqual(key.midX, pad.size.width / 2, accuracy: 0.001)
        XCTAssertLessThan(key.maxY, pad.glass.minY)
        XCTAssertGreaterThan(key.minX, pad.shoulderFlap(left: true, trigger: false).innerX + 8)
        XCTAssertLessThan(key.maxX, pad.shoulderFlap(left: false, trigger: false).innerX - 8)
        guard triggers == .stacked else { continue }
        XCTAssertGreaterThan(key.minX, pad.shoulderFlap(left: true, trigger: true).innerX + 8)
        XCTAssertLessThan(key.maxX, pad.shoulderFlap(left: false, trigger: true).innerX - 8)
      }
    }
  }
  /// The small pictures of keys wear the colours of the player's own: A is the right key with
  /// Nintendo's letters and the bottom one with the others.
  @MainActor func testTheGamesShowThePlayersOwnKeys() throws {
    let caps: [UIColor] = [.hex("#f5b31a"), .hex("#e0383e"), .hex("#228b46"), .hex("#2f62d0")]
    func picture(_ labels: FaceLabelSet) throws -> [UInt8] {
      let game = try XCTUnwrap(PracticeGame(mode: .gamepad, labels: labels)); defer { game.finish() }
      game.setCaps { caps[$0] }
      pk_tick()
      return Array(UnsafeBufferPointer(start: pk_pixels(), count: Int(pk_width() * pk_height())))
    }
    let red = 7, gold = 10
    func count(_ p: [UInt8], _ c: Int) -> Int { p.filter { Int($0) == c }.count }
    let nintendo = try picture(.classic), shapes = try picture(.playstation)
    XCTAssertGreaterThan(count(nintendo, red), count(shapes, red), "PLAY shows A: red on the right")
    XCTAssertGreaterThan(count(shapes, gold), count(nintendo, gold), "PLAY shows the cross: yellow at the bottom")
  }

  @MainActor func testRemoteDeckFitsBelowOrBesideGlass() {
    // A view composed of layers may have a 1x backing even on a 3x phone.
    let remote = RemoteView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    remote.traitOverrides.displayScale = 3
    remote.selectCloses = true
    remote.layoutIfNeeded()
    XCTAssertEqual(remote.screen.frame.width * 3, 160 * 5, accuracy: 0.001)
    XCTAssertEqual(remote.screen.frame.height * 3, 144 * 5, accuracy: 0.001)
    for size in [CGSize(width: 320, height: 568), CGSize(width: 402, height: 874),
                 CGSize(width: 874, height: 402), CGSize(width: 1024, height: 768)] {
      for left in [false, true] {
        let r = RemoteLayout(size: size, safe: .zero, left: left, hasStick: false, practiceDPR: 3)
        XCTAssertGreaterThanOrEqual(r.a.width, 100)
        XCTAssertEqual(r.center.minY - r.lcd.maxY, 8, accuracy: 0.001)
        XCTAssertEqual((r.lcd.width - 14) / 160, (r.lcd.height - 14) / 144, accuracy: 0.001)
        XCTAssertEqual(r.a.midX < r.b.midX, left)
        for rect in [r.lcd, r.center, r.view, r.menu] {
          XCTAssertTrue(r.shell.contains(rect))
          XCTAssertFalse(rect.intersects(r.deck))
        }
        XCTAssertTrue(r.deck.contains(r.a) && r.deck.contains(r.b))
      }
    }
  }

  @MainActor func testPadTapStartPauseAndTwoLevelsOfClose() throws {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    ControllerMode.saved = .gamepad
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402); c.view.layoutIfNeeded()
    let pad = c.pad
    XCTAssertEqual(pad.practiceKey.accessibilityHint, "Small games on this phone")
    XCTAssertTrue(pad.practiceKey.accessibilityActivate())
    let game = try XCTUnwrap(pad.screen.practice)
    pad.layoutIfNeeded()
    _ = UIGraphicsImageRenderer(size: pad.bounds.size).image { pad.layer.render(in: $0.cgContext) }
    XCTAssertTrue(pad.screen.paintedLines.contains { $0.text == String(cString: pk_game_name(game.choice)) })
    var time = 0.0
    game.advance(to: time)
    func step(_ frames: Int = 1) {
      for _ in 0..<frames { time += 1.0 / 60; game.advance(to: time) }
    }
    let b = pad.screen.bounds
    game.tap(CGPoint(x: b.maxX - 1, y: b.midY), in: b)
    step()
    XCTAssertEqual(game.choice, 1)
    XCTAssertEqual(pk_pad().pointee.tap_x, 191)
    pad.simulateTouches([CGPoint(x: pad.layout.dpad.x - 40, y: pad.layout.dpad.y)])
    step()
    XCTAssertEqual(game.choice, 0)
    let face = try XCTUnwrap(pad.layout.facePositions[pad.labelSet.confirmsAtBottom ? 2 : 1])
    pad.simulateTouches([face]); pad.simulateTouches([])
    step()
    XCTAssertEqual(game.phase, PK_PLAY)
    step()
    pad.simulateTouches([pad.layout.start]); step()
    XCTAssertEqual(game.phase, PK_PAUSED)
    pad.simulateTouches([]); step(14)
    pad.simulateTouches([pad.layout.start]); step()
    XCTAssertEqual(game.phase, PK_PLAY)
    pad.simulateTouches([pad.layout.select])
    XCTAssertEqual(game.phase, PK_SHELF)
    pad.simulateTouches([]); pad.simulateTouches([pad.layout.select])
    XCTAssertNil(pad.screen.practice)
    XCTAssertEqual(pad.screen.prompt?.title, "Scan QR code")
  }

  @MainActor func testTimeAndSurfaceInput() throws {
    let wheel = try XCTUnwrap(PracticeGame(mode: .wheel, labels: .classic))
    wheel.advance(to: 0)
    let first = pk.frame
    for i in 1...120 { wheel.advance(to: Double(i) / 120) }
    XCTAssertEqual(pk.frame, first + 60)
    wheel.advance(to: 1.2)
    XCTAssertEqual(pk.frame, first + 66)
    wheel.advance(to: 10)
    XCTAssertEqual(pk.frame, first + 66)
    var c = Controls()
    c.axes[0] = -0.5; c.buttons[7] = 0.8
    wheel.input(c); wheel.advance(to: 10.02)
    XCTAssertEqual(wheel.phase, PK_PLAY)
    XCTAssertEqual(pk_pad().pointee.steer, -0.5)
    let flight = try XCTUnwrap(PracticeGame(mode: .flight, labels: .standard))
    c.axes[1] = -0.6; c.buttons[7] = 0; c.axes[3] = -0.9
    flight.input(c); flight.advance(to: 0); flight.advance(to: 0.02)
    XCTAssertEqual(pk_pad().pointee.pitch, 0.6)
    XCTAssertEqual(pk_pad().pointee.throttle, 0.9)
    let remote = try XCTUnwrap(PracticeGame(mode: .remote, labels: .playstation))
    remote.tilt(CMAcceleration(x: 0, y: 0, z: -1))
    let leaning = CMAcceleration(x: 0.5, y: 0, z: -0.866)
    remote.tilt(leaning); remote.advance(to: 0); remote.advance(to: 0.02)
    XCTAssertEqual(pk_pad().pointee.tilt_x, 1)
    remote.center(); remote.tilt(leaning); remote.advance(to: 0.04)
    XCTAssertEqual(pk_pad().pointee.tilt_x, 0)
    remote.tilt(CMAcceleration(x: 0, y: 0, z: -1), orientation: .landscapeLeft)
    remote.tilt(CMAcceleration(x: 0, y: 0.5, z: -0.866), orientation: .landscapeLeft)
    remote.advance(to: 0.06)
    XCTAssertEqual(pk_pad().pointee.tilt_x, 1)
  }

  @MainActor func testBestBelongsToTheGameAndSurvivesReopening() throws {
    let suite = UUID().uuidString, local = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { local.removePersistentDomain(forName: suite) }
    func boot() throws -> PracticeGame {
      try XCTUnwrap(PracticeGame(mode: .gamepad, labels: .standard, defaults: local))
    }
    let game = try boot()
    game.advance(to: 0)
    var input = Controls()
    input.buttons[0] = 1; game.input(input); game.advance(to: 0.02)
    XCTAssertEqual(game.phase, PK_PLAY)
    pk.score = 75
    pk_over()
    for i in 2...45 { game.advance(to: Double(i) / 60) }
    XCTAssertEqual(game.phase, PK_RESULT)
    XCTAssertFalse(game.leave())
    XCTAssertEqual(game.phase, PK_SHELF)
    let reopened = try boot()
    XCTAssertEqual(pk_best(reopened.choice), 75)
    XCTAssertEqual(pk_best(1), 0)
  }

  @MainActor func testWelcomeTakesOverPractice() throws {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    ControllerMode.saved = .wheel
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    let wheel = try XCTUnwrap(c.pad.mirror as? WheelView)
    XCTAssertTrue(wheel.practiceKey.accessibilityActivate())
    XCTAssertNotNil(wheel.screen.practice)
    c.session.onFrame?("welcome", [:])
    XCTAssertNil(c.practice)
    XCTAssertNil(wheel.screen.practice)
    XCTAssertNil(wheel.cockpit)
    XCTAssertFalse(wheel.selectCloses)
    XCTAssertTrue(wheel.practiceKey.isHidden)
  }
}
