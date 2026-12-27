import UIKit

/// Colours, surface and rim for looks (Kaan, 21 Dec 2026: "support RGB for each ... and maybe a
/// finnish too (glossy - matte) - matte looking grainy"). Every look has four colour slots, a
/// Glossy or Matte surface, and a thin light rim where a dark body would meet the glow around it.
///
/// The SDK's web/look-colour.mjs with the same maths and numbers, on the same #rrggbb strings: the
/// SDK's testing/look-colour-vectors.json holds results that the browser and both apps reproduce
/// byte for byte (LookColourTests). Powers of three are products and the steps run in the same
/// order, so the three platforms compute the same colours.
enum LookColour {
  /// The four colour slots, in the order `look-colours` lists them.
  static let slots = ["body", "buttons", "dpad", "accent"]
  static let surfaces = ["glossy", "matte"]
  /// The settings row's value when a look has no colours of its own (a row's choices are never empty).
  static let designed = "designed"

  // MARK: The colours value

  /// `look-colours`: "" or four comma-separated entries, each "" or #rrggbb, at least one set.
  static func parse(_ value: String) -> [String: String] {
    let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 4, parts.allSatisfy({ $0.isEmpty || ControllerLook.colour($0) }), parts.contains(where: { !$0.isEmpty }) else { return [:] }
    var out: [String: String] = [:]
    for (i, slot) in slots.enumerated() where !parts[i].isEmpty { out[slot] = parts[i] }
    return out
  }
  static func valid(_ value: String) -> Bool {
    if value.isEmpty { return true }
    let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    return parts.count == 4 && parts.allSatisfy { $0.isEmpty || ControllerLook.colour($0) } && parts.contains { !$0.isEmpty }
  }
  static func format(_ colours: [String: String]) -> String {
    let parts = slots.map { slot in colours[slot].flatMap { ControllerLook.colour($0) ? $0 : nil } ?? "" }
    return parts.contains { !$0.isEmpty } ? parts.joined(separator: ",") : ""
  }

  // MARK: sRGB and OKLab (Björn Ottosson, 2020)

  private static let digits = Array("0123456789abcdef")
  /// Two lowercase hex digits.
  static func byte(_ n: Int) -> String { let v = max(0, min(255, n)); return String([digits[v >> 4], digits[v & 15]]) }
  /// One channel of #rrggbb or #rrggbbaa, 0 to 255 (`i` 3 is the alpha).
  static func channel(_ hex: String, _ i: Int) -> Double {
    let u = Array(hex.utf8)
    guard u.count >= 3 + i * 2 else { return 0 }
    func digit(_ c: UInt8) -> Int { c >= 97 ? Int(c) - 87 : c >= 65 ? Int(c) - 55 : Int(c) - 48 }
    return Double(digit(u[1 + i * 2]) * 16 + digit(u[2 + i * 2]))
  }
  private static func toLinear(_ value: Double) -> Double { let v = value / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
  private static func fromLinear(_ v: Double) -> Double { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
  static func oklab(_ hex: String) -> [Double] {
    let r = toLinear(channel(hex, 0)), g = toLinear(channel(hex, 1)), b = toLinear(channel(hex, 2))
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return [L, A, B]
  }
  private static func linearOf(_ L: Double, _ a: Double, _ b: Double) -> [Double] {
    let l = L + 0.3963377774 * a + 0.2158037573 * b, m = L - 0.1055613458 * a - 0.0638541728 * b, s = L - 0.0894841775 * a - 1.2914855480 * b
    let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
    let r = 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
    let g = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
    let bl = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
    return [r, g, bl]
  }
  private static let gamut = 1e-9
  private static func inside(_ rgb: [Double]) -> Bool { rgb.allSatisfy { $0 >= -gamut && $0 <= 1 + gamut } }
  /// An OKLab colour as #rrggbb: lightness clamped, then chroma halved toward grey (20 steps) until
  /// it is a colour the screen can show, at the same lightness and hue.
  static func hexOf(_ lightness: Double, _ a: Double, _ b: Double) -> String {
    let L = min(1, max(0, lightness))
    var rgb = linearOf(L, a, b)
    if !inside(rgb) {
      var lo = 0.0, hi = 1.0
      for _ in 0..<20 { let mid = (lo + hi) / 2; if inside(linearOf(L, a * mid, b * mid)) { lo = mid } else { hi = mid } }
      rgb = linearOf(L, a * lo, b * lo)
    }
    return "#" + rgb.map { byte(Int((min(1, max(0, fromLinear(min(1, max(0, $0))))) * 255).rounded())) }.joined()
  }
  private static func chroma(_ c: [Double]) -> Double { sqrt(c[1] * c[1] + c[2] * c[2]) }
  private static func smooth(_ from: Double, _ to: Double, _ x: Double) -> Double { let t = min(1, max(0, (x - from) / (to - from))); return t * t * (3 - 2 * t) }
  /// True when the set's colourful members spread over more than 90 degrees of hue (Classic's four
  /// buttons, Pop Camo's patches): such a set takes the new colour for every member.
  static func manyHues(_ labs: [[Double]]) -> Bool {
    let hues = labs.filter { chroma($0) >= 0.04 }.map { (atan2($0[2], $0[1]) * 180 / Double.pi + 360).truncatingRemainder(dividingBy: 360) }.sorted()
    guard hues.count >= 2 else { return false }
    var gap = hues[0] + 360 - hues[hues.count - 1]
    for i in 1..<hues.count { gap = max(gap, hues[i] - hues[i - 1]) }
    return 360 - gap > 90
  }
  /// A recolouring for a set of colours whose first member is its base: the base becomes `target`
  /// and every member keeps its step of lightness from the base (camo patches, metal light and
  /// shadow, a darker well), and its offset of colour, turned with the hue. Returns a function that
  /// recolours any colour (#rrggbb or #rrggbbaa, alpha kept) as a member of that set.
  static func recolouring(_ set: [String], _ target: String) -> (String) -> String {
    let labs = set.map { oklab(String($0.prefix(7))) }, B = labs[0], N = oklab(target)
    var dmin = 0.0, dmax = 0.0
    for c in labs { let d = c[0] - B[0]; if d < dmin { dmin = d }; if d > dmax { dmax = d } }
    let darker = dmin < 0 ? min(1, N[0] / -dmin) : 1, lighter = dmax > 0 ? min(1, (1 - N[0]) / dmax) : 1
    let many = manyHues(labs), cB = chroma(B), cN = chroma(N)
    let w = smooth(0.01, 0.04, min(cB, cN))
    let cos = w > 0 ? (B[1] * N[1] + B[2] * N[2]) / (cB * cN) : 1, sin = w > 0 ? (B[1] * N[2] - B[2] * N[1]) / (cB * cN) : 0
    return { colour in
      let c = oklab(String(colour.prefix(7))), d = c[0] - B[0], L = N[0] + d * (d < 0 ? darker : lighter)
      let alpha = String(colour.dropFirst(7))
      if many { return hexOf(L, N[1], N[2]) + alpha }
      let oa = c[1] - B[1], ob = c[2] - B[2], ta = oa * cos - ob * sin, tb = oa * sin + ob * cos
      return hexOf(L, N[1] + oa + (ta - oa) * w, N[2] + ob + (tb - ob) * w) + alpha
    }
  }
  static func recolourSet(_ set: [String], _ target: String) -> [String] { set.map(recolouring(set, target)) }

  // MARK: Contrast as the mixes judge it: WCAG luminance, black or white ink

  private static func luminance(_ hex: String) -> Double {
    func lin(_ value: Double) -> Double { let v = value / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(channel(hex, 0)) + 0.7152 * lin(channel(hex, 1)) + 0.0722 * lin(channel(hex, 2))
  }
  static func contrast(_ a: String, _ b: String) -> Double {
    let x = luminance(String(a.prefix(7))), y = luminance(String(b.prefix(7)))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
  }
  static func inkOn(_ c: String) -> String { contrast(c, "#000000") >= contrast(c, "#ffffff") ? "#000000" : "#ffffff" }
  /// Designed ink stays while it reads at 3:1; otherwise black or white.
  static func keepInk(_ ink: String, _ on: String) -> String { contrast(ink, on) >= 3 ? ink : inkOn(on) }
  static func half(_ a: String, _ b: String) -> String { "#" + (0..<3).map { byte(Int(((channel(a, $0) + channel(b, $0)) / 2).rounded())) }.joined() }

  /// The camo and pixel camo patches of a look that names none (LookPattern's own colours).
  static let defaultCamo = ["#3b4529d9", "#8a7a4fd9", "#2c2a1ed9", "#56603dd9"]
  static let defaultPixels = ["#3b4529", "#8a7a4f", "#2c2a1e", "#56603d"]

  // MARK: The picker's three bars: hue (degrees), strength and light (percent)

  enum Bar: String { case hue, strength, light }
  static func hsl(_ hex: String) -> [Int] {
    let r = channel(hex, 0) / 255, g = channel(hex, 1) / 255, b = channel(hex, 2) / 255
    let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2, d = mx - mn
    if d == 0 { return [0, 0, Int((l * 100).rounded())] }
    let s = d / (1 - abs(2 * l - 1))
    let h = mx == r ? ((g - b) / d + 6).truncatingRemainder(dividingBy: 6) : mx == g ? (b - r) / d + 2 : (r - g) / d + 4
    return [Int((h * 60).rounded()) % 360, Int((s * 100).rounded()), Int((l * 100).rounded())]
  }
  static func hexOfHsl(_ hue: Int, _ strength: Int, _ light: Int) -> String {
    let h = Double(((hue % 360) + 360) % 360), s = Double(min(100, max(0, strength))) / 100, l = Double(min(100, max(0, light))) / 100
    let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
    let rgb: [Double] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x]
    return "#" + rgb.map { byte(Int((($0 + m) * 255).rounded())) }.joined()
  }
  /// Each bar's colours, left to right, for the glass.
  static func barStops(_ bar: Bar, _ v: [Int]) -> [String] {
    switch bar {
    case .hue: return [0, 60, 120, 180, 240, 300, 360].map { hexOfHsl($0, 100, 50) }
    case .strength: return [hexOfHsl(v[0], 0, v[2]), hexOfHsl(v[0], 50, v[2]), hexOfHsl(v[0], 100, v[2])]
    case .light: return [hexOfHsl(v[0], v[1], 0), hexOfHsl(v[0], v[1], 50), hexOfHsl(v[0], v[1], 100)]
    }
  }
  static func barAt(_ bar: Bar, _ v: [Int]) -> CGFloat { bar == .hue ? CGFloat(v[0]) / 359 : CGFloat(bar == .strength ? v[1] : v[2]) / 100 }
  /// One step of a bar: hue wraps round, strength and light stop at their ends.
  static func stepBar(_ bar: Bar, _ v: [Int], _ delta: Int) -> [Int] {
    switch bar {
    case .hue: return [((v[0] + delta) % 360 + 360) % 360, v[1], v[2]]
    case .strength: return [v[0], min(100, max(0, v[1] + delta)), v[2]]
    case .light: return [v[0], v[1], min(100, max(0, v[2] + delta))]
    }
  }
  /// Holding left or right on a bar: the first repeat after `repeatDelay`, then every `repeatEvery`,
  /// `repeatFast` steps at a time once held for `repeatAfter` (seconds).
  static let repeatDelay = 0.35, repeatEvery = 0.05, repeatAfter = 1.2, repeatFast = 5

  // MARK: Matte

  /// The shell's shine, reflections and their moves on a matte shell (Glossy is 1 everywhere): no
  /// sheen sweep, a softer highlight and edge light, and a weaker, slower metal light.
  static let matteSweep: CGFloat = 0, matteHighlight: CGFloat = 0.35, matteEdge: CGFloat = 0.55, matteMetal: CGFloat = 0.3, matteMotion: CGFloat = 0.35
  /// The grain on a matte shell: one tile of `grainSize` design points, a cell per point.
  static let grainSize = 64, grainSeed: UInt32 = 29, grainAmplitude = 28
  /// The tile as RGBA bytes (not premultiplied), rows top first: white or black cells, each with its own small alpha.
  static func grainTile() -> [UInt8] {
    let n = grainSize
    var out = [UInt8](repeating: 0, count: n * n * 4), seed = grainSeed
    for i in 0..<(n * n) {
      seed = seed &* 1_664_525 &+ 1_013_904_223; let a = Int(seed >> 24)
      seed = seed &* 1_664_525 &+ 1_013_904_223; let b = Int(seed >> 24)
      let s = a + b - 255, alpha = (abs(s) * grainAmplitude + 127) / 255, v: UInt8 = s > 0 ? 255 : 0
      out[i * 4] = v; out[i * 4 + 1] = v; out[i * 4 + 2] = v; out[i * 4 + 3] = s == 0 ? 0 : UInt8(alpha)
    }
    return out
  }
  /// The tile for Core Graphics: premultiplied, and stored bottom row first, because an image is
  /// drawn with its first row at the far end of a top-down context: on the glass it lies as the
  /// browser lays it.
  static let grainImage: CGImage? = {
    let n = grainSize, tile = grainTile()
    var bytes = [UInt8](repeating: 0, count: n * n * 4)
    for row in 0..<n {
      for x in 0..<n {
        let from = (row * n + x) * 4, to = ((n - 1 - row) * n + x) * 4, a = tile[from + 3], v = tile[from] == 255 ? a : 0
        bytes[to] = v; bytes[to + 1] = v; bytes[to + 2] = v; bytes[to + 3] = a
      }
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
    return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }()
  /// The matte grain inside an outline, in the context's design units: fixed to the shell, so it
  /// never moves or flickers.
  static func paintGrain(_ ctx: CGContext, _ path: CGPath) {
    guard let image = grainImage else { return }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.interpolationQuality = .default
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: grainSize, height: grainSize), byTiling: true)
    ctx.restoreGState()
  }

  // MARK: The light rim

  /// Where a shell's edge, as lit and shaded, comes within `rimNear` levels of the glow beside it
  /// (two points out, as BodyGlowTests looks), a line of the shell's own colour, lighter, runs
  /// inside the outline: `rimWidth` design points, with a softer `rimSoft` point inside it. It
  /// narrows to nothing by `rimFar` levels, so light shells keep their approved look. The glow it is
  /// judged against is the plain one, without the small shifts each painter tunes for itself
  /// (BodyGlow.shifts), so every platform draws the same rim for the same look.
  static let rimNear = 10.0, rimFar = 18.0, rimLift = 0.17, rimStep = 0.08, rimChroma = 0.8, rimWidth = 3.0, rimSoft = 1.0
  static let rimAlpha: CGFloat = 0.9, rimSoftAlpha: CGFloat = 0.35, rimShades = [1.0, 0.84, 0.68]
  /// The plain glow's colour and its edge as drawn (#41414c at 0.9 over black).
  static let glowColour = "#41414c"
  static let glowEdge = "#" + (0..<3).map { byte(Int((channel(glowColour, $0) * Double(BodyGlow.opacity)).rounded())) }.joined()
  struct Rim: Equatable { var top: String, bottom: String, width: Double, soft: Double }
  /// The + in the logo, one rule on every platform (look-colour.mjs PLUS and plusColour): the
  /// player's own accent colour; else in a mix the print; else Classic's red on a look without an
  /// effect, and the effect's first colour or the print on one with an effect. Where that colour is
  /// close to the body (OKLab distance under `plusNear` from the shell's top over the black screen,
  /// as on a red Chrome or Classic) the plus takes the print colour, so it never melts into the body.
  static let plusRed = "#c8323a", plusNear = 0.15
  static func plusColour(_ t: PadTheme) -> UIColor {
    let own = t.plus ?? (t.mixed ? t.print : t.fx == .none ? UIColor.hex(plusRed) : (t.accent.first ?? t.print))
    let a = oklab(own.lookHex), b = oklab(over(t.bodyTop.lookHexAlpha, "#000000"))
    let distance = zip(a, b).reduce(0.0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot()
    return distance < plusNear ? t.print : own
  }
  /// A colour over another, as the screen shows it (#rrggbbaa over #rrggbb).
  static func over(_ colour: String, _ under: String) -> String {
    let a = colour.utf8.count == 9 ? channel(colour, 3) / 255 : 1
    return "#" + (0..<3).map { byte(Int((channel(colour, $0) * a + channel(under, $0) * (1 - a)).rounded())) }.joined()
  }
  /// The colours of a shell that can reach its outline, as the screen shows them.
  /// A metal's bands as its light paints them, at their strongest: its light up to .8 over the top, .55
  /// over the middle (the glints) and .32 over the bottom, its dark up to .42 over the bottom (pattern
  /// entry, shell under it, alpha byte). A band fades in, so the edge shows every step between the shell
  /// and the band: on a near-black shell a light band passes the glow's grey (the browser's METAL_EDGE).
  static let metalEdge: [(band: Int, under: String, peak: Int)] = [(0, "top", 204), (0, "mid", 140), (0, "bottom", 82), (1, "bottom", 107)]
  static func metalEdgeColours(_ s: Shell, top: String, mid: String, bottom: String) -> [String] {
    var out = [String]()
    for (band, at, peak) in metalEdge {
      let colour = String((s.pattern.count > band ? s.pattern[band] : band == 0 ? "#ffffff" : "#000000").prefix(7))
      let under = at == "top" ? top : at == "mid" ? mid : bottom
      // A tenth of the way at a time, in whole alpha levels, up to the band's own strength.
      var k = 1
      while true {
        let a = min((k * 255 + 5) / 10, peak)
        out.append(over(colour + byte(a), under))
        if a == peak { break }
        k += 1
      }
    }
    return out
  }
  static func edgeColours(_ s: Shell) -> [String] {
    let top = over(s.top, "#000000"), bottom = over(s.bottom, "#000000"), mid = half(top, bottom)
    let solid = [top, bottom] + ([s.bumper] + s.split).map { over($0, "#000000") }
    let pattern: [String]
    switch s.texture {
    case .metal: pattern = metalEdgeColours(s, top: top, mid: mid, bottom: bottom)
    case .camo, .digital: pattern = s.pattern.map { over($0, mid) }
    default: pattern = []
    }
    return solid + pattern
  }
  /// How close a shell's edge comes to the glow: the smallest largest-channel difference, in levels.
  static func edgeDistance(_ s: Shell) -> Double {
    let a = Double(BodyGlow.alpha(2)), g = (0..<3).map { channel(glowColour, $0) * a }
    var least = Double.infinity
    for c in edgeColours(s) {
      for f in rimShades {
        let d = max(abs(channel(c, 0) * f - g[0]), abs(channel(c, 1) * f - g[1]), abs(channel(c, 2) * f - g[2]))
        if d < least { least = d }
      }
    }
    return least
  }
  private static func lifted(_ colour: String, _ floor: Double) -> String {
    let c = oklab(colour)
    return hexOf(max(c[0] + rimStep, floor), c[1] * rimChroma, c[2] * rimChroma)
  }
  /// The rim for a shell: its colour at the top and at the bottom, and its width in design points (0: no rim).
  static func rim(_ s: Shell) -> Rim {
    let need = 1 - smooth(rimNear, rimFar, edgeDistance(s)), floor = oklab(glowEdge)[0] + rimLift
    // Under a tenth of a point a rim would not show: none at all.
    let width = need * rimWidth < 0.1 ? 0 : (need * rimWidth * 1000).rounded() / 1000, soft = width > 0 ? (need * rimSoft * 1000).rounded() / 1000 : 0
    return Rim(top: lifted(over(s.top, "#000000"), floor), bottom: lifted(over(s.bottom, "#000000"), floor), width: width, soft: soft)
  }
  /// The parts of a theme the rim is judged on, as the shared catalogue writes colours.
  struct Shell: Hashable {
    var top: String, bottom: String, bumper: String, split: [String], texture: PadTheme.Texture, pattern: [String]
  }
  private static var rims: [Shell: Rim] = [:]
  /// The rim of a theme, kept: a repaint never measures it again.
  static func rim(_ theme: PadTheme) -> Rim {
    let shell = theme.shell
    if let known = rims[shell] { return known }
    let made = rim(shell)
    if rims.count > 64 { rims.removeAll() }
    rims[shell] = made
    return made
  }
  /// The rim inside each outline, running from its top colour at `top` to its bottom colour at
  /// `bottom` (the context's design units). Nothing for a shell that stands apart from the glow on
  /// its own. `unit` is one design point in the context's units.
  static func paintRim(_ ctx: CGContext, _ paths: [CGPath], _ theme: PadTheme, top: CGFloat, bottom: CGFloat, unit: CGFloat = 1) {
    let line = rim(theme)
    guard line.width >= 0.1 else { return }
    let gradient = Paint.gradient([.hex(line.top), .hex(line.bottom)], [0, 1])
    for path in paths {
      for (width, alpha) in [(line.width + line.soft, rimSoftAlpha), (line.width, rimAlpha)] where width > 0 && (alpha == rimAlpha || line.soft > 0) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.addPath(path)
        ctx.setLineWidth(CGFloat(width) * 2 * unit)
        ctx.setLineJoin(.round)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ctx.setAlpha(alpha)
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
      }
    }
  }
}

extension UIColor {
  /// #rrggbb, with two more digits for the alpha when it is not opaque: as the shared catalogue writes colours.
  var lookHexAlpha: String {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    getRed(&r, green: &g, blue: &b, alpha: &a)
    let alpha = Int((a * 255).rounded())
    return lookHex + (alpha < 255 ? LookColour.byte(alpha) : "")
  }
}

extension PadTheme {
  /// Camo and pixel camo's patches, or LookPattern's own when the look names none.
  var patternHex: [String]? {
    if let p = pattern, !p.isEmpty { return p.map(\.lookHexAlpha) }
    switch texture {
    case .camo: return LookColour.defaultCamo
    case .digital: return LookColour.defaultPixels
    default: return nil
    }
  }
  /// The + in the logo as the accent slot starts from it (look-colour.mjs slotSet): the effect's
  /// first colour, else Classic's red without an effect and the print with one.
  var plusHex: String { (plus ?? accent.first)?.lookHex ?? (fx == .none ? LookColour.plusRed : print.lookHex) }
  /// The colours each slot recolours, base first (look-colour.mjs slotSet).
  func slotSet(_ slot: String) -> [String] {
    switch slot {
    case "body": return [bodyTop, bodyBottom, bumper, dish, dpadRecess, rubber].map(\.lookHexAlpha) + (split ?? []).map(\.lookHexAlpha) + (patternHex ?? [])
    case "buttons": return buttons.map(\.lookHexAlpha) + (keyMetal.map { [$0.lookHexAlpha] } ?? [])
    case "dpad": return [dpad.lookHexAlpha, stick.lookHexAlpha]
    default: return [plusHex] + accent.map(\.lookHexAlpha)
    }
  }
  /// The colour a slot starts from in the picker: its base, without alpha.
  func slotColour(_ slot: String) -> String { String(slotSet(slot)[0].prefix(7)) }
  /// The theme with the slot colours applied (look-colour.mjs recolourTheme). Ink, print and thin
  /// separating rims follow when a colour changes; with no colours set the theme is as it was.
  func recoloured(_ colours: [String: String], fixInk: Bool = true) -> PadTheme {
    let chosen = LookColour.slots.filter { slot in
      guard let c = colours[slot], ControllerLook.colour(c) else { return false }
      return c != slotColour(slot)
    }
    guard !chosen.isEmpty else { return self }
    var t = self
    for slot in chosen {
      let map = LookColour.recolouring(slotSet(slot), colours[slot]!)
      func paint(_ c: UIColor) -> UIColor { .hex(map(c.lookHexAlpha)) }
      switch slot {
      case "body":
        t.bodyTop = paint(t.bodyTop); t.bodyBottom = paint(t.bodyBottom); t.bumper = paint(t.bumper)
        t.dish = paint(t.dish); t.dpadRecess = paint(t.dpadRecess); t.rubber = paint(t.rubber)
        t.split = t.split?.map(paint)
        if let p = patternHex { t.pattern = p.map { .hex(map($0)) } }
      case "buttons":
        t.buttons = t.buttons.map(paint); t.keyMetal = t.keyMetal.map(paint)
      case "dpad":
        t.dpad = paint(t.dpad); t.stick = paint(t.stick)
      default:
        t.plus = .hex(map(plusHex)); t.accent = t.accent.map(paint)
      }
    }
    t.ownColours.formUnion(chosen)
    guard fixInk else { return t }
    let shell = LookColour.half(t.bodyTop.lookHex, t.bodyBottom.lookHex)
    if chosen.contains("buttons") {
      t.labels = t.buttons.indices.map { i in
        let on = t.buttons[i].lookHex
        return .hex(LookColour.keepInk(i < labels.count ? labels[i].lookHex : LookColour.inkOn(on), on))
      }
    }
    if chosen.contains("body") { t.print = .hex(LookColour.keepInk(t.print.lookHex, shell)) }
    // A recoloured key that nearly matches the shell or its well keeps a fine black or white seam.
    let surrounds = [t.bodyTop, t.bodyBottom, t.dish, t.dpadRecess].map(\.lookHex)
    func seam(_ c: UIColor) -> UIColor? { let h = c.lookHex; return surrounds.contains { LookColour.contrast(h, $0) < 1.6 } ? .hex(LookColour.inkOn(h)) : nil }
    if !t.mixed && (chosen.contains("body") || chosen.contains("buttons")) { t.buttonRims = t.buttons.map(seam) }
    if !t.mixed && (chosen.contains("body") || chosen.contains("dpad")) { t.dpadRim = seam(t.dpad); t.stickRim = seam(t.stick) }
    return t
  }
  /// The parts the light rim is judged on.
  var shell: LookColour.Shell {
    LookColour.Shell(top: bodyTop.lookHexAlpha, bottom: bodyBottom.lookHexAlpha, bumper: bumper.lookHexAlpha, split: (split ?? []).map(\.lookHexAlpha),
      texture: texture, pattern: texture == .metal ? (pattern ?? []).map(\.lookHexAlpha) : patternHex ?? [])
  }
}
