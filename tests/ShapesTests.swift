import UIKit
import XCTest
@testable import ControllerPlus

/// "Shapes (PlayStation style)": the label set, the shapes' geometry, the production painters on
/// every finish and layout, the words on the LCD and in VoiceOver, and older computers.
final class ShapesTests: XCTestCase {
  private let keys = ["controller-labels", "controller-mode", "controller.layout", "controller.triggers", "controller-skin", "controller-look", "controller-looks",
    "remote.hand", "remote.buttons", "remote.stick"]
  private var saved: [String: Any] = [:]
  override func setUp() {
    super.setUp()
    for key in keys { saved[key] = UserDefaults.standard.object(forKey: key); UserDefaults.standard.removeObject(forKey: key) }
  }
  override func tearDown() {
    for key in keys {
      if let value = saved[key] { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
    saved = [:]
    super.tearDown()
  }

  // MARK: The label set and the three drawing rules

  func testThePlayersChoiceWinsAndFollowTheGameTakesTheViewsSuggestion() {
    XCTAssertEqual(FaceLabelSet.allCases.map(\.rawValue), ["standard", "classic", "playstation"])
    for suggested in ["standard", "classic", "playstation", "unknown"] as [Any?] + [nil, 7] {
      XCTAssertEqual(FaceLabelSet.active(preference: "standard", suggested: suggested), .standard)
      XCTAssertEqual(FaceLabelSet.active(preference: "classic", suggested: suggested), .classic)
      XCTAssertEqual(FaceLabelSet.active(preference: "playstation", suggested: suggested), .playstation)
    }
    XCTAssertEqual(FaceLabelSet.active(preference: "auto", suggested: "playstation"), .playstation)
    XCTAssertEqual(FaceLabelSet.active(preference: "auto", suggested: "standard"), .standard)
    XCTAssertEqual(FaceLabelSet.active(preference: "auto", suggested: "classic"), .classic)
    // Anything unknown counts as classic, as before this option existed.
    for unknown in ["", "PlayStation", "shapes", "xbox"] as [Any?] + [nil, 1, ["playstation"]] {
      XCTAssertEqual(FaceLabelSet.active(preference: "auto", suggested: unknown), .classic)
    }
    XCTAssertEqual(FaceLabelSet.active(preference: "nonsense", suggested: "playstation"), .classic)
    XCTAssertTrue(FaceLabelSet.standard.confirmsAtBottom); XCTAssertTrue(FaceLabelSet.playstation.confirmsAtBottom)
    XCTAssertFalse(FaceLabelSet.classic.confirmsAtBottom)
  }

  func testLegendsFollowTheThreeRules() {
    let shapes: [FaceLegend] = [.shape(.cross), .shape(.circle), .shape(.square), .shape(.triangle)]
    // Rule 1: no letters from the game, so the set is drawn by position (0 bottom, 1 right, 2 left, 3 top).
    XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: .playstation, custom: nil) }, shapes)
    XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: .standard, custom: nil) }, ["A", "B", "X", "Y"].map(FaceLegend.text))
    XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: .classic, custom: nil) }, ["B", "A", "Y", "X"].map(FaceLegend.text))
    // Rule 2: with shapes shown, each letter the computer sends becomes the shape of that button.
    XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: .playstation, custom: ["A", "B", "X", "Y"]) }, shapes)
    XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: .playstation, custom: ["B", "A", "X", "Y"]) },
      [.shape(.circle), .shape(.cross), .shape(.square), .shape(.triangle)], "A computer that swaps A and B swaps Cross and Circle")
    XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: .playstation, custom: ["Y", "L2", "OFF", "X1"]) },
      [.shape(.triangle), .text("L2"), .text("OFF"), .text("X1")], "A remapped Triangle shows wherever it sits; other targets stay words")
    // Rule 3: with letters shown, the computer's letters are drawn as written.
    for set in [FaceLabelSet.standard, .classic] {
      XCTAssertEqual((0..<4).map { FaceLabels.legend($0, set: set, custom: ["B", "A", "X1", "Y"]) }, ["B", "A", "X1", "Y"].map(FaceLegend.text))
    }
    // Menus use the player's own marking, never the game's.
    XCTAssertEqual(FaceLabels.legend(0, set: .playstation, custom: ["B", "A", "X", "Y"], menu: true), .shape(.cross))
    XCTAssertEqual(FaceLabels.legend(1, set: .playstation, custom: ["B", "A", "X", "Y"], menu: true), .shape(.circle))
    XCTAssertEqual(FaceLabels.legend(0, set: .classic, custom: ["A", "B", "X", "Y"], menu: true), .text("B"))
    // An incomplete set of letters is no set at all.
    XCTAssertEqual(FaceLabels.legend(0, set: .playstation, custom: ["B"]), .shape(.cross))
    // The older two-way call keeps its answers.
    XCTAssertEqual(FaceLabels.letter(0, standard: true, custom: nil), "A"); XCTAssertEqual(FaceLabels.letter(0, standard: false, custom: nil), "B")
  }

  func testShapesAreNamedInWordsAndNeverTyped() {
    XCTAssertEqual(FaceShape.allCases.map(\.name), ["Cross", "Circle", "Square", "Triangle"])
    XCTAssertEqual(["A", "B", "X", "Y"].map { FaceShape.of(letter: $0) }, [.cross, .circle, .square, .triangle])
    for other in ["", "a", "AB", "L2", "OFF", "0", "FIRE", " A"] { XCTAssertNil(FaceShape.of(letter: other), other) }
    XCTAssertEqual(FaceLegend.shape(.cross).spokenName, "Cross"); XCTAssertEqual(FaceLegend.text("A").spokenName, "Button A")
    XCTAssertEqual(FaceLegend.of("A", set: .standard), .text("A")); XCTAssertEqual(FaceLegend.of("A", set: .classic), .text("A"))
    XCTAssertEqual(FaceLegend.of("B", set: .playstation), .shape(.circle)); XCTAssertEqual(FaceLegend.of("Swing", set: .playstation), .text("Swing"))
    XCTAssertEqual(FaceLabels.menuKeys(.standard).confirm, "A"); XCTAssertEqual(FaceLabels.menuKeys(.classic).cancel, "B")
    XCTAssertEqual(FaceLabels.menuKeys(.playstation).confirm, "Cross"); XCTAssertEqual(FaceLabels.menuKeys(.playstation).cancel, "Circle")
    // No name, option or help text carries a typed symbol in place of a drawn shape.
    let typed = CharacterSet(charactersIn: "\u{d7}\u{2715}\u{2716}\u{25cb}\u{25ef}\u{25a1}\u{25b3}\u{25b2}\u{2b55}")
    for text in FaceShape.allCases.map(\.name) + FaceLabelChoice.options.flatMap({ $0 }) {
      XCTAssertNil(text.rangeOfCharacter(from: typed), text)
    }
  }

  // MARK: Geometry

  private struct Pixels {
    let w: Int, h: Int, bytes: [UInt8]
    init(_ image: UIImage) {
      let cg = image.cgImage!
      w = cg.width; h = cg.height
      var data = [UInt8](repeating: 0, count: w * h * 4)
      data.withUnsafeMutableBytes { b in
        CGContext(data: b.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      }
      bytes = data
    }
    func rgb(_ x: Int, _ y: Int) -> [Int] { let p = (y * w + x) * 4; return [Int(bytes[p]), Int(bytes[p + 1]), Int(bytes[p + 2])] }
    /// The same three channels without making an array: for the loops over every pixel of a cap.
    func px(_ x: Int, _ y: Int) -> (Int, Int, Int) { let p = (y * w + x) * 4; return (Int(bytes[p]), Int(bytes[p + 1]), Int(bytes[p + 2])) }
  }
  /// A path filled white on black, at one pixel per unit.
  private func raster(_ path: CGPath, size: CGSize, rule: CGPathFillRule = .winding) -> Pixels {
    let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; f.preferredRange = .standard
    return Pixels(UIGraphicsImageRenderer(size: size, format: f).image { c in
      UIColor.black.setFill(); c.fill(CGRect(origin: .zero, size: size))
      c.cgContext.addPath(path); c.cgContext.setFillColor(UIColor.white.cgColor); c.cgContext.fillPath(using: rule)
    })
  }

  func testOutlinesMatchTheContractGeometry() {
    XCTAssertEqual(FaceShapePath.crossReach, 0.31); XCTAssertEqual(FaceShapePath.circleRadius, 0.37)
    XCTAssertEqual(FaceShapePath.squareHalf, 0.31); XCTAssertEqual(FaceShapePath.triangleRadius, 0.42)
    // A cap of radius 200 so that a pixel is 1/200 of the unit; several stroke weights.
    let u: CGFloat = 200, c = CGPoint(x: 260, y: 260), size = CGSize(width: 520, height: 520)
    for stroke in [0.13, 0.15, 0.1584, 0.17, 0.1825] as [CGFloat] {
      let w = stroke * u
      for shape in FaceShape.allCases {
        let path = FaceShapePath.outline(shape, center: c, unit: u, stroke: w), tag = "\(shape) at \(stroke)"
        let winding = raster(path, size: size), evenOdd = raster(path, size: size, rule: .evenOdd)
        XCTAssertEqual(winding.bytes, evenOdd.bytes, "\(tag): one outline, holes wound the other way, fills the same under both rules")
        // The outline is the centre line stroked `w` wide with round caps and joins.
        var sumX = 0.0, sumY = 0.0, area = 0.0, farthest = 0.0, wrong = 0, edge = 0
        for y in 0..<winding.h { for x in 0..<winding.w {
          let coverage = Double(winding.bytes[(y * winding.w + x) * 4]) / 255
          let px = Double(x) + 0.5 - Double(c.x), py = Double(y) + 0.5 - Double(c.y)
          let d = Self.distanceToCentreLine(shape, px / Double(u), py / Double(u)) * Double(u) - Double(w) / 2
          if abs(d) < 1.5 { edge += 1 } else if (d < 0) != (coverage > 0.5) { wrong += 1 }
          guard coverage > 0 else { continue }
          sumX += px * coverage; sumY += py * coverage; area += coverage
          if coverage > 0.5 { farthest = max(farthest, (px * px + py * py).squareRoot()) }
        } }
        XCTAssertEqual(wrong, 0, "\(tag): every pixel is on the right side of the stroked centre line")
        XCTAssertGreaterThan(edge, 500, tag)
        // Centre of mass at the cap's centre: within a hundredth of a pixel per 40 pixels of radius.
        XCTAssertEqual(sumX / area, 0, accuracy: 0.05, tag); XCTAssertEqual(sumY / area, 0, accuracy: 0.05, tag)
        XCTAssertEqual(farthest, Double(FaceShapePath.reach(shape, unit: u, stroke: w)), accuracy: 1.5, tag)
        XCTAssertLessThanOrEqual(FaceShapePath.reach(shape, unit: 1, stroke: stroke), 0.531, "\(tag) stays well inside the cap")
        let box = path.boundingBoxOfPath
        if shape == .triangle {
          // Centred by its centre of mass, not its bounding box: apex 0.42 above, base 0.21 below.
          XCTAssertEqual(box.minY, c.y - (0.42 * u + w / 2), accuracy: 0.01, tag); XCTAssertEqual(box.maxY, c.y + (0.21 * u + w / 2), accuracy: 0.01, tag)
          XCTAssertEqual(box.midX, c.x, accuracy: 0.01, tag); XCTAssertEqual(box.width, 0.42 * u * CGFloat(3).squareRoot() + w, accuracy: 0.01, tag)
        } else {
          XCTAssertEqual(box.midX, c.x, accuracy: 0.01, tag); XCTAssertEqual(box.midY, c.y, accuracy: 0.01, tag)
          // The cross's arms end in half circles around (0.31, 0.31), so its box reaches as far
          // as the square's: 0.31 plus half the stroke.
          let half = (shape == .circle ? 0.37 : 0.31) * u + w / 2
          XCTAssertEqual(box.width / 2, half, accuracy: 0.01, tag); XCTAssertEqual(box.height, box.width, accuracy: 0.01, tag)
        }
      }
    }
  }
  /// Distance from a point to a shape's centre line, in units of the cap's radius.
  private static func distanceToCentreLine(_ shape: FaceShape, _ x: Double, _ y: Double) -> Double {
    func segment(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
      let dx = bx - ax, dy = by - ay, t = max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
      return ((x - ax - t * dx) * (x - ax - t * dx) + (y - ay - t * dy) * (y - ay - t * dy)).squareRoot()
    }
    func polygon(_ points: [(Double, Double)]) -> Double {
      points.indices.map { i in let a = points[i], b = points[(i + 1) % points.count]; return segment(a.0, a.1, b.0, b.1) }.min()!
    }
    switch shape {
    case .cross: return min(segment(-0.31, -0.31, 0.31, 0.31), segment(-0.31, 0.31, 0.31, -0.31))
    case .circle: return abs((x * x + y * y).squareRoot() - 0.37)
    case .square: return polygon([(-0.31, -0.31), (0.31, -0.31), (0.31, 0.31), (-0.31, 0.31)])
    case .triangle: return polygon([(0, -0.42), (0.42 * (3.0).squareRoot() / 2, 0.21), (-0.42 * (3.0).squareRoot() / 2, 0.21)])
    }
  }

  func testShapesWeighTheSameAsTheLettersStems() {
    // The stem of the face letters' own font: SF Rounded Heavy at 1.02 cap radii.
    for radius in [23 * 1.18, 42, 46, 46 * 1.18, 54] as [CGFloat] {
      let font = Paint.rounded(radius * 1.02, .heavy), stem = FaceShapePath.stem(font)
      // Measured from the letters themselves: the vertical bar of H and the stem of B.
      for (letter, row) in [("H", 0.25), ("B", 0.3)] as [(String, CGFloat)] {
        let scale: CGFloat = 8, glyph = Paint.glyphs(letter, font: font, center: .zero), b = glyph.boundingBoxOfPath
        var t = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -b.minX + 2, y: -b.minY + 2)
        let p = raster(glyph.copy(using: &t)!, size: CGSize(width: (b.width + 4) * scale, height: (b.height + 4) * scale))
        let y = Int((2 + b.height * row) * scale)
        var run = 0, first = 0
        for x in 0..<p.w { if p.bytes[(y * p.w + x) * 4] > 127 { run += 1 } else if run > 0 { first = run; break } }
        XCTAssertEqual(CGFloat(first) / scale, stem, accuracy: stem * 0.06, "\(letter) at \(radius)")
      }
      XCTAssertEqual(stem / radius, 0.1825, accuracy: 0.004, "SF Rounded Heavy's stem at the face letters' size, in cap radii")
      // A shape that replaces that letter is stroked exactly that wide.
      let path = FaceShapePath.outline(.square, center: .zero, letterFont: font)
      XCTAssertEqual(path.boundingBoxOfPath.width, 2 * 0.31 * radius + stem, accuracy: 0.01)
    }
  }

  // MARK: The production painters, every finish and layout

  @MainActor private func image(_ view: UIView) -> UIImage {
    view.layoutIfNeeded()
    func display(_ layer: CALayer) { layer.contentsScale = 1; layer.displayIfNeeded(); for child in layer.sublayers ?? [] { display(child) } }
    display(view.layer)
    let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; f.preferredRange = .standard
    return UIGraphicsImageRenderer(size: view.bounds.size, format: f).image { c in UIColor.black.setFill(); c.fill(view.bounds); view.layer.render(in: c.cgContext) }
  }
  /// What a letter or shape added to a cap. Coverage is each pixel's share of ink: how far the
  /// marked picture moved from the blank cap toward the ink's own colour. The gloss on the cap
  /// and the shading inside the ink therefore do not change the measured shape.
  private struct Ink {
    var centre = CGPoint.zero, reach: CGFloat = 0, contrast = 0.0, colour = [0.0, 0.0, 0.0]
    var coverage = [Int: Double]()
  }
  private func ink(_ marked: Pixels, _ blank: Pixels, cap c: CGPoint, radius r: CGFloat) -> Ink? {
    let x0 = max(0, Int(c.x - r * 1.25)), x1 = min(marked.w - 1, Int(c.x + r * 1.25)), y0 = max(0, Int(c.y - r * 1.25)), y1 = min(marked.h - 1, Int(c.y + r * 1.25))
    guard x0 < x1, y0 < y1 else { return nil }
    var strongest = 0
    for y in y0...y1 { for x in x0...x1 {
      let a = marked.px(x, y), b = blank.px(x, y)
      strongest = max(strongest, abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2))
    } }
    guard strongest >= 24 else { return nil }
    // The ink's colour is the usual colour of the pixels that changed a lot: the middle value of
    // each channel, so the thin shaded edge inside a letter does not stand for the whole of it.
    var channels: [[Int]] = [[], [], []]
    for y in y0...y1 { for x in x0...x1 {
      let a = marked.px(x, y), b = blank.px(x, y)
      if max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2)) * 10 >= strongest * 6 { channels[0].append(a.0); channels[1].append(a.1); channels[2].append(a.2) }
    } }
    guard !channels[0].isEmpty else { return nil }
    let pigment = channels.map { Double($0.sorted()[$0.count / 2]) }
    let p0 = pigment[0], p1 = pigment[1], p2 = pigment[2]
    func share(_ x: Int, _ y: Int) -> Double {
      let a = marked.px(x, y), b = blank.px(x, y)
      let f0 = p0 - Double(b.0), f1 = p1 - Double(b.1), f2 = p2 - Double(b.2)
      let along = Double(a.0 - b.0) * f0 + Double(a.1 - b.1) * f1 + Double(a.2 - b.2) * f2, whole = f0 * f0 + f1 * f1 + f2 * f2
      // Where the cap is already the ink's colour nothing can be told.
      return whole < 24 * 24 ? 0 : min(1, max(0, along / whole))
    }
    var out = Ink(), sx = 0.0, sy = 0.0, weight = 0.0
    out.colour = pigment
    for y in y0...y1 { for x in x0...x1 {
      let v = share(x, y)
      guard v > 0.02 else { continue }
      out.coverage[y * marked.w + x] = v
      sx += (Double(x) + 0.5) * v; sy += (Double(y) + 0.5) * v; weight += v
      if v >= 0.5 { out.reach = max(out.reach, hypot(CGFloat(x) + 0.5 - c.x, CGFloat(y) + 0.5 - c.y)) }
    } }
    guard weight > 0 else { return nil }
    out.centre = CGPoint(x: sx / weight, y: sy / weight)
    // Contrast against the blank cap where a letter or shape sits: the middle half of its radius.
    var face = [0.0, 0.0, 0.0], count = 0.0
    for y in y0...y1 { for x in x0...x1 where hypot(CGFloat(x) + 0.5 - c.x, CGFloat(y) + 0.5 - c.y) <= r * 0.5 {
      let b = blank.px(x, y); face[0] += Double(b.0); face[1] += Double(b.1); face[2] += Double(b.2); count += 1
    } }
    func colour(_ v: [Double], _ n: Double) -> UIColor { UIColor(red: v[0] / n / 255, green: v[1] / n / 255, blue: v[2] / n / 255, alpha: 1) }
    out.contrast = Double(LookContrast.ratio(colour(pigment, 1), colour(face, max(1, count))))
    return out
  }
  /// How much of the painted ink is the contract's shape and the other way round: the stroked
  /// centre line worked out from its distances, never from the code that draws it.
  private func overlap(_ ink: Ink, _ cap: Cap, width: Int) -> Double {
    let reach = Int(cap.radius * 1.25) + 2, cx = Int(cap.centre.x), cy = Int(cap.centre.y)
    var both = 0.0, either = 0.0
    for y in (cy - reach)...(cy + reach) { for x in (cx - reach)...(cx + reach) {
      let px = Double(x) + 0.5 - Double(cap.centre.x), py = Double(y) + 0.5 - Double(cap.centre.y)
      let d = Self.distanceToCentreLine(cap.shape, px / Double(cap.unit), py / Double(cap.unit)) * Double(cap.unit) - Double(cap.stroke) / 2
      let expected = min(1, max(0, 0.5 - d)), painted = ink.coverage[y * width + x] ?? 0
      both += min(expected, painted); either += max(expected, painted)
    } }
    return both / max(1, either)
  }
  private struct Tally {
    var renders = 0, shapes = 0, worstCentre: CGFloat = 0, worstReach: CGFloat = 0, leastOverlap = 1.0, leastContrastShare = 10.0, leastContrast = 100.0
    var worst = ""
    var failures = [String]()
  }
  /// One cap: its centre and radius in the picture, the shape expected on it, and the shape's
  /// unit and stroke in pixels.
  private struct Cap { let name: String, centre: CGPoint, radius: CGFloat, shape: FaceShape, unit: CGFloat, stroke: CGFloat }
  @MainActor private func measure(_ tag: String, blank: UIImage, letters: UIImage?, shapes: UIImage, caps: [Cap], into tally: inout Tally, mixed: Bool = false) {
    let empty = Pixels(blank), drawn = Pixels(shapes), lettered = letters.map(Pixels.init)
    tally.renders += letters == nil ? 2 : 3
    for cap in caps {
      let name = tag + "/" + cap.name + "/" + cap.shape.rawValue
      guard let shape = ink(drawn, empty, cap: cap.centre, radius: cap.radius) else { tally.failures.append(name + ": no shape was drawn"); continue }
      tally.shapes += 1
      // Inside its button.
      if shape.reach > cap.radius { tally.failures.append(name + ": ink reaches \(shape.reach) from the centre of a cap of radius \(cap.radius)") }
      tally.worstReach = max(tally.worstReach, shape.reach / cap.radius)
      // Centred within one point (these pictures are one pixel per point).
      let off = hypot(shape.centre.x - cap.centre.x, shape.centre.y - cap.centre.y)
      if off > 1 { tally.failures.append(name + ": centre of mass \(off) points from the cap's centre") }
      if off > tally.worstCentre { tally.worstCentre = off; tally.worst = name }
      // It is the contract's outline, where the contract puts it.
      // A filled disc for a ring scores 0.63, a shape a tenth too large 0.66, a letter under 0.4.
      // The right shape scores 0.8 or more even on the smallest keys, where the gloss, the
      // ink's shaded edge and a neon glow weigh most.
      let same = overlap(shape, cap, width: drawn.w)
      if same < 0.75 { tally.failures.append(name + ": only \(same) of the ink is the \(cap.shape.rawValue)") }
      tally.leastOverlap = min(tally.leastOverlap, same)
      // Contrast as the letters': the same ink on the same cap.
      tally.leastContrast = min(tally.leastContrast, shape.contrast)
      if mixed, shape.contrast < 4.5 { tally.failures.append(name + ": contrast \(shape.contrast) is under 4.5 in a mix") }
      if let lettered, let letter = ink(lettered, empty, cap: cap.centre, radius: cap.radius) {
        let share = shape.contrast / letter.contrast
        tally.leastContrastShare = min(tally.leastContrastShare, share)
        if share < 0.9 { tally.failures.append(name + ": contrast \(shape.contrast) against the letter's \(letter.contrast)") }
        let apart = zip(shape.colour, letter.colour).map { abs($0 - $1) }.max()!
        if apart > 14 { tally.failures.append(name + ": ink colour is \(apart) levels from the letter's") }
      } else if letters != nil { tally.failures.append(name + ": no letter to compare with") }
    }
  }
  @MainActor private func pad(_ layout: String, _ configure: (ControllerPad) -> Void) -> ControllerPad {
    let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 1000, height: 450))
    p.animation = false; configure(p)
    p.completeControls = layout.hasPrefix("full")
    PadLayout.Triggers.saved = layout == "full-top" ? .stacked : layout == "full-off" ? .off : .inner
    p.refreshLayout(); p.twoButtons = layout == "two-buttons"; p.analog = layout == "stick"; p.console = layout == "console"
    p.layoutIfNeeded()
    return p
  }
  /// The caps of a pad in picture coordinates, with the shape each one carries by position or by
  /// the letters a computer sent.
  @MainActor private func caps(_ p: ControllerPad, custom: [String]? = nil) -> [Cap] {
    let l = p.layout, k = p.drawnRect.width / l.size.width, r = l.faceButtonRadius
    let stem = FaceShapePath.stem(Paint.rounded(r * 1.02, .heavy))
    return l.facePositions.enumerated().compactMap { position, c in
      guard let c else { return nil }
      let index = [3, 1, 0, 2][position]
      guard case .shape(let shape) = FaceLabels.legend(index, set: .playstation, custom: custom, menu: p.console) else { return nil }
      return Cap(name: CompactPad.faceIDs[position], centre: CGPoint(x: c.x * k, y: c.y * k), radius: r * k, shape: shape, unit: r * k, stroke: stem * k)
    }
  }
  private let padLayouts = ["classic", "two-buttons", "stick", "full-inner", "full-top", "full-off", "console"]

  @MainActor func testEveryShapeInEveryFinishOnEveryPadLayout() throws {
    let triggers = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = triggers }
    var tally = Tally(), seen = Set<String>(), expected = 0
    // The console (the menu) prints its own two keys, a check and a back arrow: tested below.
    // Every layout in eight finishes spread over the shelves, every finish on a layout
    // (FULL_MATRIX=1 paints every pair).
    for (layout, finish) in TestMatrix.pairs(padLayouts.filter { $0 != "console" }, PadTheme.all, each: 8) {
      seen.insert(finish.id); expected += 4
      autoreleasepool {
        let p = pad(layout) { $0.skinName = finish.id }
        p.legendsHidden = true; let blank = image(p); p.legendsHidden = false
        p.labelSet = .standard; let letters = image(p)
        p.labelSet = .playstation; let shapes = image(p)
        let found = caps(p)
        XCTAssertEqual(found.count, layout == "two-buttons" ? 2 : 4, "\(finish.id)/\(layout)")
        measure(finish.id + "/" + layout, blank: blank, letters: letters, shapes: shapes, caps: found, into: &tally)
        if layout == "two-buttons" {
          // Two caps show two shapes at a time: a computer's letters bring the other two.
          let other = ["X", "Y", "A", "B"]
          p.faceLabels = other; let moved = image(p)
          XCTAssertEqual(caps(p, custom: other).map(\.shape), [.triangle, .square], finish.id)
          measure(finish.id + "/two-buttons-remapped", blank: blank, letters: nil, shapes: moved, caps: caps(p, custom: other), into: &tally)
        }
      }
    }
    print("SHAPES pad: \(tally.renders) renders, \(tally.shapes) shapes on \(seen.count) finishes over \(padLayouts.count - 1) layouts; worst centre \(tally.worstCentre) pt (\(tally.worst)), farthest ink \(tally.worstReach) of the cap radius, least outline overlap \(tally.leastOverlap), least contrast share of the letter's \(tally.leastContrastShare), least contrast \(tally.leastContrast)")
    XCTAssertEqual(tally.failures, [])
    // Four shapes a case: two-buttons shows two, then the computer's letters bring the other two.
    XCTAssertEqual(tally.shapes, expected); XCTAssertEqual(seen.count, PadTheme.all.count)
  }

  @MainActor func testTheMenuKeysAreAGreenCheckAndARedBackInEveryFinish() throws {
    // Kaan, 18 Dec 2026: in the menu the key that accepts is green with a check mark and the key
    // that goes back red with a back arrow, for letters and for shapes, in every finish.
    var failures = [String](), seen = Set<String>()
    // Every finish with letters or shapes in turn, each set in half the finishes (FULL_MATRIX=1
    // paints both on every finish).
    for (set, finish) in TestMatrix.pairs([FaceLabelSet.classic, .playstation], PadTheme.all, each: 24) {
      seen.insert(finish.id)
      try autoreleasepool {
        let p = pad("console") { $0.skinName = finish.id }; p.labelSet = set
        p.legendsHidden = true; let blank = Pixels(image(p)); p.legendsHidden = false
        let marked = Pixels(image(p))
        let l = p.layout, k = p.drawnRect.width / l.size.width, r = l.faceButtonRadius * k
        for position in [1, 2] {
          let c = try XCTUnwrap(l.facePositions[position]), centre = CGPoint(x: c.x * k, y: c.y * k)
          let icon = try XCTUnwrap(p.menuIcon(position)), name = "\(finish.id)/\(set.rawValue)/\(icon.name)"
          if icon != (position == (set == .classic ? 1 : 2) ? .confirm : .back) { failures.append(name + ": wrong key") }
          guard let mark = ink(marked, blank, cap: centre, radius: r) else { failures.append(name + ": no icon"); continue }
          if mark.reach > r * 0.8 { failures.append(name + ": ink reaches \(mark.reach / r) of the radius") }
          let off = hypot(mark.centre.x - centre.x, mark.centre.y - centre.y)
          if off > r * 0.12 { failures.append(name + ": centred \(off / r) radii off") }
          if mark.contrast < 3 { failures.append(name + ": contrast \(mark.contrast)") }
          // The cap is green or red (below the gloss), except a neon ring, which is dark inside.
          guard finish.controlFX != .neon || finish.mixed else { continue }
          let below = blank.rgb(Int(centre.x), Int(centre.y + r * 0.6))
          let green = below[1] > below[0] + 20 && below[1] > below[2], red = below[0] > below[1] + 40 && below[0] > below[2] + 20
          if icon == .confirm ? !green : !red { failures.append(name + ": cap colour \(below)") }
        }
      }
    }
    XCTAssertEqual(failures, []); XCTAssertEqual(seen.count, PadTheme.all.count)
  }

  @MainActor func testShapesStayReadableInMixes() throws {
    // The mix-and-match readability rule: the ink a mix picks for its letters is the shapes' ink.
    var tally = Tally()
    // Every body with one other finish's buttons and every finish's buttons on one other body
    // (FULL_MATRIX=1 paints the 192 mixes this test painted before).
    let all = PadTheme.all
    let mixes = TestMatrix.full ? all.indices.flatMap { i in all.indices.filter { j in (i * 7 + j) % 12 == 0 }.map { (all[i], all[$0]) } }
      : all.indices.map { (all[$0], all[($0 + 7) % all.count]) }
    for (body, buttons) in mixes {
      autoreleasepool {
        let look = ControllerLook(body: body.id, buttons: buttons.id, screen: "paper", effect: "none")
        let p = pad("full-inner") { $0.look = look }
        p.legendsHidden = true; let blank = image(p); p.legendsHidden = false
        p.labelSet = .standard; let letters = image(p)
        p.labelSet = .playstation; let shapes = image(p)
        measure("mix " + body.id + "+" + buttons.id, blank: blank, letters: letters, shapes: shapes, caps: caps(p), into: &tally, mixed: true)
      }
    }
    print("SHAPES mixes: \(tally.renders) renders, \(tally.shapes) shapes; least contrast \(tally.leastContrast), least contrast share of the letter's \(tally.leastContrastShare), worst centre \(tally.worstCentre) pt, least outline overlap \(tally.leastOverlap)")
    XCTAssertEqual(tally.failures, []); XCTAssertEqual(tally.shapes, mixes.count * 4)
  }

  @MainActor func testFlightActionFollowsGameAndRestoresFire() {
    let flight = FlightView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460))
    flight.labelSet = .playstation
    flight.layoutIfNeeded()
    func spoken() -> String? {
      (flight.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
        .first { $0.accessibilityIdentifier == "flight.fire" }?.accessibilityLabel
    }
    for action in ["BOOST", "AIRBRAKE", "A"] {
      flight.faceLabels = [action, "BRAKE", "HORN", "CAM"]
      let expected = FaceLegend.of(action, set: .playstation)
      XCTAssertEqual(flight.playKey?.mark, .legend(expected))
      XCTAssertEqual(spoken(), expected.spokenName)
    }
    flight.faceLabels = nil
    XCTAssertEqual(flight.playKey?.mark, .legend(.text(tr("FIRE"))))
    XCTAssertEqual(spoken(), tr("Fire"))
  }

  @MainActor func testShapesOnTheWheelTheFlightStickAndTheRemote() throws {
    var tally = Tally(), remoteKeys = 0, seen = Set<String>(), expected = 0
    // Each surface in ten finishes spread over the shelves, every finish on one surface
    // (FULL_MATRIX=1 paints every finish on every surface).
    let surfaces: [(mode: String, hand: String, buttons: Int)] = [("wheel", "", 0), ("flight", "", 0), ("remote", "right", 2), ("remote", "left", 2), ("remote", "right", 1)]
    for (surface, finish) in TestMatrix.pairs(surfaces, PadTheme.all, each: 10) {
      seen.insert(finish.id)
      let mode = surface.mode, hand = surface.hand, buttons = surface.buttons
      expected += mode == "wheel" ? 4 : mode == "flight" ? 3 : buttons
      if mode != "remote" {
        autoreleasepool {
          let v: DrawnSurface = mode == "wheel" ? WheelView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)) : FlightView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460))
          v.effects = false; v.theme = finish; v.layoutIfNeeded()
          v.legendsHidden = true; let blank = image(v); v.legendsHidden = false
          v.labelSet = .standard; let letters = image(v)
          v.labelSet = .playstation; let shapes = image(v)
          let found = (v.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.compactMap { e -> Cap? in
            let id = e.accessibilityIdentifier ?? "", frame = e.accessibilityFrameInContainerSpace
            guard id.contains(".button"), let index = Int(id.suffix(1)), case .shape(let shape) = v.legend(index) else { return nil }
            let stem = FaceShapePath.stem(Paint.rounded(frame.width / 2 / v.scale * 1.02, .heavy)) * v.scale
            return Cap(name: id, centre: CGPoint(x: frame.midX, y: frame.midY), radius: frame.width / 2, shape: shape, unit: frame.width / 2, stroke: stem)
          }
          // The wheel carries all four; the flight stick's bottom key is FIRE and keeps its word.
          XCTAssertEqual(found.map(\.shape.rawValue).sorted(), mode == "wheel" ? ["circle", "cross", "square", "triangle"] : ["circle", "square", "triangle"], finish.id)
          measure(finish.id + "/" + mode, blank: blank, letters: letters, shapes: shapes, caps: found, into: &tally)
        }
      } else {
        autoreleasepool {
          let d = UserDefaults.standard
          d.set(hand, forKey: "remote.hand"); d.set(buttons, forKey: "remote.buttons"); d.set(true, forKey: "remote.stick")
          let r = RemoteView(frame: CGRect(x: 0, y: 0, width: 450, height: 900)); r.testSafeAreaInsets = .zero
          r.effects = false; r.theme = finish; r.configure(view: [:]); r.layoutIfNeeded()
          let shown = r.subviews.compactMap { $0 as? RemoteKey }.filter { !$0.isHidden }
          XCTAssertEqual(shown.count, buttons)
          shown.forEach { $0.legendHidden = true }; let blank = image(r); shown.forEach { $0.legendHidden = false }
          r.labelSet = .standard; let letters = image(r)
          XCTAssertTrue(shown.allSatisfy { $0.shape == nil })
          r.labelSet = .playstation; let shapes = image(r)
          let found = shown.map { key -> Cap in
            let letter = max(10, 32 * key.scale), font = UIFont(descriptor: key.label.font.fontDescriptor, size: letter)
            return Cap(name: "remote-" + hand + "-\(buttons)/" + (key.accessibilityIdentifier ?? ""), centre: key.center, radius: key.bounds.width / 2,
              shape: key.accessibilityIdentifier == "face.south" ? .cross : .circle, unit: letter / FaceShapePath.letterSize, stroke: FaceShapePath.stem(font) + letter * 0.035)
          }
          XCTAssertEqual(shown.map(\.shape), found.map { Optional($0.shape) }); remoteKeys += found.count
          measure(finish.id, blank: blank, letters: letters, shapes: shapes, caps: found, into: &tally)
        }
      }
    }
    print("SHAPES surfaces: \(tally.renders) renders, \(tally.shapes) shapes (\(remoteKeys) on Remote keys) on \(seen.count) finishes; worst centre \(tally.worstCentre) pt (\(tally.worst)), farthest ink \(tally.worstReach) of the key radius, least outline overlap \(tally.leastOverlap), least contrast share of the letter's \(tally.leastContrastShare)")
    XCTAssertEqual(tally.failures, [])
    XCTAssertEqual(tally.shapes, expected); XCTAssertEqual(seen.count, PadTheme.all.count)
  }

  @MainActor func testAGamesOwnWordsStayWords() throws {
    // A compact pad's buttons carry the game's names, whatever the label set.
    let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 1000, height: 450))
    p.compact = CompactPad(move: "stick", labels: ["face.south": "Jump", "face.east": "Dash"], start: true); p.labelSet = .playstation; p.layoutIfNeeded()
    let named = try XCTUnwrap(p.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(named.first { $0.accessibilityIdentifier == "face.south" }?.accessibilityLabel, "Button Jump")
    let words = image(p); p.labelSet = .standard
    XCTAssertEqual(Pixels(words).bytes, Pixels(image(p)).bytes, "Shapes change nothing on buttons that carry a game's words")
    // A compact button without a name falls back to the set: a small shape, still inside its cap.
    p.compact = CompactPad(move: "stick", labels: ["face.south": "", "face.east": "Dash"], start: true); p.labelSet = .playstation; p.layoutIfNeeded()
    let l = p.layout, k = p.drawnRect.width / l.size.width, c = try XCTUnwrap(l.facePositions[2])
    p.legendsHidden = true; let blank = Pixels(image(p)); p.legendsHidden = false
    let mark = try XCTUnwrap(ink(Pixels(image(p)), blank, cap: CGPoint(x: c.x * k, y: c.y * k), radius: l.faceButtonRadius * k))
    XCTAssertLessThanOrEqual(hypot(mark.centre.x - c.x * k, mark.centre.y - c.y * k), 1); XCTAssertLessThan(mark.reach, l.faceButtonRadius * k * 0.5)
    // Remote keys the game names keep their names; FIRE keeps its word.
    let r = RemoteView(frame: CGRect(x: 0, y: 0, width: 450, height: 900)); r.labelSet = .playstation
    r.configure(view: ["buttons": [["id": "face.south", "label": "Swing"], ["id": "face.east", "label": "Feed"]]])
    XCTAssertEqual(r.keyLegends, [.text("Swing"), .text("Feed")])
    XCTAssertEqual(r.subviews.compactMap { $0 as? RemoteKey }.compactMap(\.accessibilityLabel), ["Swing", "Feed"])
    r.configure(view: [:]); XCTAssertEqual(r.keyLegends, [.shape(.cross), .shape(.circle)])
    XCTAssertEqual(r.subviews.compactMap { $0 as? RemoteKey }.compactMap(\.accessibilityLabel), ["Cross", "Circle"])
    r.labelSet = .classic; XCTAssertEqual(r.keyLegends, [.text("A"), .text("B")], "The Remote's own key names are A and B for both letter choices")
    let flight = FlightView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)); flight.labelSet = .playstation; flight.layoutIfNeeded()
    let keys = (flight.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(keys.first { $0.accessibilityIdentifier == "flight.fire" }?.accessibilityLabel, "Fire")
    XCTAssertEqual(Set(keys.filter { ($0.accessibilityIdentifier ?? "").contains(".button") }.compactMap(\.accessibilityLabel)), ["Circle", "Square", "Triangle"])
  }

  /// The round keys that show a name, in picture coordinates, each with the standard button it sends.
  @MainActor private func roundKeys(_ view: UIView) -> [(index: Int, centre: CGPoint, radius: CGFloat)] {
    guard let p = view as? ControllerPad else {
      return (view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.compactMap { e in
        guard let id = e.accessibilityIdentifier, id.contains(".button"), let index = Int(id.suffix(1)) else { return nil }
        let f = e.accessibilityFrameInContainerSpace
        return (index, CGPoint(x: f.midX, y: f.midY), f.width / 2)
      }
    }
    let l = p.layout, k = p.drawnRect.width / l.size.width
    func at(_ c: CGPoint) -> CGPoint { CGPoint(x: p.drawnRect.minX + c.x * k, y: p.drawnRect.minY + c.y * k) }
    if let parts = l.parts {
      return parts.controls.filter { $0.kind == .button }.compactMap { c in
        FaceLabels.positions.firstIndex(of: c.control.sends ?? "").map { ($0, at(c.center), c.cap * k) }
      }
    }
    return l.facePositions.enumerated().compactMap { position, c in c.map { ([3, 1, 0, 2][position], at($0), l.faceButtonRadius * k) } }
  }
  /// WORDS_OUT names a folder for the pictures.
  @MainActor func testAGamesWordsFitEveryRoundKey() throws {
    let triggers = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = triggers }
    let words = try XCTUnwrap(FaceLabels.of(["face.south": "PRIZE", "face.east": "ASTEROID", "face.west": "GO 2X", "face.north": "WWWWWWWW"]))
    func fits(_ view: UIView, _ name: String, keys expected: Int, hide: (Bool) -> Void) throws {
      hide(true); let blank = Pixels(image(view)); hide(false)
      let picture = image(view), marked = Pixels(picture), keys = roundKeys(view)
      if let out = ProcessInfo.processInfo.environment["WORDS_OUT"] { try picture.pngData()!.write(to: URL(fileURLWithPath: out).appendingPathComponent("words-\(name).png")) }
      XCTAssertEqual(keys.count, expected, name)
      for key in keys {
        let word = words[key.index], tag = "\(word) on the \(name) keys"
        let found = try XCTUnwrap(ink(marked, blank, cap: key.centre, radius: key.radius), tag), at = found.coverage.filter { $0.value >= 0.5 }.keys
        let xs = at.map { $0 % marked.w }, ys = at.map { $0 / marked.w }
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()! + 1, height: ys.max()! - ys.min()! + 1)
        XCTAssertLessThanOrEqual(box.width, key.radius * 1.65 + 2, tag + " is too wide")
        XCTAssertGreaterThan(box.width, key.radius, tag + " uses the room it has")
        XCTAssertGreaterThan(box.height, key.radius * 0.15, tag + " is too small to read")
        XCTAssertEqual(box.midX, key.centre.x, accuracy: 1.5, tag); XCTAssertEqual(box.midY, key.centre.y, accuracy: 1.5, tag)
      }
    }
    for (layout, count) in [("classic", 4), ("full-inner", 4), ("two-buttons", 2)] {
      let p = pad(layout) { $0.skinName = "classic" }; p.faceLabels = words
      try fits(p, layout, keys: count) { p.legendsHidden = $0 }
    }
    let compact = ControllerPad(frame: CGRect(x: 0, y: 0, width: 1000, height: 450)); compact.animation = false
    compact.compact = CompactPad(move: "stick", labels: ["face.south": "", "face.east": ""], start: true); compact.faceLabels = words; compact.layoutIfNeeded()
    try fits(compact, "compact", keys: compact.layout.facePositions.compactMap { $0 }.count) { compact.legendsHidden = $0 }
    let parts = PartsTests.pad(PartsChoice(left: "buttons-4", right: "dpad", shoulders: "lr"), size: CGSize(width: 1000, height: 450)); parts.faceLabels = words
    try fits(parts, "parts", keys: 4) { parts.legendsHidden = $0 }
    let surfaces: [(String, DrawnSurface, Int)] = [("wheel", WheelView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)), 4), ("flight", FlightView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)), 3)]
    for (name, v, count) in surfaces {
      v.effects = false; v.faceLabels = words; v.layoutIfNeeded()
      try fits(v, name, keys: count) { v.legendsHidden = $0 }
    }
  }
  /// BOOST on the key needs no BOOST under it. A caption that says more stays.
  @MainActor func testACaptionThatRepeatsItsKeyIsLeftOut() {
    let triggers = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = triggers }
    let parts = PartsTests.pad(PartsChoice(left: "buttons-4", right: "dpad", shoulders: "lr"), size: CGSize(width: 1000, height: 450))
    for p in [pad("full-inner") { $0.skinName = "classic" }, parts] {
      func picture(_ captions: [String: String]) -> [UInt8] { p.captions = captions; return Pixels(image(p)).bytes }
      p.faceLabels = ["BOOST", "BRAKE", "DRIFT", "RESET"]
      let bare = picture([:])
      XCTAssertEqual(picture(["face.south": "Boost", "face.east": "Brake"]), bare)
      XCTAssertNotEqual(picture(["face.west": "Hold to drift"]), bare)
      // The caption comes back with the letters, when the game stops naming the keys.
      _ = picture(["face.south": "Boost"]); p.faceLabels = nil
      XCTAssertNotEqual(Pixels(image(p)).bytes, picture([:]))
    }
  }
  /// A key on a pad built from parts shows its shape as large as the normal gamepad does.
  @MainActor func testShapesAreFullSizeOnAPadBuiltFromParts() {
    let triggers = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = triggers }
    let p = PartsTests.pad(PartsChoice(left: "buttons-4", right: "dpad", shoulders: "lr"), size: CGSize(width: 1000, height: 450))
    p.legendsHidden = true; let blank = image(p); p.legendsHidden = false
    p.labelSet = .standard; let letters = image(p)
    p.labelSet = .playstation; let shapes = image(p)
    var tally = Tally()
    let caps = roundKeys(p).compactMap { key -> Cap? in
      guard case .shape(let shape) = p.legend(key.index) else { return nil }
      return Cap(name: "part\(key.index)", centre: key.centre, radius: key.radius, shape: shape, unit: key.radius, stroke: FaceShapePath.stem(Paint.rounded(key.radius * 1.02, .heavy)))
    }
    XCTAssertEqual(caps.map(\.shape.rawValue).sorted(), ["circle", "cross", "square", "triangle"])
    measure("parts", blank: blank, letters: letters, shapes: shapes, caps: caps, into: &tally)
    XCTAssertEqual(tally.failures, [])
  }

  // MARK: The settings row, the LCD's words and spoken names

  @MainActor func testTheFinishShelvesHintDrawsTheMenuKeys() {
    // The finish list's hint (left and right jump a shelf) draws the menu's two keys, a green check
    // and a red back arrow, like every other list, whatever the buttons show in a game.
    let menu = PadTheme.finishMenu(selected: { "classic" }, choose: { _ in }, back: {})
    XCTAssertTrue(menu.navigationHint.hasSuffix(" SHELF   ✓ CHOOSE   ↩ BACK"), menu.navigationHint)
    let keys = menu.navigationPieces.compactMap { piece -> LCDKey? in if case .key(let key) = piece { return key } else { return nil } }
    XCTAssertEqual(keys, [.menu(.confirm), .menu(.back)])
  }
  @MainActor func testTheSettingsRowOffersShapesAndTellsTheComputer() throws {
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    let row = try XCTUnwrap(c.controllerSettings().first { $0.id == "labels" })
    XCTAssertEqual(row.title, "Button letters")
    XCTAssertEqual(row.options, [["auto", "Follow the game"], ["standard", "A at the bottom (Xbox style)"], ["classic", "B at the bottom (Nintendo style)"], ["playstation", "Shapes (PlayStation style)"]])
    XCTAssertLessThanOrEqual(row.help.utf16.count, 160); XCTAssertTrue(row.help.contains("shapes"))
    // The option in the report is how a computer learns that this phone draws shapes.
    let report = try XCTUnwrap(row.report), options = try XCTUnwrap(report["options"] as? [[String]])
    XCTAssertTrue(options.contains(["playstation", "Shapes (PlayStation style)"])); XCTAssertEqual(report["value"] as? String, "auto")
    for option in options { XCTAssertLessThanOrEqual(option[0].utf16.count, 32); XCTAssertLessThanOrEqual(option[1].utf16.count, 48) }
    // The row cycles through all four on the LCD and stores the id.
    var seen = [String]()
    for _ in 0..<4 { row.row.action(1); seen.append(UserDefaults.standard.string(forKey: "controller-labels") ?? "") }
    XCTAssertEqual(seen, ["standard", "classic", "playstation", "auto"])
    row.row.action(-1); XCTAssertEqual(UserDefaults.standard.string(forKey: "controller-labels"), "playstation")
    XCTAssertEqual(row.row.value?(), "Shapes (PlayStation style)"); XCTAssertEqual(c.pad.labelSet, .playstation)
    // A computer may set it, and only to a value the row offers.
    c.applyControllerSettings(["labels": "standard"]); XCTAssertEqual(c.pad.labelSet, .standard)
    c.applyControllerSettings(["labels": "playstation"]); XCTAssertEqual(c.pad.labelSet, .playstation)
    for bad in ["shapes", "PlayStation", "ps", ""] as [Any] + [7, ["playstation"]] {
      c.applyControllerSettings(["labels": bad]); XCTAssertEqual(UserDefaults.standard.string(forKey: "controller-labels"), "playstation")
    }
    XCTAssertEqual(c.controllerSettings().first { $0.id == "labels" }?.report?["value"] as? String, "playstation")
    // Every shape of controller lists the row.
    let mode = ControllerMode.saved; defer { ControllerMode.saved = mode }
    for shape in ControllerMode.allCases {
      ControllerMode.saved = shape
      XCTAssertTrue(c.controllerSettings().contains { $0.id == "labels" && $0.options.contains { $0[0] == "playstation" } }, shape.rawValue)
    }
  }

  @MainActor func testFollowTheGameFollowsWhatGamesSeeOnTheComputer() throws {
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close(); c.pad.mirror?.removeFromSuperview() }
    func shown() -> [String] { (0..<4).map(c.pad.letter) }
    let xbox = ["face.south": "A", "face.east": "B", "face.west": "X", "face.north": "Y"]
    let nintendo = ["face.south": "B", "face.east": "A", "face.west": "Y", "face.north": "X"]
    // Follow the game. PlayStation gives shapes, Xbox gives A at the bottom, Nintendo B at the bottom.
    c.render(["kind": "gamepad", "labels": "playstation", "faceLabels": xbox, "completeControls": true])
    XCTAssertEqual(c.pad.labelSet, .playstation); XCTAssertEqual(shown(), ["Cross", "Circle", "Square", "Triangle"])
    c.render(["kind": "gamepad", "labels": "standard", "faceLabels": xbox, "completeControls": true])
    XCTAssertEqual(c.pad.labelSet, .standard); XCTAssertEqual(shown(), ["A", "B", "X", "Y"])
    c.render(["kind": "gamepad", "labels": "standard", "faceLabels": nintendo, "completeControls": true])
    XCTAssertEqual(shown(), ["B", "A", "Y", "X"])
    c.render(["kind": "gamepad", "labels": "playstation"]); XCTAssertEqual(shown(), ["Cross", "Circle", "Square", "Triangle"], "A game may suggest shapes without letters")
    // A letter choice on the phone keeps letters although the computer says PlayStation.
    c.applyControllerSettings(["labels": "standard"])
    c.render(["kind": "gamepad", "labels": "playstation", "faceLabels": xbox, "completeControls": true])
    XCTAssertEqual(c.pad.labelSet, .standard); XCTAssertEqual(shown(), ["A", "B", "X", "Y"])
    c.applyControllerSettings(["labels": "classic"]); XCTAssertEqual(c.pad.labelSet, .classic)
    c.render(["kind": "gamepad", "labels": "playstation"]); XCTAssertEqual(shown(), ["B", "A", "Y", "X"])
    // Shapes chosen on the phone show with an Xbox or Nintendo computer too.
    c.applyControllerSettings(["labels": "playstation"])
    c.render(["kind": "gamepad", "labels": "standard", "faceLabels": xbox, "completeControls": true])
    XCTAssertEqual(shown(), ["Cross", "Circle", "Square", "Triangle"])
    c.render(["kind": "gamepad", "labels": "classic"]); XCTAssertEqual(shown(), ["Cross", "Circle", "Square", "Triangle"])
    // A remapped button shows the shape of what it sends; other targets stay words.
    c.render(["kind": "gamepad", "labels": "playstation", "faceLabels": ["face.south": "Y", "face.east": "L2", "face.west": "X", "face.north": "A"]])
    XCTAssertEqual(shown(), ["Triangle", "L2", "Square", "Cross"])
    // The wheel and the flight stick are the same controller.
    let wheel = WheelView(), flight = FlightView()
    c.pad.mirror = wheel; XCTAssertEqual(wheel.labelSet, .playstation); XCTAssertEqual((0..<4).map(wheel.letter), ["Triangle", "L2", "Square", "Cross"])
    c.pad.mirror = flight; XCTAssertEqual((0..<4).map(flight.letter), ["Triangle", "L2", "Square", "Cross"])
    c.applyControllerSettings(["labels": "standard"]); XCTAssertEqual(flight.labelSet, .standard); XCTAssertEqual(flight.letter(0), "Y")
    // A Remote view suggests the set too, and its keys follow.
    c.applyControllerSettings(["labels": "auto"]); c.pad.mirror = nil
    c.render(["kind": "remote", "labels": "playstation"])
    let remote = try XCTUnwrap(c.pad.mirror as? RemoteView, "A Remote view shows the Remote")
    XCTAssertEqual(c.pad.labelSet, .playstation); XCTAssertEqual(remote.keyLegends, [.shape(.cross), .shape(.circle)])
    c.render(["kind": "remote", "labels": "standard"]); XCTAssertEqual(remote.keyLegends, [.text("A"), .text("B")])
    c.applyControllerSettings(["labels": "playstation"]); XCTAssertEqual(remote.keyLegends, [.shape(.cross), .shape(.circle)])
    c.applyControllerSettings(["labels": "auto"])
    // Leaving the game returns to the player's own marking.
    c.render(["kind": "gamepad", "labels": "playstation"]); XCTAssertEqual(c.pad.labelSet, .playstation)
  }

  @MainActor private func painted(_ screen: LCDScreen) -> [String] {
    screen.frame = CGRect(x: 0, y: 0, width: 460, height: 290)
    _ = UIGraphicsImageRenderer(size: screen.bounds.size).image { screen.layer.render(in: $0.cgContext) }
    return screen.paintedLines.map(\.text)
  }
  @MainActor func testTheMenuDrawsAGreenOKKeyAndARedBackKey() throws {
    // Kaan, 18 Dec 2026: "on Menu - don't have X O - have YES / BACK etc. - or maybe icons - like
    // a back icon - confirm icon - on the green one a confirm icon - on the red one a back /
    // cancel icon". The hint draws the two keys, the same for letters and for shapes.
    let adjustable = LCDMenu(title: "Settings", rows: [LCDMenu.Row(title: "Shape", value: { "Gamepad" }, help: "Help") { _ in }])
    let plain = LCDMenu(title: "Finish", rows: [LCDMenu.Row(title: "Classic") { _ in }])
    XCTAssertTrue(adjustable.navigationHint.hasSuffix(" CHANGE   ✓ OK   ↩ BACK"), adjustable.navigationHint)
    XCTAssertTrue(plain.navigationHint.hasSuffix(" MOVE   ✓ CHOOSE   ↩ BACK"), plain.navigationHint)
    XCTAssertEqual(MenuKeyIcon.confirm.cap, UIColor.hex("#24884a")); XCTAssertEqual(MenuKeyIcon.back.cap, UIColor.hex("#d93a3f"))
    XCTAssertEqual(LCDKey.menu(.confirm).ink, .white); XCTAssertEqual(LCDKey.menu(.back).name, "Back")
    // The real settings menu on the real console.
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.pad.onMenu?()
    let screen = c.pad.screen, menu = try XCTUnwrap(screen.menu)
    // The LCD records the line as words with single spaces, each key as its mark.
    func words(_ hint: String) -> String { hint.split(separator: " ").joined(separator: " ") }
    XCTAssertTrue(painted(screen).contains(words(menu.navigationHint)), "\(painted(screen))")
    let at = try XCTUnwrap(menu.rows.firstIndex { $0.title == "Button letters" })
    menu.cursor = at
    for _ in 0..<3 { screen.adjust(1) }
    XCTAssertEqual(c.pad.labelSet, .playstation)
    let now = try XCTUnwrap(c.pad.screen.menu), lines = painted(c.pad.screen)
    XCTAssertEqual(now.rows[now.cursor].title, "Button letters", "Changing the row keeps the cursor on it")
    XCTAssertTrue(lines.contains(words(now.navigationHint)), "Shapes draw the same two keys: \(lines)")
    XCTAssertTrue(lines.contains { $0.contains("SHAPES (PLAYSTATION STYLE)") }, "\(lines)")
    XCTAssertFalse(lines.contains { $0.contains("CROSS OK") || $0.contains("CIRCLE BACK") || $0.contains(" A OK") || $0.contains("B BACK") }, "\(lines)")
    // The hint keeps a readable size and its own width.
    let hint = try XCTUnwrap(c.pad.screen.paintedLines.first { $0.text.contains("✓ OK") })
    XCTAssertLessThanOrEqual(hint.rect.width, hint.box.width + 0.5); XCTAssertGreaterThanOrEqual(hint.size, 8)
    // The console's two keys: OK (green, accepts: the bottom one with shapes) and Back (red).
    XCTAssertTrue(c.pad.console)
    XCTAssertEqual(c.pad.menuIcon(2), .confirm); XCTAssertEqual(c.pad.menuIcon(1), .back); XCTAssertNil(c.pad.menuIcon(0)); XCTAssertNil(c.pad.menuIcon(3))
    let consoleKeys = try XCTUnwrap(c.pad.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(consoleKeys.first { $0.accessibilityIdentifier == "face.south" }?.accessibilityLabel, "OK")
    XCTAssertEqual(consoleKeys.first { $0.accessibilityIdentifier == "face.east" }?.accessibilityLabel, "Back")
    // A menu without help says how to open a row, naming the OK key as the hint draws it.
    let bare = LCDMenu(title: "My computers", rows: [LCDMenu.Row(title: "Scan a new one") { _ in }])
    XCTAssertEqual(c.pad.screen.menuHelp(bare), "Choose a row, then press OK.")
    // With B at the bottom (Nintendo style) the right key accepts, so it is the green one.
    c.applyControllerSettings(["labels": "classic"])
    XCTAssertEqual(c.pad.menuIcon(1), .confirm); XCTAssertEqual(c.pad.menuIcon(2), .back)
    let classic = try XCTUnwrap(c.pad.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(classic.first { $0.accessibilityIdentifier == "face.east" }?.accessibilityLabel, "OK")
    XCTAssertEqual(classic.first { $0.accessibilityIdentifier == "face.south" }?.accessibilityLabel, "Back")
  }

  @MainActor func testTheHomeFooterDrawsTheKeyThatPlays() throws {
    // Kaan, 18 Dec 2026: "when I have the X O square triangle setup - it says A to play on
    // COMPUTER_NAME - it should say X - and maybe have that digit coloured on the LCD".
    let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
    pad.skinName = "classic"
    pad.labelSet = .playstation
    XCTAssertEqual(pad.playKey.mark, .legend(.shape(.cross))); XCTAssertEqual(pad.playKey.cap, pad.theme.buttons[2]); XCTAssertEqual(pad.playKey.ink, pad.theme.labels[2])
    pad.labelSet = .standard
    XCTAssertEqual(pad.playKey.mark, .legend(.text("A"))); XCTAssertEqual(pad.playKey.cap, pad.theme.buttons[2])
    pad.labelSet = .classic
    XCTAssertEqual(pad.playKey.mark, .legend(.text("A"))); XCTAssertEqual(pad.playKey.cap, pad.theme.buttons[1], "B at the bottom: the right key, A, plays")
    // On the glass: the key's picture, then the words; a screen reader hears its name.
    pad.labelSet = .playstation
    pad.screen.prompt = LCDPrompt(title: "Scan QR code", detail: "on your game or computer", footer: "play on Studio Mac", footerKey: true)
    let lines = painted(pad.screen)
    XCTAssertTrue(lines.contains("✕ PLAY ON STUDIO MAC"), "\(lines)")
    XCTAssertFalse(lines.contains { $0.hasPrefix("A ") }, "\(lines)")
    XCTAssertTrue(pad.screen.accessibilityLabel?.contains("Cross: play on Studio Mac") == true, pad.screen.accessibilityLabel ?? "")
    // The bay writes the footer that way.
    let bay = PairingBay(screen: pad.screen)
    bay.lastComputer = "Studio Mac"; bay.show(.pair)
    XCTAssertEqual(pad.screen.prompt?.footer, "play on Studio Mac"); XCTAssertEqual(pad.screen.prompt?.footerKey, true)
    // The computer's name goes with the words, for the name rule; English capitals as before.
    XCTAssertEqual(pad.screen.prompt?.names, ["Studio Mac"])
    XCTAssertTrue(painted(pad.screen).contains("✕ PLAY ON STUDIO MAC"))
    bay.show(.waiting("Bumper Circuit", isName: true)); XCTAssertEqual(pad.screen.prompt?.names, ["Bumper Circuit"])
    bay.show(.waiting(tr("Your game"))); XCTAssertEqual(pad.screen.prompt?.names, [])
    // The wheel, the flight stick and the Remote draw their own key.
    let wheel = WheelView(frame: CGRect(x: 0, y: 0, width: 874, height: 402)), flight = FlightView(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
    for surface in [wheel, flight] as [DrawnSurface] { surface.theme = PadTheme.named("classic"); surface.labelSet = .classic }
    XCTAssertEqual(wheel.playKey?.mark, .legend(.text("A"))); XCTAssertEqual(wheel.playKey?.cap, wheel.theme.buttons[1])
    XCTAssertEqual(flight.playKey?.mark, .legend(.text("A")))
    flight.labelSet = .playstation
    XCTAssertEqual(flight.playKey?.mark, .legend(.text("FIRE")), "FIRE sends the bottom button")
    let remote = RemoteView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)); remote.configure(view: [:])
    remote.labelSet = .classic; XCTAssertEqual(remote.playKey.mark, .legend(.text("A")), "The Remote's main key plays, for both letter choices")
    remote.labelSet = .playstation; XCTAssertEqual(remote.playKey.mark, .legend(.shape(.cross)))
  }

  @MainActor func testMenusAcceptWithCrossAndGoBackWithCircle() throws {
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.applyControllerSettings(["labels": "playstation"])
    c.pad.onMenu?()
    let menu = try XCTUnwrap(c.pad.screen.menu)
    menu.cursor = try XCTUnwrap(menu.rows.firstIndex { $0.title == "My computers" })
    func press(_ button: Int) { var down = Controls(); down.buttons[button] = 1; c.pad.onInput?(down); c.pad.onInput?(Controls()) }
    press(0)
    XCTAssertNotEqual(c.pad.screen.menu?.title, "Menu", "Cross, the bottom button, opens the row")
    press(1)
    // One step back from the list of computers is the menu, on the row it was opened from.
    XCTAssertEqual(c.pad.screen.menu?.title, "Menu", "Circle, the right button, goes back one step")
    XCTAssertEqual(c.pad.screen.menu.map { $0.rows[$0.cursor].title }, "My computers")
    XCTAssertTrue(c.pad.console)
    press(1)
    XCTAssertFalse(c.pad.console, "Circle again closes the menu")
  }

  @MainActor func testSpokenNamesHelpAndHintsUseTheShapesNames() throws {
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close(); c.pad.mirror?.removeFromSuperview() }
    c.applyControllerSettings(["labels": "playstation"])
    c.render(["kind": "gamepad", "completeControls": true, "captions": ["face.south": "Jump", "face.north": "Triangle"]])
    func names(_ view: UIView) -> [String: String] {
      Dictionary((view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.compactMap { e in e.accessibilityIdentifier.map { ($0, e.accessibilityLabel ?? "") } }, uniquingKeysWith: { first, _ in first })
    }
    var spoken = names(c.pad)
    XCTAssertEqual(spoken["face.south"], "Cross, Jump", "The game's caption follows the shape's name")
    XCTAssertEqual(spoken["face.east"], "Circle"); XCTAssertEqual(spoken["face.west"], "Square")
    XCTAssertEqual(spoken["face.north"], "Triangle", "A caption that only repeats the name is not said twice")
    c.applyControllerSettings(["labels": "standard"]); spoken = names(c.pad)
    XCTAssertEqual(spoken["face.south"], "Button A, Jump"); XCTAssertEqual(spoken["face.north"], "Button Y, Triangle")
    c.applyControllerSettings(["labels": "playstation"])
    let wheel = WheelView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)); c.pad.mirror = wheel; wheel.layoutIfNeeded()
    XCTAssertEqual((0..<4).map { names(wheel)["wheel.button\($0)"] }, ["Cross", "Circle", "Square", "Triangle"])
    // Practice calls the button by name and draws it.
    let game = PadPractice(legend: { FaceLabels.legend($0, set: .playstation, custom: nil) }, target: 3)
    XCTAssertEqual(game.call, "PRESS TRIANGLE")
    XCTAssertEqual(PadPractice(legend: { FaceLabels.legend($0, set: .classic, custom: nil) }, target: 0).call, "PRESS B")
    XCTAssertEqual(PadPractice(legend: { FaceLabels.legend($0, set: .playstation, custom: nil) }, target: 12).call, "PRESS UP")
    // It never asks for a button the gamepad was built without.
    func asked(_ playable: Set<Int>?) -> Set<String> {
      Set((0..<200).map { _ in PadPractice(legend: { FaceLabels.legend($0, set: .classic, custom: nil) }, playable: playable).call })
    }
    XCTAssertEqual(asked([0, 1]), ["PRESS A", "PRESS B"]); XCTAssertEqual(asked(nil).count, 8); XCTAssertEqual(asked([]).count, 8)
    let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 874, height: 402)); pad.layoutIfNeeded()
    pad.twoButtons = true; XCTAssertEqual(pad.playableButtons, [0, 1, 12, 13, 14, 15])
    pad.twoButtons = false; pad.completeControls = true; XCTAssertEqual(pad.playableButtons, [0, 1, 2, 3, 12, 13, 14, 15])
    pad.console = true; XCTAssertEqual(pad.playableButtons, [0, 1, 2, 3, 12, 13, 14, 15], "The menu's hardware does not count")
    let lcd = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160)).image { game.draw($0.cgContext, CGRect(x: 0, y: 0, width: 240, height: 160), ink: .black, glow: false) }
    XCTAssertNotNil(lcd.cgImage)
    // The Remote's help and motion notices name its keys as they are drawn.
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    ControllerMode.saved = .remote
    var rows = c.controllerSettings()
    XCTAssertEqual(rows.first { $0.id == "buttons" }?.help, "One large Cross button, or Cross and Circle beside your thumb.")
    XCTAssertEqual(rows.first { $0.id == "stick" }?.help, "Add a thumbstick beside Cross and Circle.")
    c.applyControllerSettings(["labels": "classic"]); rows = c.controllerSettings()
    XCTAssertEqual(rows.first { $0.id == "buttons" }?.help, "One large A button, or A and B beside your thumb.")
    XCTAssertEqual(ConnectionIssue.make("M3").action, "Drag to aim, or use A, B and the optional stick.")
    XCTAssertEqual(ConnectionIssue.make("M3", keys: ("Cross", "Circle")).action, "Drag to aim, or use Cross, Circle and the optional stick.")
    XCTAssertEqual(ConnectionIssue.make("M2", keys: ("Cross", "Circle")).action, "Allow Motion & Fitness in Settings, or drag to aim and press Cross.")
    XCTAssertEqual(ConnectionIssue.make("M4", keys: ("Cross", "Circle")).action, "Move the phone. If aim stays still, drag to aim and press Cross.")
    XCTAssertEqual(ConnectionIssue.make("M5", keys: ("Cross", "Circle")).action, "Switch to Remote to enable motion, or use Cross and the optional stick.")
    // A notice already on screen follows the choice.
    c.session.showIssue(.make("M3"))
    c.applyControllerSettings(["labels": "playstation"])
    XCTAssertEqual(c.session.issue?.action, "Drag to aim, or use Cross, Circle and the optional stick.")
    c.session.showIssue(nil)
    // The guide explains the choice in words.
    let guide = try XCTUnwrap(SettingsGuide.sections.flatMap(\.items).first { $0.name == "Button letters" })
    for word in ["Cross", "Circle", "Square", "Triangle", "PlayStation"] { XCTAssertTrue(guide.text.contains(word), word) }
  }

  // MARK: Older computers

  @MainActor func testOlderComputersSeeOneMoreOptionAndKeepTheirLetters() throws {
    let folder = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "CompatibilityHosts", withExtension: nil))
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    XCTAssertGreaterThanOrEqual(files.count, 5)
    XCTAssertTrue(files.contains { $0.lastPathComponent == "desktop-1.12.0.json" }, "The newest released desktop is replayed too")
    var views = 0
    for file in files {
      let artifact = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]), name = file.lastPathComponent
      let frames = try XCTUnwrap(artifact["frames"] as? [[String: Any]])
      let recorded = frames.filter { $0["direction"] as? String == "host" }.compactMap { ($0["json"] as? [String: Any]) }
        .filter { $0["type"] as? String == "view" }.compactMap { $0["view"] as? [String: Any] }.filter { $0["kind"] as? String == "gamepad" }
      XCTAssertFalse(recorded.isEmpty, name)
      for preference in ["auto", "standard", "classic", "playstation"] {
        UserDefaults.standard.set(preference, forKey: "controller-labels")
        let c = GameViewController(); c.loadViewIfNeeded()
        for view in recorded {
          // A released computer never says "playstation".
          XCTAssertNotEqual(view["labels"] as? String, "playstation", name)
          c.render(view); views += 1
          let sent = FaceLabels.of(view["faceLabels"]), shown = (0..<4).map { c.pad.legend($0) }
          if preference == "playstation" {
            // The player's own choice needs nothing from the computer.
            XCTAssertEqual(c.pad.labelSet, .playstation, name)
            XCTAssertEqual(shown, (0..<4).map { FaceLegend.of(sent?[$0] ?? ["A", "B", "X", "Y"][$0], set: .playstation) }, name)
          } else {
            // Letters exactly as before this option existed.
            let standard = preference == "standard" || preference == "auto" && view["labels"] as? String == "standard"
            XCTAssertEqual(shown, (0..<4).map { FaceLegend.text(FaceLabels.letter($0, standard: standard, custom: sent)) }, name + " " + preference)
          }
        }
        // What this phone reports stays inside the limits those computers check.
        let rows = c.controllerSettings().compactMap(\.report)
        XCTAssertLessThanOrEqual(rows.count, 32, name)
        for row in rows {
          let options = try XCTUnwrap(row["options"] as? [[String]]), value = try XCTUnwrap(row["value"] as? String)
          XCTAssertTrue((1...96).contains(options.count)); XCTAssertTrue(options.contains { $0[0] == value })
          XCTAssertTrue(options.allSatisfy { $0[0].utf16.count <= 32 && !$0[1].isEmpty })
        }
        XCTAssertEqual(rows.first { $0["id"] as? String == "labels" }?["value"] as? String, preference, name)
        c.session.close()
      }
    }
    print("SHAPES replay: \(files.count) recorded desktop releases, \(views) views drawn under four choices")
  }

  // MARK: Pictures

  /// Pictures for a person to look at; the labels report it also reads is checked by the
  /// settings test above.
  @MainActor func testCaptureShapesEvidence() throws {
    try TestPictures.required()
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("ShapesEvidence")
    try? FileManager.default.removeItem(at: dir)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func save(_ view: UIView, _ name: String) throws { try image(view).pngData()!.write(to: dir.appendingPathComponent(name + ".png")) }
    let triggers = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = triggers }
    for finish in ["classic", "brick", "graphite", "snow", "neon", "lava", "sunflower", "cobalt"] {
      for layout in ["full-inner", "classic"] {
        let p = pad(layout) { $0.skinName = finish }; p.labelSet = .playstation
        try save(p, "pad-" + layout + "-" + finish)
      }
      let w = WheelView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)); w.effects = false; w.theme = PadTheme.named(finish); w.labelSet = .playstation
      try save(w, "wheel-" + finish)
      let f = FlightView(frame: CGRect(x: 0, y: 0, width: 1000, height: 460)); f.effects = false; f.theme = PadTheme.named(finish); f.labelSet = .playstation
      try save(f, "flight-" + finish)
      for hand in ["right", "left"] {
        UserDefaults.standard.set(hand, forKey: "remote.hand"); UserDefaults.standard.set(2, forKey: "remote.buttons"); UserDefaults.standard.set(true, forKey: "remote.stick")
        let r = RemoteView(frame: CGRect(x: 0, y: 0, width: 450, height: 900)); r.testSafeAreaInsets = .zero; r.effects = false
        r.theme = PadTheme.named(finish); r.configure(view: [:]); r.labelSet = .playstation
        try save(r, "remote-" + hand + "-" + finish)
      }
    }
    for layout in ["two-buttons", "stick", "full-top", "full-off", "console"] {
      let p = pad(layout) { $0.skinName = "classic" }; p.labelSet = .playstation
      if layout == "console" { p.screen.menu = LCDMenu(title: "Settings", rows: [
        LCDMenu.Row(title: "Shape", value: { "Gamepad" }, help: "Gamepad, wheel, flight stick or one-handed motion Remote.") { _ in },
        LCDMenu.Row(title: "Button letters", value: { "Shapes (PlayStation style)" }, help: "Xbox puts A at the bottom, Nintendo puts B there, PlayStation shows shapes. Only the print changes.") { _ in }]); p.screen.menu?.cursor = 1 }
      try save(p, "pad-" + layout + "-classic")
    }
    // The same pad with letters, for a side-by-side.
    let letters = pad("full-inner") { $0.skinName = "classic" }; letters.labelSet = .standard
    try save(letters, "pad-full-inner-classic-letters")
    // A computer that swapped two buttons and sends a shoulder from a third.
    let remapped = pad("full-inner") { $0.skinName = "classic" }; remapped.labelSet = .playstation; remapped.faceLabels = ["B", "A", "L2", "Y"]
    try save(remapped, "pad-full-inner-classic-remapped")
    // What this phone reports to a computer with Shapes chosen, for the replay through older computers.
    UserDefaults.standard.set("playstation", forKey: "controller-labels")
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    let rows = c.controllerSettings().compactMap(\.report)
    XCTAssertEqual(rows.first { $0["id"] as? String == "labels" }?["value"] as? String, "playstation")
    try JSONSerialization.data(withJSONObject: ["settings": rows], options: [.prettyPrinted, .sortedKeys]).write(to: dir.appendingPathComponent("ios-settings.json"))
    print("SHAPES evidence: \(dir.path)")
  }
}
