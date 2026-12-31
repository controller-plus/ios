import CoreMotion
import UIKit

enum RemoteSettings {
  private static let d = UserDefaults.standard
  static var motionEnabled: Bool {
    get { d.object(forKey:"remote.motion") == nil || d.bool(forKey:"remote.motion") }
    set { d.set(newValue,forKey:"remote.motion") }
  }
  static var hand: String {
    get { d.string(forKey: "remote.hand") ?? "right" }
    set { d.set(newValue, forKey: "remote.hand") }
  }
  static var hasButtons: Bool { d.object(forKey: "remote.buttons") != nil }
  static var hasStick: Bool { d.object(forKey: "remote.stick") != nil }
  static var hasHand: Bool { d.object(forKey: "remote.hand") != nil }
  static var buttons: Int {
    get { d.object(forKey: "remote.buttons") == nil ? 2 : d.integer(forKey: "remote.buttons") == 1 ? 1 : 2 }
    set { d.set(newValue, forKey: "remote.buttons") }
  }
  static var stick: Bool {
    get { d.bool(forKey: "remote.stick") }
    set { d.set(newValue, forKey: "remote.stick") }
  }
}

/// A point-for-pixel port of the public browser Remote layout.
struct RemoteLayout {
  let shell: CGRect, lcd: CGRect, center: CGRect, menu: CGRect, view: CGRect, motion: CGRect
  let a: CGRect, b: CGRect, stick: CGRect, aim: CGRect, title: CGRect, deck: CGRect
  let brand: CGRect, ribs: CGRect
  let deckRadius: CGFloat, scale: CGFloat
  let landscape: Bool
  /// Where a touch takes a stick that sits apart from the keys, in its corner (see `make`); zero otherwise.
  let pad: CGRect
  fileprivate init(shell: CGRect, lcd: CGRect, center: CGRect, menu: CGRect, view: CGRect, motion: CGRect, a: CGRect, b: CGRect, stick: CGRect, aim: CGRect, title: CGRect,
    deck: CGRect, brand: CGRect, ribs: CGRect, deckRadius: CGFloat, scale: CGFloat, landscape: Bool, pad: CGRect) {
    self.shell = shell; self.lcd = lcd; self.center = center; self.menu = menu; self.view = view; self.motion = motion; self.a = a; self.b = b; self.stick = stick
    self.aim = aim; self.title = title; self.deck = deck; self.brand = brand; self.ribs = ribs; self.deckRadius = deckRadius; self.scale = scale; self.landscape = landscape; self.pad = pad
  }
  private struct Control {
    let id: String, x: CGFloat, y: CGFloat, size: CGFloat, rim: CGFloat
    /// A trigger keeps only the least margin of the deck around it (30 units, 16 points at its
    /// smallest), so it reaches for the edge.
    var tight = false
    var clearance: CGFloat { size/2+rim+(tight ? 30 : size*0.31+5) }
  }
  private struct Pack {
    let controls: [Control]
    let left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat
    init(_ controls: [Control]) {
      self.controls = controls
      left = controls.map { $0.x-$0.clearance }.min()!
      top = controls.map { $0.y-$0.clearance }.min()!
      width = controls.map { $0.x+$0.clearance }.max()!-left
      height = controls.map { $0.y+$0.clearance }.max()!-top
    }
  }
  init(size: CGSize, safe: UIEdgeInsets, left: Bool, hasStick: Bool, buttons: Int = 2, practiceDPR: CGFloat? = nil) {
    let side: CGFloat = size.width > size.height ? 24 : 20
    let x0 = max(side,safe.left), x1 = max(side,safe.right)
    // The full-screen controller hides the status bar. A legacy 20-point bar
    // inset is not a hardware cutout; notches and islands still keep their space.
    let y0 = max(12,safe.top > 20 ? safe.top : 0), y1 = max(12,safe.bottom)
    let w = min(size.width > size.height ? 1120 : 520,max(1,size.width-x0-x1))
    let h = max(1,size.height-y0-y1)
    let shellFrame = CGRect(x:x0+(size.width-x0-x1-w)/2,y:y0,width:w,height:h)
    shell = shellFrame
    landscape = w > h*1.12
    let sign: CGFloat = left ? -1 : 1
    var scale = min(1.24,w/330,h/760)
    // Two keys and no stick is a trigger and a second key (a light gun's FIRE): the first key is
    // larger and sits by the edge of the hand that holds the phone, low, where that thumb lands
    // without stretching; the second is further in.
    let trigger = buttons == 2 && !hasStick, sizeA: CGFloat = trigger ? 150 : 124
    // `high`: the first key is the upper one (a trigger on a phone held sideways like a gun: the
    // thumb comes over the top edge at the hand's end).
    func pack(_ dx: CGFloat, _ dy: CGFloat, horizontal: Bool = false, compact: String = "", high: Bool = false) -> Pack {
      var controls: [Control] = []
      if hasStick { controls.append(Control(id:"stick",x:0,y:0,size:108,rim:6)) }
      let ax: CGFloat = horizontal && hasStick ? (compact == "narrow" ? 106 : compact == "short" ? 114 : buttons == 2 ? 132 : 148) : 0
      let ay: CGFloat = hasStick ? (horizontal ? (compact == "narrow" ? 43 : compact == "short" ? 20 : 24) : 148) : 0
      controls.append(Control(id:"a",x:ax+(buttons == 2 ? dx : 0),y:ay+(buttons == 2 && !high ? dy : 0),size:sizeA,rim:10,tight:trigger))
      if buttons == 2 { controls.append(Control(id:"b",x:ax,y:ay+(high ? dy : 0),size:80,rim:10)) }
      return Pack(controls)
    }
    var railX: CGFloat = 26, railWidth = w-52, deckX: CGFloat = 0, deckY: CGFloat = 0
    var packed = pack(0,0)
    if landscape {
      railWidth = min(450,max(234,w*0.45))
      let minimumScale: CGFloat = practiceDPR == nil ? 44/(buttons == 2 ? 80 : hasStick ? 108 : 124) : 100 / sizeA
      let portraitScale = max(minimumScale,RemoteLayout(size:CGSize(width:min(520,h-16)+40,height:w+48),safe:.zero,
        left:left,hasStick:hasStick,buttons:buttons).scale)
      var candidates = trigger ? [pack(h < 330 ? 150 : 92,h < 330 ? 58 : 138,high:true)]
        : [pack(h < 330 ? 132 : 82,h < 330 ? 58 : 132,horizontal:!(hasStick && h < 330 && buttons == 2))]
      var offsets: [(CGFloat,CGFloat)] = trigger ? [(104,120),(118,104),(150,30),(154,22)] : [(96,112),(110,100),(136,32),(140,24)]
      if hasStick { offsets.append((68,107)) }
      candidates += offsets.map { pack($0.0,$0.1,horizontal:true,high:trigger) }
      if hasStick && buttons == 2 { candidates += [pack(86,93,horizontal:true,compact:"short"),pack(70,106,horizontal:true,compact:"narrow")] }
      if hasStick { candidates += [pack(136,32),pack(140,24)] }
      func fit(_ candidate: Pack) -> CGFloat {
        min(portraitScale,(w-railWidth-58)/candidate.width,(h-64)/candidate.height)
      }
      packed = candidates.first { fit($0) >= portraitScale-0.001 }
        ?? candidates.dropFirst().reduce(candidates[0]) { fit($1) > fit($0) ? $1 : $0 }
      scale = fit(packed)
      railX = left ? w-26-railWidth : 26
      let areaLeft = left ? 26 : railX+railWidth+6
      let areaRight = left ? railX-6 : w-26
      // A trigger's deck sits at the top and against the end the hand holds; the others in the middle.
      deckX = trigger ? (left ? areaLeft : areaRight-packed.width*scale) : (areaLeft+areaRight-packed.width*scale)/2
      deckY = trigger ? min(12,(h-packed.height*scale)/2) : (h-packed.height*scale)/2
    }
    let headerTop: CGFloat = landscape ? 10 : 14
    let headerHeight: CGFloat = h < 600 ? 100 : 104
    let footer: CGFloat = landscape ? 14 : 14 + 230 * 100 / 150 + 38
    let practice = practiceDPR.map { dpr -> PracticeDisplay in
      return PracticeDisplay(center: shellFrame.minX + railX + railWidth / 2, top: shellFrame.minY + headerTop,
        width: railWidth - 14, height: h - headerTop - 14 - 8 - 44 - footer, density: dpr, side: 7, end: 7, remote: true)
    }
    let keysTop = (practice.map { $0.bezel.maxY - shellFrame.minY } ?? (headerTop + headerHeight)) + 8
    let aimTop = keysTop+52
    var aimHeight = landscape ? min(320,h-aimTop-12) : min(290,max(144,h*0.30))
    if !landscape {
      if practice != nil { scale = 1.24 }
      let availableBottom = h - (h >= 650 && (practice == nil || h - keysTop - 58 > 260) ? 72 : 38)
      var candidates = trigger ? [pack(92,138),pack(104,120),pack(118,104),pack(150,30),pack(154,22)]
        : buttons == 2 ? [pack(82,132),pack(96,112),pack(110,100),pack(136,32),pack(140,24)] : [pack(0,0)]
      if hasStick { candidates += [pack(82,132,horizontal:true),pack(68,107,horizontal:true)] }
      if hasStick && buttons == 2 { candidates += [pack(86,93,horizontal:true,compact:"short"),pack(70,106,horizontal:true,compact:"narrow")] }
      var best: (packed: Pack, scale: CGFloat, motionHeight: CGFloat)?
      for motionHeight in practice == nil ? [aimHeight,128] : [-8] {
        for candidate in candidates {
          let size = min(scale,(w-52)/candidate.width,(availableBottom-aimTop-motionHeight-14)/candidate.height)
          if candidate.controls.map({ $0.size*size }).min()! < 44 { continue }
          if best == nil || size > best!.scale+0.001 { best = (candidate,size,motionHeight) }
          if size >= scale-0.001 { break }
        }
        if best != nil { break }
      }
      if best == nil {
        let candidate = candidates.last!
        best = (candidate,min(scale,(w-52)/candidate.width,(availableBottom-aimTop-142)/candidate.height),128)
      }
      packed = best!.packed; scale = best!.scale; aimHeight = best!.motionHeight
      let availableTop = aimTop+aimHeight+14
      // A trigger's deck sits low and against the side of the hand; the others high and in the middle,
      // a little toward the hand, as far as the deck keeps the screens' own margin.
      deckY = availableTop+max(0,availableBottom-availableTop-packed.height*scale)*(trigger ? 0.8 : 0.22)
      let side = (w-packed.width*scale)/2
      deckX = trigger ? (sign == 1 ? w-26-packed.width*scale : 26) : side+sign*min(8,w*0.015,max(0,side-26))
    }
    func placed(_ r: CGRect) -> CGRect { r.offsetBy(dx:shellFrame.minX,dy:shellFrame.minY) }
    func control(_ id: String) -> CGRect {
      guard let c = packed.controls.first(where:{ $0.id == id }) else { return .zero }
      let x = deckX+(sign == 1 ? c.x-packed.left : packed.width-(c.x-packed.left))*scale
      let y = deckY+(c.y-packed.top)*scale, diameter = c.size*scale
      return placed(CGRect(x:x-diameter/2,y:y-diameter/2,width:diameter,height:diameter))
    }
    let lastKey = practice == nil ? 3 : 2
    let keyWidth = practice == nil ? max(252, railWidth) : railWidth
    let keyW = (keyWidth - CGFloat(lastKey * 6)) / CGFloat(lastKey + 1)
    let keyX = landscape ? left ? railX+railWidth-keyWidth : railX : railX-(keyWidth-railWidth)/2
    func key(_ index: Int) -> CGRect {
      placed(CGRect(x:keyX+CGFloat(left ? lastKey-index : index)*(keyW+6),y:keysTop,width:keyW,height:44))
    }
    lcd = practice?.bezel ?? placed(CGRect(x:railX,y:headerTop,width:railWidth,height:headerHeight))
    center = key(0); view = key(1); motion = practice == nil ? key(2) : .zero; menu = key(lastKey)
    aim = practice == nil ? placed(CGRect(x:railX,y:aimTop,width:railWidth,height:aimHeight)) : .zero
    deck = placed(CGRect(x:deckX,y:deckY,width:packed.width*scale,height:packed.height*scale))
    deckRadius = 60*scale; self.scale = scale
    let primary = control("a")
    a = primary; b = buttons == 2 ? control("b") : primary; stick = hasStick ? control("stick") : primary
    title = .zero; pad = .zero
    brand = placed(CGRect(x:landscape ? deckX : 0,y:h-23,width:landscape ? packed.width*scale : w,height:11))
    ribs = landscape || h-deckY-deck.height < 72 ? .zero
      : placed(CGRect(x:57*scale,y:h-64,width:w-114*scale,height:28))
  }
}

extension RemoteLayout {
  /// The sculpted body in a box of this size, as the browser page draws it (`remoteOutline`). Its waist leaves the
  /// thumb deck and the screens, 26 points from the box, clear of the bright rim. Sideways the lower corners are
  /// tighter, because a screen reaches into one of them.
  static func outline(_ size: CGSize) -> CGPath {
    let w = size.width, h = size.height, corner: CGFloat = w > h*1.12 ? 50 : 72, bend = corner*7/12, path = UIBezierPath()
    path.move(to: CGPoint(x:44,y:3)); path.addLine(to: CGPoint(x:w-44,y:3))
    path.addQuadCurve(to: CGPoint(x:w-3,y:48), controlPoint: CGPoint(x:w-3,y:3))
    path.addLine(to: CGPoint(x:w-3,y:h*0.31))
    path.addCurve(to: CGPoint(x:w-19,y:h*0.58), controlPoint1: CGPoint(x:w-3,y:h*0.43), controlPoint2: CGPoint(x:w-22,y:h*0.47))
    path.addLine(to: CGPoint(x:w-12,y:h*0.84))
    path.addCurve(to: CGPoint(x:w-corner,y:h-3), controlPoint1: CGPoint(x:w-9,y:h*0.96), controlPoint2: CGPoint(x:w-bend,y:h-3))
    path.addLine(to: CGPoint(x:corner,y:h-3))
    path.addCurve(to: CGPoint(x:12,y:h*0.84), controlPoint1: CGPoint(x:bend,y:h-3), controlPoint2: CGPoint(x:9,y:h*0.96))
    path.addLine(to: CGPoint(x:19,y:h*0.58))
    path.addCurve(to: CGPoint(x:3,y:h*0.31), controlPoint1: CGPoint(x:22,y:h*0.47), controlPoint2: CGPoint(x:3,y:h*0.43))
    path.addLine(to: CGPoint(x:3,y:48)); path.addQuadCurve(to: CGPoint(x:44,y:3), controlPoint: CGPoint(x:3,y:3)); path.close()
    return path.cgPath
  }
  /// The layout a Remote view asks for. `stickApart` (the view's stickHand: "other"): the stick is
  /// for the thumb of the hand that supports the far end of a phone held like a gun, so it leaves
  /// the keys' deck for the top corner: sideways at the far end, upright at the top (Kaan, 13 Nov:
  /// the top left corner, "and a regular size joystick"). Where the screen is too small for it, it
  /// stays on the deck. The numbers are the kit's (web/remote-layout.mjs).
  static func make(size: CGSize, safe: UIEdgeInsets, left: Bool, hasStick: Bool, buttons: Int = 2, stickApart: Bool = false) -> RemoteLayout {
    if hasStick && stickApart {
      let keys = RemoteLayout(size:size,safe:safe,left:left,hasStick:false,buttons:buttons)
      if keys.landscape, let apart = RemoteLayout(apart:keys,left:left,buttons:buttons) { return apart }
      if !keys.landscape, let upright = RemoteLayout(upright:size,plain:keys,safe:safe,left:left,buttons:buttons) { return upright }
    }
    return RemoteLayout(size:size,safe:safe,left:left,hasStick:hasStick,buttons:buttons)
  }
  /// Upright, the kit's numbers: the stick in the top corner, a well of up to 150 points, the four
  /// small keys two by two beside it (CENTER, VIEW; MOTION, MENU), 40 points clear of its well; the
  /// status screen keeps its whole width 40 points under it, then the aim glass, then FIRE and
  /// CALIBRATE low by the hand, as without the stick on a shell shorter by the stick's row. Nil
  /// where the shell is too narrow for a 100-point well and two 52-point keys.
  private init?(upright size: CGSize, plain: RemoteLayout, safe: UIEdgeInsets, left: Bool, buttons: Int) {
    let o = plain.shell.origin, w = plain.shell.width, h = plain.shell.height
    func placed(_ r: CGRect) -> CGRect { r.offsetBy(dx:o.x,dy:o.y) }
    let wellUnits: CGFloat = 150, clear: CGFloat = 40, keyLeast: CGFloat = 52, gap: CGFloat = 8
    let s = min(1,(w-26-28-clear-2*keyLeast-gap)/wellUnits)
    guard wellUnits*s >= 100 else { return nil }
    let r = wellUnits*s/2, block = 2*44+gap
    let headerY = 24+max(2*r,block)+clear, shift = headerY-(14+52)
    let below = RemoteLayout(size:CGSize(width:size.width,height:size.height-shift),safe:safe,left:left,hasStick:false,buttons:buttons)
    // The status screen is as tall as on that shorter shell (it keeps its reserved rows).
    let headerHeight = below.lcd.height
    func moved(_ rect: CGRect) -> CGRect { rect == .zero ? .zero : rect.offsetBy(dx:0,dy:shift) }
    let keysX = left ? 26 : 28+2*r+clear, keysWidth = w-26-28-2*r-clear, keyW = (keysWidth-gap)/2, keysY = 24+r-block/2
    func key(_ index: Int) -> CGRect { placed(CGRect(x:keysX+CGFloat(index%2)*(keyW+gap),y:keysY+CGFloat(index/2)*(44+gap),width:keyW,height:44)) }
    self.init(shell:plain.shell,lcd:placed(CGRect(x:26,y:headerY,width:w-52,height:headerHeight)),
      center:key(0),menu:key(3),view:key(1),motion:key(2),a:moved(below.a),b:moved(below.b),
      stick:placed(CGRect(x:left ? w-28-2*r : 28,y:24,width:2*r,height:2*r)),
      aim:moved(below.aim),title:.zero,deck:moved(below.deck),brand:moved(below.brand),ribs:moved(below.ribs),
      deckRadius:below.deckRadius,scale:below.scale,landscape:false,
      pad:placed(CGRect(x:left ? w-28-2*r-clear/2 : 4,y:4,width:24+2*r+clear/2,height:2*r+46)))
  }
  /// Whether the stick sits apart from the keys' deck, in its top corner.
  var stickApart: Bool { pad != .zero }
  /// The kit's numbers (web/remote-layout.mjs): the stick is a controller's stick, as large as
  /// one (a well of 150 points at full size), in the very corner of the far end where that thumb
  /// lands. Nothing comes within 40 points of its well; the status screens and the small keys move
  /// over and narrow to make room, to 200 points at the least, and on a shorter phone everything
  /// shrinks together. `pad` is where a touch takes the stick: its corner, half way across the gap.
  private init?(apart keys: RemoteLayout, left: Bool, buttons: Int) {
    let o = keys.shell.origin, w = keys.shell.width, h = keys.shell.height
    func local(_ r: CGRect) -> CGRect { r.offsetBy(dx:-o.x,dy:-o.y) }
    func placed(_ r: CGRect) -> CGRect { r.offsetBy(dx:o.x,dy:o.y) }
    let deck0 = local(keys.deck), wellUnits: CGFloat = 150, clear: CGFloat = 40, least: CGFloat = 200, deckUnits = deck0.width/keys.scale
    let s = min(keys.scale,(w-26-14-28-clear-least)/(deckUnits+wellUnits)), f = s/keys.scale
    guard min(keys.a.width,buttons == 2 ? keys.b.width : keys.a.width)*f >= 44, wellUnits*s >= 100 else { return nil }
    let r = wellUnits*s/2, deckWidth = deck0.width*f
    let deckX = left ? 26 : w-26-deckWidth, deckY = min(12,(h-deck0.height*f)/2)
    func moved(_ rect: CGRect) -> CGRect {
      let c = local(rect), size = c.width*f
      return placed(CGRect(x:deckX+(c.midX-deck0.minX)*f-size/2,y:deckY+(c.midY-deck0.minY)*f-size/2,width:size,height:size))
    }
    let stickX = left ? w-28-r : 28+r, stickY = 24+r
    let from = left ? deckX+deckWidth+14 : 28+2*r+clear, to = left ? w-28-2*r-clear : deckX-14
    let railWidth = min(330,to-from), railX = (from+to-railWidth)/2
    let lcd0 = local(keys.lcd), aim0 = local(keys.aim), keysTop = local(keys.center).minY, keyW = (railWidth-18)/4
    func key(_ index: Int) -> CGRect { placed(CGRect(x:railX+CGFloat(left ? 3-index : index)*(keyW+6),y:keysTop,width:keyW,height:44)) }
    self.init(shell:keys.shell,lcd:placed(CGRect(x:railX,y:lcd0.minY,width:railWidth,height:lcd0.height)),
      center:key(0),menu:key(3),view:key(1),motion:key(2),a:moved(keys.a),b:moved(keys.b),
      stick:placed(CGRect(x:stickX-r,y:stickY-r,width:2*r,height:2*r)),
      aim:placed(CGRect(x:railX,y:aim0.minY,width:railWidth,height:aim0.height)),title:.zero,
      deck:placed(CGRect(x:deckX,y:deckY,width:deckWidth,height:deck0.height*f)),
      brand:placed(CGRect(x:deckX,y:h-23,width:deckWidth,height:11)),ribs:.zero,deckRadius:keys.deckRadius*f,scale:s,landscape:true,
      pad:placed(CGRect(x:left ? w-28-2*r-clear/2 : 4,y:4,width:24+2*r+clear/2,height:2*r+46)))
  }
}

/// Touch ownership lasts until lift/cancel, including a slide off the visible edge.
final class RemoteKey: UIControl {
  let label = UILabel()
  private let gradient = CAGradientLayer()
  private let rim = CAShapeLayer(), collar = CAShapeLayer(), highlight = CAShapeLayer(), border = CAShapeLayer()
  private let castShadow = CAShapeLayer(), heldLine = CAShapeLayer(), heldRim = CAShapeLayer()
  /// The shape drawn instead of the key's letter (Shapes, PlayStation style). The letter stays
  /// the key's text, so the shape takes its size, weight and colour. It sits above the held rim,
  /// as the letter does.
  private let mark = CAShapeLayer()
  var shape: FaceShape? { didSet { if oldValue != shape { setNeedsLayout() } } }
  #if DEBUG
  /// Pixel tests compare the key with and without its letter or shape.
  var legendHidden = false { didSet { if oldValue != legendHidden { setNeedsLayout() } } }
  #endif
  var scale: CGFloat = 1 { didSet { setNeedsLayout() } }
  var change: ((Bool, Double) -> Void)?
  /// The light on the cap, as on the gamepad's buttons.
  private let gloss = CAGradientLayer()
  var usesTheme = false { didSet { appearance() } }
  var mixed = false { didSet { appearance() } }
  var contrastRim: UIColor? { didSet { appearance() } }
  var color = UIColor.hex("#a32c59") { didSet { appearance() } }
  private(set) var down = false
  init(_ text: String, id: String) {
    super.init(frame: .zero)
    isMultipleTouchEnabled = false
    label.text = text; label.textAlignment = .center
    label.textColor = .hex("#fff8ef"); label.isUserInteractionEnabled = false
    label.minimumScaleFactor = 1; label.numberOfLines = 2
    rim.fillColor = UIColor.hex("#827b80").cgColor
    collar.fillColor = UIColor.hex("#56515a").cgColor
    for item in [castShadow,rim,collar,gradient,gloss,border,highlight,heldLine,heldRim] { layer.addSublayer(item) }
    gloss.colors = [UIColor.white.withAlphaComponent(0.55).cgColor,UIColor.white.withAlphaComponent(0).cgColor]
    heldLine.fillColor = UIColor.clear.cgColor; heldRim.fillColor = UIColor.clear.cgColor
    castShadow.fillColor = UIColor.black.cgColor; castShadow.shadowColor = UIColor.black.cgColor
    gradient.locations = [0,0.65,1]
    border.fillColor = UIColor.clear.cgColor; border.lineWidth = 2
    highlight.fillColor = UIColor.clear.cgColor
    highlight.strokeColor = UIColor.white.withAlphaComponent(0.35).cgColor; highlight.lineWidth = 2
    addSubview(label); accessibilityLabel = text; accessibilityIdentifier = id
    mark.isHidden = true; layer.addSublayer(mark)
    isAccessibilityElement = true; accessibilityTraits = .button
    layer.shadowOpacity = 0
    appearance()
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin(); CATransaction.setDisableActions(true)
    rim.frame = bounds; rim.path = UIBezierPath(ovalIn:bounds.insetBy(dx:-10*scale,dy:-10*scale)).cgPath
    collar.frame = bounds; collar.path = UIBezierPath(ovalIn:bounds.insetBy(dx:-8*scale,dy:-8*scale)).cgPath
    castShadow.frame = bounds; castShadow.path = UIBezierPath(ovalIn:bounds).cgPath
    castShadow.shadowPath = castShadow.path
    gradient.frame = bounds; gradient.cornerRadius = bounds.height/2
    border.frame = bounds; border.path = UIBezierPath(ovalIn:bounds.insetBy(dx:1,dy:1)).cgPath
    let clip = CAShapeLayer(); clip.path = UIBezierPath(ovalIn:bounds.insetBy(dx:2,dy:2)).cgPath
    highlight.frame = bounds; highlight.mask = clip
    highlight.path = UIBezierPath(ovalIn:bounds.insetBy(dx:2,dy:2).offsetBy(dx:0,dy:2)).cgPath
    // The held rim and its hairline (see `Kit.heldLight`), just inside the key's own border.
    let bands = Kit.heldBands(bounds.width, pale: Kit.heldTones(color).pale)
    heldRim.frame = bounds; heldRim.lineWidth = bands.rim
    heldRim.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 2 + bands.rim / 2, dy: 2 + bands.rim / 2)).cgPath
    heldLine.frame = bounds; heldLine.lineWidth = bands.line
    heldLine.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 2 + bands.rim + bands.line / 2, dy: 2 + bands.rim + bands.line / 2)).cgPath
    let count = (label.text ?? "").count
    let size = max(10,CGFloat(count > 8 ? 14 : count > 4 ? 20 : count > 1 ? 22 : 32)*scale)
    let big = count == 1 ? bounds.width*0.52 : size
    label.font = Paint.rounded(big,.heavy)
    label.attributedText = NSAttributedString(string:label.text ?? "",attributes:[.font:label.font!,.foregroundColor:label.textColor!])
    gloss.isHidden = mixed
    gloss.frame = CGRect(x:bounds.width*0.19,y:bounds.height*0.07,width:bounds.width*0.62,height:bounds.height*0.36); gloss.cornerRadius = gloss.frame.height/2
    label.frame = bounds.insetBy(dx:2+6*scale,dy:2+6*scale)
    var hidden = false
    #if DEBUG
    hidden = legendHidden
    #endif
    if let shape, !hidden {
      // Sized for the single letter it replaces; the letter's stem plus its 3.5 % outline.
      let letter = max(10,32*scale), face = UIFont(descriptor:label.font.fontDescriptor,size:letter)
      mark.frame = bounds
      mark.path = FaceShapePath.outline(shape,center:CGPoint(x:bounds.midX,y:bounds.midY),
        unit:letter/FaceShapePath.letterSize,stroke:FaceShapePath.stem(face)+letter*0.035)
      mark.fillColor = label.textColor.cgColor
    }
    mark.isHidden = shape == nil || hidden
    label.isHidden = shape != nil || hidden
    CATransaction.commit()
  }
  private func appearance() {
    backgroundColor = .clear
    let secondary = accessibilityIdentifier == "face.east"
    let colors = secondary ? ["#7e9aca","#496da7","#304f80"] : ["#c15b7a","#a03157","#812244"]
    // Held, the face lights in the key's own colour and a bright rim runs inside its edge.
    let tones = Kit.heldTones(color)
    func face(_ c: UIColor) -> CGColor { (down ? Kit.screened(c, tones.glow) : c).cgColor }
    gradient.backgroundColor = mixed ? face(color) : UIColor.clear.cgColor
    gradient.colors = mixed ? nil : usesTheme ? [face(color.shade(0.3)),face(color),face(color.shade(-0.24))] : colors.map { face(UIColor.hex($0)) }
    heldRim.strokeColor = tones.rim.cgColor; heldLine.strokeColor = tones.line.cgColor
    heldRim.isHidden = !down; heldLine.isHidden = !down
    border.strokeColor = (contrastRim ?? (usesTheme ? color.shade(-0.35) : UIColor.hex(secondary ? "#344b70" : "#762b45"))).cgColor
    transform = down ? CGAffineTransform(translationX:0,y:2) : .identity
    castShadow.shadowOffset = CGSize(width:0,height:down ? 2 : 5)
    castShadow.shadowRadius = down ? 1.5 : 3.5
    castShadow.shadowOpacity = down ? 4.0/15 : 1.0/3
    accessibilityValue = down ? tr("Pressed") : tr("Released")
  }
  func release() { setDown(false, at: ProcessInfo.processInfo.systemUptime*1000) }
  private func setDown(_ value: Bool, at t: Double) {
    guard down != value else { return }; down = value; appearance()
    if value { Haptics.shared.play(.button); KeySounds.shared.play(.button) }
    change?(value, t)
  }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { hypot(point.x-bounds.midX, point.y-bounds.midY) <= bounds.width/2+10 }
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { setDown(true, at: touch.timestamp*1000); return true }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { true }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) { setDown(false, at: (touch?.timestamp ?? ProcessInfo.processInfo.systemUptime)*1000) }
  override func cancelTracking(with event: UIEvent?) { release() }
  override func accessibilityActivate() -> Bool {
    setDown(true, at: ProcessInfo.processInfo.systemUptime*1000)
    DispatchQueue.main.asyncAfter(deadline: .now()+0.1) { [weak self] in self?.release() }
    return true
  }
}

/// The Remote's stick, drawn as every controller's (ControllerPad's paintStickCap): a well
/// moulded into the plastic, and a dark cap with a dished top and a ring of ridges for the thumb.
final class RemoteStick: UIControl {
  var change: (([Double], Double) -> Void)?
  /// Where else a touch takes the stick (its corner, when it sits apart), in its own points.
  var zone: CGRect?
  private var wellColor = UIColor.hex("#c4bdb3")
  func palette(_ theme:PadTheme) {
    wellColor = theme.dpadRecess; nub.color = theme.sourceButtons == "classic" && !theme.ownColours.contains("dpad") ? .hex("#615d68") : theme.stick; nub.rim = theme.stickRim
    setNeedsDisplay()
  }
  private let nub = RemoteStickCap()
  override init(frame: CGRect) {
    super.init(frame: frame); backgroundColor = .clear; isOpaque = false; contentMode = .redraw
    addSubview(nub); isAccessibilityElement = true; accessibilityLabel = tr("Remote stick")
    accessibilityIdentifier = "remote-stick"; accessibilityTraits = .allowsDirectInteraction
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    Paint.begin(ctx)
    Kit.recess(ctx, CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil), wellColor, depth: 1.2)
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let r = bounds.width*0.31
    nub.radius = r; nub.bounds = CGRect(x: 0, y: 0, width: r*2+44, height: r*2+44)
    if !isTracking { nub.center = CGPoint(x: bounds.midX, y: bounds.midY) }
    setNeedsDisplay()
  }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    if let zone, zone.contains(point) { return true }
    return super.point(inside: point, with: event)
  }
  private func move(_ touch: UITouch) {
    let vector = TouchStick.vector(touch.location(in: self), center: CGPoint(x: bounds.midX, y: bounds.midY), radius: bounds.width/2)
    let x = vector.x, y = vector.y, travel = bounds.width * 0.2
    nub.center = CGPoint(x: bounds.midX+x*travel, y: bounds.midY+y*travel)
    change?([Double(x), Double(y)], touch.timestamp*1000)
  }
  func reset() { nub.held = false; nub.center = CGPoint(x: bounds.midX, y: bounds.midY); change?([0,0], ProcessInfo.processInfo.systemUptime*1000) }
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { nub.held = true; move(touch); return true }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool { move(touch); return true }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) { reset() }
  override func cancelTracking(with event: UIEvent?) { reset() }
}

/// The cap of the Remote's stick, with room round it for its shadow.
final class RemoteStickCap: UIView {
  var color = UIColor.hex("#615d68") { didSet { setNeedsDisplay() } }
  var rim: UIColor? { didSet { setNeedsDisplay() } }
  var held = false { didSet { if held != oldValue { setNeedsDisplay() } } }
  var radius: CGFloat = 30 { didSet { if radius != oldValue { setNeedsDisplay() } } }
  override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; backgroundColor = .clear; isUserInteractionEnabled = false; contentMode = .redraw }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    Paint.begin(ctx)
    let c = CGPoint(x: bounds.midX, y: bounds.midY), r = radius, s = color
    let circle = CGPath(ellipseIn: CGRect(x: c.x-r, y: c.y-r, width: r*2, height: r*2), transform: nil)
    Paint.drop(ctx, circle, offset: CGSize(width: 0, height: r*0.16), blur: r*0.22, color: UIColor.black.withAlphaComponent(0.6))
    Kit.lookRim(ctx, circle, rim)
    Paint.radial(ctx, circle, [s.shade(1.2), s.shade(0.3), s], center: CGPoint(x: c.x-r*0.25, y: c.y-r*0.35), radius: r*1.3)
    let top = CGPath(ellipseIn: CGRect(x: c.x-r*0.7, y: c.y-r*0.7, width: r*1.4, height: r*1.4), transform: nil)
    Paint.radial(ctx, top, [s.shade(-0.3), s.shade(0.6)], center: CGPoint(x: c.x, y: c.y-r*0.1), radius: r*0.75)
    Paint.inner(ctx, top, offset: CGSize(width: 0, height: 3), blur: 4, color: UIColor.black.withAlphaComponent(0.7))
    ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.1).cgColor); ctx.setLineWidth(1.4)
    for k in 0..<24 {
      let a = CGFloat(k) * .pi/12
      ctx.move(to: CGPoint(x: c.x+cos(a)*r*0.74, y: c.y+sin(a)*r*0.74)); ctx.addLine(to: CGPoint(x: c.x+cos(a)*r*0.94, y: c.y+sin(a)*r*0.94))
    }
    ctx.strokePath()
    Kit.lookRim(ctx, circle, rim)
    if held { Kit.heldLight(ctx, circle, s) }
  }
}

private final class RemoteDeckEdge: UIView {
  var radius: CGFloat = 0 { didSet { setNeedsDisplay() } }
  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    Paint.begin(context)
    let path = UIBezierPath(roundedRect:bounds,cornerRadius:radius).cgPath
    Paint.inner(context,path,offset:CGSize(width:-1,height:-2),blur:3,
      color:UIColor.hex("#77716e").withAlphaComponent(1.0/3))
    Paint.inner(context,path,offset:CGSize(width:1,height:2),blur:2,color:UIColor.white.withAlphaComponent(0.6))
  }
}

final class RemoteView: UIView, ControlSurface {
  var mode: ControllerMode { .remote }
  var onInput: ((Controls) -> Void)?, onMenu: (() -> Void)?, onCenter: (() -> Void)?
  var onAim: (([Double], Double) -> Void)?
  var motionStatus = RemoteMotionStatus.waiting {
    didSet {
      if motionStatus != .live { screen.centre=RemoteCentreResult() }
      motionGlass.status = motionStatus
      motionKey.accessibilityValue = motionStatus.title
      motionKey.latched = motionStatus == .live && !motionGlass.isDemonstration
      motionKey.accessibilityHint = motionStatus == .live || motionStatus == .waiting
        ? tr("Turn motion off") : motionStatus == .denied ? tr("Open this app's Settings") : tr("Start or retry motion")
    }
  }
  var hasMotion: Bool {
    get { motionStatus == .live }
    set { motionStatus = newValue ? .live : .unavailable }
  }
  var onToggleMotion: (() -> Void)?
  let motionGlass = RemoteMotionGlass()
  #if DEBUG
  // Exact-size native render tests must not inherit the host simulator's notch insets.
  var testSafeAreaInsets: UIEdgeInsets?
  #endif
  private let materialLayer = PartLayer()
  /// The glow under the mould (see `BodyGlow`), in points.
  let glow = BodyGlowLayer()
  private let bodyGradient = CAGradientLayer(), edgeGradient = CAGradientLayer()
  private let shellMask = CAShapeLayer(), shellEdge = CAShapeLayer(), shellInset = CAShapeLayer(), deckGradient = CAGradientLayer()
  private let deckEdge = RemoteDeckEdge()
  private let glassRims = (0..<4).map { _ in CAShapeLayer() }
  var statusCode: String? { didSet { if oldValue != statusCode { setNeedsLayout() } } }
  var statusInk: UIColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
    theme.bodyTop.getRed(&r, green: &g, blue: &b, alpha: &alpha)
    return r*0.2126+g*0.7152+b*0.0722 < 0.45 ? .hex("#eee9dd") : .hex("#574a32")
  }
  let screen = LCDScreen()
  let practiceKey = PracticeKey(.remote)
  var theme = PadTheme.named("classic") { didSet { applyTheme() } }
  var effects = false { didSet { if oldValue != effects { setNeedsLayout() } } }
  var pixelFX = PixelFX.off, faceLabels: [String]?
  var selectCloses = false {
    didSet { if selectCloses != oldValue { showViewKey(); setNeedsLayout() } }
  }
  var attract = false { didSet { if oldValue != attract { showScanRing() } } }
  /// The Remote's keys are A and B unless the game names them. With shapes shown, a key that
  /// carries A or B is drawn as Cross or Circle; a game's own word stays as written.
  var labelSet = FaceLabelSet.standard {
    didSet {
      guard oldValue != labelSet else { return }
      applyKeyLegends()
      screen.setNeedsDisplay()
    }
  }
  /// The key that plays on the last computer from the home: the main key, A or Cross, whatever
  /// the letters setting (the Remote's keys are A and B for both letter choices).
  /// The painted colour of the main key (0) and the second key (1).
  func capColor(_ button: Int) -> UIColor? { [a.color, b.color].indices.contains(button) ? [a.color, b.color][button] : nil }
  var playKey: LCDKey { LCDKey(mark: .legend(keyLegends[0]), cap: a.color, ink: a.label.textColor ?? .white) }
  /// What the main key and the second key show.
  var keyLegends: [FaceLegend] { [a, b].map { FaceLegend.of($0.label.text ?? "", set: labelSet) } }
  private func applyKeyLegends() {
    for (key, legend) in zip([a, b], keyLegends) {
      if case .shape(let shape) = legend { key.shape = shape } else { key.shape = nil }
      key.accessibilityLabel = legend.shownName
    }
  }
  let bodyEffectLayer = CALayer()
  private let finishFX = FinishEffectLayer()
  /// A press's pixel bits, as the gamepad's `PadStack.pressLight`: over the deck, under every key
  /// and the screen, inside the shell.
  private let pressLight = CALayer()
  private var effectLayoutKey = ""
  var instruments = GamepadInstruments() { didSet { screen.gameLines = instruments.lcd } }
  /// The Remote keeps its own two buttons.
  var cockpit: Cockpit?
  var linkStatus = ControllerLinkStatus() {
    didSet {
      screen.linkStatus = linkStatus
      let colors: [ControllerLinkStatus.State:String] = [.off:"#363733",.connected:"#6dbb71",
        .connecting:"#e0a75a",.slow:"#e0a75a",.lost:"#d16c5e"]
      light.backgroundColor = .hex(colors[linkStatus.light]!)
      light.layer.shadowColor = UIColor.hex("#59d47a").cgColor
      light.layer.shadowOpacity = linkStatus.light == .connected ? 1.0/3 : 0
      light.layer.shadowRadius = 2; light.layer.shadowOffset = .zero
    }
  }
  private let a = RemoteKey("A", id: "face.south"), b = RemoteKey("B", id: "face.east"), stick = RemoteStick()
  private let shell = UIView(), deck = UIView(), light = UIView(), flash = UILabel()
  /// The game is gone (its page was closed or reloaded) while the phone is still in its room.
  /// VIEW becomes the way out then, red and reading DISCONNECT, as SELECT does on the other
  /// controllers. CENTER stays CENTER: a Remote has its reset key in every state.
  var disconnects = false { didSet { if oldValue != disconnects { showViewKey() } } }
  /// Before a game is joined VIEW is the SCAN QR key: lime, lit, with a ring that breathes, as
  /// SELECT is on the other controllers (Kaan, 18 Dec 2026).
  var scansOnSelect = false { didSet { if oldValue != scansOnSelect { showViewKey() } } }
  private var scanning: Bool { scansOnSelect && !disconnects }
  private func showViewKey() {
    viewKey.title.text = selectCloses ? tr("BACK") : disconnects ? tr("DISCONNECT") : scanning ? tr("SCAN QR") : tr("VIEW")
    viewKey.title.font = Theme.pixel(disconnects ? min(8, smallFont) : smallFont, bold: true)
    // The longer word may shrink a little on the narrowest phones rather than be cut short.
    viewKey.title.adjustsFontSizeToFitWidth = disconnects || scanning; viewKey.title.minimumScaleFactor = disconnects || scanning ? 0.8 : 1
    viewKey.leaves = disconnects || selectCloses
    viewKey.scans = scanning
    viewKey.accessibilityLabel = selectCloses ? tr("Back") : disconnects ? tr("Disconnect") : scanning ? tr("Scan QR code") : tr("Change motion view")
    viewKey.accessibilityValue = selectCloses || disconnects || scanning ? nil : selectedPage.accessibilityName
    showScanRing()
  }
  /// Where SCAN QR sits, seen from the top LCD: under it, over the second key of the row.
  var scanToward: LCDPrompt.Toward {
    guard screen.frame.width > 0 else { return .down(0.375) }
    return .down(min(0.9, max(0.1, (viewKey.frame.midX - screen.frame.minX) / screen.frame.width)))
  }
  private var scanRing: CAShapeLayer?, scanUnit: CGFloat = 1
  private func showScanRing() {
    scanRing?.removeFromSuperlayer(); scanRing = nil
    guard attract, scanning, viewKey.bounds.width > 0 else { return }
    // The light pipe round the key's edge, 3 points out with a glow of 2 (the row's keys stand
    // close together: a longer glow would fill the gaps beside its neighbours).
    let r = viewKey.frame.insetBy(dx: -3 * scanUnit, dy: -3 * scanUnit)
    let ring = Kit.scanRing(CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil), mapping: .identity, unit: scanUnit, glow: 2)
    layer.insertSublayer(ring, below: viewKey.layer)
    scanRing = ring
  }
  /// What the VIEW key read when the finger came down on it. A press keeps the meaning it began
  /// with: one that began as VIEW never leaves the room, and one that began as DISCONNECT does
  /// nothing if the game came back before the finger lifted.
  private var viewBegan: Bool?
  /// The stick is for the other thumb and sits apart from the keys (the view's stickHand: "other").
  private var stickApart = false
  var onScan: (() -> Void)?
  var onDisconnect: (() -> Void)?
  private let brand = UILabel(), ribs = UIView(), ribDark = CAShapeLayer(), ribLight = CAShapeLayer(), ribFade = CAGradientLayer()
  private var controls = Controls(), pointer = [0.0, 0.0]
  private(set) var hand = "right", buttonCount = 2, hasStick = false
  private lazy var centerKey = smallKey(tr("CENTER"), id: "remote-center") { [weak self] in self?.recenter() }
  private lazy var motionKey = smallKey(tr("MOTION"), id:"remote-motion") { [weak self] in self?.onToggleMotion?() }
  private lazy var viewKey = smallKey(tr("VIEW"), id: "remote-view") { [weak self] in
    guard let self else { return }
    let began = viewBegan ?? disconnects; viewBegan = nil
    guard began == disconnects else { return }
    if selectCloses {
      controls.buttons[8] = 1; emit(ProcessInfo.processInfo.systemUptime * 1000)
      controls.buttons[8] = 0; emit(ProcessInfo.processInfo.systemUptime * 1000)
    } else if disconnects { onDisconnect?() } else if scansOnSelect { onScan?() } else { changePage() }
  }
  func changePage() {
    selectedPage = selectedPage.next
  }
  var selectedPage: RemoteMotionGlass.Page {
    get { motionGlass.page }
    set { motionGlass.page = newValue; if !disconnects && !scanning { viewKey.accessibilityValue = newValue.accessibilityName } }
  }
  @objc private func holdCenter(_ gesture: UILongPressGestureRecognizer) {
    if gesture.state == .began { recenter() }
  }
  private lazy var menuKey = smallKey(tr("MENU"), id: "remote-menu") { [weak self] in self?.onMenu?() }
  override init(frame: CGRect) {
    super.init(frame: frame); backgroundColor = .black; accessibilityIdentifier = "remote-mode"
    screen.remoteStatus = true
    screen.scanKeyDirection = { [weak self] in self?.scanToward ?? .none }
    screen.homeKey = { [weak self] in self?.playKey }
    let hold = UILongPressGestureRecognizer(target:self,action:#selector(holdCenter(_:)))
    hold.minimumPressDuration = 0.5
    centerKey.addGestureRecognizer(hold)
    viewKey.accessibilityLabel = tr("Change motion view"); viewKey.accessibilityValue = selectedPage.accessibilityName
    viewKey.addAction(UIAction { [weak self] _ in self?.viewBegan = self?.disconnects }, for: .touchDown)
    motionKey.accessibilityLabel = tr("Motion"); motionKey.accessibilityValue = motionStatus.title
    shell.isUserInteractionEnabled = false; shell.layer.mask = shellMask
    shell.layer.addSublayer(bodyGradient)
    shell.layer.addSublayer(materialLayer)
    shell.layer.addSublayer(bodyEffectLayer)
    bodyEffectLayer.addSublayer(finishFX)
    shell.layer.addSublayer(edgeGradient); shell.layer.addSublayer(shellInset)
    shellMask.strokeColor = UIColor.black.cgColor; shellMask.lineWidth = 6
    bodyGradient.startPoint = .zero; bodyGradient.endPoint = CGPoint(x:0.85,y:1); bodyGradient.locations = [0,0.48,1]
    edgeGradient.colors = [UIColor.hex("#eeeae1").cgColor,UIColor.hex("#aaa59e").cgColor,UIColor.hex("#79757a").cgColor]
    edgeGradient.startPoint = .zero; edgeGradient.endPoint = CGPoint(x:0.5,y:1)
    edgeGradient.locations = [0,0.48,1]; edgeGradient.mask = shellEdge
    shellEdge.fillColor = UIColor.clear.cgColor; shellEdge.strokeColor = UIColor.white.cgColor; shellEdge.lineWidth = 6
    shellInset.fillColor = UIColor.clear.cgColor; shellInset.strokeColor = UIColor.white.withAlphaComponent(0.24).cgColor; shellInset.lineWidth = 1
    deck.isUserInteractionEnabled = false; deck.layer.cornerRadius = 54; deck.layer.borderWidth = 1
    deck.layer.borderColor = UIColor.hex("#a39d9b").cgColor
    deck.layer.shadowColor = UIColor.hex("#615c62").cgColor; deck.layer.shadowOpacity = 0.2
    deck.layer.shadowRadius = 2.5; deck.layer.shadowOffset = CGSize(width:0,height:3)
    deckGradient.colors = [UIColor.hex("#dbd6cd").cgColor,UIColor.hex("#c7c1b8").cgColor,UIColor.hex("#b9b2ac").cgColor]
    deckGradient.locations = [0,0.55,1]
    deckGradient.cornerRadius = 54; deck.layer.addSublayer(deckGradient)
    deckEdge.isOpaque = false; deckEdge.backgroundColor = .clear; deckEdge.isUserInteractionEnabled = false
    deck.addSubview(deckEdge)
    motionGlass.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(dragAim(_:))))
    screen.practiceDrag = { [weak self] in self?.dragAim($0) }
    light.layer.cornerRadius = 2; light.isUserInteractionEnabled = false
    screen.layer.cornerRadius = RemoteGlass.radius; screen.clipsToBounds = true; screen.layer.borderWidth = 7
    let brandShadow = NSShadow(); brandShadow.shadowColor = UIColor.hex("#eee7dc").withAlphaComponent(0.6)
    brandShadow.shadowOffset = CGSize(width:0,height:1)
    brand.attributedText = NSAttributedString(string:"CONTROLLER+",attributes:[.font:Theme.pixel(9),.kern:0.45,
      .foregroundColor:UIColor.hex("#77716f"),.shadow:brandShadow])
    brand.font = Theme.pixel(9); brand.textAlignment = .center
    brand.isAccessibilityElement = false; shell.addSubview(brand)
    ribs.isUserInteractionEnabled = false; ribs.clipsToBounds = true
    ribs.layer.addSublayer(ribDark); ribs.layer.addSublayer(ribLight); ribs.layer.mask = ribFade
    ribDark.strokeColor = UIColor.hex("#77716b").withAlphaComponent(0.15).cgColor; ribDark.lineWidth = 1
    ribLight.strokeColor = UIColor.hex("#f2eae3").withAlphaComponent(0.27).cgColor; ribLight.lineWidth = 1
    ribFade.colors = [UIColor.clear.cgColor,UIColor.black.cgColor,UIColor.black.cgColor,UIColor.clear.cgColor]
    ribFade.locations = [0,0.3,0.7,1]; shell.addSubview(ribs)
    // SWING 80%: the glass's own ink on a patch of its glass, so it reads over the phone drawing.
    flash.font = Theme.pixel(10, bold: true); flash.numberOfLines = 2; flash.textColor = .hex("#203323"); flash.backgroundColor = .hex("#b8c6a2")
    flash.layer.cornerRadius = 4; flash.clipsToBounds = true; flash.textAlignment = .center; flash.alpha = 0
    motionGlass.addSubview(flash)
    layer.addSublayer(glow)
    for v in [shell, deck, screen, centerKey, viewKey, motionKey, menuKey, motionGlass, a, b, stick, light] { addSubview(v) }
    addSubview(practiceKey)
    practiceKey.visibilityChanged = { [weak self] in self?.setNeedsLayout() }
    screen.practiceKeyDirection = { [weak self] in
      guard let self, screen.frame.width > 0 else { return .none }
      return .down((motionKey.frame.midX - screen.frame.minX) / screen.frame.width)
    }
    layer.insertSublayer(pressLight, above: deck.layer)
    for (i,rim) in glassRims.enumerated() {
      rim.fillColor = UIColor.hex(i % 2 == 0 ? "#8d898a" : "#eee9df").cgColor
      layer.insertSublayer(rim,below:screen.layer)
    }
    a.change = { [weak self] down, t in self?.button(0, down, t) }
    b.color = .hex("#3d64a2"); b.change = { [weak self] down, t in self?.button(1, down, t) }
    stick.change = { [weak self] axes, t in
      guard let self else { return }; controls.axes[0] = axes[0]; controls.axes[1] = axes[1]; emit(t)
    }
    configure(view: [:]); applyTheme()
  }
  required init?(coder: NSCoder) { fatalError() }
  /// The small keys' words: 10 points, smaller on a narrow row (10 points need 58-point keys), as
  /// the kit does for a row narrowed by a stick in its corner.
  private var smallFont: CGFloat = 10 {
    didSet {
      guard smallFont != oldValue else { return }
      for key in [centerKey, motionKey, menuKey] { key.title.font = Theme.pixel(smallFont, bold: true) }
      showViewKey()
    }
  }
  private func smallKey(_ text: String, id: String, _ action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(text, style: .dark, action: action)
    key.addAction(UIAction { _ in KeySounds.shared.play(.small) }, for: .touchDown)
    key.remoteFace = true
    key.title.font = Theme.pixel(10, bold: true); key.title.minimumScaleFactor = 1
    key.titleInset = 3; key.travel = 2; key.accessibilityIdentifier = id
    return key
  }
  private var configuration = ""
  private(set) var pointing = false { didSet { screen.hidesCentre = pointing; motionGlass.pointing = pointing } }
  func configure(view: [String: Any]) {
    let prompt=(view["centre"] as? [String:Any])?["prompt"] as? String ?? ""
    screen.centrePrompt=prompt.utf16.count<=48 && !prompt.unicodeScalars.contains(where:{[.control,.format].contains($0.properties.generalCategory)}) ? prompt : ""
    // hold: "point" (a phone pointed at the screen like a TV remote): no lamp, cue or tick for the
    // upright pose, which would contradict the game's own instructions.
    pointing = view["hold"] as? String == "point"
    // A line-up's target on the game's screen: the aim glass shows a person aiming at it.
    let aim = (view["aimAt"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue }
    motionGlass.aimAt = aim?.count == 2 && aim!.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }) ? aim : nil
    hand = RemoteSettings.hasHand ? RemoteSettings.hand : view["hand"] as? String == "left" ? "left" : "right"
    let buttons = view["buttons"] as? [[String: Any]]
    let valid = buttons.flatMap { rows -> [[String: Any]]? in
      guard (1...2).contains(rows.count), rows.enumerated().allSatisfy({ i, r in
        r["id"] as? String == (i == 0 ? "face.south" : "face.east") && (r["label"] as? String).map {
          !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf16.count <= 12
            && $0.unicodeScalars.allSatisfy { ![.control, .format].contains($0.properties.generalCategory) }
        } == true
      }) else { return nil }; return rows
    }
    // The player's saved Remote settings (one or two keys, a stick) apply to any Remote, with
    // one exception: a game that puts the stick under the other thumb (stickHand: "other")
    // needs that stick and its keys as it names them, so they are shown as asked.
    let apart = view["stickHand"] as? String == "other" && view["stick"] as? Bool == true && valid != nil
    let nextCount = apart ? valid!.count : RemoteSettings.hasButtons ? RemoteSettings.buttons : valid?.count ?? 2
    let nextStick = apart || (RemoteSettings.hasStick ? RemoteSettings.stick : view["stick"] as? Bool ?? false)
    let firstLabel = valid?.first?["label"] as? String ?? "A"
    let secondLabel = valid.flatMap { $0.count == 2 ? $0[1]["label"] as? String : nil } ?? "B"
    let key = "\(hand)|\(nextCount)|\(nextStick)|\(firstLabel)|\(secondLabel)|\(apart)"
    guard key != configuration else { return }
    configuration = key
    reset()
    buttonCount = nextCount
    hasStick = nextStick; stickApart = apart
    a.label.text = firstLabel
    b.label.text = secondLabel
    applyKeyLegends()
    b.isHidden = buttonCount == 1; stick.isHidden = !hasStick
    setNeedsLayout()
  }
  private func applyTheme() {
    let palette=theme.remotePalette
    effectLayoutKey=""
    // Classic's own mould and keys stay, unless the player gave those parts colours of their own.
    let classicBody=theme.sourceBody == "classic" && !theme.ownColours.contains("body")
    a.usesTheme = true;b.usesTheme = true
    a.mixed=theme.mixed;b.mixed=theme.mixed;a.contrastRim=palette.buttonRims[1];b.contrastRim=palette.buttonRims[2];stick.palette(palette)
    shell.backgroundColor = theme.bodyTop; shell.layer.borderColor = theme.bodyTop.mix(.white, 0.08).cgColor
    deckGradient.colors = !classicBody ? [theme.dish.cgColor,theme.dish.cgColor,theme.dish.cgColor] : [UIColor.hex("#dbd6cd").cgColor,UIColor.hex("#c7c1b8").cgColor,UIColor.hex("#b9b2ac").cgColor]
    bodyGradient.colors = classicBody ? [UIColor.hex("#e3e0d8").cgColor,UIColor.hex("#cac6bd").cgColor,UIColor.hex("#aaa69e").cgColor] : [theme.bodyTop.cgColor,theme.bodyTop.mix(theme.bodyBottom,0.55).cgColor,theme.bodyBottom.cgColor]
    // The gamepad's own colours for the same letters.
    a.color=palette.buttons[1];b.color=palette.buttons[2]
    a.label.textColor=palette.labels[1];b.label.textColor=palette.labels[2]
    setNeedsLayout()
    screen.layer.borderColor = palette.bezel.cgColor
    screen.style=LCDScreen.Style(back:palette.lcdBack,ink:palette.lcdInk,glow:palette.lcdGlow)
    motionGlass.usesCustomGlass=theme.sourceScreen != "finish:classic";motionGlass.glassStyle=screen.style;motionGlass.layer.borderColor=palette.bezel.cgColor
    flash.textColor=palette.lcdInk;flash.backgroundColor=palette.lcdBack
    brand.textColor = classicBody && !theme.mixed ? .hex("#77716f") : theme.print
  }
  private func button(_ index: Int, _ down: Bool, _ t: Double) {
    controls.buttons[index] = down ? 1 : 0
    if down {
      let key = index == 0 ? a : b
      let point = shell.convert(CGPoint(x:key.bounds.midX,y:key.bounds.midY),from:key)
      PixelBurst.emit(in:pressLight,at:point,color:key.color,style:pixelFX,unit:key.scale)
    }
    emit(t)
  }
  private func emit(_ t: Double) { controls.at = t; onInput?(controls) }
  @objc private func dragAim(_ gesture: UIGestureRecognizer) {
    // With motion off the Remote's usual drag moves to the single remaining display.
    guard !hasMotion, let glass = gesture.view else { return }
    let p = gesture.location(in: glass)
    let x = max(-1,min(1,Double(p.x/glass.bounds.width*2-1)))
    let y = max(-1,min(1,Double(p.y/glass.bounds.height*2-1)))
    if let practice = screen.practice { practice.drag(x: x, y: y); return }
    pointer = [x, y]
    updatePointer(); onAim?(pointer, ProcessInfo.processInfo.systemUptime*1000)
  }
  func motion(_ gravity: CMAcceleration) {}
  func recenter() {
    pointer = [0,0]; updatePointer(); onCenter?()
    #if DEBUG
    if ProcessInfo.processInfo.arguments.contains("--remote-v2-test") {
      centerActions += 1; centerKey.accessibilityValue = String(centerActions)
    }
    #endif
  }
  #if DEBUG
  private var centerActions = 0
  /// Tests: where a press's light sits among the Remote's layers, and the bits the presses put there.
  var pressLightProbe: (deck: Int, light: Int, keys: [Int], screen: Int, bits: Int) {
    let order = layer.sublayers ?? []
    func at(_ l: CALayer) -> Int { order.firstIndex { $0 === l } ?? -1 }
    return (at(deck.layer), at(pressLight), [a, b, stick, centerKey, viewKey, motionKey, menuKey].map { at($0.layer) }, at(screen.layer), pressLight.sublayers?.count ?? 0)
  }
  /// Tests: the A (0) or B (1) key goes down as a touch would put it down.
  func pressForTest(_ index: Int) { button(index, true, 0) }
  #endif
  private var centredSince: Double?, centreTicked = false
  func reset() { a.release(); b.release(); stick.reset(); controls = Controls(); onInput?(controls) }
  func sample(_ output: RemoteMotion.Output, history: RemoteMotionHistory? = nil) {
    let centre=output.centre ?? RemoteCentre.evaluate(output.motion,centred:screen.centre.centred)
    screen.centre=centre
    motionStatus = .live; pointer = output.pointer; motionGlass.sample(output,history:history)
    motionGlass.centre=centre
    // One tick when the centre has been held for a moment, so it can be found without looking.
    // Passing through it mid-swing is not a hold and stays silent.
    if !centre.centred { centredSince=nil; centreTicked=false }
    else if centredSince == nil { centredSince=output.t }
    else if !centreTicked, output.t-centredSince! >= 150 {
      centreTicked=true
      if !motionGlass.isDemonstration && !pointing { Haptics.shared.play(.small) }
    }
  }
  func gesture(_ event: RemoteMotion.Event) {
    let strength = Int(((event.payload["power"] as? Double ?? 0)*100).rounded())
    flash.text = (event.name == "swing" ? tr("SWING") : tr("FLICK")) + "\n" + L10n.percent(strength)
    flash.layer.removeAllAnimations(); flash.alpha = 1
    if UIAccessibility.isReduceMotionEnabled {
      DispatchQueue.main.asyncAfter(deadline: .now()+0.45) { [weak self] in self?.flash.alpha = 0 }
    } else {
      // From the alpha just set, not from the screen's current state: that is still the hidden
      // flash (alpha 1 is not on screen yet), so a fade from it never showed the flash at all.
      UIView.animate(withDuration: 0.35, delay: 0.2, options: []) { self.flash.alpha = 0 }
    }
  }
  private func updatePointer() {
    motionGlass.pointer = pointer
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    var safe = safeAreaInsets
    #if DEBUG
    if let testSafeAreaInsets { safe = testSafeAreaInsets }
    #endif
    let l = selectCloses
      ? RemoteLayout(size: bounds.size, safe: safe, left: hand == "left", hasStick: false, practiceDPR: traitCollection.displayScale)
      : RemoteLayout.make(size: bounds.size, safe: safe, left: hand == "left", hasStick: hasStick, buttons: buttonCount, stickApart: stickApart)
    // A stick apart in its corner has no deck of its own: it is a controller's stick in the shell,
    // and a touch anywhere in its corner takes it.
    stick.zone = l.stickApart ? l.pad.offsetBy(dx: -l.stick.minX, dy: -l.stick.minY) : nil
    shell.frame = l.shell
    pressLight.frame = shell.frame
    bodyGradient.frame = shell.bounds
    let w = shell.bounds.width, h = shell.bounds.height, outline = RemoteLayout.outline(shell.bounds.size)
    shellMask.frame = shell.bounds; shellMask.path = outline
    edgeGradient.frame = shell.bounds
    shellEdge.frame = shell.bounds; shellEdge.path = outline
    var inset = CGAffineTransform(translationX:4,y:4).scaledBy(x:(w-8)/w,y:(h-8)/h)
    shellInset.frame = shell.bounds; shellInset.path = outline.copy(using:&inset)
    deck.frame = l.deck; deck.layer.cornerRadius = l.deckRadius
    // The raised deck stays inside the painted mould, including its six-point rim.
    let paintedShell=outline.union(outline.copy(strokingWithWidth:6,lineCap:.butt,lineJoin:.miter,miterLimit:10))
    // The glow follows the mould as painted, rim included; one glow point is one unit of the
    // Remote's own layout scale.
    var onView = CGAffineTransform(translationX: l.shell.minX, y: l.shell.minY)
    if let mould = paintedShell.copy(using: &onView) { glow.show([mould], seeThrough: [mould], size: bounds.size, unit: l.scale, theme: theme) }
    var deckOffset=CGAffineTransform(translationX:l.shell.minX-l.deck.minX,y:l.shell.minY-l.deck.minY)
    let deckMask=CAShapeLayer();deckMask.frame=deck.bounds;deckMask.path=paintedShell.copy(using:&deckOffset);deck.layer.mask=deckMask
    deckGradient.frame = deck.bounds; deckGradient.cornerRadius = l.deckRadius
    deckEdge.frame = deck.bounds; deckEdge.radius = l.deckRadius
    // CSS linear-gradient(125deg): project the rectangle onto the gradient axis.
    let dx = sin(125*CGFloat.pi/180), dy = -cos(125*CGFloat.pi/180)
    let length = abs(deck.bounds.width*dx)+abs(deck.bounds.height*dy)
    deckGradient.startPoint = CGPoint(x:0.5-dx*length/(2*deck.bounds.width),y:0.5-dy*length/(2*deck.bounds.height))
    deckGradient.endPoint = CGPoint(x:0.5+dx*length/(2*deck.bounds.width),y:0.5+dy*length/(2*deck.bounds.height))
    // While playing the seven-point rim stands outside the bitmap, clear of the score line.
    screen.layer.borderWidth = selectCloses ? 0 : 7
    screen.layer.cornerRadius = selectCloses ? 0 : RemoteGlass.radius
    screen.frame = selectCloses ? l.lcd.insetBy(dx: 7, dy: 7) : l.lcd
    motionGlass.isHidden = selectCloses; motionKey.isHidden = selectCloses || !practiceKey.isHidden
    if !selectCloses { practiceKey.place(in: l.motion, scale: 1, theme: theme) }
    light.isHidden = selectCloses
    stick.isHidden = selectCloses || !hasStick
    b.isHidden = !selectCloses && buttonCount == 1
    centerKey.frame = l.center; menuKey.frame = l.menu; viewKey.frame = l.view; motionKey.frame = l.motion
    smallFont = l.center.width < 58 ? max(7, floor(l.center.width/5.8*10)/10) : 10
    scanUnit = l.scale; showScanRing()
    for (i,rim) in glassRims.enumerated() {
      rim.isHidden = selectCloses && i == 3
      if i == 2 { rim.fillColor = selectCloses ? theme.remotePalette.bezel.cgColor : UIColor.hex("#8d898a").cgColor }
      let r = selectCloses && i == 2 ? l.lcd : (i < 2 ? l.lcd : l.aim).offsetBy(dx:0,dy:i % 2 == 0 ? -2 : 2)
      rim.path = UIBezierPath(roundedRect:r,cornerRadius:14).cgPath
    }
    light.frame = CGRect(x:l.lcd.maxX-8,y:l.lcd.minY+10,width:5,height:7)
    a.frame = l.a; b.frame = l.b; stick.frame = l.stick; motionGlass.frame = l.aim
    a.scale = l.scale; b.scale = l.scale
    flash.frame = CGRect(x:motionGlass.bounds.width/2-50,y:motionGlass.bounds.midY-18,width:100,height:36)
    flash.backgroundColor = .hex("#c9d9a9"); flash.textColor = .hex("#25341b")
    brand.frame = l.brand.offsetBy(dx:-l.shell.minX,dy:-l.shell.minY)
    ribs.isHidden = l.ribs.isEmpty
    ribs.frame = l.ribs.offsetBy(dx:-l.shell.minX,dy:-l.shell.minY)
    ribs.layer.cornerRadius = min(40,ribs.bounds.height/2); ribFade.frame = ribs.bounds
    let darkRibs = UIBezierPath(), lightRibs = UIBezierPath()
    for y in stride(from: CGFloat(0),to:ribs.bounds.height,by:7) {
      darkRibs.move(to:CGPoint(x:0,y:y+0.5)); darkRibs.addLine(to:CGPoint(x:ribs.bounds.width,y:y+0.5))
      lightRibs.move(to:CGPoint(x:0,y:y+1.5)); lightRibs.addLine(to:CGPoint(x:ribs.bounds.width,y:y+1.5))
    }
    ribDark.path = darkRibs.cgPath; ribLight.path = lightRibs.cgPath
    let effectKey = "\(shell.bounds)|\(brand.frame)|\(ribs.frame)|\(theme.id)|\(effects)|\(UIAccessibility.isReduceMotionEnabled)|\(contentScaleFactor)"
    if effectKey != effectLayoutKey {
      effectLayoutKey = effectKey
      // The material, and the light rim where a dark shell would meet the glow (LookColour).
      let unit=l.scale,height=shell.bounds.height
      materialLayer.frame=shell.bounds;materialLayer.painter={ [weak self] ctx in guard let self else{return};LookMaterial.paint(ctx,outline,self.theme);LookColour.paintRim(ctx,[outline],self.theme,top:0,bottom:height,unit:unit) };materialLayer.setNeedsDisplay()
      brand.layer.displayIfNeeded()
      ribs.layer.displayIfNeeded()
      bodyEffectLayer.frame = shell.bounds
      finishFX.configure(theme:theme,outline:outline,size:shell.bounds.size,enabled:effects && !UIAccessibility.isReduceMotionEnabled,scale:contentScaleFactor)
      bodyEffectLayer.mask = FinishEffectLayer.shellMask(outline: outline, size: shell.bounds.size, scale: contentScaleFactor)
      pressLight.mask = FinishEffectLayer.shellMask(outline: outline, size: shell.bounds.size, scale: contentScaleFactor)
    }

    updatePointer()
  }
}
