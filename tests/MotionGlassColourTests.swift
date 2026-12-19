import UIKit
import XCTest
@testable import ControllerPlus

/// A screen colour chosen in mix and match reaches every part of the Remote's motion glass.
final class MotionGlassColourTests: XCTestCase {

  // MARK: The chosen screen's colours on the motion glass

  private func pixels(_ view: UIView) -> [UInt8] {
    view.setNeedsLayout(); view.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    let cg = UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { _ in view.draw(view.bounds) }.cgImage!
    var data = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
    let ctx = CGContext(data: &data, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    return data
  }
  @MainActor func testTheAxisLabelsWearTheChosenGlassNotTheDefaultGreen() {
    let glass = RemoteMotionGlass(frame: CGRect(x: 0, y: 0, width: 370, height: 260))
    glass.usesCustomGlass = true
    glass.glassStyle = LCDScreen.Style(back: .hex("#22183c"), ink: .hex("#ffd27a"), glow: false)
    let q = [0.18, 0.32, 0.05, 0.93], n = sqrt(q.reduce(0) { $0 + $1 * $1 })
    glass.sample(RemoteMotion.Output(pointer: [0, 0], motion: ["orientation": q.map { $0 / n }, "gyro": [0, 0, 0], "accel": [0, 0, 0]], events: [], t: 0))
    let data = pixels(glass)
    var green = 0
    for i in stride(from: 0, to: data.count, by: 4) where abs(Int(data[i]) - 0xb8) < 14 && abs(Int(data[i + 1]) - 0xc6) < 14 && abs(Int(data[i + 2]) - 0xa2) < 14 { green += 1 }
    XCTAssertEqual(green, 0, "no default-green halo around X, Y and Z on a chosen screen")
    XCTAssertTrue(glass.paintedLines.contains { $0.text == "X" }, "the axis labels were drawn")
    XCTAssertEqual(glass.backgroundColor, UIColor.hex("#22183c"))
  }
}
