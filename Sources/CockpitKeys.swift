import UIKit
import CoreText

/// One mounting radius is 100 units, with positive y down. DRIFT and plain keys use the same black cap.
enum CockpitPaint {
  enum Kind {
    case plain, fire, boost, start

    init(_ look: CockpitButton.Look) {
      switch look {
      case .tire, .plain: self = .plain
      case .fire: self = .fire
      case .boost: self = .boost
      }
    }
    var size: CGFloat { self == .boost ? 54 : self == .start ? 65 : 73 }
    func faceRadius(down: Bool) -> CGFloat { size - (down ? 1.7 : 0) }
    var typeSize: CGFloat { self == .start ? 36 : self == .boost ? 19 : self == .fire ? 20.5 : 20 }
  }

  static func faceY(down: Bool) -> CGFloat { -1.5 + (down ? 2.2 : -4.3) }
  static let divisions = 50
  private static func rad(_ degrees: CGFloat) -> CGFloat { degrees * .pi / 180 }
  private static func at(_ r: CGFloat, _ degrees: CGFloat) -> CGPoint { CGPoint(x: cos(rad(degrees)) * r, y: sin(rad(degrees)) * r) }
  private static func disc(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil) }
  private static func arc(_ r: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.addRelativeArc(center: .zero, radius: r, startAngle: rad(from), delta: rad(to - from))
    return path
  }
  private static func fill(_ ctx: CGContext, _ path: CGPath, _ color: String) {
    ctx.addPath(path); ctx.setFillColor(UIColor.hex(color).cgColor); ctx.fillPath()
  }
  private static func stroke(_ ctx: CGContext, _ path: CGPath, _ color: String, _ width: CGFloat) {
    ctx.addPath(path); ctx.setStrokeColor(UIColor.hex(color).cgColor); ctx.setLineWidth(width); ctx.strokePath()
  }
  private static func vertical(_ ctx: CGContext, _ path: CGPath, _ r: CGFloat, _ colors: [String], _ stops: [CGFloat]? = nil) {
    Paint.linear(ctx, path, colors.map(UIColor.hex), from: CGPoint(x: 0, y: -r), to: CGPoint(x: 0, y: r), locations: stops)
  }
  private static func bevel(_ ctx: CGContext, _ r: CGFloat, _ width: CGFloat, _ span: CGFloat, _ colors: [String], _ stops: [CGFloat]? = nil) {
    let edge = disc(r).copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 1)
    vertical(ctx, edge, span, colors, stops)
  }
  private static func shadow(_ ctx: CGContext, _ blur: CGFloat, _ color: String) {
    ctx.setShadow(offset: .zero, blur: blur * hypot(ctx.ctm.a, ctx.ctm.b) / Paint.base, color: UIColor.hex(color).cgColor)
  }

  // MARK: Machining

  /// The two paths stay registered to the cap through a press.
  private static let grit: (light: CGPath, dark: CGPath) = {
    let light = CGMutablePath(), dark = CGMutablePath()
    var seed: UInt32 = 37
    func next() -> CGFloat {
      seed = seed &* 1664525 &+ 1013904223
      return CGFloat(seed) / 4294967296
    }
    for i in 0..<9245 {
      let x = (2 * next() - 1) * 86, y = (2 * next() - 1) * 86, size = 0.28 + next() * 0.51
      (i.isMultiple(of: 2) ? light : dark).addRect(CGRect(x: x, y: y, width: size, height: size))
    }
    return (light, dark)
  }()

  /// A gradient across a diameter casts two opposing reflections on the rim.
  private static func reflection(_ ctx: CGContext, _ path: CGPath, _ r: CGFloat, _ axis: CGFloat, _ spread: CGFloat, _ colors: [String], _ stops: [CGFloat]? = nil) {
    let end = at(r * sin(rad(spread)), axis + 90)
    Paint.linear(ctx, path, colors.map(UIColor.hex), from: CGPoint(x: -end.x, y: -end.y), to: end, locations: stops)
  }
  private static func steel(_ ctx: CGContext, _ r: CGFloat, width: CGFloat) {
    let face = disc(r)
    vertical(ctx, face, r, ["#c7cbd3", "#727783", "#9398a2", "#444750", "#777a82"], [0, 0.24, 0.5, 0.79, 1])
    reflection(ctx, face, r, 113, 42, ["#ffffff00", "#f3f4f7a6", "#ffffffef", "#ffffff8c", "#ffffff00"], [0, 0.35, 0.46, 0.64, 1])
    reflection(ctx, face, r, 152, 22, ["#06081000", "#06081099", "#06081000"])
    reflection(ctx, face, r, 59, 32, ["#ffffff00", "#ffffffd9", "#ffffff5c", "#ffffff00"], [0, 0.47, 0.6, 1])
    reflection(ctx, face, r, 12, 19, ["#ffffff00", "#ffffff72", "#ffffff00"])
    var i: CGFloat = 1
    while i < width {
      stroke(ctx, disc(r - i), i.truncatingRemainder(dividingBy: 2) < 1 ? "#13151b4d" : "#ffffff63", 0.3)
      i += 0.74
    }
    bevel(ctx, r - 0.52, 1.05, r, ["#ffffffef", "#ffffff66", "#141520ad"])
    stroke(ctx, disc(r - width + 0.9), "#0a0c1638", 0.5)
  }
  private static func screw(_ ctx: CGContext, x: CGFloat, angle: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: x, y: 63)
    ctx.scaleBy(x: 0.75, y: 0.75)
    vertical(ctx, disc(6.7), 7, ["#020205", "#111217", "#8c9096"])
    fill(ctx, disc(5.85), "#090a0d")
    vertical(ctx, disc(5.25), 5, ["#eceff5", "#83868f", "#44474e", "#8e9096"], [0, 0.34, 0.8, 1])
    Paint.radial(ctx, disc(4.25), [.hex("#494c54"), .hex("#83858b"), .hex("#5b5e66")], center: CGPoint(x: 0, y: -2), radius: 7)
    let socket = CGMutablePath()
    socket.addLines(between: (0..<6).map { at(2.9, angle + CGFloat($0) * 60) })
    socket.closeSubpath()
    ctx.saveGState()
    ctx.translateBy(x: 0, y: 0.55)
    fill(ctx, socket, "#ffffff88")
    ctx.restoreGState()
    vertical(ctx, socket, 2.5, ["#000104", "#101115", "#2e3137"])
    ctx.restoreGState()
  }

  /// Two flanks per cut. On the near half they continue down the wall of the collar.
  private static func knurl(_ ctx: CGContext, inner: CGFloat, count: Int) {
    let outer: CGFloat = 94.8, step = 360 / CGFloat(count), pitch = outer * .pi * 2 / CGFloat(count)
    let shade = CGMutablePath(), cut = CGMutablePath()
    func flank(_ path: CGMutablePath, _ angle: CGFloat) {
      let tip = at(outer, angle + step * 0.24)
      path.move(to: at(inner, angle))
      path.addLine(to: tip)
      if tip.y > 0 { path.addLine(to: CGPoint(x: tip.x, y: tip.y + 3.6 * tip.y / outer)) }
    }
    for i in 0..<count {
      flank(shade, CGFloat(i) * step)
      flank(cut, (CGFloat(i) + 0.36) * step)
    }
    ctx.saveGState()
    ctx.setLineJoin(.round)
    stroke(ctx, shade, "#080b14a6", pitch * 0.43)
    stroke(ctx, cut, "#ffffff61", pitch * 0.21)
    ctx.restoreGState()
  }

  private static func flange(_ ctx: CGContext, small: Bool, start: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: 2.6)
    vertical(ctx, disc(95), 95, ["#26272c", "#18191d", "#08090c"])
    ctx.restoreGState()
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -1.5)
    let rim: CGFloat = start ? 88 : 90.5, seat: CGFloat = start ? 76 : 82.5
    let face = disc(95)
    vertical(ctx, face, 95, ["#b3b6bb", "#656871", "#181b20", "#34363b"], [0, 0.31, 0.78, 1])
    reflection(ctx, face, 95, 120, 30, ["#ffffff00", "#ffffff57", "#ffffff00"])
    knurl(ctx, inner: rim - 1, count: start ? 96 : small ? 124 : 192)
    fill(ctx, disc(rim + 0.55), "#15171c")
    steel(ctx, rim, width: rim - seat)
    vertical(ctx, disc(seat + 1.1), seat, ["#45464b", "#15161b", "#f4f6fa"])
    ctx.restoreGState()
  }

  // MARK: Lamps and BOOST gauge

  private static func light(_ ctx: CGContext, _ path: CGPath, width: CGFloat, on: Bool, blur: CGFloat, idle: Bool = false) {
    ctx.saveGState()
    ctx.setLineCap(.round)
    stroke(ctx, path, "#010204", width + 2.4)
    if on {
      shadow(ctx, blur, idle ? "#fc243170" : "#f91924db")
      stroke(ctx, path, idle ? "#bc222b" : "#ff3039", width)
      stroke(ctx, path, idle ? "#ff6a65" : "#ffd1b6", width * 0.42)
    } else {
      stroke(ctx, path, "#393236", width)
    }
    ctx.restoreGState()
  }
  private static func slit(_ ctx: CGContext, on: Bool) {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: -8, y: 72)); path.addLine(to: CGPoint(x: 8, y: 72))
    ctx.saveGState()
    ctx.translateBy(x: 0, y: 1)
    ctx.setLineCap(.round)
    stroke(ctx, path, "#ffffff46", 6.1)
    ctx.restoreGState()
    light(ctx, path, width: 3.5, on: on, blur: 6)
  }

  private static func dial(_ value: Double) -> CGFloat { 130 + 280 * CGFloat(value) }
  private static func scalePlate(_ ctx: CGContext, needs: Double) {
    vertical(ctx, disc(82.5), 82, ["#37393e", "#191b20", "#111216", "#2b2c31"], [0, 0.35, 0.9, 1])
    stroke(ctx, disc(81.6), "#101115", 1.1)
    let track = arc(76.5, dial(0), dial(1))
    stroke(ctx, track, "#050608", 6.8)
    stroke(ctx, track, "#33363c", 4.6)
    let fine = CGMutablePath(), major = CGMutablePath(), index = dial(needs)
    for i in 0...divisions {
      let a = dial(Double(i) / Double(divisions)), mark = i.isMultiple(of: 5)
      if needs > 0 && abs(a - index) < (mark ? 6 : 4) { continue }
      let path = mark ? major : fine
      path.move(to: at(72.2, a)); path.addLine(to: at(mark ? 64.3 : 68, a))
    }
    stroke(ctx, fine, "#a3a6ab", 0.95)
    stroke(ctx, major, "#e1e3e6", 1.55)
    screw(ctx, x: -34, angle: 25)
    screw(ctx, x: 34, angle: 5)
    stroke(ctx, disc(61.7), "#ffffff4d", 0.85)
    fill(ctx, disc(61), "#08090c")
    if needs > 0 {
      let marker = CGMutablePath()
      marker.addLines(between: [at(74.2, index), at(63.4, index - 4.5), at(63.4, index + 4.5)])
      marker.closeSubpath()
      ctx.saveGState()
      ctx.setLineJoin(.round)
      stroke(ctx, marker, "#08090c", 2.1)
      ctx.restoreGState()
      Paint.linear(ctx, marker, [.white, .hex("#e8ebf1"), .hex("#9da0ab")], from: at(74, index), to: at(63, index), locations: [0, 0.72, 1])
    }
  }

  /// Only this stroke changes as a charge runs down.
  static func chargeArc(_ ctx: CGContext, charge: Double, on: Bool, burning: Bool) {
    guard charge > 0 else { return }
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -1.5)
    ctx.setLineCap(.butt)
    let path = arc(76.5, dial(0), dial(charge))
    if on { shadow(ctx, burning ? 7 : 4, burning ? "#ff1b23" : "#ff1b239a") }
    stroke(ctx, path, on ? (burning ? "#ff3039" : "#f6383e") : "#aeb3bb", 4.3)
    if on { stroke(ctx, path, burning ? "#fff3df" : "#ff8171", burning ? 2.5 : 1.55) }
    ctx.restoreGState()
  }

  /// The stationary collar includes the underside exposed below the moving face.
  static func collar(_ ctx: CGContext, kind: Kind, radius: CGFloat, needs: Double) {
    let start = kind == .start, size = kind.size
    flange(ctx, small: radius < 62, start: start)
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -1.5)
    if kind == .boost {
      scalePlate(ctx, needs: needs)
    } else {
      let bore: CGFloat = start ? 76 : 82.5
      vertical(ctx, disc(bore), bore, ["#17171c", "#08090b", "#313339"])
      stroke(ctx, disc(bore - 2.5), "#000000a0", 2)
      if start { light(ctx, disc(72.5), width: 4.4, on: true, blur: 5, idle: true) }
    }
    ctx.translateBy(x: 0, y: 3.7)
    let wall = disc(size)
    let colors = kind == .fire ?
      ["#41060a", "#931321", "#4e080f", "#680a13", "#8c111a", "#400408"] :
      ["#08090d", "#34363b", "#0c0d10", "#141519", "#2d3035", "#08090a"]
    Paint.linear(ctx, wall, colors.map(UIColor.hex), from: CGPoint(x: -size, y: 0), to: CGPoint(x: size, y: 0), locations: [0, 0.11, 0.38, 0.68, 0.9, 1])
    stroke(ctx, wall, "#00000099", 0.95)
    ctx.restoreGState()
  }

  static func lamps(_ ctx: CGContext, kind: Kind, down: Bool, lit: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -1.5)
    if kind == .boost { slit(ctx, on: lit) }
    if down {
      let start = kind == .start, lens = disc(start ? 72.5 : kind.size + 3.8)
      if lit {
        light(ctx, lens, width: start ? 6.6 : 3.5, on: true, blur: start ? 12 : 8)
      } else {
        // A press below the ignition mark exposes only the unlit diffuser.
        stroke(ctx, lens, "#0b0c0f", 5)
        stroke(ctx, lens, "#858993", 2.5)
      }
    }
    ctx.restoreGState()
  }

  // MARK: Face and legend

  private static func cap(_ ctx: CGContext, _ r: CGFloat, red: Bool, down: Bool, active: Bool) {
    let face = disc(r)
    vertical(ctx, face, r, red ?
      ["#ffc7ba", "#e64a49", "#941622", "#510910", "#a81d28"] :
      ["#bac0c7", "#727780", "#2a2d31", "#111216", "#3f4147"], [0, 0.15, 0.57, 0.89, 1])
    reflection(ctx, face, r, 112, 29, ["#ffffff00", red ? "#ffc7b359" : "#ffffff6b", "#ffffff00"])
    reflection(ctx, face, r, 47, 26, ["#ffffff00", red ? "#ffafa64a" : "#ffffff4f", "#ffffff00"])
    let crown = disc(r * 0.952)
    vertical(ctx, crown, r, red ?
      ["#df4443", "#ba1f29", "#91131b", "#670913"] :
      ["#4c4f55", "#27292f", "#232429", "#111216"])
    Paint.radial(ctx, crown, [.hex("#ffffff19"), .hex("#00000026"), .hex("#00000000"), .hex("#ffffff1c")],
      center: .zero, radius: r * 0.952, locations: [0.9, 0.93, 0.982, 1])
    stroke(ctx, disc(r * 0.931), red ? "#68081166" : "#03030655", 0.45)
    let b = r * 0.844, bowl = disc(b)
    vertical(ctx, bowl, b, red ?
      ["#650813", "#8f0f18", "#b91d27", "#d32f36", "#ed605a"] :
      ["#090a0d", "#17181d", "#212227", "#32353a", "#53565c"], [0, 0.14, 0.52, 0.9, 1])
    Paint.radial(ctx, bowl, [.hex("#00000000"), .hex("#00000000"), .hex("#00000012"), .hex("#00000036")],
      center: CGPoint(x: 0, y: b * 0.22), radius: b * 1.23, locations: [0, 0.52, 0.85, 1])
    Paint.radial(ctx, bowl, [.hex("#ffffff00"), .hex("#ffffff00"), .hex("#ffffff0c"), .hex("#00000017")],
      center: .zero, radius: b, locations: [0, 0.84, 0.97, 1])
    bevel(ctx, b, 0.82, b, ["#00000078", "#ffffff00", red ? "#ffb49b94" : "#ffffff60"], [0, 0.55, 1])
    ctx.saveGState()
    ctx.addPath(face); ctx.clip()
    fill(ctx, grit.light, "#ffffff0a")
    fill(ctx, grit.dark, "#0000001c")
    ctx.restoreGState()
    if down { vertical(ctx, face, r, ["#0000008a", "#00000030", "#00000033"]) }
    if active {
      Paint.radial(ctx, face, [.hex("#ff182400"), .hex("#ff352937"), .hex("#ff564f8c")], center: .zero, radius: r, locations: [0.89, 0.97, 1])
    }
  }

  /// Measure and print the same shaped line, including fallback fonts and colour glyphs. Tighten the
  /// tracking first, then reduce the type to 14 console units, then narrow it to the chord at its corners.
  static func legend(_ ctx: CGContext, _ mark: FaceLegend, size: CGFloat, radius: CGFloat, face: CGFloat, ink: UIColor, lit: Bool) {
    let room = face * 1.55, minimum = 14 * 100 / radius
    var px = max(minimum, size)
    ctx.saveGState()
    defer { ctx.restoreGState() }
    let shade = UIColor.hex("#000000b0")
    let draw: (Bool) -> Void
    switch mark {
    case .shape(let shape):
      let path = FaceShapePath.outline(shape, center: .zero, letterFont: Paint.rounded(px, .bold))
      draw = { edge in
        ctx.setFillColor((edge ? shade : ink).cgColor)
        ctx.addPath(path); ctx.fillPath()
      }
    case .text(let word):
      guard !word.isEmpty else { return }
      var tracking: CGFloat = 0.092
      func measure(_ color: UIColor) -> (line: CTLine, advance: CGFloat) {
        let font = UIFont(name: "ArialRoundedMTBold", size: px) ?? Paint.rounded(px, .bold)
        // Match the browser's 700 weight on the single-weight Arial Rounded face.
        let text = NSAttributedString(string: word, attributes: [.font: font, .kern: px * tracking,
          .strokeWidth: -100.0 / 24, .strokeColor: color, .foregroundColor: color])
        let line = CTLineCreateWithAttributedString(text)
        return (line, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
      }
      var measured = measure(ink)
      if measured.advance > room {
        tracking = max(0.025, 0.092 * room / measured.advance)
        measured = measure(ink)
        px = max(minimum, min(px, px * room / measured.advance))
        measured = measure(ink)
      }
      let line = measured.line, edgeLine = measure(shade).line
      var box = CTLineGetImageBounds(line, nil)
      if box.isEmpty { box = CTLineGetBoundsWithOptions(line, []) }
      guard !box.isEmpty else { return }
      let limit = 0.805 * face
      let heightScale = min(1, 1.6 * limit / box.height)
      let half = box.height * heightScale / 2
      let chord = 2 * sqrt(max(1, limit * limit - half * half))
      let widthScale = min(heightScale, min(room, chord) / max(box.width, measured.advance))
      draw = { edge in
        ctx.saveGState()
        ctx.setLineJoin(.round)
        ctx.scaleBy(x: widthScale, y: -heightScale)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: -box.midX, y: -box.midY)
        CTLineDraw(edge ? edgeLine : line, ctx)
        ctx.restoreGState()
      }
    }
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -0.85)
    draw(true)
    ctx.restoreGState()
    if lit { shadow(ctx, 3.8, "#fafcff66") }
    draw(false)
  }

  static func face(_ ctx: CGContext, kind: Kind, radius: CGFloat, mark: FaceLegend, down: Bool, lit: Bool) {
    let red = kind == .fire, r = kind.faceRadius(down: down)
    ctx.saveGState()
    ctx.translateBy(x: 0, y: faceY(down: down))
    cap(ctx, r, red: red, down: down, active: down && lit)
    let ink: UIColor = lit ? .white : .hex(kind == .boost ? "#878a90" : red ? "#f5e6e2" : "#cdd0d4")
    legend(ctx, mark, size: kind.typeSize, radius: radius, face: r, ink: ink, lit: lit)
    ctx.restoreGState()
  }
}

/// Only the cap's explicit travel animates.
final class StillLayer: CALayer {
  override func action(forKey event: String) -> CAAction? { nil }
}

/// The browser eases the remaining gap with a 90 ms time constant. Finish the last
/// thousandth exactly so a stationary gauge never keeps its display link alive.
struct ChargeLine {
  private(set) var value: Double
  private(set) var target: Double
  var moves: Bool { value != target }

  init(_ charge: Double) { value = charge; target = charge }
  mutating func follow(_ charge: Double, reduceMotion: Bool) {
    target = charge
    if reduceMotion { value = charge }
  }
  mutating func step(_ dt: Double) {
    guard moves, dt > 0 else { return }
    let gap = (target - value) * exp(-dt / 0.09)
    value = abs(gap) < 0.001 ? target : target - gap
  }
}

/// The collar and gauge are separate from the lamp and cap pictures. Each distinct cap, including
/// its lettering, is rasterised once at the scale of the display. Only the gauge draws during travel.
@MainActor final class BigKeyArt {
  let root = StillLayer()
  let finishCutout: CGPath
  private let collar = PartLayer(), lamps = StillLayer(), cap = StillLayer()
  private var arc: PartLayer?
  private let kind: CockpitPaint.Kind, radius: CGFloat, unit: CGFloat, needs: Double
  private var mark: FaceLegend
  private var down: Bool, charge: Double?
  private(set) var line: ChargeLine
  private(set) var burning = false
  private var full: Double { charge ?? 1 }
  private var index: Double { charge == nil ? 0 : needs }
  var ready: Bool { full > 0 && full >= needs - 1e-6 }
  private struct State: Hashable {
    let down: Bool, lit: Bool
  }
  private var state: State { State(down: down, lit: kind == .boost ? ready || burning : down) }
  private var faces: [State: CGImage] = [:], lights: [State: CGImage] = [:]

  init(_ kind: CockpitPaint.Kind, on surface: DrawnSurface, at center: CGPoint, radius: CGFloat, mark: FaceLegend,
       down: Bool, needs: Double = 0, charge: Double? = nil, previous: BigKeyArt? = nil) {
    self.kind = kind; self.radius = radius; self.mark = mark; self.down = down
    let cut = radius + 2
    finishCutout = CGPath(ellipseIn: CGRect(x: center.x - cut, y: center.y - cut, width: cut * 2, height: cut * 2), transform: nil)
    self.needs = needs; self.charge = charge; line = previous?.line ?? ChargeLine(charge ?? 1)
    unit = surface.scale * radius / 100
    burning = kind == .boost && down && full > 0 && (previous?.burning == true || ready)

    let scale = max(surface.contentScaleFactor, surface.traitCollection.displayScale), c = surface.view(center)
    root.position = CGPoint(x: (c.x * scale).rounded() / scale, y: (c.y * scale).rounded() / scale)
    root.zPosition = 3
    surface.layer.addSublayer(root)
    func add(_ layer: CALayer, reach: CGFloat) {
      let half = ceil(reach * unit * scale) / scale
      layer.contentsScale = scale
      layer.bounds = CGRect(x: 0, y: 0, width: half * 2, height: half * 2)
      root.addSublayer(layer)
    }
    add(collar, reach: 104)
    collar.mapping = CGAffineTransform(scaleX: unit, y: unit)
    collar.painter = { [weak self] ctx in
      CockpitPaint.collar(ctx, kind: kind, radius: radius, needs: self?.index ?? 0)
    }
    if kind == .boost {
      let arc = PartLayer()
      add(arc, reach: 94)
      arc.mapping = collar.mapping
      arc.painter = { [weak self] ctx in
        guard let self else { return }
        CockpitPaint.chargeArc(ctx, charge: self.line.value, on: self.state.lit, burning: self.burning)
      }
      self.arc = arc
    }
    add(lamps, reach: 104)
    add(cap, reach: kind.size + 8)
    showState()
  }

  private func picture(_ layer: CALayer, _ paint: (CGContext) -> Void) -> CGImage? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = layer.contentsScale
    format.preferredRange = .standard
    return UIGraphicsImageRenderer(size: layer.bounds.size, format: format).image { renderer in
      let ctx = renderer.cgContext, base = Paint.base
      Paint.begin(ctx)
      ctx.translateBy(x: layer.bounds.midX, y: layer.bounds.midY)
      ctx.scaleBy(x: unit, y: unit)
      paint(ctx)
      Paint.base = base
    }.cgImage
  }

  private func showState() {
    let s = state
    if lights[s] == nil && (s.down || kind == .boost) {
      lights[s] = picture(lamps) { CockpitPaint.lamps($0, kind: kind, down: s.down, lit: s.lit) }
    }
    lamps.contents = lights[s]
    if faces[s] == nil {
      faces[s] = picture(cap) { CockpitPaint.face($0, kind: kind, radius: radius, mark: mark, down: s.down, lit: s.lit) }
    }
    cap.contents = faces[s]
  }

  func relabel(_ next: FaceLegend) {
    guard mark != next else { return }
    mark = next
    faces.removeAll()
    showState()
  }

  /// Start a reversal at the cap's currently visible position. At rest the image is exactly on the
  /// pixel grid. The inset, light and ink switch with the input, including with Reduce Motion.
  private func travel(reduceMotion: Bool) {
    let current = cap.presentation()?.affineTransform() ?? .identity
    cap.removeAnimation(forKey: "press")
    guard !reduceMotion else { return }
    let ratio = kind.faceRadius(down: !down) / kind.faceRadius(down: down)
    let oldY = CockpitPaint.faceY(down: !down), newY = CockpitPaint.faceY(down: down)
    let from = CGAffineTransform(a: ratio, b: 0, c: 0, d: ratio, tx: 0, ty: (oldY - newY * ratio) * unit).concatenating(current)
    let animation = CABasicAnimation(keyPath: "transform")
    animation.fromValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(from))
    animation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
    animation.timingFunction = CAMediaTimingFunction(name: .linear)
    animation.duration = down ? 0.06 : 0.12
    cap.add(animation, forKey: "press")
  }

  /// Ignition follows the game's actual level. Once lit it survives a fall below the mark, until
  /// release or empty. A button with no meter is always full and has no threshold marker.
  func set(down: Bool, charge: Double? = nil) {
    set(down: down, charge: charge, reduceMotion: UIAccessibility.isReduceMotionEnabled)
  }

  func set(down: Bool, charge: Double?, reduceMotion: Bool) {
    let was = state, previousIndex = index, wasBurning = burning, shown = line.value
    self.down = down; self.charge = charge
    if kind == .boost {
      burning = down && full > 0 && (burning || ready)
      line.follow(full, reduceMotion: reduceMotion)
      if previousIndex != index { collar.setNeedsDisplay() }
      if was.lit != state.lit || wasBurning != burning || shown != line.value { arc?.setNeedsDisplay() }
    }
    if was != state { showState() }
    if was.down != down { travel(reduceMotion: reduceMotion) }
  }

  func step(_ dt: Double) {
    guard line.moves else { return }
    line.step(dt)
    arc?.setNeedsDisplay()
  }
}

/// Input and the single display link shared by the moving charge lines on this surface.
@MainActor final class BigKeys {
  private unowned let surface: DrawnSurface
  private(set) var keys: [BigKey] = []
  private(set) var down: Set<Int> = []
  private(set) var art: [BigKeyArt] = []
  private var frames: FrameLink?, last: CFTimeInterval = 0
  var charge: [Int: Double]? { didSet { if oldValue != charge { refresh() } } }

  init(_ surface: DrawnSurface) { self.surface = surface }

  func show(_ next: [BigKey]) {
    guard !(next.isEmpty && keys.isEmpty) else { return }
    // A resize can happen partway through a burn, even after the charge falls below the mark.
    let previous = zip(keys, art)
    art.forEach { $0.root.removeFromSuperlayer() }
    keys = next
    art = next.map { key in
      let button = key.button
      return BigKeyArt(.init(button.look), on: surface, at: key.center, radius: key.radius,
        mark: .text(surface.hidesLegends ? "" : button.label), down: down.contains(button.button),
        needs: button.needs, charge: charge?[button.button], previous: previous.first { $0.0.button == button }?.1)
    }
    if !art.contains(where: { $0.line.moves }) { frames?.stop(); frames = nil }
  }
  #if DEBUG
  func showLegends() {
    for (key, part) in zip(keys, art) { part.relabel(.text(surface.hidesLegends ? "" : key.button.label)) }
  }
  #endif

  /// The button of the key whose edge is nearest to `p`, if one is within reach: the small one of two never
  /// loses its rim to the large one. Its console is all a thumb needs to find: `anywhere` drops the reach.
  func at(_ p: CGPoint, among side: [BigKey]? = nil, anywhere: Bool = false) -> Int? {
    func away(_ key: BigKey) -> CGFloat { hypot(p.x - key.center.x, p.y - key.center.y) - key.radius }
    guard let nearest = (side ?? keys).min(by: { away($0) < away($1) }), anywhere || away(nearest) < 12 else { return nil }
    return nearest.button.button
  }
  func press(_ button: Int) {
    guard keys.contains(where: { $0.button.button == button }), down.insert(button).inserted else { return }
    refresh()
  }
  func release(_ button: Int) { if down.remove(button) != nil { refresh() } }
  func letGo() { if !down.isEmpty { down = []; refresh() } }
  func write(to c: inout Controls) { for button in down { c.buttons[button] = 1 } }

  private func refresh() {
    for (key, art) in zip(keys, art) { art.set(down: down.contains(key.button.button), charge: charge?[key.button.button]) }
    guard frames == nil, art.contains(where: { $0.line.moves }) else { return }
    last = CACurrentMediaTime()
    frames = FrameLink(fps: 60) { [weak self] now in self?.frame(now) }
  }
  private func frame(_ now: CFTimeInterval) {
    let settle = surface.window == nil || UIAccessibility.isReduceMotionEnabled
    let dt = settle ? Double.infinity : min(1.0 / 30, max(0, now - last))
    last = now
    art.forEach { $0.step(dt) }
    if !art.contains(where: { $0.line.moves }) { frames?.stop(); frames = nil }
  }
}
