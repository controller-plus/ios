import UIKit

/// Static material follows Body, independently of the moving Effect pass.
enum LookMaterial {
  /// `plain` are places the pattern leaves out: the shell's own colour shows there.
  static func paint(_ ctx:CGContext,_ path:CGPath,_ theme:PadTheme,plain:[CGPath]=[]) {
    // A matte shell's fine grain lies over its pattern (LookColour).
    defer { if theme.matte { LookColour.paintGrain(ctx,path) } }
    guard theme.texture != .none || theme.split != nil || theme.bodyTop.cgColor.alpha<1 else{return}
    let box=path.boundingBoxOfPath
    ctx.saveGState();ctx.addPath(path);ctx.clip()
    for place in plain { ctx.addRect(box.insetBy(dx:-10,dy:-10));ctx.addPath(place);ctx.clip(using:.evenOdd) }
    if let split=theme.split,split.count==2 {
      for (i,c) in split.enumerated() {let r=CGRect(x:box.minX+CGFloat(i)*box.width/2,y:box.minY,width:box.width/2,height:box.height)
        Paint.linear(ctx,CGPath(rect:r,transform:nil),[c.shade(0.12),c,c.shade(-0.22)],from:CGPoint(x:0,y:box.minY),to:CGPoint(x:0,y:box.maxY),locations:[0,0.55,1])}
    }
    var seed:UInt64=0x9e3779b97f4a7c15
    func random()->CGFloat {seed=seed &* 6364136223846793005 &+ 1442695040888963407;return CGFloat(seed>>33)/CGFloat(1<<31)}
    switch theme.texture {
    case .wood:
      let band=CGRect(x:box.minX,y:box.minY+box.height*0.14,width:box.width,height:box.height*0.26)
      ctx.setFillColor(UIColor.hex("#5c341a").cgColor);ctx.fill(band)
      ctx.saveGState();ctx.clip(to:band)
      for i in 0..<22 {let y=band.minY+CGFloat(i)*band.height/22,phase=random()*6,wave=random()*4+2
        ctx.move(to:CGPoint(x:band.minX,y:y));for x in stride(from:band.minX,through:band.maxX,by:8){ctx.addLine(to:CGPoint(x:x,y:y+sin(x/40+phase)*wave))}
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.2).cgColor);ctx.setLineWidth(1);ctx.strokePath()};ctx.restoreGState()
    case .carbon:
      for y in stride(from:box.minY,to:box.maxY,by:6) {for x in stride(from:box.minX,to:box.maxX,by:12) {
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.05).cgColor);ctx.fill(CGRect(x:x,y:y,width:6,height:6))
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.18).cgColor);ctx.fill(CGRect(x:x+6,y:y,width:6,height:6))}}
    case .camo: LookPattern.camo(ctx,box,theme.pattern)
    case .digital: LookPattern.pixels(ctx,box,theme.pattern)
    case .metal: LookPattern.metal(ctx,box,path,theme,.rest)
    case .none:break
    }
    if theme.bodyTop.cgColor.alpha<1 { Kit.circuit(ctx,path) }
    ctx.restoreGState()
  }
}
