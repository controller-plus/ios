import UIKit

/// Soft colour blobs drifting behind a page: the Pro page's and the guide's aurora.
final class AuroraLayer: CALayer {
  private static let colors = ["#7c4dff", "#ff2e88", "#00d4ff", "#ffb300"]
  private var placedSize = CGSize.zero

  override init() {
    super.init()
    for hex in Self.colors {
      let blob = CAGradientLayer()
      blob.type = .radial
      blob.colors = [UIColor.hex(hex).withAlphaComponent(0.55).cgColor, UIColor.hex(hex).withAlphaComponent(0).cgColor]
      blob.startPoint = CGPoint(x: 0.5, y: 0.5)
      blob.endPoint = CGPoint(x: 1, y: 1)
      addSublayer(blob)
    }
  }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError() }

  /// Places the blobs for these bounds and, unless motion is reduced, sets them drifting.
  func place(in b: CGRect, moving: Bool) {
    frame = b
    guard b.size != placedSize else { return }
    placedSize = b.size
    let size = max(b.width, b.height) * 0.75
    for (i, blob) in (sublayers ?? []).enumerated() {
      let start = CGPoint(x: b.width * [0.15, 0.85, 0.7, 0.3][i % 4], y: b.height * [0.2, 0.25, 0.85, 0.8][i % 4])
      blob.bounds = CGRect(x: 0, y: 0, width: size, height: size)
      blob.position = start
      blob.removeAnimation(forKey: "drift")
      guard moving else { continue }
      let drift = CABasicAnimation(keyPath: "position")
      drift.toValue = NSValue(cgPoint: CGPoint(x: b.width - start.x * 0.6, y: b.height - start.y * 0.7))
      drift.duration = [9, 11, 13, 10][i % 4]
      drift.autoreverses = true
      drift.repeatCount = .infinity
      drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      blob.keep(drift, forKey: "drift")
    }
  }
}

/// The gold pill used for the main action on the Pro page and in the guide: a gradient that
/// sinks a little under the thumb.
final class GoldButton: UIButton {
  private let fill = CAGradientLayer()
  override init(frame: CGRect) {
    super.init(frame: frame)
    fill.colors = [UIColor.hex("#ffe36e").cgColor, UIColor.hex("#ffb300").cgColor]
    fill.startPoint = CGPoint(x: 0.5, y: 0)
    fill.endPoint = CGPoint(x: 0.5, y: 1)
    layer.insertSublayer(fill, at: 0)
    setTitleColor(.hex("#3a2400"), for: .normal)
    titleLabel?.font = Theme.rounded(17, .black)
    layer.shadowColor = UIColor.hex("#ffb300").cgColor
    layer.shadowOpacity = 0.45
    layer.shadowRadius = 14
    layer.shadowOffset = CGSize(width: 0, height: 6)
    addTarget(self, action: #selector(down), for: .touchDown)
    addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside, .touchCancel])
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    fill.frame = bounds
    fill.cornerRadius = bounds.height / 2
  }
  @objc private func down() { UIView.animate(withDuration: 0.08) { self.transform = CGAffineTransform(scaleX: 0.95, y: 0.95) } }
  @objc private func up() { UIView.animate(withDuration: 0.12) { self.transform = .identity } }
}
