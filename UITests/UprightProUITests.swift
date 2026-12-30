import XCTest

/// The upright Remote's settings console has its own Get Pro key under the screen, and it opens
/// Pro. Every setting comes from this launch's arguments, so nothing is left stored.
final class UprightProUITests: XCTestCase {
  @MainActor func testGetProUnderTheUprightSettingsScreenOpensPro() throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = ["--capture", "-controller-mode", "remote", "-press.sound", "off", "-feedback.sound", "NO", "-analytics.enabled", "NO"]
    app.launch(); defer { app.terminate() }
    let menu = app.buttons["remote-menu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 10))
    menu.tap()
    let pro = app.buttons["get-pro"], dpad = app.buttons["dpad.up"]
    XCTAssertTrue(pro.waitForExistence(timeout: 5), "the upright settings console has a Get Pro key")
    let window = app.windows.firstMatch.frame
    XCTAssertGreaterThan(window.height, window.width, "the console is upright")
    let language = app.buttons.matching(NSPredicate(format: "label == 'Language'")).firstMatch
    XCTAssertTrue(language.exists, "it shares its row with the Language key")
    XCTAssertGreaterThan(pro.frame.minX, language.frame.maxX, "beside it, not over it")
    XCTAssertLessThan(pro.frame.maxX, window.maxX - 16, "inside the body")
    if dpad.exists { XCTAssertLessThan(pro.frame.maxY, dpad.frame.minY, "above the D-pad") }
    XCTAssertTrue(["Get Pro", "Pro is active"].contains(pro.label))
    pro.tap()
    XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout: 5), "it opens Pro")
  }
}

// StoreKit Testing only: no Apple Account, store credentials, or remote store configuration.
// Brought in from the iPhone 1.13.1 StoreKit test (qa/storekit-ios); tests 05, 07 and 08 check
// that an open Pro page and the console's Pro key follow refunds, approvals and purchases.
import StoreKitTest

final class StoreKitPurchaseUITests: XCTestCase {
  private let lifetime = "pro.controller.plus"
  private let monthly = "pro.controller.plus.monthly"
  private let annual = "pro.controller.plus.annual"

  @MainActor private func startSession(openPro: Bool = true, dialogs: Bool = true) async throws -> (SKTestSession, XCUIApplication) {
    continueAfterFailure = false
    let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/ControllerPlusStoreKit.storekit")
    let session = try SKTestSession(contentsOf: config)
    session.resetToDefaultState()
    session.disableDialogs = true
    session.timeRate = .realTime
    session.clearTransactions()
    // A setup local StoreKit rejected does not keep its overrides: stop before the app asks for
    // products (it would fall through to Apple's sandbox). The generated UI runner must be marked
    // for development like the app (see the StoreKitPurchaseTests note).
    try XCTSkipUnless(session.disableDialogs, "Local StoreKit did not accept its configuration in the UI runner")
    try await session.setSimulatedError(nil, forAPI: .loadProducts)
    session.disableDialogs = !dialogs
    let app = XCUIApplication()
    app.launchArguments = ["--free", "--capture", "-controller-mode", "remote", "-press.sound", "off",
      // Run the core StoreKit suite first to seed typed sound/analytics preferences.
      "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    if openPro { app.launchArguments += ["--screen", "pro"] }
    XCUIDevice.shared.orientation = .portrait
    app.launch()
    acknowledgeLocalAuthentication(app)
    addTeardownBlock { @MainActor in
      app.terminate()
      session.clearTransactions()
      session.resetToDefaultState()
    }
    if openPro { XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout: 20)) }
    return (session, app)
  }

  @MainActor private func wait(_ description: String, timeout: TimeInterval = 12, _ check: @escaping () -> Bool) {
    let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in check() }, object: nil)], timeout: timeout)
    XCTAssertEqual(result, .completed, description)
  }

  @MainActor private func isActive(_ app: XCUIApplication) -> Bool {
    app.staticTexts["pro-active"].exists && app.buttons["pro-buy"].label == "Pro is active"
  }

  @MainActor private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  @MainActor private func choose(_ product: String, app: XCUIApplication) {
    let plan = app.buttons["pro-plan-" + product]
    XCTAssertTrue(plan.waitForExistence(timeout: 15))
    let price = product == monthly ? "$2.49" : product == annual ? "$19.49" : "$59.49"
    wait("Exact local StoreKit fixture price must load before buying") { plan.label.contains(price) }
    plan.tap()
    XCTAssertTrue(app.buttons["pro-buy"].isEnabled)
  }

  @MainActor private func acknowledgeLocalAuthentication(_ app: XCUIApplication) {
    // Only acknowledge Xcode's simulated prompt. Never enter an Apple Account or credentials.
    for surface in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
      let body = surface.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "simulate authenticating", "Environment: Xcode")).firstMatch
      if body.exists {
        capture("simulated-authentication-xcode")
        surface.buttons["OK"].tap()
        print("STOREKIT_UI acknowledged simulated authentication; Environment: Xcode; no credentials")
        return
      }
    }
  }

  @MainActor private func finishRestore(_ app: XCUIApplication) {
    let deadline = Date().addingTimeInterval(20)
    while Date() < deadline {
      acknowledgeLocalAuthentication(app)
      if app.staticTexts["pro-status"].label.contains("Purchase restored") { return }
      RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }
    capture("restore-result")
    XCTFail("Restore did not display Purchase restored")
  }

  @MainActor private func confirmLocalPurchase(_ app: XCUIApplication) throws {
    let confirm = try XCTUnwrap(purchaseSheetButton(["Purchase", "Buy", "Confirm", "Subscribe"], app: app), "Local purchase confirmation must appear")
    capture("local-purchase-confirmation")
    confirm.tap()
    let ok = try XCTUnwrap(purchaseSheetButton(["OK"], app: app), "Acknowledge the StoreKit success alert before waiting for Product.purchase to return")
    capture("local-purchase-success-xcode")
    print("STOREKIT_UI local purchase confirmed; success alert acknowledged")
    ok.tap()
  }

  @MainActor private func buy(_ product: String, app: XCUIApplication) throws {
    choose(product, app: app)
    app.buttons["pro-buy"].tap()
    try confirmLocalPurchase(app)
    wait("Pro did not activate after app GET PRO") { self.isActive(app) }
    XCTAssertFalse(app.buttons["pro-buy"].isEnabled)
    print("STOREKIT_UI bought=\(product) screen=PRO IS ACTIVE buyEnabled=false")
  }

  @MainActor private func reopen(_ app: XCUIApplication) {
    app.buttons["pro-close"].tap()
    let pro = app.buttons["get-pro"]
    if !pro.exists {
      let menu = app.buttons["remote-menu"].exists ? app.buttons["remote-menu"] : app.buttons["Controller options"].firstMatch
      XCTAssertTrue(menu.waitForExistence(timeout: 10))
      menu.tap()
    }
    XCTAssertTrue(pro.waitForExistence(timeout: 10))
    pro.tap()
    XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout: 10))
  }

  @MainActor private func purchaseSheetButton(_ names: [String], app: XCUIApplication) -> XCUIElement? {
    let apps = [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")]
    // The system sheet can take several seconds on a loaded Mac; the Pro page's own Close key is
    // never the sheet's.
    for _ in 0..<60 {
      for candidate in apps {
        let buttons = candidate.buttons.matching(NSPredicate(format: "label IN %@ AND NOT (identifier IN %@)", names, ["pro-close"]))
        for button in buttons.allElementsBoundByIndex where button.exists && button.isHittable { return button }
      }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    let tree = XCTAttachment(string: apps.map(\.debugDescription).joined(separator: "\n\n"))
    tree.name = "purchase-sheet-accessibility"
    tree.lifetime = .keepAlways
    add(tree)
    return nil
  }

  @MainActor func test01GetProShowsThreePricedPlans() async throws {
    let (_, app) = try await startSession()
    for (id, price) in [(monthly, "$2.49"), (annual, "$19.49"), (lifetime, "$59.49")] {
      let plan = app.buttons["pro-plan-" + id]
      XCTAssertTrue(plan.waitForExistence(timeout: 15))
      wait("Missing StoreKit fixture price \(price)") { plan.label.contains(price) }
      XCTAssertTrue(plan.isHittable)
      print("STOREKIT_UI plan=\(id) label=\(plan.label) hittable=true")
    }
    XCTAssertFalse(isActive(app))
    XCTAssertEqual(app.staticTexts["pro-summary"].label, "Play for free. Pro adds custom looks, sounds and effects.")
    XCTAssertTrue(app.buttons["pro-buy"].isEnabled)
    capture("01-get-pro-before-purchase")
  }

  @MainActor func test02BuyLifetimeShowsPro() async throws {
    let (session, app) = try await startSession()
    choose(lifetime, app: app)
    capture("02-get-pro-before-lifetime")
    app.buttons["pro-buy"].tap()
    try confirmLocalPurchase(app)
    wait("Lifetime purchase did not show Pro") { self.isActive(app) }
    XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == lifetime }.count, 1)
    XCTAssertFalse(app.buttons["pro-buy"].isEnabled)
    // Pro that is active no longer asks for Get Pro.
    XCTAssertFalse(app.staticTexts["pro-summary"].label.contains("Pro adds"))
    capture("02-get-pro-after-lifetime")
    print("STOREKIT_UI 02 lifetime transactionCount=1 screen=PRO IS ACTIVE")
  }

  @MainActor func test03RestoreAfterAppProcessRestartSameSession() async throws {
    let (session, app) = try await startSession()
    try buy(lifetime, app: app)
    let original = session.allTransactions().map(\.identifier)
    app.terminate()
    // The app stores no Pro entitlement flag; terminating clears its entire in-memory
    // Purchases.shared. Keep the same SKTestSession and its transaction history.
    app.launch()
    XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout: 20))
    let restoredAtLaunch = isActive(app)
    let restore = app.buttons["pro-restore"]
    XCTAssertTrue(restore.waitForExistence(timeout: 10))
    restore.tap()
    finishRestore(app)
    XCTAssertTrue(isActive(app))
    XCTAssertEqual(session.allTransactions().map(\.identifier), original)
    capture("03-restored-after-process-restart")
    print("STOREKIT_UI 03 freshProcess=true sameSession=true automaticLaunchRestore=\(restoredAtLaunch) RESTORE=PURCHASE RESTORED screen=PRO IS ACTIVE")
  }

  @MainActor func test04MonthlyExpiresAtForegroundCheckAndRenews() async throws {
    let (session, app) = try await startSession()
    try buy(monthly, app: app)
    try session.expireSubscription(productIdentifier: monthly)
    app.terminate()
    app.launch()
    acknowledgeLocalAuthentication(app)
    XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout: 15))
    wait("Expired monthly Pro still active after next launch check") { !self.isActive(app) && app.buttons["pro-buy"].isEnabled }
    capture("04-monthly-expired")
    print("STOREKIT_UI 04 expireSubscription; next launch check; screen=GET PRO")
    try buy(monthly, app: app)
    XCTAssertTrue(isActive(app))
    capture("04-monthly-renewed")
    print("STOREKIT_UI 04 renewed expired subscription through GET PRO; screen=PRO IS ACTIVE")
  }

  @MainActor func test05LifetimeRefundEndsPro() async throws {
    let (session, app) = try await startSession()
    try buy(lifetime, app: app)
    let tx = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == lifetime })
    try session.refundTransaction(identifier: tx.identifier)
    // Capture whether the already-open page reacts, then check the next opened page.
    RunLoop.current.run(until: Date().addingTimeInterval(2))
    let openPageStillActive = isActive(app)
    capture("05-refund-open-page")
    reopen(app)
    wait("Refunded lifetime purchase still reports Pro") { !self.isActive(app) && app.buttons["pro-buy"].isEnabled }
    capture("05-refund-reopened-page")
    print("STOREKIT_UI 05 refundTransaction; openPageStillActive=\(openPageStillActive); reopened screen=GET PRO")
    XCTAssertFalse(openPageStillActive, "Refund revokes Pro, but the already-open page must stop displaying PRO IS ACTIVE")
  }

  @MainActor func test06CancelActualPurchaseSheet() async throws {
    let (session, app) = try await startSession(dialogs: true)
    choose(lifetime, app: app)
    app.buttons["pro-buy"].tap()
    capture("06-purchase-sheet")
    let cancel = try XCTUnwrap(purchaseSheetButton(["Cancel", "Cancel purchase", "Close"], app: app), "Actual local StoreKit purchase sheet must offer Cancel")
    print("STOREKIT_UI 06 purchaseSheetCancelButton=\(cancel.label)")
    cancel.tap()
    wait("Purchase cancellation did not return to usable Get Pro screen") { app.buttons["pro-buy"].isEnabled }
    XCTAssertFalse(isActive(app))
    XCTAssertTrue(session.allTransactions().isEmpty)
    XCTAssertEqual(app.state, .runningForeground)
    capture("06-cancelled-no-pro")
    print("STOREKIT_UI 06 cancelled actual sheet; transactionCount=0 screen=GET PRO app=runningForeground")
  }

  @MainActor func test07AskToBuyPendingThenApprovedOnOpenScreen() async throws {
    let (session, app) = try await startSession(dialogs: false)
    session.askToBuyEnabled = true
    choose(lifetime, app: app)
    app.buttons["pro-buy"].tap()
    wait("Ask to Buy did not become pending") { session.allTransactions().contains { $0.pendingAskToBuyConfirmation } }
    wait("Pending purchase left the app busy") { app.buttons["pro-buy"].isEnabled }
    XCTAssertFalse(isActive(app))
    capture("07-ask-to-buy-pending")
    let pending = try XCTUnwrap(session.allTransactions().first { $0.pendingAskToBuyConfirmation })
    print("STOREKIT_UI 07 pending=true screen=GET PRO")
    try session.approveAskToBuyTransaction(identifier: pending.identifier)
    let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.isActive(app) }, object: nil)
    let result = XCTWaiter.wait(for: [expectation], timeout: 10)
    capture("07-ask-to-buy-after-approval-open-page")
    print("STOREKIT_UI 07 approved; openPageActive=\(isActive(app))")
    if result != .completed {
      reopen(app)
      wait("Approved purchase did not grant Pro even after reopening") { self.isActive(app) }
      capture("07-ask-to-buy-after-approval-reopened")
      print("STOREKIT_UI 07 approved; reopenedPageActive=\(isActive(app))")
    }
    XCTAssertEqual(result, .completed, "ProView must reflect approved Ask to Buy while open; app entitlement and reopened page are recorded separately.")
  }

  @MainActor func test08ReviewerMenuBuyReturnAndRestore() async throws {
    let (session, app) = try await startSession(openPro: false, dialogs: true)
    let menu = app.buttons["remote-menu"].exists ? app.buttons["remote-menu"] : app.buttons["Controller options"].firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 20))
    menu.tap()
    let pro = app.buttons["get-pro"]
    XCTAssertTrue(pro.waitForExistence(timeout: 10))
    XCTAssertEqual(pro.label, "Get Pro")
    pro.tap()
    XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout: 10))
    choose(lifetime, app: app)
    capture("08-reviewer-get-pro-before")
    app.buttons["pro-buy"].tap()
    let confirm = try XCTUnwrap(purchaseSheetButton(["Buy", "Purchase", "Confirm", "Subscribe"], app: app), "Local StoreKit purchase confirmation")
    capture("08-reviewer-purchase-sheet")
    print("STOREKIT_UI 08 purchaseSheetConfirmButton=\(confirm.label)")
    confirm.tap()
    let ok = try XCTUnwrap(purchaseSheetButton(["OK"], app: app), "Acknowledge local StoreKit purchase success")
    capture("08-reviewer-success-xcode")
    ok.tap()
    wait("Reviewer purchase did not activate Pro", timeout: 20) { self.isActive(app) }
    capture("08-reviewer-get-pro-after")
    app.buttons["pro-close"].tap()
    XCTAssertTrue(pro.waitForExistence(timeout: 10))
    let menuExpectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in pro.label == "Pro is active" }, object: nil)
    let menuResult = XCTWaiter.wait(for: [menuExpectation], timeout: 5)
    let menuLabel = pro.label
    capture("08-reviewer-return-menu")
    print("STOREKIT_UI 08 returned to MENU; label=\(menuLabel); expected=Pro is active")
    pro.tap()
    XCTAssertTrue(isActive(app), "Reopened paywall proves purchase remains active even if MENU is stale")
    app.buttons["pro-restore"].tap()
    finishRestore(app)
    XCTAssertTrue(isActive(app))
    XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == lifetime }.count, 1)
    capture("08-reviewer-restored")
    print("STOREKIT_UI 08 MENU -> GET PRO -> actual purchase sheet -> returnLabel=\(menuLabel) -> RESTORE: PURCHASE RESTORED; reopenedPaywallActive=true")
    XCTAssertEqual(menuResult, .completed, "MENU must reflect the completed purchase without reopening the app")
  }
}
