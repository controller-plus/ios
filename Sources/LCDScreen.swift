import UIKit

/// The main menu's title bar also shows the app's version, so it is seen without scrolling or
/// opening a row: the title and the place ("MENU 3/12") from the start of the bar, a smaller
/// "v1.21.2" at its end (mirrored right to left). Other menus keep their centred title.
enum MenuBar {
  /// Read once: the bundle's version never changes while the app runs, so drawing never asks
  /// the bundle again.
  static let version = AppVersion.current
  static let versionTag = "v" + version
  /// The main menu's first page, never one of its lists or a computer that happens to be called "Menu".
  @MainActor static func showsVersion(_ menu: LCDMenu) -> Bool { menu.isMain }
  /// What VoiceOver adds after the main menu's row, in the existing "Version" words.
  static func spoken(_ versionWord: String) -> String { versionWord + " " + version }
  /// The title slot and the version slot across a bar from `left` to `right`. The version takes
  /// its measured width, at most 40 % of the bar, so a long translated title keeps most of the
  /// room and shrinks inside its own slot instead of meeting the version.
  static func slots(left: CGFloat, right: CGFloat, versionWidth: CGFloat, gap: CGFloat, rightToLeft: Bool) -> (title: ClosedRange<CGFloat>, version: ClosedRange<CGFloat>) {
    let vw = min(versionWidth, (right - left) * 0.4)
    return rightToLeft ? (left + vw + gap ... right, left ... left + vw) : (left ... right - vw - gap, right - vw ... right)
  }
}

/// A menu shown on the controller's LCD. Up and down pick a row; left and right change a choice;
/// A (or START) accepts a choice and moves on, or opens a row that is not a choice. Touch picks.
@MainActor final class LCDMenu {
  /// A question with its answers: no count beside it, and no OPEN beside an answer.
  var asks = false
  /// The main menu's first page: its bar also shows the version.
  var isMain = false
  /// Set on a game's own list (its view's `menu`): told the row a finger or VoiceOver picks. The game
  /// owns the list and the chosen row, so nothing else on the phone moves the highlight.
  var onChoose: ((Int) -> Void)?
  var isGames: Bool { onChoose != nil }
  enum Tone { case normal, primary, danger, pro }
  struct Row {
    var title: String
    var section = ""
    var swatches: (() -> [UIColor])?
    var selectedSwatch: (() -> Int)?
    /// One colour before the value (a look's colour slot).
    var swatch: (() -> UIColor)?
    /// A colour bar in the value's place: its colours left to right and where the choice is, 0 to 1.
    var bar: (() -> (stops: [UIColor], at: CGFloat))?
    /// Holding left or right keeps stepping, faster after a while (the colour bars).
    var repeats = false
    var value: (() -> String)? = nil
    var tone: Tone = .normal
    /// What the row does, in plain words: shown at the foot of the screen while it is selected.
    var help: String? = nil
    /// `title`, `section` and `help` are this app's English words: rows are found by them and a
    /// computer is sent them. The glass shows them in the app's language (`shownTitle`), unless
    /// a label is given: a name or a message with values, already in the reader's language.
    var label: String? = nil
    /// The names in `label` (a computer's), drawn in capitals by the name rule
    /// (`L10n.Catalog.nameIsTheLanguages`): MINI PC, never MİNİ PC.
    var names: [String] = []
    /// The value is the player's own name: the phone's language (`L10n.playerCapitals`), ELİF.
    var valueIsPlayerName = false
    var helpLabel: String? = nil
    var sectionLabel: String? = nil
    var shownTitle: String { label ?? tr(title) }
    var shownHelp: String? { helpLabel ?? help.map(tr) }
    /// A choice: only left and right change it (by -1 / +1), never A or START. Rows that
    /// only show something (a name, a count, the version) are not choices: A opens them.
    var adjustable: Bool
    var action: (Int) -> Void
    init(title: String, value: (() -> String)? = nil, tone: Tone = .normal, help: String? = nil, adjustable: Bool? = nil, action: @escaping (Int) -> Void) {
      self.title = title
      self.value = value
      self.tone = tone
      self.help = help
      self.adjustable = adjustable ?? (value != nil)
      self.action = action
    }
  }
  /// The foot of the screen names the two keys by drawing them: the green accept key with its
  /// check mark and the red back key with its arrow, whatever the buttons show in a game (Kaan,
  /// 18 Dec 2026: "on the green one a confirm icon - on the red one a back / cancel icon"). A
  /// list on shelves (the finishes) says that left and right jump a shelf.
  var navigationPieces: [LCDPiece] {
    let move = "▲︎▼︎ " + tr("MOVE") + "   "
    if isGames { return [.words(move), .key(.menu(.confirm)), .words(tr("OK") + "   "), .key(.menu(.back)), .words(tr("BACK"))] }
    let lead = shelfNavigation ? move + "◀︎▶︎ " + tr("SHELF") + "   " : rows.contains { $0.adjustable } ? move + "◀︎▶︎ " + tr("CHANGE") + "   " : move
    let accept = (shelfNavigation || !rows.contains { $0.adjustable } ? tr("CHOOSE") : tr("OK")) + "   "
    return [.words(lead), .key(.menu(.confirm)), .words(accept), .key(.menu(.back)), .words(tr("BACK"))]
  }
  /// The hint as text, each key as its mark: "▲▼ MOVE   ◀▶ CHANGE   ✓ OK   ↩ BACK".
  var navigationHint: String { LCDPiece.text(navigationPieces) }
  var title: String
  /// What VoiceOver reads for a row: its number, its words and its value.
  func spoken(_ index: Int) -> String { "\(index + 1). " + rows[index].shownTitle + (rows[index].value.map { ", " + $0() } ?? "") }
  /// The title as shown when it is a name (a computer's), not this app's words.
  var label: String?
  /// The names in `label`, drawn in capitals by the name rule.
  var names: [String] = []
  var shownTitle: String { label ?? tr(title) }
  var rows: [Row]
  /// Told the row whenever the highlight lands on another one, however it got there (the
  /// D-pad, a touch, a drag, VoiceOver): a list that previews what is highlighted.
  var onHighlight: ((Int) -> Void)?
  /// A long list in sections (the finishes on their shelves): left and right jump to the first
  /// row of the previous or next section instead of changing a choice.
  var shelfNavigation = false
  var cursor = 0 { didSet { if oldValue != cursor { onHighlight?(cursor) } } }
  func moveShelf(_ delta: Int) {
    guard shelfNavigation, rows.indices.contains(cursor) else { return }
    let starts = rows.indices.filter { $0 == 0 || rows[$0].section != rows[$0 - 1].section }
    let shelf = starts.lastIndex { $0 <= cursor } ?? 0
    cursor = starts[(shelf + (delta < 0 ? -1 : 1) + starts.count) % starts.count]
  }
  var footer: String?
  var back: (() -> Void)?
  init(title: String, rows: [Row], footer: String? = nil, back: (() -> Void)? = nil) {
    self.title = title
    self.rows = rows
    self.footer = footer
    self.back = back
  }
  /// A game's own list as its view gave it, in the game's words.
  convenience init(_ list: GameMenu, choose: @escaping (Int) -> Void) {
    self.init(title: "Menu", rows: list.rows.map { given in
      var row = Row(title: given.label, value: given.value.map { value in { value } }, adjustable: false) { _ in }
      row.label = given.label
      row.helpLabel = given.help
      return row
    })
    label = list.title
    cursor = list.at
    onChoose = choose
  }
}

/// A key drawn on the glass where the LCD names one (Kaan, 18 Dec 2026: "it says A to play on
/// COMPUTER_NAME - it should say X - and maybe have that digit coloured on the LCD"): a small
/// picture of the key itself, its cap colour printed under the glass and its own letter, shape
/// or icon, so the glass never names a key the controller does not show.
struct LCDKey: Equatable {
  enum Mark: Equatable { case legend(FaceLegend), icon(MenuKeyIcon) }
  var mark: Mark, cap: UIColor, ink: UIColor
  static func menu(_ icon: MenuKeyIcon) -> LCDKey { LCDKey(mark: .icon(icon), cap: icon.cap, ink: .white) }
  /// The key's name in words, for screen readers: "Cross", "A", "OK".
  var name: String {
    switch mark {
    case .legend(let legend): return legend.shownName
    case .icon(let icon): return icon.shownName
    }
  }
  /// How the key is written where text stands for it: its letter or word, the shape's symbol, or
  /// the icon's mark.
  var token: String {
    switch mark {
    case .legend(.text(let text)): return text.uppercased()
    case .legend(.shape(let shape)): return ["cross": "✕", "circle": "○", "square": "□", "triangle": "△"][shape.rawValue]!
    case .icon(let icon): return icon.token
    }
  }
}

/// A line on the glass: words, with key pictures among them.
enum LCDPiece: Equatable {
  case words(String), key(LCDKey)
  /// The line as text, a key as its token: "✓ OK".
  static func text(_ pieces: [LCDPiece]) -> String {
    pieces.map { if case .words(let w) = $0 { return w } else if case .key(let k) = $0 { return k.token + " " } else { return "" } }.joined()
  }
  /// The same line laid out for a right-to-left language: read from the right, each key still
  /// before its word, the gaps kept as pieces of their own so no word's spaces change sides.
  static func mirrored(_ pieces: [LCDPiece]) -> [LCDPiece] {
    pieces.flatMap { piece -> [LCDPiece] in
      guard case .words(let words) = piece else { return [piece] }
      let core = words.trimmingCharacters(in: .whitespaces)
      guard let range = core.isEmpty ? nil : words.range(of: core) else { return [piece] }
      return [String(words[..<range.lowerBound]), core, String(words[range.upperBound...])].filter { !$0.isEmpty }.map(LCDPiece.words)
    }.reversed()
  }
}

/// What the LCD says when there is nothing to play yet: a few big words, and a steady arrow at
/// the key to press (Kaan, 18 Dec 2026: "the LCD font being too small"). It replaces the old
/// five-row pairing list; the MENU key opens everything else.
struct LCDPrompt: Equatable {
  /// A key below the glass is located by the fraction of its width. The dash points sideways.
  enum Toward: Equatable { case none, down(CGFloat), up(CGFloat), left, right }
  var title: String
  var detail: String = ""
  /// A last, smaller line (a remembered computer: "PLAY ON STUDIO MAC").
  var footer: String = ""
  /// Whether the footer starts with a picture of the key that does it (the controller showing
  /// the glass draws its own key: A, or Cross with shapes; the Remote's main key).
  var footerKey = false
  /// Whether an arrow points out of the glass at SCAN QR (the controller says where it is).
  var pointsAtScanKey = false
  var pointsAtPracticeKey = false
  /// The names in the words (a waiting game's title, the last computer in the footer), drawn in
  /// capitals by the name rule.
  var names: [String] = []
  /// Tapping the words does what the key does.
  var action: (() -> Void)? = nil
  static func == (a: LCDPrompt, b: LCDPrompt) -> Bool {
    a.title == b.title && a.detail == b.detail && a.footer == b.footer && a.footerKey == b.footerKey && a.pointsAtScanKey == b.pointsAtScanKey && a.pointsAtPracticeKey == b.pointsAtPracticeKey && a.names == b.names
  }
}

/// The LCD built into the controller: in-game status, messages and menus, in pixel type.
final class LCDScreen: UIView {
  struct InkLine { let text: String, rect: CGRect, box: CGRect; let size: CGFloat, bold: Bool }
  /// Fitted ink bounds let native layout checks inspect the exact strings that were painted.
  private(set) var paintedLines = [InkLine]()
  struct Style: Equatable { var back: UIColor, ink: UIColor, glow: Bool }
  var style = Style(back: .hex("#a9b88d"), ink: .hex("#1f3020"), glow: false) { didSet { refreshNotice(); setNeedsDisplay() } }
  var notice: LCDNotice? { didSet { refreshNotice(); setNeedsDisplay() } }
  /// The settings console must remain navigable while a connection needs attention.
  var noticesSuspended = false { didSet { refreshNotice() } }
  /// Remote sends the same readout to its second LCD, leaving its game readout intact.
  var onNotice: ((LCDNotice?) -> Void)? { didSet { refreshNotice() } }
  let noticeView = LCDNoticeView()
  /// Drawn larger on a bigger screen (the scanner's strip on a tablet): the notice on it scales its
  /// margins and type by this factor. 1 on phones.
  var scale: CGFloat {
    get { noticeView.scale }
    set { guard newValue != noticeView.scale else { return }; noticeView.scale = newValue; setNeedsDisplay() }
  }
  var player = tr("PLAYER") { didSet { if oldValue != player { setNeedsDisplay() } } }
  /// The player line is a name from elsewhere (a game's label for this player) or the app's
  /// English Player: capitals by the name rule (`L10n.Catalog.nameIsTheLanguages`). Otherwise it
  /// is the app's words or the player's own name, in the app language's capitals (ELİF).
  var playerIsName = false { didSet { if oldValue != playerIsName { setNeedsDisplay() } } }
  private var shownPlayer: String { L10n.current.playerLine(player, isName: playerIsName, keeping: L10n.englishNames) }
  var connection = "" { didSet { if oldValue != connection { setNeedsDisplay() } } }
  var diagnosticCode: String? { didSet { if oldValue != diagnosticCode { setNeedsDisplay() } } }
  var onStatus: (() -> Void)? { didSet { noticeView.opensDetails = onStatus != nil } }
  var hint = "" { didSet { if oldValue != hint { setNeedsDisplay() } } }
  /// The hint is the computer's or game's own words: English capitals, as sent.
  var hintFromGame = false { didSet { if oldValue != hintFromGame { setNeedsDisplay() } } }
  var menu: LCDMenu? {
    didSet {
      scroll = 0; hold(0); setNeedsDisplay()
      // A finger never drags the highlight of a game's own list.
      gestureRecognizers?.forEach { $0.isEnabled = menu?.isGames != true }
    }
  }
  /// The home's big words (no menu, message or practice game is on the glass then).
  var prompt: LCDPrompt? { didSet { if oldValue != prompt { setNeedsDisplay() } } }
  /// Where SCAN QR sits on the controller this glass is set in, asked when the words are drawn
  /// (after the controller has laid itself out).
  var scanKeyDirection: (() -> LCDPrompt.Toward)?
  var practiceKeyDirection: (() -> LCDPrompt.Toward)?
  /// The key that plays on the last computer from the home, as the controller this glass is set
  /// in paints it (asked when the words are drawn).
  var homeKey: (() -> LCDKey?)?
  /// A live readout drawn as segmented bars (the wheel's steering and pedals, the flight's
  /// attitude and throttle). Shown instead of the status lines; messages and menus still win.
  struct Gauge: Equatable {
    var label: String
    /// -1...1 when signed (a centre notch), 0...1 otherwise.
    var value: Double
    var signed = false
  }
  var gauges: [Gauge]? { didSet { if oldValue != gauges { setNeedsDisplay() } } }
  /// Game text replaces gauges/status. Menus and local messages still take priority.
  var gameLines: [String]? { didSet { if oldValue != gameLines { setNeedsDisplay() } } }
  /// The wide display of a game's own dash shows the game's lines centred, the first the largest.
  var dashReadout = false { didSet { if oldValue != dashReadout { setNeedsDisplay() } } }
  var keepsConnectionHeader = false { didSet { if oldValue != keepsConnectionHeader { setNeedsDisplay() } } }
  /// Remote keeps connection summaries compact; game feedback warnings appear at game start.
  private var centreArrow = false
  var centre = RemoteCentreResult() {
    didSet {
      let previousArrow=centreArrow
      centreArrow = !centre.centred && centre.tiltOff <= (centreArrow ? 18 : 12) && centre.still
      if oldValue.centred != centre.centred || previousArrow != centreArrow || (oldValue.headingOff>0) != (centre.headingOff>0) {setNeedsDisplay()}
    }
  }
  var centrePrompt = "" { didSet { if oldValue != centrePrompt {setNeedsDisplay()} } }
  /// No CENTER lamp: the game has the phone pointed at the screen, not held upright.
  var hidesCentre = false { didSet { if oldValue != hidesCentre {setNeedsDisplay()} } }
  var remoteStatus = false {
    didSet {
      noticeView.paintsBacklight = !remoteStatus; noticeView.smallestWholeSize = remoteStatus ? 11 : nil
      setNeedsLayout(); refreshNotice(); setNeedsDisplay()
    }
  }
  /// A practice game drawn on the screen (no computer needed); redrawn by its owner.
  var practice: PracticeGame? {
    didSet {
      spokenGame = nil
      if practice == nil { accessibilityTraits = .staticText }
      refreshNotice(); setNeedsDisplay()
    }
  }
  private var spokenGame: (Int32, PkPhase, Int32, Int32)?
  var practiceDrag: ((UIPanGestureRecognizer) -> Void)?
  /// Small text at the top right of the gauges (for example TILT or DRAG).
  var gaugeTag = "" { didSet { if oldValue != gaugeTag { setNeedsDisplay() } } }
  var linkStatus = ControllerLinkStatus() { didSet { if oldValue != linkStatus { setNeedsDisplay() } } }
  private var message: String?, messageToken = 0
  private var scroll = 0, blink = true, timer: Timer?
  private var rowRects: [Int: CGRect] = [:]

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    contentMode = .redraw
    isAccessibilityElement = true
    accessibilityTraits = .staticText
    accessibilityIdentifier = "lcd"
    addSubview(noticeView)
    noticeView.onDetails = { [weak self] in self?.onStatus?() }; noticeView.opensDetails = false
    refreshNotice()
    // Drag on the screen to move through a long menu, a row per notch.
    addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
    timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
      Task { @MainActor in
        // On a game's own list nothing blinks: it is drawn again only when it changes.
        guard let self, self.menu?.isGames != true, self.menu != nil || self.message != nil else { return }
        self.blink.toggle()
        self.setNeedsDisplay()
      }
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  /// Shows a message for a moment, over whatever the screen was showing. A game's or computer's
  /// own words (`fromGame`) keep English capitals; the app's take its language's, and the
  /// `names` in them (a computer's: "Forgot {0}") the name rule's.
  func say(_ text: String, seconds: Double = 2.6, fromGame: Bool = false, names: [String] = []) {
    message = fromGame ? text.uppercased() : text.shownUppercased(naming: names)
    messageToken += 1
    let token = messageToken
    flash()
    refreshNotice()
    setNeedsDisplay()
    guard seconds.isFinite else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      guard let self, self.messageToken == token else { return }
      self.message = nil
      self.refreshNotice()
      self.setNeedsDisplay()
    }
  }
  func clearMessage() {
    message = nil
    messageToken += 1
    refreshNotice()
    setNeedsDisplay()
  }
  private func refreshNotice() {
    // The Remote reads every connection and game notice on this glass in full (what happened and
    // what to do), as the other controllers do. Only motion codes stay off it: the motion LCD
    // below spells those out.
    var next = (noticesSuspended || remoteStatus && notice?.isMotion == true ? nil : notice) ?? message.map { LCDNotice(text:$0) }
    if practice != nil && menu == nil { next = nil }
    if remoteStatus, let words = next?.remoteText { next?.text = words }
    let shownBefore = !noticeView.isHidden
    noticeView.style = style
    noticeView.notice = onNotice == nil ? next : nil
    onNotice?(next)
    // The Remote's notice has no backlight of its own, so the status rows under it go and come
    // back with it.
    if remoteStatus && shownBefore != !noticeView.isHidden { setNeedsDisplay() }
    updateAccessibility()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    // The Remote's glass sits inside a 7-point bezel: its notice keeps the status rows' margins
    // (the code where REMOTE is, the words from the first row down).
    noticeView.frame = remoteStatus ? bounds.insetBy(dx: 2, dy: 5) : bounds
  }
  func flash() {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let pulse = CABasicAnimation(keyPath: "opacity")
    pulse.fromValue = 0.35
    pulse.toValue = 1
    pulse.duration = 0.25
    layer.add(pulse, forKey: "flash")
  }

  // MARK: Navigation (from the controller's buttons)

  func move(_ delta: Int) {
    guard let menu, !menu.rows.isEmpty else { return }
    let next = ((menu.cursor + delta) % menu.rows.count + menu.rows.count) % menu.rows.count
    guard next != menu.cursor else { return }
    menu.cursor = next
    blink = true
    Haptics.shared.tick()
    setNeedsDisplay()
  }
  /// Runs the selected row's action.
  private func perform(_ delta: Int) {
    guard let menu, menu.rows.indices.contains(menu.cursor) else { return }
    if message != nil { clearMessage() }
    Haptics.shared.play(.small)
    menu.rows[menu.cursor].action(delta)
    setNeedsDisplay()
  }
  /// A or START: a choice is accepted as it is and the next row is selected; any other row opens.
  func confirm() {
    guard let menu, menu.rows.indices.contains(menu.cursor) else { return }
    if menu.rows[menu.cursor].adjustable {
      if message != nil { clearMessage() }
      move(1)
    } else {
      perform(1)
    }
  }
  /// Left and right: change a choice, or jump a shelf in a sectioned list. Other rows ignore them.
  func adjust(_ delta: Int) {
    guard let menu else { return }
    if menu.shelfNavigation {
      let from = menu.cursor
      menu.moveShelf(delta)
      guard menu.cursor != from else { return }
      blink = true
      Haptics.shared.tick()
      setNeedsDisplay()
      return
    }
    guard menu.rows.indices.contains(menu.cursor), menu.rows[menu.cursor].adjustable else { return }
    perform(delta)
  }
  /// Holding left or right on a bar keeps stepping it: the first repeat after a moment, then
  /// quickly, and five steps at a time once held a while (LookColour's repeat). `delta` 0 lets go.
  private var repeatTimer: Timer?, repeatDelta = 0, repeatSince: CFTimeInterval = 0
  func hold(_ delta: Int) {
    repeatTimer?.invalidate(); repeatTimer = nil; repeatDelta = 0
    guard delta != 0, let menu, menu.rows.indices.contains(menu.cursor), menu.rows[menu.cursor].repeats else { return }
    repeatDelta = delta; repeatSince = CACurrentMediaTime()
    scheduleRepeat(after: LookColour.repeatDelay)
  }
  private func scheduleRepeat(after seconds: Double) {
    let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.repeatStep() } }
    RunLoop.main.add(timer, forMode: .common)
    repeatTimer = timer
  }
  private func repeatStep() {
    guard repeatDelta != 0, let menu, menu.rows.indices.contains(menu.cursor), menu.rows[menu.cursor].repeats else { return hold(0) }
    let fast = CACurrentMediaTime() - repeatSince >= LookColour.repeatAfter
    menu.rows[menu.cursor].action(repeatDelta * (fast ? LookColour.repeatFast : 1))
    setNeedsDisplay()
    scheduleRepeat(after: LookColour.repeatEvery)
  }
  /// A row of a game's own list was picked: it shows as chosen at once, and the game hears which. The list
  /// may have changed since that row was shown; then nothing is chosen.
  private func choose(_ row: Int, titled title: String) {
    guard let menu, let onChoose = menu.onChoose, menu.rows[safe: row]?.title == title else { return }
    menu.cursor = row
    PressFeedback.press(.small)
    setNeedsDisplay()
    onChoose(row)
  }
  func goBack() {
    guard let back = menu?.back else { return }
    Haptics.shared.play(.small)
    back()
  }

  private var dragged: CGFloat = 0, dragMoves = 0
  @objc private func drag(_ pan: UIPanGestureRecognizer) {
    if practice != nil, menu == nil { practiceDrag?(pan); return }
    guard menu != nil else { return }
    if pan.state == .began {
      dragged = 0
      dragMoves = 0
    }
    dragged += pan.translation(in: self).y
    pan.setTranslation(.zero, in: self)
    let notch = line * 0.6
    while abs(dragged) >= notch {
      move(dragged < 0 ? 1 : -1)
      dragMoves += 1
      dragged += dragged < 0 ? notch : -notch
    }
    // A quick flick that never reached a notch still moves a couple of rows.
    if pan.state == .ended, dragMoves == 0 {
      let velocity = pan.velocity(in: self).y
      if abs(velocity) > 150 { move(velocity < 0 ? 2 : -2) }
    }
  }
  private var touchStart: CGPoint?
  /// The row of a game's own list that the finger went down on.
  private var touchedRow: (index: Int, title: String)?
  private func row(at p: CGPoint) -> Int? { rowRects.first { $0.value.contains(p) }?.key }
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    touchStart = touches.first?.location(in: self)
    touchedRow = nil
    if let menu, menu.isGames, message == nil, let start = touchStart, let index = row(at: start), let touched = menu.rows[safe: index] { touchedRow = (index, touched.title) }
  }
  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchStart = nil; touchedRow = nil }
  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let p = touches.first?.location(in: self), let start = touchStart else { return }
    let touched = touchedRow
    touchStart = nil; touchedRow = nil
    // A row of a game's own list is chosen when the finger lifts on the row it went down on. When the list
    // scrolled or changed under the finger, that row is gone and nothing is chosen.
    if let touched, message == nil, row(at: p) == touched.index { return choose(touched.index, titled: touched.title) }
    // Only a tap picks a row; a drag scrolls.
    guard hypot(p.x - start.x, p.y - start.y) < 10 else { return }
    if let practice, menu == nil { practice.tap(p, in: bounds); return }
    if diagnosticCode != nil, menu == nil || p.y < line { onStatus?(); return }
    if menu == nil, message == nil, practice == nil, let action = prompt?.action { Haptics.shared.play(.small); action(); return }
    guard let menu else { onStatus?(); return }
    if message != nil { clearMessage(); return }
    guard !menu.isGames, let row = self.row(at: p) else { return }
    let selected = menu.cursor == row
    if !selected {
      menu.cursor = row
      Haptics.shared.tick()
      setNeedsDisplay()
    }
    if selected {
      if menu.rows[row].adjustable { adjust(p.x < bounds.midX ? -1 : 1) } else { perform(1) }
    }
  }

  // MARK: Drawing

  private static let pocketInk = [
    "#d6e2b0", "#b7c88e", "#90a66e", "#637c50", "#3b5239", "#1a281f", "#f7f6dc", "#db483b", "#8c2930",
    "#ef903c", "#f8cf5a", "#4b92c4", "#2a4778", "#92d8d0", "#f1c097", "#86563b", "#5ca84b", "#be638c"
  ].map(UIColor.hex)
  private static let pocketRGB = CGColorSpace(name: CGColorSpace.sRGB)!

  private func drawPractice(_ ctx: CGContext, _ game: PracticeGame) {
    let w = Int(pk_width()), h = Int(pk_height())
    // Copy only the small source bitmap. The core reuses its buffer on the next frame.
    let pixels = Data(bytes: pk_rgba(), count: w * h * 4)
    guard let provider = CGDataProvider(data: pixels as CFData),
          let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: Self.pocketRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
    ctx.saveGState()
    ctx.interpolationQuality = .none
    ctx.translateBy(x: 0, y: bounds.height)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: bounds)
    ctx.restoreGState()
    let z = bounds.width / CGFloat(w)
    for i in 0..<pk_words() {
      guard let word = pk_word_at(i)?.pointee else { continue }
      let line = game.sentence(tr(String(cString: pk_word(Int32(word.id))), Int(word.number)).shownUppercased)
      let size = CGFloat(word.size) * z, width = CGFloat(word.width) * z
      let align: NSTextAlignment = Int(word.align) == PK_MIDDLE ? .center : Int(word.align) == PK_RIGHT_EDGE ? .right : .left
      let left = CGFloat(word.x) * z - (align == .center ? width / 2 : align == .right ? width : 0)
      let rect = CGRect(x: left, y: CGFloat(word.y) * z - size * 0.1, width: width, height: size * 1.2)
      text(ctx, line, rect, size: size, align: align, color: Self.pocketInk[safe: Int(word.color)], bold: word.size > 8)
    }
    Paint.inner(ctx, CGPath(rect: bounds, transform: nil), offset: CGSize(width: 0, height: 1.5), blur: 3, color: UIColor.black.withAlphaComponent(0.5), keep: true)
    // The bot's score changes in the background while the player browses the shelf.
    let shelf = game.phase == PK_SHELF
    let state = (game.choice, game.phase, shelf ? 0 : pk.score, pk_words())
    if let spokenGame, spokenGame == state { return }
    spokenGame = state
    accessibilityTraits = shelf && pk_count() > 1 ? [.button, .adjustable] : .button
    accessibilityLabel = tr(String(cString: pk_game_name(game.choice)))
    accessibilityValue = shelf ? game.sentence(tr(String(cString: pk_game_how(game.choice))), spoken: true) : ([tr("SCORE"), String(pk.score)] + paintedLines.map(\.text)).joined(separator: " ")
  }

  override func accessibilityIncrement() { practice?.tap(CGPoint(x: bounds.maxX - 1, y: bounds.midY), in: bounds) }
  override func accessibilityDecrement() { practice?.tap(CGPoint(x: bounds.minX, y: bounds.midY), in: bounds) }

  override func accessibilityActivate() -> Bool {
    guard let practice, menu == nil else { return super.accessibilityActivate() }
    practice.tap(CGPoint(x: bounds.midX, y: bounds.midY), in: bounds)
    return true
  }

  override func draw(_ rect: CGRect) {
    paintedLines.removeAll(keepingCapacity:true)
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    // The Remote's glass paints an inner shadow, measured in this context's points.
    Paint.begin(ctx)
    let w = bounds.width, h = bounds.height
    if let practice, menu == nil {
      drawPractice(ctx, practice)
      return
    }
    // Backlight and pixel grid.
    ctx.setFillColor(style.back.cgColor)
    ctx.fill(bounds)
    if remoteStatus { RemoteGlass.paint(bounds,in:ctx,back:style.back,ink:style.ink) }
    else { Paint.linear(ctx, CGPath(rect: bounds, transform: nil), [UIColor.white.withAlphaComponent(style.glow ? 0.04 : 0.12), .clear], from: .zero, to: CGPoint(x: 0, y: h)) }
    rowRects = [:]
    if remoteStatus && !noticeView.isHidden {
      // A notice on the Remote reads on the bare glass: it covers the status rows and an open
      // list (a computer's studio while it waits for LET IN), as the other controllers' notices
      // cover theirs with their own backlight.
    } else if let menu {
      if menu.isGames { drawGameMenu(ctx, menu) } else { drawMenu(ctx, menu) }
    } else if let prompt {
      drawPrompt(ctx, prompt)
    } else {
      drawStatus(ctx)
    }
    if !remoteStatus {
      ctx.setFillColor(style.ink.withAlphaComponent(style.glow ? 0.05 : 0.07).cgColor)
      let s = noticeView.scale
      for y in stride(from: CGFloat(0), to: h, by: 2 * s) { ctx.fill(CGRect(x: 0, y: y, width: w, height: 0.5 * s)) }
      // Glass reflection.
      Paint.linear(ctx, CGPath(rect: bounds, transform: nil), [UIColor.white.withAlphaComponent(0.10), UIColor.white.withAlphaComponent(0), UIColor.white.withAlphaComponent(0.04)], from: .zero, to: CGPoint(x: w, y: h), locations: [0, 0.45, 1])
    }
    // A message or the menu first; then the game's readout when it shows one, so VoiceOver reads
    // what the screen shows.
    accessibilityLabel = menu.map { $0.shownTitle + ", " + ($0.rows[safe: $0.cursor]?.shownTitle ?? "") + (MenuBar.showsVersion($0) ? ", " + MenuBar.spoken(tr("Version")) : "") }
      ?? (practice == nil ? prompt.map { [$0.title, $0.detail, spokenFooter($0)].filter { !$0.isEmpty }.joined(separator: ", ") } : nil)
      ?? (remoteStatus ? (noticeView.isHidden ? remoteLines : [tr("REMOTE"),player]).joined(separator:", ") : gameLines.flatMap { $0.isEmpty ? nil : ((keepsConnectionHeader ? [player, connection] : []) + $0).joined(separator: ", ") } ?? player + ", " + connection)
    accessibilityValue = linkStatus.accessibleStatus + (diagnosticCode.map { " · " + $0 } ?? "")
    updateAccessibility()
  }
  /// VoiceOver (and UI tests) see each menu row as a button (a choice as adjustable), and a
  /// message as text.
  private final class RowElement: UIAccessibilityElement {
    var activate: (() -> Void)?
    var step: ((Int) -> Void)?
    override func accessibilityActivate() -> Bool { activate?(); return true }
    override func accessibilityIncrement() { step?(1) }
    override func accessibilityDecrement() { step?(-1) }
  }
  private func updateAccessibility() {
    if !noticeView.isHidden {
      accessibilityElements = [noticeView]
    } else if let menu {
      // A list that has just opened is drawn a moment later: until then these are the places of the
      // list before it, which may have been longer.
      accessibilityElements = rowRects.filter { menu.rows.indices.contains($0.key) }.sorted { $0.key < $1.key }.map { index, rect in
        let e = RowElement(accessibilityContainer: self), row = menu.rows[index]
        e.accessibilityLabel = menu.spoken(index)
        e.accessibilityHint = row.shownHelp
        if index == menu.cursor { e.accessibilityValue = linkStatus.accessibleStatus }
        e.accessibilityIdentifier = "lcd-row"
        var traits: UIAccessibilityTraits = row.adjustable ? .adjustable : .button
        if index == menu.cursor { traits.insert(.selected) }
        e.accessibilityTraits = traits
        e.accessibilityFrameInContainerSpace = rect
        e.activate = { [weak self] in
          if menu.isGames { self?.choose(index, titled: row.title); return }
          let selected = menu.cursor == index
          menu.cursor = index
          if selected && !row.adjustable { self?.perform(1) } else { self?.setNeedsDisplay() }
        }
        if row.adjustable {
          e.step = { [weak self] delta in
            menu.cursor = index
            self?.adjust(delta)
          }
        }
        return e
      }
      if menu.isGames {
        let title = UIAccessibilityElement(accessibilityContainer: self)
        title.accessibilityLabel = menu.shownTitle
        title.accessibilityIdentifier = "lcd-title"
        title.accessibilityTraits = .header
        title.accessibilityFrameInContainerSpace = CGRect(x: 0, y: 0, width: bounds.width, height: line)
        accessibilityElements?.insert(title, at: 0)
      }
    } else {
      accessibilityElements = nil
    }
    isAccessibilityElement = noticeView.isHidden && menu == nil
  }
  /// Menu rows: big enough to read at arm's length (Kaan, 18 Dec 2026: "the LCD font being too
  /// small"), and still four to a glass; the list scrolls for the rest.
  private var line: CGFloat {
    guard let menu else { return max(13, bounds.height / 4.2) }
    // A game's list is short: its rows are as tall as the glass allows, as in the browser controller.
    if menu.isGames { return min(max(62, bounds.height / 9), bounds.height / max(5.4, min(8.2, CGFloat(menu.rows.count) + 3.15))) }
    // A finger's 44 points or more where the screen has room; a small screen still fits the title
    // bar and the selected row.
    return min(50, bounds.height / 7.6)
  }
  private func font(_ size: CGFloat, bold: Bool = true) -> UIFont { Theme.pixel(size, bold: bold) }
  /// The size, at most `base` and at least 60 % of it, at which `s` fits `width`, so a long line
  /// ("NEARBY SERVER · 120 MS") shrinks before it is squeezed.
  private func fitted(_ s: String, _ base: CGFloat, _ width: CGFloat) -> CGFloat {
    let natural = (s as NSString).size(withAttributes: [.font: font(base)]).width
    return natural <= width ? base : max(base * 0.6, base * width * 0.99 / natural)
  }
  /// The direction a line is laid out in. The app's own words follow the phone's language (an Urdu sentence that
  /// starts with "QR" still reads from the right); a game's own words take the direction of their first letter, so an English
  /// "83 KM/H G3 TILT ON" keeps its speed in front and "NITRO [####]" its bar behind on an Arabic, Hebrew, Persian or
  /// Urdu phone, as the game wrote them.
  static func writingDirection(game: Bool) -> NSWritingDirection { game ? .natural : L10n.writingDirection }
  /// Wrap first, then fit the complete text to its glass without ellipses. [game]: a game's or computer's own words.
  @discardableResult
  private func text(_ ctx: CGContext, _ s: String, _ rect: CGRect, size: CGFloat, align: NSTextAlignment = .left, color: UIColor? = nil, bold: Bool = true, maxLines: Int = 1, game: Bool = false) -> CGRect {
    let style = NSMutableParagraphStyle()
    style.alignment = align
    style.baseWritingDirection = Self.writingDirection(game: game)
    style.lineBreakMode = .byClipping
    let ink = color ?? self.style.ink
    let metric = max(1.2,font(size,bold:bold).lineHeight/max(0.001,size))
    let fit: ControllerGeometry.WrappedText
    if remoteStatus && menu == nil {
      // Status rows keep their readable point size, including long player names.
      let width = (s as NSString).size(withAttributes:[.font:font(size,bold:bold)]).width
      fit = .init(lines:[s],size:size,scaleX:min(1,rect.width/max(1,width)),lineHeight:size*metric)
    } else {
      fit = ControllerGeometry.fitWrappedText(s,width:rect.width,height:rect.height*1.2/metric,size:size,maxLines:maxLines) {
        ($0 as NSString).size(withAttributes:[.font:self.font($1,bold:bold)]).width
      }
    }
    let attrs: [NSAttributedString.Key: Any] = [.font: font(fit.size, bold: bold), .foregroundColor: ink, .paragraphStyle: style]
    ctx.saveGState()
    if self.style.glow && (practice == nil || menu != nil) { ctx.setShadow(offset: .zero, blur: 5, color: ink.withAlphaComponent(0.8).cgColor) }
    let scale = fit.scaleX, lineHeight = fit.size*metric
    let top = rect.midY-CGFloat(fit.lines.count)*lineHeight/2
    ctx.translateBy(x:rect.minX,y:0); ctx.scaleBy(x:scale,y:1)
    for (index,line) in fit.lines.enumerated() {
      let measured = (line as NSString).size(withAttributes:attrs)
      let y = top+CGFloat(index)*lineHeight+(lineHeight-measured.height)/2
      (line as NSString).draw(in:CGRect(x:0,y:y,width:rect.width/scale+0.01,height:measured.height),withAttributes:attrs)
      let width = measured.width*scale
      let x = align == .center ? rect.midX-width/2 : align == .right ? rect.maxX-width : rect.minX
      paintedLines.append(InkLine(text:line,rect:CGRect(x:x,y:y,width:width,height:measured.height),box:rect,size:fit.size,bold:bold))
    }
    ctx.restoreGState()
    return rect
  }
  /// What a screen reader hears for the home's last line: the key's name before the words.
  private func spokenFooter(_ prompt: LCDPrompt) -> String {
    guard !prompt.footer.isEmpty else { return "" }
    guard prompt.footerKey, let key = homeKey?() else { return prompt.footer }
    return key.name + ": " + prompt.footer
  }
  /// A key picture is this many times the size of the words beside it, with this much room after it.
  static let keySpan: CGFloat = 1.3, keyGap: CGFloat = 0.35
  /// A key's picture `d` tall, centred on `c`: its cap (a circle, or a capsule round a long word
  /// such as the flight's FIRE, its letters as tall as a single letter's) and its mark, in
  /// proportion to the real key.
  private func keyArt(_ key: LCDKey, center c: CGPoint, diameter d: CGFloat) -> (cap: CGPath, mark: CGPath) {
    let r = d / 2, font = Paint.rounded(r * 1.02, .heavy)
    let mark: CGPath
    switch key.mark {
    case .legend(.text(let word)): mark = Paint.glyphs(word, font: font, center: c)
    case .legend(.shape(let shape)): mark = FaceShapePath.outline(shape, center: c, letterFont: font)
    case .icon(let icon): mark = icon.outline(center: c, radius: r, stroke: FaceShapePath.stem(font))
    }
    let wide = max(d, mark.boundingBoxOfPath.width + d * 0.6)
    return (CGPath(roundedRect: CGRect(x: c.x - wide / 2, y: c.y - r, width: wide, height: d), cornerWidth: r, cornerHeight: r, transform: nil), mark)
  }
  /// Paints a key's picture: its colour as if printed under the glass (15 % of the glass's own
  /// colour in it), a hairline of ink round it and its own letter, shape or icon in its ink. On a
  /// backlit glass it glows in its colour.
  private func drawKey(_ ctx: CGContext, _ key: LCDKey, center c: CGPoint, diameter d: CGFloat) {
    let art = keyArt(key, center: c, diameter: d)
    ctx.saveGState()
    if style.glow { ctx.setShadow(offset: .zero, blur: d * 0.4, color: key.cap.withAlphaComponent(0.8).cgColor) }
    ctx.addPath(art.cap); ctx.setFillColor(key.cap.mix(style.back, 0.15).cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(art.cap); ctx.setStrokeColor(style.ink.withAlphaComponent(0.35).cgColor); ctx.setLineWidth(max(0.5, d * 0.05)); ctx.strokePath()
    ctx.addPath(art.mark); ctx.setFillColor(key.ink.cgColor); ctx.fillPath()
  }
  /// A centred line of words and key pictures, fitted the way `text` fits a line: smaller (down
  /// to 60 %), then narrower, never cut.
  private func line(_ ctx: CGContext, _ given: [LCDPiece], _ rect: CGRect, size base: CGFloat, bold: Bool = true) {
    let pieces = L10n.isRightToLeft ? LCDPiece.mirrored(given) : given
    func advances(_ size: CGFloat) -> [CGFloat] {
      pieces.map {
        switch $0 {
        case .words(let words): return (words as NSString).size(withAttributes: [.font: font(size, bold: bold)]).width
        case .key(let key): return keyArt(key, center: .zero, diameter: size * Self.keySpan).cap.boundingBoxOfPath.width + size * Self.keyGap
        }
      }
    }
    var size = base, total = advances(size).reduce(0, +)
    if total > rect.width { size = max(base * 0.6, base * rect.width * 0.99 / total); total = advances(size).reduce(0, +) }
    let scale = min(1, rect.width / max(1, total)), widths = advances(size)
    let ink = font(size, bold: bold), attrs: [NSAttributedString.Key: Any] = [.font: ink, .foregroundColor: style.ink]
    let left = rect.midX - total * scale / 2
    // Keys sit on the middle of the capitals, not of the line box (which leaves room below).
    let lineHeight = ("A" as NSString).size(withAttributes: attrs).height
    let keyY = rect.midY - lineHeight / 2 + ink.ascender - ink.capHeight / 2
    var x = left
    for (piece, width) in zip(pieces, widths) {
      switch piece {
      case .words(let words):
        let measured = (words as NSString).size(withAttributes: attrs)
        ctx.saveGState()
        if style.glow { ctx.setShadow(offset: .zero, blur: 5, color: style.ink.withAlphaComponent(0.8).cgColor) }
        ctx.translateBy(x: x, y: 0); ctx.scaleBy(x: scale, y: 1)
        (words as NSString).draw(at: CGPoint(x: 0, y: rect.midY - measured.height / 2), withAttributes: attrs)
        ctx.restoreGState()
      case .key(let key):
        // The gap is on the side of the key's word.
        let d = size * Self.keySpan * scale, gap = size * Self.keyGap * scale, w = width * scale - gap
        drawKey(ctx, key, center: CGPoint(x: x + (L10n.isRightToLeft ? gap : 0) + w / 2, y: keyY), diameter: d)
      }
      x += width * scale
    }
    let words = LCDPiece.text(given).split(separator: " ").joined(separator: " ")
    paintedLines.append(InkLine(text: words, rect: CGRect(x: left, y: rect.midY - size * 0.65, width: total * scale, height: size * 1.3), box: rect, size: size, bold: bold))
  }
  /// Segmented bars, like a racing dash: signed gauges take a row each (with a centre notch),
  /// plain gauges share the last row. Unlit segments stay faintly visible, as on a real LCD.
  private func drawGauges(_ ctx: CGContext, _ gauges: [Gauge]) {
    let w = bounds.width, h = bounds.height, pad = w * 0.05
    let signed = gauges.filter(\.signed), plain = gauges.filter { !$0.signed }
    let headerRows = connection.isEmpty ? 1 : 2
    let rows = headerRows + signed.count + (plain.isEmpty ? 0 : 1)
    let rowH = h / CGFloat(rows), label = max(7,rowH * (rows <= 3 ? 0.5 : 0.42))
    text(ctx, shownPlayer, CGRect(x: pad, y: 0, width: w * 0.49, height: rowH), size: label * 1.1,maxLines:2)
    if !gaugeTag.isEmpty {
      text(ctx, gaugeTag.shownUppercased, CGRect(x: w * 0.55, y: 0, width: w * 0.45 - pad, height: rowH), size: label, align: .right, color: style.ink.withAlphaComponent(0.75), bold: false)
    }
    func bar(_ g: Gauge, _ frame: CGRect) {
      let labelW = g.label.isEmpty ? 0 : max(frame.width * (g.signed ? 0.2 : 0.3),(g.label.shownUppercased as NSString).size(withAttributes:[.font:font(label)]).width + 4)
      text(ctx, g.label.shownUppercased, CGRect(x: frame.minX, y: frame.minY, width: labelW, height: frame.height), size: label)
      let track = CGRect(x: frame.minX + labelW, y: frame.midY - frame.height * 0.24, width: frame.width - labelW, height: frame.height * 0.48)
      let count = g.signed ? 21 : 12, gap = max(1.5, track.width * 0.012)
      let seg = (track.width - gap * CGFloat(count - 1)) / CGFloat(count)
      ctx.saveGState()
      if style.glow { ctx.setShadow(offset: .zero, blur: 4, color: style.ink.withAlphaComponent(0.7).cgColor) }
      for i in 0..<count {
        let lit: Bool
        if g.signed {
          let centre = count / 2, reach = Int((abs(g.value) * Double(centre)).rounded())
          lit = i == centre || (g.value < 0 ? (i < centre && i >= centre - reach) : (i > centre && i <= centre + reach))
        } else {
          lit = i < Int((g.value * Double(count)).rounded())
        }
        let isNotch = g.signed && i == count / 2
        let r = CGRect(x: track.minX + CGFloat(i) * (seg + gap), y: track.minY - (isNotch ? track.height * 0.25 : 0), width: seg, height: track.height * (isNotch ? 1.5 : 1))
        ctx.setFillColor(style.ink.withAlphaComponent(lit ? 1 : 0.1).cgColor)
        ctx.fill(r)
      }
      ctx.restoreGState()
    }
    if !connection.isEmpty {
      text(ctx,connection.shownUppercased,CGRect(x:pad,y:rowH,width:w-pad*2,height:rowH),size:label,maxLines:2)
    }
    var y = rowH*CGFloat(headerRows)
    for g in signed {
      bar(g, CGRect(x: pad, y: y, width: w - pad * 2, height: rowH))
      y += rowH
    }
    if !plain.isEmpty {
      let each = (w - pad * 2 - pad * CGFloat(plain.count - 1)) / CGFloat(plain.count)
      for (i, g) in plain.enumerated() { bar(g, CGRect(x: pad + CGFloat(i) * (each + pad), y: y, width: each, height: rowH)) }
    }
  }
  /// One, two or three lines, as large as they fit the glass.
  private func drawDashReadout(_ ctx: CGContext, _ lines: [String]) {
    var rows = lines.prefix(3).map { $0.trimmingCharacters(in: .whitespaces) }
    while rows.last?.isEmpty == true { rows.removeLast() }
    guard !rows.isEmpty else { return }
    // Each line's part of the height, and how much of that part its letters may fill.
    let parts: [[CGFloat]] = [[1], [0.6, 0.4], [0.4, 0.3, 0.3]], fills: [[CGFloat]] = [[0.62], [0.74, 0.66], [0.72, 0.7, 0.7]]
    let shares = parts[rows.count - 1], most = fills[rows.count - 1]
    let room = bounds.width * 0.93
    var top: CGFloat = 0
    for (i, line) in rows.enumerated() {
      let row = bounds.height * shares[i], full = row * most[i], wide = (line as NSString).size(withAttributes: [.font: font(full)]).width
      let size = wide > room ? full * room / wide * 0.99 : full
      text(ctx, line, CGRect(x: bounds.width * 0.035, y: top + size * 0.04, width: room, height: row), size: size, align: .center, game: true)
      top += row
    }
  }
  private func drawStatus(_ ctx: CGContext) {
    if remoteStatus { drawRemoteStatus(ctx); return }
    if let lines = gameLines, dashReadout {
      drawDashReadout(ctx, lines)
      accessibilityLabel = lines.joined(separator: ", ")
      return
    }
    if let lines = gameLines {
      let w = bounds.width, inset: CGFloat = keepsConnectionHeader ? 7 : 0
      let height = max(1,bounds.height-2*inset), header = keepsConnectionHeader ? height*0.5 : 0
      let row = (height-header) / 3, pad = w * 0.05
      if keepsConnectionHeader {
        text(ctx, shownPlayer, CGRect(x: pad, y: inset, width: w-2*pad, height: header*0.5), size: header*0.26,maxLines:2)
        text(ctx, connection.shownUppercased, CGRect(x: pad, y: inset+header*0.5, width: w-2*pad, height: header*0.5), size: header*0.26,maxLines:2)
      }
      let natural = lines.prefix(3).map { ($0 as NSString).size(withAttributes: [.font: font(row * 0.58)]).width }.max() ?? 1
      // 20 characters fit on the gamepad's small LCD; 1 % to spare, so an exact fit is not cut by rounding.
      let size = max(row * 0.26, min(row * 0.58, row * 0.58 * (w - 2 * pad) * 0.99 / max(1, natural)))
      for (i, line) in lines.prefix(3).enumerated() {
        text(ctx, line, CGRect(x: pad, y: inset+header+CGFloat(i) * row, width: w - 2 * pad, height: row), size: size, game: true)
      }
      accessibilityLabel = lines.joined(separator: ", ")
      return
    }
    accessibilityLabel = [player, connection, hint].joined(separator: ", ")
    if let gauges, !gauges.isEmpty { return drawGauges(ctx, gauges) }
    let w = bounds.width, h = bounds.height, pad = w * 0.06
    let name = shownPlayer, route = connection.shownUppercased
    if w > h * 3 {
      text(ctx, name, CGRect(x: pad, y: h * 0.08, width: w - pad * 2, height: h * 0.46), size: fitted(name, h * 0.36, w - pad * 2), align: .center)
      text(ctx, route, CGRect(x: pad, y: h * 0.56, width: w - pad * 2, height: h * 0.32), size: fitted(route, h * 0.2, w - pad * 2), align: .center)
      return
    }
    text(ctx, name, CGRect(x: pad, y: h * 0.08, width: w - pad * 2, height: h * 0.34), size: fitted(name, h * 0.2, w - pad * 2), align: .center)
    text(ctx, route, CGRect(x: pad, y: h * 0.44, width: w - pad * 2, height: h * 0.22), size: fitted(route, h * 0.115, w - pad * 2), align: .center)
    if !hint.isEmpty {
      text(ctx, hintFromGame ? hint.uppercased() : hint.shownUppercased, CGRect(x: pad, y: h * 0.68, width: w - pad * 2, height: h * 0.22), size: h * 0.095, align: .center, color: style.ink.withAlphaComponent(0.7), bold: false, game: hintFromGame)
    }
  }
  private var remoteLines: [String] {
    let playing = linkStatus.state == .connected || linkStatus.state == .slow
    // A code never stands in for its words here: a connection or game notice covers these rows
    // with its full text (refreshNotice), and the motion LCD spells out motion codes.
    if !playing { return [tr("REMOTE"),player,linkStatus.state == .connecting ? tr("CONNECTING") : tr("NO GAME CONNECTED"),tr("MENU → SCAN QR")] }
    let route = connection.components(separatedBy:" · ").filter { $0 != "—" }.joined(separator:" · ")
    return [tr("REMOTE"),player,route.isEmpty ? linkStatus.meaning : route]+Array((gameLines ?? []).prefix(3))
  }
  private func drawRemoteStatus(_ ctx: CGContext) {
    let pad: CGFloat = 12, width = bounds.width-2*pad
    let lines = remoteLines
    // The mode's word sets its own slot (REMOTE fits 36 points, EL KUMANDASI needs twice that);
    // the CENTER lamp and the player follow it.
    let mode = tr("REMOTE"), modeWidth = min(width*0.4,max(36,ceil((mode as NSString).size(withAttributes:[.font:font(10)]).width)))
    let lampX = pad+modeWidth+7
    text(ctx,mode,CGRect(x:pad,y:10,width:modeWidth,height:12),size:10)
    text(ctx,shownPlayer,CGRect(x:lampX+79,y:10,width:width-(lampX-pad)-86,height:12),size:10,align:.right)
    let arrow = centreArrow
    let word = centre.centred ? tr("CENTERED") : arrow ? (centre.headingOff>0 ? "← " + tr("CENTER?") : tr("CENTER?") + " →") : tr("CENTER")
    let lamp = CGRect(x:lampX,y:10,width:75,height:12)
    if centre.centred && !hidesCentre {
      // Lit: an inverted plate, the same as on the big LCD below. Unlit it is a ghost segment.
      let wide = (word as NSString).size(withAttributes:[.font:font(9)]).width
      ctx.setFillColor(style.ink.cgColor); ctx.fill(CGRect(x:lamp.minX-4,y:lamp.minY-2,width:min(lamp.width,wide)+8,height:16).integral)
    }
    if !hidesCentre { text(ctx,word,lamp,size:9,align:.left,color:centre.centred ? style.back : style.ink.withAlphaComponent(arrow ? 1 : 0.18)) }
    if !centre.centred && !centrePrompt.isEmpty && notice == nil {
      text(ctx,centrePrompt,CGRect(x:pad,y:78,width:width,height:12),size:10,bold:false)
    }
    let rows = Array(lines.dropFirst(2))
    // While playing, the rows after the route are the game's own lines: English capitals.
    let playing = linkStatus.state == .connected || linkStatus.state == .slow
    for (index,line) in rows.enumerated() {
      let y: CGFloat = index == 0 ? 24 : 38+CGFloat(index-1)*12
      text(ctx,playing && index > 0 ? line.uppercased() : line.shownUppercased,CGRect(x:pad,y:y,width:width,height:12),size:10,bold:false,game:playing && index > 0)
    }
  }
  /// The home's words: the title as large as one line of the glass allows, the detail at 70 % of
  /// it on up to two lines, an optional footer, all centred; and a steady arrow pointing out of
  /// the glass at the key to press (the key's own ring is what moves).
  /// `value` whole when it fits `width`, otherwise the split into two lines whose longer line is shortest.
  static func evenLines(_ value: String, width: CGFloat, measure: (String) -> CGFloat) -> [String] {
    let units = ControllerGeometry.wrapUnits(value)
    guard units.count > 1, measure(value) > width else { return [value] }
    func join(_ part: ArraySlice<ControllerGeometry.WrapUnit>) -> String {
      part.enumerated().map { ($0.offset > 0 && !$0.element.glue ? " " : "") + $0.element.text }.joined()
    }
    let splits = (1..<units.count).map { [join(units[..<$0]), join(units[$0...])] }
    return splits.min { max(measure($0[0]), measure($0[1])) < max(measure($1[0]), measure($1[1])) } ?? [value]
  }
  private func drawPrompt(_ ctx: CGContext, _ prompt: LCDPrompt) {
    let w = bounds.width, h = bounds.height
    let inset: CGFloat = remoteStatus ? 8 : 0, pad = max(6, w * 0.05)
    let toward = prompt.pointsAtPracticeKey ? practiceKeyDirection?() ?? .none : prompt.pointsAtScanKey ? scanKeyDirection?() ?? .none : .none
    var below: CGFloat?, above: CGFloat?
    if case .down(let x) = toward { below = x }
    if case .up(let x) = toward { above = x }
    let arrowRoom: CGFloat = toward == .left || toward == .right ? min(w * 0.13, 30) : 0
    let arrowH: CGFloat = below == nil && above == nil ? 0 : max(9, min(h * 0.14, 16))
    let box = CGRect(x: pad + (toward == .right ? 0 : arrowRoom), y: inset + h * 0.05 + (above == nil ? 0 : arrowH), width: w - pad * 2 - arrowRoom, height: h - inset * 2 - h * 0.1 - arrowH)
    let title = prompt.title.shownUppercased(naming: prompt.names), detail = prompt.detail.shownUppercased(naming: prompt.names), footer = prompt.footer.shownUppercased(naming: prompt.names)
    var t = fitted(title, min(30, box.height * 0.36), box.width), detailLines = 0
    func stack() -> CGFloat {
      let d = t * 0.7, natural = (detail as NSString).size(withAttributes: [.font: font(d, bold: false)]).width
      detailLines = detail.isEmpty ? 0 : natural <= box.width ? 1 : 2
      return t * 1.2 + (detailLines > 0 ? t * 0.3 + CGFloat(detailLines) * d * 1.3 : 0) + (footer.isEmpty ? 0 : t * 0.4 + t * 0.6 * 1.4)
    }
    var total = stack()
    while total > box.height && t > 7 { t -= 0.5; total = stack() }
    var y = box.minY + (box.height - total) / 2
    text(ctx, title, CGRect(x: box.minX, y: y, width: box.width, height: t * 1.2), size: t, align: .center)
    let titleMid = y + t * 0.6
    y += t * 1.2
    if detailLines > 0 {
      let d = t * 0.7, height = CGFloat(detailLines) * d * 1.3
      y += t * 0.3
      // Two even lines, not a long one over a short one: ON YOUR GAME / OR COMPUTER.
      let measure = { (line: String) in (line as NSString).size(withAttributes: [.font: self.font(d, bold: false)]).width }
      let lines = detailLines == 2 ? Self.evenLines(detail, width: box.width, measure: measure) : [detail]
      // One sentence, one size: the longer line's, where a language needs more than the width.
      let widest = lines.map(measure).max() ?? 0, size = widest > box.width ? d * box.width * 0.99 / widest : d
      for (i, line) in lines.enumerated() {
        text(ctx, line, CGRect(x: box.minX, y: y + CGFloat(i) * d * 1.3, width: box.width, height: d * 1.3), size: size, align: .center, bold: false)
      }
      y += height
    }
    if !footer.isEmpty {
      y += t * 0.4
      ctx.setFillColor(style.ink.withAlphaComponent(0.3).cgColor)
      ctx.fill(CGRect(x: box.minX + box.width * 0.1, y: y - t * 0.2, width: box.width * 0.8, height: 1))
      let rect = CGRect(x: box.minX, y: y, width: box.width, height: t * 0.6 * 1.4)
      if prompt.footerKey, let key = homeKey?() { line(ctx, [.key(key), .words(footer)], rect, size: t * 0.6) }
      else { text(ctx, footer, rect, size: t * 0.6, align: .center) }
    }
    guard toward != .none else { return }
    let s = max(5, min(arrowRoom > 0 ? arrowRoom * 0.3 : arrowH * 0.45, 9)), path = CGMutablePath()
    if let x = below {
      // Under the words, straight above the key, pointing down at it.
      let c = CGPoint(x: min(w - pad - s, max(pad + s, w * x)), y: box.maxY + arrowH * 0.5)
      path.addLines(between: [CGPoint(x: c.x, y: c.y + s * 0.75), CGPoint(x: c.x - s, y: c.y - s * 0.5), CGPoint(x: c.x + s, y: c.y - s * 0.5)])
    } else if let x = above {
      let c = CGPoint(x: min(w - pad - s, max(pad + s, w * x)), y: box.minY - arrowH * 0.45)
      path.addLines(between: [CGPoint(x: c.x, y: c.y - s * 0.75), CGPoint(x: c.x - s, y: c.y + s * 0.5), CGPoint(x: c.x + s, y: c.y + s * 0.5)])
    } else {
      let margin = pad + arrowRoom * 0.4, dx = toward == .right ? -s : s
      let c = CGPoint(x: toward == .right ? w - margin : margin, y: titleMid)
      path.addLines(between: [CGPoint(x: c.x - dx * 0.75, y: c.y), CGPoint(x: c.x + dx * 0.5, y: c.y - s), CGPoint(x: c.x + dx * 0.5, y: c.y + s)])
    }
    path.closeSubpath()
    ctx.saveGState()
    if style.glow { ctx.setShadow(offset: .zero, blur: 5, color: style.ink.withAlphaComponent(0.8).cgColor) }
    ctx.addPath(path); ctx.setFillColor(style.ink.cgColor); ctx.fillPath()
    ctx.restoreGState()
  }
  private func drawMessage(_ ctx: CGContext, _ message: String) {
    let w = bounds.width, h = bounds.height, pad = w * 0.07
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byWordWrapping
    var size = h * 0.17
    var attrs: [NSAttributedString.Key: Any] = [.font: font(size), .foregroundColor: self.style.ink, .paragraphStyle: style]
    var box = (message as NSString).boundingRect(with: CGSize(width: w - pad * 2, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
    while box.height > h * 0.86 && size > 8 {
      size -= 1
      attrs[.font] = font(size)
      box = (message as NSString).boundingRect(with: CGSize(width: w - pad * 2, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
    }
    ctx.saveGState()
    if self.style.glow { ctx.setShadow(offset: .zero, blur: 5, color: self.style.ink.withAlphaComponent(0.8).cgColor) }
    (message as NSString).draw(in: CGRect(x: pad, y: (h - box.height) / 2, width: w - pad * 2, height: box.height), withAttributes: attrs)
    ctx.restoreGState()
  }
  /// The selected row's help, or how to open a row, naming the key as the console prints it.
  func menuHelp(_ menu: LCDMenu) -> String {
    menu.rows[safe:menu.cursor]?.shownHelp ?? tr("Choose a row, then press OK.")
  }
  /// A colour bar on the glass (the look's colour pages): its colours left to right and a marker
  /// at `at` (0 to 1), framed in the row's ink; the marker's body is the row's background.
  private func drawBar(_ ctx: CGContext, _ r: CGRect, stops: [UIColor], at: CGFloat, ink: UIColor, glass: UIColor) {
    guard r.width > 0, stops.count > 1 else { return }
    let path = UIBezierPath(roundedRect: r, cornerRadius: r.height * 0.25).cgPath
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(Paint.gradient(stops, stops.indices.map { CGFloat($0) / CGFloat(stops.count - 1) }), start: CGPoint(x: r.minX, y: 0), end: CGPoint(x: r.maxX, y: 0), options: [])
    ctx.restoreGState()
    ctx.addPath(path); ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(max(1, r.height * 0.1)); ctx.strokePath()
    let x = r.minX + min(1, max(0, at)) * r.width
    for (width, colour) in [(max(1.5, r.height * 0.16), glass), (max(1, r.height * 0.08), ink)] {
      ctx.move(to: CGPoint(x: x, y: r.minY - r.height * 0.3)); ctx.addLine(to: CGPoint(x: x, y: r.maxY + r.height * 0.3))
      ctx.setStrokeColor(colour.cgColor); ctx.setLineWidth(width); ctx.strokePath()
    }
  }
  /// A game's own list, as the browser controller draws it: the bar counts only when rows are out of
  /// sight, and a row shows what the game gave it and nothing more. The words are the game's: they keep
  /// English capitals and their own direction, on every phone.
  private func drawGameMenu(_ ctx: CGContext, _ menu: LCDMenu) {
    let w = bounds.width, h = bounds.height, l = line, pad = max(6, w * 0.025), size = min(l * 0.52, (w - pad * 2) / 17)
    let foot = h - l * 2.1, count = menu.rows.count, room = max(1, Int((foot + 0.1 - l) / l))
    scroll = max(0, menu.cursor - 3)
    if menu.cursor >= scroll + room { scroll = menu.cursor - room + 1 }
    let shown = scroll..<min(count, scroll + room)
    ctx.setFillColor(style.ink.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: l))
    let title = menu.label?.uppercased() ?? menu.shownTitle.shownUppercased
    text(ctx, title + (shown.count < count ? " \(menu.cursor + 1)/\(count)" : ""), CGRect(x: pad, y: 0, width: w - pad * 2, height: l), size: size, align: .center, color: style.back, game: menu.label != nil)
    let right = w - pad - 10, gap: CGFloat = 8
    for index in shown {
      let row = menu.rows[index], chosen = index == menu.cursor, ink = chosen ? style.back : style.ink
      let y = l * CGFloat(index - scroll + 1), value = row.value?().uppercased() ?? ""
      rowRects[index] = CGRect(x: 0, y: y, width: w, height: l)
      if chosen { ctx.setFillColor(style.ink.cgColor); ctx.fill(CGRect(x: 2, y: y + 1, width: w - 12, height: l - 2)) }
      let valueWidth = value.isEmpty ? 0 : min(ceil((value as NSString).size(withAttributes: [.font: font(size * 0.92, bold: false)]).width) + 2, (right - pad - gap) * 0.44)
      text(ctx, "\(index + 1) " + row.shownTitle.uppercased(), CGRect(x: pad, y: y, width: right - pad - valueWidth - gap, height: l), size: size, color: ink, game: true)
      if !value.isEmpty { text(ctx, value, CGRect(x: right - valueWidth, y: y, width: valueWidth, height: l), size: size * 0.92, align: .right, color: ink, bold: false, game: true) }
    }
    if shown.count < count {
      let track = h - l * 3.1
      ctx.setFillColor(style.ink.withAlphaComponent(0.2).cgColor); ctx.fill(CGRect(x: w - 5, y: l, width: 3, height: track))
      ctx.setFillColor(style.ink.cgColor); ctx.fill(CGRect(x: w - 5, y: l + track * CGFloat(scroll) / CGFloat(count), width: 3, height: max(4, track * CGFloat(shown.count) / CGFloat(count))))
    }
    ctx.setFillColor(style.ink.withAlphaComponent(1.0 / 3).cgColor); ctx.fill(CGRect(x: pad, y: foot, width: w - pad * 2, height: 1))
    if let help = menu.rows[safe: menu.cursor]?.shownHelp {
      text(ctx, help.uppercased(), CGRect(x: pad, y: foot + l * 0.15, width: w - pad * 2, height: l * 1.12), size: size * 0.85, align: .center, bold: false, maxLines: 3, game: true)
    }
    line(ctx, menu.navigationPieces, CGRect(x: pad, y: h - l * 0.8, width: w - pad * 2, height: l * 0.76), size: size * 0.82, bold: false)
  }
  private func drawMenu(_ ctx: CGContext, _ menu: LCDMenu) {
    let w = bounds.width, h = bounds.height, l = line, pad = max(6,w*0.025)
    // Seventeen characters across the glass: longer titles shrink or wrap rather than all rows
    // being small.
    let size = min(l*0.52,(w-pad*2)/17), footer = h-l*2.1
    ctx.setFillColor(style.ink.cgColor)
    ctx.fill(CGRect(x:0,y:0,width:w,height:l))
    let heading = menu.shownTitle.shownUppercased(naming: menu.names) + (menu.asks ? "" : " \(menu.cursor+1)/\(menu.rows.count)"), rtl = L10n.isRightToLeft
    if MenuBar.showsVersion(menu) {
      let small = size*0.82
      let tagWidth = ceil((MenuBar.versionTag as NSString).size(withAttributes:[.font:font(small,bold:false)]).width)+2
      let slot = MenuBar.slots(left:pad,right:w-pad,versionWidth:tagWidth,gap:8,rightToLeft:rtl)
      func across(_ r: ClosedRange<CGFloat>) -> CGRect { CGRect(x:r.lowerBound,y:0,width:r.upperBound-r.lowerBound,height:l) }
      text(ctx,heading,across(slot.title),size:size,align:rtl ? .right : .left,color:style.back)
      text(ctx,MenuBar.versionTag,across(slot.version),size:small,align:rtl ? .left : .right,color:style.back,bold:false)
    } else {
      text(ctx,heading,CGRect(x:pad,y:0,width:w-pad*2,height:l),size:size,align:.center,color:style.back)
    }
    struct Item { let index: Int, y: CGFloat, heading: String? }
    func place(_ start: Int) -> [Item] {
      var y = l, section = "", items = [Item]()
      for index in start..<menu.rows.count {
        let row = menu.rows[index], heading = row.section.isEmpty || row.section == section ? nil : row.section
        let extra: CGFloat = heading == nil ? 0 : l*0.5
        if y+extra+l > footer+0.1 { break }
        items.append(Item(index:index,y:y,heading:heading))
        y += extra+l; section = row.section
      }
      return items
    }
    scroll = max(0,menu.cursor-3)
    var items = place(scroll)
    while scroll < menu.cursor && !items.contains(where: { $0.index == menu.cursor }) { scroll += 1; items = place(scroll) }
    for item in items {
      let index = item.index, row = menu.rows[index]
      var y = item.y
      if let heading = item.heading {
        let shelf = row.sectionLabel ?? tr(heading)
        text(ctx,shelf,CGRect(x:pad,y:y,width:w-pad*2,height:l*0.5),size:size*0.72,align:rtl ? .right : .left)
        ctx.setFillColor(style.ink.withAlphaComponent(0.25).cgColor)
        let x = pad+(L10n.isEnglish ? CGFloat(heading.count)*size*0.7 : (shelf as NSString).size(withAttributes:[.font:font(size*0.72)]).width)+8
        ctx.fill(CGRect(x:rtl ? pad+8 : x,y:y+l*0.25,width:max(0,w-pad-x-8),height:1))
        y += l*0.5
      }
      let r = CGRect(x:0,y:y,width:w,height:l), selected = index == menu.cursor, ink = selected ? style.back : style.ink
      rowRects[index] = r
      if selected { ctx.setFillColor(style.ink.cgColor); ctx.fill(r.insetBy(dx:2,dy:1).inset(by:UIEdgeInsets(top:0,left:0,bottom:0,right:8))) }
      let right = w-pad-10, room = right-pad, gap: CGFloat = 8
      // Right to left, the row reads from the right: its name there, its value at the left. The
      // glass itself (scroll bar, swatch order, a colour bar) keeps its place.
      func across(_ a: CGFloat, _ b: CGFloat) -> CGRect { CGRect(x:rtl ? pad+right-b : a,y:y,width:b-a,height:l) }
      if let bar = row.bar?() {
        // A bar takes the value's place, between the arrows when the row is chosen.
        let bw = (room-gap)*0.5, arrow = selected ? size*0.9 : 0, area = across(right-bw,right)
        text(ctx,"\(index+1) \(row.shownTitle.shownUppercased(naming: row.names))",across(pad,pad+room-bw-gap),size:size,align:rtl ? .right : .left,color:ink)
        if selected {
          // Right-to-left text turns these two characters round, so they change places there.
          text(ctx,rtl ? "›" : "‹",CGRect(x:area.minX,y:y,width:arrow,height:l),size:size*0.92,align:.left,color:ink,bold:false)
          text(ctx,rtl ? "‹" : "›",CGRect(x:area.maxX-arrow,y:y,width:arrow,height:l),size:size*0.92,align:.right,color:ink,bold:false)
        }
        drawBar(ctx,CGRect(x:area.minX+arrow,y:y+l*0.3,width:bw-arrow*2,height:l*0.4),stops:bar.stops,at:bar.at,ink:ink,glass:selected ? style.ink : style.back)
        continue
      }
      let value = (row.value?()).map { row.valueIsPlayerName ? L10n.playerCapitals($0) : $0.shownUppercased } ?? (menu.asks ? "" : tr("OPEN"))
      let shown = selected && row.adjustable ? "‹ "+value+" ›" : value
      let vw = min(ceil((shown as NSString).size(withAttributes:[.font:font(size*0.92,bold:false)]).width)+2,(room-gap)*0.44)
      let swatches=row.swatches?() ?? []
      let title="\(index+1) \(row.shownTitle.shownUppercased(naming: row.names))"
      // A row with one swatch (a look's colour slot) keeps the swatch's room beside its value.
      let titleWidth=swatches.isEmpty ? room-vw-gap-(row.swatch == nil ? 0 : l*0.5+gap) : min(room*0.28,ceil((title as NSString).size(withAttributes:[.font:font(size)]).width)+2)
      text(ctx,title,across(pad,pad+titleWidth),size:size,align:rtl ? .right : .left,color:ink)
      if !swatches.isEmpty {
        let start=pad+(rtl ? vw : titleWidth)+gap, available=max(1,right-(rtl ? titleWidth : vw)-gap-start)
        let step=available/CGFloat(swatches.count), side=min(size,step*0.78)
        for (i,color) in swatches.enumerated() {let box=CGRect(x:start+CGFloat(i)*step,y:y+(l-side)/2,width:side,height:side)
          ctx.setFillColor(color.cgColor);ctx.fill(box);ctx.setStrokeColor(ink.cgColor);ctx.stroke(box,width:row.selectedSwatch?()==i ? 2 : 0.5)}
      }
      if let colour = row.swatch?() {
        // The slot's colour, just before its value.
        let side = l*0.5, shownWidth = value.isEmpty ? 0 : min(ceil((shown as NSString).size(withAttributes:[.font:font(size*0.92,bold:false)]).width)+2,(room-gap)*0.44)
        let edge = right-shownWidth-(shownWidth > 0 ? gap : 0), place = across(edge-side,edge)
        let box = CGRect(x:place.minX,y:y+(l-side)/2,width:side,height:side), path = UIBezierPath(roundedRect:box,cornerRadius:side*0.2).cgPath
        ctx.addPath(path);ctx.setFillColor(colour.cgColor);ctx.fillPath()
        ctx.addPath(path);ctx.setStrokeColor(ink.cgColor);ctx.setLineWidth(max(1,side*0.08));ctx.strokePath()
        if shownWidth > 0 { text(ctx,shown,across(right-shownWidth,right),size:size*0.92,align:rtl ? .left : .right,color:ink,bold:false) }
        continue
      }
      text(ctx,shown,across(right-vw,right),size:size*0.92,align:rtl ? .left : .right,color:ink,bold:false)
    }
    let track = h-l*3.1
    ctx.setFillColor(style.ink.withAlphaComponent(0.2).cgColor); ctx.fill(CGRect(x:w-5,y:l,width:3,height:track))
    ctx.setFillColor(style.ink.cgColor); ctx.fill(CGRect(x:w-5,y:l+track*CGFloat(scroll)/CGFloat(max(1,menu.rows.count)),width:3,height:max(4,track*CGFloat(items.count)/CGFloat(max(1,menu.rows.count)))))
    ctx.setFillColor(style.ink.withAlphaComponent(0.35).cgColor); ctx.fill(CGRect(x:pad,y:footer,width:w-pad*2,height:1))
    let help = menuHelp(menu).shownUppercased
    let area = CGRect(x:pad,y:footer+l*0.15,width:w-pad*2,height:l*1.12)
    // A long help text gets smaller letters until all of it fits above the key hints; it is never cut off.
    text(ctx,help,area,size:size*0.78,align:.center,bold:false,maxLines:3)
    line(ctx,menu.navigationPieces,CGRect(x:pad,y:h-l*0.82,width:w-pad*2,height:l*0.76),size:size*0.82,bold:false)
  }
}
