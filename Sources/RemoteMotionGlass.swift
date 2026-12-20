import UIKit

/// Both Remote LCDs use the same plastic bezel, reflection and scan lines.
enum RemoteGlass {
  static let radius: CGFloat = 14
  static func paint(_ bounds: CGRect, in context: CGContext, back: UIColor = .hex("#b8c6a2"), ink: UIColor = .hex("#203323")) {
    back.setFill(); context.fill(bounds)
    let glass = bounds.insetBy(dx:7,dy:7)
    Paint.linear(context,CGPath(rect:bounds,transform:nil),[UIColor.white.withAlphaComponent(10.0/255),.clear],
      from:CGPoint(x:0,y:glass.minY),to:CGPoint(x:0,y:glass.minY+glass.height*0.4))
    context.setFillColor(ink.withAlphaComponent(5.0/255).cgColor)
    for y in stride(from:glass.maxY-3,through:CGFloat(0),by:-3) {
      context.fill(CGRect(x:bounds.minX,y:y,width:bounds.width,height:1))
    }
    Paint.inner(context,UIBezierPath(roundedRect:bounds.insetBy(dx:7,dy:7),cornerRadius:7).cgPath,
      offset:CGSize(width:0,height:2),blur:5,color:UIColor.hex("#26301e").withAlphaComponent(34.0/255))
  }
}

enum RemoteMotionStatus: String {
  case waiting, live, denied, unavailable, stale, off
  var title: String {
    switch self {
    case .waiting: return tr("STARTING MOTION")
    case .live: return tr("MOTION ON")
    case .denied: return tr("MOTION BLOCKED")
    case .unavailable: return tr("NO MOTION SENSOR")
    case .stale: return tr("MOTION STOPPED")
    case .off: return tr("MOTION OFF")
    }
  }
  var instruction: String {
    switch self {
    case .denied: return tr("Tap MOTION for settings.")
    case .unavailable: return tr("Drag here to aim.")
    case .waiting: return tr("Move your phone.")
    case .off: return tr("Tap MOTION to turn on.")
    case .stale: return tr("Tap MOTION to retry.")
    case .live: return tr("CENTER SETS FORWARD")
    }
  }
}

/// Native LCD drawing uses the transmitted quaternion directly. Display conversion never
/// changes sensor samples, game input, gesture thresholds or the detector's wire units.
final class RemoteMotionGlass: UIView {
  enum Page: Int, CaseIterable {
    case phone, rotation, acceleration
    var title: String {
      switch self {
      case .phone: return tr("PHONE 3D")
      case .rotation: return tr("TURN SPEED °/s")
      case .acceleration: return tr("ACCELERATION g")
      }
    }
    var next: Page { Self(rawValue:(rawValue+1)%Self.allCases.count)! }
    var accessibilityName: String { title + ", " + tr("page {0} of {1}", rawValue+1, 3) }
  }
  struct InkLine { let text: String, rect: CGRect, size: CGFloat; let alignment: NSTextAlignment }
  private(set) var paintedLines: [InkLine] = []
  var page = Page.phone { didSet { refresh() } }
  /// The Guide labels its preview explicitly and supplies no invented telemetry.
  var isDemonstration = false { didSet { refresh() } }
  var status = RemoteMotionStatus.waiting {
    didSet {
      if status != .live { orientation = nil; history = RemoteMotionHistory(); centre = RemoteCentreResult() }
      refresh()
    }
  }
  private(set) var orientation: [Double]?
  private(set) var history = RemoteMotionHistory()
  var pointer = [0.0, 0.0] { didSet { refresh() } }
  /// What the footer of the phone page says about the centre. One rule: `RemoteCentre`.
  enum CentreCue: Equatable {
    case centred, turnLeft, turnRight, upright
    var text: String {
      switch self {
      case .centred: return tr("CENTERED")
      case .turnLeft: return "← " + tr("TURN, OR TAP CENTER")
      case .turnRight: return tr("TURN, OR TAP CENTER") + " →"
      case .upright: return tr("HOLD UPRIGHT TO CENTER")
      }
    }
  }
  private(set) var centreCue = CentreCue.upright
  /// The held centre pose. CENTERED is drawn inverted on every page while it holds.
  var centre = RemoteCentreResult() {
    didSet {
      // Upright has the same two limits as centred, so the footer cannot flutter at an edge.
      let upright = centre.tiltOff <= (centreCue == .upright ? RemoteCentre.enter : RemoteCentre.leave)
      let next: CentreCue = centre.centred ? .centred : !upright ? .upright : centre.headingOff > 0 ? .turnLeft : .turnRight
      if next != centreCue { centreCue = next; refresh() }
    }
  }
  /// The game has the phone pointed at the screen like a TV remote (the Remote view's
  /// hold: "point"): nothing here asks for the upright pose or says CENTERED.
  var pointing = false { didSet { if oldValue != pointing { refresh() } } }
  /// A line-up's target on the game's screen (the Remote view's aimAt, 0 to 1 from its top left):
  /// with motion on, the glass shows a person aiming the phone at that spot of the TV, from the hip
  /// and then held up like a gun, whatever page it was on.
  var aimAt: [Double]? { didSet { if oldValue != aimAt { animate(aimAt != nil && window != nil); refresh() } } }
  var showsLineup: Bool { status == .live && orientation != nil && !isDemonstration && aimAt?.count == 2 }
  private var ticker: CADisplayLink?
  private func animate(_ on: Bool) {
    if on, ticker == nil {
      let link = CADisplayLink(target:self,selector:#selector(tick)); link.preferredFramesPerSecond = 8
      link.add(to:.main,forMode:.common); ticker = link
    } else if !on { ticker?.invalidate(); ticker = nil }
  }
  @objc private func tick() { if showsLineup { setNeedsDisplay() } }
  override func willMove(toWindow newWindow: UIWindow?) {
    super.willMove(toWindow:newWindow); animate(newWindow != nil && aimAt != nil)
  }
  var showsCentred: Bool { status == .live && !isDemonstration && !pointing && centreCue == .centred }
  /// The line under the 3D phone.
  var footerText: String { isDemonstration ? tr("PREVIEW / SENSORS OFF") : pointing ? "" : centreCue.text }
  var usesCustomGlass = false
  private var axisInk: [UIColor] { usesCustomGlass ? [ink,ink,ink] : Self.axisColors }
  /// The screen part's glass: CENTERED's plate and the printed camera use its ink too.
  var glassStyle = LCDScreen.Style(back:.hex("#b8c6a2"),ink:.hex("#203323"),glow:false) { didSet { backgroundColor = glassStyle.back; setNeedsDisplay() } }
  private var ink: UIColor { glassStyle.ink }
  static let axisColors = [UIColor.hex("#8e201c"), UIColor.hex("#125127"), UIColor.hex("#20448b")]
  static let halfWidth = 0.43, halfHeight = 0.86, halfThickness = 0.075, axisLength = 1.35
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .hex("#b8c6a2")
    layer.cornerRadius = RemoteGlass.radius; clipsToBounds = true
    layer.borderColor = UIColor.hex("#49464e").cgColor; layer.borderWidth = 7
    contentMode = .redraw
    isAccessibilityElement = true; accessibilityIdentifier = "remote-aim"
    accessibilityTraits = .allowsDirectInteraction
    refresh()
  }
  required init?(coder: NSCoder) { fatalError() }
  func sample(_ output: RemoteMotion.Output, history: RemoteMotionHistory? = nil) {
    guard let q = output.motion["orientation"], q.count == 4, q.allSatisfy(\.isFinite) else { return }
    status = .live; orientation = q; pointer = output.pointer
    if let history { self.history = history } else { self.history.append(output) }
    refresh()
  }
  private func refresh() {
    if isDemonstration {
      accessibilityLabel = tr("Phone 3D demonstration"); accessibilityValue = tr("Rotation preview; sensors off")
    } else if status == .live, let q = orientation {
      accessibilityLabel = page.accessibilityName + ", " + tr("X red, Y green, Z blue")
      let last = history.samples.last
      accessibilityValue = "q " + q.map { String(format:"%.3f",$0) }.joined(separator:",")
        + "; " + tr("turn speed degrees per second") + " " + (last?.gyro ?? []).map { String(format:"%+.1f",$0*180 / .pi) }.joined(separator:",")
        + "; " + tr("acceleration g") + " " + (last?.accel ?? []).map { String(format:"%+.2f",$0) }.joined(separator:",")
        + "; " + (showsCentred ? tr("centered") : tr("not centered"))
    } else {
      accessibilityLabel = page.accessibilityName + ". " + status.title + ". " + status.instruction
        + (status == .unavailable ? "" : " " + tr("Drag here to aim."))
      accessibilityValue = tr("No sensor values; aim") + " " + pointer.map { String(format:"%.2f",$0) }.joined(separator:",")
    }
    setNeedsDisplay()
  }
  /// Fixed orthographic camera, world Z up. Device +Y is its physical top, +Z its screen.
  static func project(_ point: [Double], orientation: [Double]) -> (x: Double, y: Double, depth: Double) {
    let p = RemoteMotion.rotate(orientation,point)
    return (0.8660254*p[0]+0.5*p[1], 0.25*p[0]-0.4330127*p[1]-0.8660254*p[2],
      0.4330127*p[0]-0.75*p[1]+0.5*p[2])
  }
  static var vertices: [[Double]] {
    let x = halfWidth, y = halfHeight, z = halfThickness
    return [[-x,-y,-z],[x,-y,-z],[x,y,-z],[-x,y,-z],[-x,-y,z],[x,-y,z],[x,y,z],[-x,y,z]]
  }
  struct Face { let vertices: [[Double]]; let fill: UIColor?; let width: CGFloat }
  /// The six sides as vertex rings, with the outward direction of each. 0 is the back, 5 the front.
  static let sides = [[0,3,2,1],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7],[4,5,6,7]]
  static let outward: [[Double]] = [[0,0,-1],[0,-1,0],[1,0,0],[0,1,0],[-1,0,0],[0,0,1]]
  static let back = 0, front = 5
  /// The sides turned toward the camera, farthest first. `project` of a direction is its depth.
  static func visibleSides(orientation q: [Double]) -> [Int] {
    sides.indices.map { ($0,project(outward[$0],orientation:q).depth) }
      .filter { $0.1 > 1e-9 }.sorted { $0.1 < $1.1 }.map(\.0)
  }
  /// What is printed on a side: the screen and earpiece on the front, the camera on the back
  /// (filled with the glass's ink, which a screen part can change).
  static func printed(on side: Int, ink: UIColor = .hex("#203323")) -> [Face] {
    if side == front {
      return [Face(vertices:[[-0.35,-0.70,0.078],[0.35,-0.70,0.078],[0.35,0.64,0.078],[-0.35,0.64,0.078]],fill:.hex("#dce9bf"),width:0.8),
        Face(vertices:[[-0.13,0.735,0.079],[0.13,0.735,0.079]],fill:nil,width:2)]
    }
    if side == back {
      return [Face(vertices:(0..<24).map { i in
        let angle = Double(i)*Double.pi/12
        return [-0.215+cos(angle)*0.10,0.61+sin(angle)*0.10,-0.079]
      },fill:ink,width:1)]
    }
    return []
  }
  struct PhoneGeometry {
    let center: CGPoint, scale: CGFloat
    let vertices: [CGPoint], tips: [CGPoint], labels: [CGRect]
    let labelOpacity: [CGFloat]
  }
  static func axisOpacity(projectedLength: CGFloat) -> CGFloat {
    let t = max(0,min(1,(projectedLength-8)/14))
    return t*t*(3-2*t)
  }
  /// The browser camera fits the full rotation envelope inside the glass padding box.
  static func phoneGeometry(in rect: CGRect, orientation q: [Double]) -> PhoneGeometry {
    let scale = min((rect.width-36)/2.7,(rect.height-44)/2.9)
    let center = CGPoint(x:rect.midX,y:rect.minY+22+1.35*scale)
    func point(_ p: [Double]) -> CGPoint {
      let v = project(p,orientation:q)
      return CGPoint(x:center.x+CGFloat(v.x)*scale,y:center.y+CGFloat(v.y)*scale)
    }
    let vertices = Self.vertices.map(point)
    let tips = [[axisLength,0,0],[0,axisLength,0],[0,0,axisLength]].map(point)
    var labels: [CGRect] = [], opacity: [CGFloat] = []
    for tip in tips {
      let dx = tip.x-center.x, dy = tip.y-center.y, length = hypot(dx,dy)
      // Contract the offset as the axis fades, keeping its position continuous
      // through zero projection. This is the browser's exact placement rule.
      let position = CGPoint(x:max(rect.minX+11,min(rect.maxX-11,tip.x+11*dx/max(11,length))),
        y:max(rect.minY+27,min(rect.maxY-27,tip.y+11*dy/max(11,length))))
      labels.append(CGRect(x:position.x-7,y:position.y-7,width:14,height:14))
      opacity.append(axisOpacity(projectedLength:length))
    }
    return PhoneGeometry(center:center,scale:scale,vertices:vertices,tips:tips,labels:labels,labelOpacity:opacity)
  }
  private(set) var paintedReticle: CGRect?
  private var inner: CGRect { bounds.insetBy(dx:7,dy:7) }
  private var graphBox: CGRect { CGRect(x:13,y:31,width:bounds.width-26,height:bounds.height-43) }
  private var valueSize: CGFloat { min(16,max(12,inner.width/24)) }
  override func draw(_ rect: CGRect) {
    paintedLines.removeAll(keepingCapacity:true)
    guard let context = UIGraphicsGetCurrentContext() else { return }
    // The glass paints an inner shadow, measured in this context's points.
    Paint.begin(context)
    let glass = inner
    guard glass.width > 20, glass.height > 20 else { return }
    context.saveGState()
    RemoteGlass.paint(bounds,in:context,back:glassStyle.back,ink:glassStyle.ink)
    paintedReticle = nil; paintedTag = nil
    if showsLineup, let aim = aimAt {
      label(tr("AIM AT THE TV"),at:CGRect(x:14,y:12,width:glass.width-42,height:14),size:10,bold:true)
      lineup(aim:aim,now:CACurrentMediaTime(),context:context)
      label(tr("SHOOT IT HOW YOU'LL PLAY"),at:CGRect(x:11,y:bounds.height-25,width:bounds.width-22,height:14),size:10,align:.center)
      context.restoreGState()
      return
    }
    label(isDemonstration ? tr("ROTATION DEMO") : page.title,
      at:CGRect(x:14,y:12,width:glass.width-42,height:14),size:10,bold:true)
    let pageNumber = "\(page.rawValue+1)/3"
    let pageWidth = (pageNumber as NSString).size(withAttributes:[.font:Theme.pixel(10)]).width
    label(pageNumber,at:CGRect(x:bounds.width-13-pageWidth,y:12,width:pageWidth,height:14),size:10,align:.right)
    if status == .live, let orientation {
      if page == .phone {
        phone(in:glass,orientation:orientation,context:context)
        let footer = CGRect(x:11,y:bounds.height-25,width:bounds.width-22,height:14)
        if showsCentred { tag(CentreCue.centred.text,centredIn:footer,size:11,context:context) }
        else { label(footerText,at:footer,size:10,align:.center) }
      } else {
        graph(in:graphBox,context:context); graphFooter(in:graphBox,context:context)
      }
    } else {
      if page != .phone { readings(in:graphBox,current:nil) }
      let recoveryHeight: CGFloat = status == .unavailable ? 24 : 37
      let recoveryY = page == .phone ? bounds.height-11-recoveryHeight : 45+valueSize*1.1
      let recoveryX: CGFloat = page == .phone ? 11 : 13
      label(status.title,at:CGRect(x:recoveryX,y:recoveryY,width:bounds.width-recoveryX*2,height:11),size:10)
      label(status.instruction,at:CGRect(x:recoveryX,y:recoveryY+13,width:bounds.width-recoveryX*2,height:11),size:10)
      if status != .unavailable {
        label(tr("Drag here to aim."),at:CGRect(x:recoveryX,y:recoveryY+26,width:bounds.width-recoveryX*2,height:11),size:10)
      }
      if page == .phone {
        let center = CGPoint(x:glass.midX+CGFloat(pointer[0])*glass.width*0.43,
          y:glass.midY+CGFloat(pointer[1])*glass.height*0.39)
        let target = CGRect(x:center.x-12,y:center.y-12,width:24,height:24)
        paintedReticle = target
        context.setStrokeColor(ink.cgColor); context.setLineWidth(1)
        context.stroke(target.insetBy(dx:0.5,dy:0.5))
        context.setFillColor(ink.cgColor)
        context.fill(CGRect(x:center.x-6,y:center.y-0.5,width:12,height:1))
        context.fill(CGRect(x:center.x-0.5,y:center.y-6,width:1,height:12))
      }
    }
    context.restoreGState()
  }
  /// The line-up's picture at time `now` (seconds), as the browser Remote draws it: the TV with the
  /// target at `aim`, a sign's pictogram of a person aiming at it (two and a half seconds from the
  /// hip, as long up like a gun) and the dashed line from the phone to the target.
  private func lineup(aim: [Double], now: Double, context: CGContext) {
    let w = bounds.width, top: CGFloat = 26, bottom = bounds.height-24, room = max(40,bottom-top)
    let tw = min(w*0.5,room*0.6*16/9), th = tw*9/16, tx = max(8,w*0.06), ty = top+room*0.06
    context.saveGState()
    context.setStrokeColor(ink.cgColor); context.setFillColor(ink.cgColor); context.setLineCap(.round); context.setLineJoin(.round)
    context.setLineWidth(2); context.addPath(UIBezierPath(roundedRect:CGRect(x:tx,y:ty,width:tw,height:th),cornerRadius:3).cgPath); context.strokePath()
    context.move(to:CGPoint(x:tx+tw/2,y:ty+th)); context.addLine(to:CGPoint(x:tx+tw/2,y:ty+th+room*0.07))
    context.move(to:CGPoint(x:tx+tw/2-tw*0.16,y:ty+th+room*0.07)); context.addLine(to:CGPoint(x:tx+tw/2+tw*0.16,y:ty+th+room*0.07)); context.strokePath()
    let a = CGPoint(x:tx+CGFloat(aim[0])*tw,y:ty+CGFloat(aim[1])*th), r = max(4,th*0.12), lit = Int(floor(now*2.5))%4 != 3
    context.saveGState(); context.setAlpha(lit ? 1 : 0.25); context.setLineWidth(1.6)
    for size in [r,r*0.55] { context.strokeEllipse(in:CGRect(x:a.x-size,y:a.y-size,width:size*2,height:size*2)) }
    context.fillEllipse(in:CGRect(x:a.x-r*0.22,y:a.y-r*0.22,width:r*0.44,height:r*0.44)); context.restoreGState()
    let gun = Int(floor(now/2.5))%2 == 1, P = room*0.92, feet = bottom-1, px = w-max(18,P*0.2)
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x:px+x*P,y:feet-y*P) }
    func stroke(_ points: [CGPoint], _ width: CGFloat) {
      context.setLineWidth(width); context.move(to:points[0]); for point in points.dropFirst() { context.addLine(to:point) }; context.strokePath()
    }
    stroke([at(0,0.76),at(0.01,0.53)],P*0.12)
    stroke([at(-0.005,0.5),at(-0.04,0.25),at(-0.08,0.03)],P*0.07); stroke([at(0.025,0.5),at(0.05,0.25),at(0.075,0.03)],P*0.07)
    let elbow = gun ? at(-0.15,0.79) : at(-0.03,0.6), hands = gun ? at(-0.3,0.83) : at(-0.19,0.55)
    stroke([at(-0.01,0.77),elbow,hands],P*0.06)
    let head = at(-0.01,0.905), headRadius = max(3,P*0.072)
    context.fillEllipse(in:CGRect(x:head.x-headRadius,y:head.y-headRadius,width:headRadius*2,height:headRadius*2))
    // The phone in the hands, its far end towards the target, and the dashed line to it.
    let turn = atan2(a.y-hands.y,a.x-hands.x), along = CGPoint(x:cos(turn),y:sin(turn)), across = CGPoint(x:-along.y,y:along.x), long = P*0.14, thick = P*0.035
    func corner(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x:hands.x+along.x*u+across.x*v,y:hands.y+along.y*u+across.y*v) }
    context.move(to:corner(-long*0.2,-thick))
    for point in [corner(long*0.8,-thick),corner(long*0.8,thick),corner(-long*0.2,thick)] { context.addLine(to:point) }
    context.closePath(); context.fillPath()
    let tip = corner(long*0.8,0), gap = hypot(a.x-tip.x,a.y-tip.y)
    let end = gap > r*1.4 ? CGPoint(x:a.x+(tip.x-a.x)*r*1.4/gap,y:a.y+(tip.y-a.y)*r*1.4/gap) : tip
    context.setLineWidth(1.6); context.setLineDash(phase:8-CGFloat((now*24).truncatingRemainder(dividingBy:8)),lengths:[4,4])
    context.move(to:tip); context.addLine(to:end); context.strokePath()
    context.restoreGState()
    label(gun ? tr("OR LIKE A GUN") : tr("FROM THE HIP"),at:CGRect(x:0,y:top-2,width:w-8,height:12),size:10,align:.right)
    accessibilityLabel = gun ? tr("Aim at the TV: a person aiming the phone at the target, held up like a gun") : tr("Aim at the TV: a person aiming the phone at the target, from the hip")
  }
  private func label(_ text: String, at rect: CGRect, size: CGFloat, bold: Bool = false, color: UIColor? = nil, align: NSTextAlignment = .left) {
    // The glass speaks only the app's own words: its language's capitals (a Turkish İ).
    let shown = text.pixelShown as NSString
    var font = Theme.pixel(size,bold:bold), width = shown.size(withAttributes:[.font:font]).width
    // A translation longer than its place shrinks (to 60 %) rather than run over the glass.
    if !L10n.isEnglish, width > rect.width, rect.width > 0 {
      font = Theme.pixel(max(size*0.6,size*rect.width/width),bold:bold); width = shown.size(withAttributes:[.font:font]).width
    }
    let x = align == .center ? rect.midX-width/2 : align == .right ? rect.maxX-width : rect.minX
    shown.draw(at:CGPoint(x:x,y:rect.midY-font.lineHeight/2),withAttributes:[.font:font,.foregroundColor:color ?? ink])
    paintedLines.append(InkLine(text:text,rect:rect,size:size,alignment:align))
  }
  /// An inverted plate, the LCD's own way of saying "this is on" (the same as a chosen menu row).
  private(set) var paintedTag: CGRect?
  private func tag(_ text: String, centredIn rect: CGRect, size: CGFloat, context: CGContext) {
    let text = text.pixelShown
    let font = Theme.pixel(size,bold:true), width = (text as NSString).size(withAttributes:[.font:font]).width
    let plate = CGRect(x:rect.midX-width/2-9,y:rect.midY-9,width:width+18,height:18).integral
    context.setFillColor(ink.cgColor); context.fill(plate)
    (text as NSString).draw(at:CGPoint(x:rect.midX-width/2,y:rect.midY-font.lineHeight/2),
      withAttributes:[.font:font,.foregroundColor:glassStyle.back])
    paintedLines.append(InkLine(text:text,rect:plate,size:size,alignment:.center)); paintedTag = plate
  }
  private func phone(in rect: CGRect, orientation q: [Double], context: CGContext) {
    let geometry = Self.phoneGeometry(in:rect,orientation:q), center = geometry.center, scale = geometry.scale
    func point(_ p: [Double], orientation: [Double]? = nil) -> CGPoint {
      let v = Self.project(p,orientation:orientation ?? q)
      return CGPoint(x:center.x+CGFloat(v.x)*scale,y:center.y+CGFloat(v.y)*scale)
    }
    context.saveGState(); context.clip(to:rect)
    context.setStrokeColor(ink.withAlphaComponent(0.14).cgColor); context.setLineWidth(1)
    for offset in [-0.9,-0.45,0,0.45,0.9] {
      for pair in [[[-0.9,offset,-1],[0.9,offset,-1]],[[offset,-0.9,-1],[offset,0.9,-1]]] {
        context.move(to:point(pair[0],orientation:[0,0,0,1])); context.addLine(to:point(pair[1],orientation:[0,0,0,1]))
      }
    }
    context.strokePath()
    // A box is convex, so the sides that face the camera never overlap one another: draw exactly
    // those, each followed by what is printed on it. Sorting the printed parts by their own depth
    // put the screen behind the front (a black phone) whenever the top leaned toward the camera.
    func draw(_ face: Face) {
      let path = UIBezierPath(); path.move(to:point(face.vertices[0]))
      for vertex in face.vertices.dropFirst() { path.addLine(to:point(vertex)) }
      if let fill = face.fill { path.close(); fill.setFill(); path.fill() }
      ink.setStroke(); path.lineWidth = face.width; path.lineJoinStyle = .round; path.lineCapStyle = .round; path.stroke()
    }
    for side in Self.visibleSides(orientation:q) {
      draw(Face(vertices:Self.sides[side].map { Self.vertices[$0] },
        fill:.hex(side == Self.front ? "#3d4941" : side == Self.back ? "#68776a" : "#899581"),width:0.8))
      Self.printed(on:side,ink:ink).forEach(draw)
    }
    for axis in 0..<3 {
      let tip = geometry.tips[axis], labelRect = geometry.labels[axis]
      context.setStrokeColor(axisInk[axis].cgColor); context.setLineWidth(2)
      context.move(to:center); context.addLine(to:tip); context.strokePath()
      context.saveGState(); context.setAlpha(geometry.labelOpacity[axis])
      context.setFillColor(axisInk[axis].cgColor); context.fillEllipse(in:CGRect(x:tip.x-2,y:tip.y-2,width:4,height:4))
      context.setLineWidth(0.7); context.move(to:tip)
      context.addLine(to:CGPoint(x:labelRect.midX,y:labelRect.midY)); context.strokePath()
      // SVG paint-order: stroke gives each glyph a three-point glass-coloured halo.
      let font = Theme.pixel(11,bold:true), text = ["X","Y","Z"][axis] as NSString
      let size = text.size(withAttributes:[.font:font])
      let origin = CGPoint(x:labelRect.midX-size.width/2,y:labelRect.midY-font.lineHeight/2)
      text.draw(at:origin,withAttributes:[.font:font,.strokeColor:glassStyle.back,.strokeWidth:27.27])
      text.draw(at:origin,withAttributes:[.font:font,.foregroundColor:axisInk[axis]])
      paintedLines.append(InkLine(text:text as String,rect:labelRect,size:11,alignment:.center))
      context.restoreGState()
    }
    let x = rect.maxX-20, y = rect.maxY-48
    context.setStrokeColor(ink.cgColor); context.setLineWidth(1.3)
    context.move(to:CGPoint(x:x,y:y)); context.addLine(to:CGPoint(x:x,y:y+13))
    context.move(to:CGPoint(x:x-3,y:y+9)); context.addLine(to:CGPoint(x:x,y:y+13)); context.addLine(to:CGPoint(x:x+3,y:y+9)); context.strokePath()
    // SVG text y is a baseline, unlike the CSS line boxes used elsewhere.
    let down = tr("DOWN") as NSString, font = Theme.pixel(10), width = down.size(withAttributes:[.font:font]).width
    down.draw(at:CGPoint(x:x-width/2,y:rect.maxY-23-font.ascender),withAttributes:[.font:font,.foregroundColor:ink])
    paintedLines.append(InkLine(text:down as String,rect:CGRect(x:x-width/2,y:rect.maxY-23-font.ascender,width:width,height:font.lineHeight),size:10,alignment:.center))
    context.restoreGState()
  }
  private func graph(in rect: CGRect, context: CGContext) {
    let rotation = page == .rotation, samples = history.samples, limit = history.range(rotation:rotation)
    let current = samples.last.map { rotation ? $0.gyro.map { $0*180 / .pi } : $0.accel }
    readings(in:rect,current:current)
    let top = valueSize*1.1+14
    let plot = CGRect(x:rect.minX+12,y:rect.minY+top,width:rect.width-12,height:rect.height-top-16)
    context.setStrokeColor(ink.withAlphaComponent(0.14).cgColor); context.setLineWidth(1)
    for fraction: CGFloat in [0.075,0.5,0.925] {
      let y = plot.minY+plot.height*fraction
      context.move(to:CGPoint(x:plot.minX,y:y)); context.addLine(to:CGPoint(x:plot.maxX,y:y))
    }
    for fraction: CGFloat in [0.25,0.5,0.75] {
      let x = plot.minX+plot.width*fraction
      context.move(to:CGPoint(x:x,y:plot.minY)); context.addLine(to:CGPoint(x:x,y:plot.maxY))
    }
    context.strokePath()
    label("0",at:CGRect(x:rect.minX,y:rect.midY+valueSize*0.55-6,width:10,height:10),size:10)
    guard let end = samples.last?.t else { return }
    context.saveGState(); context.clip(to:plot)
    for axis in 0..<3 {
      context.setStrokeColor(axisInk[axis].cgColor); context.setLineWidth(1.5); context.setLineCap(.round); context.setLineJoin(.round)
      var previous: Double?
      for sample in samples {
        let value = (rotation ? sample.gyro[axis]*180 / .pi : sample.accel[axis])
        let p = CGPoint(x:plot.maxX-CGFloat((end-sample.t)/RemoteMotionHistory.duration)*plot.width,
          y:plot.midY-CGFloat(value/limit)*plot.height*0.425)
        if let previous, sample.t-previous <= 250 { context.addLine(to:p) }
        else { context.move(to:p) }
        previous = sample.t
      }
      context.strokePath()
    }
    context.restoreGState()
  }
  private func readings(in rect: CGRect, current: [Double]?) {
    let cellWidth = (rect.width-8)/3
    for axis in 0..<3 {
      let x = rect.minX+CGFloat(axis)*(cellWidth+4)
      label(["X","Y","Z"][axis],at:CGRect(x:x,y:rect.minY,width:cellWidth,height:11),
        size:10,color:axisInk[axis],align:.center)
      let value = current.map { String(format:page == .rotation ? "%+.1f" : "%+.2f",$0[axis]) } ?? "--"
      label(value,at:CGRect(x:x,y:rect.minY+11,width:cellWidth,height:valueSize*1.1),
        size:valueSize,color:axisInk[axis],align:.center)
    }
  }
  private func graphFooter(in glass: CGRect, context: CGContext) {
    let rotation = page == .rotation, limit = history.range(rotation:rotation)
    let range = String(format:limit < 1 ? "±%.1f" : "±%.0f",limit)+(rotation ? " °/s" : " g")
    label(range,at:CGRect(x:glass.minX,y:glass.maxY-14,width:glass.width*0.55,height:14),size:10)
    // While the centre is held its plate takes the time legend's place, flush with the right edge.
    let right = CGRect(x:glass.midX,y:glass.maxY-14,width:glass.width/2,height:14)
    if showsCentred {
      let wide = (CentreCue.centred.text as NSString).size(withAttributes:[.font:Theme.pixel(10,bold:true)]).width+18
      tag(CentreCue.centred.text,centredIn:CGRect(x:right.maxX-wide,y:right.minY-2,width:wide,height:14),size:10,context:context)
    } else { label("−4s → " + tr("NOW"),at:right,size:10,align:.right) }
  }
}
