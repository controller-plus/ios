import UIKit

/// ENTER CODE: the person types the short code their computer shows under its QR on the
/// controller's own keys: a number row above the letters, with the seven characters a code never
/// uses (0, 1, I, L, O, S, Z) dimmed and dead. The code's six cells sit on an LCD; JOIN asks
/// controller.plus for the computer's join link and hands it on exactly as a scanned QR code with
/// that link. No system keyboard or text field opens.
@MainActor final class JoinCodeController: UIViewController {
  /// The found join link, after the same parsing a scanned QR code gets.
  var onJoin: ((String) -> Void)?
  /// BACK closed the panel: the screen it was opened from comes back (the menu, when it was its row).
  var onBack: (() -> Void)?
  /// Asks controller.plus for the link behind a code; tests replace it.
  var lookup: (String) async -> JoinCode.Outcome = { await JoinCode.lookup($0) }
  /// How long the LCD shows the computer was found before joining (the scanner's snap).
  var joinDelay: TimeInterval = 0.35
  let header = InsetLCD(), cells = JoinCodeCells(), keyboard = CodeKeyboard()
  private let shell = SupportShell()
  private(set) lazy var back = key(tr("BACK"), id: "join-code-back") { [weak self] in self?.goBack() }
  private(set) lazy var join = key(tr("JOIN"), id: "join-code-join", style: .magenta) { [weak self] in self?.submit() }
  private var checking: Task<Void, Never>?
  private(set) var joined = false
  /// BACK was pressed: nothing joins after this, not even a code found a moment ago.
  private(set) var leaving = false
  var isChecking: Bool { checking != nil }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
  override var prefersStatusBarHidden: Bool { true }
  override var prefersHomeIndicatorAutoHidden: Bool { true }
  /// Takes a hardware keyboard's keys (an iPad's, say). It is no text input, so no system
  /// keyboard comes up.
  override var canBecomeFirstResponder: Bool { true }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black; view.accessibilityIdentifier = "join-code-controller"
    header.textSize = 12; header.fitsText = true
    header.text = JoinCode.Message.prompt
    header.editor.accessibilityIdentifier = "join-code-message"; header.editor.accessibilityLabel = tr("Code message")
    back.accessibilityLabel = tr("Back"); join.accessibilityLabel = tr("Join")
    cells.onChange = { [weak self] _ in self?.typed() }
    keyboard.onCharacter = { [weak self] in self?.cells.insertText($0) }
    keyboard.onDelete = { [weak self] in self?.cells.deleteBackward() }
    for part in [shell, header, cells, back, join, keyboard] as [UIView] { view.addSubview(part) }
    refresh()
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    presentingViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: supportedInterfaceOrientations))
    becomeFirstResponder()
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    resignFirstResponder()
  }
  private func key(_ title: String, id: String, style: KeyButton.Style = .dark, action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(title, style: style) { KeySounds.shared.play(.small); action() }
    key.title.font = Theme.pixel(12, bold: true); key.accessibilityIdentifier = id
    return key
  }

  // MARK: Hardware keys

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    var handled = false
    for press in presses {
      guard let key = press.key, key.modifierFlags.isDisjoint(with: [.command, .control, .alternate]) else { continue }
      if hardwareKey(key.charactersIgnoringModifiers, code: key.keyCode) { handled = true }
    }
    if !handled { super.pressesBegan(presses, with: event) }
  }
  /// A hardware key: letters and digits type under the code's rules, DELETE, RETURN and ESC act.
  @discardableResult func hardwareKey(_ characters: String, code: UIKeyboardHIDUsage) -> Bool {
    switch code {
    case .keyboardDeleteOrBackspace: cells.deleteBackward()
    case .keyboardReturnOrEnter, .keypadEnter: submit()
    case .keyboardEscape: goBack()
    default:
      guard !JoinCode.normalized(characters).isEmpty else { return false }
      cells.insertText(characters)
    }
    return true
  }

  // MARK: Entry

  /// Replaces the typed code; the cells keep only what a code can hold.
  func setCode(_ raw: String) { cells.set(raw) }
  private func typed() {
    guard !joined else { return }
    // A changed code is a new attempt: the LCD asks for it again.
    header.text = JoinCode.Message.prompt
    refresh()
  }
  private func refresh() {
    join.isEnabled = checking == nil && !joined && cells.code.count == JoinCode.length
    cells.accepting = checking == nil && !joined
  }
  func submit() {
    guard checking == nil, !joined else { return }
    let code = cells.code
    guard code.count == JoinCode.length else { cells.refuse(); return }
    // The keys cannot type 0, O, 1, I, L, S or Z; a code with one could never be a computer's.
    guard JoinCode.isValid(code) else { return finish(.notFound, typed: code) }
    header.text = JoinCode.Message.checking
    let ask = lookup
    checking = Task { [weak self] in
      let outcome = await ask(code)
      guard !Task.isCancelled else { return }
      self?.finish(outcome, typed: code)
    }
    refresh()
  }
  private func finish(_ outcome: JoinCode.Outcome, typed: String) {
    checking = nil
    switch outcome {
    case .found(let link):
      // The same parsing a scanned QR code gets; the rest happens where scanned links go.
      guard (try? Pairing(link)) != nil else { return fail(JoinCode.Message.unavailable) }
      JoinCode.track("join_code", ["result": "ok"])
      joined = true
      header.text = JoinCode.Message.joining(JoinCode.name(in: link))
      cells.lit()
      Theme.success()
      UIAccessibility.post(notification: .announcement, argument: header.text)
      refresh()
      DispatchQueue.main.asyncAfter(deadline: .now() + joinDelay) { [weak self] in
        guard let self, !leaving else { return }
        onJoin?(link)
      }
    case .notFound:
      // What a wrong code looks like (never the code): another product's number, or a mistyped code.
      JoinCode.track("join_code", ["result": "miss", "len": typed.count, "shape": JoinCode.shape(of: typed)]); fail(JoinCode.Message.notFound)
    case .limited:
      JoinCode.track("join_code", ["result": "limited"]); fail(JoinCode.Message.limited)
    case .offline: fail(JoinCode.Message.offline)
    case .unavailable: fail(JoinCode.Message.unavailable)
    case .cancelled: refresh()
    }
  }
  private func fail(_ message: String) {
    header.text = message
    Theme.warning(); cells.shake()
    UIAccessibility.post(notification: .announcement, argument: message)
    refresh()
  }
  private func goBack() {
    leaving = true
    checking?.cancel(); checking = nil
    dismiss(animated: true) { [onBack] in onBack?() }
  }

  // MARK: Layout

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let l = JoinCodeLayout(size: view.bounds.size, safe: view.safeAreaInsets)
    shell.frame = l.shell; header.frame = l.header; cells.frame = l.cells
    back.frame = l.back; join.frame = l.join; keyboard.frame = l.keyboard; keyboard.gap = l.keyGap
    header.heading = l.roomy ? tr("ENTER CODE") : ""
    // A tablet's bigger panel gets type to match.
    let text = (12 * l.scale).rounded()
    if header.textSize != text { header.textSize = text }
    for key in [back, join] where key.title.font.pointSize != text { key.title.font = Theme.pixel(text, bold: true) }
    header.layoutIfNeeded()
  }
}

/// One molded shell: the message LCD, the code's cells with BACK and JOIN, and the code's keys
/// right under them. Wide spaces put BACK and JOIN beside the cells; tall ones under them. The
/// parts grow together with the room, from their smallest to their largest sizes, and the shell
/// is as tall as its parts, centred in the safe area. Tablets get the same panel up to 1.4 times
/// larger; phones keep the base sizes.
struct JoinCodeLayout {
  let shell: CGRect, header: CGRect, cells: CGRect, back: CGRect, join: CGRect, keyboard: CGRect
  let wide: Bool
  let scale: CGFloat
  /// The space between the code's keys.
  let keyGap: CGFloat
  /// Room for the LCD's ENTER CODE heading above the message.
  let roomy: Bool
  /// Six cells read best a little taller than wide: the whole glass is about four times as wide as tall.
  static let cellsAspect: CGFloat = 4
  /// The code's keys: four rows of keys at least 44 points tall.
  static let keyRows: CGFloat = 4
  init(size: CGSize, safe: UIEdgeInsets) {
    let tablet = min(size.width, size.height) >= 700
    // An upright phone gives its keys the width: slimmer side margins.
    let side: CGFloat = !tablet && size.width < size.height ? 8 : 12
    let left = max(side, safe.left), right = max(side, safe.right), top = max(10, safe.top), bottom = max(10, safe.bottom)
    let area = CGRect(x: left, y: top, width: max(1, size.width - left - right), height: max(1, size.height - top - bottom))
    let wide = area.width > area.height * 1.2
    self.wide = wide
    // A tablet scales the phone's panel (880 x 504 wide, 560 x 558 upright) to its room.
    scale = tablet ? min(1.4, max(1, wide ? min(area.width / 880, area.height / 504) : min(area.width / 560, area.height / 558))) : 1
    let width = min(area.width, (wide ? 880 : 560) * scale)
    let padX = (width < 400 ? 18 : 24) * scale, padTop = 14 * scale, padBottom = 26 * scale
    let gap = 10 * scale, keysGap = 14 * scale, actionH = 44 * scale
    let keyGap = (width < 400 ? 5 : 6) * scale
    self.keyGap = keyGap
    let inner = width - padX * 2
    // Each flexible part runs from its smallest to its largest size by the same share t of the room.
    let msg = (low: CGFloat(46), high: 80 * scale), keyH = (low: CGFloat(44), high: min(72, 58 * scale))
    let cellsHigh = min(110 * scale, (wide ? inner * 0.6 : inner) / Self.cellsAspect * 1.15)
    let cellsH = (low: min(52, cellsHigh), high: cellsHigh)
    func keys(_ h: CGFloat) -> CGFloat { h * Self.keyRows + keyGap * (Self.keyRows - 1) }
    func total(_ m: CGFloat, _ c: CGFloat, _ k: CGFloat) -> CGFloat {
      padTop + m + gap + (wide ? max(c, actionH) : c + gap + actionH) + keysGap + keys(k) + padBottom
    }
    // The code's cells come first (they are what the person compares with the computer), up to a
    // comfortable height; then the message, the cells and the keys grow together.
    let comfort = min(cellsH.high, max(cellsH.low, 80 * scale))
    let room = area.height - total(msg.low, cellsH.low, keyH.low)
    let free = wide ? max(cellsH.low, actionH) : cellsH.low
    let first = room > 0 ? max(cellsH.low, min(comfort, free + room)) : cellsH.low
    let low = total(msg.low, first, keyH.low), high = total(msg.high, max(first, cellsH.high), keyH.high)
    let t = min(1, max(0, (area.height - low) / max(1, high - low)))
    let msgH = msg.low + (msg.high - msg.low) * t, cellH = first + (max(first, cellsH.high) - first) * t
    let rowKey = keyH.low + (keyH.high - keyH.low) * t
    let height = total(msgH, cellH, rowKey)
    shell = CGRect(x: area.midX - width / 2, y: area.midY - min(height, area.height) / 2, width: width, height: height)
    let x = shell.minX + padX
    header = CGRect(x: x, y: shell.minY + padTop, width: inner, height: msgH)
    var y = header.maxY + gap
    if wide {
      // [message]
      // [BACK] [ six cells ] [JOIN]
      // [keys]
      let rowH = max(cellH, actionH), keyW = min(132 * scale, max(84, inner * 0.16))
      let cellsW = min(inner - keyW * 2 - gap * 2, cellH * Self.cellsAspect)
      cells = CGRect(x: x + inner / 2 - cellsW / 2, y: y + (rowH - cellH) / 2, width: cellsW, height: cellH)
      back = CGRect(x: x, y: cells.midY - actionH / 2, width: keyW, height: actionH)
      join = CGRect(x: x + inner - keyW, y: back.minY, width: keyW, height: actionH)
      y += rowH
    } else {
      // [message]
      // [ six cells ]
      //  [BACK] [JOIN]
      // [keys]
      let cellsW = min(inner, cellH * Self.cellsAspect)
      cells = CGRect(x: x + inner / 2 - cellsW / 2, y: y, width: cellsW, height: cellH)
      let pair = min(inner, max(cellsW, 300 * scale)), keyW = (pair - gap) / 2
      back = CGRect(x: x + inner / 2 - pair / 2, y: cells.maxY + gap, width: keyW, height: actionH)
      join = CGRect(x: back.maxX + gap, y: back.minY, width: keyW, height: actionH)
      y = back.maxY
    }
    // Keys no wider than about one and a half times their height, centred under the panel.
    let keysW = min(inner, (rowKey * 1.5) * 10 + keyGap * 9)
    keyboard = CGRect(x: x + inner / 2 - keysW / 2, y: y + keysGap, width: keysW, height: keys(rowKey))
    roomy = header.height >= 66
  }
}

/// The code's keys, in the controller's own plastic: a number row above the letters, the seven
/// characters a code never uses (0, 1, I, L, O, S, Z) dimmed and dead, and DELETE at the end of
/// the last row. Labels use the pixel font's regular weight, which keeps 4, W, 2 and Z apart.
final class CodeKeyboard: UIView {
  static let rows = ["1234567890", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
  var onCharacter: ((String) -> Void)?
  var onDelete: (() -> Void)?
  /// The space between keys, as the panel's layout reserved it.
  var gap: CGFloat = 6 { didSet { if gap != oldValue { setNeedsLayout() } } }
  private(set) var keys: [KeyButton] = []
  private(set) lazy var delete: KeyButton = {
    let key = KeyButton("", symbol: "delete.left", style: .dark) { [weak self] in KeySounds.shared.play(.small); self?.onDelete?() }
    key.titleInset = 2; key.accessibilityIdentifier = "join-code-key-delete"; key.accessibilityLabel = tr("Delete")
    return key
  }()
  override init(frame: CGRect) {
    super.init(frame: frame)
    for row in Self.rows {
      for character in row {
        let text = String(character)
        let key = KeyButton(text, style: .dark) { [weak self] in KeySounds.shared.play(.small); self?.onCharacter?(text) }
        key.titleInset = 2; key.accessibilityIdentifier = "join-code-key-char:" + text
        if !JoinCode.alphabet.contains(character) {
          key.isEnabled = false
          key.accessibilityHint = tr("Codes never use this character.")
        }
        keys.append(key); addSubview(key)
      }
    }
    addSubview(delete)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let rows = CGFloat(Self.rows.count)
    let unit = (bounds.width - gap * 9) / 10, height = (bounds.height - gap * (rows - 1)) / rows
    let font = Theme.pixel(max(11, min(height * 0.36, unit * 0.5)).rounded())
    var index = 0
    for (r, row) in Self.rows.enumerated() {
      let count = CGFloat(row.count) + (r == Self.rows.count - 1 ? 1.5 : 0)
      let used = count * unit + (CGFloat(row.count) - (r == Self.rows.count - 1 ? 0 : 1)) * gap
      var x = (bounds.width - used) / 2
      let y = CGFloat(r) * (height + gap)
      for _ in row {
        keys[index].frame = CGRect(x: x, y: y, width: unit, height: height)
        keys[index].title.font = font
        x += unit + gap; index += 1
      }
      if r == Self.rows.count - 1 {
        delete.frame = CGRect(x: x, y: y, width: unit * 1.5, height: height)
        delete.title.font = font
      }
    }
  }
}

/// The code's six cells on one LCD glass, in the pixel font's regular weight (the bold one blurs
/// 4/W and 2/Z). Each typed letter or digit lights the next cell; a typed S counts as 5 and a Z as
/// 2; the lookalikes 0, O, 1, I and L and anything that is not a plain letter or digit never go in.
final class JoinCodeCells: UIView {
  private(set) var code = ""
  var onChange: ((String) -> Void)?
  /// Off while the code is being checked and after it was found.
  var accepting = true { didSet { if oldValue != accepting { refreshCursor() } } }
  var style = LCDScreen.Style(back: .hex("#a9b88d"), ink: .hex("#1f3020"), glow: false) { didSet { paint() } }
  private let rim = CAGradientLayer(), glass = UIView(), scanlines = CAShapeLayer()
  private struct Slot { let box: UIView, glyph: UILabel, bar: UIView }
  private var slots: [Slot] = []

  override init(frame: CGRect) {
    super.init(frame: frame)
    layer.cornerRadius = 17
    layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.35
    layer.shadowRadius = 4; layer.shadowOffset = CGSize(width: 0, height: 3)
    rim.colors = [UIColor.hex("#68636a").cgColor, UIColor.hex("#27242d").cgColor, UIColor.hex("#77716f").cgColor]
    rim.locations = [0, 0.7, 1]; rim.cornerRadius = 17; layer.addSublayer(rim)
    glass.layer.cornerRadius = 9; glass.clipsToBounds = true; glass.isUserInteractionEnabled = false
    addSubview(glass)
    for _ in 0..<JoinCode.length {
      let box = UIView(), glyph = UILabel(), bar = UIView()
      box.layer.cornerRadius = 5; box.isUserInteractionEnabled = false
      glyph.textAlignment = .center; glyph.adjustsFontSizeToFitWidth = true; glyph.minimumScaleFactor = 0.5
      bar.layer.cornerRadius = 1.5
      box.addSubview(glyph); box.addSubview(bar); glass.addSubview(box)
      slots.append(Slot(box: box, glyph: glyph, bar: bar))
    }
    scanlines.strokeColor = UIColor.black.withAlphaComponent(0.06).cgColor
    scanlines.lineWidth = 1; glass.layer.addSublayer(scanlines)
    isAccessibilityElement = true
    accessibilityIdentifier = "join-code-cells"
    accessibilityLabel = tr("Code")
    accessibilityTraits = .updatesFrequently
    paint()
    NotificationCenter.default.addObserver(self, selector: #selector(motionChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func motionChanged() { refreshCursor() }

  /// The code character by character, as VoiceOver reads it.
  var spokenValue: String {
    code.isEmpty ? tr("Empty") : code.map(String.init).joined(separator: " ") + (code.count < JoinCode.length ? ", " + tr("{0} of {1}", code.count, JoinCode.length) : "")
  }
  /// Typed characters, under the code's rules: capitals, no spaces or dashes, no lookalikes.
  func insertText(_ text: String) {
    guard accepting else { return }
    let plain = JoinCode.normalized(text), typed = plain.filter { JoinCode.alphabet.contains($0) }
    // A lookalike (0, O, 1, I, L) is refused with a tap; spaces and dashes pass unnoticed.
    // S and Z already arrive as 5 and 2.
    guard !typed.isEmpty else { if !plain.isEmpty { refuse() }; return }
    let next = String((code + typed).prefix(JoinCode.length))
    guard next != code else { return refuse() }
    update(next)
  }
  func deleteBackward() {
    guard accepting, !code.isEmpty else { return }
    update(String(code.dropLast()))
  }
  /// Replaces the whole code under the same rules, cut to six characters.
  func set(_ raw: String) { update(String(JoinCode.normalized(raw).filter { JoinCode.alphabet.contains($0) }.prefix(JoinCode.length))) }
  private func update(_ next: String) {
    guard next != code else { return }
    code = next
    paint()
    onChange?(code)
  }
  /// A key that cannot go in: the cells are full, the code is not complete yet, or a lookalike.
  func refuse() { Theme.tap(.light, 0.35) }

  /// A short shake of the glass for a code that did not work.
  func shake() {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
    move.values = [0, -9, 9, -6, 6, -3, 3, 0]
    move.duration = 0.38
    glass.layer.add(move, forKey: "shake")
  }
  /// Found: every cell lights with the glow of a pressed key.
  func lit() {
    let pulse = CABasicAnimation(keyPath: "backgroundColor")
    pulse.fromValue = UIColor.hex("#d6e8a8").cgColor
    pulse.toValue = style.back.cgColor
    pulse.duration = 0.6
    glass.layer.add(pulse, forKey: "lit")
  }

  private func paint() {
    glass.backgroundColor = style.back
    let chars = Array(code)
    for (i, slot) in slots.enumerated() {
      slot.box.backgroundColor = style.ink.withAlphaComponent(0.07)
      slot.glyph.textColor = style.ink
      slot.glyph.text = i < chars.count ? String(chars[i]) : nil
      slot.bar.backgroundColor = style.ink
    }
    accessibilityValue = spokenValue
    refreshCursor()
  }
  /// The next empty cell's bar blinks while the keys can type.
  private func refreshCursor() {
    let active = accepting ? code.count : -1
    for (i, slot) in slots.enumerated() {
      slot.bar.layer.removeAnimation(forKey: "blink")
      slot.bar.alpha = i == active ? 1 : i < code.count ? 0.22 : 0.3
      guard i == active, !UIAccessibility.isReduceMotionEnabled else { continue }
      let blink = CABasicAnimation(keyPath: "opacity")
      blink.fromValue = 1; blink.toValue = 0.12
      blink.duration = 0.5; blink.autoreverses = true; blink.repeatCount = .infinity
      blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      slot.bar.layer.keep(blink, forKey: "blink")
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin(); CATransaction.setDisableActions(true)
    rim.frame = bounds
    glass.frame = bounds.insetBy(dx: 7, dy: 7)
    let pad = max(6, min(14, glass.bounds.height * 0.14)), gap = max(4, min(10, glass.bounds.width * 0.02))
    let boxW = (glass.bounds.width - pad * 2 - gap * CGFloat(JoinCode.length - 1)) / CGFloat(JoinCode.length)
    let boxH = glass.bounds.height - pad * 2
    let size = max(10, min(boxH * 0.6, boxW * 0.8))
    for (i, slot) in slots.enumerated() {
      slot.box.frame = CGRect(x: pad + CGFloat(i) * (boxW + gap), y: pad, width: boxW, height: boxH)
      let barH = max(3, boxH * 0.05), barInset = boxW * 0.2
      slot.glyph.font = Theme.pixel(size)
      slot.glyph.frame = CGRect(x: 2, y: 0, width: boxW - 4, height: boxH - barH - 2)
      slot.bar.frame = CGRect(x: barInset, y: boxH - barH - max(4, boxH * 0.1), width: boxW - barInset * 2, height: barH)
    }
    let path = UIBezierPath()
    for y in stride(from: CGFloat(0), to: glass.bounds.height, by: 3) {
      path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: glass.bounds.width, y: y))
    }
    scanlines.frame = glass.bounds; scanlines.path = path.cgPath
    CATransaction.commit()
  }
}
