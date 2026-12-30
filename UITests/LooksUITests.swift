import XCTest
import UIKit

final class LooksUITests: XCTestCase {
  @MainActor func testFinishShelvesChooseAndSaveAFreeColour() throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--screen","pad","-controller-mode","gamepad","-controller-labels","standard"]
    app.launch(); defer { app.terminate() }
    let menu = app.descendants(matching:.any)["Controller options"]
    XCTAssertTrue(menu.waitForExistence(timeout:10)); menu.tap(); openMenuList(.look,app)
    let rows = app.descendants(matching:.any).matching(identifier:"lcd-row")
    func row(_ title: String) -> XCUIElement {
      rows.matching(NSPredicate(format:"label MATCHES %@","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:title)+".*")).firstMatch
    }
    func select(_ title: String, by key: String = "dpad.down") {
      for _ in 0..<48 where !row(title).exists { app.buttons[key].tap() }
      XCTAssertTrue(row(title).exists,title); row(title).tap(); app.buttons["face.south"].tap()
    }
    select("Finish")
    select("Sand")
    XCTAssertTrue(row("Sand").label.localizedCaseInsensitiveContains("selected"))
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = "Finish chooser — Sand selected"; shot.lifetime = .keepAlways; add(shot)
    app.buttons["face.east"].tap()
    XCTAssertTrue(row("Finish").label.contains("Sand"))
    app.terminate(); app.launch(); XCTAssertTrue(menu.waitForExistence(timeout:10)); menu.tap(); openMenuList(.look,app)
    for _ in 0..<48 where !row("Finish").exists { app.buttons["dpad.down"].tap() }
    XCTAssertTrue(row("Finish").label.contains("Sand"),"The free finish survived relaunch")
    select("Finish"); select("Classic", by: "dpad.up")
  }
  @MainActor func testLiveCompositorKeepsHeldControlsUntinted() throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .landscapeLeft
    func pixels(_ image: UIImage) -> [UInt8] {
      let cg = image.cgImage!, w = cg.width, h = cg.height
      var bytes = [UInt8](repeating:0,count:w*h*4)
      bytes.withUnsafeMutableBytes { buffer in
        let c = CGContext(data:buffer.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
          space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(cg,in:CGRect(x:0,y:0,width:w,height:h))
      }
      return bytes
    }
    for finish in ["galaxy","lava","afterglow"] {
      var pictures = [UIImage](), controls = [[String:[UInt8]]]()
      for hidden in [false,true] {
        let app = XCUIApplication()
        app.launchArguments = ["--capture","--screen","pad","--skin",finish,"--complete","--press","0,4,12","-controller-mode","gamepad","-controller.layout","full","-controller-effects","YES"] + (hidden ? ["--body-effects-hidden"] : [])
        app.launch(); let launched = Date()
        XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout:8))
        // The capture entry point holds the keys 2.2 seconds after the controller loads, which is
        // before launch() returns: wait out what is left of 2.6 seconds from then.
        Thread.sleep(forTimeInterval:max(0,2.6-Date().timeIntervalSince(launched)))
        let shot = XCUIScreen.main.screenshot(), image = shot.image
        let ids = ["face.north","face.east","face.south","face.west","dpad.up","dpad.down","dpad.left","dpad.right","stick.left","stick.right","menu.select","menu.start","Controller options","lcd"]
        // The middle 3 x 3 pixels of a picture.
        func centre(_ image: UIImage) -> [UInt8] {
          let rgba = pixels(image), cg = image.cgImage!
          var colour = [UInt8]()
          for dy in -1...1 { for dx in -1...1 {
            let at = ((cg.height/2+dy)*cg.width+cg.width/2+dx)*4
            colour += rgba[at..<at+3]
          } }
          return colour
        }
        // Every control's frame from one snapshot of the app, and its middle from the one
        // screenshot drawn upright (its orientation metadata applied), instead of a query and a
        // screenshot per control.
        let tree = try UITree(app), window = try XCTUnwrap(tree.all(.window).first).frame
        let format = UIGraphicsImageRendererFormat(); format.scale = image.scale; format.opaque = true
        let upright = try XCTUnwrap(UIGraphicsImageRenderer(size:image.size,format:format).image { _ in image.draw(at:.zero) }.cgImage)
        // Pixels per point, the same across and down when the picture stands as the app does.
        let k = CGFloat(upright.width)/window.width
        XCTAssertEqual(CGFloat(upright.height)/window.height,k,accuracy:0.01,"The screenshot stands as the app does")
        func crop(_ frame: CGRect) throws -> UIImage {
          let box = CGRect(x:(frame.minX-window.minX)*k,y:(frame.minY-window.minY)*k,width:frame.width*k,height:frame.height*k).integral
          return UIImage(cgImage:try XCTUnwrap(upright.cropping(to:box),"\(frame)"))
        }
        var samples = [String:[UInt8]]()
        for id in ids {
          guard let control = tree.first(id) else { XCTFail(id); continue }
          samples[id] = centre(try crop(control.frame))
        }
        // The same middles as XCTest's own crops at two controls far apart, so the frames and
        // the upright screenshot agree (the held keys and the LCD do not move). Compared as the
        // average of each channel: the two crops may round their edges a pixel apart.
        func average(_ colour: [UInt8]) -> [Int] { (0..<3).map { c in stride(from:c,to:colour.count,by:3).map { Int(colour[$0]) }.reduce(0,+)/max(1,colour.count/3) } }
        for id in ["face.south","lcd"] {
          let own = average(centre(app.descendants(matching:.any).matching(identifier:id).firstMatch.screenshot().image)), ours = average(samples[id] ?? [])
          XCTAssertEqual(ours.count,3,id)
          XCTAssertLessThanOrEqual(zip(own,ours).map { abs($0-$1) }.max() ?? 255,24,"\(finish) \(id): the screenshot and the frames line up (\(own) against \(ours))")
        }
        controls.append(samples)
        if !hidden {
          let attachment = XCTAttachment(screenshot:shot); attachment.name = "Live \(finish), held controls"; attachment.lifetime = .keepAlways; add(attachment)
        }
        pictures.append(image); app.terminate()
      }
      XCTAssertEqual(pictures[0].size,pictures[1].size)
      XCTAssertNotEqual(pixels(pictures[0]),pixels(pictures[1]),"The effect must be visible on the body")
      for (name,colour) in controls[0] {
        XCTAssertEqual(colour,controls[1][name],"Live \(finish): \(name)")
      }
    }
  }
}
