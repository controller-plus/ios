import Foundation

/// One choice shared by the LCD menu and the computer's settings panel.
@MainActor struct ControllerSetting {
  let id: String, title: String, help: String
  let options: [[String]]
  let read: () -> String
  let write: (String) -> Void
  var permitted: (String) -> Bool = { _ in true }
  var display: (() -> String)?
  var reportedValue: (() -> String)?
  var tone: LCDMenu.Tone = .normal
  var custom: String?
  var looks: (() -> [[String:String]])?
  /// `title`, `help` and the option names are reported to a computer in English. On the glass
  /// they are shown in the app's language; `shownHelp` for help made with values, and
  /// `namedOptions` for options that are names (finishes, saved looks), shown as they are.
  var shownHelp: String?
  var namedOptions = false
  /// An option's name as the glass shows it.
  func shownOption(_ name: String) -> String { namedOptions ? name : tr(name) }

  private var supportsCustom: Bool { id=="look-body" && custom=="color" || id=="look-buttons" && custom=="colors4" || id=="look-colours" && custom=="slots" }
  @discardableResult func apply(_ value: Any?, fromComputer: Bool = false) -> Bool {
    // Own colours arrive as their four entries; "designed" (an option) puts the look's own back.
    guard let value = value as? String, (options.contains(where: { $0[0] == value }) || supportsCustom && !value.isEmpty && ControllerLook.valid(id,value)),
      !fromComputer || value != "own" && permitted(value) else { return false }
    write(value)
    return true
  }
  var row: LCDMenu.Row {
    var row = LCDMenu.Row(title: title, value: {
      display?() ?? shownOption(options.first(where: { $0[0] == read() })?[1] ?? options[0][1])
    }, tone: tone, help: help) { delta in
      let index = options.firstIndex(where: { $0[0] == read() }) ?? 0
      _ = apply(options[(index + (delta < 0 ? -1 : 1) + options.count) % options.count][0])
    }
    row.helpLabel = shownHelp
    return row
  }
  var report: [String: Any]? {
    let allowed = options.filter { $0.count == 2 && $0[0] != "own" && permitted($0[0]) }
    func printable(_ text: String, _ max: Int) -> Bool {
      !text.isEmpty && text.utf16.count <= max && text.unicodeScalars.allSatisfy {
        ![.control, .format, .surrogate, .privateUse, .unassigned].contains($0.properties.generalCategory)
      }
    }
    guard id.range(of: "^[a-z][a-z0-9-]{0,31}$", options: .regularExpression) != nil,
      printable(title, 32), !allowed.isEmpty, allowed.count <= 96,
      allowed.allSatisfy({ $0.count == 2 && printable($0[0], 32) && printable($0[1], 48) }) else { return nil }
    // A locked finish can be previewed locally. It is never offered to the computer.
    let current=reportedValue?() ?? read()
    let value = allowed.contains(where: { $0[0] == current }) ? current : allowed[0][0]
    var result: [String:Any] = ["id":id,"title":title,"value":value,"options":allowed]
    if printable(help,160) { result["help"]=help }
    if id == "look-body",custom == "color" { result["custom"]=custom }
    if id == "look-buttons",custom == "colors4" { result["custom"]=custom }
    if id == "look-colours",custom == "slots" { result["custom"]=custom }
    if id == "finish",let looks { result["looks"]=looks() }
    return result
  }
}

/// The computer's settings panel: it reads and changes this phone's saved choices (sound,
/// vibration, motion, looks, layout). Negotiated per connection, and only with authority:
/// a remembered computer the player allowed on this phone (or one remembered before this rule),
/// or the player's Allow for the current connection. The host offering the panel, calling itself
/// a computer or naming itself is never consent. A game's own layout, mode and view requests
/// travel in its view frames instead; they last for that game and are never saved.
/// Resetting drops the offer, the authority, the peer and any pending report.
@MainActor final class ControllerSettingsChannel {
  enum Authority: Equatable {
    /// Nobody may read or change the saved settings.
    case none
    /// A remembered computer the player approved (by its id).
    case trusted(String)
    /// The player allowed this peer for the current connection only.
    case local(String)
  }
  var rows: () -> [[String: Any]] = { [] }
  var apply: (Any?) -> Void = { _ in }
  var send: ([String: Any]) -> Void = { _ in }
  /// A remembered computer offered the panel without the player's approval: ask on this phone.
  var onConsentNeeded: ((String) -> Void)?
  private(set) var offered = false
  private(set) var peer: String?
  private(set) var authority = Authority.none
  var enabled: Bool { offered && authority != .none }
  private var pending: Timer?

  /// `peer` is the remembered computer's id when this connection is authenticated as one;
  /// `trusted` is whether the player already approved it. Games and unremembered hosts get none.
  func welcome(_ offered: Any?, peer: String? = nil, trusted: Bool = false) {
    reset()
    self.offered = SurfaceModel.integer(offered) == 1
    self.peer = peer
    guard self.offered, let peer else { return }
    if trusted { authority = .trusted(peer); report() } else { onConsentNeeded?(peer) }
  }
  /// The connection became a remembered computer after its welcome (a later pairing).
  func identify(_ peer: String, trusted: Bool) {
    guard offered, authority == .none, self.peer == nil || self.peer == peer else { return }
    self.peer = peer
    if trusted { authority = .trusted(peer); report() } else { onConsentNeeded?(peer) }
  }
  /// The player's Allow on this phone. Only for the peer that is still connected and offering.
  @discardableResult func grant(_ peer: String) -> Bool {
    guard offered, self.peer == peer else { return false }
    if authority == .none { authority = .local(peer) }
    report()
    return true
  }
  func reset() {
    offered = false
    peer = nil
    authority = .none
    pending?.invalidate()
    pending = nil
  }
  func receive(_ set: Any?) {
    guard enabled else { return }
    apply(set)
    changed()
  }
  func changed() {
    guard enabled else { return }
    pending?.invalidate()
    pending = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.report() }
    }
  }
  private func report() {
    pending?.invalidate()
    pending = nil
    guard enabled else { return }
    send(["v": 1, "type": "settings", "settings": Array(rows().prefix(32))])
  }
  deinit { pending?.invalidate() }
}
