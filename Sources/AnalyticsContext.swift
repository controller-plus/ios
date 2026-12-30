import Foundation
import UIKit

/// The coarse environment fields added to perf_* events, first_open and app_open:
/// build number, how the app was installed, OS family and major version, device class and the
/// chosen interface language. Worked out once per process; no device model or identifier.
struct AnalyticsContext: Equatable {
  var build: String?
  var env: String
  var os: String
  var osMajor: Int
  var device: String

  @MainActor static func current(build: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) -> AnalyticsContext {
    let onMac = ProcessInfo.processInfo.isiOSAppOnMac || ProcessInfo.processInfo.isMacCatalystApp
    let idiom = UIDevice.current.userInterfaceIdiom
    return AnalyticsContext(
      build: PerfLimits.build(build), env: environment(), os: onMac ? "mac" : "ios",
      osMajor: min(100, max(1, ProcessInfo.processInfo.operatingSystemVersion.majorVersion)),
      device: onMac || idiom == .mac ? "computer" : idiom == .phone ? "phone" : idiom == .pad ? "tablet" : "other")
  }

  /// Debug and simulator builds say so; TestFlight builds carry a sandbox receipt; builds with
  /// an embedded provisioning profile are development, ad hoc or enterprise installs.
  static func environment(bundle: Bundle = .main) -> String {
    #if targetEnvironment(simulator)
    return "simulator"
    #elseif DEBUG
    return "debug"
    #else
    if bundle.path(forResource: "embedded", ofType: "mobileprovision") != nil { return "sideload" }
    // Key-value access keeps the receipt's file name check without the deprecated accessor.
    if let receipt = bundle.value(forKey: "appStoreReceiptURL") as? URL {
      return receipt.lastPathComponent == "sandboxReceipt" ? "testflight" : "appstore"
    }
    return "unknown"
    #endif
  }

  /// Fields for an event; lang is the interface's BCP 47 tag (as chosen in the app), screen one
  /// of the contract's screen names. Missing values are left out.
  func fields(lang: String?, screen: String? = nil) -> [String: Any] {
    var p: [String: Any] = ["env": env, "os": os, "osMajor": osMajor, "device": device]
    if let build { p["build"] = build }
    if let lang = Self.language(lang) { p["lang"] = lang }
    if let screen, Self.screens.contains(screen) { p["screen"] = screen }
    return p
  }

  static let screens: Set<String> = ["home", "scanner", "code", "menu", "gamepad", "wheel", "flight", "remote", "game",
                                     "practice", "pro", "guide", "support", "computer", "bluetooth", "desktop", "site", "unknown"]
  /// A short BCP 47 tag (letters, digits and hyphens, at most 35 characters), else nil.
  static func language(_ tag: String?) -> String? {
    guard let tag, (2...35).contains(tag.utf8.count), tag.utf8.first.map({ (65...90).contains($0) || (97...122).contains($0) }) == true,
          tag.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }) else { return nil }
    return tag
  }
}
