import UIKit

/// What the controller's own LCD says before a game is joined. QR first: the glass says SCAN QR
/// CODE in big letters, with a blinking arrow at the lit SCAN QR key (SELECT's place; VIEW's on
/// the Remote), and a tap on the words scans too. START is ENTER CODE, the accept key (A, or Cross
/// with shapes; the Remote's main key) plays on the computer this phone used last, drawn on the
/// glass as that key, and MENU opens everything else (Kaan, 18 Dec 2026: the five-row list in
/// small type was too hard to read, and scanning has to be impossible to miss).
@MainActor final class PairingBay {
  /// `waiting` shows the game's own title (`isName`: in capitals by the name rule) or the app's words.
  enum Mode: Equatable { case pair, code, waiting(String, isName: Bool = false) }
  var onScan: (() -> Void)?
  var onEnterCode: (() -> Void)?
  var onLeave: (() -> Void)?
  var onComputers: (() -> Void)?
  var onSettings: (() -> Void)?
  var onPractice: (() -> Void)?
  var offersPractice = false { didSet { if oldValue != offersPractice { touched() } } }
  private var idle: Timer?
  private var showingPractice = false

  func hold() { idle?.invalidate(); idle = nil }
  func touched() {
    hold()
    if showingPractice { showingPractice = false; if active { refresh() } }
    if active && mode == .pair && offersPractice { scheduleHint(after: 6) }
  }
  private func scheduleHint(after seconds: Double) {
    idle = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.active, self.mode == .pair, self.offersPractice else { return }
        self.showingPractice.toggle()
        self.refresh()
        self.scheduleHint(after: 4)
      }
    }
  }

  var onHelp: (() -> Void)?
  /// How many computers this phone remembers; with any, the menu offers them.
  var computers = 0 { didSet { if oldValue != computers && active { refresh() } } }
  /// The computer this phone played on last: the accept key plays on it again.
  var lastComputer: String? { didSet { if oldValue != lastComputer && active { refresh() } } }
  private(set) var mode = Mode.pair
  /// True while the pairing words own the LCD.
  private(set) var active = false
  private weak var screen: LCDScreen?
  private var shown: LCDPrompt?
  init(screen: LCDScreen) { self.screen = screen }
  /// Moves the words onto another controller's LCD (gamepad, wheel, flight or Remote).
  func attach(_ next: LCDScreen) {
    guard screen !== next else { return }
    clear()
    screen = next
    if active { refresh() }
  }

  func show(_ next: Mode) {
    active = true
    setMode(next)
  }
  func hide() {
    active = false
    touched()
    clear()
  }
  private func clear() {
    if let shown, screen?.prompt == shown { screen?.prompt = nil }
    shown = nil
  }
  func setMode(_ next: Mode) {
    if next == .code {
      mode = .pair
      if active { refresh() }
      onEnterCode?()
      return
    }
    mode = next
    touched()
    if active { refresh() }
  }
  /// Puts the words back on the screen (after a settings menu closes, for example).
  func refresh() {
    guard active else { return }
    let next: LCDPrompt
    switch mode {
    case .pair where showingPractice:
      next = LCDPrompt(title: tr("NO COMPUTER HERE?"), detail: tr("PRESS PRACTICE"), pointsAtPracticeKey: true) { [weak self] in self?.onPractice?() }
    case .pair, .code:
      next = LCDPrompt(title: tr("Scan QR code"), detail: Newcomer.here ? Newcomer.home : tr("on your game or computer"),
        footer: lastComputer.map { tr("play on {0}", $0) } ?? "", footerKey: lastComputer != nil, pointsAtScanKey: true,
        names: lastComputer.map { [$0] } ?? []) { [weak self] in self?.onScan?() }
    case .waiting(let game, let isName):
      // As before, the one thing to do here is leave: a tap on the glass does it.
      next = LCDPrompt(title: game, detail: tr("Waiting for the game"), footer: tr("Tap here to leave"), names: isName ? [game] : []) { [weak self] in self?.onLeave?() }
    }
    shown = next
    screen?.prompt = next
  }
  /// `names` are the names in the app's words ("CONNECTING TO {0}"): capitals by the name rule.
  func say(_ text: String, seconds: Double = 2.6, fromGame: Bool = false, names: [String] = []) { screen?.say(text, seconds: seconds, fromGame: fromGame, names: names) }
  /// `player` is the pad's player line; `isName` when it is the game's label for the player.
  func connected(_ player: String, isName: Bool = false) {
    screen?.say(tr("{0} · connected", player), seconds: 1.8, names: isName ? [player] : [])
    Theme.success()
  }
}
