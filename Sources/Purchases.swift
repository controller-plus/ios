import Foundation
import StoreKit

/// Controller+ Pro, sold three ways (Kaan's plan, 5 Nov 2026): a month, a year (auto-renewable
/// subscriptions in one group) or once for life. Any active one is Pro. Prices and periods come
/// from the App Store.
@MainActor final class Purchases {
  static let shared = Purchases()
  nonisolated static let monthlyID = "pro.controller.plus.monthly"
  nonisolated static let annualID = "pro.controller.plus.annual"
  nonisolated static let lifetimeID = "pro.controller.plus"
  /// The plans in the order the Pro page shows them.
  nonisolated static let productIDs = [monthlyID, annualID, lifetimeID]
  var onChanged: (() -> Void)?
  /// Posted (on the main actor) every time the entitlement is checked again: a purchase, a
  /// restore, a refund, an expiry, an Ask to Buy approval, launch or a return to the app. Every
  /// screen that shows Pro (an open Pro page, the console's Pro key) follows it at once.
  static let changed = Notification.Name("ControllerPlus.Purchases.changed")
  private(set) var entitled = false
  /// The product that makes this phone Pro (the lifetime one wins over a subscription).
  private(set) var entitledProduct: String?
  private(set) var proof: String?
  private(set) var products: [String: Product] = [:]
  /// The plans the store returned, in page order.
  var plans: [Product] { Self.productIDs.compactMap { products[$0] } }
#if DEBUG
  /// Tests of the real (local) store turn Debug's Pro preview off without relaunching the app
  /// (a launch with --free turns it off for the app itself).
  static var previewOff = false
#endif
  var preview: Bool {
#if DEBUG
    // Debug builds preview Pro, except for captures of the free app (store screenshots: --free).
    !Self.previewOff && !ProcessInfo.processInfo.arguments.contains("--free")
#else
    Bundle.main.object(forInfoDictionaryKey: "ControllerPlusPreRelease") as? Bool ?? false
#endif
  }
  var available: Bool { entitled || preview }
  private var updates: Task<Void, Never>?
  /// Purchases that finish outside the Buy button: Ask to Buy approvals, interrupted or delayed
  /// payments, renewals, refunds. Started once at launch.
  func listen() {
    guard updates == nil else { return }
    updates = Task { [weak self] in
      for await result in Transaction.updates {
        guard case .verified(let tx) = result else { continue }
        await tx.finish()
        guard let self else { return }
        if Self.productIDs.contains(tx.productID), tx.revocationDate == nil, tx.ownershipType == .purchased,
           tx.purchaseDate > Date().addingTimeInterval(-14 * 86400) {
          if self.products[tx.productID] == nil { try? await self.load() }
          if let product = self.products[tx.productID] { Analytics.shared.purchased(product, transaction: tx.id, original: tx.originalID) }
        }
        await self.restoreState()
      }
    }
  }
  func load() async throws {
    for product in try await Product.products(for: Self.productIDs) { products[product.id] = product }
    await restoreState()
  }
  func restoreState() async {
    var best: (product: String, jws: String)?
    for await result in Transaction.currentEntitlements {
      guard case .verified(let tx) = result, Self.productIDs.contains(tx.productID), tx.revocationDate == nil else { continue }
      if let expires = tx.expirationDate, expires < Date() { continue }
      if best == nil || tx.productID == Self.lifetimeID { best = (tx.productID, result.jwsRepresentation) }
    }
    entitled = best != nil
    entitledProduct = best?.product
    proof = best.map { "{\"provider\":\"apple\",\"jws\":\"" + $0.jws + "\"}" }
    onChanged?()
    NotificationCenter.default.post(name: Self.changed, object: self)
  }
  /// How a Buy ended. Only `active` means a verified purchase made this phone Pro.
  enum Outcome: Equatable {
    /// Verified, finished and Pro is active.
    case active
    /// The user closed the App Store sheet.
    case cancelled
    /// Waiting for approval (Ask to Buy) or for the payment to clear; `listen()` finishes it.
    case pending
    /// No product, an unverified transaction, or a verified one that did not make Pro active.
    case failed
  }
  /// Buys a plan (by default the monthly one, the lowest entry price).
  func buy(_ id: String = monthlyID) async throws -> Bool { try await purchase(id) == .active }
  /// Buys exactly `id` and says how it ended. Errors from the store are thrown.
  func purchase(_ id: String) async throws -> Outcome {
    if products[id] == nil { try await load() }
    guard let product = products[id] else { return .failed }
    switch try await product.purchase(options: Analytics.shared.accountToken.map { [.appAccountToken($0)] } ?? []) {
    case .success(let verification):
      guard case .verified(let transaction) = verification else { return .failed }
      await transaction.finish()
      Analytics.shared.purchased(product, transaction: transaction.id, original: transaction.originalID)
      await restoreState()
      return entitled ? .active : .failed
    case .pending: return .pending
    case .userCancelled: return .cancelled
    @unknown default: return .failed
    }
  }
  func restore() async throws {
    try await AppStore.sync()
    await restoreState()
  }
}
