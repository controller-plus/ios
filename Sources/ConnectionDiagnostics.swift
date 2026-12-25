import Foundation

/// Stable support codes. Text from a host is handled separately from local failures.
struct ConnectionIssue: Equatable {
  let code: String
  let text: String
  let action: String
  var level = "warning"
  var fromHost = false
  /// `text` and `action` stay English: they go to the journal and to problem reports. These are
  /// the same words in the app's language, shown on screen (nil: shown as they are, as a host's
  /// own words always are).
  var shownText: String? = nil
  var shownAction: String? = nil
  /// The names in the shown words (the computer's, a game's): drawn by the name rule
  /// (`L10n.Catalog.nameIsTheLanguages`) where the words are in capitals or on a page.
  var names: [String] = []
  var summary: String { "\(code) · \(text)" }
  var explanation: String { summary + (action.isEmpty ? "" : "\n\n" + action) }
  /// What the screen says: the words in the app's language.
  var displayText: String { shownText ?? text }
  var displayAction: String { shownAction ?? action }
  var shownSummary: String { "\(code) · \(displayText)" }
  var shownExplanation: String { shownSummary + (displayAction.isEmpty ? "" : "\n\n" + displayAction) }
  /// Keep the immediate state plain on the small glass; full recovery steps remain in Details.
  var lcdText: String { lcdText(remote: false) }
  /// The Remote has no SELECT to turn into DISCONNECT; its VIEW key becomes DISCONNECT while
  /// the game is gone, so its glass says the same as the other controllers'.
  func lcdText(remote: Bool) -> String {
    if fromHost { return text }
    switch code {
    case "G2": return displayText + "\n" + tr("Waiting for it to return.") + "\n" + tr("DISCONNECT leaves the room.")
    case "J5": return displayText + "\n" + displayAction
    default: return displayText + (displayAction.isEmpty ? "" : "\n"+displayAction)
    }
  }
  /// Matching codes belong only on the approval LCD, never in diagnostics or reports.
  var diagnosticExplanation: String {
    code == "J1" ? ConnectionIssue.make("J1").explanation : explanation
  }
  /// The same on screen (Connection details), in the app's language.
  var shownDiagnosticExplanation: String {
    code == "J1" ? ConnectionIssue.make("J1").shownExplanation : shownExplanation
  }
  /// English and shown words for a message from this app: `words("Waiting for {0}…", english: [name], shown: [name])`.
  private static func words(_ template: String, _ english: [Any] = [], shown: [Any]? = nil) -> (String, String) {
    (L10n.fill(template, english.map(L10n.describe), isolate: false), L10n.current.format(template, (shown ?? english).map(L10n.describe)))
  }

  var forComputer: ConnectionIssue {
    let entries: [String: (String, String)] = [
      "G1": ("Connected. Waiting for the computer’s controller.", "Keep Controller+ open on the computer."),
      "G2": ("The computer is not responding.", "Waiting for it to return. Press DISCONNECT to leave."),
      "J5": ("All controller slots on this computer are in use.", "Remove a phone on the computer, or try again later."),
      "C1": ("The computer could not accept this controller request.", "Check Controller+ on the computer, then try again."),
      "V3": ("This app cannot show the computer’s controller.", "Update Controller+ on this phone and the computer.")]
    let shown: [String: (String, String)] = [
      "G1": (tr("Connected. Waiting for the computer’s controller."), tr("Keep Controller+ open on the computer.")),
      "G2": (tr("The computer is not responding."), tr("Waiting for it to return. Press DISCONNECT to leave.")),
      "J5": (tr("All controller slots on this computer are in use."), tr("Remove a phone on the computer, or try again later.")),
      "C1": (tr("The computer could not accept this controller request."), tr("Check Controller+ on the computer, then try again.")),
      "V3": (tr("This app cannot show the computer’s controller."), tr("Update Controller+ on this phone and the computer."))]
    guard !fromHost, let entry = entries[code], let words = shown[code] else { return self }
    return ConnectionIssue(code: code, text: entry.0, action: entry.1, level: level, shownText: words.0, shownAction: words.1)
  }
  static func notice(_ raw: Any?) -> ConnectionIssue? {
    guard let v = raw as? [String: Any], let code = v["code"] as? String,
      code.range(of: "^[A-Z][0-9]{1,2}$", options: .regularExpression) != nil,
      let text = v["text"] as? String, !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, text.utf16.count <= 160,
      text.unicodeScalars.allSatisfy({ ![.control, .format].contains($0.properties.generalCategory) }),
      let level = v["level"] as? String, ["info", "warning", "error"].contains(level)
    else { return nil }
    return ConnectionIssue(code: code, text: text, action: "", level: level, fromHost: true)
  }
  static func server(_ raw: String, computer: String = "Your computer") -> ConnectionIssue {
    server(raw, computer: computer, message: nil)
  }
  static func server(_ raw: String, computer: String, message: String?) -> ConnectionIssue {
    let codes = ["invalid_qr": "S2", "unauthorized": "S3", "invalid_token": "S3", "invalid_resume": "S3", "token_rejected":"S3",
      "room_expired": "J4", "room_closed": "J4", "host_left":"J4", "closed":"J4", "kicked": "J2", "removed": "J2",
      "pairing_revoked": "J3", "unpaired":"J3", "moved": "J6", "resumed_elsewhere":"J6", "seat_moved":"J6", "room_full": "J5",
      "approval_refused":"J7", "refused":"J7", "denied":"J7", "app_update_required": "V1", "invalid_hello":"V1", "version_unsupported":"V1",
      "secure_phone_required": "D6", "computer_offline": "N5", "computer_not_found": "N5",
      "pending": "J1", "approval_required": "J1", "waiting_approval":"J1", "version_mismatch": "V1"]
    let code = codes[raw] ?? "C1"
    if code == "C1", let text = message?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text.utf16.count <= 512,
      text.unicodeScalars.allSatisfy({ ![.control, .format].contains($0.properties.generalCategory) }) {
      return ConnectionIssue(code: code, text: text, action: "", fromHost: true)
    }
    return make(code, computer: computer)
  }
  static func closed(_ code: Int, reason: String) -> ConnectionIssue? {
    switch code {
    case 4001,4005: return .make("J6")
    case 4003: return .make(reason.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() == "removed" ? "J2" : "S3")
    case 4004: return .make("J4")
    case 1009: return .make("V1")
    default: return nil
    }
  }
  /// `keys` names the Remote's two keys as they are drawn: A and B, or Cross and Circle.
  static func make(_ code: String, computer: String = "Your computer", attempt: Int = 1,
    step: String = "trying controller.plus", ping: Int? = nil, server: String = "controller.plus",
    keys: (a: String, b: String) = ("A", "B")) -> ConnectionIssue {
    // Each message twice from one template: in English (the journal, reports) and in the app's
    // language with the app's own values translated too (the screen).
    let you = computer == "Your computer"
    let shownComputer = you ? tr("Your computer") : computer
    let shownServer = server == "the server" ? tr("the server") : server
    let shownStep = ConnectionIssue.shownStep(step)
    let shownKeys = (a: FaceShape.shownName(keys.a), b: FaceShape.shownName(keys.b))
    typealias Words = (String, String)
    func w(_ template: String) -> Words { words(template) }
    func c(_ template: String) -> Words { words(template, [computer], shown: [shownComputer]) }
    func a(_ template: String) -> Words { words(template, [keys.a], shown: [shownKeys.a]) }
    let entries: [String: (Words, Words)] = [
      "S1": (w("The camera is off for Controller+."), w("Open Settings and allow Camera, or press ENTER CODE and type the code under the QR.")),
      "S2": (w("That is not a Controller+ code."), Newcomer.here ? w("Open controller.plus on your computer. Point your phone at the QR code on that page.") : w("Scan the code on the game or computer screen.")),
      "S3": (w("This code has expired."), w("Scan the code that is on the screen now.")),
      "S4": (w("Camera scanning is not available here."), w("Press ENTER CODE and type the code under the computer’s QR.")),
      "J1": (you ? w("Waiting for your computer to let you in.") : c("Waiting for {0} to let you in."), w("Click Let in next to this phone on the computer.")),
      "J2": (c("{0} removed this phone."), w("Scan its code to join again.")),
      "J3": (c("{0} forgot this phone."), w("Scan its code to play on it again.")),
      "J4": (w("The game or computer closed this room."), w("Open it again and scan its new code.")),
      "J5": (w("This game is full."), w("Ask the person running the game to remove a phone, or try again later.")),
      "J6": (w("This controller opened on another screen of this phone."), w("Continue there, or scan the current code to return here.")),
      "J7": (w("The computer did not let this phone in."), w("Ask the person at the computer, then scan its code to try again.")),
      "L1": (w("Local Network is off for Controller+."), w("This phone cannot reach your computer on this Wi-Fi. Open Settings › Privacy & Security › Local Network › Controller+ and allow access.")),
      "L2": (c("Could not reach {0} on this Wi-Fi."), w("Use the same Wi-Fi and allow Controller+ through the computer’s firewall. If you use a VPN, check that it allows local connections.")),
      "L3": (c("{0} has a new identity."), w("Scan its current code to trust this computer again.")),
      "L5": (w("The computer’s secure connection could not be verified."), w("Check the date on both devices, then scan the computer’s current code. Its certificate may have expired.")),
      "L4": (c("Connected through the server. Trying a direct connection to {0}."), w("Deck, Trackpad and Keyboard need the local connection.")),
      "N1": (w("This phone is offline."), w("Check Wi-Fi or mobile data. A direct connection can still work on your computer’s Wi-Fi.")),
      "N2": (words("Cannot reach {0}.", [server], shown: [shownServer]), w("Check the connection and your VPN; try again in a minute.")),
      "N3": (words("Reconnecting · attempt {0} · {1}.", [attempt, step], shown: [attempt, shownStep]), w("Keep Controller+ open on the computer and keep it awake.")),
      "N4": (ping.map { words("Slow connection: ping {0} ms.", [$0]) } ?? w("The connection is slow or unstable."), w("Move closer to the router, or use Wi-Fi.")),
      "N5": (c("{0} is not online."), w("Open Controller+ on it and keep the computer awake. This phone will reconnect.")),
      "N6": (words("Connecting · attempt {0} · {1}.", [attempt, step], shown: [attempt, shownStep]), w("Keep the game or Controller+ open on the computer.")),
      "N7": (w("Controller+ is paused in the background."), w("Return to the app to keep playing.")),
      "R1": (w("The computer’s link to the server is ready."), w("You can join from your phone.")),
      "R2": (w("The computer is connecting to the server."), w("Keep Controller+ open while it connects.")),
      "R3": (w("The computer is reconnecting to the server."), w("Check the computer’s internet connection.")),
      "R4": (w("The computer cannot reach the server."), w("Check its internet connection and try again.")),
      "R5": (w("The computer’s server link is off."), w("Turn it on in Controller+ on the computer.")),
      "D1": (c("{0} cannot press keys yet."), w("On the computer, allow Controller+ in System Settings › Privacy & Security › Accessibility.")),
      "D2": (c("{0} cannot make a gamepad, so gamepad buttons do nothing."), w("Choose keys for them in Controller+ on the computer.")),
      "D3": (c("{0} cannot press keys right now."), w("Quit and reopen Controller+ on the computer.")),
      "D4": (w("The computer’s local connection is blocked or busy."), w("Quit other copies of Controller+ or allow it through the firewall.")),
      "D5": (c("Waiting for {0} to allow the mouse and keyboard."), w("Click Allow next to this phone on the computer.")),
      "D6": (w("Deck, trackpad and keyboard need a direct connection."), w("Use the Controller+ app on the same Wi-Fi as the computer. Open Connection details if you are already on that Wi-Fi.")),
      "V1": (w("Update Controller+ to play this."), w("Install the latest Controller+ app on this phone.")),
      "V2": (c("Update Controller+ on {0} to use this."), w("Get the desktop app at controller.plus/downloads.")),
      "C1": (w("The game could not accept this controller request."), w("Check the computer or game, then try again.")),
      "G1": (w("Connected. Waiting for the game’s controller."), w("Keep the game open.")),
      "G2": (w("Game not responding."), w("Waiting for it to return. Press DISCONNECT to leave.")),
      "V3": (w("This app cannot show the requested controller."), w("Update Controller+. If it still happens, ask the game maker for a supported controller.")),
      "M1": (w("Motion needs your permission."), a("Allow Motion & Fitness in Settings, or drag to aim and press {0}.")),
      "M2": (w("Motion permission was not granted."), a("Allow Motion & Fitness in Settings, or drag to aim and press {0}.")),
      "M3": (w("Motion sensors are not available here."), words("Drag to aim, or use {0}, {1} and the optional stick.", [keys.a, keys.b], shown: [shownKeys.a, shownKeys.b])),
      "M4": (w("No motion readings are arriving."), a("Move the phone. If aim stays still, drag to aim and press {0}.")),
      "M5": (w("Motion is off."), a("Switch to Remote to enable motion, or use {0} and the optional stick.")),
    ]
    let entry = entries[code] ?? (w("The connection needs attention."), w("Open Connection details, or report the code below."))
    // The computer's own name, where the words hold it, follows the name rule where it is drawn.
    let named = !you && !computer.isEmpty && (entry.0.1.contains(computer) || entry.1.1.contains(computer))
    return ConnectionIssue(code: code, text: entry.0.0, action: entry.1.0,
      level: ["J1", "J6", "L4", "N6", "N7", "R1", "R2", "D2", "D5", "D6"].contains(code) ? "info" : "warning",
      shownText: entry.0.1, shownAction: entry.1.1, names: named ? [computer] : [])
  }
  /// The connection step as shown: "trying controller.plus" in the app's language.
  static func shownStep(_ step: String) -> String {
    switch step {
    case "trying controller.plus": return tr("trying controller.plus")
    case "trying the direct connection": return tr("trying the direct connection")
    case "trying the server": return tr("trying the server")
    default: return step
    }
  }
  /// What the computer says stops this phone's input reaching it: the desktop's `inputProblem`
  /// on this phone's row of the room state, as the shared code the computer shows on the phone's
  /// card. Nil when nothing is wrong (or the reason is one this phone cannot name).
  static func desktopProblem(_ raw: Any?, computer: String = "Your computer", os: String? = nil) -> ConnectionIssue? {
    let codes = ["helper": "D3", "accessibility": "D1", "system": "D1", "direct": "D6",
      "layout-approval": "D5", "system-approval": "D5", "gamepad": "D2", "old-app": "V1"]
    guard let kind = (raw as? [String: Any])?["code"] as? String, let code = codes[kind] else { return nil }
    let issue = make(code, computer: computer)
    // The Accessibility steps are a Mac's (only a Mac reports `accessibility`); other computers
    // name their own setting.
    if kind == "system", os != "macOS" {
      return ConnectionIssue(code: code, text: issue.text, action: "On the computer, allow Controller+ to press keys, then reopen it.", level: issue.level,
        shownText: issue.shownText, shownAction: tr("On the computer, allow Controller+ to press keys, then reopen it."), names: issue.names)
    }
    return issue
  }
}

enum DiagnosticPrivacy {
  /// Addresses are useful only on the local network. Never retain a URL's path, query or fragment.
  static func localAddress(_ host: String) -> String? {
    let h = host.lowercased()
    let parts = h.split(separator: ".").compactMap { Int($0) }
    if h == "localhost" || h == "::1" || h.hasSuffix(".local") || h.hasSuffix(".test") { return h }
    if parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }),
      parts[0] == 10 || parts[0] == 127 || parts[0] == 192 && parts[1] == 168 || parts[0] == 172 && (16...31).contains(parts[1]) { return h }
    if h.range(of: "^(fc|fd|fe80:)[a-f0-9:]+$", options: .regularExpression) != nil { return h }
    return nil
  }
  static func clean(_ text: String) -> String {
    var s = text
    // Reports never copy join links, identifiers, credential-shaped strings or public addresses,
    // including ones a host might put in its name or notice. Raw network errors are never logged.
    let patterns = [
      "(?i)(?:https?|wss?)://[^\\s<>]+", "(?i)(?:token|secret|proof|resume|nonce|pin|install[ _-]?id|pairing[ _-]?(?:key|id)|room(?:[ _-]?id)?)\\s*[:=]\\s*[^\\s,;]+",
      "[A-Za-z0-9_+/=-]{20,}", "[A-Fa-f0-9]{8}-[A-Fa-f0-9-]{27,}",
    ]
    for p in patterns { s = s.replacingOccurrences(of: p, with: "[removed]", options: .regularExpression) }
    if let regex = try? NSRegularExpression(pattern: "(?<![\\w.])(?:[0-9]{1,3}\\.){3}[0-9]{1,3}(?![\\w.])") {
      for match in regex.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
        if let range = Range(match.range, in: s), localAddress(String(s[range])) == nil { s.replaceSubrange(range, with: "[address removed]") }
      }
    }
    // IPv6 addresses may be public too. Local IPv6 is added only by the address formatter.
    s = s.replacingOccurrences(of: "(?i)(?:[a-f0-9]{0,4}:){4,}[a-f0-9:]*|[a-f0-9]{0,4}::[a-f0-9:]+", with: "[address removed]", options: .regularExpression)
    return String(s.unicodeScalars.filter { ![.control, .format].contains($0.properties.generalCategory) || $0 == "\n" }.map(String.init).joined().prefix(64000))
  }
}

struct ConnectionStep: Equatable {
  let date: Date
  let text: String
  let code: String?
  var fromHost = false
  var line: String {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
    return "\(f.string(from: date)) · \(code.map { $0 + " · " } ?? "")\(text)"
  }
  var reportLine: String {
    guard fromHost else { return line }
    return ConnectionStep(date: date, text: "Computer or game notice shown.", code: code).line
  }
}

/// Intentionally memory-only. No frames, payloads, pairing data or user identifiers enter this log.
struct ConnectionJournal {
  static let capacity = 100
  private(set) var steps: [ConnectionStep] = []
  mutating func append(_ text: String, code: String? = nil, at date: Date = Date(), fromHost: Bool = false) {
    steps.append(ConnectionStep(date: date, text: DiagnosticPrivacy.clean(text), code: code, fromHost: fromHost))
    if steps.count > Self.capacity { steps.removeFirst(steps.count - Self.capacity) }
  }
  var text: String { steps.map(\.line).joined(separator: "\n") }
  var reportText: String { steps.map(\.reportLine).joined(separator: "\n") }
}

struct ProblemReport {
  static let recipient = "hello@controller.plus"
  /// The line above the diagnostics, which stay English for support.
  static let detailsMarker = "--- Connection details (you can edit or delete these) ---"
  let app: String, version: String, build: String, os: String, device: String, network: String
  let target: String, hostVersion: String, route: String, player: String, mode: String
  let issue: ConnectionIssue?
  let journal: ConnectionJournal
  private static var questions: String {
    """
    \(tr("What happened?"))


    \(tr("What did you expect?"))


    \(tr("Steps to reproduce:"))
    1.

    \(tr("Please attach screenshots or a screen recording if you can."))
    """
  }
  /// Whether `text`, the report as edited, says something: above the marker are neither the bare
  /// questions nor nothing.
  static func written(_ text: String) -> Bool {
    func letters(_ value: String) -> String { value.filter { !$0.isWhitespace } }
    let answers = letters(text.range(of: detailsMarker).map { String(text[..<$0.lowerBound]) } ?? text)
    return !answers.isEmpty && answers != letters(questions)
  }
  var subject: String { "Controller+ iOS problem" + (issue.map { " · " + $0.code } ?? "") }
  /// The questions are for the person writing, in the app's language; the details below the
  /// marker are diagnostics for support and stay English.
  var body: String {
    """
    \(Self.questions)

    --- Connection details (you can edit or delete these) ---
    \(app) \(version) (\(build))
    Platform: iOS · \(os)
    Device: \(device)
    Network: \(network)
    Connected to: \(target)
    Computer or game version: \(hostVersion)
    Route: \(route)
    Player: \(player)
    Mode: \(mode)
    Status: \(issue.map { $0.fromHost ? $0.code + " · Computer or game notice shown." : $0.diagnosticExplanation } ?? "No current error")

    Last connection steps (local time):
    \(journal.steps.isEmpty ? "No steps recorded." : journal.reportText)
    """.components(separatedBy: Self.detailsMarker).enumerated().map { index, part in
      index == 0 ? part : Self.detailsMarker + DiagnosticPrivacy.clean(part)
    }.joined()
  }
}
