import XCTest

final class ControllerUITests: XCTestCase {
    private let origin = ProcessInfo.processInfo.environment["CONTROLLER_PLUS_PAIRING_ORIGIN"] ?? "http://127.0.0.1:4348"
    private func fixture(_ path: String) throws -> [String:Any] {
        let data=try Data(contentsOf:URL(string:origin+"/"+path)!)
        return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
    }
    @MainActor func testSecurePairingTouchAndRelease() throws {
        continueAfterFailure=false
        let config=try fixture("config")
        _=try fixture("reset")
        let app=XCUIApplication()
        // Start from the plain gamepad whatever an earlier run left in settings.
        app.launchArguments=["--capture","--join",try XCTUnwrap(config["ios"] as? String),"-controller-mode","gamepad","-controller-labels","standard"]
        app.launch()
        let action=app.buttons["face.south"]
        XCTAssertTrue(action.waitForExistence(timeout:15),"The paired native gamepad did not appear.")
        action.press(forDuration:0.4)
        let seen=expectation(description:"Touch reached the companion and was released")
        Task { @MainActor in
            for _ in 0..<30 {
                if let status=try? fixture("status"),status["pressed"] as? Bool==true,status["released"] as? Bool==true {seen.fulfill();return}
                try? await Task.sleep(for:.milliseconds(100))
            }
        }
        wait(for:[seen],timeout:5)
        let status=try fixture("status")
        let players=try XCTUnwrap(status["players"] as? [[String:Any]])
        XCTAssertTrue(players.contains{$0["secure"] as? Bool==true},"Native pairing must use the QR-pinned TLS route.")
        // Fixtures that can drive game feedback check it; others report skip.
        if try fixture("feedback")["skip"] as? Bool != true {
        let feedback = expectation(description: "The phone handles a game feedback request")
        Task { @MainActor in
            for _ in 0..<30 {
                if let response=try? fixture("status"), let results=response["feedback"] as? [[String:Any]], results.contains(where: {$0["id"] as? String == "qa-cue"}) && results.contains(where: {$0["id"] as? String == "qa-custom" && $0["status"] as? String == "played"}) { feedback.fulfill(); return }
                try? await Task.sleep(for:.milliseconds(100))
            }
        }
        wait(for:[feedback],timeout:5)
        }
        // Settings live on the controller's LCD: MENU, then the Connection row.
        app.buttons["Controller options"].tap()
        let settings=app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout:3),"Settings opened on the LCD.")
        // The controller drives its own menu: Help and more, D-pad down to Connection, then A.
        openMenuList(.help,app)
        let row=app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Connection.*' AND selected == true")).firstMatch
        for _ in 0..<64 where !row.exists { app.buttons["dpad.down"].tap() }
        XCTAssertTrue(row.waitForExistence(timeout:3),"D-pad down reaches the Connection row.")
        app.buttons["face.south"].tap()
        let details=app.textViews["connection-log"]
        XCTAssertTrue(details.waitForExistence(timeout:3),"The LCD opens connection details.")
        let measured=(details.value as? String ?? "").lowercased()
        XCTAssertTrue(measured.contains("secure websocket") && measured.contains("route:") && measured.contains("last "),"The LCD shows the secure route and connection journal.")
        let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Native controller with measured connection information";shot.lifetime = .keepAlways;add(shot)
        XCUIDevice.shared.press(.home)
    }

    /// Settings: only left and right change a choice; A keeps it and moves on. Needs no companion.
    @MainActor func testMenuChoicesChangeOnlyWithArrows() throws {
        continueAfterFailure=false
        let app=XCUIApplication()
        // A launch argument pins a setting for the whole run, so only the mode (never changed here) is set.
        app.launchArguments=["--screen","pad","--capture","-controller-mode","gamepad","-controller-labels","standard"]
        app.launch()
        let menu=app.descendants(matching:.any)["Controller options"]
        XCTAssertTrue(menu.waitForExistence(timeout:15),"The controller appeared.")
        menu.tap()
        let rows=app.descendants(matching:.any).matching(identifier:"lcd-row")
        func selected(_ title:String)->XCUIElement { rows.matching(NSPredicate(format:"label MATCHES %@ AND selected == true","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:title)+".*")).firstMatch }
        func row(_ title:String)->XCUIElement { rows.matching(NSPredicate(format:"label MATCHES %@","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:title)+".*")).firstMatch }
        XCTAssertTrue(selected("Shape").waitForExistence(timeout:3),"Settings open on Mode.")
        let mode=row("Shape").label
        app.buttons["face.south"].tap()
        XCTAssertTrue(selected("Controls").waitForExistence(timeout:3),"A moved on to the next row.")
        XCTAssertEqual(row("Shape").label,mode,"A did not change the mode.")
        openMenuList(.controls,app)
        for _ in 0..<12 where !selected("Layout").exists { app.buttons["dpad.down"].tap() }
        XCTAssertTrue(selected("Layout").waitForExistence(timeout:3),"D-pad down reaches Layout.")
        let layout=row("Layout").label
        app.buttons["face.south"].tap()
        // The next row depends on the layout (Full adds L2 / R2): only check that A left Layout as it was.
        XCTAssertTrue(selected("Layout").waitForNonExistence(timeout:3),"A moved on again.")
        XCTAssertEqual(row("Layout").label,layout,"A did not change the layout.")
        app.buttons["dpad.up"].tap()
        XCTAssertTrue(selected("Layout").waitForExistence(timeout:3),"Up went back to Layout.")
        app.buttons["dpad.right"].tap()
        let changed=rows.matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Layout.*' AND label != %@",layout)).firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout:3),"Right changed the layout.")
        app.buttons["dpad.left"].tap()
        XCTAssertTrue(rows.matching(NSPredicate(format:"label == %@",layout)).firstMatch.waitForExistence(timeout:3),"Left changed it back.")
        // A tap on a choice only selects it.
        for _ in 0..<12 where !row("Button letters").exists { app.buttons["dpad.down"].tap() }
        let letters=row("Button letters").label
        row("Button letters").tap()
        XCTAssertTrue(selected("Button letters").waitForExistence(timeout:3),"A tap selected Button letters.")
        XCTAssertEqual(row("Button letters").label,letters,"A tap did not change the letters.")
        let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Settings after A, arrows and a tap";shot.lifetime = .keepAlways;add(shot)
    }
}
