import UIKit

extension SurfacePaint {
  // Extended SDK glyphs share the key's coordinate origin. Paths are the same normalized
  // paths as the web painter, including the red strike through a muted microphone.
  static func extendedGlyph(_ ctx: CGContext, _ icon: String, _ size: CGFloat, _ color: UIColor) -> Bool {
    let supported = Set(["mic","mic-off","speaker","speaker-off","volume-up","volume-down","plus","minus","skip-next","skip-prev","refresh","gamepad","tab","home","camera","chat","star","heart","lock","bell","eye","keyboard","trackpad"])
    guard supported.contains(icon), size > 0 else { return false }
    ctx.saveGState(); ctx.scaleBy(x:size,y:size)
    let p = CGMutablePath()
    func move(_ x: CGFloat, _ y: CGFloat) { p.move(to:CGPoint(x:x,y:y)) }
    func line(_ x: CGFloat, _ y: CGFloat) { p.addLine(to:CGPoint(x:x,y:y)) }
    func draw() { ctx.addPath(p); ctx.strokePath() }
    func solid() { ctx.addPath(p); ctx.fillPath() }
    func width(_ minimum: CGFloat, _ fraction: CGFloat) { ctx.setLineWidth(max(minimum / size,fraction)) }
    switch icon {
    case "keyboard", "trackpad":
      width(1.5,0.08); stroke(ctx,rr(CGRect(x:-0.48,y:-0.34,width:0.96,height:0.68),0.09),color,max(1.5/size,0.08))
      if icon == "keyboard" { for row in 0..<2 { for col in 0..<4 { ctx.setFillColor(color.cgColor);ctx.fill(CGRect(x:-0.34+CGFloat(col)*0.21,y:-0.21+CGFloat(row)*0.22,width:0.12,height:0.1)) } };ctx.fill(CGRect(x:-0.25,y:0.2,width:0.5,height:0.07)) }
      else { move(-0.43,0.12);line(0.43,0.12);move(0,0.12);line(0,0.32);draw() }

    case "mic", "mic-off":
      width(1.8,0.1); fill(ctx,rr(CGRect(x:-0.16,y:-0.46,width:0.32,height:0.56),0.16),color)
      p.addArc(center:CGPoint(x:0,y:-0.12),radius:0.3,startAngle:0.15 * .pi,endAngle:0.85 * .pi,clockwise:false)
      move(0,0.18); line(0,0.36); move(-0.18,0.38); line(0.18,0.38); draw()
      if icon == "mic-off" { let x = CGMutablePath(); x.move(to:CGPoint(x:-0.42,y:-0.42)); x.addLine(to:CGPoint(x:0.42,y:0.42)); stroke(ctx,x,c("#ff5a5a"),max(2.4 / size,0.13)) }
    case "speaker", "speaker-off", "volume-up", "volume-down":
      let body = CGMutablePath(); body.move(to:CGPoint(x:-0.46,y:-0.14)); for q in [CGPoint(x:-0.24,y:-0.14),CGPoint(x:0,y:-0.38),CGPoint(x:0,y:0.38),CGPoint(x:-0.24,y:0.14),CGPoint(x:-0.46,y:0.14)] { body.addLine(to:q) }; body.closeSubpath(); fill(ctx,body,color); width(1.8,0.09)
      if icon == "speaker-off" { move(0.14,-0.16); line(0.46,0.16); move(0.46,-0.16); line(0.14,0.16) }
      else if icon == "volume-up" || icon == "volume-down" { move(0.16,0); line(0.48,0); if icon == "volume-up" { move(0.32,-0.16); line(0.32,0.16) } }
      else { p.addArc(center:CGPoint(x:0.04,y:0),radius:0.22,startAngle:-0.3 * .pi,endAngle:0.3 * .pi,clockwise:false); move(0.04 + cos(-0.3 * .pi) * 0.38,sin(-0.3 * .pi) * 0.38); p.addArc(center:CGPoint(x:0.04,y:0),radius:0.38,startAngle:-0.3 * .pi,endAngle:0.3 * .pi,clockwise:false) }; draw()
    case "plus", "minus": width(2,0.16); move(-0.36,0); line(0.36,0); if icon == "plus" { move(0,-0.36); line(0,0.36) }; draw()
    case "skip-next", "skip-prev":
      if icon == "skip-prev" { ctx.scaleBy(x:-1,y:1) }; move(-0.4,-0.32); line(0.12,0); line(-0.4,0.32); p.closeSubpath(); solid(); ctx.fill(CGRect(x:0.18,y:-0.32,width:0.14,height:0.64))
    case "refresh":
      width(1.8,0.11); p.addArc(center:.zero,radius:0.34,startAngle:-0.15 * .pi,endAngle:1.5 * .pi,clockwise:false); draw()
      let ax = cos(-0.15 * CGFloat.pi) * 0.34, ay = sin(-0.15 * CGFloat.pi) * 0.34, head = CGMutablePath()
      head.move(to:CGPoint(x:ax - 0.06,y:ay - 0.26)); head.addLine(to:CGPoint(x:ax + 0.16,y:ay + 0.04)); head.addLine(to:CGPoint(x:ax - 0.2,y:ay + 0.04)); head.closeSubpath(); fill(ctx,head,color)
    case "gamepad":
      stroke(ctx,rr(CGRect(x:-0.48,y:-0.24,width:0.96,height:0.5),0.24),color,max(1.8 / size,0.09)); move(-0.3,0); line(-0.1,0); move(-0.2,-0.1); line(-0.2,0.1); draw(); fill(ctx,circle(0.2,-0.06,0.055),color); fill(ctx,circle(0.32,0.06,0.055),color)
    case "tab", "home":
      width(1.6,0.09)
      if icon == "tab" { stroke(ctx,rr(CGRect(x:-0.44,y:-0.3,width:0.88,height:0.62),0.08),color,max(1.6 / size,0.09)); move(-0.44,-0.12); line(0.44,-0.12) }
      else { move(-0.42,-0.02); line(0,-0.4); line(0.42,-0.02); move(-0.28,-0.12); line(-0.28,0.36); line(0.28,0.36); line(0.28,-0.12) }; draw()
    case "camera":
      fill(ctx,rr(CGRect(x:-0.46,y:-0.24,width:0.6,height:0.48),0.08),color); move(0.18,-0.08); line(0.46,-0.24); line(0.46,0.24); line(0.18,0.08); p.closeSubpath(); solid()
    case "chat":
      fill(ctx,rr(CGRect(x:-0.44,y:-0.34,width:0.88,height:0.56),0.14),color); move(-0.2,0.2); line(-0.3,0.42); line(0,0.2); p.closeSubpath(); solid()
    case "star":
      for i in 0..<10 { let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 1 ? 0.2 : 0.46; if i == 0 { move(cos(a) * r,sin(a) * r) } else { line(cos(a) * r,sin(a) * r) } }; p.closeSubpath(); solid()
    case "heart":
      move(0,0.38); p.addCurve(to:CGPoint(x:0,y:-0.18),control1:CGPoint(x:-0.6,y:-0.02),control2:CGPoint(x:-0.3,y:-0.52)); p.addCurve(to:CGPoint(x:0,y:0.38),control1:CGPoint(x:0.3,y:-0.52),control2:CGPoint(x:0.6,y:-0.02)); solid()
    case "lock":
      fill(ctx,rr(CGRect(x:-0.32,y:-0.06,width:0.64,height:0.46),0.08),color); width(1.8,0.1); p.addArc(center:CGPoint(x:0,y:-0.08),radius:0.22,startAngle:.pi,endAngle:2 * .pi,clockwise:false); draw()
    case "bell":
      move(-0.36,0.22); p.addQuadCurve(to:CGPoint(x:0,y:-0.4),control:CGPoint(x:-0.3,y:-0.4)); p.addQuadCurve(to:CGPoint(x:0.36,y:0.22),control:CGPoint(x:0.3,y:-0.4)); p.closeSubpath(); solid(); fill(ctx,circle(0,0.32,0.08),color)
    case "eye":
      width(1.8,0.09); move(-0.48,0); p.addQuadCurve(to:CGPoint(x:0.48,y:0),control:CGPoint(x:0,y:-0.42)); p.addQuadCurve(to:CGPoint(x:-0.48,y:0),control:CGPoint(x:0,y:0.42)); draw(); fill(ctx,circle(0,0,0.14),color)
    default: break
    }
    ctx.restoreGState(); return true
  }

  /// Pictures a deck's shortcuts need, sent only after both sides agree on `surface-icons-2`
  /// (the globe is the keyboard's own, drawn by `glyph`). Paths, widths and fills are the SDK
  /// painter's NEW_GLYPHS, in units of the glyph size around its centre.
  static let iconsTwo: Set<String> = ["search","screenshot","copy","paste","cut","save","folder","windows","desktop","code","slides","hand","share","call-end","globe","settings","trash","music"]
  static func iconsTwoGlyph(_ ctx: CGContext, _ icon: String, _ size: CGFloat, _ color: UIColor) -> Bool {
    guard iconsTwo.contains(icon), icon != "globe", size > 0 else { return false }
    ctx.saveGState(); ctx.scaleBy(x:size,y:size)
    ctx.setStrokeColor(color.cgColor); ctx.setFillColor(color.cgColor); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.setLineWidth(max(1.8 / size,0.1))
    let p = CGMutablePath()
    func move(_ x: CGFloat, _ y: CGFloat) { p.move(to:CGPoint(x:x,y:y)) }
    func line(_ x: CGFloat, _ y: CGFloat) { p.addLine(to:CGPoint(x:x,y:y)) }
    func draw() { ctx.addPath(p); ctx.strokePath() }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath { rr(CGRect(x:x,y:y,width:w,height:h),r) }
    func outline(_ path: CGPath) { ctx.addPath(path); ctx.strokePath() }
    func solid(_ path: CGPath) { ctx.addPath(path); ctx.fillPath() }
    /// A filled shape in its own frame, turned about that frame's origin.
    func turned(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat, _ path: CGPath) {
      ctx.saveGState(); ctx.translateBy(x:x,y:y); ctx.rotate(by:angle); solid(path); ctx.restoreGState()
    }
    switch icon {
    case "search":
      outline(circle(-0.08,-0.08,0.28))
      move(0.13,0.13); line(0.4,0.4); ctx.setLineWidth(max(2.2 / size,0.15)); draw()
    case "screenshot":
      let e: CGFloat = 0.4, arm: CGFloat = 0.17
      for (sx,sy) in [(CGFloat(-1),CGFloat(-1)),(1,-1),(1,1),(-1,1)] { move(sx*e,sy*(e-arm)); line(sx*e,sy*e); line(sx*(e-arm),sy*e) }
      draw(); solid(circle(0,0,0.12))
    case "copy":
      move(-0.36,0.26); line(-0.36,-0.4); line(0.16,-0.4); line(0.16,-0.24); draw()
      outline(box(-0.18,-0.14,0.54,0.58,0.07))
    case "paste":
      outline(box(-0.32,-0.32,0.64,0.76,0.08)); solid(box(-0.17,-0.45,0.34,0.2,0.06))
    case "cut":
      outline(circle(-0.2,0.26,0.13)); outline(circle(0.2,0.26,0.13))
      move(-0.12,0.14); line(0.26,-0.42); move(0.12,0.14); line(-0.26,-0.42); draw()
    case "save":
      outline(box(-0.4,-0.4,0.8,0.8,0.1)); solid(box(-0.2,-0.4,0.34,0.24,0.03)); solid(box(-0.24,0.08,0.48,0.24,0.04))
    case "folder":
      move(-0.44,-0.3); line(-0.12,-0.3); line(-0.02,-0.18); line(0.44,-0.18); line(0.44,0.34); line(-0.44,0.34); p.closeSubpath(); solid(p)
    case "windows":
      for (x,y) in [(CGFloat(-0.44),CGFloat(-0.34)),(0.06,-0.34),(-0.44,0.06),(0.06,0.06)] { solid(box(x,y,0.38,0.28,0.05)) }
    case "desktop":
      outline(box(-0.44,-0.36,0.88,0.56,0.06)); move(0,0.2); line(0,0.36); move(-0.2,0.38); line(0.2,0.38); draw()
    case "code":
      move(-0.16,-0.28); line(-0.44,0); line(-0.16,0.28); move(0.16,-0.28); line(0.44,0); line(0.16,0.28)
      move(0.07,-0.36); line(-0.07,0.36); draw()
    case "slides":
      outline(box(-0.44,-0.38,0.88,0.56,0.05)); move(0,0.18); line(0,0.42); draw()
      let play = CGMutablePath(); play.move(to:CGPoint(x:-0.08,y:-0.22)); play.addLine(to:CGPoint(x:0.14,y:-0.1)); play.addLine(to:CGPoint(x:-0.08,y:0.02)); play.closeSubpath(); solid(play)
    case "hand":
      solid(box(-0.26,-0.04,0.5,0.46,0.17))
      for (x,top) in [(CGFloat(-0.25),CGFloat(-0.24)),(-0.12,-0.38),(0.01,-0.42),(0.14,-0.34)] { solid(box(x,top,0.11,0.12-top,0.055)) }
      turned(-0.24,0.14,-0.7,box(-0.32,-0.06,0.32,0.12,0.06))
    case "share":
      outline(box(-0.44,-0.32,0.88,0.62,0.07)); move(0,0.16); line(0,-0.14); move(-0.14,0); line(0,-0.15); line(0.14,0); draw()
    case "call-end":
      move(-0.4,0.06); p.addQuadCurve(to:CGPoint(x:0.4,y:0.06),control:CGPoint(x:0,y:-0.3)); ctx.setLineWidth(max(2.4 / size,0.16)); draw()
      for side in [CGFloat(-1),1] { turned(side*0.38,0.1,side*0.5,box(-0.1,-0.05,0.2,0.17,0.05)) }
    case "settings":
      for i in 0..<16 {
        let a = CGFloat(i) * .pi / 8 - .pi / 2, r: CGFloat = i % 2 == 1 ? 0.3 : 0.44
        for o in [CGFloat(-0.36),0.36] {
          let x = cos(a + .pi / 8 * o) * r, y = sin(a + .pi / 8 * o) * r
          if i == 0 && o < 0 { move(x,y) } else { line(x,y) }
        }
      }
      p.closeSubpath(); p.addEllipse(in:CGRect(x:-0.14,y:-0.14,width:0.28,height:0.28)); ctx.addPath(p); ctx.fillPath(using:.evenOdd)
    case "trash":
      move(-0.38,-0.28); line(0.38,-0.28); move(-0.12,-0.28); line(-0.1,-0.4); line(0.1,-0.4); line(0.12,-0.28)
      move(-0.28,-0.18); line(-0.22,0.42); line(0.22,0.42); line(0.28,-0.18); draw()
    case "music":
      move(-0.16,0.22); line(-0.16,-0.3); line(0.3,-0.4); line(0.3,0.14); draw()
      for (x,y) in [(CGFloat(-0.27),CGFloat(0.25)),(0.19,0.17)] { turned(x,y,-0.35,CGPath(ellipseIn:CGRect(x:-0.14,y:-0.1,width:0.28,height:0.2),transform:nil)) }
    default: break
    }
    ctx.restoreGState(); return true
  }
}
