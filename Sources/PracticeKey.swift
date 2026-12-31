import UIKit

/// The three homes use the same orange rubber and the same pixel stamp. On the gamepad it is a
/// game cartridge in the shell's top edge, between L and R: the middle keeps its own keys.
final class PracticeKey: UIControl {
  enum Place { case pad, dash, remote }
  private let place: Place
  private var unit: CGFloat = 1, cap = CGRect.zero
  private var theme = PadTheme.classic
  private var ring: CAShapeLayer?
  var open: (() -> Void)? {
    didSet {
      guard (open == nil) != (oldValue == nil) else { return }
      isHidden = open == nil
      visibilityChanged?()
      showRing()
    }
  }
  var visibilityChanged: (() -> Void)?
  override var isHighlighted: Bool { didSet { setNeedsDisplay() } }
  private static let orange = UIColor.hex("#e9893a"), ink = UIColor.hex("#3b1f10")
  // Square dots leave the screen, cross and face buttons legible at the smallest zoom.
  private static let stamp: [UInt16] = [
    0b0111111111111110, 0b1111111111111111,
    0b1111100000011111, 0b1111100000011111,
    0b1101100000011101, 0b1000100000010111,
    0b1101100000011111, 0b1111100000011111,
    0b1111111111111111, 0b0111111111111110
  ]

  init(_ place: Place) {
    self.place = place
    super.init(frame: .zero)
    isOpaque = false
    isHidden = true
    layer.zPosition = place == .pad ? -1 : 4  // the cartridge's foot stands behind the shell
    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityIdentifier = "practice"
    accessibilityLabel = tr("Practice")
    accessibilityHint = tr("Small games on this phone")
    addAction(UIAction { [weak self] _ in PressFeedback.press(self?.place == .dash ? .shoulder : .small) }, for: .touchDown)
    addAction(UIAction { [weak self] _ in self?.open?() }, for: .touchUpInside)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func accessibilityActivate() -> Bool {
    guard let open else { return false }
    PressFeedback.press(place == .dash ? .shoulder : .small)
    open()
    return true
  }

  func place(in rect: CGRect, scale: CGFloat, theme: PadTheme) {
    self.theme = theme
    unit = scale
    let padding: CGFloat = place == .remote ? 2 : 8
    frame = rect.insetBy(dx: -padding * unit, dy: -padding * unit)
    cap = CGRect(x: padding, y: padding, width: rect.width / unit, height: rect.height / unit)
    setNeedsDisplay()
    showRing()
  }

  private var radius: CGFloat { place == .dash ? 15 : cap.height / 2 }
  /// The cartridge's outline: two rounded shoulders on top, a straight foot in the slot.
  private func cartridge(_ r: CGRect, radius k: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX, y: r.maxY))
    p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: k)
    p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: k)
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    p.closeSubpath()
    return p
  }
  /// A finger comes from above the phone's edge: the whole strip above the shell is the key.
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    place == .pad ? bounds.inset(by: UIEdgeInsets(top: -24 * unit, left: -4 * unit, bottom: 0, right: -4 * unit)).contains(point) : super.point(inside: point, with: event)
  }
  private func showRing() {
    ring?.removeFromSuperlayer()
    ring = nil
    guard !isHidden, cap.width > 0 else { return }
    let path = place == .pad ? cartridge(cap.insetBy(dx: -3, dy: -3), radius: 13)
      : CGPath(roundedRect: cap.insetBy(dx: -3, dy: -3), cornerWidth: radius + 3, cornerHeight: radius + 3, transform: nil)
    let glow = Kit.scanRing(path, mapping: CGAffineTransform(scaleX: unit, y: unit), unit: unit,
                            glow: place == .remote ? 2 : 3.5, practice: true)
    layer.addSublayer(glow)
    ring = glow
  }

  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    Paint.begin(ctx)
    ctx.scaleBy(x: unit, y: unit)
    if place == .pad { return drawCartridge(ctx) }
    let path = CGPath(roundedRect: cap, cornerWidth: radius, cornerHeight: radius, transform: nil)
    Kit.rubber(ctx, path, base: Self.orange, down: isHighlighted)
    let down: CGFloat = isHighlighted ? 1 : 0
    let step = min(cap.width / 19, place == .dash ? 3 : 1.7)
    paintStamp(ctx, x: cap.midX - 8 * step, y: cap.midY - step * 5 + down - (place == .dash ? 9 : 6), step: step)
    let baseline = cap.midY + (place == .dash ? 19 : 10) + down
    let name = Paint.glyphs(tr("PRACTICE"), font: Paint.rounded(place == .dash ? 14 : 10, .heavy),
      center: CGPoint(x: cap.midX, y: baseline), tracking: 0.5, fit: cap.width - 14)
    ctx.addPath(name); ctx.setFillColor(Self.ink.cgColor); ctx.fillPath()
  }
  private func paintStamp(_ ctx: CGContext, x: CGFloat, y: CGFloat, step: CGFloat) {
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    ctx.setFillColor(Self.ink.cgColor)
    for (j, row) in Self.stamp.enumerated() {
      for i in 0..<16 where row & (1 << (15 - i)) != 0 {
        ctx.fill(CGRect(x: x + CGFloat(i) * step, y: y + CGFloat(j) * step, width: step, height: step))
      }
    }
    ctx.restoreGState()
  }
  /// The cartridge: grip ribs at both ends, the stamp and the name side by side in what shows above
  /// the shell. A press pushes it into its slot.
  private func drawCartridge(_ ctx: CGContext) {
    let r = cap.offsetBy(dx: 0, dy: isHighlighted ? 5 : 0), path = cartridge(r, radius: 10)
    let seen = cap.height - PadLayout.cartridgeFoot, midY = r.minY + seen / 2 + 0.5
    Kit.rubber(ctx, path, base: Self.orange, down: isHighlighted)
    for side in [CGFloat(1), -1] {
      for i in 0..<3 {
        let x = side > 0 ? r.minX + 9 + CGFloat(i) * 5 : r.maxX - 9 - CGFloat(i) * 5
        for (dx, color) in [(CGFloat(0), Self.ink.withAlphaComponent(0.34)), (1.5, UIColor.white.withAlphaComponent(0.28))] {
          ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(1.6); ctx.setLineCap(.round)
          ctx.move(to: CGPoint(x: x + dx, y: midY - seen * 0.24)); ctx.addLine(to: CGPoint(x: x + dx, y: midY + seen * 0.24)); ctx.strokePath()
        }
      }
    }
    let step: CGFloat = 1.8, stamp = step * 16, gap: CGFloat = 8, room = r.width - 58 - stamp - gap
    let name = Paint.glyphs(tr("PRACTICE"), font: Paint.rounded(14, .heavy), center: .zero, tracking: 0.5, fit: room), w = name.boundingBoxOfPath.width
    let left = r.midX - (stamp + gap + w) / 2
    paintStamp(ctx, x: left, y: midY - step * 5, step: step)
    var t = CGAffineTransform(translationX: left + stamp + gap + w / 2, y: midY)
    ctx.addPath(name.copy(using: &t)!); ctx.setFillColor(Self.ink.cgColor); ctx.fillPath()
  }
}

extension PadLayout {
  /// How much of the cartridge stands behind the shell.
  static let cartridgeFoot: CGFloat = 10
  /// The PRACTICE cartridge in the middle of the shell's top edge, clear of L and R (and of L2 and
  /// R2 where they stand above them).
  var cartridge: CGRect {
    let mid = size.width / 2, stacked = triggers && triggerStyle == .stacked
    let ends = [false, stacked].map { shoulderFlap(left: false, trigger: $0).innerX - shoulderFlap(left: true, trigger: $0).innerX }
    let width = min(172, (ends.min() ?? 0) - 24), top = max(10, topDip - 42)
    return CGRect(x: mid - width / 2, y: top, width: width, height: topDip + Self.cartridgeFoot - top)
  }
}
