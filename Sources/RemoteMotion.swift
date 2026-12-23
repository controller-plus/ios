import CoreMotion
import Foundation


// Shared algorithm: SDK src/remote-center.mjs. Degrees, quaternion xyzw, world Z up.
struct RemoteCentreResult {
  var centred = false, tiltOff = 180.0, headingOff = 180.0, still = false
}
struct RemoteCentreState {
  var centred = false, readySince: Double?, settleHeading = 0.0, lastT: Double?, used = false
}
enum RemoteCentre {
  /// Degrees from the held pose: inside `enter` it is centred, and stays so until past `leave`.
  static let enter = 12.0, leave = 18.0
  static func evaluate(_ pose: [String:[Double]]?, centred: Bool = false) -> RemoteCentreResult {
    guard let pose, let raw = pose["orientation"], raw.count == 4, raw.allSatisfy(\.isFinite) else { return RemoteCentreResult() }
    let length = norm(raw)
    guard abs(length-1) <= 0.01 else { return RemoteCentreResult() }
    let q = raw.map { $0/length }, top = rotate(q,[0,1,0]), back = rotate(q,[0,0,-1])
    let tilt = acos(max(-1,min(1,top[2])))*180 / .pi
    let heading = atan2(back[0],back[1])*180 / .pi
    let limit = centred ? leave : enter
    let gyro = pose["gyro"], accel = pose["accel"]
    let still = valid(gyro) && valid(accel) && norm(gyro!) < 15 * .pi/180 && norm(accel!) < 0.065
    return RemoteCentreResult(centred:tilt <= limit+1e-7 && abs(heading) <= limit+1e-7,tiltOff:tilt,headingOff:heading,still:still)
  }
  static func ease(_ state: inout RemoteCentreState, pose: [String:[Double]], t: Double, enabled: Bool) -> Double {
    let dt = state.lastT.map { (t-$0)/1000 } ?? 0
    let result = evaluate(pose,centred:state.centred)
    state.centred = result.centred; state.lastT = t
    let speed = pose["gyro"].map(norm) ?? .infinity
    if result.tiltOff >= 18 || speed >= 15 * .pi/180 { state.used = false }
    let ready = enabled && !state.used && dt > 0 && dt <= 0.25 && result.centred && result.tiltOff <= 10 && result.still && speed < 0.8 * .pi/180
    if !ready { state.readySince = nil; return 0 }
    if state.readySince == nil || abs(result.headingOff-state.settleHeading) > 0.5 { state.readySince=t;state.settleHeading=result.headingOff;return 0 }
    if t-state.readySince! < 600 { return 0 }
    let correction = max(-20*dt,min(20*dt,result.headingOff))
    state.settleHeading -= correction
    if abs(result.headingOff) < 0.05 { state.used=true }
    return correction
  }
  private static func valid(_ a: [Double]?) -> Bool { a?.count == 3 && a!.allSatisfy(\.isFinite) }
  private static func norm(_ a: [Double]) -> Double { sqrt(a.reduce(0) { $0+$1*$1 }) }
  private static func rotate(_ q: [Double], _ v: [Double]) -> [Double] {
    let x=q[0],y=q[1],z=q[2],w=q[3],a=v[0],b=v[1],c=v[2]
    return [(1-2*(y*y+z*z))*a+2*(x*y-w*z)*b+2*(x*z+w*y)*c,
      2*(x*y+w*z)*a+(1-2*(x*x+z*z))*b+2*(y*z-w*x)*c,
      2*(x*z-w*y)*a+2*(y*z+w*x)*b+(1-2*(x*x+y*y))*c]
  }
}

enum RemoteMotionReference {
  /// The gyroscope and the accelerometer alone, as a game controller reads them (and as Android's
  /// game rotation vector does). The frame that also takes the compass (xArbitraryCorrectedZVertical)
  /// turns its heading by degrees near a computer, a TV or a speaker, which a pointer aimed at a
  /// screen cannot have; the slow creep of a gyroscope's heading is what CENTER is for.
  static func preferred(available: CMAttitudeReferenceFrame) -> CMAttitudeReferenceFrame { .xArbitraryZVertical }
}

/// Exact port of the SDK's Remote algorithm 1 (testing/motion-vectors).
/// Time is monotonic milliseconds, gyro rad/s, gravity-free acceleration g, quaternion xyzw.
struct RemoteMotion {
  struct Event {
    let name: String
    let payload: [String: Any]
  }
  struct Output {
    let pointer: [Double]
    let motion: [String: [Double]]
    let events: [Event]
    let t: Double
    var centre: RemoteCentreResult? = nil
  }
  private struct Gesture {
    var start: Double, peak: Double, t: Double
    var dir: String
    var low: Double?
  }
  var autoCentre = false
  private var centreState = RemoteCentreState()
  private(set) var hand: String
  private var raw: [Double]?, anchor: [Double]?, lastT: Double?, newHeading = false
  private var pointer = [0.0, 0.0], blockUntil = -Double.infinity
  private var calmSince: Double?, armed = true
  private var swing: Gesture?, flick: Gesture?
  init(hand: String = "right") { self.hand = hand }
  mutating func setHand(_ hand: String) { self.hand = hand; cancel() }
  mutating func cancel() { swing = nil; flick = nil }
  mutating func pauseDetection() { cancel(); armed = false; calmSince = nil }
  /// The sensors start again, and their heading with a new, arbitrary zero: the next sample is
  /// straight ahead. Gravity holds the tilt, so its centre stays.
  mutating func restart() { pauseDetection(); raw = nil; newHeading = anchor != nil }
  mutating func center(_ t: Double) -> Event {
    centreState = RemoteCentreState()
    anchor = raw.map { Self.angles($0) }
    pointer = [0, 0]; cancel(); armed = false; calmSince = nil; blockUntil = t + 300
    return Event(name: "remote-center", payload: ["t": t])
  }
  /// Heading only: resetting all three axes would also rotate gravity for the game.
  var centeredOrientation: [Double]? {
    guard let raw, let anchor else { return nil }
    return Self.unit(Self.multiply(Self.z(anchor[0]), raw))
  }
  static func multiply(_ q: [Double], _ r: [Double]) -> [Double] {
    let x = q[0], y = q[1], z = q[2], w = q[3], a = r[0], b = r[1], c = r[2], d = r[3]
    return [w*a+x*d+y*c-z*b, w*b-x*c+y*d+z*a, w*c+x*b-y*a+z*d, w*d-x*a-y*b-z*c]
  }
  static func rotate(_ q: [Double], _ v: [Double]) -> [Double] {
    Array(multiply(multiply(q, v + [0]), [-q[0], -q[1], -q[2], q[3]]).prefix(3))
  }
  private static func norm(_ v: [Double]) -> Double { sqrt(v.reduce(0) { $0 + $1*$1 }) }
  private static func unit(_ q: [Double]) -> [Double] { let n = norm(q); return q.map { $0/n } }
  private static func z(_ a: Double) -> [Double] { [0, 0, sin(a/2), cos(a/2)] }
  private static func clamp(_ a: Double) -> Double { max(-1, min(1, a)) }
  private static func angles(_ q: [Double]) -> [Double] {
    let f = rotate(q, [0, 1, 0]), g = rotate(q, [0, 0, -1])
    let horizontal = hypot(f[0], f[1])
    // The top edge loses heading in an upright grip. The flatter of the top and
    // back axes also avoids a 180-degree flip when the phone leans toward you.
    let v = horizontal >= hypot(g[0], g[1]) ? f : g
    return [atan2(v[0], v[1]), atan2(f[2], horizontal)]
  }
  mutating func sample(t: Double, orientation: [Double], gyro: [Double], accel: [Double]) -> Output? {
    func valid(_ a: [Double], _ n: Int, _ limit: Double) -> Bool { a.count == n && a.allSatisfy { $0.isFinite && abs($0) <= limit } }
    guard t.isFinite, t >= 0, t <= 9_007_199_254_740_991,
      valid(orientation, 4, 1), abs(Self.norm(orientation)-1) <= 0.01,
      valid(gyro, 3, 100), valid(accel, 3, 100), lastT == nil || t > lastT! else { return nil }
    let dt = lastT.map { t - $0 } ?? 0, gap = dt > 250
    raw = Self.unit(orientation)
    let angles = Self.angles(raw!)
    if anchor == nil { anchor = angles } else if newHeading { anchor![0] = angles[0]; centreState = RemoteCentreState() }
    newHeading = false
    var q = Self.unit(Self.multiply(Self.z(anchor![0]), raw!))
    let correction = RemoteCentre.ease(&centreState,pose:["orientation":q,"gyro":gyro,"accel":accel],t:t,enabled:autoCentre)
    if correction != 0 { let yaw=anchor![0]+correction * .pi/180;anchor![0]=atan2(sin(yaw),cos(yaw));q=Self.unit(Self.multiply(Self.z(anchor![0]),raw!)) }
    let difference = angles[0] - anchor![0]
    let target = [Self.clamp(atan2(sin(difference), cos(difference))/(25 * .pi/180)), Self.clamp(-(angles[1]-anchor![1])/(18 * .pi/180))]
    let k = lastT == nil || gap ? 1 : 1 - exp(-dt/25)
    pointer = (0..<2).map { pointer[$0] + k * (target[$0]-pointer[$0]) }; lastT = t
    if gap { cancel(); armed = false; calmSince = nil }
    var events: [Event] = []
    let speed = Self.norm(gyro), aw = Self.rotate(q, accel), gw = Self.rotate(q, gyro), f = Self.rotate(q, [0, 1, 0])
    let velocity = [gw[1]*f[2]-gw[2]*f[1], gw[2]*f[0]-gw[0]*f[2], gw[0]*f[1]-gw[1]*f[0]]
    let values = [max(0, aw[1]), max(0, aw[2]), max(0, -aw[2])], strength = values.max()!
    let flickDir = ["forward", "up", "down"][values.firstIndex(of: strength)!]
    let swingDir = abs(velocity[0]) >= abs(velocity[2])
      ? ((velocity[0] < 0) == (hand == "right") ? "forehand" : "backhand")
      : velocity[2] < 0 ? "overhead" : "underhand"
    func eventPower(_ a: Double) -> Double { max(0, min(1, a)) }
    if !armed {
      if speed < 2 && strength < 0.35 { if calmSince == nil { calmSince = t } } else { calmSince = nil }
      if t >= blockUntil, let calmSince, t - calmSince >= 100 { armed = true }
    }
    if armed {
      if swing == nil, speed >= 3, hypot(velocity[0], velocity[2]) >= 2 {
        swing = Gesture(start: t, peak: speed, t: t, dir: swingDir); flick = nil
      }
      if var s = swing {
        if speed > s.peak { s.peak = speed; s.t = t; s.dir = swingDir }
        if speed < 2 { if s.low == nil { s.low = t } } else { s.low = nil }
        swing = s
        if t - s.start > 500 { cancel(); armed = false; calmSince = nil; blockUntil = t + 300 }
        else if let low = s.low, t - low >= 40 {
          if low - s.start >= 40 && s.peak >= 4.5 {
            events.append(Event(name: "swing", payload: ["power": eventPower((s.peak-3)/9), "speed": s.peak, "dir": s.dir, "hand": hand, "t": s.t]))
          }
          cancel()
        }
      } else {
        if flick == nil, speed < 3, strength >= 0.8 { flick = Gesture(start: t, peak: strength, t: t, dir: flickDir) }
        if var s = flick {
          if strength > s.peak { s.peak = strength; s.t = t; s.dir = flickDir }
          if strength < 0.35 { if s.low == nil { s.low = t } } else { s.low = nil }
          flick = s
          if t - s.start > 180 || speed >= 3 { flick = nil }
          else if let low = s.low, t - low >= 20 {
            if low - s.start >= 20 && s.peak >= 1.2 {
              events.append(Event(name: "flick", payload: ["power": eventPower((s.peak-0.8)/2.2), "dir": s.dir, "t": s.t]))
            }
            flick = nil
          }
        }
      }
    }
    if !events.isEmpty { cancel(); armed = false; calmSince = nil; blockUntil = t + 300 }
    return Output(pointer: pointer, motion: ["orientation": q, "gyro": gyro, "accel": accel], events: events, t: t,centre:RemoteCentre.evaluate(["orientation":q,"gyro":gyro,"accel":accel],centred:centreState.centred))
  }
}

/// Every sensor sample is detected on the motion queue. Display/network work reads only the
/// latest output; gestures bypass that snapshot so a network frame cannot lose a peak.
final class RemoteMotionStream: @unchecked Sendable {
  private let lock = NSLock()
  private var detector = RemoteMotion()
  private var output: RemoteMotion.Output?
  private var history = RemoteMotionHistory()
  private var paused = false
  func setAutoCentre(_ enabled: Bool) { lock.lock(); defer { lock.unlock() }; detector.autoCentre=enabled }
  func setHand(_ hand: String) {
    lock.lock(); defer { lock.unlock() }
    if detector.hand != hand { detector.setHand(hand) }
  }
  func center(at t: Double) -> RemoteMotion.Event {
    lock.lock(); defer { lock.unlock() }
    let event = detector.center(t)
    if let current = output, let orientation = detector.centeredOrientation {
      var motion = current.motion; motion["orientation"] = orientation
      output = RemoteMotion.Output(pointer: [0, 0], motion: motion, events: [], t: current.t)
    }
    return event
  }
  func pause() { lock.lock(); defer { lock.unlock() }; detector.pauseDetection(); output = nil; history = RemoteMotionHistory() }
  func restart() { lock.lock(); defer { lock.unlock() }; detector.restart(); output = nil; history = RemoteMotionHistory() }
  func setPaused(_ value: Bool) {
    lock.lock(); defer { lock.unlock() }
    paused = value
    if value { detector.pauseDetection(); output = nil; history = RemoteMotionHistory() }
  }
  var latest: RemoteMotion.Output? { lock.lock(); defer { lock.unlock() }; return output }
  var display: (output: RemoteMotion.Output?, history: RemoteMotionHistory) {
    lock.lock(); defer { lock.unlock() }; return (output, history)
  }
  func update(_ sample: CMDeviceMotion) -> [RemoteMotion.Event] {
    update(timestamp: sample.timestamp, quaternion: sample.attitude.quaternion, rotationRate: sample.rotationRate, userAcceleration: sample.userAcceleration)
  }
  func update(timestamp: Double, quaternion q: CMQuaternion, rotationRate g: CMRotationRate, userAcceleration a: CMAcceleration) -> [RemoteMotion.Event] {
    update(t: timestamp*1000, orientation: [q.x, q.y, q.z, q.w], gyro: [g.x, g.y, g.z], accel: [a.x, a.y, a.z])
  }
  func update(t: Double, orientation: [Double], gyro: [Double], accel: [Double]) -> [RemoteMotion.Event] {
    lock.lock(); defer { lock.unlock() }
    guard !paused, let next = detector.sample(t: t, orientation: orientation, gyro: gyro, accel: accel) else { return [] }
    output = next
    history.append(next)
    return next.events
  }
}

/// Four seconds of actual sensor readings, including peaks between display frames.
/// A fixed cap also bounds memory if a test or a device supplies a higher sample rate.
struct RemoteMotionHistory {
  struct Sample {
    let t: Double
    let gyro: [Double]
    let accel: [Double]
  }
  static let duration = 4_000.0
  static let capacity = 480
  private(set) var samples: [Sample] = []
  mutating func append(_ output: RemoteMotion.Output) {
    guard let gyro = output.motion["gyro"], let accel = output.motion["accel"],
      gyro.count == 3, accel.count == 3, output.t.isFinite,
      (gyro + accel).allSatisfy(\.isFinite), samples.last.map({ output.t > $0.t }) ?? true else { return }
    samples.append(Sample(t: output.t, gyro: gyro, accel: accel))
    let cutoff = output.t - Self.duration
    let expired = samples.prefix { $0.t < cutoff }.count
    let trim = max(expired, samples.count - Self.capacity)
    if trim > 0 { samples.removeFirst(trim) }
  }
  /// Display units only. The detector, history and wire retain radians/second.
  func range(rotation: Bool) -> Double {
    let steps: [Double] = rotation ? [90,180,360,720,1440,2880,5760] : [0.5,1,2,5,10,20,50,100]
    let maximum = samples.flatMap { rotation ? $0.gyro.map { $0 * 180 / .pi } : $0.accel }.map(abs).max() ?? 0
    return steps.first { $0 >= maximum } ?? steps.last!
  }
}
