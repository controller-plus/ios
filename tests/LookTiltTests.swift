import CoreMotion
import UIKit
import XCTest
@testable import ControllerPlus

/// Shiny looks follow the phone's tilt (LookTilt.swift, the SDK's look-tilt.mjs): the mapping, the
/// still look at the usual hold, the glide, and the metal's light and gold keys on a real pad.
final class LookTiltTests: XCTestCase {
  /// Gravity in the screen's axes for a phone leaned `lean` degrees back from upright and rolled `roll` degrees.
  private func pose(lean: Double, roll: Double = 0) -> (x: Double, y: Double, z: Double) {
    let l = lean * .pi / 180, r = roll * .pi / 180
    return (sin(r), -cos(r) * cos(l), -cos(r) * sin(l))
  }
  func testTiltMapsToTheLightAndRestsAtTheUsualHold() {
    let rest = LookTilt.target(pose(lean: 40))
    XCTAssertEqual(rest.x, 0, accuracy: 1e-9); XCTAssertEqual(rest.y, 0, accuracy: 1e-9)
    XCTAssertEqual(LookTilt.target(pose(lean: 40, roll: 25)).x, 1, accuracy: 1e-9)
    XCTAssertEqual(LookTilt.target(pose(lean: 40, roll: -12.5)).x, -0.5, accuracy: 0.02)
    XCTAssertEqual(LookTilt.target(pose(lean: 65)).y, 1, accuracy: 1e-9)
    XCTAssertEqual(LookTilt.target(pose(lean: 15)).y, -1, accuracy: 1e-9)
    // Never past a full move, however far the phone turns.
    for (lean, roll) in [(90.0, 80.0), (-30, -90), (170, 45), (0, 0)] {
      let t = LookTilt.target(pose(lean: lean, roll: roll))
      XCTAssertLessThanOrEqual(abs(t.x), 1); XCTAssertLessThanOrEqual(abs(t.y), 1)
    }
    let none = LookTilt.target((0, 0, 0)); XCTAssertEqual(none.x, 0); XCTAssertEqual(none.y, 0)
  }
  func testScreenAxesFollowTheInterface() {
    // Upright in each landscape, gravity runs along the phone's x axis and points down the picture.
    let left = LookTilt.screenGravity(CMAcceleration(x: 1, y: 0, z: 0), .landscapeLeft)
    let right = LookTilt.screenGravity(CMAcceleration(x: -1, y: 0, z: 0), .landscapeRight)
    for g in [left, right] { XCTAssertEqual(g.x, 0, accuracy: 1e-9); XCTAssertEqual(g.y, -1, accuracy: 1e-9) }
    // The same pose held in either landscape gives the same light.
    let l = LookTilt.screenGravity(CMAcceleration(x: 0.9, y: 0.3, z: -0.3), .landscapeLeft)
    let r = LookTilt.screenGravity(CMAcceleration(x: -0.9, y: -0.3, z: -0.3), .landscapeRight)
    XCTAssertEqual(l.x, r.x, accuracy: 1e-9); XCTAssertEqual(l.y, r.y, accuracy: 1e-9)
  }
  func testLightGlidesThenSettles() {
    var filter = LightFilter()
    let target: (x: CGFloat, y: CGFloat) = (1, -0.5)
    var light = filter.step((0, 0), dt: 0)
    XCTAssertEqual(light, .rest, "starts on the still look")
    for _ in 0..<7 { light = filter.step(target, dt: 1.0 / 60) }
    // About one lag (0.12 s) in: most of the way, never a jump.
    XCTAssertEqual(light.x, 1 - exp(-7.0 / 60 / LookTilt.settle), accuracy: 1e-6)
    XCTAssertGreaterThan(light.mx, 0.3, "the sheen follows the move")
    for _ in 0..<(60 * 12) { light = filter.step(target, dt: 1.0 / 60) }
    XCTAssertEqual(light.x, 1, accuracy: 0.005); XCTAssertEqual(light.y, -0.5, accuracy: 0.005)
    XCTAssertTrue(filter.settled(at: target), "the sheen drifts on once the phone is still")
    filter.reset(); XCTAssertEqual(filter.last, .rest)
  }
  func testRedrawStepAndWhichLooksReact() {
    XCTAssertFalse(LookTilt.moved(.rest, LookLight(x: 0.009, y: 0, mx: 0, my: 0)))
    XCTAssertTrue(LookTilt.moved(.rest, LookLight(x: 0, y: 0, mx: 0, my: 0.01)))
    XCTAssertEqual(LookTilt.sheenShift(LookLight(x: 0, y: 0, mx: 1, my: 1)), 0.6, accuracy: 1e-9)
    XCTAssertEqual(LookTilt.sheenShift(LookLight(x: 0, y: 0, mx: -1, my: 0.5)), -0.45, accuracy: 1e-9)
    for id in ["gold", "chrome", "solid-gold", "rose-gold", "black-gold", "gunmetal", "royal", "gold-camo", "crystal", "cherry"] {
      XCTAssertTrue(LookTilt.reacts(PadTheme.named(id)), id)
    }
    for id in ["classic", "graphite", "neon", "galaxy"] { XCTAssertFalse(LookTilt.reacts(PadTheme.named(id)), id) }
  }
  func testPatternsUseTheSDKGenerator() {
    // web/gamepad-paint.mjs: seed 19 for camo, 23 for pixel camo, so every platform draws the same patches.
    var camo = LookPattern.Random(seed: 19), pixels = LookPattern.Random(seed: 23)
    XCTAssertEqual((0..<3).map { _ in UInt32(camo.next() * 4294967296) }, [1045530198, 8325565, 3560488952])
    XCTAssertEqual((0..<2).map { _ in UInt32(pixels.next() * 4294967296) }, [1052188298, 1566604385])
  }

  @MainActor private func image(_ pad: ControllerPad) -> [UInt8] {
    pad.layoutIfNeeded()
    func display(_ layer: CALayer) { layer.setNeedsDisplay(); layer.displayIfNeeded(); layer.sublayers?.forEach(display) }
    display(pad.layer)
    let w = Int(pad.bounds.width), h = Int(pad.bounds.height)
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
    UIGraphicsPushContext(ctx); pad.layer.render(in: ctx); UIGraphicsPopContext()
    return bytes
  }
  @MainActor func testMetalLightMovesWithinBoundsAndGoldKeysGlint() {
    func luma(_ b: [UInt8], _ i: Int) -> Double { 0.299 * Double(b[i]) + 0.587 * Double(b[i + 1]) + 0.114 * Double(b[i + 2]) }
    for id in ["chrome", "gold", "black-gold"] {
      let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 920, height: 460)); pad.animation = false; pad.skinName = id
      let rest = image(pad)
      let pixels = rest.count / 4, mean = (0..<pixels).reduce(0.0) { $0 + luma(rest, $1 * 4) } / Double(pixels)
      for (x, y) in [(CGFloat(-1), CGFloat(0)), (1, 0), (0, 1), (0, -1)] {
        pad.setLight(LookLight(x: x, y: y, mx: 0, my: 0))
        let tilted = image(pad)
        var moved = 0, sum = 0.0
        for p in 0..<pixels { let a = luma(rest, p * 4), b = luma(tilted, p * 4); sum += b; if abs(a - b) >= 3 { moved += 1 } }
        XCTAssertGreaterThan(Double(moved) / Double(pixels), 0.05, "\(id) at \(x),\(y): the light moved")
        XCTAssertEqual(sum / Double(pixels), mean, accuracy: 12, "\(id) at \(x),\(y): no wash-out, no dark-out")
      }
      pad.setLight(.rest)
      XCTAssertEqual(image(pad), rest, "\(id): back on the still look")
    }
    // Gold keys glint when tilted; Chrome's dark keys stay as they are (its body light moves beneath them).
    let royal = ControllerPad(frame: CGRect(x: 0, y: 0, width: 920, height: 460)); royal.animation = false; royal.skinName = "royal"
    let still = image(royal)
    royal.setLight(LookLight(x: 0.8, y: 0.4, mx: 0, my: 0))
    let glint = image(royal)
    XCTAssertGreaterThan(zip(still, glint).filter { abs(Int($0) - Int($1)) > 2 }.count, 400, "royal's gold keys catch the light")
  }
}
