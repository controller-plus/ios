import Foundation
import LibDataChannel

/// A WebRTC link from this phone to the game (the SDK's src/peer.mjs), built on libdatachannel.
/// The phone offers. Two pre-negotiated channels: 0 "input" (unordered, no retransmits: binary
/// input, ping, pong) and 1 "control" (reliable: JSON feedback, and button changes on paid relays).
/// libdatachannel calls back on its own threads; every callback hops to the main thread and finds
/// its link by id, so a closed link simply stops hearing anything.
@MainActor final class PeerLink {
  enum State { case connecting, open, interrupted, failed, closed }
  private(set) var state = State.connecting
  /// "lan", "p2p" or "turn" once open.
  private(set) var route: String?
  let id: String
  var onSignal: (([String: Any]) -> Void)?
  var onInput: ((Data) -> Void)?
  var onControl: (([String: Any]) -> Void)?
  var onState: ((State) -> Void)?
  private var pc: Int32 = -1, input: Int32 = -1, control: Int32 = -1
  private var inputOpen = false, controlOpen = false, connected = false
  private var deadline: DispatchWorkItem?
  private static var byID = [Int32: PeerLink]()
  private static let loaded: Void = {
    rtcPreload()
    // Test switch (launch argument): libdatachannel's own log in the system log ("rtc: ...").
    if ProcessInfo.processInfo.arguments.contains("--rtc-log") {
      rtcInitLogger(RTC_LOG_DEBUG) { _, message in
        if let message { NSLog("rtc: %@", String(cString: message)) }
      }
    }
  }()

  /// iceServers in the browser shape: [{ urls, username?, credential? }].
  init(iceServers: [[String: Any]], timeout: Double = 7) {
    _ = PeerLink.loaded
    id = String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! })
    let urls = PeerLink.flatten(iceServers)
    let strings = urls.map { strdup($0) }
    defer { strings.forEach { free($0) } }
    var pointers = strings.map { UnsafePointer<CChar>($0) }
    var config = rtcConfiguration()
    config.disableAutoNegotiation = true
    pointers.withUnsafeMutableBufferPointer { buffer in
      config.iceServers = buffer.baseAddress
      config.iceServersCount = Int32(buffer.count)
      pc = rtcCreatePeerConnection(&config)
    }
    guard pc >= 0 else {
      state = .failed
      return
    }
    PeerLink.byID[pc] = self
    rtcSetLocalDescriptionCallback(pc) { pc, sdp, type, _ in
      guard let sdp, let type else { return }
      let description: [String: Any] = ["type": String(cString: type), "sdp": String(cString: sdp)]
      DispatchQueue.main.async { MainActor.assumeIsolated { PeerLink.byID[pc]?.onSignal?(["description": description]) } }
    }
    rtcSetLocalCandidateCallback(pc) { pc, candidate, mid, _ in
      guard let candidate else { return }
      var text = String(cString: candidate)
      if text.hasPrefix("a=") { text.removeFirst(2) }
      let entry: [String: Any] = ["candidate": text, "sdpMid": mid.map { String(cString: $0) } ?? "0", "sdpMLineIndex": 0]
      DispatchQueue.main.async { MainActor.assumeIsolated { PeerLink.byID[pc]?.onSignal?(["candidate": entry]) } }
    }
    rtcSetStateChangeCallback(pc) { pc, state, _ in
      DispatchQueue.main.async { MainActor.assumeIsolated { PeerLink.byID[pc]?.connection(state) } }
    }
    var inputInit = rtcDataChannelInit()
    inputInit.reliability.unordered = true
    inputInit.reliability.unreliable = true
    inputInit.reliability.maxRetransmits = 0
    inputInit.negotiated = true
    inputInit.manualStream = true
    inputInit.stream = 0
    input = rtcCreateDataChannelEx(pc, "input", &inputInit)
    var controlInit = rtcDataChannelInit()
    controlInit.negotiated = true
    controlInit.manualStream = true
    controlInit.stream = 1
    control = rtcCreateDataChannelEx(pc, "control", &controlInit)
    for channel in [input, control] where channel >= 0 {
      PeerLink.byID[channel] = self
      rtcSetOpenCallback(channel) { id, _ in
        DispatchQueue.main.async { MainActor.assumeIsolated { PeerLink.byID[id]?.channel(id, open: true) } }
      }
      rtcSetClosedCallback(channel) { id, _ in
        DispatchQueue.main.async { MainActor.assumeIsolated { PeerLink.byID[id]?.channel(id, open: false) } }
      }
      rtcSetMessageCallback(channel) { id, message, size, _ in
        guard let message else { return }
        // size < 0 marks a null-terminated string.
        let payload: Any = size >= 0 ? Data(bytes: message, count: Int(size)) : String(cString: message)
        DispatchQueue.main.async { MainActor.assumeIsolated { PeerLink.byID[id]?.message(id, payload) } }
      }
    }
    deadline = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.state != .open, self.state != .closed else { return }
        self.set(.failed)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: deadline!)
  }

  /// TURN credentials go into the URL the way libdatachannel expects: turn:user:pass@host:port.
  private static func flatten(_ servers: [[String: Any]]) -> [String] {
    var out = [String]()
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    for server in servers {
      let urls = (server["urls"] as? [String]) ?? [(server["urls"] as? String)].compactMap { $0 }
      let user = (server["username"] as? String)?.addingPercentEncoding(withAllowedCharacters: allowed)
      let pass = (server["credential"] as? String)?.addingPercentEncoding(withAllowedCharacters: allowed)
      // libdatachannel's ICE agent (libjuice) relays over UDP only: TCP and TLS TURN are skipped,
      // and the WebSocket relay remains the fallback for networks that block UDP.
      for url in urls where url.hasPrefix("stun:") || (url.hasPrefix("turn:") && !url.contains("transport=tcp")) {
        if url.hasPrefix("stun:") { out.append(url); continue }
        guard let user, let pass, let colon = url.firstIndex(of: ":") else { continue }
        out.append(url[...colon] + user + ":" + pass + "@" + url[url.index(after: colon)...])
      }
    }
    return Array(out.prefix(12))
  }

  func start() {
    guard pc >= 0 else { return }
    rtcSetLocalDescription(pc, "offer")
  }
  /// Signaling from the game: { description } or { candidate } or { bye }.
  func receive(_ data: [String: Any]) {
    guard pc >= 0, state != .closed, PeerSignal.valid(data) else { return }
    if data["bye"] as? Bool == true { return close(notify: false) }
    if let d = data["description"] as? [String: Any], let sdp = d["sdp"] as? String, d["type"] as? String == "answer" {
      rtcSetRemoteDescription(pc, sdp, "answer")
    } else if let c = data["candidate"] as? [String: Any], let text = c["candidate"] as? String {
      rtcAddRemoteCandidate(pc, text, (c["sdpMid"] as? String) ?? "0")
    }
  }
  private func connection(_ value: rtcState) {
    switch value {
    case RTC_CONNECTED: connected = true
    case RTC_DISCONNECTED: connected = false
    case RTC_FAILED: connected = false; set(.failed); return
    case RTC_CLOSED: connected = false
    default: break
    }
    update()
  }
  private func channel(_ id: Int32, open: Bool) {
    if id == input { inputOpen = open } else if id == control { controlOpen = open }
    update()
  }
  private func message(_ id: Int32, _ payload: Any) {
    if let bytes = payload as? Data { onInput?(bytes) }
    else if id == control, let text = payload as? String, text.utf8.count < 16384,
      let frame = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    { onControl?(frame) }
  }
  var isOpen: Bool { state == .open }
  private func update() {
    guard state != .closed, state != .failed else { return }
    if inputOpen && controlOpen && connected {
      deadline?.cancel()
      if state != .open {
        readRoute()
        set(.open)
      }
    } else if state == .open {
      set(.interrupted)
    }
  }
  private func set(_ next: State) {
    guard state != next else { return }
    state = next
    onState?(next)
  }
  /// The selected candidate pair, as candidate lines ("... typ host ...").
  private func readRoute() {
    var local = [CChar](repeating: 0, count: 256), remote = [CChar](repeating: 0, count: 256)
    guard rtcGetSelectedCandidatePair(pc, &local, 256, &remote, 256) >= 0 else { route = "p2p"; return }
    func parts(_ c: [CChar]) -> (type: String, address: String) {
      let tokens = String(cString: c).split(separator: " ").map(String.init)
      let type = tokens.firstIndex(of: "typ").flatMap { $0 + 1 < tokens.count ? tokens[$0 + 1] : nil } ?? ""
      return (type, tokens.count > 4 ? tokens[4] : "")
    }
    let l = parts(local), r = parts(remote)
    let privateAddress = r.address.hasSuffix(".local") || r.address.hasPrefix("10.") || r.address.hasPrefix("192.168.")
      || r.address.hasPrefix("169.254.") || r.address.range(of: "^172\\.(1[6-9]|2[0-9]|3[01])\\.", options: .regularExpression) != nil
      || r.address.lowercased().hasPrefix("fe80:") || r.address.lowercased().hasPrefix("fd")
    route = l.type == "relay" || r.type == "relay" ? "turn" : (l.type == "host" && r.type == "host") || privateAddress ? "lan" : "p2p"
  }
  @discardableResult func sendInput(_ bytes: Data) -> Bool { send(bytes, on: input) }
  @discardableResult func sendReliable(_ bytes: Data) -> Bool { send(bytes, on: control) }
  private func send(_ bytes: Data, on channel: Int32) -> Bool {
    guard isOpen, channel >= 0 else { return false }
    return bytes.withUnsafeBytes { raw in
      rtcSendMessage(channel, raw.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count)) >= 0
    }
  }
  func close(notify: Bool = true) {
    guard state != .closed else { return }
    if notify { onSignal?(["bye": true]) }
    deadline?.cancel()
    for id in [input, control, pc] where id >= 0 { PeerLink.byID[id] = nil }
    let (i, c, p) = (input, control, pc)
    input = -1
    control = -1
    pc = -1
    state = .closed
    onState?(.closed)
    // Deleting can wait for libdatachannel's threads; keep it off the main thread.
    DispatchQueue.global(qos: .utility).async {
      if i >= 0 { rtcDelete(i) }
      if c >= 0 { rtcDelete(c) }
      if p >= 0 { rtcDeletePeerConnection(p) }
    }
  }
}
