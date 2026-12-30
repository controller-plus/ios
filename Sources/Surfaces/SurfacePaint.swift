import UIKit
import CoreText

/// Native counterpart of web/surface-paint.mjs. All coordinates are SDK design units.
enum SurfacePaint {
  static func c(_ hex: String) -> UIColor {
    var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    if s.count == 3 || s.count == 4 { s = s.map { "\($0)\($0)" }.joined() }
    if s.count == 6 { s += "ff" }
    let n = UInt64(s, radix: 16) ?? 0
    return UIColor(red: CGFloat((n >> 24) & 255) / 255, green: CGFloat((n >> 16) & 255) / 255, blue: CGFloat((n >> 8) & 255) / 255, alpha: CGFloat(n & 255) / 255)
  }
  static func rr(_ r: CGRect, _ radius: CGFloat) -> CGPath { let a = max(0, min(radius, r.width / 2, r.height / 2)); return CGPath(roundedRect: r, cornerWidth: a, cornerHeight: a, transform: nil) }
  static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil) }
  static func fill(_ ctx: CGContext, _ p: CGPath, _ color: UIColor) { ctx.setFillColor(color.cgColor); ctx.addPath(p); ctx.fillPath() }
  static func stroke(_ ctx: CGContext, _ p: CGPath, _ color: UIColor, _ width: CGFloat) { ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(width); ctx.addPath(p); ctx.strokePath() }
  static func linear(_ ctx: CGContext, _ p: CGPath, _ colors: [UIColor], _ y: CGFloat, _ h: CGFloat) { Paint.linear(ctx, p, colors, from: CGPoint(x: 0, y: y), to: CGPoint(x: 0, y: y + h)) }
  static func shadow(_ ctx: CGContext, _ blur: CGFloat, _ x: CGFloat, _ y: CGFloat, _ color: UIColor) {
    // UIKit keeps shadows in the base point space, independent of our design transform.
    let scale = hypot(ctx.ctm.a, ctx.ctm.b) / UIScreen.main.scale
    ctx.setShadow(offset: CGSize(width: x * scale, height: y * scale), blur: blur * scale, color: color.cgColor)
  }
  static func inner(_ ctx: CGContext, _ p: CGPath, _ blur: CGFloat, _ y: CGFloat, _ color: UIColor) {
    ctx.saveGState(); ctx.addPath(p); ctx.clip()
    let box = p.boundingBoxOfPath.insetBy(dx: -blur * 4 - 8, dy: -blur * 4 - abs(y) * 2 - 8)
    // Move the caster away, then return only its shadow. Its antialiased edge must not
    // paint black on the lip, which happens when the inverse and the clip share an edge.
    let away: CGFloat = 10000
    shadow(ctx, blur, away, y, color)
    ctx.translateBy(x: -away, y: 0)
    ctx.addRect(box); ctx.addPath(p); ctx.setFillColor(UIColor.black.cgColor); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
  }
  static func drop(_ ctx: CGContext, _ p: CGPath, _ blur: CGFloat, _ y: CGFloat, _ color: UIColor = c("#0009")) {
    ctx.saveGState(); shadow(ctx, blur, 0, y, color); fill(ctx, p, .black); ctx.restoreGState()
  }
  static func font(_ size: CGFloat, _ pixel: Bool) -> UIFont {
    if pixel { return Theme.pixel(max(1, size), bold: true) }
    // The letters of the gamepad's own buttons.
    return Paint.rounded(max(1, size), .heavy)
  }
  static func textWidth(_ text: String, _ size: CGFloat, _ pixel: Bool) -> CGFloat { CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(size, pixel)])), nil, nil, nil)) }
  static func fitSize(_ text: String, _ width: CGFloat, _ size: CGFloat, min minimum: CGFloat = 8, pixel: Bool = true) -> CGFloat {
    var s = size
    while s > minimum { if textWidth(text, s, pixel) <= width { return s }; s -= 1 }
    return minimum
  }
  @discardableResult static func label(_ ctx: CGContext, _ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: UIColor, align: String = "center", pixel: Bool = false, maxWidth: CGFloat? = nil, deboss: Bool = false) -> CGFloat {
    guard !text.isEmpty else { return 0 }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(size, pixel), .foregroundColor: color]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), squeeze = maxWidth.map { width > $0 && width > 0 ? max(0, $0 / width) : 1 } ?? 1, shown = width * squeeze
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let dy = ink.isNull ? size * 0.375 : ink.midY
    let x0 = align == "left" ? x : align == "right" ? x - shown : x - shown / 2
    ctx.saveGState(); ctx.translateBy(x: x0, y: y + dy); ctx.scaleBy(x: squeeze, y: -1); ctx.textMatrix = .identity
    if deboss {
      let light = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(size, pixel), .foregroundColor: c("#fff5")]))
      ctx.textPosition = CGPoint(x: 0, y: -1.2); CTLineDraw(light, ctx)
    }
    ctx.textPosition = .zero; CTLineDraw(line, ctx); ctx.restoreGState()
    return shown
  }
  /// Where `label` puts a line's letters: their ink, squeezed to `maxWidth` and centred at x, y as `label` centres them.
  static func labelInk(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, pixel: Bool = false, maxWidth: CGFloat? = nil) -> CGRect {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(size, pixel)]))
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), squeeze = maxWidth.map { width > $0 && width > 0 ? max(0, $0 / width) : 1 } ?? 1
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    guard !ink.isNull else { return CGRect(x: x, y: y, width: 0, height: 0) }
    return CGRect(x: x - width * squeeze / 2 + ink.minX * squeeze, y: y - ink.height / 2, width: ink.width * squeeze, height: ink.height)
  }
  struct LCDGeometry { var strip: Bool, glass: CGRect, menu: CGPoint, radius: CGFloat; var quick: CGPoint? = nil; var targetSize: CGFloat = 44 }
  @discardableResult static func wrapped(_ ctx: CGContext, _ text: String, _ rect: CGRect, _ size: CGFloat,
    _ ink: UIColor, pixel: Bool = false, maxLines: Int = Int.max, align: String = "center", deboss: Bool = false, breakLongWords: Bool = false, least: CGFloat? = nil) -> ControllerGeometry.WrappedText {
    let fitted = ControllerGeometry.fitWrappedText(text,width:rect.width,height:rect.height,size:size,maxLines:maxLines,breakLongWords:breakLongWords,least:least) { textWidth($0,$1,pixel) }
    let x = align == "left" ? rect.minX : rect.midX, top = rect.midY-fitted.height/2
    ctx.saveGState(); ctx.translateBy(x:x,y:0); ctx.scaleBy(x:fitted.scaleX,y:1)
    for (i,line) in fitted.lines.enumerated() { label(ctx,line,0,top+(CGFloat(i)+0.5)*fitted.lineHeight,fitted.size,ink,align:align,pixel:pixel,deboss:deboss) }
    ctx.restoreGState(); return fitted
  }
  static func lcdGeometry(_ r: CGRect, withMenu: Bool = true, quick: SurfaceKey? = nil, minimum: CGFloat = 44) -> LCDGeometry {
    let strip = r.width >= r.height*1.6, gear: CGFloat = !withMenu ? 0 : quick != nil ? max(58,minimum+8) : min(58,max(44,strip ? r.height*0.62 : r.width*0.3))
    let cx = r.maxX-12-gear/2+4, edge: CGFloat = strip && r.height < 96 ? 8 : 12
    return LCDGeometry(strip:strip,
      glass: strip || quick != nil ? CGRect(x:r.minX+12,y:r.minY+edge,width:r.width-24-gear,height:r.height-edge*2) : CGRect(x:r.minX+12,y:r.minY+12,width:r.width-24,height:r.height-24-gear),
      menu: quick != nil ? CGPoint(x:cx,y:r.midY-minimum/2) : strip ? CGPoint(x:cx,y:r.midY) : CGPoint(x:r.midX,y:r.maxY-12-gear/2+4),
      radius:quick != nil ? min(16,minimum*0.32) : min(19,gear*0.34),quick:withMenu && quick != nil ? CGPoint(x:cx,y:r.midY+minimum/2) : nil,targetSize:minimum)
  }
  static func pageDots(_ n: SurfaceNode, _ r: CGRect, menu: Bool) -> [(rect: CGRect, selected: Bool)] {
    let g = lcdGeometry(r,withMenu:menu,quick:n.quick,minimum:n.keyMinimum), b = g.glass
    guard b.height <= 170, let count = n.pageCount, count > 1 else { return [] }
    let pad = max(8,b.height * 0.12), side = g.strip ? min(b.width * 0.34,210) : 0
    let textWidth = b.width - pad * 2 - side - (g.strip ? 10 : 0)
    let right = n.timer != nil || n.meter != nil ? b.minX + pad + textWidth : b.maxX - pad
    return (0..<count).map { i in
      (CGRect(x:right - CGFloat(count - i) * 10,y:b.minY + pad + 3,width:6,height:6),i == n.pageIndex)
    }
  }
  static func recess(_ ctx: CGContext, _ p: CGPath, _ color: UIColor, _ depth: CGFloat = 1) {
    let r = p.boundingBoxOfPath
    linear(ctx, p, [color.shade(-0.1 * depth), color, color.shade(0.06 * depth)], r.minY, r.height)
    inner(ctx, p, 7 * depth, 5 * depth, c("#0000006b")); inner(ctx, p, 4, -3 * depth, c("#ffffff38"))
  }
  static func shell(_ ctx: CGContext, _ layout: SurfaceLayout, _ fit: ScreenFit, _ t: PadTheme) {
    // The gamepad's own body: the finish with its pattern, light and grain, black all round it.
    Kit.body(ctx, plate(layout), t, under: [])
    var seed: UInt32 = 7
    func next(_ n: CGFloat) -> CGFloat { seed = seed &* 1664525 &+ 1013904223; return CGFloat(seed % 10000) / 10000 * n }
    for part in layout.parts {
      let n = part.node, r = part.rect
      guard r.width > 0, r.height > 0 else { continue }
      switch n.type {
      case "lcd":
        let bezel = rr(r, 18), glass = rr(lcdGeometry(r,withMenu:part.menu,quick:part.node.quick,minimum:part.node.keyMinimum).glass, 7)
        linear(ctx, bezel, [t.bezel.shade(0.25), t.bezel, t.bezel.shade(-0.25)], r.minY, r.height); inner(ctx, bezel, 4, 3, c("#0009"))
        fill(ctx, glass, t.lcdBack); inner(ctx, glass, 5, 2, c("#000a"))
      case "keys":
        let tray = SurfaceModel.keyTray(n, r); recess(ctx, rr(tray, n.shape == "round" ? min(30, tray.width / 2) : 22), t.dpadRecess)
      case "keyboard": recess(ctx, rr(r, 22), t.dpadRecess)
      case "trackpad":
        recess(ctx,rr(r,24),t.dpadRecess.shade(-0.1),1.2)
        let pad = rr(r.insetBy(dx:10,dy:10),16)
        linear(ctx,pad,[c("#2a2d36"),c("#1b1d24"),c("#15171d")],r.minY,r.height)
        Paint.radial(ctx,pad,[c("#ffffff14"),c("#ffffff00")],center:CGPoint(x:r.midX,y:r.minY + r.height * 0.15),radius:max(r.width,r.height) * 0.6)
        inner(ctx,pad,6,3,c("#000a")); inner(ctx,pad,2,-1,c("#ffffff1f"))
        ctx.saveGState(); ctx.addPath(pad); ctx.clip(); ctx.setFillColor(c("#ffffff0d").cgColor)
        for x in stride(from:r.minX + 34,to:r.maxX - 20,by:24) { for y in stride(from:r.minY + 34,to:r.maxY - 20,by:24) { ctx.fill(CGRect(x:x,y:y,width:1.6,height:1.6)) } }; ctx.restoreGState()
      case "canvas":
        recess(ctx, rr(r.insetBy(dx: -10, dy: -10), 22), t.dpadRecess.shade(-0.12), 1.3)
        let sheet = rr(r, 10), paper = c("#f4ecd9")
        drop(ctx, sheet, 6, 3, c("#0006")); linear(ctx, sheet, [paper.shade(0.03), paper, paper.shade(-0.04)], r.minY, r.height)
        ctx.saveGState(); ctx.addPath(sheet); ctx.clip(); seed = 11
        for i in 0..<Int(ceil(max(0, r.width * r.height / 60))) { ctx.setFillColor(c(i % 2 == 1 ? "#ffffff30" : "#8a6d3a12").cgColor); let x = next(r.width), y = next(r.height); ctx.fill(CGRect(x: r.minX + x, y: r.minY + y, width: 1.2, height: 1.2)) }
        ctx.restoreGState(); inner(ctx, sheet, 6, 2, c("#5a46262e")); stroke(ctx, sheet, c("#e3d6bb"), 1)
      default: break
      }
    }
  }
  static func plate(_ layout: SurfaceLayout) -> CGPath { rr(SurfaceModel.plate(layout), 44) }
  /// Whose turn it is: the body's edge in that player's colour.
  static func turnGlow(_ ctx: CGContext, _ layout: SurfaceLayout, _ color: String, _ phase: Double) {
    let edge = plate(layout)
    ctx.saveGState(); ctx.setAlpha(0.55 + 0.35 * (0.5 + 0.5 * sin(phase))); inner(ctx, edge, 14, 0, c(color)); stroke(ctx, edge, c(color), 3); ctx.restoreGState()
  }
  /// A picture's colour on a key of `ground`: its own, made lighter on a dark key and darker on a
  /// light one until it can be seen. A colour that cannot, such as white on a white key, is the ink.
  static func legible(_ color: UIColor, on ground: UIColor, _ ink: UIColor) -> UIColor {
    let bright = light(ground)
    for step in stride(from: CGFloat(bright ? 0 : 0.12), through: 0.6, by: 0.12) {
      let mixed = color.mix(bright ? .black : .white, step)
      if LookContrast.ratio(mixed, ground) >= 3 { return mixed }
    }
    return ink
  }
  /// One size for all labels of a grid with pictures: the largest at which each fits its key on one line.
  static func gridLabel(_ keys: [(key: SurfaceKey, rect: CGRect)]) -> CGFloat {
    var size: CGFloat = 19
    for (k,r) in keys where !k.label.isEmpty && k.icon != nil {
      while size > 12, textWidth(k.label.uppercased(),size,false) > r.width-16 { size -= 0.5 }
    }
    return size
  }
  static func light(_ color: UIColor) -> Bool { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; color.getRed(&r, green: &g, blue: &b, alpha: &a); return (r * 299 + g * 587 + b * 114) * 255 / 1000 > 165 }
  static func key(_ ctx: CGContext, _ k: SurfaceKey, _ r: CGRect, _ t: PadTheme, shape: String = "round", pressed: Bool = false, selected: Bool = false) {
    guard r.width > 0, r.height > 0 else { return }
    let cx = r.midX, cy = r.midY, accent = c("#ffc94a")
    ctx.saveGState(); if k.disabled { ctx.setAlpha(k.label.isEmpty ? 0.42 : 0.68) }
    if shape == "round" {
      let radius = min(r.width, r.height) / 2, p = circle(cx, cy, radius)
      if selected { ctx.saveGState(); shadow(ctx,10,0,0,accent); stroke(ctx, circle(cx, cy, radius + 5.5), accent, 3.2); ctx.restoreGState() }
      let base = (k.color.map(c) ?? (k.tool == "width" ? t.dpad : t.rubber)).shade(pressed ? -0.24 : 0)
      drop(ctx, p, pressed ? 2 : 7, pressed ? 1 : 5)
      ctx.translateBy(x: 0, y: pressed ? 3 : 0)
      Paint.radial(ctx, p, [base.shade(pressed ? 0.12 : 0.35), base, base.shade(-0.3)], center: CGPoint(x: cx - radius * 0.3, y: cy - radius * 0.35), radius: radius * 1.45)
      inner(ctx, p, 5, -3, c("#00000059")); if pressed { inner(ctx, p, 7, 5, c("#0007")) }; stroke(ctx, p, base.shade(-0.45), 1.4)
      let gloss = CGPath(ellipseIn: CGRect(x: cx - radius * 0.6, y: cy - radius * 0.84, width: radius * 1.2, height: radius * 0.68), transform: nil)
      linear(ctx, gloss, [c(pressed ? "#ffffff38" : "#ffffff80"), c("#ffffff00")], cy - radius * 0.86, radius * 0.72)
      let ink = c(light(base) ? "#2a2410" : "#ffffff")
      if k.tool == "width" { glyph(ctx, "dot", cx, cy, max(4, min(radius * 0.9, (k.size ?? 4) * 2.2)), c("#f4ecd9")) }
      else if let icon = k.icon { glyph(ctx, icon, cx, cy, radius * 0.95, ink) }
      else { wrapped(ctx,k.label,CGRect(x:cx-radius*0.75,y:cy-radius*0.55,width:radius*1.5,height:radius*1.1),radius*0.65,ink,maxLines:2) }
    } else if shape == "screen" {
      if k.disabled && k.label.isEmpty && k.icon == nil {
        let well=rr(r.insetBy(dx:3,dy:3),min(14,r.width*0.14))
        fill(ctx,well,t.rubber.shade(-0.5));inner(ctx,well,5,3,c("#000b"));stroke(ctx,well,c("#ffffff22"),1)
        ctx.restoreGState();return
      }
      if k.fill, k.image == nil {
        // A dark rubber key. Its picture says the kind in colour; the whole key lights up while
        // what it stands for is on, so colour always means something.
        let lit = k.color.map(c) ?? c("#e9edf5"), cap = rr(r,min(16,min(r.width,r.height) * 0.17)), d = t.dpad
        let ink = selected ? c(light(lit) ? "#1d1a24" : "#ffffff") : c(light(d) ? "#26232c" : "#f3efe6")
        if selected { ctx.saveGState(); shadow(ctx,16,0,0,lit); fill(ctx,cap,lit); ctx.restoreGState() }
        drop(ctx,cap,pressed ? 2 : 6,pressed ? 1 : 4,c("#000000a6")); ctx.translateBy(x:0,y:pressed ? 3 : 0)
        if selected { linear(ctx,cap,[lit.shade(0.32),lit,lit.shade(-0.28)],r.minY,r.height) }
        else { linear(ctx,cap,[d.shade(pressed ? 0.2 : 0.7),d.shade(0.15),d.shade(-0.05)],r.minY,r.height) }
        inner(ctx,cap,2.5,2,c(pressed ? "#ffffff1f" : "#ffffff4d")); inner(ctx,cap,4,-3,c("#00000073"))
        let words = !k.label.isEmpty, size = k.labelSize > 0 ? k.labelSize : 16
        let mark = min(r.width*0.42,r.height*(words ? 0.42 : 0.52))
        let paint = selected ? ink : legible(lit,on:d,ink)
        if let icon = k.icon { glyph(ctx,icon,cx,words ? r.minY+r.height*0.37 : cy,mark,paint) }
        if words {
          let box = k.icon == nil ? r.insetBy(dx:8,dy:8) : CGRect(x:r.minX+6,y:r.minY+r.height*0.64,width:r.width-12,height:r.height*0.29)
          wrapped(ctx,k.label.uppercased(),box,k.icon == nil ? min(24,r.height*0.3) : size,ink,maxLines:k.icon == nil ? 2 : 1)
        }
        if let badge = k.badge { badgePill(ctx,badge.uppercased(),k.badgeTone,cx,r.minY+2,r.width-14,r.height*0.8) }
        ctx.restoreGState(); return
      }
      let bezel = rr(r,min(16,r.width * 0.16)), inset = max(5,r.width * 0.075), g = r.insetBy(dx:inset,dy:inset), glass = rr(g,min(10,r.width * 0.1))
      if selected { ctx.saveGState(); let color = k.color.map(c) ?? accent; shadow(ctx,14,0,0,color); stroke(ctx,rr(r.insetBy(dx:-3,dy:-3),min(18,r.width * 0.18)),color,3.5); ctx.restoreGState() }
      drop(ctx,bezel,pressed ? 2 : 7,pressed ? 1 : 5,c("#00000099")); ctx.translateBy(x:0,y:pressed ? 3 : 0)
      linear(ctx,bezel,[t.rubber.shade(0.25),t.rubber,t.rubber.shade(-0.25)],r.minY,r.height); inner(ctx,bezel,2,2,c(pressed ? "#ffffff14" : "#ffffff40"))
      let lit = k.color.map(c) ?? c("#e9edf5")
      var ink = lit
      if k.fill {
        // A vivid keycap: the colour fills the glass, glossy, with white (or dark) art on it.
        linear(ctx,glass,[lit.shade(0.32),lit,lit.shade(-0.32)],g.minY,g.height)
        Paint.radial(ctx,glass,[c("#ffffff55"),c("#ffffff00")],center:CGPoint(x:cx - g.width * 0.2,y:g.minY + g.height * 0.15),radius:g.width * 0.7)
        inner(ctx,glass,3,-2,c("#0000004d")); inner(ctx,glass,2,2,c("#ffffff59"))
        ink = c(light(lit) ? "#1d1a24" : "#ffffff")
      } else {
        linear(ctx,glass,[c("#1b1e27"),c("#0f1117")],r.minY,r.height)
        Paint.radial(ctx,glass,[lit.withAlphaComponent(0.2),lit.withAlphaComponent(0)],center:CGPoint(x:cx,y:cy - r.height * 0.1),radius:r.width * 0.55); inner(ctx,glass,4,2,c("#000c"))
      }
      let pill = k.badge.map { badgeBox($0.uppercased(),g.width,g.height) }
      let inline = pill != nil && g.width > g.height*1.6 && g.height < pill!.height*4 && ControllerGeometry.inlineBadge(width:g.width,pillWidth:pill!.width,gap:10)
      let room = inline ? pill!.width+10 : 0, gcx = cx-room/2, gw = g.width-room
      let glyphSize = max(0,min(gw,g.height)*0.42)
      if let icon = k.icon, glyphSize >= 4 { glyph(ctx,icon,gcx,g.minY+g.height*(k.label.isEmpty ? 0.5 : 0.34),glyphSize,ink) }
      let below = pill != nil && !inline && k.icon == nil ? max(0,pill!.height*0.55+2-g.height*0.12) : 0
      if !k.label.isEmpty { wrapped(ctx,k.label.uppercased(),CGRect(x:gcx-gw*0.43,y:g.minY+g.height*(k.icon != nil ? 0.60 : 0.12)+below,width:gw*0.86,height:g.height*(k.icon != nil ? 0.34 : 0.76)-below),k.icon != nil ? max(11,g.height*0.20) : max(10,g.height*0.42),k.fill ? ink : lit,pixel:false,maxLines:2) }
      let glare = CGMutablePath(); glare.move(to:g.origin); glare.addLine(to:CGPoint(x:g.minX + g.width * 0.6,y:g.minY)); glare.addLine(to:CGPoint(x:g.minX,y:g.minY + g.height * 0.45)); glare.closeSubpath()
      ctx.saveGState(); ctx.addPath(glass); ctx.clip(); fill(ctx,glare,c("#ffffff0d")); ctx.setFillColor(c(k.fill ? "#0000000d" : "#0000001a").cgColor)
      ctx.restoreGState()
      if let badge = k.badge { badgePill(ctx,badge.uppercased(),k.badgeTone,inline ? g.maxX-5-pill!.width/2 : cx,inline ? cy : g.minY,g.width,g.height) }
    } else if shape == "paddle" {
      // A long side key, moulded like the shoulders: its icon above its name, with tall names along its length.
      let radius = min(r.width / 2,22), p = rr(r,radius), base = (k.color.map(c) ?? t.bumper).shade(pressed ? -0.24 : -0.04)
      if selected { ctx.saveGState(); shadow(ctx,10,0,0,accent); stroke(ctx, rr(r.insetBy(dx: -4, dy: -4), radius + 4), accent, 3); ctx.restoreGState() }
      drop(ctx,p,pressed ? 2 : 7,pressed ? 1 : 5,c("#00000080")); ctx.translateBy(x:0,y:pressed ? 3 : 0)
      Paint.linear(ctx,p,[base.shade(0.14),base,base.shade(-0.16)],from:CGPoint(x:r.minX,y:0),to:CGPoint(x:r.maxX,y:0))
      inner(ctx,p,3,2,c(pressed ? "#ffffff1a" : "#ffffff80")); inner(ctx,p,5,-3,c("#00000033"))
      let ink = k.color == nil ? t.print : c(light(base) ? "#2a2410" : "#ffffff")
      let tall = r.height > r.width * 1.4, both = k.icon != nil && !k.label.isEmpty
      let pill = k.badge.map { badgeBox($0.uppercased(),r.width-8,min(r.height,r.width)) }
      let short = pill != nil && !tall && r.height < pill!.height*4
      let inline = short && ControllerGeometry.inlineBadge(width:r.width,pillWidth:pill!.width,gap:12)
      let room = inline ? pill!.width+12 : 0, ccx = cx-room/2, cw = r.width-room
      let top = short && !inline ? pill!.height*0.55+2 : 0, ch = r.height-top, ccy = r.minY+top+ch/2
      let iconSize = max(0,min(cw*0.55,ch*0.32,28)), iconY = both ? r.minY+top+(tall ? max(iconSize*0.75+12,ch*0.22) : ch*0.3) : ccy
      if let icon = k.icon, iconSize >= 4 { glyph(ctx,icon,ccx,iconY,iconSize,ink) }
      if !k.label.isEmpty {
        let along = tall ? (both ? ch*0.56 : ch) : cw, across = tall ? r.width : (both ? ch*0.45 : ch)
        let labelY = both ? r.minY+top+ch*(tall ? 0.65 : 0.77) : ccy
        if along > 4 && across > 4 {
          ctx.saveGState(); ctx.translateBy(x:ccx,y:labelY); if tall { ctx.rotate(by:-.pi/2) }
          wrapped(ctx,k.label,CGRect(x:-along*0.41,y:-across*0.38,width:along*0.82,height:across*0.76),min(across*0.46,26),ink,maxLines:2,deboss:k.color == nil)
          ctx.restoreGState()
        }
      }
      if let badge = k.badge { badgePill(ctx,badge.uppercased(),k.badgeTone,inline ? r.maxX-6-pill!.width/2 : cx,inline ? cy : r.minY+6,r.width-8,min(r.height,r.width)) }
    } else {
      let radius = shape == "tile" ? 16 : min(12, min(r.width, r.height) * 0.22), p = rr(r, radius)
      if selected { ctx.saveGState(); shadow(ctx,10,0,0,accent); stroke(ctx, rr(r.insetBy(dx: -4, dy: -4), radius + 4), accent, 3); ctx.restoreGState() }
      let candy = k.disabled ? nil : k.color.map(c)
      let base = (candy ?? t.bumper).shade(pressed ? -0.22 : 0)
      drop(ctx, p, pressed ? 2 : 6, pressed ? 1 : 4, c("#00000080")); ctx.translateBy(x: 0, y: pressed ? 3 : 0)
      if candy != nil {
        linear(ctx, p, [base.shade(0.3), base, base.shade(-0.26)], r.minY, r.height)
        inner(ctx, p, 5, -3, c("#00000059")); stroke(ctx, p, base.shade(-0.45), 1.4)
        let gloss = rr(CGRect(x: r.minX + 6, y: r.minY + 4, width: r.width - 12, height: r.height * 0.4), radius * 0.8)
        linear(ctx, gloss, [c(pressed ? "#ffffff30" : "#ffffff73"), c("#ffffff00")], r.minY + 4, r.height * 0.4)
      } else {
        linear(ctx, p, [base.shade(0.16), base, base.shade(-0.14)], r.minY, r.height)
        inner(ctx, p, 2, 2, c(pressed ? "#ffffff1f" : "#ffffff8c")); inner(ctx, p, 4, -3, c("#00000033"))
      }
      let ink = candy == nil ? t.print : c(light(base) ? "#2a2410" : "#ffffff")
      if let icon = k.icon { glyph(ctx, icon, cx, cy, min(r.width, r.height) * 0.5, ink) }
      else {
        let box = CGRect(x:r.minX+r.width*0.09,y:r.minY+r.height*0.12,width:r.width*0.82,height:r.height*0.76)
        let size = min(r.height*0.46,shape == "tile" ? 36 : 32)
        // A name stays whole, smaller if need be. Only a word still too wide at 12 is split.
        let least = min(size*0.6,12)
        let breakName = k.label.split(whereSeparator:\.isWhitespace).contains { textWidth(String($0),least,false) > box.width }
        wrapped(ctx,k.label,box,size,ink,maxLines:2,deboss:k.color == nil,breakLongWords:breakName,least:least)
      }
    }
    ctx.restoreGState()
  }
  static func badgeBox(_ text: String, _ gw: CGFloat, _ gh: CGFloat) -> CGSize {
    let h = max(12,gh*0.24)
    return CGSize(width:min(gw+h*0.4,textWidth(text,h*0.62,true)+h*1.2),height:h)
  }
  /// A live value on a key, kept clear of the label.
  static func badgePill(_ ctx: CGContext, _ text: String, _ tone: String?, _ cx: CGFloat, _ top: CGFloat, _ gw: CGFloat, _ gh: CGFloat) {
    let h = max(12, gh * 0.24), size = h * 0.62
    let width = (text as NSString).size(withAttributes: [.font: font(size, true)]).width
    let w = min(gw + h * 0.4, width + h * 1.2), pill = rr(CGRect(x: cx - w / 2, y: top - h / 2, width: w, height: h), h / 2)
    ctx.saveGState(); shadow(ctx, 4, 0, 1, c("#00000080")); fill(ctx, pill, c(tone == "alert" ? "#e5383b" : tone == "good" ? "#22b46b" : "#000000b8")); ctx.restoreGState()
    stroke(ctx, pill, c("#ffffff40"), 1)
    label(ctx, text, cx, top, size, .white, pixel: true, maxWidth: w - h * 0.6)
  }
  static func glyph(_ ctx: CGContext, _ icon: String, _ cx: CGFloat, _ cy: CGFloat, _ s: CGFloat, _ color: UIColor) {
    ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.setStrokeColor(color.cgColor); ctx.setFillColor(color.cgColor); ctx.setLineWidth(max(2, s * 0.16)); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    if extendedGlyph(ctx,icon,s,color) || iconsTwoGlyph(ctx,icon,s,color) { ctx.restoreGState(); return }
    let p = CGMutablePath()
    func move(_ x: CGFloat, _ y: CGFloat) { p.move(to: CGPoint(x: x * s, y: y * s)) }
    func line(_ x: CGFloat, _ y: CGFloat) { p.addLine(to: CGPoint(x: x * s, y: y * s)) }
    func draw() { ctx.addPath(p); ctx.strokePath() }
    func solid() { ctx.addPath(p); ctx.fillPath() }
    switch icon {
    case "undo":
      p.addArc(center: CGPoint(x: s * 0.08, y: s * 0.08), radius: s * 0.42, startAngle: .pi * 1.05, endAngle: .pi * 2.3, clockwise: false); draw()
      let ax = 0.08 + cos(CGFloat.pi * 1.05) * 0.42, ay = 0.08 + sin(CGFloat.pi * 1.05) * 0.42
      let head = CGMutablePath(); head.move(to: CGPoint(x: (ax - 0.2) * s, y: (ay - 0.02) * s)); head.addLine(to: CGPoint(x: (ax + 0.02) * s, y: (ay + 0.22) * s)); head.addLine(to: CGPoint(x: (ax + 0.16) * s, y: (ay - 0.12) * s)); head.closeSubpath(); fill(ctx, head, color)
    case "clear", "cross": move(-0.36,-0.36); line(0.36,0.36); move(0.36,-0.36); line(-0.36,0.36); draw()
    case "check": move(-0.4,0); line(-0.1,0.32); line(0.42,-0.34); draw()
    case "back", "left", "next", "right", "up", "down":
      ctx.rotate(by: ["back":CGFloat.pi,"left":.pi,"next":0,"right":0,"up": -.pi / 2,"down":.pi / 2][icon] ?? 0)
      move(-0.2,-0.36); line(0.22,0); line(-0.2,0.36); draw()
    case "dot": fill(ctx, circle(0, 0, s * 0.5), color)
    case "play": move(-0.26,-0.36); line(0.38,0); line(-0.26,0.36); p.closeSubpath(); solid()
    case "delete":
      move(-0.5,0); line(-0.2,-0.34); line(0.5,-0.34); line(0.5,0.34); line(-0.2,0.34); p.closeSubpath(); ctx.setLineWidth(max(1.6,s * 0.12)); draw()
      let cross = CGMutablePath(); cross.move(to: CGPoint(x: -s * 0.02, y: -s * 0.14)); cross.addLine(to: CGPoint(x: s * 0.26, y: s * 0.14)); cross.move(to: CGPoint(x: s * 0.26, y: -s * 0.14)); cross.addLine(to: CGPoint(x: -s * 0.02, y: s * 0.14)); ctx.addPath(cross); ctx.strokePath()
    case "shift": move(0,-0.42); line(0.4,0.02); line(0.18,0.02); line(0.18,0.38); line(-0.18,0.38); line(-0.18,0.02); line(-0.4,0.02); p.closeSubpath(); ctx.setLineWidth(max(1.6,s * 0.11)); draw()
    case "globe":
      ctx.setLineWidth(max(1.4,s * 0.09)); p.addEllipse(in: CGRect(x: -s * 0.4,y: -s * 0.4,width:s * 0.8,height:s * 0.8)); move(-0.4,0); line(0.4,0); draw(); ctx.strokeEllipse(in: CGRect(x: -s * 0.17,y: -s * 0.4,width:s * 0.34,height:s * 0.8))
    case "pause": ctx.fill(CGRect(x: -s * 0.3,y: -s * 0.34,width:s * 0.2,height:s * 0.68)); ctx.fill(CGRect(x:s * 0.1,y: -s * 0.34,width:s * 0.2,height:s * 0.68))
    case "star", "heart", "eye", "lock", "bell", "mic": fill(ctx, circle(0,0,s * 0.3), color)
    default: break
    }
    ctx.restoreGState()
  }
  static func menu(_ ctx: CGContext, _ g: LCDGeometry, _ t: PadTheme, _ down: Bool) {
    ctx.saveGState(); ctx.translateBy(x: 0, y: down ? 2 : 0)
    let p = circle(g.menu.x, g.menu.y, g.radius), base = t.rubber.shade(down ? -0.2 : 0)
    drop(ctx,p,down ? 2 : 5,down ? 1 : 3.5)
    linear(ctx,p,[base.shade(0.3),base,base.shade(-0.2)],g.menu.y - g.radius,g.radius * 2)
    inner(ctx,p,2,2,c(down ? "#ffffff1a" : "#ffffff59"))
    Kit.gear(ctx, center: g.menu, radius: g.radius, color: g.radius <= 17 ? (light(t.rubber) ? c("#2a2410") : c("#f4f0ff")) : t.print.shade(0.25)); ctx.restoreGState()
  }
  static func quickKey(_ ctx: CGContext, _ g: LCDGeometry, _ t: PadTheme, _ key: SurfaceKey, _ down: Bool) {
    guard let center = g.quick else { return }
    ctx.saveGState(); ctx.translateBy(x:0,y:down ? 2 : 0)
    let p = circle(center.x,center.y,g.radius), base = t.rubber.shade(down ? -0.2 : 0)
    drop(ctx,p,down ? 2 : 5,down ? 1 : 3.5); linear(ctx,p,[base.shade(0.3),base,base.shade(-0.2)],center.y-g.radius,g.radius*2)
    inner(ctx,p,2,2,c(down ? "#ffffff1a" : "#ffffff59"))
    glyph(ctx,key.icon ?? "keyboard",center.x,center.y,g.radius*1.25,light(t.rubber) ? c("#2a2410") : c("#f4f0ff"));ctx.restoreGState()
  }
  static func segments(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fraction: Double, _ ink: UIColor, _ cells: Int = 12) {
    guard cells > 0 else { return }
    let gap = max(1.5,w / CGFloat(cells) * 0.18), cw = (w - gap * CGFloat(cells - 1)) / CGFloat(cells), on = Int((fraction * Double(cells)).rounded())
    for i in 0..<cells { ctx.setFillColor((i < on ? ink : ink.withAlphaComponent(34 / 255)).cgColor); ctx.fill(CGRect(x:x + CGFloat(i) * (cw + gap),y:y,width:cw,height:h)) }
  }
  struct Live { var turn: SurfaceTurn?, menu = true, blink = true, entry: [String]?, slots: Int?, tip = "", timerLeft: Double?, flash: SurfaceFlash?, flashAge: Double = 0 }
  static func tone(_ name: String, _ fallback: UIColor) -> UIColor { ["good":c("#1d6b2a"),"bad":c("#8a1d16"),"alert":c("#8a5a00")][name] ?? fallback }
  /// The bottom of the LCD meter's cells. Beside a timer in a strip's side column the timer's bar sits at mid-height,
  /// so the meter takes the bottom row under it (Ink Heist's drawing screen put its INK row on the bar).
  static func meterBaseline(gy: CGFloat, gh: CGFloat, pad: CGFloat, stacked: Bool, side: CGFloat, timer: Bool, statsTop: CGFloat, timerBlock: CGFloat, small: CGFloat) -> CGFloat {
    stacked ? statsTop+timerBlock+small*1.05 : side > 0 && timer ? gy+gh-pad : gy+gh-pad-(timer ? 15 : 5)
  }
  static func timerText(_ seconds: Double) -> String { let v = Int(ceil(seconds)); return String(format:"%d:%02d", v / 60, v % 60) }
  @discardableResult static func lcd(_ ctx: CGContext, _ r: CGRect, _ t: PadTheme, _ n: SurfaceNode, _ live: Live) -> ControllerGeometry.WrappedText? {
    let g = lcdGeometry(r,withMenu:live.menu,quick:n.quick,minimum:n.keyMinimum), b = g.glass, gx = b.minX, gy = b.minY, gw = b.width, gh = b.height, ink = t.lcdInk
    guard gw > 0, gh > 0 else { return nil }
    ctx.saveGState(); ctx.addPath(rr(b,7)); ctx.clip()
    let pad = min(max(8,gh * 0.12),max(8,gw * 0.06))
    var titleX = gx + pad
    if let turn = live.turn {
      let lit = !turn.you || live.blink, lamp = circle(gx + pad + 5,gy + pad + 6,5.2), color = c(turn.color)
      Paint.radial(ctx, lamp, lit ? [color.shade(0.6),color,color.shade(-0.4)] : [ink.withAlphaComponent(0.2),ink.withAlphaComponent(34 / 255)], center: CGPoint(x:gx + pad + 4,y:gy + pad + 4), radius:8)
      if lit { ctx.saveGState(); shadow(ctx,8,0,0,color); Paint.radial(ctx, lamp, [color.shade(0.6),color,color.shade(-0.4)], center: CGPoint(x:gx + pad + 4,y:gy + pad + 4), radius:8); ctx.restoreGState() }
      titleX += 16
    }
    // Another player's name, sent by the game, by the name rule (L10n.Catalog.nameIsTheLanguages).
    let title = (n.title.isEmpty ? live.turn.map { $0.you ? tr("YOUR TURN") : tr("{0}'S TURN", $0.name.isEmpty ? tr("PLAYER") : L10n.surfaceName($0.name)) } ?? "" : n.title).uppercased()
    let left = live.timerLeft ?? n.timer?.left ?? 0
    let large = gh > 170, stats = n.timer != nil || n.meter != nil
    let side = g.strip && !large && stats ? min(gw*0.26,190) : 0
    let textWidth = max(1,gw-pad*2-side-(side > 0 ? 16 : 0)), small = min(large ? 20 : 14,gh*0.2)
    let pageRoom = n.pageCount.map { min(textWidth*0.3,CGFloat($0*14+10)) } ?? 0
    let titleRoom = textWidth-(titleX-gx-pad)-(large && n.timer != nil ? 130 : 0)-pageRoom
    wrapped(ctx,title,CGRect(x:titleX,y:gy+pad-2,width:max(1,titleRoom),height:small*1.2),small,ink,pixel:true,maxLines:1,align:"left")
    // A strip is one row: the word as large as the glass allows, its note beside it, the pages at the end.
    let row = g.strip && !large && !n.entry
    if let count = n.pageCount, count > 1 {
      let space = min(textWidth*0.3,CGFloat(count*14)), step = space/CGFloat(count), size = min(8,step*0.6), right = gx+pad+textWidth
      for i in 0..<count { ctx.setFillColor((i == n.pageIndex ? ink : ink.withAlphaComponent(0.25)).cgColor); ctx.fill(CGRect(x:right-CGFloat(count-i)*step,y:row ? gy+gh/2-size/2 : gy+pad+3,width:size,height:size)) }
    }
    let sub = n.sub.isEmpty ? (live.tip.isEmpty ? "" : tr("TIP: {0}", live.tip)) : n.sub
    let subHeight = sub.isEmpty || row ? 0 : min(small*2.4,gh*0.24), stacked = side == 0 && !large
    let timerSize = side > 0 ? min(38,gh*0.44) : min(26,gh*(stacked ? 0.14 : 0.25)), barHeight = max(3,min(6,gh*0.06))
    let timerBlock = n.timer != nil ? timerSize*1.4+barHeight+6 : 0, meterBlock = n.meter != nil ? small*1.3+4 : 0
    let bottomStats = stacked ? timerBlock+meterBlock : large && stats ? 30 : 0, statsTop = gy+gh-pad-bottomStats
    let mainTop = title.isEmpty && !large ? gy+pad*0.6 : gy+pad+small*1.2+3, subTop = gy+gh-(row ? pad*0.6 : pad)-bottomStats-subHeight
    let mainHeight = max(1,subTop-mainTop-(sub.isEmpty || row ? 0 : 5)), mainSize = max(12,large ? min(100,gh*0.3) : min(48,mainHeight*0.98))
    // A long name goes down to the size it always had before its letters are made narrower.
    let least = (large ? min(78,gh*0.2) : min(34,gh*0.34))*0.6
    var fitted: ControllerGeometry.WrappedText?
    if n.entry, let chars = live.entry { entry(ctx,gx+pad,mainTop+mainHeight/2,textWidth,min(mainSize,mainHeight*0.8),chars,live.slots,ink,live.blink) }
    else if row {
      let natural = SurfacePaint.textWidth(n.text.uppercased(),mainSize,true), whole = textWidth-pageRoom
      let main = sub.isEmpty ? whole : n.text.isEmpty ? 0 : min(natural,whole*0.62), note = whole-main-(main > 0 ? 22 : 0)
      if main > 0 { fitted = wrapped(ctx,n.text.uppercased(),CGRect(x:gx+pad,y:mainTop,width:main+1,height:mainHeight),mainSize,tone(n.tone,ink),pixel:true,align:"left",breakLongWords:true,least:least) }
      if !sub.isEmpty, note > 90 { wrapped(ctx,sub.uppercased(),CGRect(x:gx+pad+whole-note,y:mainTop,width:note,height:mainHeight),main > 0 ? 13 : 20,ink,pixel:true,maxLines:3,align:"left") }
    }
    else { fitted = wrapped(ctx,n.text.uppercased(),CGRect(x:gx+pad,y:mainTop,width:textWidth,height:mainHeight),mainSize,tone(n.tone,ink),pixel:true,align:large ? "center" : "left",breakLongWords:true,least:least) }
    if !sub.isEmpty, !row { wrapped(ctx,sub.uppercased(),CGRect(x:gx+pad,y:subTop,width:textWidth,height:subHeight),small,ink,pixel:true,maxLines:2,align:large ? "center" : "left") }
    if let timer = n.timer {
      let low = ceil(left) <= 10 && left > 0, sx = side > 0 ? gx+gw-pad-side : gx+pad, sw = side > 0 ? side : gw-pad*2
      let ty = large ? gy+pad+10 : side > 0 ? gy+pad+gh*0.16 : statsTop+timerSize*0.6
      if !low || live.blink { label(ctx,timerText(left),large ? gx+gw-pad : side > 0 ? sx+sw : sx+sw/2,ty,large ? min(40,gh*0.25) : timerSize,low ? tone("bad",ink) : ink,align:large || side > 0 ? "right" : "center",pixel:true,maxWidth:large ? 130 : sw) }
      segments(ctx,sx,large ? gy+gh-pad-6 : side > 0 ? gy+gh*0.5 : statsTop+timerSize*1.4,sw,barHeight,min(1,left/timer.total),ink,14)
    }
    if let m = n.meter {
      let sx = side > 0 ? gx+gw-pad-side : gx+pad, sw = side > 0 ? side : gw-pad*2
      let y = meterBaseline(gy:gy,gh:gh,pad:pad,stacked:stacked,side:side,timer:n.timer != nil,statsTop:statsTop,timerBlock:timerBlock,small:small)
      let lw = label(ctx,m.label.uppercased(),sx,y-small*0.4,small,ink,align:"left",pixel:true,maxWidth:sw*0.45)
      segments(ctx,sx+lw+8,y-small*0.8,max(1,sw-lw-8),max(3,small*0.8),m.value/m.max,ink,10)
    }
    flash(ctx,b,t,live); ctx.restoreGState()
    return fitted
  }
  static func flash(_ ctx: CGContext, _ b: CGRect, _ t: PadTheme, _ live: Live) {
    if let f = live.flash {
      let alpha = max(0,min(1,(1.4 - live.flashAge) / 0.25))
      if alpha > 0 { ctx.setAlpha(alpha); ctx.setFillColor(tone(f.tone,t.lcdInk).cgColor); ctx.fill(b); let text = f.text.uppercased(); wrapped(ctx,text,b.insetBy(dx:12,dy:8),min(b.height > 170 ? 72 : 36,b.height*0.42),t.lcdBack,pixel:true); ctx.setAlpha(1) }
    }
    ctx.setFillColor(c("#0000000c").cgColor)
    for y in stride(from:b.minY,to:b.maxY,by:2) { ctx.fill(CGRect(x:b.minX,y:y,width:b.width,height:0.65)) }
  }
  static func entry(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat, _ chars: [String], _ slots: Int?, _ ink: UIColor, _ blink: Bool) {
    if let n = slots, n > 0 {
      let gap = max(4,size * 0.22), cell = min(size * 1.05,(width - gap * CGFloat(n - 1)) / CGFloat(n))
      for i in 0..<n {
        let cx = x + CGFloat(i) * (cell + gap), top = y - cell * 0.55, h = cell * 1.1
        ctx.setFillColor(ink.withAlphaComponent(20 / 255).cgColor); ctx.fill(CGRect(x:cx,y:top,width:cell,height:h))
        ctx.setFillColor((i == chars.count && blink ? ink : ink.withAlphaComponent(0.4)).cgColor); let line = max(2.5,cell * 0.1); ctx.fill(CGRect(x:cx,y:top + h - line,width:cell,height:line))
        // What the player typed, in their language's capitals (şiir reads ŞİİR in Turkish).
        if i < chars.count { label(ctx,L10n.typedCapitals(chars[i]),cx + cell / 2,y - cell * 0.04,cell * 0.72,ink,pixel:true) }
      }
      return
    }
    let text = L10n.typedCapitals(chars.joined()), s = fitSize(text + "M",width,size,min:10), w = label(ctx,text,x,y,s,ink,align:"left",pixel:true)
    if blink { ctx.setFillColor(ink.cgColor); ctx.fill(CGRect(x:x + w + 3,y:y - s * 0.5,width:max(2,s * 0.12),height:s)) }
  }
  static func strokes(_ ctx: CGContext, _ r: CGRect, _ strokes: [SurfaceStroke]) {
    ctx.saveGState(); ctx.addPath(rr(r,10)); ctx.clip(); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    for s in strokes {
      guard let first = s.points.first else { continue }
      ctx.setStrokeColor(c(s.color).cgColor); ctx.setLineWidth(s.width * r.width / 700)
      ctx.move(to: CGPoint(x:r.minX + first.x * r.width,y:r.minY + first.y * r.height))
      if s.points.count == 1 { ctx.addLine(to: CGPoint(x:r.minX + first.x * r.width + 0.01,y:r.minY + first.y * r.height)) }
      for p in s.points.dropFirst() { ctx.addLine(to: CGPoint(x:r.minX + p.x * r.width,y:r.minY + p.y * r.height)) }
      ctx.strokePath()
    }
    ctx.restoreGState()
  }
  static func secretCover(_ ctx: CGContext, _ r: CGRect, _ t: PadTheme, _ text: String, _ menu: Bool, quick: SurfaceKey? = nil, minimum: CGFloat = 44) {
    let b = lcdGeometry(r,withMenu:menu,quick:quick,minimum:minimum).glass
    ctx.saveGState(); ctx.addPath(rr(b,7)); ctx.clip(); ctx.setFillColor(t.lcdBack.cgColor); ctx.fill(b)
    ctx.setStrokeColor(t.lcdInk.withAlphaComponent(31 / 255).cgColor); ctx.setLineWidth(3)
    for x in stride(from:b.minX - b.height,to:b.maxX,by:14) { ctx.move(to:CGPoint(x:x,y:b.maxY)); ctx.addLine(to:CGPoint(x:x + b.height,y:b.minY)); ctx.strokePath() }
    let size = max(11,min(22,b.height * 0.12)); glyph(ctx,"eye",b.midX,b.midY - size * 1.3,size * 1.6,t.lcdInk)
    wrapped(ctx,text.uppercased(),CGRect(x:b.minX+15,y:b.midY,width:b.width-30,height:b.height*0.35),size,t.lcdInk,pixel:true)
    ctx.setFillColor(c("#0000000c").cgColor); for y in stride(from:b.minY,to:b.maxY,by:2) { ctx.fill(CGRect(x:b.minX,y:y,width:b.width,height:0.65)) }; ctx.restoreGState()
  }
  static func trackpadTouches(_ ctx: CGContext, _ r: CGRect, _ points: [CGPoint], dragging: Bool) {
    ctx.saveGState(); ctx.addPath(rr(r.insetBy(dx:10,dy:10),16)); ctx.clip()
    let color = c(dragging ? "#ffc94a" : "#9fd0ff")
    for p in points { Paint.radial(ctx,circle(p.x,p.y,38),[color.withAlphaComponent(85 / 255),color.withAlphaComponent(0)],center:p,radius:38) }; ctx.restoreGState()
  }
  static func paperNote(_ ctx: CGContext, _ r: CGRect, _ text: String) { fill(ctx,rr(r,10),c("#f4ecd9b3")); label(ctx,text.uppercased(),r.midX,r.midY,min(22,r.height * 0.09),c("#6b5a3a"),pixel:true,maxWidth:r.width * 0.8) }
}
