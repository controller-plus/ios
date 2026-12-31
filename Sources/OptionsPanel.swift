import UIKit

/// A tile that shows a setting and its current value; tapping changes it.
final class SettingTile: UIControl {
  private let name = UILabel(), value = UILabel(), body = PlasticWell()
  var read: () -> String
  private let change: () -> Void
  init(_ title: String, read: @escaping () -> String, change: @escaping () -> Void) {
    self.read = read
    self.change = change
    super.init(frame: .zero)
    body.isUserInteractionEnabled = false
    body.layer.cornerRadius = 16
    name.text = title.shownUppercased
    name.font = Theme.pixel(10)
    name.textColor = Theme.lcdDim
    value.font = Theme.rounded(16, .bold)
    value.textColor = Theme.cream
    value.adjustsFontSizeToFitWidth = true
    value.minimumScaleFactor = 0.7
    for v in [body, name, value] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
    isAccessibilityElement = true
    accessibilityTraits = .button
    addAction(UIAction { [weak self] _ in Theme.tap(); self?.change(); self?.refresh() }, for: .touchUpInside)
    refresh()
  }
  required init?(coder: NSCoder) { fatalError() }
  func refresh() {
    value.text = read()
    accessibilityLabel = (name.text?.spokenCapitalized ?? "") + ": " + (value.text ?? "")
  }
  override var isHighlighted: Bool { didSet { transform = isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity } }
  override func layoutSubviews() {
    super.layoutSubviews()
    body.frame = bounds
    name.frame = CGRect(x: 12, y: 7, width: bounds.width - 24, height: 13)
    value.frame = CGRect(x: 12, y: 21, width: bounds.width - 24, height: max(18, bounds.height - 26))
  }
}

/// The controller's options as a hardware panel: skins up top, settings as tiles, actions below.
@MainActor final class OptionsPanel: UIViewController {
  struct SkinChoice { let id: String; let name: String; let image: String; let locked: Bool }
  struct Action { let title: String; let style: KeyButton.Style; let run: () -> Void }
  var skins: [SkinChoice] = []
  var currentSkin: () -> String = { "classic" }
  var chooseSkin: (String) -> Void = { _ in }
  var tiles: [SettingTile] = []
  var actions: [Action] = []
  private let card = PlasticWell(), header = LCDView(), strip = UIScrollView()
  private var skinCards: [(String, UIView)] = []
  private var keys: [KeyButton] = []
  private lazy var close = KeyButton("", symbol: "arrow.uturn.backward", style: .dark) { [weak self] in self?.dismiss(animated: true) }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { Orientation.mask(for: traitCollection) }
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .clear
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    blur.frame = view.bounds
    blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    blur.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(closeTapped)))
    view.addSubview(blur)
    card.layer.cornerRadius = 30
    card.backgroundColor = UIColor.hex("#26252b")
    view.addSubview(card)
    header.text = tr("YOUR CONTROLLER")
    header.font = Theme.pixel(13)
    close.accessibilityLabel = tr("Close options")
    strip.showsHorizontalScrollIndicator = false
    strip.alwaysBounceHorizontal = true
    for v in [header, close, strip] as [UIView] { card.addSubview(v) }
    for skin in skins {
      let tile = UIControl()
      let image = UIImageView(image: UIImage(named: skin.image))
      image.contentMode = .scaleAspectFit
      image.isUserInteractionEnabled = false
      let name = UILabel()
      name.text = skin.name.shownUppercased
      name.font = Theme.pixel(9)
      name.textColor = Theme.cream
      name.textAlignment = .center
      tile.addSubview(image)
      tile.addSubview(name)
      if skin.locked {
        let badge = UILabel()
        badge.text = "PRO"
        badge.font = Theme.pixel(9, bold: true)
        badge.textColor = UIColor.hex("#3a2a05")
        badge.backgroundColor = Theme.yellow
        badge.textAlignment = .center
        badge.layer.cornerRadius = 6
        badge.clipsToBounds = true
        badge.tag = 3
        tile.addSubview(badge)
      }
      image.tag = 1
      name.tag = 2
      tile.layer.cornerRadius = 16
      tile.layer.borderWidth = 2
      tile.backgroundColor = Theme.well
      tile.isAccessibilityElement = true
      tile.accessibilityLabel = skin.name + (skin.locked ? ", Pro" : "")
      tile.accessibilityTraits = .button
      tile.addAction(UIAction { [weak self] _ in Theme.tap(); self?.chooseSkin(skin.id); self?.markSkin() }, for: .touchUpInside)
      strip.addSubview(tile)
      skinCards.append((skin.id, tile))
    }
    tiles.forEach { card.addSubview($0) }
    for a in actions {
      let key = KeyButton(a.title, style: a.style) { [weak self] in self?.dismiss(animated: true) { a.run() } }
      keys.append(key)
      card.addSubview(key)
    }
    markSkin()
  }
  @objc private func closeTapped() { dismiss(animated: true) }
  private func markSkin() {
    let current = currentSkin()
    for (id, tile) in skinCards {
      tile.layer.borderColor = (id == current ? Theme.lcdText : UIColor.white.withAlphaComponent(0.06)).cgColor
      tile.layer.shadowColor = Theme.lcdText.cgColor
      tile.layer.shadowOpacity = id == current ? 0.6 : 0
      tile.layer.shadowRadius = 8
      tile.layer.shadowOffset = .zero
    }
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let safe = view.safeAreaInsets, b = view.bounds
    let width = min(b.width - safe.left - safe.right - 24, 760)
    let height = min(b.height - safe.top - safe.bottom - 12, 420)
    card.frame = CGRect(x: (b.width - width) / 2, y: (b.height - height) / 2 + (safe.top - safe.bottom) / 2, width: width, height: height)
    let pad: CGFloat = 16, inner = width - pad * 2
    close.frame = CGRect(x: width - pad - 50, y: pad, width: 50, height: 40)
    header.frame = CGRect(x: pad, y: pad + 3, width: inner - 62, height: 32)
    let stripY = header.frame.maxY + 10, cardWidth: CGFloat = 124, stripHeight = min(104, height * 0.25)
    strip.frame = CGRect(x: pad, y: stripY, width: inner, height: stripHeight)
    for (i, entry) in skinCards.enumerated() {
      let tile = entry.1
      tile.frame = CGRect(x: CGFloat(i) * (cardWidth + 10), y: 2, width: cardWidth, height: stripHeight - 4)
      tile.viewWithTag(1)?.frame = CGRect(x: 8, y: 6, width: cardWidth - 16, height: tile.bounds.height - 30)
      tile.viewWithTag(2)?.frame = CGRect(x: 4, y: tile.bounds.height - 22, width: cardWidth - 8, height: 16)
      tile.viewWithTag(3)?.frame = CGRect(x: cardWidth - 42, y: 6, width: 36, height: 16)
    }
    strip.contentSize = CGSize(width: CGFloat(skinCards.count) * (cardWidth + 10) - 10, height: stripHeight)
    let keysHeight: CGFloat = 44, keysY = height - pad - keysHeight
    let tileTop = strip.frame.maxY + 12, tileBottom = keysY - 12
    let columns = max(1, min(tiles.count, tiles.count > 10 && inner > 640 ? 6 : inner > 640 ? 5 : inner > 480 ? 4 : 3)), rows = max(1, Int(ceil(Double(tiles.count) / Double(columns))))
    let gap: CGFloat = 10
    let tileWidth = (inner - CGFloat(columns - 1) * gap) / CGFloat(columns)
    let tileHeight = max(46, min(62, (tileBottom - tileTop - CGFloat(rows - 1) * gap) / CGFloat(rows)))
    for (i, tile) in tiles.enumerated() {
      tile.frame = CGRect(x: pad + CGFloat(i % columns) * (tileWidth + gap), y: tileTop + CGFloat(i / columns) * (tileHeight + gap), width: tileWidth, height: tileHeight)
    }
    let keyGap: CGFloat = 10
    let keyWidth = (inner - CGFloat(max(0, keys.count - 1)) * keyGap) / CGFloat(max(1, keys.count))
    for (i, key) in keys.enumerated() {
      key.frame = CGRect(x: pad + CGFloat(i) * (keyWidth + keyGap), y: keysY, width: keyWidth, height: keysHeight)
      key.title.font = Theme.pixel(min(12, keyWidth / 11), bold: true)
    }
  }
}
