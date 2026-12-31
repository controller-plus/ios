import Foundation
import Security
import UIKit

/// A computer this phone paired with. Its pairing key lives in the Keychain (this device only);
/// the rest is plain metadata for the list and the reconnect address.
struct RememberedComputer: Codable, Equatable {
  let id: String
  var name: String
  var os: String
  var host: String
  var port: Int
  var path: String
  var fingerprint: String
  var origin: String
  var lastUsed: Date
  /// The computer's address on the hosted relay, for playing from another network.
  var relayOrigin: String? = nil
  var relayID: String? = nil
  var keyPin: String? = nil
  /// The player allowed this computer's settings panel on this phone. Nil: remembered before
  /// the rule existed, when remembering was that approval. A new pairing starts at false.
  var settingsConsent: Bool? = nil
  var symbol: String {
    switch os.lowercased() {
    case "macos": return "apple.logo"
    case "windows": return "pc"
    default: return "desktopcomputer"
    }
  }
}

enum ComputerStore {
  private static let listKey = "remembered-computers", service = "Controller+.computers"
  private static func stored() -> [RememberedComputer] {
    guard let data = UserDefaults.standard.data(forKey: listKey),
      let list = try? JSONDecoder().decode([RememberedComputer].self, from: data)
    else { return [] }
    return list
  }
  static func all() -> [RememberedComputer] {
    stored().filter { secret(for: $0.id) != nil }.sorted { $0.lastUsed > $1.lastUsed }
  }
  static func save(_ computer: RememberedComputer, secret: String?) {
    var list = stored().filter { $0.id != computer.id }
    if let secret { write(computer.id, secret) }
    list.insert(computer, at: 0)
    if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: listKey) }
  }
  static func touch(_ id: String, relay: (origin: String, id: String)? = nil) {
    guard var c = all().first(where: { $0.id == id }) else { return }
    c.lastUsed = Date()
    if let relay { c.relayOrigin = relay.origin; c.relayID = relay.id }
    save(c, secret: nil)
  }
  /// Whether the player approved this remembered computer's settings panel (see `settingsConsent`).
  static func allowsSettings(_ id: String) -> Bool {
    guard let saved = stored().first(where: { $0.id == id }) else { return false }
    return saved.settingsConsent ?? true
  }
  /// The player's Allow on this phone; kept until the computer is forgotten.
  static func allowSettings(_ id: String) {
    guard var saved = stored().first(where: { $0.id == id }) else { return }
    saved.settingsConsent = true
    save(saved, secret: nil)
  }
  static func remove(_ id: String) {
    write(id, nil)
    let list = stored().filter { $0.id != id }
    if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: listKey) }
  }
  static func secret(for id: String) -> String? {
    let q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: id, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let d = result as? Data else { return nil }
    return String(data: d, encoding: .utf8)
  }
  private static func write(_ id: String, _ value: String?) {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: id]
    guard let value else { SecItemDelete(q as CFDictionary); return }
    let data = Data(value.utf8)
    let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    guard status == errSecItemNotFound else { return }
    var n = q
    n[kSecValueData as String] = data
    n[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(n as CFDictionary, nil)
  }
  /// A stable id for this phone install, sent when asking a computer to remember it.
  static var deviceID: String {
    if let id = SeatStore.read("device-id") { return id }
    let id = "ios-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(24)
    SeatStore.write("device-id", String(id))
    return String(id)
  }
}

/// The computers this phone remembers, as cartridges: tap PLAY to reconnect without scanning.
@MainActor final class ComputersPanel: UIViewController {
  var onPlay: ((RememberedComputer) -> Void)?
  var onForget: ((RememberedComputer) -> Void)?
  var onScan: (() -> Void)?
  var onCode: (() -> Void)?
  private let card = PlasticWell(), header = LCDView(), strip = UIScrollView()
  private var cards: [UIView] = []
  private lazy var close = KeyButton("", symbol: "arrow.uturn.backward", style: .dark) { [weak self] in self?.dismiss(animated: true) }
  private lazy var scan = KeyButton(tr("SCAN A NEW ONE"), symbol: "qrcode.viewfinder", style: .red) { [weak self] in
    self?.dismiss(animated: true) { self?.onScan?() }
  }
  private lazy var code = KeyButton(tr("ENTER CODE"), style: .dark) { [weak self] in self?.dismiss(animated: true) { self?.onCode?() } }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { Orientation.mask(for: traitCollection) }
  override func viewDidLoad() {
    super.viewDidLoad()
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    blur.frame = view.bounds
    blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(blur)
    card.layer.cornerRadius = 30
    card.backgroundColor = UIColor.hex("#26252b")
    view.addSubview(card)
    header.text = tr("YOUR COMPUTERS")
    header.font = Theme.pixel(13)
    close.accessibilityLabel = tr("Close")
    strip.showsHorizontalScrollIndicator = false
    strip.alwaysBounceHorizontal = true
    code.accessibilityIdentifier = "computers-enter-code"
    for v in [header, close, strip, scan, code] as [UIView] { card.addSubview(v) }
    rebuild()
  }
  private func rebuild() {
    cards.forEach { $0.removeFromSuperview() }
    cards = ComputerStore.all().map(makeCard)
    cards.forEach { strip.addSubview($0) }
    if cards.isEmpty { header.text = tr("NO COMPUTERS YET · SCAN ONE") }
    view.setNeedsLayout()
  }
  private func makeCard(_ c: RememberedComputer) -> UIView {
    let body = PlasticWell()
    body.layer.cornerRadius = 20
    let icon = UIImageView(image: UIImage(systemName: c.symbol))
    icon.tintColor = Theme.cream
    icon.contentMode = .scaleAspectFit
    icon.tag = 1
    let name = UILabel()
    name.text = c.name
    name.font = Theme.rounded(17, .heavy)
    name.textColor = Theme.cream
    name.adjustsFontSizeToFitWidth = true
    name.minimumScaleFactor = 0.6
    name.tag = 2
    let when = UILabel()
    let days = Calendar.current.dateComponents([.day], from: c.lastUsed, to: Date()).day ?? 0
    when.text = (days == 0 ? tr("PLAYED TODAY") : days == 1 ? tr("PLAYED YESTERDAY") : tr("PLAYED {0} DAYS AGO", days)) + " · " + c.os.uppercased()
    when.font = Theme.pixel(9)
    when.textColor = Theme.lcdDim
    when.tag = 3
    let play = KeyButton(tr("PLAY"), symbol: "play.fill", style: .red) { [weak self] in
      self?.dismiss(animated: true) { self?.onPlay?(c) }
    }
    play.tag = 4
    let forget = KeyButton(tr("FORGET"), style: .dark) { [weak self] in
      guard let self else { return }
      let sure = UIAlertController(title: tr("Forget {0}?", c.name), message: tr("You will need to scan its code again to play on it."), preferredStyle: .alert)
      sure.addAction(UIAlertAction(title: tr("Forget"), style: .destructive) { _ in self.onForget?(c); self.rebuild() })
      sure.addAction(UIAlertAction(title: tr("Cancel"), style: .cancel))
      self.present(sure, animated: true)
    }
    forget.tag = 5
    for v in [icon, name, when, play, forget] as [UIView] { body.addSubview(v) }
    body.accessibilityElements = [name, when, play, forget]
    return body
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let safe = view.safeAreaInsets, b = view.bounds
    let width = min(b.width - safe.left - safe.right - 24, 760), height = min(b.height - safe.top - safe.bottom - 12, 360)
    card.frame = CGRect(x: (b.width - width) / 2, y: (b.height - height) / 2, width: width, height: height)
    let pad: CGFloat = 16, inner = width - pad * 2
    close.frame = CGRect(x: width - pad - 50, y: pad, width: 50, height: 40)
    header.frame = CGRect(x: pad, y: pad + 3, width: inner - 62, height: 32)
    let keysY = height - pad - 46
    scan.frame = CGRect(x: pad, y: keysY, width: inner * 0.58, height: 46)
    code.frame = CGRect(x: pad + inner * 0.62, y: keysY, width: inner * 0.38, height: 46)
    scan.title.font = Theme.pixel(13, bold: true)
    code.title.font = Theme.pixel(12, bold: true)
    let top = header.frame.maxY + 12
    strip.frame = CGRect(x: pad, y: top, width: inner, height: keysY - 14 - top)
    let cardWidth: CGFloat = 230, h = strip.bounds.height
    for (i, c) in cards.enumerated() {
      c.frame = CGRect(x: CGFloat(i) * (cardWidth + 12), y: 0, width: cardWidth, height: h)
      c.viewWithTag(1)?.frame = CGRect(x: 16, y: 16, width: 34, height: 34)
      c.viewWithTag(2)?.frame = CGRect(x: 60, y: 14, width: cardWidth - 74, height: 24)
      c.viewWithTag(3)?.frame = CGRect(x: 60, y: 40, width: cardWidth - 74, height: 14)
      c.viewWithTag(4)?.frame = CGRect(x: 14, y: h - 14 - 46 - 8 - 34, width: cardWidth - 28, height: 46)
      c.viewWithTag(5)?.frame = CGRect(x: 40, y: h - 14 - 34, width: cardWidth - 80, height: 34)
      (c.viewWithTag(4) as? KeyButton)?.title.font = Theme.pixel(16, bold: true)
      (c.viewWithTag(5) as? KeyButton)?.title.font = Theme.pixel(10, bold: true)
    }
    strip.contentSize = CGSize(width: CGFloat(cards.count) * (cardWidth + 12) - 12, height: h)
  }
}
