import UIKit
import XCTest
@testable import ControllerPlus

final class ControllerNoticeTests: XCTestCase {
  @MainActor func testOnlyBooleansChangeHostPresenceAndRelayActivityDoesNotRestoreTheGame() {
    let session = ControllerSession(); defer { session.close() }
    session.closed = false; session.ready = true
    for value: Any in [NSNull(),0,1,"false",[:]] {
      session.receiveRoomState(["room":["host":value]])
      XCTAssertNil(session.hostPresent)
    }
    session.receiveDesktopView(["notice":["code":"X42","text":"Choose a team.","level":"info"]])
    session.receiveRoomState(["room":["host":false]])
    XCTAssertEqual(session.hostPresent,false); XCTAssertEqual(session.issue?.code,"G2")
    session.showIssue(.make("G1")); XCTAssertEqual(session.issue?.code,"G2")
    session.showIssue(nil)
    XCTAssertEqual(session.linkStatus.light,.lost)
    session.ready = true // A healthy relay / new route still cannot establish that a game exists.
    for room: [String: Any] in [[:],["host":NSNull()],["host":1],["host":"true"]] {
      session.receiveRoomState(["room":room])
      XCTAssertEqual(session.issue?.code,"G2"); XCTAssertEqual(session.linkStatus.light,.lost)
    }
    session.receiveRoomState(["room":["host":true]])
    XCTAssertEqual(session.hostPresent,true); XCTAssertEqual(session.issue?.code,"X42")
    XCTAssertEqual(session.linkStatus.light,.connected)
    session.close(); XCTAssertNil(session.hostPresent); XCTAssertNil(session.issue)
  }
  @MainActor func testRepeatedStatesDoNotRepeatNoticesAndNamesStayBounded() {
    let session = ControllerSession(); defer { session.close() }
    var messages = [String](), names = [[String]](); session.onNotice = { messages.append($0); names.append($1) }
    func players(_ values: [[String: Any]], host: Bool = true) {
      session.receiveRoomState(["room":["host":host,"players":values]])
    }
    players([]); XCTAssertTrue(messages.isEmpty)
    let ada: [String: Any] = ["id":"p2","name":"Ada","connected":true]
    players([ada]); players([ada]); XCTAssertEqual(messages,["Ada joined."])
    // The other player's name goes with the notice, for the name rule where it is drawn.
    XCTAssertEqual(names,[["Ada"]])
    players([["id":"p2","name":"Ada","connected":false]])
    XCTAssertEqual(messages.last,"Ada left.")
    players([ada],host:false); XCTAssertEqual(messages.count,2)
    players([ada]); XCTAssertEqual(messages.count,2)
    players([]); XCTAssertEqual(messages.last,"Ada left.")
    session.close(); players([ada]); XCTAssertEqual(messages.count,3,"A new room starts with a baseline, not a list of joins")
  }
  func testAComputersNameTravelsWithTheNoticesThatNameIt() throws {
    // Words that name the computer carry its name, for the name rule where they are drawn in
    // capitals (L10n.Catalog.nameIsTheLanguages); English capitals are as before.
    let reach = ConnectionIssue.make("L2", computer: "Mini PC")
    XCTAssertEqual(reach.names, ["Mini PC"])
    XCTAssertEqual(LCDNotice(reach).names, ["Mini PC"])
    XCTAssertTrue(LCDNotice(reach).shownText.hasPrefix("COULD NOT REACH MINI PC ON THIS WI-FI."), LCDNotice(reach).shownText)
    XCTAssertEqual(ConnectionIssue.make("J4", computer: "Mini PC").names, [], "words without the name")
    XCTAssertEqual(ConnectionIssue.make("J2").names, [], "Your computer is the app's own words")
    XCTAssertEqual(try XCTUnwrap(ConnectionIssue.desktopProblem(["code": "system"], computer: "Gaming PC", os: "Windows")).names, ["Gaming PC"])
    XCTAssertEqual(LCDNotice(text: "Ada joined.", names: ["Ada"]).shownText, "ADA JOINED.")
  }
  @MainActor func testAGamesOwnModeNameKeepsEnglishCapitalsAndAKeyProfileTheNameRule() {
    // A game's own name for its mode is the game's words: English capitals, as its LCD lines are
    // (a Turkish phone shows ŞIMŞEK MODU and MINI GOLF, never MİNİ GOLF), as on Android. A key
    // profile's name is a name from elsewhere, drawn by the name rule.
    let saved = ControllerMode.saved; ControllerMode.saved = .gamepad; defer { ControllerMode.saved = saved }
    let controller = GameViewController(); controller.loadViewIfNeeded()
    defer { controller.session.close() }
    controller.view.frame = CGRect(x:0,y:0,width:874,height:402)
    controller.render(["kind":"gamepad","modeName":"Mini Golf"])
    var notice = controller.pad.screen.notice
    XCTAssertEqual(notice?.identifier,"controller-mode"); XCTAssertEqual(notice?.fromGame,true)
    XCTAssertEqual(notice?.names,[]); XCTAssertEqual(notice?.shownText,"MINI GOLF")
    controller.render(["kind":"gamepad","profileName":"Racing"])
    notice = controller.pad.screen.notice
    XCTAssertEqual(notice?.identifier,"controller-mode"); XCTAssertEqual(notice?.fromGame,false); XCTAssertEqual(notice?.names,["Racing"])
    var game = LCDNotice(text:"Şimşek modu"); game.fromGame = true
    XCTAssertEqual(game.shownText,"ŞIMŞEK MODU")
  }
  @MainActor func testNoticesNeverChangeAnyControllerOrControlFrame() {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    for size in [CGSize(width:375,height:667),CGSize(width:402,height:874),CGSize(width:440,height:956),CGSize(width:834,height:1210)] {
      for mode in ControllerMode.allCases {
        ControllerMode.saved = mode
        let controller = GameViewController(); controller.loadViewIfNeeded()
        controller.view.frame = CGRect(origin:.zero,size:mode == .remote ? size : CGSize(width:size.height,height:size.width))
        controller.render(["kind":mode == .remote ? "remote" : "gamepad"])
        controller.view.layoutIfNeeded()
        func frames() -> [CGRect] {
          var result = [CGRect]()
          func visit(_ view: UIView) {
            result.append(view.frame)
            if view is LCDScreen || view is InsetLCD || view is LCDNoticeKey { return }
            for child in view.subviews { visit(child) }
          }
          visit(controller.view); return result
        }
        let before = frames(), layout = controller.pad.layout
        for issue in [ConnectionIssue.make("N3",attempt:3),.make("J5"),.make("G2")] {
          controller.session.showIssue(issue); controller.view.layoutIfNeeded()
          XCTAssertEqual(frames(),before,"\(size) \(mode) \(issue.code)")
          XCTAssertEqual(controller.pad.layout,layout)
        }
        controller.session.showIssue(nil); controller.session.onWelcomeBack?("Deniz")
        controller.view.layoutIfNeeded(); XCTAssertEqual(frames(),before)
        controller.session.close(); controller.view.layoutIfNeeded(); XCTAssertEqual(frames(),before)
      }
    }
  }
  @MainActor func testEveryCharacterRemainsReachableOnSmallGlassWithNoClipping() {
    let text = "Waiting to be let in. Code 482913. "+String(repeating:"Long_player_name_0123456789 ",count:5)
    for size in [CGSize(width:104,height:42),CGSize(width:146,height:66),CGSize(width:220,height:74),CGSize(width:330,height:100)] {
      let view = LCDNoticeView(frame:CGRect(origin:.zero,size:size))
      view.notice = LCDNotice(text:text,code:"J1"); view.layoutIfNeeded()
      XCTAssertEqual(view.pages.joined(),text.uppercased())
      let frame = view.frame, count = view.pages.count
      for _ in 0..<count {
        XCTAssertGreaterThanOrEqual(view.body.font.pointSize,8)
        XCTAssertLessThanOrEqual(view.body.sizeThatFits(view.body.bounds.size).height,view.body.bounds.height+0.5)
        view.advance(); view.layoutIfNeeded(); XCTAssertEqual(view.frame,frame)
      }
      XCTAssertEqual(view.page,0)
    }
  }
  @MainActor func testConnectionStatusWinsOverGamesGaugesMenusAndOldMessages() {
    let screen = LCDScreen(frame:CGRect(x:0,y:0,width:180,height:76))
    screen.gameLines = ["SCORE 8"]; screen.gauges = [.init(label:"GAS",value:1)]
    screen.menu = LCDMenu(title:"Menu",rows:[])
    screen.say("Connected",seconds:.infinity)
    screen.notice = LCDNotice(.make("N3")); screen.layoutIfNeeded()
    XCTAssertFalse(screen.noticeView.isHidden)
    XCTAssertTrue(screen.noticeView.accessibilityLabel?.contains("Reconnecting") == true)
    screen.say("Another message",seconds:.infinity)
    XCTAssertEqual(screen.noticeView.notice?.code,"N3")
    screen.clearMessage(); screen.notice = nil
    XCTAssertTrue(screen.noticeView.isHidden); XCTAssertEqual(screen.gameLines,["SCORE 8"])
    screen.notice = LCDNotice(.make("J5")); screen.noticesSuspended = true
    XCTAssertTrue(screen.noticeView.isHidden,"An open settings console remains usable")
    screen.noticesSuspended = false
    XCTAssertEqual(screen.noticeView.notice?.code,"J5")
  }
  @MainActor func testDisconnectConsumesSelectReleasesControlsAndRestoresHome() {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    for mode in ControllerMode.allCases {
      ControllerMode.saved = mode
      let controller = GameViewController(); controller.loadViewIfNeeded()
      controller.render(["kind":mode == .remote ? "remote" : "gamepad"])
      controller.session.closed = false; controller.session.ready = true
      controller.session.controls.buttons[0] = 1
      controller.session.receiveRoomState(["room":["host":false]])
      XCTAssertTrue(controller.pad.disconnects)
      XCTAssertTrue(controller.session.controls.buttons.allSatisfy { $0 == 0 })
      controller.session.receiveRoomState(["room":["host":true]])
      XCTAssertFalse(controller.pad.disconnects)
      controller.session.receiveRoomState(["room":["host":false]])
      // Each controller has its own key that says DISCONNECT; on the Gamepad it is SELECT.
      switch controller.pad.mirror {
      case let drawn as DrawnSurface: drawn.onDisconnect?()
      case let remote as RemoteView: remote.onDisconnect?()
      default: var input = Controls(); input.buttons[8] = 1; controller.pad.onInput?(input)
      }
      XCTAssertTrue(controller.session.closed); XCTAssertFalse(controller.session.ready)
      XCTAssertNil(controller.session.hostPresent); XCTAssertNil(controller.session.issue)
      XCTAssertFalse(controller.pad.disconnects)
      XCTAssertEqual(controller.pad.player,"CONTROLLER+")
    }
  }
  @MainActor func testASelectHeldBeforeHostLossDoesNotBecomeADisconnectPress() {
    let controller = GameViewController(); controller.loadViewIfNeeded()
    defer { controller.session.close() }
    controller.session.closed = false; controller.session.ready = true
    var input = Controls(); input.buttons[8] = 1; controller.pad.onInput?(input)
    controller.session.receiveRoomState(["room":["host":false]])
    controller.pad.onInput?(input); XCTAssertFalse(controller.session.closed)
    input.buttons[8] = 0; controller.pad.onInput?(input)
    input.buttons[8] = 1; controller.pad.onInput?(input)
    XCTAssertTrue(controller.session.closed)
  }
  @MainActor func testApprovalCodesAreBoundedDisplayText() {
    XCTAssertEqual(ControllerSession.approvalCode("482913"),"482913")
    for code in ["", "12", "<html>","123\n456",String(repeating:"9",count:17)] { XCTAssertNil(ControllerSession.approvalCode(code)) }
  }
  @MainActor func testKeyOnlySurfacesReserveTheirStatusLCDBeforeAnyNoticeArrives() {
    let saved = ControllerMode.saved; ControllerMode.saved = .gamepad; defer { ControllerMode.saved = saved }
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x:0,y:0,width:667,height:375)
    controller.render(["kind":"surface","surface":["v":1,"id":"keys-only","root":["type":"keys","keys":[["id":"a","label":"A","button":0]]]]])
    controller.view.layoutIfNeeded()
    let content = controller.view.subviews.first!
    let surface = content.subviews.compactMap { $0 as? GameSurfaceView }.first!
    let rail = content.subviews.compactMap { $0 as? SurfaceStatusPanel }.first!
    XCTAssertFalse(surface.hasLCD); XCTAssertFalse(rail.isHidden)
    XCTAssertFalse(surface.frame.intersects(rail.frame))
    let before = [surface.frame,rail.frame]
    controller.session.closed = false; controller.session.ready = true
    controller.session.receiveRoomState(["room":["host":false]])
    controller.view.layoutIfNeeded()
    XCTAssertEqual([surface.frame,rail.frame],before)
    XCTAssertTrue(rail.disconnects); XCTAssertEqual(rail.notice?.code,"G2")
    controller.session.receiveRoomState(["room":["host":true]])
    controller.view.layoutIfNeeded(); XCTAssertEqual([surface.frame,rail.frame],before)
    XCTAssertFalse(rail.disconnects)
    controller.session.close()
  }
  @MainActor func testSurfaceNoticeCoversAllGlassAndKeepsMenuAvailable() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:667,height:375))
    XCTAssertTrue(surface.show(["v":1,"root":["type":"lcd","title":"Score","text":"Game readout","sub":"Game hint"]]))
    surface.notice = LCDNotice(.make("G2")); surface.disconnects = true; surface.layoutIfNeeded()
    let cover = try XCTUnwrap(surface.subviews.first { $0.accessibilityIdentifier == "surface-notice-glass" })
    let part = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "lcd" })
    let fit = SurfaceModel.fit(width:667,height:375,side:0,bottom:0)
    let glass = SurfacePaint.lcdGeometry(part.rect,withMenu:part.menu).glass.applying(CGAffineTransform(scaleX:fit.scale,y:fit.scale))
    for (actual,expected) in zip([cover.frame.minX,cover.frame.minY,cover.frame.width,cover.frame.height],[glass.minX,glass.minY,glass.width,glass.height]) {
      XCTAssertEqual(actual,expected,accuracy:0.0001)
    }
    XCTAssertFalse(cover.isHidden)
    let elements = surface.accessibilityElements?.compactMap { $0 as? UIAccessibilityElement } ?? []
    XCTAssertFalse(elements.contains { $0.accessibilityIdentifier == "surface.lcd" },"Covered game text must not compete with the current connection state")
    XCTAssertTrue(elements.contains { $0.accessibilityIdentifier == "surface.menu" })
    surface.notice = nil; surface.disconnects = false; surface.layoutIfNeeded()
    XCTAssertTrue(cover.isHidden)
  }
  /// PH-02: the Remote's status glass reads a connection notice in full, what happened and what to
  /// do, as the other controllers do; a code never stands in for its words ("NO GAME CONNECTED ·
  /// J5"). Motion codes stay on the motion LCD, which spells them out.
  @MainActor func testRemoteReadsConnectionNoticesInFullOnItsStatusGlass() throws {
    let saved = ControllerMode.saved; ControllerMode.saved = .remote; defer { ControllerMode.saved = saved }
    let pictures = ProcessInfo.processInfo.environment["PHONE_REVIEW_PICTURES"].map { URL(fileURLWithPath:$0) }
    let controller = GameViewController(); controller.loadViewIfNeeded()
    defer { controller.session.close() }
    controller.view.frame = CGRect(x:0,y:0,width:402,height:874)
    controller.render(["kind":"remote"])
    controller.view.layoutIfNeeded()
    func find(_ view: UIView) -> RemoteView? { (view as? RemoteView) ?? view.subviews.lazy.compactMap(find).first }
    let remote = try XCTUnwrap(find(controller.view)), screen = remote.screen
    func painted() -> [String] { screen.setNeedsDisplay(); screen.layer.displayIfNeeded(); return screen.paintedLines.map(\.text) }
    func shown() -> String { screen.noticeView.isHidden ? "" : screen.noticeView.accessibilityLabel ?? "" }
    func picture(_ name: String) throws {
      guard let pictures else { return }
      try FileManager.default.createDirectory(at:pictures,withIntermediateDirectories:true)
      controller.view.layoutIfNeeded()
      for layer in [remote.layer]+(remote.layer.sublayers ?? []) { layer.setNeedsDisplay(); layer.displayIfNeeded() }
      _ = painted()
      let format = UIGraphicsImageRendererFormat(); format.scale = 3; format.opaque = true
      let image = UIGraphicsImageRenderer(size:controller.view.bounds.size,format:format).image { controller.view.layer.render(in:$0.cgContext) }
      try image.pngData()?.write(to:pictures.appendingPathComponent(name+".png"))
    }
    let glass = screen.bounds.insetBy(dx:7,dy:7)

    controller.session.showIssue(.make("J5")); controller.view.layoutIfNeeded()
    XCTAssertTrue(shown().hasPrefix("J5 · This game is full."),shown())
    XCTAssertTrue(shown().contains("Ask the person running the game to remove a phone, or try again later."),shown())
    XCTAssertFalse(painted().contains { $0.contains("NO GAME CONNECTED") || $0.contains("SCAN QR") },"Nothing generic is painted under the notice")
    XCTAssertTrue(glass.contains(screen.noticeView.convert(screen.noticeView.body.frame,to:screen)),"The words stay on the glass, inside the bezel")
    XCTAssertTrue(screen.noticeView.backgroundColor == .clear,"The Remote's own glass shows under its notice")
    screen.noticeView.layoutIfNeeded()
    XCTAssertEqual(screen.noticeView.pages.count,1,"A full room reads on one page: \(screen.noticeView.pages)")
    XCTAssertGreaterThanOrEqual(screen.noticeView.body.font.pointSize,11)
    try picture("remote-room-full-J5")
    // An open list (a computer's studio while it waits for LET IN) stays under the notice: the
    // Remote's notice has no backlight of its own, so nothing of the list may be painted.
    screen.menu = LCDMenu(title:"Computer studio",rows:[LCDMenu.Row(title:"1 live game",value:{"Open"},help:nil) { _ in }],footer:"Choose a row, press A to open it.")
    controller.view.layoutIfNeeded()
    XCTAssertFalse(painted().contains { $0.uppercased().contains("LIVE GAME") || $0.uppercased().contains("STUDIO") || $0.uppercased().contains("CHOOSE A ROW") },"An open list shows through the notice: \(painted())")
    try picture("remote-room-full-J5-over-a-list")
    screen.menu = nil

    controller.session.showIssue(nil)
    controller.session.closed = false; controller.session.ready = true
    controller.session.receiveRoomState(["room":["host":false]]); controller.view.layoutIfNeeded()
    XCTAssertTrue(shown().hasPrefix("G2 · Game not responding."),shown())
    XCTAssertTrue(shown().contains("Waiting for it to return."),shown())
    XCTAssertTrue(shown().contains("DISCONNECT leaves the room.") && !shown().contains("MENU →"),"the Remote's VIEW key is DISCONNECT while the game is gone")
    let keys = descendants(controller.view).compactMap { $0 as? KeyButton }
    let leave = try XCTUnwrap(keys.first { $0.accessibilityIdentifier == "remote-view" }), centre = try XCTUnwrap(keys.first { $0.accessibilityIdentifier == "remote-center" })
    XCTAssertEqual(leave.title.text,"DISCONNECT"); XCTAssertEqual(leave.accessibilityLabel,"Disconnect"); XCTAssertTrue(leave.leaves,"and red")
    XCTAssertEqual(centre.title.text,"CENTER","CENTER is on the face in every state")
    XCTAssertFalse(painted().contains { $0.contains("NO GAME CONNECTED") })
    screen.noticeView.layoutIfNeeded()
    XCTAssertEqual(screen.noticeView.pages.count,1,"A silent game reads on one page: \(screen.noticeView.pages)")
    try picture("remote-host-lost-G2")
    controller.session.receiveRoomState(["room":["host":true]]); controller.view.layoutIfNeeded()
    XCTAssertEqual(shown(),"")
    XCTAssertEqual(leave.title.text,"VIEW","and VIEW again when the game is back"); XCTAssertFalse(leave.leaves); XCTAssertEqual(centre.title.text,"CENTER")
    controller.session.close(); controller.view.layoutIfNeeded()

    controller.session.showIssue(.make("M3")); controller.view.layoutIfNeeded()
    XCTAssertEqual(shown(),"","The motion LCD spells out motion codes")
    let rows = painted()
    XCTAssertTrue(rows.contains("NO GAME CONNECTED"),rows.joined(separator:" | "))
    XCTAssertFalse(rows.contains { $0.contains("M3") },"A code never stands in for its words")
    try picture("remote-motion-M3-no-game")
    // The controllers that turn SELECT into DISCONNECT keep their wording.
    XCTAssertEqual(LCDNotice(.make("G2")).text,"Game not responding.\nWaiting for it to return.\nDISCONNECT leaves the room.")
    XCTAssertNil(LCDNotice(.make("J5")).remoteText)
  }
  /// The Remote has no SELECT to turn into DISCONNECT, so when the game is gone its VIEW key
  /// becomes the way out. CENTER stays CENTER: a Remote has its reset key in every state.
  @MainActor func testRemoteKeepsCenterAndItsViewKeyBecomesDisconnectWhenTheGameIsGone() throws {
    let remote = RemoteView(frame:CGRect(x:0,y:0,width:375,height:667))
    remote.layoutIfNeeded()
    let keys = remote.subviews.compactMap { $0 as? KeyButton }
    let centre = try XCTUnwrap(keys.first { $0.accessibilityIdentifier == "remote-center" }), key = try XCTUnwrap(keys.first { $0.accessibilityIdentifier == "remote-view" })
    let before = key.frame, centreBefore = centre.frame, page = remote.selectedPage
    var left = 0, centred = 0
    remote.onDisconnect = { left += 1 }; remote.onCenter = { centred += 1 }
    remote.disconnects = true; remote.layoutIfNeeded(); key.layoutIfNeeded()
    XCTAssertEqual(key.frame,before); XCTAssertEqual(key.title.text,"DISCONNECT"); XCTAssertEqual(key.accessibilityLabel,"Disconnect"); XCTAssertTrue(key.leaves)
    let width = ("DISCONNECT" as NSString).size(withAttributes:[.font:key.title.font!]).width
    XCTAssertLessThanOrEqual(width*key.title.minimumScaleFactor,key.title.bounds.width,"The printed word must fit without an ellipsis")
    XCTAssertEqual(centre.frame,centreBefore); XCTAssertEqual(centre.title.text,"CENTER"); XCTAssertEqual(centre.accessibilityLabel,"Center")
    centre.sendActions(for:.touchUpInside)
    XCTAssertEqual(centred,1,"CENTER still centres"); XCTAssertEqual(left,0,"and never leaves the room")
    key.sendActions(for:.touchDown); key.sendActions(for:.touchUpInside)
    XCTAssertEqual(left,1,"the red key leaves the room"); XCTAssertEqual(remote.selectedPage,page,"and turns no page")
    // A press keeps the meaning it began with, whatever the game does before the finger lifts.
    key.sendActions(for:.touchDown); remote.disconnects = false; key.sendActions(for:.touchUpInside)
    XCTAssertEqual(left,1); XCTAssertEqual(remote.selectedPage,page,"began as DISCONNECT, the game came back: nothing")
    key.sendActions(for:.touchDown); remote.disconnects = true; key.sendActions(for:.touchUpInside)
    XCTAssertEqual(left,1,"began as VIEW, the game went: the room is not left"); XCTAssertEqual(remote.selectedPage,page)
    remote.disconnects = false; remote.layoutIfNeeded(); key.layoutIfNeeded()
    XCTAssertEqual(key.frame,before); XCTAssertEqual(key.title.text,"VIEW"); XCTAssertEqual(key.accessibilityLabel,"Change motion view"); XCTAssertFalse(key.leaves)
    key.sendActions(for:.touchDown); key.sendActions(for:.touchUpInside)
    XCTAssertEqual(left,1); XCTAssertNotEqual(remote.selectedPage,page,"VIEW turns the page again")
  }
  private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0]+descendants($0) } }
}
