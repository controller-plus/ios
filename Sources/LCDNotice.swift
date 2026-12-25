import UIKit

/// Notices occupy existing glass. Neither text nor its lifetime participates in controller geometry.
struct LCDNotice: Equatable {
  var text: String
  var code: String? = nil
  var identifier = "controller-notice"
  /// The words the Remote shows instead, when its keys differ (see `ConnectionIssue.lcdText(remote:)`).
  var remoteText: String? = nil
  /// A computer's or game's own words: shown as sent, in English capitals (no Turkish İ).
  var fromGame = false
  /// The names in the app's words (a computer's, a game's, another player's): in capitals by the
  /// name rule (`L10n.Catalog.nameIsTheLanguages`).
  var names: [String] = []
  init(text: String, code: String? = nil, identifier: String = "controller-notice", names: [String] = []) {
    self.text = text; self.code = code; self.identifier = identifier; self.names = names
  }
  init(_ issue: ConnectionIssue) {
    self.init(text: issue.lcdText, code: issue.code,identifier:"connection-status",names:issue.names)
    let remote = issue.lcdText(remote: true)
    remoteText = remote == text ? nil : remote
    fromGame = issue.fromHost
  }
  /// The words in capitals as the glass shows them: the app's in its language's capitals (a name
  /// in them by the name rule), a computer's or game's in English ones.
  var shownText: String { fromGame ? text.uppercased() : text.shownUppercased(naming: names) }
  /// The motion LCD spells out motion codes on the Remote; they never take its status glass.
  var isMotion: Bool { code?.hasPrefix("M") == true }
}

/// Wrap at a readable size, then page if necessary. Long names and host notices are never ellipsized.
final class LCDNoticeView: UIControl {
  let body = UILabel(), badge = UILabel(), navigation = UILabel()
  var notice: LCDNotice? { didSet {
    let sampleUpdate = oldValue?.code == notice?.code && ["N3","N4","N6"].contains(notice?.code ?? "")
    if oldValue != notice && !sampleUpdate { page = 0; readPages.removeAll(); pageTimer?.invalidate(); pageTimer = nil }
    refresh()
  } }
  var style = LCDScreen.Style(back: .hex("#a9b88d"), ink: .hex("#1f3020"), glow: false) { didSet { refresh() } }
  /// Off on the Remote: its glass (scan lines, reflection, inner shadow) is painted beneath the
  /// notice by the LCD itself, so the notice adds only its words.
  var paintsBacklight = true { didSet { if oldValue != paintsBacklight { refresh() } } }
  /// The smallest type a notice may take to be read on one page before it pages (the Remote's
  /// wide, short glass fits a full room or a silent game whole); nil pages at the usual size.
  var smallestWholeSize: CGFloat? { didSet { if oldValue != smallestWholeSize { setNeedsLayout() } } }
  /// Drawn larger on a bigger screen (the scanner on a tablet): its margins, its type's limits and
  /// its small labels grow by this factor with its frame. 1 on phones.
  var scale: CGFloat = 1 { didSet { if oldValue != scale { setNeedsLayout() } } }
  var onDetails: (() -> Void)?
  /// Whether a tap on a one-page notice opens something. The scanner's strip opens nothing: it
  /// says so by leaving DETAILS out, and its words take that row.
  var opensDetails = true { didSet { if oldValue != opensDetails { setNeedsLayout() } } }
  var onReadThrough: (() -> Void)?
  /// Shared with the browser renderer's LCD_PAGE_MS.
  static let pageDuration: TimeInterval = 2.5
  private var pageTimer: Timer?, readPages = Set<Int>()
  var hasReadAllPages: Bool { !pages.isEmpty && readPages.count >= pages.count }
  private(set) var pages = [String](), page = 0
  override init(frame: CGRect) {
    super.init(frame:frame)
    body.numberOfLines = 0; body.lineBreakMode = .byWordWrapping; body.textAlignment = L10n.textStart
    badge.textAlignment = .center; badge.layer.cornerRadius = 2; badge.clipsToBounds = true
    navigation.textAlignment = .right
    for label in [body,badge,navigation] { label.isAccessibilityElement = false; addSubview(label) }
    isAccessibilityElement = true; accessibilityTraits = .button
    addAction(UIAction { [weak self] _ in self?.advance() },for:.touchUpInside)
  }
  required init?(coder: NSCoder) { fatalError() }
  deinit { pageTimer?.invalidate() }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    pageTimer?.invalidate(); pageTimer = nil
    if window != nil { setNeedsLayout() }
  }
  override var isHidden: Bool { didSet {
    if isHidden { pageTimer?.invalidate(); pageTimer = nil }
    else { setNeedsLayout() }
  } }
  private func refresh() {
    backgroundColor = paintsBacklight ? style.back : .clear; body.textColor = style.ink
    badge.backgroundColor = style.ink; badge.textColor = style.back; navigation.textColor = style.ink
    accessibilityLabel = notice.map { ($0.code.map { $0+" · " } ?? "")+$0.text }
    accessibilityIdentifier = notice?.identifier
    isHidden = notice == nil
    setNeedsLayout()
  }
  /// Measure with the same label that paints each page, including its font leading.
  /// TextKit's last partial line can otherwise fit in a container but clip in UILabel.
  private func paginate(_ text: String, size: CGFloat, box: CGSize) -> [String] {
    guard box.width > 0, box.height > 0 else { return [text] }
    let probe = UILabel(); probe.font = Theme.pixel(size); probe.numberOfLines = 0
    probe.lineBreakMode = .byWordWrapping
    var remaining = text[...], result: [String] = []
    while !remaining.isEmpty {
      let characters = Array(remaining)
      var lo = 1, hi = characters.count, count = 1
      while lo <= hi {
        let mid = (lo+hi)/2
        probe.text = String(characters.prefix(mid)).trimmingCharacters(in:.whitespacesAndNewlines)
        if probe.sizeThatFits(CGSize(width:box.width,height:.greatestFiniteMagnitude)).height <= box.height+0.01 {
          count = mid; lo = mid+1
        } else { hi = mid-1 }
      }
      if count < characters.count, !characters[count].isWhitespace, !characters[count-1].isWhitespace,
        let boundary = characters.prefix(count).lastIndex(where:{ $0.isWhitespace }), boundary > 0 { count = boundary+1 }
      // More follows: the page ends with a line or a sentence of the notice when one ends in its
      // second half, so the next page starts a sentence; and it never leaves the last word alone
      // on a page of its own (a longer translation's "BAS." for 2.5 seconds): that word takes the
      // one before it along.
      if count < characters.count {
        let half = count/2
        if let end = (half..<count).last(where: { i in
          characters[i] == "\n" || characters[i].isWhitespace && i > 0 && ".!?…".contains(characters[i-1]) }) {
          count = end+1
        } else if String(characters[count...]).split(whereSeparator: \.isWhitespace).count == 1,
          let last = characters.prefix(count).lastIndex(where: { !$0.isWhitespace }), last > max(1,half),
          let space = (max(1,half)..<last).last(where: { characters[$0].isWhitespace }) {
          count = space+1
        }
      }
      result.append(String(characters.prefix(count))); remaining = remaining.dropFirst(count)
    }
    return result.isEmpty ? [""] : result
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let s = scale
    let compact = bounds.height < 34 * s
    let inset = max(5 * s,min(10 * s,bounds.width*0.04)), header: CGFloat = compact ? 0 : 14 * s
    let area = bounds.insetBy(dx:inset,dy:(compact ? 2 : 5) * s)
    let font = Theme.pixel(8 * s,bold:true)
    let code = notice?.code ?? ""
    let codeWidth = code.isEmpty ? 0 : ceil((code as NSString).size(withAttributes:[.font:font]).width)+6 * s
    badge.font = font; badge.text = code; badge.isHidden = code.isEmpty || compact
    badge.frame = CGRect(x:area.minX,y:area.minY,width:codeWidth,height:11 * s)
    badge.layer.cornerRadius = 2 * s
    navigation.font = Theme.pixel(7 * s)
    // Nothing to open and no code: the row above the words belongs to the words.
    let bare = !opensDetails && code.isEmpty && !compact
    navigation.isHidden = compact || bare
    navigation.frame = CGRect(x:area.minX+codeWidth+4 * s,y:area.minY,width:max(1,area.width-codeWidth-4 * s),height:11 * s)
    let belowHeader = CGRect(x:area.minX,y:area.minY+header,width:area.width,height:max(1,area.height-header))
    body.frame = bare ? area : belowHeader
    let text = notice?.shownText ?? ""
    var size = min(14 * s,max(8 * s,body.bounds.height*0.24))
    var next = paginate(text,size:size,box:body.bounds.size)
    // A brief instruction can disappear before its second page. Fit the whole
    // message with the actual LCD font. A code or a multi-page notice keeps its
    // navigation row. Long text still pages at the original, readable size.
    if next.count > 1, let smallest = smallestWholeSize ?? (code.isEmpty ? 8 * s : nil) {
      let floorSize = min(size, smallest)
      let frames = code.isEmpty && !compact ? [body.frame, area] : [body.frame]
      fit: for frame in frames {
        var candidate = size
        while true {
          let whole = paginate(text, size: candidate, box: frame.size)
          if whole.count == 1 {
            body.frame = frame
            if frame == area { navigation.isHidden = true }
            size = candidate
            next = whole
            break fit
          }
          if candidate <= floorSize { break }
          candidate = max(floorSize, candidate - 0.5 * s)
        }
      }
    }
    if bare, next.count > 1 {
      // More than one page after all: NEXT needs its row.
      navigation.isHidden = false; body.frame = belowHeader
      next = paginate(text,size:size,box:body.bounds.size)
    }
    if next != pages { readPages.removeAll(); pageTimer?.invalidate(); pageTimer = nil }
    pages = next; page = min(page,max(0,pages.count-1))
    body.font = Theme.pixel(size); body.text = pages[page].trimmingCharacters(in:.whitespacesAndNewlines)
    navigation.text = pages.count > 1 ? tr("NEXT {0}/{1} >", page+1, pages.count) : tr("DETAILS >")
    accessibilityValue = pages.count > 1 ? tr("Page {0} of {1}", page+1, pages.count) : nil
    accessibilityHint = pages.count > 1 ? tr("Tap for the next LCD page.") : opensDetails ? tr("Open connection details.") : nil
    accessibilityTraits = opensDetails || pages.count > 1 ? .button : .staticText
    accessibilityCustomActions = opensDetails ? [UIAccessibilityCustomAction(name:tr("Connection details"),actionHandler: { [weak self] _ in self?.onDetails?(); return true })] : nil
    schedulePage()
  }
  private func schedulePage() {
    guard pageTimer == nil, window != nil, !isHidden, notice != nil else { return }
    pageTimer = Timer.scheduledTimer(withTimeInterval:Self.pageDuration,repeats:false) { [weak self] _ in
      guard let self else { return }; self.pageTimer = nil
      var part: UIView? = self
      while let view = part {
        if view.isHidden || view.alpha < 0.01 { return }; part = view.superview
      }
      guard UIApplication.shared.applicationState == .active else { return }
      self.finishPage()
    }
  }
  /// Automatic and manual paging share the same page and reading progress.
  func finishPage() {
    readPages.insert(page)
    if hasReadAllPages { onReadThrough?() }
    if pages.count > 1 { page = (page+1)%pages.count; setNeedsLayout() }
  }
  func advance() {
    if pages.count > 1 {
      pageTimer?.invalidate(); pageTimer = nil; finishPage()
    }
    else { onDetails?() }
  }
}

/// A thin, app-drawn strip above a screen a game drew: where the screen really comes from (the
/// connection's host, or the relay's domain then the game's own name in quotes) and a DISCONNECT
/// key that the game cannot hide or cover. On a typing screen it says the text goes to that origin.
/// Accounts, permissions and payments are never asked for here or by the game; only this app's
/// own screens ask. Nothing from the address after the host (path, query, fragment) is shown.
final class SurfaceOriginStrip: UIView {
  static let height: CGFloat = 30
  private let label = UILabel()
  private lazy var leaveKey = KeyButton(tr("DISCONNECT"),style:.dark) { [weak self] in self?.onDisconnect?() }
  var onDisconnect: (() -> Void)?
  /// The line shown, made by `ControllerSession.originLabel`.
  private(set) var origin = ""
  private(set) var typing = false
  func show(origin: String, typing: Bool) {
    self.origin = origin; self.typing = typing
    label.text = typing ? tr("Text goes to {0}", origin) : origin
    label.accessibilityLabel = label.text
    isHidden = origin.isEmpty
  }
  override init(frame: CGRect) {
    super.init(frame:frame)
    backgroundColor = UIColor.hex("#1f1e23"); layer.cornerRadius = 10
    layer.borderWidth = 1; layer.borderColor = UIColor.hex("#3a3940").cgColor
    label.font = Theme.pixel(9); label.textColor = Theme.lcdDim
    label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.7
    label.lineBreakMode = .byTruncatingMiddle
    label.accessibilityIdentifier = "surface-origin"
    leaveKey.title.font = Theme.pixel(8,bold:true)
    leaveKey.accessibilityLabel = tr("Disconnect")
    leaveKey.accessibilityIdentifier = "surface-origin-disconnect"
    addSubview(label); addSubview(leaveKey)
    accessibilityElements = [label,leaveKey]
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let key = min(108,bounds.width*0.4)
    leaveKey.frame = CGRect(x:bounds.width-key-3,y:3,width:key,height:bounds.height-6)
    label.frame = CGRect(x:10,y:0,width:max(1,leaveKey.frame.minX-16),height:bounds.height)
  }
  /// A 44 point touch target for the slim key.
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx:0,dy:-7).contains(point) }
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard !isHidden, self.point(inside:point,with:event) else { return nil }
    return point.x >= leaveKey.frame.minX - 8 ? leaveKey.hitTest(CGPoint(x:leaveKey.bounds.midX,y:leaveKey.bounds.midY),with:event) ?? leaveKey : self
  }
}

/// A surface without game-provided glass gets this module from its first frame, even when ready.
/// Notices never add a row or take space away from the game controls.
final class SurfaceStatusPanel: UIView {
  let lcd = LCDNoticeKey()
  var onSelect: (() -> Void)?, onMenu: (() -> Void)?
  private lazy var selectKey = KeyButton(tr("SELECT"),style:.dark) { [weak self] in self?.onSelect?() }
  private lazy var menuKey = KeyButton(tr("MENU"),style:.dark) { [weak self] in self?.onMenu?() }
  private let plastic = CAGradientLayer()
  var notice: LCDNotice? { didSet { lcd.show(notice ?? LCDNotice(text:tr("Ready to play."))) } }
  var disconnects = false { didSet {
    selectKey.title.text = disconnects ? tr("DISCONNECT") : tr("SELECT")
    selectKey.accessibilityLabel = disconnects ? tr("Disconnect") : tr("Select")
    updateSelect()
  } }
  var connectionSuspended = false { didSet { updateSelect() } }
  private func updateSelect() { selectKey.isEnabled = !connectionSuspended || disconnects }

  // Disabled SELECT remains disabled for actions and accessibility. Capture its
  // touch here so restoring the connection under a finger cannot activate it.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard let hit = super.hitTest(point, with: event) else { return nil }
    if !selectKey.isEnabled && selectKey.frame.contains(point) { return self }
    return hit
  }
  private var localSelect: UITouch?
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard localSelect == nil, !selectKey.isEnabled,
          let touch = touches.first(where: { selectKey.frame.contains($0.location(in: self)) })
    else { super.touchesBegan(touches, with: event); return }
    localSelect = touch
    selectKey.hapticsOnPress = false
    selectKey.isHighlighted = true
    selectKey.hapticsOnPress = true
    PressFeedback.press(.small)
  }
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let localSelect, touches.contains(localSelect) else { super.touchesEnded(touches, with: event); return }
    self.localSelect = nil
    selectKey.isHighlighted = false
  }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let localSelect, touches.contains(localSelect) else { super.touchesCancelled(touches, with: event); return }
    self.localSelect = nil
    selectKey.isHighlighted = false
  }
  override init(frame: CGRect) {
    super.init(frame:frame)
    plastic.colors = [UIColor.hex("#e3e0d8").cgColor,UIColor.hex("#cac6bd").cgColor,UIColor.hex("#aaa69e").cgColor]
    plastic.cornerRadius = 24; layer.addSublayer(plastic)
    layer.cornerRadius = 24; layer.borderWidth = 1; layer.borderColor = UIColor.hex("#ebe7dd").cgColor
    for key in [selectKey,menuKey] {
      key.title.font = Theme.pixel(9,bold:true)
      key.addAction(UIAction { _ in KeySounds.shared.play(.small) }, for: .touchDown)
    }
    selectKey.accessibilityIdentifier = "surface-rail-select"; menuKey.accessibilityIdentifier = "surface-rail-menu"
    for part in [lcd,selectKey,menuKey] { addSubview(part) }
    lcd.show(LCDNotice(text:tr("Ready to play.")))
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews(); plastic.frame = bounds
    lcd.frame = CGRect(x:12,y:12,width:max(1,bounds.width-200),height:bounds.height-24)
    selectKey.frame = CGRect(x:bounds.width-176,y:bounds.midY-22,width:76,height:44)
    menuKey.frame = CGRect(x:bounds.width-88,y:bounds.midY-22,width:76,height:44)
  }
}
