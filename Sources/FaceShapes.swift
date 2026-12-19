import UIKit

/// The four shapes of "Shapes (PlayStation style)", as outlines the painters fill exactly like a
/// letter's glyph: same ink, same glow, same inner shadow. Nothing here is a typed character.
///
/// Geometry (shared with the browser controller and Android): centre lines in units of the face
/// cap's radius, stroked with round caps and round joins.
/// - Cross: two strokes between (-0.31, -0.31) and (0.31, 0.31), and (-0.31, 0.31) and (0.31, -0.31).
/// - Circle: centre-line radius 0.37.
/// - Square: centre-line half side 0.31.
/// - Triangle: pointing up, centre-line circumradius 0.42.
/// Each shape's centre of mass is the cap's centre. For the triangle that is its centroid, not
/// the middle of its bounding box: the apex sits 0.42 above the centre, the base 0.21 below.
enum FaceShapePath {
  static let crossReach: CGFloat = 0.31, circleRadius: CGFloat = 0.37, squareHalf: CGFloat = 0.31, triangleRadius: CGFloat = 0.42
  /// Face letters are drawn at this many cap radii, so a shape that replaces a letter of font
  /// size `s` is sized for a cap of radius `s / letterSize`.
  static let letterSize: CGFloat = 1.02

  private static var stems: [String: CGFloat] = [:]
  private static let lock = NSLock()
  /// The stem of a letter font at its size: the width of its capital I, which is one plain stem
  /// in the rounded and sans faces the controller prints with. The shapes are stroked this wide,
  /// so they weigh the same as the letters they replace.
  static func stem(_ font: UIFont) -> CGFloat {
    let key = font.fontName + "|" + String(format: "%.2f", font.pointSize)
    lock.lock(); defer { lock.unlock() }
    if let known = stems[key] { return known }
    let width = Paint.glyphs("I", font: font, center: .zero).boundingBoxOfPath.width
    // A face without the glyph falls back to the weight the contract names.
    let stem = width.isFinite && width > 0 ? width : font.pointSize / letterSize * 0.15
    stems[key] = stem
    return stem
  }

  /// The shape that takes the place of a letter set in `font`, centred on `center`.
  static func outline(_ shape: FaceShape, center: CGPoint, letterFont font: UIFont) -> CGPath {
    outline(shape, center: center, unit: font.pointSize / letterSize, stroke: stem(font))
  }

  /// The filled outline of a shape whose centre lines are stroked `stroke` wide. `unit` is the
  /// cap's radius (or, for smaller lettering, the letter size divided by `letterSize`).
  /// One closed outline per edge with holes wound the other way, so the path fills the same
  /// under either fill rule and never overlaps itself.
  static func outline(_ shape: FaceShape, center c: CGPoint, unit u: CGFloat, stroke w: CGFloat) -> CGPath {
    let p = CGMutablePath(), h = w / 2
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x, y: c.y + y) }
    switch shape {
    case .circle:
      // A ring: the outer edge one way round, the inner edge the other. Each is a whole turn
      // given by its sweep, since a start and end angle a full turn apart name no direction.
      let r = circleRadius * u
      p.move(to: at(r + h, 0))
      p.addRelativeArc(center: c, radius: r + h, startAngle: 0, delta: 2 * .pi)
      p.closeSubpath()
      if r > h {
        p.move(to: at(r - h, 0))
        p.addRelativeArc(center: c, radius: r - h, startAngle: 0, delta: -2 * .pi)
        p.closeSubpath()
      }
    case .square:
      // Round joins: the outer corners are arcs of radius h around the centre line's corners.
      let s = squareHalf * u, o = s + h, i = s - h
      p.move(to: at(0, -o))
      p.addArc(tangent1End: at(o, -o), tangent2End: at(o, 0), radius: h)
      p.addArc(tangent1End: at(o, o), tangent2End: at(0, o), radius: h)
      p.addArc(tangent1End: at(-o, o), tangent2End: at(-o, 0), radius: h)
      p.addArc(tangent1End: at(-o, -o), tangent2End: at(0, -o), radius: h)
      p.closeSubpath()
      if i > 0 {
        p.move(to: at(-i, -i)); p.addLine(to: at(-i, i)); p.addLine(to: at(i, i)); p.addLine(to: at(i, -i))
        p.closeSubpath()
      }
    case .triangle:
      // The outer edge of a round-joined stroke is the triangle of circumradius R + w with its
      // corners rounded by h; the inner edge is the sharp triangle of circumradius R - w.
      let R = triangleRadius * u
      func corner(_ radius: CGFloat, _ k: Int) -> CGPoint {
        let a = -CGFloat.pi / 2 + CGFloat(k) * 2 * .pi / 3
        return at(cos(a) * radius, sin(a) * radius)
      }
      let o = (0..<3).map { corner(R + w, $0) }
      p.move(to: CGPoint(x: (o[2].x + o[0].x) / 2, y: (o[2].y + o[0].y) / 2))
      p.addArc(tangent1End: o[0], tangent2End: o[1], radius: h)
      p.addArc(tangent1End: o[1], tangent2End: o[2], radius: h)
      p.addArc(tangent1End: o[2], tangent2End: o[0], radius: h)
      p.closeSubpath()
      if R > w {
        let n = (0..<3).map { corner(R - w, $0) }
        p.move(to: n[0]); p.addLine(to: n[2]); p.addLine(to: n[1])
        p.closeSubpath()
      }
    case .cross:
      // Two round-capped strokes as one outline: four arms around the centre, each ending in a
      // half circle, meeting in square inner corners.
      let reach = crossReach * u * 2.0.squareRoot()
      for k in 0..<4 {
        let a = CGFloat.pi / 4 + CGFloat(k) * .pi / 2
        let d = CGPoint(x: cos(a), y: sin(a)), n = CGPoint(x: -sin(a), y: cos(a))
        func on(_ along: CGFloat, _ across: CGFloat) -> CGPoint { at(d.x * along + n.x * across, d.y * along + n.y * across) }
        if k == 0 { p.move(to: on(h, -h)) } else { p.addLine(to: on(h, -h)) }
        p.addArc(tangent1End: on(reach + h, -h), tangent2End: on(reach + h, 0), radius: h)
        p.addArc(tangent1End: on(reach + h, h), tangent2End: on(reach, h), radius: h)
        p.addLine(to: on(h, h))
      }
      p.closeSubpath()
    }
    return p
  }

  /// How far the shape's ink reaches from its centre, for layout and tests.
  static func reach(_ shape: FaceShape, unit u: CGFloat, stroke w: CGFloat) -> CGFloat {
    switch shape {
    case .circle: return circleRadius * u + w / 2
    case .square: return squareHalf * u * 2.0.squareRoot() + w / 2
    case .triangle: return triangleRadius * u + w / 2
    case .cross: return crossReach * u * 2.0.squareRoot() + w / 2
    }
  }
}

/// The menu's two keys (Kaan, 18 Dec 2026: "don't have X O - have YES / BACK etc. - or maybe
/// icons ... on the green one a confirm icon - on the red one a back / cancel icon"): whatever
/// letters or shapes the buttons show in a game, in a menu the key that accepts is green with a
/// check mark and the key that goes back is red with a back arrow. The LCD draws the same keys
/// where it names them.
enum MenuKeyIcon: Equatable {
  case confirm, back
  /// A deep green and the pad's red: white marks on them read at a glance (contrast 4.4:1 and 4.6:1).
  var cap: UIColor { self == .confirm ? .hex("#24884a") : .hex("#d93a3f") }
  /// The key's name in words, for screen readers.
  var name: String { self == .confirm ? "OK" : "Back" }
  /// The same in the app's language.
  var shownName: String { self == .confirm ? tr("OK") : tr("Back") }
  /// How the key is written where text stands for it (tests, logs).
  var token: String { self == .confirm ? "✓" : "↩" }
  /// The back arrow, `s` being half its key's radius: a hooked shaft to stroke and a head to fill.
  /// The BACK key in MENU's place draws the same arrow.
  static func backArrow(center c: CGPoint, s: CGFloat) -> (shaft: CGPath, head: CGPath) {
    let shaft = CGMutablePath()
    shaft.move(to: CGPoint(x: c.x - s * 0.25, y: c.y + s * 0.7))
    shaft.addLine(to: CGPoint(x: c.x + s * 0.2, y: c.y + s * 0.7))
    shaft.addArc(center: CGPoint(x: c.x + s * 0.2, y: c.y + s * 0.15), radius: s * 0.55, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
    shaft.addLine(to: CGPoint(x: c.x - s * 0.55, y: c.y - s * 0.4))
    let head = CGMutablePath()
    head.addLines(between: [CGPoint(x: c.x - s, y: c.y - s * 0.4), CGPoint(x: c.x - s * 0.4, y: c.y - s * 0.85), CGPoint(x: c.x - s * 0.4, y: c.y + s * 0.05)])
    head.closeSubpath()
    return (shaft, head)
  }
  /// The mark as one filled outline on a cap of radius `r`, its lines `stroke` wide: as wide as
  /// the letter it replaces, like the four shapes.
  /// - Check mark: centre line through (-0.36, 0.02), (-0.10, 0.28) and (0.38, -0.26) cap radii.
  /// - Back arrow: the BACK key's arrow at s = 0.44 r (its ink's box is centred on the cap).
  func outline(center c: CGPoint, radius r: CGFloat, stroke w: CGFloat) -> CGPath {
    switch self {
    case .confirm:
      let tick = CGMutablePath()
      tick.move(to: CGPoint(x: c.x - 0.36 * r, y: c.y + 0.02 * r))
      tick.addLine(to: CGPoint(x: c.x - 0.10 * r, y: c.y + 0.28 * r))
      tick.addLine(to: CGPoint(x: c.x + 0.38 * r, y: c.y - 0.26 * r))
      // Normalised: the stroke's two legs overlap inside the corner, and an even-odd fill (the
      // engraved ink's inner shadow) would cut that overlap out as a dark notch.
      return tick.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 4).normalized()
    case .back:
      let arrow = Self.backArrow(center: c, s: 0.44 * r)
      return arrow.shaft.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 4).union(arrow.head)
    }
  }
}
