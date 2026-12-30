import UIKit

/// The Controller+ look: molded plastic, dark wells, a green dot-matrix LCD and the face-button
/// colours. Shared by the pad overlays, the pairing bay, the scanner and the options panel.
enum Theme {
  static let ink = UIColor.hex("#17171d")
  static let well = UIColor.hex("#232228")
  static let cream = UIColor.hex("#f0e7d6")
  static let lcd = UIColor.hex("#1f2b1d")
  static let lcdText = UIColor.hex("#c7e39b")
  static let lcdDim = UIColor.hex("#7f9a62")
  static let red = UIColor.hex("#d33a3a")
  static let yellow = UIColor.hex("#efb31d")
  static let green = UIColor.hex("#2e9a52")
  static let blue = UIColor.hex("#2458c4")

  /// Silkscreen (OFL) when bundled and it has the language's letters, else a monospaced system
  /// font of the same size (its fallback covers every script). Its small i takes a dot only in
  /// languages whose capital of i is İ.
  static func pixel(_ size: CGFloat, bold: Bool = false) -> UIFont {
    guard L10n.pixelFaceFits, let face = UIFont(name: bold ? "Silkscreen-Bold" : "Silkscreen-Regular", size: size) else {
      return .monospacedSystemFont(ofSize: size, weight: bold ? .heavy : .semibold)
    }
    return face
  }
  /// SF Rounded for readable text.
  static func rounded(_ size: CGFloat, _ weight: UIFont.Weight = .semibold) -> UIFont {
    let base = UIFont.systemFont(ofSize: size, weight: weight)
    guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
    return UIFont(descriptor: descriptor, size: size)
  }
  static var hapticsOn: Bool { PressFeedback.haptics > 0 }
  static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light, _ intensity: CGFloat = 0.6) {
    if hapticsOn { UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity) }
  }
  static func success() { if hapticsOn { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
  static func warning() { if hapticsOn { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
}

/// A key's printed word. English keeps each key's own fit; a translation, often longer, may
/// shrink further and take a second line, so it is never cut short.
final class KeyCapLabel: UILabel {
  override init(frame: CGRect) {
    super.init(frame: frame)
    if !L10n.isEnglish { numberOfLines = 2; lineBreakMode = .byTruncatingTail; allowsDefaultTighteningForTruncation = true }
  }
  required init?(coder: NSCoder) { fatalError() }
  override var adjustsFontSizeToFitWidth: Bool {
    get { super.adjustsFontSizeToFitWidth }
    set { super.adjustsFontSizeToFitWidth = newValue || !L10n.isEnglish }
  }
  override var minimumScaleFactor: CGFloat {
    get { super.minimumScaleFactor }
    set { super.minimumScaleFactor = L10n.isEnglish ? newValue : min(newValue, 0.45) }
  }
}

/// A chunky plastic key that travels down when pressed.
final class KeyButton: UIControl {
  var hapticsOnPress = true
  var titleInset: CGFloat = 10 { didSet { setNeedsLayout() } }
  /// Opt-in: the title's measured ink is shrunk evenly from the font set before this is turned on
  /// (never enlarged) until it sits inside `titleSafeArea`, centred, on one line.
  var fitsTitleInk = false { didSet {
    inkFont = fitsTitleInk ? title.font : nil; inkFitted = nil
    if fitsTitleInk { title.numberOfLines = 1 }
    setNeedsLayout()
  } }
  private var inkFont: UIFont?
  private var inkFitted: (text: String, size: CGSize, font: UIFont, offset: CGPoint)?
  private(set) var touchAt: Double?
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    touchAt = touch.timestamp*1000; return super.beginTracking(touch,with:event)
  }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    touchAt = touch.map { $0.timestamp*1000 } ?? event.map { $0.timestamp*1000 }
    super.endTracking(touch,with:event)
  }
  override func cancelTracking(with event: UIEvent?) {
    touchAt = event.map { $0.timestamp*1000 }; super.cancelTracking(with:event)
  }
  override func accessibilityActivate() -> Bool {
    touchAt = ProcessInfo.processInfo.systemUptime*1000; return super.accessibilityActivate()
  }
  enum Style { case plastic, red, dark, yellow, magenta, teal, green }
  let title = KeyCapLabel(), icon = UIImageView()
  private let face = CAGradientLayer(), lip = CALayer(), shine = CAGradientLayer()
  private let remoteRim = CAShapeLayer()
  private let remoteBorder = CAShapeLayer(), remoteHeldLine = CAShapeLayer()
  /// The Remote uses the public browser's 44-point pill and two-point collar.
  var remoteFace = false { didSet { updateColors(); setNeedsLayout() } }
  private let style: Style
  private var handler: () -> Void
  var travel: CGFloat = 3 { didSet { setNeedsLayout() } }
  /// Drawn larger on a bigger screen (the scanner on a tablet): its corners, shine, shadow and
  /// icon grow by this factor with its frame. The owner scales its type, `travel` and
  /// `titleInset` to match. 1 on phones.
  var scale: CGFloat = 1 { didSet { guard oldValue != scale else { return }; layer.shadowRadius = 6 * scale; inkFitted = nil; setNeedsLayout() } }
  /// A live indicator is independent of a momentary press.
  var latched = false { didSet { updateColors(); if remoteFace { setNeedsLayout() } } }
  /// The Remote's way out of a room whose game is gone: the key is red while it reads DISCONNECT.
  var leaves = false { didSet { updateColors(); if remoteFace { setNeedsLayout() } } }
  /// The Remote's SCAN QR before a game: lime, as SELECT is on the other controllers.
  var scans = false { didSet { updateColors(); if remoteFace { setNeedsLayout() } } }
  init(_ text: String, symbol: String? = nil, style: Style = .plastic, action: @escaping () -> Void) {
    self.style = style
    self.handler = action
    super.init(frame: .zero)
    layer.addSublayer(remoteRim)
    updateColors()
    shine.colors = [UIColor.white.withAlphaComponent(0.42).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
    shine.endPoint = CGPoint(x: 0.5, y: 0.55)
    layer.addSublayer(lip)
    layer.addSublayer(face)
    layer.addSublayer(remoteBorder)
    remoteHeldLine.isHidden = true
    layer.addSublayer(remoteHeldLine)
    face.addSublayer(shine)
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.35
    layer.shadowRadius = 6
    layer.shadowOffset = CGSize(width: 0, height: 5)
    title.text = text
    title.textAlignment = .center
    title.font = Theme.pixel(15, bold: true)
    title.adjustsFontSizeToFitWidth = true
    title.minimumScaleFactor = 0.6
    icon.contentMode = .scaleAspectFit
    if let symbol { icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .bold)) }
    for v in [icon, title] { v.isUserInteractionEnabled = false; addSubview(v) }
    accessibilityLabel = text.isEmpty ? symbol : text.spokenCapitalized
    accessibilityTraits = .button
    isAccessibilityElement = true
    addAction(UIAction { [weak self] _ in self?.handler() }, for: .touchUpInside)
  }
  private func updateColors() {
    let (top, bottom, edge, ink): (UIColor, UIColor, UIColor, UIColor) = {
      if remoteFace {
        return latched ? (.hex("#edd18b"),.hex("#bd9449"),.hex("#7b623c"),.hex("#203323"))
          : leaves ? (.hex("#bd5065"),.hex("#8e3048"),.hex("#5e1f31"),.hex("#fff7ef"))
          : scans ? (.hex("#c8f08c"),.hex("#7fc046"),.hex("#3f6b22"),.hex("#1d3a0b"))
          : (.hex("#68636d"),.hex("#39353f"),.hex("#34313b"),.hex("#f2ece1"))
      }
      if latched { return (.hex("#e8ce85"), .hex("#b99a50"), .hex("#76602f"), .hex("#302716")) }
      switch style {
      case .red: return (.hex("#ea5a50"), .hex("#b72b2b"), .hex("#7d1a1d"), .white)
      case .green: return (.hex("#bce999"), .hex("#87bf66"), .hex("#467142"), .hex("#192c1b"))
      // The one key that goes on: the green of the accept key.
      case .magenta: return (.hex("#4fc07c"), .hex("#1f8f4d"), .hex("#125c30"), .white)
      // WEBSITE / APP's own colour; no other key uses it.
      case .teal: return (.hex("#5fd6e4"), .hex("#18b4c8"), .hex("#0d7d8b"), .white)
      case .yellow: return (.hex("#ffd35a"), .hex("#e4a514"), .hex("#9a6b05"), .hex("#3a2a05"))
      case .dark: return (.hex("#45444c"), .hex("#2a2930"), .hex("#121116"), Theme.cream)
      case .plastic: return (.hex("#efece4"), .hex("#c9c5bb"), .hex("#8f8b82"), .hex("#2c2b31"))
      }
    }()
    lip.backgroundColor = edge.cgColor
    face.colors = [top.cgColor, bottom.cgColor]
    title.textColor = ink
    icon.tintColor = ink
    if latched { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
  }
  required init?(coder: NSCoder) { fatalError() }
  override var isHighlighted: Bool {
    didSet {
      guard oldValue != isHighlighted else { return }
      if isHighlighted && hapticsOnPress { Theme.tap(style == .red ? .medium : .light, 0.7) }
      setNeedsLayout()
    }
  }
  override var isEnabled: Bool { didSet {
    alpha = isEnabled ? 1 : 0.45
    if isEnabled { accessibilityTraits.remove(.notEnabled) }
    else { accessibilityTraits.insert(.notEnabled) }
  } }
  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let down = isHighlighted ? travel : 0
    if remoteFace {
      let radius = bounds.height/2
      remoteRim.isHidden = false; remoteRim.frame = bounds
      remoteRim.path = UIBezierPath(roundedRect:bounds.offsetBy(dx:0,dy:down),cornerRadius:radius).cgPath
      remoteRim.fillColor = UIColor.clear.cgColor
      remoteRim.strokeColor = UIColor.hex("#a49e9c").cgColor; remoteRim.lineWidth = 4
      lip.frame = bounds.offsetBy(dx:0,dy:down+(isHighlighted ? 1 : 3)); lip.cornerRadius = radius
      lip.backgroundColor = UIColor.hex("#2d2932").cgColor
      face.frame = bounds.offsetBy(dx:0,dy:down); face.cornerRadius = radius
      remoteBorder.frame = bounds
      remoteBorder.path = UIBezierPath(roundedRect:face.frame.insetBy(dx:0.5,dy:0.5),cornerRadius:radius-0.5).cgPath
      remoteBorder.fillColor = UIColor.clear.cgColor; remoteBorder.lineWidth = 1
      remoteBorder.strokeColor = UIColor.hex(latched ? "#7b623c" : leaves ? "#5e1f31" : scans ? "#3f6b22" : "#34313b").cgColor
      // Held, the key lights like every other control (see `Kit.heldLight`): a brighter face,
      // a bright rim inside its edge and a hairline behind the rim.
      let top = UIColor.hex(latched ? "#edd18b" : leaves ? "#bd5065" : scans ? "#c8f08c" : "#68636d"), bottom = UIColor.hex(latched ? "#bd9449" : leaves ? "#8e3048" : scans ? "#7fc046" : "#39353f")
      let tones = Kit.heldTones(top.mix(bottom, 0.5)), bands = Kit.heldBands(bounds.height, pale: tones.pale)
      face.colors = isHighlighted ? [Kit.screened(top, tones.glow).cgColor, Kit.screened(bottom, tones.glow).cgColor] : [top.cgColor, bottom.cgColor]
      if isHighlighted {
        remoteBorder.path = UIBezierPath(roundedRect:face.frame.insetBy(dx:bands.rim/2,dy:bands.rim/2),cornerRadius:radius-bands.rim/2).cgPath
        remoteBorder.lineWidth = bands.rim; remoteBorder.strokeColor = tones.rim.cgColor
        let inset = bands.rim+bands.line/2
        remoteHeldLine.frame = bounds; remoteHeldLine.fillColor = UIColor.clear.cgColor
        remoteHeldLine.path = UIBezierPath(roundedRect:face.frame.insetBy(dx:inset,dy:inset),cornerRadius:max(0,radius-inset)).cgPath
        remoteHeldLine.lineWidth = bands.line; remoteHeldLine.strokeColor = tones.line.cgColor
      }
      remoteHeldLine.isHidden = !isHighlighted
      shine.colors = [UIColor.white.withAlphaComponent(0.23).cgColor,UIColor.clear.cgColor]
      shine.locations = [0,1]; shine.startPoint = .zero; shine.endPoint = CGPoint(x:0,y:2/max(1,bounds.height-2))
      shine.frame = face.bounds.insetBy(dx:1,dy:1); shine.cornerRadius = max(0,radius-1)
      layer.shadowOpacity = 0
      title.frame = face.frame.insetBy(dx:2,dy:1)
      CATransaction.commit(); return
    }
    remoteRim.isHidden = true
    let radius = min(bounds.height * 0.42, bounds.width * 0.42, 22 * scale)
    lip.frame = CGRect(x: 0, y: travel, width: bounds.width, height: bounds.height - travel)
    lip.cornerRadius = radius
    face.frame = CGRect(x: 0, y: down, width: bounds.width, height: bounds.height - travel)
    face.cornerRadius = radius
    shine.frame = face.bounds.insetBy(dx: 2 * scale, dy: 2 * scale)
    shine.cornerRadius = radius - 2 * scale
    layer.shadowOffset = CGSize(width: 0, height: (isHighlighted ? 2 : 5) * scale)
    let body = face.frame
    let hasIcon = icon.image != nil, hasTitle = !(title.text ?? "").isEmpty
    let iconSize = min(body.height * 0.48, 26 * scale)
    if hasIcon && hasTitle {
      let titleWidth = min(title.intrinsicContentSize.width, body.width - iconSize - 26 * scale)
      let total = iconSize + 8 * scale + titleWidth
      icon.frame = CGRect(x: body.midX - total / 2, y: body.midY - iconSize / 2, width: iconSize, height: iconSize)
      title.frame = CGRect(x: icon.frame.maxX + 8 * scale, y: body.minY, width: titleWidth, height: body.height)
    } else if hasIcon {
      icon.frame = CGRect(x: body.midX - iconSize / 2, y: body.midY - iconSize / 2, width: iconSize, height: iconSize)
    } else if let base = inkFont {
      // Measured once per text and size, not per press: the press only moves the face.
      let text = title.text ?? "", safe = Self.titleSafeArea(face: body, radius: radius, inset: titleInset, scale: scale)
      if inkFitted == nil || inkFitted!.text != text || inkFitted!.size != body.size {
        let ink = Paint.ink(text, font: base), k = Paint.inkScale(ink.box.size, inside: safe.size)
        let font = base.withSize(base.pointSize * k)
        // Where UIKit centres a single line, against where the ink's own centre is.
        let offset = CGPoint(x: (ink.box.midX - ink.advance / 2) * k, y: font.ascender - font.lineHeight / 2 + Paint.letterMidY(text, font: base, ink: ink.box) * k)
        inkFitted = (text, body.size, font, offset)
      }
      let fitted = inkFitted!
      title.font = fitted.font
      title.frame = CGRect(x: body.minX + 2 * scale, y: body.minY, width: body.width - 4 * scale, height: body.height)
        .offsetBy(dx: safe.midX - body.midX - fitted.offset.x, dy: safe.midY - body.midY - fitted.offset.y)
    } else {
      title.frame = body.insetBy(dx: titleInset, dy: 0)
    }
    CATransaction.commit()
  }
  /// The content area an ink-fitted title keeps to on a face: clear of the round ends (more than
  /// half the corner radius at each end, plus a little more on wider keys, never less than the
  /// key's own inset) and 42% of the face's height, centred. `scale` is the key's (`KeyButton.scale`).
  static func titleSafeArea(face: CGRect, radius: CGFloat, inset: CGFloat, scale: CGFloat = 1) -> CGRect {
    let side = min(face.width * 0.3, max(inset + 4 * scale, radius * 0.6 + face.width * 0.04))
    let height = face.height * 0.42
    return CGRect(x: face.minX + side, y: face.midY - height / 2, width: max(1, face.width - 2 * side), height: height)
  }
}

/// A green dot-matrix screen with scanlines. Long text scrolls like a marquee.
final class LCDView: UIView {
  let label = UILabel()
  private let clip = UIView(), lines = CAReplicatorLayer(), line = CALayer(), glow = CALayer()
  private var marquee = false
  var font = Theme.pixel(13) { didSet { label.font = font; setNeedsLayout() } }
  var text: String = "" { didSet { if oldValue != text { label.text = text; restart() } } }
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = Theme.lcd
    layer.cornerRadius = 8
    layer.borderWidth = 2
    layer.borderColor = UIColor.black.withAlphaComponent(0.55).cgColor
    clip.clipsToBounds = true
    addSubview(clip)
    label.font = font
    label.textColor = Theme.lcdText
    label.shadowColor = Theme.lcdText.withAlphaComponent(0.55)
    label.shadowOffset = .zero
    label.layer.shadowColor = Theme.lcdText.cgColor
    label.layer.shadowRadius = 4
    label.layer.shadowOpacity = 0.55
    label.layer.shadowOffset = .zero
    clip.addSubview(label)
    line.backgroundColor = UIColor.black.withAlphaComponent(0.18).cgColor
    lines.addSublayer(line)
    lines.instanceTransform = CATransform3DMakeTranslation(0, 3, 0)
    layer.addSublayer(lines)
    glow.backgroundColor = UIColor.white.withAlphaComponent(0.04).cgColor
    layer.addSublayer(glow)
    isUserInteractionEnabled = false
    isAccessibilityElement = true
    accessibilityTraits = .staticText
  }
  required init?(coder: NSCoder) { fatalError() }
  override var accessibilityLabel: String? { get { text.spokenCapitalized } set {} }
  override func layoutSubviews() {
    super.layoutSubviews()
    clip.frame = bounds.insetBy(dx: 8, dy: 2)
    line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
    lines.instanceCount = Int(bounds.height / 3) + 1
    lines.frame = bounds
    glow.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height / 2)
    restart()
  }
  private func restart() {
    label.layer.removeAllAnimations()
    label.sizeToFit()
    let width = label.bounds.width, room = clip.bounds.width
    marquee = width > room
    label.frame = CGRect(x: marquee ? 0 : (room - width) / 2, y: 0, width: width, height: clip.bounds.height)
    guard marquee, !UIAccessibility.isReduceMotionEnabled else { return }
    let gap: CGFloat = 40
    let run = CABasicAnimation(keyPath: "position.x")
    run.fromValue = room + width / 2
    run.toValue = -width / 2 - gap
    run.duration = Double(width + room + gap) / 46
    run.repeatCount = .infinity
    label.layer.keep(run, forKey: "marquee")
  }
  /// A quick bright pulse, used for connect and errors.
  func flash() {
    let pulse = CABasicAnimation(keyPath: "shadowRadius")
    pulse.fromValue = 14
    pulse.toValue = 4
    pulse.duration = 0.6
    label.layer.add(pulse, forKey: "flash")
  }
}

/// A recessed dark-plastic panel with an inner shadow and a soft top highlight.
class PlasticWell: UIView {
  private let inner = CAShapeLayer(), rim = CAGradientLayer()
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = Theme.well
    layer.cornerRadius = 22
    layer.borderWidth = 1
    layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
    inner.fillRule = .evenOdd
    inner.shadowColor = UIColor.black.cgColor
    inner.shadowOpacity = 0.75
    inner.shadowRadius = 7
    inner.shadowOffset = CGSize(width: 0, height: 3)
    layer.addSublayer(inner)
    rim.colors = [UIColor.white.withAlphaComponent(0.07).cgColor, UIColor.clear.cgColor]
    rim.endPoint = CGPoint(x: 0.5, y: 0.25)
    layer.addSublayer(rim)
    clipsToBounds = true
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let path = UIBezierPath(rect: bounds.insetBy(dx: -30, dy: -30))
    path.append(UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius))
    inner.path = path.cgPath
    inner.frame = bounds
    rim.frame = bounds
    rim.cornerRadius = layer.cornerRadius
  }
}
