import Foundation

/// Network timestamps measure time within this app, never the age of the device's boot.
/// The host estimates the clock offset, so an arbitrary app-local origin preserves timing.
struct AppEventTimebase {
  let origin: Double
  init(origin: Double = ProcessInfo.processInfo.systemUptime * 1000) { self.origin = origin }
  func elapsed(_ source: Double) -> Double {
    guard source.isFinite, origin.isFinite else { return 0 }
    return max(0, source - origin)
  }
}
