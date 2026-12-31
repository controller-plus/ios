import AVFoundation
import CoreHaptics
import CryptoKit
import Foundation
import UIKit

private final class SoundTrust: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  let pin: PinnedConnection
  init(_ fingerprint: String?) { pin = PinnedConnection(fingerprint: fingerprint) }
  func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) { pin.urlSession(session, didReceive: challenge, completionHandler: completionHandler) }
  func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) { pin.urlSession(session, didReceive: challenge, completionHandler: completionHandler) }
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

// Short impacts are impulses. A dense stream of repeats must go quiet without
// extending the motor timer. Longer virtual-gamepad refreshes are continuous.
struct GameRumbleGate {
  private var quietUntil = 0.0
  private var strength = 0.0

  mutating func allow(now: Double, milliseconds: Double, strength next: Double) -> Bool {
    if milliseconds <= 0 || milliseconds >= 250 || next <= 0 { self = Self(); return true }
    if now < quietUntil && next <= strength + 0.02 {
      quietUntil = max(quietUntil, now + 0.08)
      return false
    }
    quietUntil = now + (milliseconds + 35) / 1000
    strength = next
    return true
  }
}

@MainActor final class FeedbackPlayer {
  private var rumbleGate = GameRumbleGate()
  private var practiceAudio: KeySounds?
  var result: (([String: Any]) -> Void)?
  private let defaults = UserDefaults.standard
  var sound: Bool { get { defaults.object(forKey: "feedback.sound") as? Bool ?? true } set { stop(); defaults.set(newValue, forKey: "feedback.sound") } }
  var vibration: Bool { get { defaults.object(forKey: "feedback.vibration") as? Bool ?? true } set { stop(); defaults.set(newValue, forKey: "feedback.vibration") } }
  private var builtin = [String: [String: Any]](), catalog = [String: [String: Any]]()
  private var scope = ""
  private var origin: URL?, fingerprint: String?, generation = 0, active = true
  private var prepared = [String: AVAudioPlayer](), preparedOrder = [String](), preparedBytes = [String: Int]()
  private var players = [AVAudioPlayer](), engine: CHHapticEngine?, motor: CHHapticPatternPlayer?
  private var downloadGeneration = 0, prefetching = false
  private var pendingCatalog: Task<Void, Never>?
  private var downloads = [Task<Void, Never>](), tokens = 20.0, last = ProcessInfo.processInfo.systemUptime, catalogAt = -Double.infinity
  private let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("ControllerPlusFeedback", isDirectory: true)
  init() {
    if !defaults.bool(forKey:"feedback.defaults.playtest-v1") {
      defaults.set(true,forKey:"feedback.sound")
      defaults.set(true,forKey:"feedback.vibration")
      defaults.set(true,forKey:"feedback.defaults.playtest-v1")
    }
    if let url = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "feedback"), let data = try? Data(contentsOf: url), let value = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] { builtin = value }
    try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
  }
  func connect(_ pairing: Pairing) {
    pendingCatalog?.cancel(); pendingCatalog = nil; cancelDownloads(); stop()
    catalog.removeAll(); catalogAt = -Double.infinity; origin = nil
    guard var c = URLComponents(url: pairing.endpoint, resolvingAgainstBaseURL: false) else { return }
    c.scheme = c.scheme == "wss" ? "https" : "http"; c.path = "/"
    c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
    origin = c.url; fingerprint = pairing.fingerprint; scope = pairing.room; active = true
  }
  func setActive(_ value: Bool) { active = value; stop(); if value { prefetch() } else { cancelDownloads() }; if !value { try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation]) } else { try? AVAudioSession.sharedInstance().setActive(true) } }
  // Pocket has no connection or catalog to prefetch. Its cues use the same ambient session
  // and channel switches as connected games, with the pad's low-latency PCM player.
  func practiceSound(_ id: Int32) {
    guard sound, UIApplication.shared.applicationState == .active else { return }
    practiceAudio = .shared
    practiceAudio?.playPractice(id)
  }
  func practiceBuzz(_ strength: Int32) {
    guard vibration, UIApplication.shared.applicationState == .active else { return }
    let level = Double(strength) / 3
    _ = haptic([["atMs": 0, "durationMs": 20, "intensity": level, "sharpness": level]])
  }
  func stop(_ channel: String = "all") {
    if channel != "vibration" { practiceAudio?.stopPractice(); practiceAudio = nil }
    generation += 1
    if channel != "vibration" { players.forEach { $0.stop() }; players.removeAll() }
    if channel != "sound" { rumbleGate = GameRumbleGate(); try? motor?.stop(atTime: CHHapticTimeImmediate); motor = nil }
  }
  func clearCache() { cancelDownloads(); stop(); prepared.removeAll(); preparedOrder.removeAll(); preparedBytes.removeAll(); for file in (try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: file) } }
  private func validID(_ s: String) -> Bool { s.range(of: "^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$", options: .regularExpression) != nil }
  private func pattern(_ raw: Any?) -> [[String: Double]]? {
    guard let events = raw as? [[String: Double]], events.count <= 16 else { return nil }
    for e in events { guard let at = e["atMs"], let duration = e["durationMs"], let intensity = e["intensity"], at.isFinite, duration.isFinite, intensity.isFinite, at >= 0, duration > 0, at + duration <= 2000, (0...1).contains(intensity), (0...1).contains(e["sharpness"] ?? 0.5) else { return nil } }; return events
  }
  private func soundURL(_ s: [String: Any]) -> URL? {
    guard let origin, let raw = s["url"] as? String, let url = URL(string: raw, relativeTo: origin)?.absoluteURL,
      url.scheme == origin.scheme, url.host == origin.host, (url.port ?? (url.scheme == "https" ? 443 : 80)) == (origin.port ?? (origin.scheme == "https" ? 443 : 80)), url.user == nil, url.password == nil, url.fragment == nil,
      s["mime"] as? String == "audio/wav", let hash = s["sha256"] as? String, hash.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
      let bytes = s["maxBytes"] as? Int, (44...2097152).contains(bytes) else { return nil }; return url
  }
  private func file(_ entry: [String: Any]) -> URL? {
    guard let origin, let id = entry["id"] as? String, let s = entry["sound"] as? [String: Any], let hash = s["sha256"] as? String else { return nil }
    let key = origin.absoluteString + (fingerprint ?? "system-trust") + scope + id + hash
    let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    return cache.appendingPathComponent(name + ".wav")
  }
  func register(_ raw: Any?) {
    let now = ProcessInfo.processInfo.systemUptime
    guard let entries = raw as? [[String: Any]], entries.count <= 32 else { return }
    if now - catalogAt < 1 {
      pendingCatalog?.cancel(); let delay = 1 - (now - catalogAt)
      pendingCatalog = Task { [weak self] in
        try? await Task.sleep(for: .seconds(delay))
        guard let self, !Task.isCancelled else { return }
        register(entries)
      }; return
    }
    var next = [String: [String: Any]](), total = 0
    for entry in entries { guard let id = entry["id"] as? String, validID(id), next[id] == nil, builtin[id] == nil, let fallback = entry["fallback"] as? String, builtin[fallback] != nil else { return }
      if entry["pattern"] != nil && pattern(entry["pattern"]) == nil { return }
      if let s = entry["sound"] as? [String: Any] { guard soundURL(s) != nil else { return }; total += s["maxBytes"] as? Int ?? 0 }; next[id] = entry
    }
    guard total <= 33554432 else { return }; catalogAt = now; cancelDownloads(); stop(); catalog = next; prefetch()
  }
  private func cancelDownloads() { downloadGeneration += 1; downloads.forEach { $0.cancel() }; downloads.removeAll(); prefetching = false }
  private func prefetch() {
    guard active, !prefetching else { return }; prefetching = true
    let current = downloadGeneration, entries = Array(catalog.values)
    downloads.append(Task { [weak self] in
      guard let self else { return }
      defer { if current == downloadGeneration { prefetching = false; downloads.removeAll() } }
      for entry in entries { guard !Task.isCancelled, current == downloadGeneration, active else { return }; await download(entry, current) }
    })
  }
  private func download(_ entry: [String: Any], _ current: Int) async {
    guard let s = entry["sound"] as? [String: Any], let url = soundURL(s), let target = file(entry),
      let limit = s["maxBytes"] as? Int, let expected = s["sha256"] as? String else { return }
    let pin = fingerprint
    let task = Task.detached(priority: .utility) { () -> Data? in
      if let data = try? Data(contentsOf: target), Self.wav(data), SHA256.hash(data: data).map({String(format:"%02x",$0)}).joined() == expected { return data }
      let config = URLSessionConfiguration.ephemeral
      config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil; config.httpShouldSetCookies = false
      config.timeoutIntervalForRequest = 5; config.allowsConstrainedNetworkAccess = false
      let trust = SoundTrust(pin)
      let transport = URLSession(configuration: config, delegate: trust, delegateQueue: nil)
      defer { transport.invalidateAndCancel() }
      do {
        var request = URLRequest(url: url); request.setValue("ControllerPlus-Audio/1", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await transport.bytes(for: request, delegate: trust)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, ["audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave"].contains(http.mimeType ?? "") else { return nil }
        var data = Data(); data.reserveCapacity(min(limit, 65536)); var chunk = [UInt8](); chunk.reserveCapacity(8192)
        for try await byte in bytes {
          if data.count + chunk.count >= limit || Task.isCancelled { return nil }; chunk.append(byte)
          if chunk.count == 8192 { data.append(contentsOf: chunk); chunk.removeAll(keepingCapacity: true) }
        }
        data.append(contentsOf: chunk)
        guard Self.wav(data), SHA256.hash(data: data).map({String(format:"%02x",$0)}).joined() == expected else { return nil }
        return data
      } catch { return nil }
    }
    let data = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
    guard current == downloadGeneration, active, !Task.isCancelled, let data else { return }
    try? data.write(to: target, options: .atomic); evict()
  }

  private func evict() {
    let files = ((try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []).sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
    var bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    for f in files { if bytes <= 33554432 { break }; bytes -= ((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0); try? FileManager.default.removeItem(at: f) }
  }
  nonisolated private static func wav(_ d: Data) -> Bool {
    let a = [UInt8](d); guard a.count >= 44, a.count <= 2097152 else { return false }
    func u16(_ p: Int) -> Int { Int(a[p]) | Int(a[p+1]) << 8 }
    func u32(_ p: Int) -> Int { u16(p) | u16(p+2) << 16 }
    func str(_ p: Int) -> String { String(bytes: a[p..<p+4], encoding: .ascii) ?? "" }
    guard str(0) == "RIFF", str(8) == "WAVE", u32(4) + 8 == a.count else { return false }
    var p = 12, channels = 0, rate = 0, block = 0, bytes = -1; var formatted = false
    while p + 8 <= a.count { let size = u32(p+4), start = p+8; guard start+size <= a.count else { return false }; if str(p) == "fmt " { guard !formatted, size >= 16, u16(start) == 1, u16(start+14) == 16 else { return false }; formatted = true; channels = u16(start+2); rate = u32(start+4); block = u16(start+12) }; if str(p) == "data" { guard bytes == -1, channels > 0 else { return false }; bytes = size }; p = start + size + size%2 }
    return (1...2).contains(channels) && (8000...48000).contains(rate) && block == channels*2 && bytes >= 0 && bytes%max(1,block) == 0 && bytes <= rate*block*5
  }
  private func haptic(_ events: [[String: Double]]) -> Bool {
    // Empty patterns are audio-only and must never interrupt an active motor.
    guard vibration, events.contains(where: { ($0["intensity"] ?? 0) > 0 }),
      CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return false }
    do { if engine == nil { engine = try CHHapticEngine(); engine?.resetHandler = { [weak self] in Task { @MainActor in self?.engine = nil } }; engine?.stoppedHandler = { [weak self] _ in Task { @MainActor in self?.motor = nil } } }; try engine?.start(); try? motor?.stop(atTime: CHHapticTimeImmediate)
      let sequence = events.map { e -> CHHapticEvent in
        let duration = e["durationMs"] ?? 1
        let parameters = [CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(e["intensity"] ?? 0)),
                          CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(e["sharpness"] ?? 0.5))]
        let time = (e["atMs"] ?? 0)/1000
        if duration <= 45 { return CHHapticEvent(eventType: .hapticTransient, parameters: parameters, relativeTime: time) }
        return CHHapticEvent(eventType: .hapticContinuous, parameters: parameters, relativeTime: time, duration: duration/1000)
      }
      motor = try engine?.makePlayer(with: CHHapticPattern(events: sequence, parameters: [])); try motor?.start(atTime: CHHapticTimeImmediate); return true
    } catch { return false }
  }
  /// Used by older games that send feedback without declaring their channels.
  /// Stops, silent cues and malformed frames do not prompt the player.
  func channels(for f: [String: Any]) -> [String] {
    if f["mode"] as? String == "rumble" {
      guard let low = f["low"] as? Double, let high = f["high"] as? Double,
        let ms = f["durationMs"] as? Double, low.isFinite, high.isFinite, ms.isFinite,
        (0...1).contains(low), (0...1).contains(high), (0...5000).contains(ms), ms > 0, max(low,high) > 0 else { return [] }
      return ["rumble"]
    }
    guard f["mode"] as? String == "cue", let id = f["cue"] as? String, validID(id),
      let fallback = builtin[(catalog[id]?["fallback"] as? String) ?? id] ?? builtin["ui.tap"] else { return [] }
    let selected = catalog[id] ?? fallback, volume = f["volume"] as? Double ?? 1
    guard volume.isFinite, (0...1).contains(volume) else { return [] }
    let events = pattern(f["pattern"] ?? selected["pattern"] ?? fallback["pattern"]) ?? []
    var channels: [String] = []
    if events.contains(where:{ ($0["intensity"] ?? 0) > 0 }) { channels.append("rumble") }
    if volume > 0 && (selected["sound"] != nil || fallback["sound"] != nil) { channels.append("sound") }
    return channels
  }
  func play(_ f: [String: Any]) {
    let mode = f["mode"] as? String ?? "", channel = f["channel"] as? String ?? "all"
    if mode == "stop" { if ["all", "sound", "vibration"].contains(channel) { stop(channel) }; return }
    guard active, UIApplication.shared.applicationState == .active else { return }
    let now = ProcessInfo.processInfo.systemUptime; tokens = min(20, tokens+(now-last)*10); last = now
    func report(_ status: String) { if let id = f["id"] as? String, validID(id) { result?(["id": id, "status": status]) } }
    if mode == "rumble" {
      guard let low = f["low"] as? Double, let high = f["high"] as? Double,
        let ms = f["durationMs"] as? Double, low.isFinite, high.isFinite, ms.isFinite,
        (0...1).contains(low), (0...1).contains(high), (0...5000).contains(ms) else { return }
      let strength = max(low, high)
      if ms == 0 || strength == 0 { stop("vibration"); report("played"); return }
      guard tokens >= 1, rumbleGate.allow(now: now, milliseconds: ms, strength: strength) else {
        report("rate_limited"); return
      }
      tokens -= 1
      let played = haptic([["atMs": 0, "durationMs": ms, "intensity": strength, "sharpness": high]])
      report(played ? "played" : "unavailable")
      return
    }
    guard tokens >= 1 else { report("rate_limited"); return }; tokens -= 1
    guard mode == "cue", let id = f["cue"] as? String, validID(id), let fallback = builtin[(catalog[id]?["fallback"] as? String) ?? id] ?? builtin["ui.tap"] else { return }
    let volume = f["volume"] as? Double ?? 1; guard volume.isFinite, (0...1).contains(volume) else { return }
    let custom = catalog[id], selected = custom ?? fallback
    let events = pattern(f["pattern"] ?? selected["pattern"] ?? fallback["pattern"]) ?? []
    var played = haptic(events), usedFallback = custom == nil && builtin[id] == nil
    players.removeAll { !$0.isPlaying }
    #if DEBUG && targetEnvironment(simulator)
    let captureMuted = ProcessInfo.processInfo.arguments.contains("--capture")
    #else
    let captureMuted = false
    #endif
    if sound && !captureMuted && players.count < 4 {
      if custom?["sound"] != nil { usedFallback = true }
      let key = custom.flatMap { file($0)?.path } ?? ((fallback["sound"] as? [String: Any])?["file"] as? String ?? "ui.tap")
      if let player = prepared[key] {
        if custom?["sound"] != nil { usedFallback = false }
        player.currentTime = 0; player.volume = Float(volume)
        if player.play() {
          if !players.contains(where: { $0 === player }) { players.append(player) }
          played = true
        }
        preparedOrder.removeAll { $0 == key }; preparedOrder.append(key)
        report(usedFallback ? "fallback" : played ? "played" : "unavailable"); return
      }
      var data: Data?
      if let custom, let file = file(custom), let bytes = try? Data(contentsOf: file), Self.wav(bytes), let spec = custom["sound"] as? [String: Any], SHA256.hash(data: bytes).map({String(format:"%02x",$0)}).joined() == spec["sha256"] as? String { data = bytes; usedFallback = false; try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path) }
      if data == nil && custom?["sound"] != nil { prefetch() }
      if data == nil, let s = fallback["sound"] as? [String: Any], let name = s["file"] as? String, let url = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "feedback") { data = try? Data(contentsOf: url) }
      if let data, Self.wav(data), let player = try? AVAudioPlayer(data: data) { player.volume = Float(volume); played = player.play() || played; players.append(player)
        // A fallback is not cached under the unavailable custom asset's key.
        if !usedFallback {
          for old in preparedOrder where preparedBytes.values.reduce(0,+) + data.count > 8388608 || prepared.count >= 32 {
            if prepared[old]?.isPlaying != true { prepared.removeValue(forKey: old); preparedBytes.removeValue(forKey: old) }
          }
          preparedOrder.removeAll { prepared[$0] == nil }
          if preparedBytes.values.reduce(0,+) + data.count <= 8388608 { prepared[key] = player; preparedBytes[key] = data.count; preparedOrder.append(key) }
        }
      }
    }
    report(usedFallback ? "fallback" : played ? "played" : "unavailable")
  }
}
