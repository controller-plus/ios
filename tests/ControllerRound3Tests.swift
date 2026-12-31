import UIKit
import XCTest
@testable import ControllerPlus

final class ControllerRound3Tests: XCTestCase {
  func testCanonicalCatalogAndEveryServerAlias() {
    let aliases = ["S2":["invalid_qr"],"S3":["unauthorized","invalid_token","invalid_resume","token_rejected"],
      "J1":["pending","approval_required","waiting_approval"],"J2":["kicked","removed"],"J3":["pairing_revoked","unpaired"],
      "J4":["room_expired","room_closed","host_left","closed"],"J5":["room_full"],"J6":["resumed_elsewhere","seat_moved","moved"],
      "J7":["approval_refused","refused","denied"],"N5":["computer_offline","computer_not_found"],"D6":["secure_phone_required"],
      "V1":["app_update_required","invalid_hello","version_unsupported","version_mismatch"],"C1":["unknown_request"]]
    for (code,names) in aliases { for name in names { XCTAssertEqual(ConnectionIssue.server(name).code,code,name) } }
    let catalog = ["S":1...4,"J":1...7,"L":1...5,"N":1...7,"R":1...5,"D":1...6,"V":1...3,"M":1...5,"G":1...2,"C":1...1]
    XCTAssertEqual(catalog.values.map(\.count).reduce(0,+),45)
    for (prefix,range) in catalog { for number in range {
      XCTAssertNotEqual(ConnectionIssue.make(prefix+String(number)).text,"The connection needs attention.")
    } }
    XCTAssertTrue(ConnectionIssue.make("N6",attempt:9999).text.contains("9999"))
    XCTAssertTrue(ConnectionIssue.make("G2").text.contains("Game not responding"))
    XCTAssertNil(ConnectionIssue.notice(["code":"X42","text":"   ","level":"info"]))
  }
  @MainActor func testTerminalCloseMeaningsStayStickyAndDropTheInvitation() throws {
    for (code,reason,expected) in [(4001,"","J6"),(4005,"Seat moved","J6"),(4003,"Removed","J2"),(4003,"Token rejected","S3"),(4004,"","J4"),(1009,"","V1")] {
      let session = ControllerSession(); defer { session.close() }
      session.pairing = try Pairing("http://127.0.0.1:49636/#v=1&room=ROUND3&token=local-round3-placeholder-0000")
      session.closed = false; session.ready = true
      session.receiveFailed(NSError(domain:"Round3",code:1),closeCode:code,current:session.generation,reason:reason)
      XCTAssertEqual(session.issue?.code,expected); XCTAssertTrue(session.closed); XCTAssertNil(session.pairing)
      let generation = session.generation
      session.receiveFailed(NSError(domain:"Round3",code:1),closeCode:0,current:generation)
      XCTAssertEqual(session.generation,generation); XCTAssertEqual(session.issue?.code,expected)
    }
  }
  /// After a gap in the Wi-Fi an older relay says 4003 to a phone whose seat it still keeps. The app comes back.
  @MainActor func testARelayThatOnlyMissedThePhoneKeepsItsSeat() throws {
    let session = ControllerSession(); defer { session.close() }
    session.pairing = try Pairing("http://127.0.0.1:49636/#v=1&room=ROUND3&token=local-round3-placeholder-0000")
    session.closed = false; session.ready = true
    session.receiveFailed(NSError(domain:"Round3",code:1),closeCode:4003,current:session.generation,reason:"Connection timed out")
    XCTAssertFalse(session.closed); XCTAssertFalse(session.ready); XCTAssertNotNil(session.pairing)
  }
  func testGamesChooseTheFirstSupportedModeAndRespectPlayerChanges() {
    var selection = GameModeSelection()
    func view(_ title: String, _ modes: [String]) -> [String: Any] { ["kind":"gamepad","title":title,"modes":modes] }
    XCTAssertEqual(selection.mode(for:view("Sky Slalom",["unknown","flight","gamepad"]),current:.remote),.flight)
    XCTAssertEqual(selection.mode(for:view("Sky Slalom",["unknown","flight","gamepad"]),current:.gamepad),.gamepad)
    XCTAssertEqual(selection.mode(for:view("Sky Slalom",["unknown","flight","gamepad"]),current:.wheel),.flight)
    XCTAssertEqual(selection.mode(for:view("Sky Slalom",["wheel","flight"]),current:.flight),.wheel)
    XCTAssertEqual(selection.mode(for:view("Bumper Circuit",["wheel","flight"]),current:.flight),.wheel)
    XCTAssertEqual(selection.mode(for:view("Bumper Circuit",["unknown"]),current:.remote),.remote)
    XCTAssertEqual(selection.mode(for:["kind":"gamepad"],current:.remote),.remote)
    XCTAssertEqual(selection.mode(for:["kind":"remote","title":"Remote Rally","modes":["remote","gamepad"]],current:.wheel),.remote)
    XCTAssertEqual(selection.mode(for:["kind":"gamepad","title":"Mixed","modes":[1,"wheel","flight"] as [Any]],current:.gamepad),.wheel)
  }
  @MainActor func testAutomaticSwitchBuildsUsableGeometryWithoutAnotherRotation() throws {
    let previous = ControllerMode.saved; defer { ControllerMode.saved = previous }
    for size in [CGSize(width:667,height:375),CGSize(width:874,height:402),CGSize(width:956,height:440),CGSize(width:1210,height:834)] {
      ControllerMode.saved = .gamepad
      let controller = GameViewController(); controller.loadViewIfNeeded(); defer { controller.session.close() }
      controller.view.frame = CGRect(origin:.zero,size:size)
      controller.render(["kind":"gamepad","title":"Sky Slalom","modes":["flight","gamepad"]]); controller.view.layoutIfNeeded()
      XCTAssertEqual(ControllerMode.saved,.flight)
      controller.pad.onMenu?()
      XCTAssertEqual(controller.pad.screen.menu?.title,"Menu")
      controller.render(["kind":"gamepad","title":"Bumper Circuit","modes":["wheel","gamepad"]]); controller.view.layoutIfNeeded()
      XCTAssertEqual(controller.pad.screen.menu?.title,"Menu")
      XCTAssertTrue(controller.pad.console)
      XCTAssertEqual(ControllerMode.saved,.wheel)
      controller.pad.onMenu?(); controller.view.layoutIfNeeded()
      let content = try XCTUnwrap(controller.view.subviews.first)
      let wheel = try XCTUnwrap(content.subviews.compactMap { $0 as? WheelView }.first)
      wheel.layoutIfNeeded()
      let p = CGPoint(x:wheel.bounds.midX,y:wheel.bounds.midY)
      XCTAssertEqual(wheel.view(wheel.design(p)).x,p.x,accuracy:0.0001)
      XCTAssertEqual(wheel.view(wheel.design(p)).y,p.y,accuracy:0.0001)
      XCTAssertGreaterThan(wheel.screen.bounds.width,0)
      ControllerMode.saved = .gamepad
      controller.render(["kind":"gamepad","title":"Bumper Circuit","modes":["wheel","gamepad"]]); controller.view.layoutIfNeeded()
      XCTAssertEqual(ControllerMode.saved,.gamepad)
      XCTAssertTrue(content.subviews.contains { $0 === controller.pad })
    }
  }
  /// Kaan, 18 Dec 2026: "after playing a gyro game - the controller stays at gyro - not the one the
  /// user explicitly picked". A game's shape lasts for that game; the player's own is never overwritten.
  @MainActor func testAGamesShapeEndsWithTheGameAndThePlayersOwnStays() throws {
    let hadOwn = ControllerMode.ownChosen, previous = ControllerMode.own
    defer {
      ControllerMode.game = nil
      if hadOwn { ControllerMode.own = previous } else { UserDefaults.standard.removeObject(forKey: "controller-mode") }
    }
    ControllerMode.saved = .gamepad
    let controller = GameViewController(); controller.loadViewIfNeeded(); defer { controller.session.close() }
    controller.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    controller.render(["kind":"remote","title":"Racket Demo","modes":["remote","gamepad"]])
    XCTAssertEqual(ControllerMode.saved, .remote)
    XCTAssertEqual(UserDefaults.standard.string(forKey: "controller-mode"), "gamepad")
    // Disconnect: the racket game is over, the player's Gamepad is back.
    controller.pad.onMenu?()
    let disconnect = try XCTUnwrap(controller.pad.screen.menu?.rows.first { $0.title.hasPrefix("Disconnect") })
    disconnect.action(0)
    XCTAssertEqual(ControllerMode.saved, .gamepad)
    XCTAssertNil(ControllerMode.game)
    // Another game that names no modes also ends an earlier game's choice.
    controller.render(["kind":"gamepad","title":"Sky Slalom","modes":["flight","gamepad","wheel"]])
    XCTAssertEqual(ControllerMode.saved, .flight)
    controller.render(["kind":"gamepad","title":"Couch Party"])
    XCTAssertEqual(ControllerMode.saved, .gamepad)
    // A shape the player picks during a game is theirs, and stays after it.
    controller.render(["kind":"gamepad","title":"Sky Slalom 2","modes":["flight","gamepad","wheel"]])
    XCTAssertEqual(ControllerMode.saved, .flight)
    ControllerMode.saved = .wheel
    controller.render(["kind":"gamepad","title":"Sky Slalom 2","modes":["flight","gamepad","wheel"]])
    XCTAssertEqual(ControllerMode.saved, .wheel)
    XCTAssertEqual(UserDefaults.standard.string(forKey: "controller-mode"), "wheel")
  }
  /// A gamepad connected to the phone moved the character behind an open menu and could not use the menu.
  @MainActor func testAConnectedGamepadDrivesTheOpenMenuAndThenTheGame() throws {
    let previous = ControllerMode.saved; defer { ControllerMode.saved = previous }
    ControllerMode.saved = .gamepad
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    c.render(["kind": "gamepad", "title": "Couch Party"]); c.view.layoutIfNeeded()
    c.pad.onMenu?()
    let menu = try XCTUnwrap(c.pad.screen.menu), at = menu.cursor
    var held = Controls(); held.axes[1] = 1
    c.physicalInput(held); c.physicalInput(held); c.physicalInput(Controls())
    XCTAssertGreaterThan(menu.cursor, at, "the stick moves one row down")
    let row = menu.cursor
    held = Controls(); held.buttons[13] = 1
    c.physicalInput(held); c.physicalInput(Controls())
    XCTAssertGreaterThan(menu.cursor, row, "so does the D-pad")
    XCTAssertTrue(c.session.controls.axes.allSatisfy { $0 == 0 } && c.session.controls.buttons.allSatisfy { $0 == 0 }, "the game hears nothing")
    c.pad.onMenu?()
    XCTAssertNil(c.pad.screen.menu)
    held = Controls(); held.axes[0] = 1; held.buttons[0] = 1
    c.physicalInput(held)
    XCTAssertEqual(c.session.controls.axes[0], 1); XCTAssertEqual(c.session.controls.buttons[0], 1)
  }
  func testAViewFromAnotherGameWithoutModesEndsTheEarlierChoice() {
    var selection = GameModeSelection()
    XCTAssertFalse(selection.endsEarlierGame(["kind":"gamepad","title":"Couch Party"]))
    XCTAssertEqual(selection.mode(for:["kind":"remote","title":"Racket Demo","modes":["remote"]],current:.gamepad),.remote)
    XCTAssertFalse(selection.endsEarlierGame(["kind":"remote","title":"Racket Demo"]))
    XCTAssertFalse(selection.endsEarlierGame(["kind":"surface","title":"Ink Heist"]))
    XCTAssertTrue(selection.endsEarlierGame(["kind":"gamepad","title":"Couch Party"]))
    XCTAssertFalse(selection.endsEarlierGame(["kind":"gamepad","title":"Couch Party"]))
  }
  /// Kaan, 18 Dec 2026: the scan key on the controller and noticeable, big LCD words, no app
  /// buttons outside the controller, and a BACK key in the menu.
  func testTheHomesDetailIsWholeOrTwoEvenLines() {
    let measure: (String) -> CGFloat = { CGFloat($0.count) * 7 }
    XCTAssertEqual(LCDScreen.evenLines("ON YOUR GAME OR COMPUTER", width: 100, measure: measure), ["ON YOUR GAME", "OR COMPUTER"])
    XCTAssertEqual(LCDScreen.evenLines("ON YOUR GAME OR COMPUTER", width: 400, measure: measure), ["ON YOUR GAME OR COMPUTER"])
    XCTAssertEqual(LCDScreen.evenLines("WAITING", width: 10, measure: measure), ["WAITING"])
  }
  @MainActor func testTheHomePointsAtItsOwnScanKeyAndMenuIsBackInTheMenu() throws {
    let previous = ControllerMode.saved; defer { ControllerMode.saved = previous }
    ControllerMode.saved = .gamepad
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402); c.view.layoutIfNeeded()
    XCTAssertEqual(c.pad.frame.height, 402, accuracy: 0.5, "the controller fills the screen; nothing sits under it")
    XCTAssertEqual(c.pad.screen.prompt?.title, "Scan QR code")
    XCTAssertNil(c.pad.screen.menu)
    XCTAssertTrue(c.pad.scansOnSelect)
    let toward = try XCTUnwrap(c.pad.screen.scanKeyDirection?())
    guard case .down(let x) = toward else { return XCTFail("\(toward)") }
    XCTAssertLessThan(x, 0.5, "SCAN QR is under the left half of the glass")
    let labels = (c.pad.accessibilityElements ?? []).compactMap { ($0 as? UIAccessibilityElement).map { ($0.accessibilityIdentifier ?? "", $0.accessibilityLabel ?? "") } }
    XCTAssertTrue(labels.contains { $0 == ("menu.select", "Scan QR code") }, "\(labels)")
    XCTAssertTrue(labels.contains { $0 == ("menu.start", "Enter code") }, "\(labels)")
    // MENU opens the menu with the ways in first; in the menu the same key is BACK, one step.
    c.pad.onMenu?()
    XCTAssertTrue(c.pad.console)
    let menu = try XCTUnwrap(c.pad.screen.menu)
    XCTAssertEqual(menu.title, "Menu")
    let first = ["Scan QR code", "Enter code"] + (ComputerStore.all().isEmpty ? [] : ["My computers"])
    XCTAssertFalse(menu.rows.contains { ["Practice", "Play computer games"].contains($0.title) })
    XCTAssertEqual(Array(menu.rows.prefix(first.count).map(\.title)), first)
    XCTAssertEqual(menu.cursor, 0)
    menu.cursor = try XCTUnwrap(menu.rows.firstIndex { $0.title == "Help and more" })
    c.pad.screen.confirm()
    XCTAssertNotEqual(c.pad.screen.menu?.title, "Menu")
    c.pad.onMenu?()
    XCTAssertEqual(c.pad.screen.menu?.title, "Menu", "BACK goes one step back")
    c.pad.onMenu?()
    XCTAssertFalse(c.pad.console, "BACK on the menu itself closes it")
    XCTAssertEqual(c.pad.screen.prompt?.title, "Scan QR code")
    // The Remote's VIEW key is SCAN QR before a game.
    let remote = RemoteView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)); remote.layoutIfNeeded()
    remote.scansOnSelect = true
    let view = try XCTUnwrap(descendants(remote).first { $0.accessibilityIdentifier == "remote-view" })
    XCTAssertEqual(view.accessibilityLabel, "Scan QR code")
    remote.disconnects = true
    XCTAssertEqual(view.accessibilityLabel, "Disconnect", "a game that left still offers the way out first")
  }
  private func descendants(_ view: UIView) -> [UIView] { view.subviews + view.subviews.flatMap(descendants) }
  @MainActor func testApprovalCodeStaysOnTheWaitingLCDAndOutOfDiagnostics() {
    let session = ControllerSession(); defer { session.close() }
    session.closed = false; session.ready = true
    session.showIssue(.make("N6"))
    session.receiveApproval(["pairingCode":"482913","notice":["code":"J1","text":"Ask the computer owner to match this phone.","level":"info"]])
    XCTAssertEqual(session.issue?.code,"J1"); XCTAssertTrue(session.issue?.text.contains("482913") == true)
    XCTAssertTrue(session.issue?.text.contains("computer owner") == true)
    session.receiveDesktopView(["kind":"waiting"])
    XCTAssertTrue(session.issue?.text.contains("computer owner") == true)
    session.receiveDesktopView([:]); XCTAssertEqual(session.issue?.code,"J1")
    XCTAssertFalse(session.journal.text.contains("482913"))
    let report = ProblemReport(app:"Controller+",version:"1",build:"1",os:"iOS",device:"Phone",network:"Wi-Fi",target:"Computer",hostVersion:"1",route:"Direct",player:"1",mode:"Flight",issue:session.issue,journal:session.journal)
    XCTAssertFalse(report.body.contains("482913"))
    session.receiveDesktopView(["kind":"gamepad"])
    XCTAssertNil(session.issue)
    session.receiveDesktopView(["kind":"waiting"])
    XCTAssertNotEqual(session.issue?.code,"J1")
  }
  #if DEBUG
  @MainActor func testRetryingTheDesktopDoesNotLiftAPhysicalKey() throws {
    let previous = ControllerMode.saved
    ControllerMode.saved = .gamepad
    defer { ControllerMode.saved = previous }
    let controller = GameViewController()
    controller.loadViewIfNeeded()
    defer { controller.session.close() }
    controller.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    controller.view.layoutIfNeeded()
    let pad = controller.pad
    let point = try XCTUnwrap(pad.layout.facePositions[0])
    pad.simulateTouches([point])
    let held = pad.pressedForTesting.buttons
    XCTAssertTrue(held.contains(1))
    controller.session.ready = false
    controller.session.ready = false
    XCTAssertEqual(pad.pressedForTesting.buttons, held)
    XCTAssertTrue(controller.session.controls.buttons.allSatisfy { $0 == 0 })
    pad.simulateTouches([])
    XCTAssertTrue(pad.pressedForTesting.buttons.allSatisfy { $0 == 0 })
  }
  #endif

  func testPairingPressStaysLocalUntilLiftWithoutBlockingOtherKeys() throws {
    var route = LinkPresses(), touch = Controls()
    touch.buttons[0] = 1
    XCTAssertNil(route.route(touch, paused: true))
    XCTAssertEqual(touch.buttons[0], 1)
    route.pause()
    XCTAssertEqual(route.parts(["left"], paused: true), [])
    touch.buttons[1] = 1
    let sent = try XCTUnwrap(route.route(touch, paused: false))
    XCTAssertEqual(sent.buttons[0], 0)
    XCTAssertEqual(sent.buttons[1], 1)
    XCTAssertEqual(route.parts(["left", "right"], paused: false), ["right"])
    route.pause()
    XCTAssertTrue(try XCTUnwrap(route.route(touch, paused: false)).buttons.allSatisfy { $0 == 0 })
    _ = route.route(Controls(), paused: false)
    _ = route.parts([], paused: false)
    XCTAssertEqual(route.route(touch, paused: false)?.buttons, touch.buttons)
    XCTAssertEqual(route.parts(["left"], paused: false), ["left"])
    // The throttle's copy on the right trigger is a lever, not a press: it goes out again at once.
    touch = Controls(); touch.buttons[0] = 1; touch.buttons[7] = 0.6
    XCTAssertNil(route.route(touch, paused: true, lever: 7)); route.pause()
    XCTAssertEqual(route.route(touch, paused: false, lever: 7).map { [$0.buttons[0], $0.buttons[7]] }, [0, 0.6])
  }

  @MainActor func testPairingMovesKeysWithoutSendingOrReplayingActions() throws {
    let view = GameSurfaceView(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
    defer { view.stop() }
    let keys: [[String:Any]] = [["id":"go","label":"GO","button":0],["id":"fire","label":"FIRE","event":"fire"]]
    XCTAssertTrue(view.show(["v":1,"root":["type":"keys","keys":keys]]))
    let part = try XCTUnwrap(view.layout?.parts.first { $0.node.type == "keys" })
    let rects = SurfaceModel.keyGrid(part.node, part.rect)
    let a = CGPoint(x: rects[0].rect.midX, y: rects[0].rect.midY)
    let b = CGPoint(x: rects[1].rect.midX, y: rects[1].rect.midY)
    var sent = [Bool](), actions = 0
    view.onButton = { _,down in sent.append(down) }
    view.onEvent = { _,_ in actions += 1 }
    let key = part.path + "/go"
    view.beginTouch(1, at: a)
    view.connectionSuspended = true
    XCTAssertEqual(sent, [true,false])
    XCTAssertTrue(view.isKeyDown(key))
    view.endTouch(1, at: a)
    XCTAssertFalse(view.isKeyDown(key))
    view.beginTouch(2, at: a)
    view.beginTouch(3, at: a)
    view.beginTouch(4, at: b)
    XCTAssertTrue(view.isKeyDown(key))
    XCTAssertNil(view.target(a))
    view.endTouch(2, at: a, cancelled: true)
    XCTAssertTrue(view.isKeyDown(key))
    view.connectionSuspended = false
    view.endTouch(3, at: a)
    view.endTouch(4, at: b)
    XCTAssertFalse(view.isKeyDown(key))
    XCTAssertEqual(sent, [true,false])
    XCTAssertEqual(actions,0)
    view.beginTouch(5, at: b)
    view.endTouch(5, at: b)
    XCTAssertEqual(actions,1)
    view.connectionSuspended = true
    view.beginTouch(6, at: a)
    view.cancelTouches()
    XCTAssertFalse(view.isKeyDown(key))
  }

  @MainActor func testPrivateSurfaceSuspendsButtonsGesturesTimersAndAccessibility() async throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402)); defer { surface.stop() }
    let lcd: [String: Any] = ["type":"lcd","text":"POINTED","timer":["left":120,"total":120]]
    let controls: [String: Any] = ["type":"keys","keys":[["id":"hold","label":"HOLD","button":0],["id":"point","label":"POINT","event":"point","gestures":["hold","double"]]]]
    XCTAssertTrue(surface.show(["v":1,"root":["type":"column","children":[lcd,lcd,controls]]]))
    let part = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keys" })
    let keys = SurfaceModel.keyGrid(part.node,part.rect)
    let held = keys[0].rect, point = keys[1].rect
    var buttons = [Bool](), events = 0
    surface.onButton = { _,down in buttons.append(down) }; surface.onEvent = { _,_ in events += 1 }
    surface.beginTouch(1,at:CGPoint(x:held.midX,y:held.midY)); XCTAssertEqual(buttons,[true])
    surface.beginTouch(3,at:CGPoint(x:point.midX,y:point.midY)); surface.endTouch(3,at:CGPoint(x:point.midX,y:point.midY))
    surface.notice = LCDNotice(.make("N3")); surface.connectionSuspended = true; surface.layoutIfNeeded()
    XCTAssertEqual(buttons,[true,false])
    surface.beginTouch(2,at:CGPoint(x:point.midX,y:point.midY)); surface.endTouch(2,at:CGPoint(x:point.midX,y:point.midY))
    try await Task.sleep(for:.milliseconds(350))
    XCTAssertEqual(events,0)
    let elements = surface.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement } ?? []
    XCTAssertFalse(elements.contains { $0.accessibilityIdentifier?.hasPrefix("surface.timer") == true })
    XCTAssertFalse(elements.contains { ($0.accessibilityValue as? String)?.contains("POINTED") == true })
    let action = try XCTUnwrap(elements.first { $0.accessibilityIdentifier == "surface.key.point" })
    XCTAssertTrue(action.accessibilityTraits.contains(.notEnabled)); _ = action.accessibilityActivate(); XCTAssertEqual(events,0)
    surface.connectionSuspended = false; surface.notice = nil; surface.layoutIfNeeded()
    surface.activate(GameSurfaceView.Target(kind:.key,node:part.node,rect:point,id:"point",key:SurfaceKey(id:"point",event:"point")))
    XCTAssertEqual(events,1)
    let rail = SurfaceStatusPanel(); rail.connectionSuspended = true
    let select = try XCTUnwrap(rail.subviews.compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "surface-rail-select" })
    XCTAssertFalse(select.isEnabled); XCTAssertTrue(select.accessibilityTraits.contains(.notEnabled))
    rail.disconnects = true
    XCTAssertTrue(select.isEnabled); XCTAssertFalse(select.accessibilityTraits.contains(.notEnabled))
  }
  @MainActor func testWorstCaseLCDInkFitsAtActualPhoneAndTabletGlassSizes() {
    let name = String(repeating:"W",count:24), route = "Developer server · Mobile data · 9999 ms"
    let lines = [String(repeating:"W",count:20),"LONGEST GAME NAME 123","ROUND 9999 SCORE 9999"]
    for size in [CGSize(width:104,height:42),CGSize(width:146,height:66),CGSize(width:220,height:74),CGSize(width:330,height:100)] {
      for readout in [false,true] { for header in [false,true] {
        let screen = LCDScreen(frame:CGRect(origin:.zero,size:size)); screen.player = name; screen.connection = route
        screen.hint = "A long game name and network name remain complete"
        screen.keepsConnectionHeader = header
        if readout { screen.gameLines = lines }
        if !readout && header {
          screen.gaugeTag = "DRAG"
          screen.gauges = [.init(label:"STEER",value:-1,signed:true),.init(label:"GAS",value:1),.init(label:"BRAKE",value:1)]
        }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        _ = UIGraphicsImageRenderer(size:size,format:format).image { screen.draw(screen.bounds); _ = $0 }
        XCTAssertFalse(screen.paintedLines.isEmpty)
        for line in screen.paintedLines {
          XCTAssertTrue(screen.bounds.insetBy(dx:-0.01,dy:-0.01).contains(line.rect),"\(size): \(line.text) \(line.rect)")
          XCTAssertTrue(line.box.insetBy(dx:-0.01,dy:-0.01).contains(line.rect),"\(size): \(line.text) ink \(line.rect) box \(line.box)")
          XCTAssertFalse(line.text.contains("…"))
        }
        let all = screen.paintedLines.map(\.text).joined(separator:" ")
        if !readout || header { XCTAssertTrue(all.contains(name)); XCTAssertTrue(all.contains("9999 MS")) }
        if readout { for line in lines { XCTAssertTrue(all.contains(line)) } }
      } }
    }
  }
  @MainActor func testChangingConnectionSamplesPreserveTheNoticePage() {
    let view = LCDNoticeView(frame:CGRect(x:0,y:0,width:104,height:42))
    view.notice = LCDNotice(.make("N3",attempt:1)); view.layoutIfNeeded()
    XCTAssertGreaterThan(view.pages.count,1); view.advance(); view.layoutIfNeeded(); let page = view.page
    for attempt in 2...20 { view.notice = LCDNotice(.make("N3",attempt:attempt)); view.layoutIfNeeded(); XCTAssertEqual(view.page,page) }
    view.notice = LCDNotice(.make("J5")); view.layoutIfNeeded(); XCTAssertEqual(view.page,0)
  }
  @MainActor func testNamePanelUsesOnlyTheBundledKeyboardAndBoundedLCD() {
    let panel = JoinNameController(); panel.loadViewIfNeeded()
    panel.type(BoardKey(kind:"char",text:"D")); panel.type(BoardKey(kind:"char",text:"e"))
    XCTAssertEqual(panel.entry.value,"De")
    panel.setName(String(repeating:"W",count:40)); XCTAssertEqual(panel.entry.value.count,24)
    panel.type(BoardKey(kind:"char",text:"X")); XCTAssertEqual(panel.entry.value.count,24)
    var submitted: String?; panel.onFinish = { submitted = $0 }
    panel.type(BoardKey(kind:"enter")); XCTAssertEqual(submitted,String(repeating:"W",count:24))
    for size in [CGSize(width:375,height:667),CGSize(width:667,height:375),CGSize(width:402,height:874),CGSize(width:1210,height:834),CGSize(width:834,height:1210)] {
      panel.view.frame = CGRect(origin:.zero,size:size); panel.view.layoutIfNeeded()
      XCTAssertFalse(panel.nameLCD.frame.intersects(panel.keyboard.frame))
      XCTAssertTrue(panel.view.bounds.contains(panel.keyboard.frame))
      XCTAssertLessThanOrEqual(panel.header.editor.contentSize.height,panel.header.editor.bounds.height+0.5,"The complete question stays inside the header glass")
    }
    let editing = JoinNameController(); editing.initialName = "Ada"; editing.renaming = true; editing.loadViewIfNeeded()
    XCTAssertEqual(editing.entry.value,"Ada")
    let save = editing.view.subviews.compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "join-play" }
    XCTAssertEqual(save?.accessibilityLabel,"Save name")
    editing.type(BoardKey(kind:"char",text:"X")); editing.onFinish = { submitted = $0 }
    save?.sendActions(for:.touchUpInside); XCTAssertEqual(submitted,"AdaX")
  }
}
