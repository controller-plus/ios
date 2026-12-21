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
  /// UI notifications follow changes of plan. Refreshing a receipt alone leaves the controls alone.
  static let changed = Notification.Name("ControllerPlus.Purchases.changed")
  /// The first frame can use local access. Only a fresh, verified transaction supplies relay proof.
  struct CachedPlan: Codable, Equatable {
    let product: String
    let expires: Date?
    func active(at now: Date) -> Bool {
      switch product {
      case Purchases.lifetimeID: return expires == nil
      case Purchases.monthlyID, Purchases.annualID: return expires.map { $0 > now } == true
      default: return false
      }
    }
  }
  private let defaults: UserDefaults
  static let cacheKey = "purchases.localPlan.v1"
  private(set) var entitledProduct: String?
  var entitled: Bool { entitledProduct != nil }
  private(set) var proof: String?
  var onProofChanged: ((String) -> Void)?
  /// On upgrade there may be a saved paid look but no cache yet. Only paint that look
  /// while checking. It cannot confer Pro, unlock editing, or authorize a relay.
  private(set) var checkingSavedLook: Bool
  private var revision = 0
  init(defaults: UserDefaults = .standard, now: Date = Date()) {
    self.defaults = defaults
    let bytes = defaults.data(forKey: Self.cacheKey)
    let cached = bytes.flatMap { try? JSONDecoder().decode(CachedPlan.self, from: $0) }
    let active = cached?.active(at: now) == true
    entitledProduct = active ? cached?.product : nil
    checkingSavedLook = bytes == nil || (!active && cached?.expires != nil)
  }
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
    revision += 1
    let request = revision
    var best: (plan: CachedPlan, jws: String)?
    var uncertain = false
    for await result in Transaction.currentEntitlements {
      guard case .verified(let tx) = result else {
        // An unverified result cannot grant access or erase a still-valid local choice.
        if result.unsafePayloadValue.productID == entitledProduct { uncertain = true }
        continue
      }
      guard Self.productIDs.contains(tx.productID), tx.revocationDate == nil, !tx.isUpgraded else { continue }
      // A verified billing grace period can outlast the original paid term.
      var expires = tx.expirationDate
      if let end = expires, end <= Date() {
        guard let status = await tx.subscriptionStatus, status.state == .inGracePeriod,
              case .verified(let renewal) = status.renewalInfo,
              let grace = renewal.gracePeriodExpirationDate, grace > Date() else { continue }
        expires = grace
      }
      let plan = CachedPlan(product: tx.productID, expires: expires)
      guard plan.active(at: Date()) else { continue }
      if best == nil || tx.productID == Self.lifetimeID { best = (plan, result.jwsRepresentation) }
    }
    guard !Task.isCancelled, request == revision, best != nil || !uncertain else { return }
    applyVerifiedInventory(best?.plan, jws: best?.jws)
  }
  private func applyVerifiedInventory(_ plan: CachedPlan?, jws: String?) {
    let changed = checkingSavedLook || entitledProduct != plan?.product
    let previousProof = proof
    // Empty data marks a completed free inventory, distinct from the first launch after update.
    let bytes = plan.flatMap { try? JSONEncoder().encode($0) } ?? Data()
    if bytes != defaults.data(forKey: Self.cacheKey) { defaults.set(bytes, forKey: Self.cacheKey) }
    checkingSavedLook = false
    entitledProduct = plan?.product
    proof = jws.map { "{\"provider\":\"apple\",\"jws\":\"" + $0 + "\"}" }
    if let proof, previousProof != proof { onProofChanged?(proof) }
    if changed {
      onChanged?()
      NotificationCenter.default.post(name: Self.changed, object: self)
    }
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
