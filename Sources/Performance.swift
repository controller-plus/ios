import MetricKit
import QuartzCore
import UIKit

/// App health for the usage data feed: launch time, smoothness, foreground time, ping
/// summaries and the OS's own crash and hang reports (README › Usage data has the details).
///
/// Runs only while Settings › Crash reports is on, which is off until the player turns it on and
/// needs Usage data. Smoothness is sampled in short windows while the
/// app is active (4 s of every 20 s), so an idle app adds no display callbacks the rest of the
/// time. Every measurement adds to fixed counters; events come out as summaries.
@MainActor final class AppPerformance {
  static let shared = AppPerformance()
  /// Media time when the app delegate was created (the app's own launch work starts there).
  static var launchStart: Double?
  /// Where the person is, as one of AnalyticsContext.screens.
  var screen: () -> String = { "unknown" }

  struct Timing {
    var every = 20.0, window = 4.0, framesEvery = 60.0, visitEvery = 300.0, linkEvery = 300.0
  }
  var timing = Timing()
  var applicationState: () -> UIApplication.State = { UIApplication.shared.applicationState }
  private let analytics: Analytics
  private let defaults: UserDefaults
  private let now: () -> Double
  private var running = false
  private var observers: [NSObjectProtocol] = []
  private var link: CADisplayLink?, windowToken = 0, sampler: Timer?
  private(set) var frames = FrameCounter()
  private var framesScreen = "unknown", framesSince = 0.0
  private(set) var visit = VisitClock()
  private(set) var ping = LinkCounter()
  private var pingSince = 0.0
  private(set) var launchPending = true
  private let subscriber = DiagnosticSubscriber()

  init(analytics: Analytics? = nil, defaults: UserDefaults = .standard, now: @escaping () -> Double = CACurrentMediaTime) {
    self.analytics = analytics ?? .shared
    self.defaults = defaults
    self.now = now
  }

  /// Starts when health is collected, and follows Settings › Crash reports and Usage data afterwards.
  func start() {
    analytics.onHealthChange = { [weak self] on in
      guard let self else { return }
      if on { self.begin() } else { self.stop() }
    }
    begin()
    // Launch time is measured only when collection runs from launch. Turned on later, the time
    // since launch is not a launch time.
    if !running { launchPending = false }
  }

  private func begin() {
    guard analytics.healthCollecting, !running else { return }
    running = true
    let center = NotificationCenter.default
    func on(_ name: Notification.Name, _ body: @escaping @MainActor (AppPerformance) -> Void) {
      observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { if let self { body(self) } }
      })
    }
    on(UIApplication.didBecomeActiveNotification) { $0.activate() }
    on(UIApplication.willResignActiveNotification) { $0.deactivate() }
    on(UIApplication.didEnterBackgroundNotification) { $0.background(reason: "background") }
    on(UIApplication.willTerminateNotification) { $0.background(reason: "close") }
    subscriber.deliver = { [weak self] reports in Task { @MainActor in self?.received(reports) } }
    MXMetricManager.shared.add(subscriber)
    let state = applicationState()
    if state == .active { activate() }
    if state == .background { launchPending = false }
    if launchPending, Self.launchStart != nil { startLink() }
  }

  /// Crash reports (or Usage data) off: no more sampling or OS reports, and nothing measured so
  /// far is kept.
  func stop() {
    running = false
    observers.forEach(NotificationCenter.default.removeObserver)
    observers.removeAll()
    MXMetricManager.shared.remove(subscriber)
    subscriber.deliver = nil
    stopLink()
    sampler?.invalidate(); sampler = nil
    frames.reset(); visit = VisitClock(); ping = LinkCounter()
    launchPending = false
  }

  // MARK: Foreground

  func activate() {
    guard running else { return }
    let t = now()
    visit.activate(t)
    framesSince = t
    framesScreen = screen()
    pingSince = pingSince == 0 ? t : pingSince
    sampler?.invalidate()
    let timer = Timer(timeInterval: timing.every, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.checkpoint() }
    }
    timer.tolerance = 2
    RunLoop.main.add(timer, forMode: .common)
    sampler = timer
    sampleWindow()
  }

  func deactivate() {
    sampler?.invalidate(); sampler = nil
    stopLink()
    visit.deactivate(now())
  }

  func background(reason: String) {
    deactivate()
    launchPending = false
    guard running else { return }
    emitFrames()
    emitVisit(reason)
    emitPing()
    // Saved here as well, so these last summaries reach the disk whichever background observer
    // runs first.
    analytics.saveNow()
  }

  /// Every 20 s while active: maybe a summary, then the next sample window.
  func checkpoint() {
    guard running else { return }
    let t = now()
    if screen() != framesScreen || t - framesSince >= timing.framesEvery { emitFrames() }
    if visit.pending(t) >= timing.visitEvery { emitVisit("interval") }
    if t - pingSince >= timing.linkEvery { emitPing() }
    sampleWindow()
  }

  private func sampleWindow() {
    startLink()
    windowToken &+= 1
    let token = windowToken
    DispatchQueue.main.asyncAfter(deadline: .now() + timing.window) { [weak self] in
      guard let self, self.windowToken == token, !self.launchPending else { return }
      self.stopLink()
    }
  }

  private func startLink() {
    guard link == nil else { return }
    let display = CADisplayLink(target: Proxy(self), selector: #selector(Proxy.fire(_:)))
    // A 60 Hz cap: measuring never raises a ProMotion display's refresh rate.
    display.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    display.add(to: .main, forMode: .common)
    link = display
  }
  private func stopLink() {
    link?.invalidate(); link = nil
    frames.pause()
  }
  fileprivate func refresh(_ display: CADisplayLink) {
    if launchPending {
      launchPending = false
      if let start = Self.launchStart, applicationState() != .background {
        let ms = PerfLimits.ms(display.timestamp - start)
        if (1...180_000).contains(ms) { track("perf_launch", ["ms": ms]) }
      }
      // Not active yet: launch only. Active: the sample window ends 4 s from now.
      if sampler == nil { stopLink(); return }
      sampleWindow()
    }
    frames.tick(display.timestamp, target: display.targetTimestamp)
  }

  // MARK: Connection

  /// One round trip from the session's own ping probe, on the route it is using now.
  func roundTrip(_ ms: Double, route: String) {
    guard running else { return }
    if ping.route != route, ping.samples > 0 { emitPing() }
    ping.route = route
    ping.add(ms)
  }
  func reconnected() { if running { ping.reconnected() } }
  /// The game or computer left: its summary goes now.
  func disconnected() { if running { emitPing() } }

  // MARK: Events

  private func emitFrames() {
    framesSince = now()
    defer { frames.reset(); framesScreen = screen() }
    guard let p = frames.fields() else { return }
    track("perf_frames", p, screen: framesScreen)
  }
  private func emitVisit(_ reason: String) {
    guard let ms = visit.take(now()) else { return }
    track("perf_visit", ["activeMs": ms, "reason": reason])
  }
  private func emitPing() {
    pingSince = now()
    guard let p = ping.drain() else { return }
    track("perf_link", p, screen: screen())
  }
  /// Every record carries a random rid, saved with it in the queue, so a resend after a lost
  /// response is the same record and the server can count it once.
  private func track(_ name: String, _ p: [String: Any], screen: String? = nil) {
    guard running, analytics.healthCollecting else { return }
    var fields = analytics.environment(screen: screen).merging(p) { _, own in own }
    if fields["rid"] == nil { fields["rid"] = PerfLimits.rid() }
    analytics.track(name, fields)
  }

  // MARK: OS reports

  /// MetricKit's reports, already reduced to summary fields on its own queue.
  func received(_ reports: [ExitReport]) {
    guard running, analytics.healthCollecting, !reports.isEmpty else { return }
    let seen = defaults.stringArray(forKey: "perf.exits.seen") ?? []
    // Nothing from before Crash reports (or Usage data) was last turned on.
    let since = [analytics.enabledSince, analytics.healthSince].compactMap { $0 }.max()
    let accepted = ExitReport.accept(reports, seen: seen, notBefore: since)
    defaults.set(accepted.seen, forKey: "perf.exits.seen")
    for report in accepted.new { track("perf_exit", report.fields(rid: PerfLimits.rid())) }
    if !accepted.new.isEmpty { analytics.saveNow() }
  }

  private final class Proxy: NSObject {
    weak var owner: AppPerformance?
    init(_ owner: AppPerformance) { self.owner = owner }
    @objc func fire(_ link: CADisplayLink) {
      MainActor.assumeIsolated {
        guard let owner else { return link.invalidate() }
        owner.refresh(link)
      }
    }
  }
}

/// Receives MetricKit's daily reports. Only counts, durations, signal numbers, the affected
/// version and build and the report window are read; call stacks and the reports themselves
/// are never kept or serialized.
final class DiagnosticSubscriber: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
  private let lock = NSLock()
  private var _deliver: (@Sendable ([ExitReport]) -> Void)?
  var deliver: (@Sendable ([ExitReport]) -> Void)? {
    get { lock.withLock { _deliver } }
    set { lock.withLock { _deliver = newValue } }
  }

  func didReceive(_ payloads: [MXDiagnosticPayload]) {
    guard let deliver else { return }
    let reports = payloads.flatMap(Self.reports)
    if !reports.isEmpty { deliver(reports) }
  }
  func didReceive(_ payloads: [MXMetricPayload]) {
    guard let deliver else { return }
    let reports = payloads.compactMap(Self.memoryExits)
    if !reports.isEmpty { deliver(reports) }
  }

  static func reports(_ payload: MXDiagnosticPayload) -> [ExitReport] {
    let begin = payload.timeStampBegin.timeIntervalSince1970, end = payload.timeStampEnd.timeIntervalSince1970
    func report(_ item: MXDiagnostic, _ cause: ExitReport.Cause, signal: NSNumber? = nil, duration: Measurement<UnitDuration>? = nil) -> ExitReport {
      ExitReport(cause: cause, signal: signal?.intValue, durationMs: duration.map { Int($0.converted(to: .milliseconds).value.rounded()) },
                 build: item.metaData.applicationBuildVersion, version: item.applicationVersion, windowStart: begin, windowEnd: end)
    }
    var out: [ExitReport] = []
    for crash in payload.crashDiagnostics ?? [] { out.append(report(crash, .crash, signal: crash.signal)) }
    for hang in payload.hangDiagnostics ?? [] { out.append(report(hang, .hang, duration: hang.hangDuration)) }
    for cpu in payload.cpuExceptionDiagnostics ?? [] { out.append(report(cpu, .cpu, duration: cpu.totalCPUTime)) }
    for disk in payload.diskWriteExceptionDiagnostics ?? [] { out.append(report(disk, .disk)) }
    return ExitReport.merged(out)
  }

  /// Foreground terminations for exceeding the memory limit (no crash report exists for them).
  static func memoryExits(_ payload: MXMetricPayload) -> ExitReport? {
    guard let exits = payload.applicationExitMetrics?.foregroundExitData.cumulativeMemoryResourceLimitExitCount, exits > 0 else { return nil }
    let single = !payload.includesMultipleApplicationVersions
    return ExitReport(cause: .memory, count: min(1000, exits), build: single ? payload.metaData?.applicationBuildVersion : nil,
                      version: single ? payload.latestApplicationVersion : nil,
                      windowStart: payload.timeStampBegin.timeIntervalSince1970, windowEnd: payload.timeStampEnd.timeIntervalSince1970)
  }
}
