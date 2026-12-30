import Foundation

/// How a visit to the app went, for Usage data: which screens were open and for how long, how the
/// phone got into a game or why it did not, and why the game was over. Screens, modes and reasons
/// come from fixed lists. Never a game's name, an address, a typed code or anything a person wrote.
/// Every event and its fields: docs/reference.md › Visits and games.
@MainActor final class VisitLog {
  static var shared = VisitLog()
  /// How a connection began: a scanned code, a typed code, a link, or a computer this phone knows.
  enum Way: String { case qr, code, link, again }
  static let modes: Set<String> = ["gamepad", "wheel", "flight", "remote", "game", "trackpad", "keyboard", "deck"]
  static let screens = AnalyticsContext.screens.union(["trackpad", "keyboard", "deck", "name"])
  /// A path keeps its first screens and always ends on the last one.
  static let longestPath = 12

  typealias Sender = @MainActor (String, [String: Any]) -> Void
  private let send: Sender
  private let now: () -> Double
  init(send: @escaping Sender = { Analytics.shared.track($0, $1) },
       now: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
    self.send = send
    self.now = now
  }

  private struct Visit {
    let since: Double, first: Bool
    var path = [String](), joins = 0
    var outside: (screen: String, at: Double)?
  }
  /// From the scan, the typed code or the tap until the controller is up.
  private struct Attempt {
    let way: Way, desktop: Bool, asks: Bool
    var since: Double, code: String?, told = false
  }
  private struct Play {
    let desktop: Bool
    var mode: String, played = 0.0, since: Double?
    var dropped = false, hostGone = false, back = 0, pressed = false
  }
  private var visit: Visit?, attempt: Attempt?, play: Play?, visits = 0
  /// The last connection was to a computer: a game that goes on after the background has no new scan.
  private var desktop = false
  /// Something was pressed in that game before the app was put away.
  private var pressedBefore = false
  /// The status code on the screen now.
  private var shown: String?
  /// The game that ended last: what "Did it work?" is about.
  private var last: (mode: String, desktop: Bool)?

  // MARK: The visit

  /// The app came to the front. `newInstall`: this process is the install's first, and so is its first visit.
  func opened(newInstall: Bool = false) {
    guard visit == nil else { return }
    visit = Visit(since: now(), first: newInstall && visits == 0)
    visits += 1
    attempt?.since = now()
  }
  /// The screen that is open. Called a few times a second; only a change is kept.
  func see(_ screen: String) {
    guard Self.screens.contains(screen) else { return }
    if Self.modes.contains(screen) { play?.mode = screen }
    guard var v = visit, v.path.last != screen else { return }
    if v.path.count == Self.longestPath { v.path.removeLast() }
    if v.path.last != screen { v.path.append(screen) }
    visit = v
  }
  /// A key opens something outside the app. An app that goes to the background now went there.
  func leaves(for screen: String) { visit?.outside = (screen, now()) }
  /// The app goes to the background or is being closed.
  func closed(on screen: String) {
    guard visit != nil else { return }
    see(screen)
    if let outside = visit?.outside, now() - outside.at < 5 { see(outside.screen) }
    finish("app")
    giveUp(forGood: false)
    guard let v = visit else { return }
    visit = nil
    send("visit_end", ["rid": PerfLimits.rid(), "s": seconds(now() - v.since), "last": v.path.last ?? "unknown",
                       "first": v.first, "joins": v.joins, "path": v.path.joined(separator: ">")])
  }

  // MARK: Getting in

  /// A code was read or found, a link opened, or a known computer tapped. `asks`: the phone asks for
  /// a name before it connects, and calls this again with the answer.
  func trying(_ way: Way, desktop: Bool, asks: Bool = false) {
    if attempt?.asks == true { attempt = nil }
    left()
    self.desktop = desktop
    pressedBefore = false
    attempt = Attempt(way: way, desktop: desktop, asks: asks, since: now(), code: asks ? "name" : nil)
  }
  /// The status code on the screen, or nil when there is none.
  func status(_ code: String?) {
    shown = code
    if let code { attempt?.code = code }
  }
  /// The controller is up: the fields of the `join` event.
  func joined(route: String) -> [String: Any] {
    visit?.joins += 1
    var fields: [String: Any] = ["route": route, "kind": kind(desktop)]
    if let attempt { fields["by"] = attempt.way.rawValue; fields["ms"] = Int((max(0, now() - attempt.since) * 1000).rounded()) }
    attempt = nil
    return fields
  }
  /// Tried and never got in, with the last status code on the screen. Told once.
  private func giveUp(forGood: Bool) {
    guard let a = attempt else { return }
    if !a.told {
      send("join_fail", ["rid": PerfLimits.rid(), "by": a.way.rawValue, "kind": kind(a.desktop), "code": a.code ?? "none", "s": seconds(now() - a.since)])
    }
    // Back in front, the same attempt may still succeed.
    if forGood { attempt = nil } else { attempt?.told = true }
  }

  // MARK: The game

  /// The game or computer answers: a new game, or the same one after a break.
  func ready(mode: String) {
    guard var p = play else {
      play = Play(desktop: desktop, mode: Self.modes.contains(mode) ? mode : "gamepad", since: now(), pressed: pressedBefore)
      return
    }
    if p.dropped { p.dropped = false; p.back += 1 }
    if p.since == nil, !p.hostGone { p.since = now() }
    play = p
  }
  /// The connection broke and the phone keeps trying.
  func dropped() { pause(); play?.dropped = true }
  /// The game or computer left its room, or came back to it.
  func host(present: Bool) {
    guard let p = play else { return }
    if !present { pause(); play?.hostGone = true }
    else if p.hostGone { play?.hostGone = false; play?.back += 1; if !p.dropped { play?.since = now() } }
  }
  /// A button, key or stroke went to the game.
  func pressed() { if play?.pressed == false { play?.pressed = true } }
  /// The other side ended it: the game closed, or the computer removed this phone.
  func ended() { finish("closed") }
  /// The player left, or went on to something else.
  func left() { finish("left"); giveUp(forGood: true) }
  /// The answer to "Did it work?". Skip says nothing.
  func worked(_ yes: Bool) {
    guard let last else { return }
    send("worked", ["rid": PerfLimits.rid(), "mode": last.mode, "kind": kind(last.desktop), "yes": yes])
  }

  private func pause() {
    if let since = play?.since { play?.played += max(0, now() - since); play?.since = nil }
  }
  /// A game that was already gone was not left by the player, whatever closes it now.
  private func finish(_ why: String) {
    pause()
    guard let p = play else { return }
    play = nil
    last = (p.mode, p.desktop)
    pressedBefore = p.pressed
    var fields: [String: Any] = ["rid": PerfLimits.rid(), "mode": p.mode, "kind": kind(p.desktop), "s": seconds(p.played),
                                 "why": p.hostGone ? "closed" : p.dropped ? "lost" : why, "back": p.back, "input": p.pressed]
    if let shown { fields["code"] = shown }
    send("play_end", fields)
  }
  private func kind(_ desktop: Bool) -> String { desktop ? "desktop" : "game" }
  private func seconds(_ value: Double) -> Int { Int(max(0, value).rounded()) }
}
