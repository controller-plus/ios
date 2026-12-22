import Foundation
import StoreKit
import UIKit

/// One foreground game. Only changes to controls reach this object. Never use
/// score, result, purchases, ratings, a connection timer or the game's title.
struct PlayedGame {
  private var axes = [Double](repeating: 0, count: 4)
  private var buttons = [Double](repeating: 0, count: 16)
  private var previous: TimeInterval?
  private var interrupted = false
  mutating func pause() { interrupted = true }
  private(set) var seconds: TimeInterval = 0

  mutating func controls(_ input: Controls, at now: TimeInterval) {
    var changed = false
    for i in axes.indices where abs(input.axes[i] - axes[i]) >= 0.15 {
      axes[i] = input.axes[i]
      if abs(axes[i]) >= 0.15 { changed = true }
    }
    for i in buttons.indices where abs(input.buttons[i] - buttons[i]) >= 0.15 {
      buttons[i] = input.buttons[i]
      if buttons[i] >= 0.15 { changed = true }
    }
    if changed { action(at: now) }
  }

  mutating func action(at now: TimeInterval) {
    if let previous {
      let gap = now - previous
      if gap < 0 || gap >= 90 { seconds = 0 }
      else if !interrupted && gap <= 10 { seconds += gap }
    }
    interrupted = false
    previous = now
  }

  func qualifies(at now: TimeInterval) -> Bool {
    guard let previous else { return false }
    return seconds >= 600 && (0...45).contains(now - previous)
  }
}

/// A ticket is valid only during the short, uninterrupted return to pairing.
/// Remember requests, never whether the store showed a card or received a rating.
@MainActor final class PlayReview {
  struct Ticket: Equatable {
    fileprivate let number: Int
    fileprivate let endedAt: TimeInterval
  }
  var game = PlayedGame()
  private var serial = 0
  private var pending: Ticket?
  private var task: Task<Void, Never>?
  private let defaults: UserDefaults
  private let key = "gameReview.lastRequest"
  init(defaults: UserDefaults = .standard) { self.defaults = defaults }

  func cancel() {
    pending = nil
    task?.cancel()
    task = nil
  }

  func pause() { game.pause(); cancel() }

  func reset() {
    cancel()
    game = PlayedGame()
  }

  func arm(at now: TimeInterval) -> Ticket {
    cancel()
    serial += 1
    let ticket = Ticket(number: serial, endedAt: now)
    pending = ticket
    return ticket
  }

  func claim(_ ticket: Ticket, at now: TimeInterval, wall: TimeInterval, version: String, idle: Bool) -> Bool {
    guard pending == ticket else { return false }
    pending = nil
    guard idle, (2...12).contains(now - ticket.endedAt), !version.isEmpty else { return false }
    if let last = defaults.dictionary(forKey: key) {
      guard last["version"] as? String != version,
            let date = last["date"] as? Double, wall - date >= 180 * 86400 else { return false }
    }
    defaults.set(["version": version, "date": wall], forKey: key)
    return true
  }

  func afterLeaving(scene: UIWindowScene, idle: @escaping @MainActor () -> Bool) {
    #if CONTROLLER_PLUS_STORE && !DEBUG
    let ticket = arm(at: ProcessInfo.processInfo.systemUptime)
    task = Task { [weak self, weak scene] in
      do { try await Task.sleep(for: .milliseconds(2100)) } catch { return }
      guard let self, let scene, let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            self.claim(ticket, at: ProcessInfo.processInfo.systemUptime, wall: Date().timeIntervalSince1970,
                       version: version, idle: scene.activationState == .foregroundActive && idle()) else { return }
      if #available(iOS 18.0, *) { AppStore.requestReview(in: scene) }
      else { SKStoreReviewController.requestReview(in: scene) }
    }
    #endif
  }
}
