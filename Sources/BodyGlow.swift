import Accelerate
import UIKit

/// The soft dark-grey glow under a controller's body, so a dark finish never vanishes into the
/// black screen. The numbers are the body-glow contract, shared with the browser, the desktop
/// and Android: colour #41414c, 90 % at the outline, a straight fall for the first 70 % of the
/// way and a flat landing on black 34 glow points out (one glow point is one design unit of the
/// body, so the glow scales with the controller). It is background: it never moves, and
/// pressing, effects and Reduce Motion do not change it.
enum BodyGlow {
  static let extent: CGFloat = 34, opacity: CGFloat = 0.9, ramp: CGFloat = 0.7
  /// Opacity `d` glow points outside the outline. With `s = d / 34` and `m = 2 / 1.7`: a ramp
  /// `0.9 (1 - m s)` up to `s = 0.7`, then `0.9 m (1 - s)² / 0.6`, which meets the ramp at its
  /// own slope and lands on zero flat.
  static func alpha(_ d: CGFloat) -> CGFloat {
    let s = min(1, max(0, d) / extent), m = 2 / (1 + ramp)
    return opacity * (s <= ramp ? 1 - m * s : m * (1 - s) * (1 - s) / (2 * (1 - ramp)))
  }
  /// Bodies whose own edge is the plain glow's grey along a long stretch of the outline: their
  /// glow moves by the smallest step that separates them on every shape at two and three device
  /// pixels per point, the same on every channel (BodyGlowTests.testExploreGlowShifts with
  /// GLOW_EXPLORE and GLOW_EXPLORE_SCALE). Keyed by the body, so a mix that uses one of them has
  /// the same glow.
  /// - Slate -8: its shadowed lower edge is darker on this painter than in the browser (-5 leaves
  ///   105 points of it within 12 levels of the glow).
  /// - Smoke +5: the dash's lower edge on the wheel.
  /// - Graphite +6: the pods' top edges on the wheel and flight stick (132 points at 0).
  /// - Midnight Six +8: the dash on the flight stick and wheel (292 points at 0; +6 leaves 67 at
  ///   three pixels per point, and darker glows do not separate it).
  /// - Crystal +10: its see-through plastic over black is the glow's grey on the wheel, the flight
  ///   stick and down the grips of the two-stick pad (321 points at 0; +8 leaves 55 at 3x).
  /// - Carbon +4: its weave along the flight stick's edge at three pixels per point (51 points).
  static var shifts: [String: CGFloat] = ["slate": -8, "smoke": 5, "graphite": 6, "midnight-six": 8, "crystal": 10, "carbon": 4]
  /// A shell in the player's own colour has the plain glow: its light rim (LookColour) is judged
  /// against that, and a designed body's shift was tuned for that body alone.
  static func color(_ theme: PadTheme) -> UIColor {
    let shift = theme.ownColours.contains("body") ? 0 : shifts[theme.sourceBody] ?? 0
    return UIColor(red: (65 + shift) / 255, green: (65 + shift) / 255, blue: (76 + shift) / 255, alpha: 1)
  }
  /// The brightest a player's colour glows, on the scale of 0 to 255: a pale body keeps its own edge.
  static let brightest = 150.0
  /// The glow for a player's colour, a view's `playerColor` ("#22c7b8"): people in one room see at
  /// once whose phone is whose. The hue stays. A colour darker than the plain glow is lifted to its
  /// brightness, so a dark body stays apart from the black screen, and one above `brightest` comes
  /// down to it. Black has no hue to show and anything else is no colour: nil, the finish's own
  /// grey. The browser and Android compute the same levels.
  static func player(_ value: Any?) -> UIColor? {
    guard let text = value as? String, text.count == 7, text.utf8.count == 7, text.hasPrefix("#"), text.dropFirst().allSatisfy(\.isHexDigit),
      let number = Int(text.dropFirst(), radix: 16) else { return nil }
    func brightness(_ c: [Double]) -> Double { 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] }
    let own = [number >> 16, number >> 8 & 255, number & 255].map(Double.init)
    let light = brightness(own), least = brightness([65, 65, 76])
    guard light >= 4 else { return nil }
    let by = min(brightest, max(least, light)) / light
    let scaled = own.map { min(255, $0 * by) }, reached = brightness(scaled)
    // A pure red or blue is dark even at full strength: some white makes up the rest.
    let white = reached < least ? (least - reached) / (255 - reached) : 0
    let levels = scaled.map { CGFloat(($0 + (255 - $0) * white).rounded()) / 255 }
    return UIColor(red: levels[0], green: levels[1], blue: levels[2], alpha: 1)
  }
  /// See-through plastic must look exactly as it did on the black screen: the glow stops at the
  /// edge of a see-through body, and a see-through flap gets a black backing of its own.
  static func seeThrough(_ theme: PadTheme) -> Bool {
    [theme.bodyTop, theme.bodyBottom, theme.bumper].contains { $0.cgColor.alpha < 1 }
  }
  /// The falloff around the union of `silhouette` (view points) over a view of `size`, at one
  /// pixel per glow point (`unit` view points). It is grey: the opacity, relative to the 0.9 at
  /// the outline, at full 8-bit depth: 255 inside the silhouette, fading to nothing outside it.
  /// It holds no colour, so one falloff serves every finish, and stretching it loses nothing:
  /// the colour goes on afterwards at the screen's own resolution.
  ///
  /// It is made the way the browser makes it: antialiased contours, widest first, in opaque
  /// greys (translucent strokes would add up their 8-bit rounding), stroked with round joins and
  /// caps at twice the distance they stand for, then every path filled on its own (one fill of
  /// paths wound opposite ways would cancel where they overlap), then a 1-2-1 average each way,
  /// which evens out where a contour falls inside a pixel along a slanted outline.
  /// The last few falloffs, by outline, size and scale: a controller switching between two
  /// layouts (the console while a menu is open) makes each only once.
  private static var recent: [(paths: [CGPath], size: CGSize, unit: CGFloat, image: CGImage?)] = []
  static func cached(_ silhouette: [CGPath], size: CGSize, unit: CGFloat) -> CGImage? {
    if let hit = recent.firstIndex(where: { $0.size == size && $0.unit == unit && $0.paths == silhouette }) {
      let entry = recent.remove(at: hit); recent.append(entry); return entry.image
    }
    let image = field(silhouette, size: size, unit: unit)
    recent.append((silhouette, size, unit, image))
    if recent.count > 6 { recent.removeFirst() }
    return image
  }
  /// Glow points the falloff reaches past each edge of the view: its own edges, where the
  /// averaging and the stretching have no neighbours, stay off the screen.
  static let margin = 4
  static func field(_ silhouette: [CGPath], size: CGSize, unit: CGFloat) -> CGImage? {
    let w = Int((size.width / unit).rounded(.up)) + 2 * margin, h = Int((size.height / unit).rounded(.up)) + 2 * margin
    guard w > 0, h > 0, unit > 0, !silhouette.isEmpty else { return nil }
    var grey = [UInt8](repeating: 0, count: w * h)
    let drawn = grey.withUnsafeMutableBytes { bytes -> Bool in
      guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
      ctx.translateBy(x: 0, y: CGFloat(h))
      ctx.scaleBy(x: 1, y: -1)
      ctx.translateBy(x: CGFloat(margin), y: CGFloat(margin))
      ctx.scaleBy(x: 1 / unit, y: 1 / unit)
      ctx.setLineJoin(.round)
      ctx.setLineCap(.round)
      let count = Int(extent) * 4, step = extent / CGFloat(count)
      for i in stride(from: count, to: 0, by: -1) {
        ctx.setStrokeColor(gray: alpha((CGFloat(i) - 0.5) * step) / opacity, alpha: 1)
        ctx.setLineWidth(2 * CGFloat(i) * step * unit)
        for path in silhouette { ctx.addPath(path); ctx.strokePath() }
      }
      ctx.setFillColor(gray: 1, alpha: 1)
      for path in silhouette { ctx.addPath(path); ctx.fillPath(using: .evenOdd) }
      return true
    }
    guard drawn else { return nil }
    var a = [Float](repeating: 0, count: w * h), b = a
    var levels = [UInt8](repeating: 0, count: w * h)
    grey.withUnsafeBufferPointer { g in a.withUnsafeMutableBufferPointer { a in b.withUnsafeMutableBufferPointer { b in levels.withUnsafeMutableBufferPointer { out in
      for i in 0..<(w * h) { a[i] = Float(g[i]) }
      for y in 0..<h {
        let row = y * w
        for x in 0..<w { b[row + x] = (a[row + max(0, x - 1)] + 2 * a[row + x] + a[row + min(w - 1, x + 1)]) / 4 }
      }
      for y in 0..<h {
        let up = max(0, y - 1) * w, row = y * w, down = min(h - 1, y + 1) * w
        for x in 0..<w {
          out[row + x] = UInt8(min(255, max(0, ((b[up + x] + 2 * b[row + x] + b[down + x]) / 4).rounded())))
        }
      }
    } } } }
    guard let provider = CGDataProvider(data: Data(levels) as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}

/// The glow under one controller: the bottom layer of its view, under the shoulders, the shell,
/// effects and every fitting. It paints itself at the screen's scale, like the browser's glow
/// canvas: the falloff stretched smoothly over the view, then the colour laid on through it. The
/// falloff is made once per layout (the outline, the view's size or the scale changed) and never
/// per frame or press; a finish repaints the layer only when it changes the glow's colour (the
/// shifted finishes above); see-through plastic only sets a mask.
final class BodyGlowLayer: CALayer {
  private var key: (paths: [CGPath], size: CGSize, unit: CGFloat)?
  private var field: CGImage?
  /// The finish's own grey, and the colour of the game's player (`BodyGlow.player`) that takes its
  /// place while there is one.
  private var plain: UIColor?
  var player: UIColor? { didSet { if player != oldValue { setNeedsDisplay() } } }
  /// The see-through bodies the glow stops at, when the finish lets light through.
  private var cut: [CGPath] = []
  /// The outline it follows, in view points, and view points per glow point.
  private(set) var silhouette: [CGPath] = []
  private(set) var unit: CGFloat = 1
  /// How many falloffs this layer has taken on (one per layout).
  private(set) var fields = 0
  /// How many times it has painted itself.
  private(set) var paints = 0
  override init() {
    super.init()
    zPosition = -1000
    contentsScale = UIScreen.main.scale
    needsDisplayOnBoundsChange = true
  }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError() }
  override func action(forKey event: String) -> CAAction? { nil }
  /// `silhouette` and `seeThrough` in view points over a view of `size`; `unit` is view points
  /// per glow point. `seeThrough` lists the bodies the glow stops at when the plastic lets light
  /// through (the flaps, which move, get backings instead).
  func show(_ silhouette: [CGPath], seeThrough: [CGPath] = [], size: CGSize, unit: CGFloat, theme: PadTheme) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    var changed = false
    if frame.size != size || frame.origin != .zero { frame = CGRect(origin: .zero, size: size); changed = true }
    if key == nil || key!.paths != silhouette || key!.size != size || key!.unit != unit {
      key = (silhouette, size, unit)
      self.silhouette = silhouette
      self.unit = unit
      field = BodyGlow.cached(silhouette, size: size, unit: unit)
      fields += 1
      changed = true
    }
    let plain = BodyGlow.color(theme), cut = BodyGlow.seeThrough(theme) ? seeThrough : []
    if self.plain != plain { self.plain = plain; if player == nil { changed = true } }
    if changed { setNeedsDisplay() }
    // See-through plastic keeps the black screen behind it: the glow stops at its edge. A mask
    // at the screen's resolution, so moving between solid and clear finishes repaints nothing.
    if self.cut != cut || (mask == nil) != cut.isEmpty {
      self.cut = cut
      if cut.isEmpty { mask = nil } else {
        let outside = CGMutablePath()
        outside.addRect(CGRect(origin: .zero, size: size).insetBy(dx: -8, dy: -8))
        for path in cut { outside.addPath(path) }
        let layer = CAShapeLayer()
        layer.frame = CGRect(origin: .zero, size: size)
        layer.contentsScale = contentsScale
        layer.fillRule = .evenOdd
        layer.path = outside
        mask = layer
      }
    }
  }
  override func draw(in ctx: CGContext) {
    guard let field, let color = player ?? plain else { return }
    paints += 1
    // The falloff is stretched in full precision and each channel is rounded to the screen's 8
    // bits once. Stretched into 8 bits and then coloured through, it was rounded twice, and where
    // the two roundings met, neighbouring pixels stepped by a blue level more than the falloff
    // does (2.07 levels of luminance where the contract allows 2).
    if let glow = exact(field, color, ctm: ctx.ctm) {
      ctx.saveGState()
      ctx.concatenate(ctx.ctm.inverted())
      ctx.interpolationQuality = .none
      ctx.draw(glow.image, in: glow.rect)
      ctx.restoreGState()
    } else {
      // A turned transform: the colour laid through the stretched falloff, in 8 bits.
      stretch(field, in: ctx) { ctx, area in
        ctx.clip(to: area, mask: field)
        ctx.setFillColor(color.withAlphaComponent(BodyGlow.opacity).cgColor)
        ctx.fill(area)
      }
    }
  }
  /// The falloff stretched over the view (bilinear: it never overshoots the falloff between its
  /// pixels). It starts a margin above and left of the view; its rows run top down, an image's
  /// bottom up. `draw` paints it into the area it covers (by default, the falloff itself).
  private func stretch(_ field: CGImage, in ctx: CGContext, draw: ((CGContext, CGRect) -> Void)? = nil) {
    let reach = CGFloat(BodyGlow.margin) * unit, area = CGRect(x: 0, y: 0, width: CGFloat(field.width) * unit, height: CGFloat(field.height) * unit)
    ctx.saveGState()
    ctx.translateBy(x: -reach, y: area.height - reach)
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .low
    if let draw { draw(ctx, area) } else { ctx.draw(field, in: area) }
    ctx.restoreGState()
  }
  /// The glow in device pixels for a context with transform `m`: the falloff stretched straight-line
  /// between its pixels in floating point (Core Graphics resamples otherwise outside 8-bit colour,
  /// with ringing), then each channel (the colour at the glow's opacity, premultiplied) scaled and
  /// rounded to 8 bits once. Nil for a turned transform; the caller then paints in 8 bits.
  private func exact(_ field: CGImage, _ color: UIColor, ctm m: CGAffineTransform) -> (image: CGImage, rect: CGRect)? {
    guard m.b == 0, m.c == 0, m.a != 0, m.d != 0, field.bitsPerPixel == 8, let levels = field.dataProvider?.data as Data? else { return nil }
    let rect = bounds.applying(m).integral, w = Int(rect.width), h = Int(rect.height)
    let fw = field.width, fh = field.height, stride = field.bytesPerRow
    guard w > 0, h > 0, fw > 1, fh > 1, levels.count >= stride * fh else { return nil }
    // Where each device pixel's centre falls in the falloff, in falloff pixels (a pixel's centre
    // at its index), as `stretch` places it: a margin above and left of the view.
    let reach = CGFloat(BodyGlow.margin) * unit
    // Kept below the last pixel in Float itself (the interpolation reads the pixel after it), however
    // large the falloff is.
    func place(_ point: CGFloat, last: Int) -> Float { min(Float(max((point + reach) / unit - 0.5, 0)), Float(last).nextDown) }
    let columns = (0..<w).map { x in place((rect.minX + CGFloat(x) + 0.5 - m.tx) / m.a, last: fw - 1) }
    let rows = (0..<h).map { y in place((rect.maxY - CGFloat(y) - 0.5 - m.ty) / m.d, last: fh - 1) }
    var source = [Float](repeating: 0, count: fw * fh), across = [Float](repeating: 0, count: w * fh), stretched = [Float](repeating: 0, count: w * h)
    levels.withUnsafeBytes { raw in source.withUnsafeMutableBufferPointer { out in
      let bytes = raw.bindMemory(to: UInt8.self).baseAddress!
      for j in 0..<fh { vDSP_vfltu8(bytes + j * stride, 1, out.baseAddress! + j * fw, 1, vDSP_Length(fw)) }
    } }
    // Along each falloff row, then between rows.
    source.withUnsafeBufferPointer { src in across.withUnsafeMutableBufferPointer { out in columns.withUnsafeBufferPointer { at in
      for j in 0..<fh { vDSP_vlint(src.baseAddress! + j * fw, at.baseAddress!, 1, out.baseAddress! + j * w, 1, vDSP_Length(w), vDSP_Length(fw)) }
    } } }
    across.withUnsafeBufferPointer { src in stretched.withUnsafeMutableBufferPointer { out in
      for y in 0..<h {
        let j = Int(rows[y]); var t = rows[y] - Float(j)
        vDSP_vintb(src.baseAddress! + j * w, 1, src.baseAddress! + (j + 1) * w, 1, &t, out.baseAddress! + y * w, 1, vDSP_Length(w))
      }
    } }
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    // Premultiplied, at the glow's opacity: 0...255 of the falloff becomes 0...level of red, green,
    // blue and the opacity, each rounded to the nearest whole level in one pass. A player's colour
    // can lack a channel; a quarter of a level there rounds to none and keeps the scale finite.
    let peaks = [r, g, b, 1].map { Float(max(0.25, $0 * BodyGlow.opacity * 255)) }
    let tops = peaks.map { 255 * 255 / $0 }, bottoms = [Float](repeating: 0, count: 4)
    let rowBytes = w * 4
    guard let pixels = malloc(rowBytes * h) else { return nil }
    var out = vImage_Buffer(data: pixels, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: rowBytes)
    let converted = stretched.withUnsafeMutableBytes { raw -> Bool in
      var plane = vImage_Buffer(data: raw.baseAddress!, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
      // The function's alpha, red, green and blue slots, in memory order: red, green, blue, opacity.
      return vImageConvert_PlanarFToARGB8888(&plane, &plane, &plane, &plane, &out, tops, bottoms, vImage_Flags(kvImageNoFlags)) == kvImageNoError
    }
    guard converted, let provider = CGDataProvider(dataInfo: nil, data: pixels, size: rowBytes * h, releaseData: { _, data, _ in free(UnsafeMutableRawPointer(mutating: data)) }) else { free(pixels); return nil }
    guard let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    return (image, rect)
  }
}
