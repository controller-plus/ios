@testable import ControllerPlus
import Foundation
import StoreKitTest

/// The unit-test bundle's principal class (NSPrincipalClass in project.yml), made once before any
/// test runs. A page that shows Pro asks the store for its prices. Without a local store that
/// request goes to Apple's sandbox, can take minutes, and its answer (the real prices) can land in
/// a later test: in a fast run it landed in StoreKitPurchaseTests and replaced the file's products.
/// Here every store request is answered from tests/ControllerPlusStoreKit.storekit (synthetic
/// prices) from the start; StoreKitPurchaseTests still starts a session of its own for each test.
@objc(ControllerPlusTestBundle) final class TestBundle: NSObject {
  static var store: SKTestSession?
  override init() {
    super.init()
    // Existing analytics tests describe the first-party build; each personal-build test sets its own mode.
    MainActor.assumeIsolated { Analytics.reporting = .firstParty }
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("ControllerPlusStoreKit.storekit")
    guard let store = try? SKTestSession(contentsOf: file) else { return }
    store.disableDialogs = true
    Self.store = store
  }
}
