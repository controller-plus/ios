import UIKit

/// Static material follows Body, independently of the moving Effect pass.
enum LookMaterial {
  static func paint(_ ctx:CGContext,_ path:CGPath,_ theme:PadTheme) {
    guard theme.texture != .none || theme.split != nil || theme.bodyTop.cgColor.alpha<1 else{return}
    let box=path.boundingBoxOfPath
    ctx.saveGState();ctx.addPath(path);ctx.clip()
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
    case .camo:
      let colours:[UIColor]=[.hex("#3b4529"),.hex("#8a7a4f"),.hex("#2c2a1e"),.hex("#56603d")]
      for _ in 0..<70 {let x=box.minX+random()*box.width,y=box.minY+random()*box.height,r=18+random()*46
        for i in 0..<9 {let a=CGFloat(i)/9 * .pi*2,rr=r*(0.6+random()*0.6),p=CGPoint(x:x+cos(a)*rr,y:y+sin(a)*rr*0.7);if i==0{ctx.move(to:p)}else{ctx.addLine(to:p)}}
        ctx.closePath();ctx.setFillColor(colours[Int(random()*4)%4].withAlphaComponent(0.85).cgColor);ctx.fillPath()}
    case .none:break
    }
    if theme.bodyTop.cgColor.alpha<1 { Kit.circuit(ctx,path) }
    ctx.restoreGState()
  }
}
