import UIKit

final class DrawingBoard: UIView {
  var strokes = [[String: Any]]() { didSet { setNeedsDisplay() } }
  var editable = false, color = "#292d37"
  var onStroke: (([[Double]], String) -> Void)?
  private var local = [CGPoint](), pending = [[Double]](), last: CGPoint?
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = UIColor(red: 0.96, green: 0.92, blue: 0.84, alpha: 1)
    layer.cornerRadius = 12
    clipsToBounds = true
    isMultipleTouchEnabled = false
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    for stroke in strokes {
      guard let points = stroke["points"] as? [[Double]], !points.isEmpty else { continue }
      let c = UIColor.hex(stroke["color"] as? String ?? "#292d37")
      ctx.setStrokeColor(c.cgColor)
      ctx.setLineWidth((stroke["width"] as? Double ?? 4) * bounds.width / 700)
      ctx.beginPath()
      for (i, p) in points.enumerated() where p.count == 2 {
        let pos = CGPoint(x: p[0] * bounds.width, y: p[1] * bounds.height)
        if i == 0 { ctx.move(to: pos) } else { ctx.addLine(to: pos) }
      }
      ctx.strokePath()
    }
    if local.count > 1 {
      ctx.setStrokeColor(UIColor.hex(color).cgColor)
      ctx.setLineWidth(4 * bounds.width / 700)
      ctx.beginPath()
      ctx.addLines(between: local)
      ctx.strokePath()
    }
  }
  private func point(_ t: UITouch) -> CGPoint {
    let p = t.location(in: self)
    return CGPoint(x: max(0, min(bounds.width, p.x)), y: max(0, min(bounds.height, p.y)))
  }
  private func normalized(_ p: CGPoint) -> [Double] {
    [p.x / max(1, bounds.width), p.y / max(1, bounds.height)]
  }
  private func flush() {
    guard !pending.isEmpty else { return }
    onStroke?(pending, color)
    pending = []
  }
  override func touchesBegan(_ list: Set<UITouch>, with event: UIEvent?) {
    guard editable, let t = list.first else { return }
    let p = point(t)
    local = [p]
    last = p
    pending = [normalized(p)]
    setNeedsDisplay()
  }
  override func touchesMoved(_ list: Set<UITouch>, with event: UIEvent?) {
    guard editable, let t = list.first else { return }
    let p = point(t)
    if pending.isEmpty, let last { pending = [normalized(last)] }
    pending.append(normalized(p))
    local.append(p)
    last = p
    if pending.count >= 10 { flush() }
    setNeedsDisplay()
  }
  override func touchesEnded(_ list: Set<UITouch>, with event: UIEvent?) {
    flush()
    local = []
    last = nil
    setNeedsDisplay()
  }
  override func touchesCancelled(_ list: Set<UITouch>, with event: UIEvent?) {
    touchesEnded(list, with: event)
  }
}
extension UIColor {
  static func hex(_ value: String) -> UIColor {
    // #rrggbb, or #rrggbbaa with the alpha last, as the shared catalogue writes it.
    let s = value.replacingOccurrences(of: "#", with: "")
    let n = UInt32(s, radix: 16) ?? 0, rgb = s.count == 8 ? n >> 8 : n
    return UIColor(
      red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: s.count == 8 ? CGFloat(n & 255) / 255 : 1)
  }
}
