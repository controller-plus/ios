import XCTest
@testable import ControllerPlus

/// Inner shadows paint their casting frame well off to the side and bring back only its shadow,
/// as Android does since 16d4d3e. Painted in place, the frame's own antialiased edge, under the
/// path's antialiased clip, left a one-pixel dark line just inside every inner-shadowed edge.
/// Each check paints the same picture both ways (`Paint.framesInPlace` is the old way): the line
/// must be gone, nothing may get darker, and well inside every shape the shadow must be exactly
/// where it was. A shadow's offset is in points, so the frame's move has to be converted for
/// each kind of context: image renderers of any scale, a part layer's own backing store, and a
/// view's `draw(_:)` (on screen, or drawn into an image of another scale).
final class InnerShadowTests: XCTestCase {
  override func tearDown() { Paint.framesInPlace = false; super.tearDown() }

  private struct Pixels {
    let w: Int, h: Int, bytes: [UInt8]
    init(_ image: UIImage) {
      let cg = image.cgImage!, width = cg.width, height = cg.height
      var data = [UInt8](repeating: 0, count: width * height * 4)
      data.withUnsafeMutableBytes { b in
        CGContext(data: b.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
      }
      w = width; h = height; bytes = data
    }
  }
  /// Pixels well inside the paths (more than `margin` pixels from every edge), at `scale` pixels
  /// per point of the paths' units.
  private func interior(_ paths: [CGPath], w: Int, h: Int, scale: CGFloat, margin: CGFloat = 2.5) -> [Bool] {
    func raster(_ draw: (CGContext) -> Void) -> [UInt8] {
      var out = [UInt8](repeating: 0, count: w * h)
      out.withUnsafeMutableBytes { b in
        let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); draw(c)
      }
      return out
    }
    let filled = raster { c in c.setFillColor(gray: 1, alpha: 1); for p in paths { c.addPath(p); c.fillPath() } }
    let band = raster { c in c.setStrokeColor(gray: 1, alpha: 1); c.setLineWidth(margin * 2 / scale); for p in paths { c.addPath(p); c.strokePath() } }
    return (0..<(w * h)).map { filled[$0] == 255 && band[$0] == 0 }
  }
  /// What moving the frame changed, from the old picture to the new one.
  private struct Change {
    /// Pixels the new picture paints darker than the old by more than `tolerance`.
    var darker = 0
    /// Pixels well inside a shape that changed by more than `tolerance`, and how many were compared.
    var inside = 0, compared = 0
    /// The most a pixel got lighter: the depth of the old line.
    var line = 0
    var summary: String { "darker \(darker), changed inside \(inside) of \(compared), old line \(line) levels" }
  }
  private func compare(_ old: Pixels, _ new: Pixels, interior: [Bool], tolerance: Int = 1) -> Change {
    XCTAssertEqual(old.w, new.w); XCTAssertEqual(old.h, new.h)
    var c = Change()
    for i in 0..<(old.w * old.h) {
      var darker = 0, lighter = 0
      for k in 0..<3 { let d = Int(new.bytes[i * 4 + k]) - Int(old.bytes[i * 4 + k]); darker = max(darker, -d); lighter = max(lighter, d) }
      if darker > tolerance { c.darker += 1 }
      c.line = max(c.line, lighter)
      if interior[i] { c.compared += 1; if max(darker, lighter) > tolerance { c.inside += 1 } }
    }
    return c
  }
  private func both(_ render: () -> UIImage) -> (old: Pixels, new: Pixels) {
    Paint.framesInPlace = true; let old = Pixels(render())
    Paint.framesInPlace = false; let new = Pixels(render())
    return (old, new)
  }

  // MARK: Shapes painted straight into images, at three scales and three painter transforms

  private let size = CGSize(width: 200, height: 140)
  /// A big circle, a rounded panel and a thin pill, as wells and rims are.
  private let shapes = [CGPath(ellipseIn: CGRect(x: 18, y: 18, width: 84, height: 84), transform: nil),
    CGPath(roundedRect: CGRect(x: 112, y: 14, width: 72, height: 96), cornerWidth: 14, cornerHeight: 14, transform: nil),
    CGPath(roundedRect: CGRect(x: 24, y: 114, width: 150, height: 12), cornerWidth: 6, cornerHeight: 6, transform: nil)]
  /// A well's shadow from above, the light from below, and a shadow with no colour at all.
  private let shadows: [(String, CGSize, CGFloat, UIColor)] = [("well", CGSize(width: 0, height: 5), 7, UIColor.black.withAlphaComponent(0.42)),
    ("lift", CGSize(width: 0, height: -3), 4, UIColor.white.withAlphaComponent(0.22)),
    // The D-pad's highlight: half a pixel at 1x and 3x, which Core Graphics rounds away from zero.
    ("tie", CGSize(width: 0.5, height: 2.5), 2.5, UIColor.white.withAlphaComponent(0.28)), ("clear", CGSize(width: -2, height: 3), 3, .clear)]
  private func paint(_ ctx: CGContext, units: CGFloat, shadow: (String, CGSize, CGFloat, UIColor)?) {
    ctx.scaleBy(x: units, y: units)
    for p in shapes {
      ctx.addPath(p); ctx.setFillColor(UIColor.hex("#d6d3cc").cgColor); ctx.fillPath()
      if let shadow { Paint.inner(ctx, p, offset: shadow.1, blur: shadow.2, color: shadow.3) }
    }
  }

  @MainActor func testShapesInImagesOfEveryScaleLoseTheLineAndKeepTheirShadow() {
    var report = [String]()
    for scale: CGFloat in [1, 2, 3] { for units: CGFloat in [1, 0.5, 1.37] {
      let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true; f.preferredRange = .standard
      let canvas = CGSize(width: size.width * units, height: size.height * units)
      func render(_ shadow: (String, CGSize, CGFloat, UIColor)?) -> UIImage {
        UIGraphicsImageRenderer(size: canvas, format: f).image { r in
          r.cgContext.setFillColor(UIColor.black.cgColor); r.cgContext.fill(CGRect(origin: .zero, size: canvas))
          Paint.begin(r.cgContext); paint(r.cgContext, units: units, shadow: shadow)
        }
      }
      let plain = Pixels(render(nil)), inside = interior(shapes, w: plain.w, h: plain.h, scale: scale * units)
      for shadow in shadows {
        let (old, new) = both { render(shadow) }
        let name = "\(Int(scale))x, units \(units), \(shadow.0)"
        if shadow.0 == "clear" {
          // A shadow with no colour changes nothing at all: no frame shows through the edge.
          let still = compare(plain, new, interior: inside)
          XCTAssertEqual(still.darker, 0, name + ": " + still.summary); XCTAssertEqual(still.line, 0, name + ": " + still.summary)
          let before = compare(plain, old, interior: inside)
          XCTAssertGreaterThanOrEqual(before.darker, 1, name + ": the old way showed its frame, " + before.summary)
          report.append(name + ": old frame darkened \(before.darker) edge pixels")
        } else {
          let c = compare(old, new, interior: inside)
          XCTAssertEqual(c.darker, 0, name + ": " + c.summary)
          XCTAssertEqual(c.inside, 0, name + ": the shadow moved, " + c.summary)
          XCTAssertGreaterThan(c.compared, 1000, name)
          report.append(name + ": " + c.summary)
        }
      }
    } }
    print("INNER_SHADOW images\n" + report.joined(separator: "\n"))
  }

  // MARK: Kept coverage (a highlight in the finish list repaints the controller)

  /// A kept shadow or grain paints what painting it afresh paints, within one level (8-bit
  /// rounding of the kept coverage), in images of every scale and painter transform and in a part
  /// layer's own backing store; painting it again works nothing out again. Painted over each
  /// other, each paint may add its level: four of them stay within two.
  @MainActor func testKeptShadowsAndGrainPaintWhatTheyAlwaysPainted() {
    var report = [String]()
    func picture(scale: CGFloat, units: CGFloat, keep: Bool, color: UIColor, only: String? = nil) -> Pixels {
      let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true; f.preferredRange = .standard
      let canvas = CGSize(width: size.width * units, height: size.height * units)
      return Pixels(UIGraphicsImageRenderer(size: canvas, format: f).image { r in
        let ctx = r.cgContext
        ctx.setFillColor(UIColor.black.cgColor); ctx.fill(CGRect(origin: .zero, size: canvas))
        Paint.begin(ctx); ctx.scaleBy(x: units, y: units)
        Paint.Kept.off = !keep; defer { Paint.Kept.off = false }
        for p in shapes {
          ctx.addPath(p); ctx.setFillColor(UIColor.hex("#d6d3cc").cgColor); ctx.fillPath()
          if only == nil || only == "grain" { Kit.grain(ctx, p, seed: 5, count: 400, alpha: 0.2) }
          for s in shadows where s.0 != "clear" && (only == nil || only == s.0) { Paint.inner(ctx, p, offset: s.1, blur: s.2, color: color, keep: true) }
        }
      })
    }
    for scale: CGFloat in [1, 2, 3] { for units: CGFloat in [1, 0.5, 1.37] { for color in [UIColor.black.withAlphaComponent(0.42), UIColor.hex("#7df9ff").withAlphaComponent(0.35)] {
      for only in ["grain", "well", "lift", "tie", nil] as [String?] {
        Paint.Kept.forget()
        let fresh = picture(scale: scale, units: units, keep: false, color: color, only: only)
        _ = picture(scale: scale, units: units, keep: true, color: .white, only: only)
        let made = Paint.Kept.made
        let kept = picture(scale: scale, units: units, keep: true, color: color, only: only)
        XCTAssertEqual(Paint.Kept.made, made, "A second paint works out no coverage")
        var worst = 0, changed = 0
        for i in 0..<(fresh.w * fresh.h) { for k in 0..<3 { let d = abs(Int(kept.bytes[i * 4 + k]) - Int(fresh.bytes[i * 4 + k])); worst = max(worst, d); if d > 0 { changed += 1 } } }
        let name = "\(Int(scale))x, units \(units), \(only ?? "all four")"
        XCTAssertLessThanOrEqual(worst, only == nil ? 2 : 1, name + ": kept paints \(worst) levels away from fresh")
        report.append(name + ": worst \(worst), channels off \(changed)")
      }
    } } }
    // A part layer's backing store: the same shadows through the layer's own transform.
    for contentsScale: CGFloat in [2, 3] {
      let part = PartLayer(); part.contentsScale = contentsScale
      part.frame = CGRect(x: 11.5, y: 7, width: size.width * 1.37, height: size.height * 1.37)
      part.mapping = CGAffineTransform(scaleX: 1.37, y: 1.37)
      func render(_ keep: Bool) -> Pixels {
        part.painter = { [unowned self] ctx in
          for p in shapes { ctx.addPath(p); ctx.setFillColor(UIColor.hex("#d6d3cc").cgColor); ctx.fillPath()
            Paint.inner(ctx, p, offset: shadows[0].1, blur: shadows[0].2, color: shadows[0].3, keep: keep) }
        }
        Paint.Kept.off = !keep; defer { Paint.Kept.off = false }
        part.setNeedsDisplay(); part.displayIfNeeded()
        let f = UIGraphicsImageRendererFormat(); f.scale = contentsScale; f.opaque = true; f.preferredRange = .standard
        return Pixels(UIGraphicsImageRenderer(size: part.bounds.size, format: f).image { r in
          r.cgContext.setFillColor(UIColor.black.cgColor); r.cgContext.fill(part.bounds); part.render(in: r.cgContext)
        })
      }
      Paint.Kept.forget()
      let fresh = render(false); _ = render(true); let kept = render(true)
      var worst = 0
      for i in 0..<(fresh.w * fresh.h) { for k in 0..<3 { worst = max(worst, abs(Int(kept.bytes[i * 4 + k]) - Int(fresh.bytes[i * 4 + k]))) } }
      XCTAssertLessThanOrEqual(worst, 1, "part layer \(Int(contentsScale))x: kept paints \(worst) levels away")
      report.append("part layer \(Int(contentsScale))x: worst \(worst)")
    }
    print("KEPT_COVERAGE\n" + report.joined(separator: "\n"))
  }

  // MARK: A part layer's own backing store

  @MainActor func testAPartLayerPaintedByCoreAnimationKeepsItsShadow() {
    for units: CGFloat in [1, 1.37] { for contentsScale: CGFloat in [2, 3] {
      let part = PartLayer(); part.contentsScale = contentsScale
      part.frame = CGRect(origin: .zero, size: CGSize(width: size.width * units, height: size.height * units))
      part.mapping = CGAffineTransform(scaleX: units, y: units)
      part.painter = { [unowned self] ctx in paint(ctx, units: 1, shadow: shadows[0]) }
      func render() -> UIImage {
        part.setNeedsDisplay(); part.displayIfNeeded()
        let f = UIGraphicsImageRendererFormat(); f.scale = contentsScale; f.opaque = true; f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: part.bounds.size, format: f).image { r in
          r.cgContext.setFillColor(UIColor.black.cgColor); r.cgContext.fill(part.bounds); part.render(in: r.cgContext)
        }
      }
      let (old, new) = both(render)
      let c = compare(old, new, interior: interior(shapes, w: new.w, h: new.h, scale: contentsScale * units))
      let name = "part layer \(Int(contentsScale))x, units \(units)"
      XCTAssertEqual(c.darker, 0, name + ": " + c.summary); XCTAssertEqual(c.inside, 0, name + ": the shadow moved, " + c.summary)
      XCTAssertGreaterThan(c.line, 0, name + ": the old line was there to remove, " + c.summary)
      print("INNER_SHADOW " + name + ": " + c.summary)
    } }
  }

  // MARK: A view's own drawing, into images of other scales

  @MainActor func testTheRemoteGlassDrawnAtAnyScaleKeepsItsShadow() {
    let glass = RemoteMotionGlass(frame: CGRect(x: 0, y: 0, width: 280, height: 200))
    let rim = UIBezierPath(roundedRect: glass.bounds.insetBy(dx: 7, dy: 7), cornerRadius: 7).cgPath
    for scale: CGFloat in [1, 2, 3] {
      let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true; f.preferredRange = .standard
      // A view drawn straight into an image: its draw takes the image's own scale.
      Paint.base = 7
      let (old, new) = both { UIGraphicsImageRenderer(size: glass.bounds.size, format: f).image { _ in glass.draw(glass.bounds) } }
      let c = compare(old, new, interior: interior([rim], w: new.w, h: new.h, scale: scale))
      XCTAssertEqual(c.darker, 0, "glass \(Int(scale))x: " + c.summary); XCTAssertEqual(c.inside, 0, "glass \(Int(scale))x, the shadow moved: " + c.summary)
      XCTAssertGreaterThan(c.line, 0, "glass \(Int(scale))x: " + c.summary)
      print("INNER_SHADOW glass \(Int(scale))x: " + c.summary)
    }
  }

  // MARK: The whole controller

  /// Changed pixels (by more than `tolerance`) whose whole 5 x 5 neighbourhood changed too: a
  /// line along an edge is at most a few pixels thick, a shadow that moved or went missing is not.
  private func thick(_ old: Pixels, _ new: Pixels, tolerance: Int) -> Int {
    let w = old.w, h = old.h
    let changed = (0..<(w * h)).map { i in (0..<3).contains { k in abs(Int(new.bytes[i * 4 + k]) - Int(old.bytes[i * 4 + k])) > tolerance } }
    var count = 0
    for y in 2..<(h - 2) { for x in 2..<(w - 2) where changed[y * w + x] {
      if (-2...2).allSatisfy({ dy in (-2...2).allSatisfy { dx in changed[(y + dy) * w + x + dx] } }) { count += 1 }
    } }
    return count
  }

  @MainActor func testTheControllerLosesOnlyTheLine() {
    var deepest = 0
    for finish in ["classic", "snow", "crystal", "graphite"] { for complete in [true, false] {
      let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
      p.animation = false; p.completeControls = complete; p.skinName = finish; p.layoutIfNeeded()
      let scale = UIScreen.main.scale
      func render() -> UIImage {
        // Every part repaints into its own backing store at the screen's scale, as on screen
        // (the shell kept for see-through wells is painted again too).
        p.shell = nil
        func display(_ layer: CALayer) { if layer is PartLayer { layer.setNeedsDisplay() }; layer.displayIfNeeded(); for child in layer.sublayers ?? [] { display(child) } }
        display(p.layer)
        let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true; f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: p.bounds.size, format: f).image { r in
          r.cgContext.setFillColor(UIColor.black.cgColor); r.cgContext.fill(p.bounds); p.layer.render(in: r.cgContext)
        }
      }
      let (old, new) = both(render)
      // SHADOW_OUT names a host folder for the before and after pictures.
      if let out = ProcessInfo.processInfo.environment["SHADOW_OUT"] {
        let tag = out + "/inner-shadow-\(finish)-\(complete ? "two-sticks" : "dpad")"
        Paint.framesInPlace = true; try? render().pngData()?.write(to: URL(fileURLWithPath: tag + "-before.png"))
        Paint.framesInPlace = false; try? render().pngData()?.write(to: URL(fileURLWithPath: tag + "-after.png"))
      }
      let c = compare(old, new, interior: [Bool](repeating: false, count: new.w * new.h), tolerance: 2)
      let deep = thick(old, new, tolerance: 2)
      let name = "\(finish) \(complete ? "two sticks" : "D-pad")"
      XCTAssertEqual(c.darker, 0, name + ": " + c.summary)
      XCTAssertEqual(deep, 0, name + ": a shadow moved or went missing (\(deep) pixels deep inside a change)")
      deepest = max(deepest, c.line)
      print("INNER_SHADOW controller " + name + ": " + c.summary + ", deep changes \(deep)")
    } }
    XCTAssertGreaterThanOrEqual(deepest, 12, "The old line was deep enough to see")
  }
}
