import UIKit
import XCTest
@testable import ControllerPlus

/// The body glow against the contract (qa/body-glow/CONTRACT.md), measured the way the SDK's
/// testing/body-glow.mjs measures it: on pictures of the real views, with every distance taken by
/// the test itself from a mask of the body's own paths. Nothing here calls the code that paints
/// the glow, except the tests that check the layer is made once per layout.
final class BodyGlowTests: XCTestCase {
  @MainActor private func layers(_ root: CALayer) -> [CALayer] { [root] + (root.sublayers ?? []).flatMap(layers) }

  // MARK: Pictures

  /// The view on the black screen at `scale` pixels per point, as RGBA bytes from the top row.
  @MainActor static func picture(_ view: UIView, scale: CGFloat, hiding hidden: CALayer? = nil) -> [UInt8] {
    view.layoutIfNeeded()
    for l in [view.layer] + Self.all(view.layer) where l is PartLayer || l is BodyGlowLayer { l.contentsScale = scale; l.setNeedsDisplay(); l.displayIfNeeded() }
    hidden?.isHidden = true; defer { hidden?.isHidden = false }
    let w = Int((view.bounds.width * scale).rounded()), h = Int((view.bounds.height * scale).rounded())
    var out = [UInt8](repeating: 0, count: w * h * 4)
    out.withUnsafeMutableBytes { b in
      let ctx = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: scale, y: -scale)
      ctx.setFillColor(UIColor.black.cgColor); ctx.fill(view.bounds)
      UIGraphicsPushContext(ctx); view.layer.render(in: ctx); UIGraphicsPopContext()
    }
    return out
  }
  @MainActor static func all(_ root: CALayer) -> [CALayer] { (root.sublayers ?? []).flatMap { [$0] + all($0) } }

  // MARK: Geometry (the SDK's glowGeometry)

  /// Exact Euclidean distance (pixels) from every pixel to the nearest covered one, and which
  /// pixel that is (Felzenszwalb and Huttenlocher).
  static func distanceField(_ covered: [UInt8], _ width: Int, _ height: Int) -> (distance: [Float], nearest: [Int32]) {
    let inf: Float = 1e12, size = width * height
    var column = [Float](repeating: 0, count: size), nearestY = [Int32](repeating: -1, count: size)
    var distance = [Float](repeating: .infinity, count: size), nearest = [Int32](repeating: -1, count: size)
    covered.withUnsafeBufferPointer { cov in column.withUnsafeMutableBufferPointer { col in nearestY.withUnsafeMutableBufferPointer { ny in
      distance.withUnsafeMutableBufferPointer { dist in nearest.withUnsafeMutableBufferPointer { near in
        for x in 0..<width {
          var last = -1
          for y in 0..<height { let i = y * width + x; if cov[i] != 0 { last = y }; ny[i] = Int32(last); col[i] = last < 0 ? inf : Float((y - last) * (y - last)) }
          last = -1
          for y in stride(from: height - 1, through: 0, by: -1) { let i = y * width + x; if cov[i] != 0 { last = y }
            if last >= 0 && Float((last - y) * (last - y)) < col[i] { col[i] = Float((last - y) * (last - y)); ny[i] = Int32(last) } }
        }
        var hull = [Int](repeating: 0, count: width), from = [Float](repeating: 0, count: width + 1)
        for y in 0..<height {
          let row = y * width; var k = -1
          for x in 0..<width {
            let f = col[row + x]; if f >= inf { continue }
            var start = -Float.infinity
            while k >= 0 { let p = hull[k]; start = (f + Float(x * x) - col[row + p] - Float(p * p)) / Float(2 * (x - p)); if start <= from[k] { k -= 1 } else { break } }
            if k < 0 { start = -.infinity }
            k += 1; hull[k] = x; from[k] = start; from[k + 1] = .infinity
          }
          if k < 0 { continue }
          var j = 0
          for x in 0..<width {
            while from[j + 1] < Float(x) { j += 1 }
            let p = hull[j]; dist[row + x] = (Float((x - p) * (x - p)) + col[row + p]).squareRoot(); near[row + x] = ny[row + p] * Int32(width) + Int32(p)
          }
        }
      } }
    } } }
    return (distance, nearest)
  }

  /// Coverage of `paths` (pixel space), one byte per pixel; `grow` fattens them (pixels).
  static func mask(_ paths: [CGPath], _ width: Int, _ height: Int, grow: CGFloat = 0) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: width * height)
    out.withUnsafeMutableBytes { b in
      let ctx = CGContext(data: b.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
      ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
      ctx.setFillColor(gray: 1, alpha: 1); ctx.setStrokeColor(gray: 1, alpha: 1); ctx.setLineJoin(.round)
      for path in paths { ctx.addPath(path); ctx.fillPath(using: .evenOdd); if grow > 0 { ctx.addPath(path); ctx.setLineWidth(grow * 2); ctx.strokePath() } }
    }
    return out
  }

  /// Everything about one layout that does not depend on the finish.
  struct Geometry {
    let width: Int, height: Int, unit: Float
    /// Per pixel: glow points outside the silhouette, or -1 inside it (and on ignored fittings).
    var points: [Float]
    /// One pixel clear of the body's antialiased edge.
    var clear: [Bool]
    var outside: [Int] = [], inside: [Int] = []
    /// Covered by the silhouette (solid or see-through), for the "inside the body" checks.
    var body: [UInt8]
    /// The contract's falloff at each clear glow pixel (BodyGlow.alpha of its distance), worked
    /// out once per shape instead of once per pixel of every finish.
    var alpha: [Double] = []
  }
  static let edgeDepths: [Float] = [2, 4, 6]
  static func geometry(width: Int, height: Int, silhouette: [CGPath], unit: CGFloat, bodies: [CGPath]? = nil, ignore: [CGPath] = []) -> Geometry {
    let size = width * height, coverage = mask(silhouette, width, height)
    let covered = coverage.map { $0 >= 128 ? UInt8(1) : 0 }
    let (distance, nearest) = distanceField(covered, width, height)
    let skip = ignore.isEmpty ? nil : mask(ignore, width, height, grow: 6 * unit)
    let body = mask(bodies ?? silhouette, width, height)
    var g = Geometry(width: width, height: height, unit: Float(unit), points: [Float](repeating: -1, count: size), clear: [Bool](repeating: false, count: size), body: coverage)
    g.alpha = [Double](repeating: 0, count: size)
    for y in 0..<height { for x in 0..<width {
      let i = y * width + x, n = Int(nearest[i])
      if covered[i] != 0 || (skip?[i] ?? 0) != 0 || n < 0 { continue }
      let edge = Float(coverage[n]) / 255 - 0.5
      let d = max(0, distance[i] - edge) / Float(unit)
      g.points[i] = d; g.clear[i] = distance[i] >= 2
      if g.clear[i] { g.alpha[i] = Double(BodyGlow.alpha(CGFloat(d))) }
      if d >= 1.5 && d < 2.5 {
        let nx = n % width, ny = n / width, length = max(distance[i], 1)
        var within = [Int]()
        for depth in edgeDepths {
          let ix = Int((Float(nx) + Float(x - nx) / length * (edge - depth * Float(unit))).rounded()), iy = Int((Float(ny) + Float(y - ny) / length * (edge - depth * Float(unit))).rounded())
          if ix >= 0, iy >= 0, ix < width, iy < height, body[iy * width + ix] == 255 { within.append(iy * width + ix) }
        }
        if let first = within.first { g.outside.append(i); while within.count < edgeDepths.count { within.append(first) }; g.inside += within }
      }
    } }
    return g
  }

  // MARK: Measuring (the SDK's measureGlow)

  struct Measure: CustomStringConvertible {
    var near = 255.0, far = 0.0, profileWorst = 0.0, profileMean = 0.0, step = 0.0
    var stepAt: (Int, Int, Double, [UInt8]) = (0, 0, 0, [])
    var outlineSamples = 0, low = 0, lowShare = 0.0, lowest = 255, longestLow = 0.0
    var description: String { String(format: "8pt %.1f, 60pt %.1f, profile worst %.1f mean %.2f, step %.2f, outline low %.1f%% (lowest %d, longest %.0f pt)", near, far, profileWorst, profileMean, step, lowShare * 100, lowest, longestLow) }
  }
  static func luminance(_ p: [UInt8], _ i: Int) -> Double { 0.2126 * Double(p[i * 4]) + 0.7152 * Double(p[i * 4 + 1]) + 0.0722 * Double(p[i * 4 + 2]) }
  static func measure(_ g: Geometry, _ data: [UInt8], color: [Double]) -> Measure {
    var m = Measure(), sum = 0.0, count = 0
    let w = g.width, size = g.width * g.height
    let c0 = color[0], c1 = color[1], c2 = color[2]
    data.withUnsafeBufferPointer { px in g.points.withUnsafeBufferPointer { points in g.clear.withUnsafeBufferPointer { clear in g.alpha.withUnsafeBufferPointer { alpha in
      // Each pixel's luminance once (the same sum, in the same order, as before).
      var lums = [Double](repeating: 0, count: size)
      lums.withUnsafeMutableBufferPointer { out in for i in 0..<size { out[i] = 0.2126 * Double(px[i * 4]) + 0.7152 * Double(px[i * 4 + 1]) + 0.0722 * Double(px[i * 4 + 2]) } }
      lums.withUnsafeBufferPointer { lum in
      for i in 0..<size {
        let d = points[i]; if d < 0 { continue }
        let l = lum[i]
        if d >= 7.5 && d <= 8.5 { m.near = min(m.near, l) }
        if d >= 60 { m.far = max(m.far, l) }
        if !clear[i] { continue }
        let a = alpha[i]
        let error = max(abs(Double(px[i * 4]) - c0 * a), abs(Double(px[i * 4 + 1]) - c1 * a), abs(Double(px[i * 4 + 2]) - c2 * a))
        sum += error; count += 1; m.profileWorst = max(m.profileWorst, error)
        if i % w + 1 < w, clear[i + 1], points[i + 1] >= 0, abs(lum[i + 1] - l) > m.step { m.step = abs(lum[i + 1] - l); m.stepAt = (i % w, i / w, Double(d), [px[i * 4], px[i * 4 + 1], px[i * 4 + 2], px[i * 4 + 4], px[i * 4 + 5], px[i * 4 + 6]]) }
        if i + w < size, clear[i + w], points[i + w] >= 0, abs(lum[i + w] - l) > m.step { m.step = abs(lum[i + w] - l); m.stepAt = (i % w, i / w, Double(d), [px[i * 4], px[i * 4 + 1], px[i * 4 + 2], px[(i + w) * 4], px[(i + w) * 4 + 1], px[(i + w) * 4 + 2]]) }
      }
      }
    } } } }
    m.profileMean = count > 0 ? sum / Double(count) : 0
    var low = [Bool](repeating: false, count: size)
    m.outlineSamples = g.outside.count
    for (k, o) in g.outside.enumerated() {
      var difference = 0
      for j in 0..<edgeDepths.count { let q = g.inside[k * edgeDepths.count + j]; for c in 0..<3 { difference = max(difference, abs(Int(data[q * 4 + c]) - Int(data[o * 4 + c]))) } }
      m.lowest = min(m.lowest, difference)
      if difference < 12 { m.low += 1; low[o] = true }
    }
    m.lowShare = g.outside.isEmpty ? 0 : Double(m.low) / Double(g.outside.count)
    let reach = max(1, Int((g.unit / 2).rounded(.up)))
    for o in g.outside where low[o] {
      var area = 0, stack = [o]; low[o] = false
      while let i = stack.popLast() {
        area += 1; let x = i % w, y = i / w
        for dy in -reach...reach { for dx in -reach...reach {
          let xx = x + dx, yy = y + dy; if xx < 0 || yy < 0 || xx >= w || yy >= g.height { continue }
          let j = yy * w + xx; if low[j] { low[j] = false; stack.append(j) }
        } }
      }
      m.longestLow = max(m.longestLow, Double(area) / Double(g.unit * g.unit))
    }
    return m
  }
}

// MARK: The checks

extension BodyGlowTests {
  static let pads = ["classic","two-buttons","stick","full-inner","full-top","full-off","console"] + ["dpad","stick"].flatMap { move in (1...4).map { "compact-\(move)-\($0)" } }
  static let shapes = pads.map { "pad:" + $0 } + ["wheel", "flight", "remote-right", "remote-left"]
  /// One shape in one finish, laid out at a phone's landscape size (the Remote upright).
  @MainActor static func view(_ name: String, _ theme: PadTheme) -> UIView {
    if name.hasPrefix("pad:") {
      let layout = String(name.dropFirst(4)), p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
      p.look = theme.id == "mix" ? p.look : .matched(theme.id)
      PadLayout.Triggers.saved = layout == "full-top" ? .stacked : layout == "full-off" ? .off : .inner
      p.completeControls = layout.hasPrefix("full"); p.console = layout == "console"; p.twoButtons = layout == "two-buttons"; p.analog = layout == "stick"
      if layout.hasPrefix("compact") {
        let bits = layout.split(separator: "-")
        p.compact = CompactPad(move: String(bits[1]), labels: Dictionary(uniqueKeysWithValues: CompactPad.faceIDs.prefix(Int(bits[2])!).map { ($0, "GO") }), start: true)
      }
      p.animation = false; p.refreshLayout(); p.layoutIfNeeded()
      return p
    }
    if name == "wheel" { let v = WheelView(frame: CGRect(x: 0, y: 0, width: 874, height: 402)); v.theme = theme; v.effects = false; v.layoutIfNeeded(); return v }
    if name == "flight" { let v = FlightView(frame: CGRect(x: 0, y: 0, width: 874, height: 402)); v.theme = theme; v.effects = false; v.layoutIfNeeded(); return v }
    let r = RemoteView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)); r.testSafeAreaInsets = .zero; r.theme = theme; r.effects = false
    r.configure(view: ["hand": name.hasSuffix("left") ? "left" : "right", "stick": true]); r.layoutIfNeeded()
    return r
  }
  @MainActor static func glow(_ v: UIView) -> BodyGlowLayer {
    if let p = v as? ControllerPad { return p.glow }
    if let s = v as? DrawnSurface { return s.glow }
    return (v as! RemoteView).glow
  }
  /// The shape's geometry at `scale` pixels per point: the silhouette the glow layer follows,
  /// the bodies whose plastic is compared with the glow, and the fittings standing on the glow.
  @MainActor static func geometry(_ v: UIView, scale: CGFloat) -> Geometry {
    let g = glow(v)
    var px = CGAffineTransform(scaleX: scale, y: scale)
    let silhouette = g.silhouette.compactMap { $0.copy(using: &px) }
    var bodies: [CGPath]? = nil, ignore: [CGPath] = []
    if let s = v as? DrawnSurface {
      var m = s.mapping.concatenating(px)
      bodies = s.glowBodies.compactMap { $0.copy(using: &m) }
      ignore = s.standingOnGlow.compactMap { $0.copy(using: &m) }
    }
    return BodyGlowTests.geometry(width: Int((v.bounds.width * scale).rounded()), height: Int((v.bounds.height * scale).rounded()), silhouette: silhouette, unit: g.unit * scale, bodies: bodies, ignore: ignore)
  }
  /// Everything `geometry(_:scale:)` reads from a view. Views with equal outlines share one
  /// geometry: a finish changes the paint, not the silhouette, so a matrix makes each shape's
  /// geometry once and checks it again on every view it reuses it for.
  struct Outline: Equatable {
    var silhouette: [CGPath], unit: CGFloat, size: CGSize
    var mapping = CGAffineTransform.identity, bodies: [CGPath] = [], ignore: [CGPath] = []
  }
  @MainActor static func outline(_ v: UIView) -> Outline {
    let g = glow(v)
    var o = Outline(silhouette: g.silhouette, unit: g.unit, size: v.bounds.size)
    if let s = v as? DrawnSurface { o.mapping = s.mapping; o.bodies = s.glowBodies; o.ignore = s.standingOnGlow }
    return o
  }
  static func rgb(_ c: UIColor) -> [Double] { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: &a); return [Double(r * 255), Double(g * 255), Double(b * 255)] }
  /// The finishes on the shapes at `scale`: every shape in `each` finishes spread over the list
  /// and every finish on at least one shape (TestMatrix; FULL_MATRIX=1 paints every pair).
  /// `finishes` narrows it.
  /// The four dark v2 looks whose camo patches or shadowed metal met the glow's grey (Urban Camo,
  /// Gunmetal, Night Camo, Black & Gold) now have the light rim (LookColour): every look must stand
  /// apart, with no exceptions.
  @MainActor func matrix(scale: CGFloat, finishes: [PadTheme] = PadTheme.all, each: Int, tag: String) {
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    var failures = [String](), cases = 0, worst = Measure(), worstProfile = ""
    worst.near = 255; worst.lowest = 255
    var geometry: (key: Outline, geometry: Geometry)?
    for (name, theme) in TestMatrix.pairs(Self.shapes, finishes, each: each) {
      autoreleasepool {
        let v = Self.view(name, theme)
        // The silhouette is the shape's, whatever the finish: one geometry per shape, reused only
        // while the silhouette stands where it stood.
        let key = Self.outline(v)
        if geometry?.key != key { geometry = (key, Self.geometry(v, scale: scale)) }
        let m = Self.measure(geometry!.geometry, Self.picture(v, scale: scale), color: Self.rgb(BodyGlow.color(theme)))
        cases += 1
        worst.near = min(worst.near, m.near); worst.far = max(worst.far, m.far); worst.step = max(worst.step, m.step)
        if m.profileWorst > worst.profileWorst { worst.profileWorst = m.profileWorst; worstProfile = "\(theme.id)/\(name)" }
        worst.lowShare = max(worst.lowShare, m.lowShare); worst.longestLow = max(worst.longestLow, m.longestLow); worst.lowest = min(worst.lowest, m.lowest)
        var why = [String]()
        if m.near < 30 { why.append(String(format: "8 points %.1f", m.near)) }
        if m.far >= 6 { why.append(String(format: "60 points %.1f", m.far)) }
        if m.profileWorst > 4 { why.append(String(format: "profile %.1f", m.profileWorst)) }
        if m.lowShare > 0.08 || m.longestLow > 48 {
          why.append(String(format: "body against glow %.1f%%, %.0f points", m.lowShare * 100, m.longestLow))
        }
        // At most 2 levels between neighbouring pixels (a change of 2 on every channel is 2.0000000000000004).
        if m.step > 2.001 { why.append(String(format: "step %.2f at %d,%d %.1f points out %@", m.step, m.stepAt.0, m.stepAt.1, m.stepAt.2, m.stepAt.3.map(String.init).joined(separator: " "))) }
        if !why.isEmpty { failures.append("\(theme.id)/\(name): " + why.joined(separator: ", ")) }
      }
    }
    print("GLOW_\(tag) \(cases) cases at \(Int(scale))x: least 8-point luminance \(String(format: "%.1f", worst.near)), most 60-point \(String(format: "%.1f", worst.far)), largest step \(String(format: "%.2f", worst.step)), worst profile \(String(format: "%.1f", worst.profileWorst)) (\(worstProfile)), body against glow: most \(String(format: "%.1f", worst.lowShare * 100))% of an outline, longest \(String(format: "%.0f", worst.longestLow)) points; \(failures.count) failures")
    // The whole contract, every case (PH-03).
    XCTAssertTrue(failures.isEmpty, failures.prefix(80).joined(separator: "\n"))
  }

  @MainActor func testEveryFinishOnEveryShapeAtTwoPixelsPerPoint() throws {
    // GLOW_FINISHES narrows the run (a quick check of the falloff on a few finishes).
    let only = ProcessInfo.processInfo.environment["GLOW_FINISHES"]?.split(separator: ",").map { PadTheme.named(String($0)) }
    matrix(scale: 2, finishes: only ?? PadTheme.all, each: 4, tag: "2X")
  }
  /// Which glow shift separates a finish's body from its glow (GLOW_EXPLORE lists the finishes):
  /// the body-against-glow measure for each candidate shift on every shape at 2x.
  @MainActor func testExploreGlowShifts() throws {
    guard let list = ProcessInfo.processInfo.environment["GLOW_EXPLORE"] else { throw XCTSkip("GLOW_EXPLORE is not set") }
    let saved = (BodyGlow.shifts, PadLayout.Triggers.saved); defer { BodyGlow.shifts = saved.0; PadLayout.Triggers.saved = saved.1 }
    // GLOW_EXPLORE_SCALE measures at another density (3 for three device pixels per point).
    let scale = CGFloat(Double(ProcessInfo.processInfo.environment["GLOW_EXPLORE_SCALE"] ?? "2") ?? 2)
    for finish in list.split(separator: ",").map(String.init) {
      var geometries = [String: Geometry](), lines = [String]()
      // GLOW_EXPLORE_SHIFTS narrows or refines the candidates (comma-separated levels).
      let candidates = ProcessInfo.processInfo.environment["GLOW_EXPLORE_SHIFTS"].map { $0.split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) } }
      for shift in candidates ?? [0, -5, -8, -10, -12, -15, -20, 5, 8, 10, 15, 20] {
        BodyGlow.shifts[finish] = shift
        var share = 0.0, longest = 0.0, worst = ""
        for name in Self.shapes { autoreleasepool {
          let v = Self.view(name, .named(finish))
          let g = geometries[name] ?? Self.geometry(v, scale: scale); geometries[name] = g
          let m = Self.measure(g, Self.picture(v, scale: scale), color: Self.rgb(BodyGlow.color(.named(finish))))
          if m.lowShare > share || m.longestLow > longest { worst = name }
          share = max(share, m.lowShare); longest = max(longest, m.longestLow)
        } }
        lines.append(String(format: "%+.0f: %.1f%%, %.0f points (%@)%@", shift, share * 100, longest, worst, share <= 0.08 && longest <= 48 ? " passes" : ""))
      }
      print("GLOW_EXPLORE \(finish) at \(Int(scale))x: " + lines.joined(separator: "; "))
    }
  }
  /// Body colours of the player's own, sampled where they come nearest the glow's grey (the SDK's
  /// RGB_BODIES), on Classic, Camo, Pixel Camo and Gunmetal: each on Classic's pad and on two more
  /// shapes in turn, so every shape sees dark, grey and light bodies. One grey also Matte.
  static let rgbBodies = ["#26262b", "#2f2f36", "#3b3b44", "#44444e", "#4f4f58", "#5a5a5a", "#1c2c42", "#2e3324", "#3a1f2a", "#6c6c78", "#101010", "#d6d3cd"]
  @MainActor func testOwnBodyColoursNearTheGlowStandApart() {
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    var failures = [String](), cases = 0, longest = 0.0, share = 0.0, turn = 0
    var geometries = [String: Geometry]()
    for id in ["classic", "camo", "pixel-camo", "gunmetal"] {
      for body in Self.rgbBodies {
        for surface in body == "#3b3b44" ? ["glossy", "matte"] : ["glossy"] {
          var look = ControllerLook.matched(id); look.colours = body + ",,,"; look.surface = surface
          let others = Self.shapes.filter { $0 != "pad:classic" }
          for name in ["pad:classic", others[turn % others.count], others[(turn + 5) % others.count]] { autoreleasepool {
            let v = Self.ownView(name, look)
            let g = geometries[name] ?? Self.geometry(v, scale: 2); geometries[name] = g
            let m = Self.measure(g, Self.picture(v, scale: 2), color: Self.rgb(BodyGlow.color(look.theme)))
            cases += 1; longest = max(longest, m.longestLow); share = max(share, m.lowShare)
            if m.lowShare > 0.08 || m.longestLow > 48 || m.near < 30 || m.far >= 6 || m.step > 2.001 {
              failures.append(String(format: "%@ body %@%@ on %@: against glow %.1f%%, %.0f points; 8 points %.1f; step %.2f", id, body, surface == "matte" ? " matte" : "", name, m.lowShare * 100, m.longestLow, m.near, m.step))
            }
          } }
          turn += 1
        }
      }
    }
    print("GLOW_RGB \(cases) cases at 2x: longest crossing \(String(format: "%.0f", longest)) points, largest share \(String(format: "%.1f", share * 100))%")
    XCTAssertTrue(failures.isEmpty, failures.prefix(80).joined(separator: "\n"))
  }
  /// A shape in a look of the player's own (colours, surface), as `view` lays out a finish.
  @MainActor static func ownView(_ name: String, _ look: ControllerLook) -> UIView {
    let v = view(name, look.theme)
    if let p = v as? ControllerPad { p.look = look; p.layoutIfNeeded() }
    return v
  }
  @MainActor func testDarkLightAndClearFinishesAtThreePixelsPerPoint() {
    matrix(scale: 3, finishes: ["arcade", "carbon", "graphite", "neon", "classic", "snow", "slate", "smoke", "crystal", "midnight-six"].map { PadTheme.named($0) }, each: 2, tag: "3X")
  }
  func testFalloffIsTheContractsTable() {
    for (d, a) in [(0.0, 0.900), (2, 0.838), (4, 0.775), (8, 0.651), (12, 0.526), (17, 0.371), (23.8, 0.159), (26, 0.098), (28, 0.055), (30, 0.024), (32, 0.006), (34, 0), (60, 0)] {
      XCTAssertEqual(Double(BodyGlow.alpha(CGFloat(d))), a, accuracy: 0.0006, "\(d) points out")
    }
    XCTAssertEqual(BodyGlow.color(.classic).lookHex, "#41414c")
    XCTAssertEqual(BodyGlow.color(.named("slate")).lookHex, "#393944", "-8 on this painter (the browser's -5 leaves its edge in the glow's grey)")
    XCTAssertEqual(BodyGlow.color(.named("smoke")).lookHex, "#464651")
    XCTAssertEqual(BodyGlow.color(.named("graphite")).lookHex, "#474752", "Graphite's pods' top edges are the plain glow's grey")
    XCTAssertEqual(BodyGlow.color(.named("midnight-six")).lookHex, "#494954")
    XCTAssertEqual(BodyGlow.color(.named("crystal")).lookHex, "#4b4b56", "See-through Crystal over black is the plain glow's grey")
    XCTAssertEqual(BodyGlow.color(.named("carbon")).lookHex, "#454550")
    XCTAssertEqual(BodyGlow.color(ControllerLook(body: "slate", buttons: "cherry", screen: "amber", effect: "none").theme).lookHex, "#393944", "Keyed by the body")
  }
  /// Holding the shoulders changes no pixel of the screen around the pad, and the strip a held
  /// flap leaves behind it is lit, on solid and see-through plastic.
  @MainActor func testHeldShouldersLeaveTheScreenAroundThePadAlone() {
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    var failures = [String]()
    // Each layout in two of the finishes, every finish (solid and see-through) on a layout; the
    // geometry is the layout's, whatever the finish (FULL_MATRIX=1 paints every pair).
    var geometry: (key: Outline, geometry: Geometry)?
    for (layout, finish) in TestMatrix.pairs(["full-top", "full-inner", "classic"], ["classic", "arcade", "crystal", "smoke"], each: 2) { autoreleasepool {
      let p = Self.view("pad:" + layout, .named(finish)) as! ControllerPad, scale: CGFloat = 2
      let key = Self.outline(p)
      if geometry?.key != key { geometry = (key, Self.geometry(p, scale: scale)) }
      let g = geometry!.geometry, idle = Self.picture(p, scale: scale)
      p.showPressed([4, 5, 6, 7]); let held = Self.picture(p, scale: scale)
      var changed = 0
      // The screen around the pad: one pixel clear of the outline's antialiased edge (a flap's
      // edge pixels are partly flap at rest, and the flap moves).
      for i in 0..<(g.width * g.height) where g.points[i] >= 0 && g.clear[i] && (0..<3).contains(where: { idle[i * 4 + $0] != held[i * 4 + $0] }) { changed += 1 }
      // The strip: what a bumper covered at rest and no longer covers, away from the shell.
      var m = CGAffineTransform(scaleX: p.drawnRect.width / p.layout.size.width * scale, y: p.drawnRect.width / p.layout.size.width * scale)
      // The rearmost flap: with nothing behind it, the strip it leaves is the screen.
      let flap = (p.layout.triggers && p.layout.triggerStyle == .stacked ? p.layout.topTriggerPath(left: true) : p.layout.bumperPath(left: true)).copy(using: &m)!
      var down = CGAffineTransform(translationX: 0, y: 3 * p.drawnRect.width / p.layout.size.width * scale)
      let rest = Self.mask([flap], g.width, g.height), moved = Self.mask([flap.copy(using: &down)!], g.width, g.height), shell = Self.mask([p.layout.bodyPath().copy(using: &m)!], g.width, g.height)
      var dark = 255.0, strip = 0
      for i in 0..<(g.width * g.height) where rest[i] == 255 && moved[i] == 0 && shell[i] == 0 { strip += 1; dark = min(dark, Self.luminance(held, i)) }
      if changed > 0 || strip == 0 || dark < 30 {
        failures.append("\(finish)/\(layout): \(changed) screen pixels changed, strip of \(strip) pixels, darkest \(dark)")
        if failures.count == 1, let out = ProcessInfo.processInfo.environment["POLISH_OUT"] {
          try? FileManager.default.createDirectory(at: URL(fileURLWithPath: out), withIntermediateDirectories: true)
          var diff = [UInt8](repeating: 255, count: g.width * g.height * 4)
          for i in 0..<(g.width * g.height) { let c: UInt8 = g.points[i] >= 0 && g.clear[i] && (0..<3).contains(where: { idle[i * 4 + $0] != held[i * 4 + $0] }) ? 255 : 0; diff[i * 4] = c; diff[i * 4 + 1] = held[i * 4 + 1] / 2; diff[i * 4 + 2] = held[i * 4 + 2] / 2 }
          let image = CGImage(width: g.width, height: g.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: g.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(diff) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
          try? UIImage(cgImage: image).pngData()?.write(to: URL(fileURLWithPath: out).appendingPathComponent("shoulders-diff-\(finish)-\(layout).png"))
        }
      }
    } }
    print("GLOW_SHOULDERS \(failures.count) failures")
    XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
  }
  /// The pixels fully inside a shape's plastic, 255 each.
  @MainActor static func inside(_ v: UIView, scale: CGFloat) -> [UInt8] {
    let g = glow(v), w = Int((v.bounds.width * scale).rounded()), h = Int((v.bounds.height * scale).rounded())
    var px = CGAffineTransform(scaleX: scale, y: scale)
    // Inside the body: the silhouette's own plastic (the wheel's ring is the rim's outline, but
    // under its flat the screen shows), fully covered pixels only.
    var plastic: [CGPath] = g.silhouette.compactMap { $0.copy(using: &px) }
    if let s = v as? DrawnSurface { var m = s.mapping.concatenating(px); plastic = s.glowBodies.compactMap { $0.copy(using: &m) } }
    // Fully covered pixels, one pixel clear of the antialiased edge, where the painted rim and
    // the mask's own outline may differ by a fraction of a pixel.
    var covered = BodyGlowTests.mask(plastic, w, h)
    for _ in 0..<2 { let before = covered; for y in 1..<(h - 1) { for x in 1..<(w - 1) { let i = y * w + x; if before[i] == 255 && (before[i - 1] < 255 || before[i + 1] < 255 || before[i - w] < 255 || before[i + w] < 255) { covered[i] = 0 } } } }
    return covered
  }
  /// Hiding the glow changes no pixel inside the body, on solid and see-through plastic.
  @MainActor func testTheGlowNeverShowsInsideTheBody() {
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    var failures = [String]()
    // Each shape in two finishes, every finish (solid and see-through) on two shapes; the body's
    // mask is the shape's, whatever the finish (FULL_MATRIX=1 paints every pair).
    var body: (key: Outline, mask: [UInt8])?
    for (name, finish) in TestMatrix.pairs(["pad:full-top", "pad:classic", "pad:console", "wheel", "flight", "remote-right"], ["classic", "arcade", "crystal", "smoke", "fire", "atomic"], each: 2) { autoreleasepool {
      let v = Self.view(name, .named(finish)), scale: CGFloat = 2, g = Self.glow(v)
      let shown = Self.picture(v, scale: scale), hidden = Self.picture(v, scale: scale, hiding: g)
      let w = Int((v.bounds.width * scale).rounded()), h = Int((v.bounds.height * scale).rounded())
      let key = Self.outline(v)
      if body?.key != key {
        body = (key, Self.inside(v, scale: scale))
      }
      let inside = body!.mask
      var changed = 0
      for i in 0..<(w * h) where inside[i] == 255 && (shown[i * 4] != hidden[i * 4] || shown[i * 4 + 1] != hidden[i * 4 + 1] || shown[i * 4 + 2] != hidden[i * 4 + 2]) { changed += 1 }
      if changed > 0 { failures.append("\(finish)/\(name): \(changed) pixels inside the body change") }
    } }
    XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
  }
  /// The falloff is made once per layout: frames, presses, effects and finish changes make no other.
  @MainActor func testTheGlowIsMadeOncePerLayout() {
    let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 874, height: 402)); p.completeControls = true; p.refreshLayout(); p.layoutIfNeeded()
    let made = p.glow.fields
    XCTAssertGreaterThanOrEqual(made, 1)
    for f in PadTheme.all { p.skinName = f.id; p.layoutIfNeeded() }
    p.showPressed(Array(0...16)); p.layoutIfNeeded(); p.showReleased(Array(0...16)); p.animation = false; p.animation = true; p.layoutIfNeeded()
    XCTAssertEqual(p.glow.fields, made, "Finish changes, presses and effects make no new falloff")
    // Among solid finishes in the plain glow colour the layer is not even repainted.
    p.skinName = "classic"; p.glow.displayIfNeeded(); let paints = p.glow.paints
    let plain = PadTheme.all.filter { BodyGlow.shifts[$0.sourceBody] == nil && !BodyGlow.seeThrough($0) }.map(\.id)
    XCTAssertGreaterThan(plain.count, 20)
    for f in plain + ["classic"] { p.skinName = f; p.glow.displayIfNeeded() }
    p.showPressed(Array(0...16)); p.glow.displayIfNeeded(); p.showReleased(Array(0...16)); p.glow.displayIfNeeded()
    XCTAssertEqual(p.glow.paints, paints, "Solid finishes in the plain colour, presses and effects repaint nothing")
    p.frame = CGRect(x: 0, y: 0, width: 932, height: 430); p.layoutIfNeeded()
    XCTAssertEqual(p.glow.fields, made + 1, "A new size makes one")
    let w = WheelView(frame: CGRect(x: 0, y: 0, width: 874, height: 402)); w.layoutIfNeeded(); let wheel = w.glow.fields
    for f in PadTheme.all.prefix(12) { w.theme = f }
    w.demoPress(0, true); w.layoutIfNeeded()
    XCTAssertEqual(w.glow.fields, wheel)
  }
  // MARK: The colour of the game's player

  /// The browser's `playerGlowColor` and Android's `BodyGlow.player` give the same values.
  func testAPlayersColourBecomesTheSameGlowAsInTheBrowser() {
    let table = ["#22c7b8": "#1fb7a9", "#ff8a2b": "#f58529", "#a6d83a": "#80a72d", "#9a6bff": "#9a6bff", "#3f8cff": "#3f8cff", "#ff4a4a": "#ff4a4a",
      "#ffd23e": "#b7972d", "#fff36b": "#a29b44", "#FFFFFF": "#969696", "#101a40": "#28409e", "#200000": "#ff0f0f", "#0000ff": "#3333ff",
      "#ff0000": "#ff0f0f", "#00ff00": "#00d200", "#ff8000": "#ff8000", "#050505": "#424242"]
    for (given, glow) in table {
      let levels = BodyGlow.player(given).map(Self.rgb) ?? []
      XCTAssertEqual("#" + levels.map { String(format: "%02x", Int($0.rounded())) }.joined(), glow, given)
    }
    let none: [Any?] = [nil, NSNull(), 7, ["#22c7b8"], "", "teal", "#22c7b", "#22c7b8ff", "22c7b8", "#22c7g8", "#+2c7b8", "#000000", "#030303"]
    for value in none { XCTAssertNil(BodyGlow.player(value), String(describing: value)) }
  }
  /// On every kind of controller the glow keeps its falloff in the player's colour, also in one
  /// without any red, green or blue. The body keeps its pixels, no new falloff is made, and without
  /// a colour the finish's own grey is back.
  @MainActor func testThePlayersColourLightsTheEdgeOfEveryController() {
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    let scale: CGFloat = 2
    for (name, finish, given) in [("pad:full-top", "classic", "#22c7b8"), ("pad:compact-stick-2", "graphite", "#ff8000"), ("wheel", "slate", "#9a6bff"),
                                  ("flight", "crystal", "#ff4a4a"), ("remote-right", "classic", "#00ff00")] { autoreleasepool {
      let v = Self.view(name, .named(finish)), g = Self.glow(v), color = BodyGlow.player(given)!, made = g.fields
      let grey = Self.picture(v, scale: scale)
      g.player = color
      let lit = Self.picture(v, scale: scale), m = Self.measure(Self.geometry(v, scale: scale), lit, color: Self.rgb(color)), inside = Self.inside(v, scale: scale)
      // The contract's 4 levels are for the grey, whose brightest channel is 76: in proportion for a colour.
      XCTAssertLessThanOrEqual(m.profileWorst, 4 * Self.rgb(color).max()! / 76, "\(name) in \(given): \(m)")
      XCTAssertGreaterThan(m.near, 30, "\(name) in \(given)"); XCTAssertLessThan(m.far, 6, "\(name) in \(given)")
      XCTAssertEqual((0..<inside.count).filter { i in inside[i] == 255 && (0..<3).contains { lit[i * 4 + $0] != grey[i * 4 + $0] } }.count, 0, "\(name): pixels inside the body change")
      XCTAssertEqual(g.fields, made, name)
      g.player = nil
      XCTAssertEqual(Self.picture(v, scale: scale), grey, "\(name): the grey is back")
    } }
  }
  /// The colour belongs to the game's view: each view sets it, one without it brings the grey back,
  /// the wheel and the Remote take it over, and it ends when the player leaves the game.
  @MainActor func testThePlayersColourFollowsTheGamesViewAndEndsWithTheGame() throws {
    let game = ControllerMode.game; defer { ControllerMode.game = game }
    let teal = try XCTUnwrap(BodyGlow.player("#22c7b8")), red = try XCTUnwrap(BodyGlow.player("#ff4a4a"))
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.render(["kind": "gamepad", "title": "Arcade", "modes": ["gamepad"], "playerColor": "#22c7b8"])
    XCTAssertEqual(controller.pad.glow.player, teal)
    controller.render(["kind": "gamepad", "title": "Arcade", "modes": ["wheel"], "motion": "steering", "playerColor": "#ff4a4a"])
    XCTAssertTrue(controller.pad.mirror is WheelView); XCTAssertEqual(controller.pad.mirror?.glow.player, red)
    controller.render(["kind": "gamepad", "title": "Arcade", "modes": ["wheel"], "motion": "steering"])
    XCTAssertNil(controller.pad.mirror?.glow.player); XCTAssertNil(controller.pad.glow.player)
    controller.render(["kind": "remote", "title": "Arcade", "modes": ["remote"], "stick": false, "buttons": [["id": "face.south", "label": "Fire"]], "playerColor": "#22c7b8"])
    let remote = try XCTUnwrap(controller.pad.mirror as? RemoteView); XCTAssertEqual(remote.glow.player, teal)
    remote.onDisconnect?()
    XCTAssertNil(controller.pad.glow.player); XCTAssertNil(controller.pad.mirror?.glow.player)
  }
  /// Pictures for the report: POLISH_OUT names a host folder.
  @MainActor func testCaptureGlowPictures() throws {
    guard let out = ProcessInfo.processInfo.environment["POLISH_OUT"] else { throw XCTSkip("POLISH_OUT is not set") }
    let dir = URL(fileURLWithPath: out); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // GLOW_PICTURES lists other cases ("graphite/wheel,crystal/flight"), GLOW_PICTURES_SCALE another density.
    let listed = ProcessInfo.processInfo.environment["GLOW_PICTURES"]?.split(separator: ",").map { $0.split(separator: "/").map(String.init) }.filter { $0.count == 2 }.map { ($0[1], $0[0]) }
    let scale = CGFloat(Double(ProcessInfo.processInfo.environment["GLOW_PICTURES_SCALE"] ?? "3") ?? 3)
    for (name, finish) in listed ?? [("pad:full-inner", "arcade"), ("pad:full-inner", "carbon"), ("pad:full-inner", "graphite"), ("pad:full-inner", "neon"), ("pad:full-inner", "classic"), ("pad:full-inner", "snow"), ("wheel", "arcade"), ("flight", "carbon"), ("remote-right", "graphite"), ("remote-left", "midnight-six")] {
      let v = Self.view(name, .named(finish)); Self.glow(v).player = BodyGlow.player(ProcessInfo.processInfo.environment["GLOW_PLAYER"])
      for (tag, hide) in [("after", false), ("before", true)] {
        let px = Self.picture(v, scale: scale, hiding: hide ? Self.glow(v) : nil), w = Int(v.bounds.width * scale), h = Int(v.bounds.height * scale)
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        try UIImage(cgImage: image).pngData()!.write(to: dir.appendingPathComponent("\(finish)-\(name.replacingOccurrences(of: "pad:", with: "pad-"))-\(tag).png"))
      }
      // Listed cases also get the measure's own view of the glow: red where the body and the glow
      // two points out are under 12 levels apart, green where they are apart, yellow where
      // neighbouring glow pixels step by more than 2 levels.
      guard listed != nil else { continue }
      let g = Self.geometry(v, scale: scale), shown = Self.picture(v, scale: scale), w = g.width
      var marked = shown
      func paint(_ i: Int, _ c: [UInt8]) { marked[i * 4] = c[0]; marked[i * 4 + 1] = c[1]; marked[i * 4 + 2] = c[2] }
      for i in 0..<(w * g.height) where g.points[i] >= 0 && g.clear[i] {
        for j in [i + 1, i + w] where j < w * g.height && (j == i + w || i % w + 1 < w) && g.clear[j] && g.points[j] >= 0 {
          if abs(Self.luminance(shown, j) - Self.luminance(shown, i)) > 2.001 { paint(i, [255, 255, 0]) }
        }
      }
      for (k, o) in g.outside.enumerated() {
        var apart = 0
        for j in 0..<Self.edgeDepths.count { let q = g.inside[k * Self.edgeDepths.count + j]; for c in 0..<3 { apart = max(apart, abs(Int(shown[q * 4 + c]) - Int(shown[o * 4 + c]))) } }
        paint(o, apart < 12 ? [255, 0, 0] : [0, 255, 0])
      }
      let image = CGImage(width: w, height: g.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(marked) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
      try UIImage(cgImage: image).pngData()!.write(to: dir.appendingPathComponent("\(finish)-\(name.replacingOccurrences(of: "pad:", with: "pad-"))-marked.png"))
    }
  }
}
