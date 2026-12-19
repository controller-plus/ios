import UIKit
import XCTest
@testable import ControllerPlus

final class ConnectionTruthTests: XCTestCase {
  @MainActor func testSavingOtherComputersNeverForgetsAPairingOrAnAddressCollision() {
    let prefix="truth-"+UUID().uuidString
    defer { for c in ComputerStore.all() where c.id.hasPrefix(prefix) { ComputerStore.remove(c.id) } }
    for i in 0...20 {
      ComputerStore.save(RememberedComputer(id:"\(prefix)-\(i)",name:"Computer",os:"macOS",host:"192.0.2.\(i+1)",port:49611,path:"/ws",fingerprint:PinFixtures.leafPin,origin:"http://192.0.2.1:49610",lastUsed:Date()),secret:String(repeating:"s",count:43))
    }
    XCTAssertEqual(ComputerStore.all().filter { $0.id.hasPrefix(prefix) }.count,21)
  }
  @MainActor func testDetailsUseTheControllerOrientationBeforePresentation() {
    let saved=ControllerMode.saved;defer { ControllerMode.saved=saved }
    ControllerMode.saved = .gamepad
    let report=ProblemReport(app:"Controller+",version:"Test",build:"Test",os:"Test",device:"Test",network:"Test",target:"Computer",hostVersion:"Test",route:"Direct",player:"Player 1",mode:"Gamepad",issue:nil,journal:ConnectionJournal())
    let details=SupportController(page:.details,report:report)
    let root=GameViewController()
    XCTAssertEqual(details.supportedInterfaceOrientations,root.supportedInterfaceOrientations)
  }
  func testKnownRefusalsKeepTheAppsWordsAndNextStep() {
    for raw in ["room_full","removed","pairing_revoked","room_closed","denied","invalid_token","secure_phone_required","computer_offline","pending","app_update_required"] {
      let expected=ConnectionIssue.server(raw,computer:"Voyager")
      let issue=ConnectionIssue.server(raw,computer:"Voyager",message:"Host detail should not replace the next step.")
      XCTAssertEqual(issue,expected,raw);XCTAssertFalse(issue.fromHost,raw)
      XCTAssertFalse(issue.action.isEmpty,raw)
      XCTAssertEqual(issue.forComputer,expected.forComputer,raw)
    }
  }
  func testUnknownRefusalUsesTheHostsWords() {
    let issue=ConnectionIssue.server("text_unavailable",computer:"Voyager",message:"  Typing is unavailable in this application.  ")
    XCTAssertEqual(issue.code,"C1");XCTAssertEqual(issue.text,"Typing is unavailable in this application.")
    XCTAssertEqual(issue.action,"");XCTAssertTrue(issue.fromHost)
    XCTAssertEqual(issue.forComputer,issue)
    for message: String? in [nil,"  ","bad\nmessage",String(repeating:"x",count:513)] {
      XCTAssertEqual(ConnectionIssue.server("unknown_request",computer:"Voyager",message:message),.make("C1",computer:"Voyager"))
    }
  }
  func testReleasedMetadataSchemasKeepTheirPairingID() throws {
    let base: [String: Any] = ["id":"legacy-pairing","name":"Old name","os":"macOS","host":"192.0.2.1","port":49611,"path":"/ws","fingerprint":PinFixtures.leafPin,"origin":"http://192.0.2.1:49610","lastUsed":0]
    for fields: [String: Any] in [[:],["relayOrigin":"https://controller.plus","relayID":String(repeating:"r",count:22)],["keyPin":PinFixtures.spkiSha256]] {
      let data=try JSONSerialization.data(withJSONObject:base.merging(fields){_,new in new})
      let c=try JSONDecoder().decode(RememberedComputer.self,from:data)
      XCTAssertEqual(c.id,"legacy-pairing");XCTAssertEqual(c.fingerprint,PinFixtures.leafPin)
      XCTAssertEqual(try Pairing(remembered:c,secret:String(repeating:"s",count:43)).credential?.id,c.id)
    }
  }
  @MainActor func testUnsupportedSettingsRowsStayOffTheOlderComputer() {
    let row=ControllerSetting(id:"finish",title:"Finish",help:"",options:[["x",String(repeating:"X",count:49)]],read:{"x"},write:{_ in})
    XCTAssertNil(row.report)
  }
  @MainActor func testTooManySettingsRowsAreBoundedForAnOlderComputer() {
    let channel=ControllerSettingsChannel();var count=0
    channel.rows = { (0..<40).map { ["id":"row-\($0)"] } }
    channel.send = { count=($0["settings"] as? [[String:Any]])?.count ?? 0 }
    channel.welcome(1,peer:"pc",trusted:true);XCTAssertEqual(count,32);channel.reset()
  }
  @MainActor func testLegacyLeafPinRecoversAfterSameKeyCertificateRenewalWithoutApproval() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TRUTH_FIXTURE"] == "1")
    func request(_ path: String) async throws -> [String: Any] {
      let (data,_) = try await URLSession.shared.data(from: URL(string:"http://127.0.0.1:49630/qa/"+path)!)
      return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
    }
    let legacy=try await request("legacy"),id=try XCTUnwrap(legacy["id"] as? String),secret=try XCTUnwrap(legacy["secret"] as? String)
    let c=RememberedComputer(id:id,name:"Old computer name",os:"macOS",host:"127.0.0.1",port:49631,path:"/ws",fingerprint:try XCTUnwrap(legacy["fingerprint"] as? String),origin:"http://127.0.0.1:49630",lastUsed:Date(),relayOrigin:"https://127.0.0.1:49632",relayID:try XCTUnwrap(legacy["relayID"] as? String))
    ComputerStore.save(c,secret:secret)
    defer {ComputerStore.remove(id)}
    let renewal=try await request("renew")
    XCTAssertEqual(renewal["sameKey"] as? Bool,true);XCTAssertEqual(renewal["changedCertificate"] as? Bool,true)
    let session=ControllerSession(observeNetwork:false);var codes=[String]()
    session.onIssue = { if let value=$0 {codes.append(value.code)} }
    defer {session.close()}
    try session.connect(to:c,name:"Legacy phone")
    for _ in 0..<240 {
      if session.closed || session.ready && ComputerStore.all().first(where:{$0.id==id})?.keyPin != nil {break}
      try await Task.sleep(for:.milliseconds(50))
    }
    XCTAssertTrue(session.ready,"A saved pairing must recover without another scan")
    XCTAssertEqual(ComputerStore.all().first(where:{$0.id==id})?.keyPin,legacy["keyPin"] as? String)
    XCTAssertFalse(codes.contains("L3"));XCTAssertFalse(codes.contains("J1"))
    print("LEGACY_PIN_RECOVERY sameKey=true certificateChanged=true ready=\(session.ready) approvalShown=\(codes.contains("J1"))")
  }
  @MainActor func testNewQRKeyFieldStillReusesACertificateOnlyPairing() throws {
    let c=RememberedComputer(id:"scan-legacy-"+UUID().uuidString,name:"Computer",os:"macOS",host:"127.0.0.1",port:49631,path:"/ws",fingerprint:PinFixtures.leafPin,origin:"http://127.0.0.1:49630",lastUsed:Date(),relayOrigin:"https://127.0.0.1:49632",relayID:String(repeating:"r",count:22))
    ComputerStore.save(c,secret:String(repeating:"s",count:43))
    let s=ControllerSession(observeNetwork:false,automaticHeartbeat:false)
    defer {s.close();ComputerStore.remove(c.id)}
    let qr="http://127.0.0.1:49630/join#v=1&room=TEST&token="+String(repeating:"t",count:24)+"&tlsPort=49631&pin="+PinFixtures.leafPin+"&key="+PinFixtures.spkiSha256
    try s.join(qr,name:"Truth")
    XCTAssertEqual(s.computerID,c.id);XCTAssertEqual(s.pairing?.credential?.id,c.id)
  }
  @MainActor func testIssuedPairingReplacesTheQRForAutomaticReconnects() throws {
    let s=ControllerSession(observeNetwork:false,automaticHeartbeat:false)
    let id="earned-"+UUID().uuidString
    defer {s.close();ComputerStore.remove(id)}
    s.closed=false
    s.pairing=try Pairing("http://127.0.0.1:49630/join#v=1&room=TEST&token="+String(repeating:"t",count:24)+"&tlsPort=49631&pin="+PinFixtures.leafPin+"&key="+PinFixtures.spkiSha256)
    s.remember(["pairing":["id":id,"secret":String(repeating:"e",count:43)]])
    XCTAssertEqual(s.pairing?.credential?.id,id)
    let hello=s.hello(for:try XCTUnwrap(s.pairing))
    XCTAssertEqual((hello["pairing"] as? [String:Any])?["id"] as? String,id);XCTAssertNil(hello["room"])
  }
  @MainActor func testForgetWhileOfflineDiscardsTheActiveCredential() throws {
    let id="forget-"+UUID().uuidString,c=RememberedComputer(id:id,name:"Computer",os:"macOS",host:"127.0.0.1",port:49631,path:"/ws",fingerprint:PinFixtures.leafPin,origin:"http://127.0.0.1:49630",lastUsed:Date())
    ComputerStore.save(c,secret:String(repeating:"s",count:43))
    let s=ControllerSession(observeNetwork:false,automaticHeartbeat:false);defer{s.close();ComputerStore.remove(id)}
    s.closed=false;s.computerID=id;s.pairing=try Pairing(remembered:c,secret:String(repeating:"s",count:43))
    s.unpair(id)
    XCTAssertTrue(s.closed);XCTAssertNil(s.pairing);XCTAssertNil(ComputerStore.secret(for:id))
  }
  func testLegacyActionBurstKeepsEveryKeyInOrderAndResetDiscardsOldWork() {
    var queue=DesktopEventQueue(),sent=[Int](),times=[Double](),now=0.0
    let record: ([String:Any])->Void = { sent.append($0["n"] as! Int);times.append(now) }
    for n in 0..<25 {XCTAssertTrue(queue.offer(["n":n],now:now,send:record))}
    XCTAssertEqual(sent,[0])
    for n in 1..<25 {now=Double(n)*70;queue.flush(now:now,send:record)}
    XCTAssertEqual(sent,Array(0..<25));XCTAssertFalse(queue.pending)
    XCTAssertTrue(zip(times,times.dropFirst()).allSatisfy{$1-$0>=70})
    _ = queue.offer(["n":99],now:now,send:record);queue.reset();now+=1000;queue.flush(now:now,send:record)
    XCTAssertFalse(sent.contains(99))
  }
  @MainActor func testRealWaitingSocketLastsBeyondTwoMinutesAndApprovalStaysLive() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TRUTH_WAIT"] == "1")
    continueAfterFailure=false
    executionTimeAllowance=180
    func request(_ path:String) async throws -> [String:Any] {
      let(data,_)=try await URLSession.shared.data(from:URL(string:"http://127.0.0.1:49636/"+path)!)
      return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
    }
    let config=try await request("config"),s=ControllerSession(observeNetwork:false)
    var texts=[String](),codes=[String]()
    s.onIssue={if let issue=$0 {texts.append(issue.text);codes.append(issue.code)}}
    defer{s.close();if let id=s.computerID{ComputerStore.remove(id)}}
    try s.join(try XCTUnwrap(config["join"] as? String),name:"Waiting phone",usePairing:false)
    for _ in 0..<100 {if s.ready&&s.issue?.code=="J1"{break};try await Task.sleep(for:.milliseconds(50))}
    XCTAssertTrue(s.ready);XCTAssertEqual(s.issue?.code,"J1")
    try await Task.sleep(for:.seconds(125))
    let waiting=try await request("state")
    XCTAssertTrue(s.ready);XCTAssertEqual(waiting["sockets"] as? Int,1);XCTAssertFalse(codes.contains("N3"))
    _ = try await request("approve")
    for _ in 0..<100 {if s.pairing?.credential != nil && s.issue?.code != "J1"{break};try await Task.sleep(for:.milliseconds(50))}
    XCTAssertTrue(s.ready);XCTAssertNotNil(s.pairing?.credential)
    let approved=try await request("state");XCTAssertEqual(approved["sockets"] as? Int,1)
    let credential=s.pairing?.credential?.id,mark=codes.count
    _ = try await request("restart")
    for _ in 0..<160 {if s.ready&&s.pairing?.credential?.id==credential&&ComputerStore.all().first(where:{$0.id==credential})?.name=="Wait computer 2"{break};try await Task.sleep(for:.milliseconds(50))}
    XCTAssertTrue(s.ready);XCTAssertEqual(s.pairing?.credential?.id,credential)
    XCTAssertFalse(codes.dropFirst(mark).contains("J1"));XCTAssertFalse(texts.contains(where:{$0.lowercased().contains("dropped")}))
    XCTAssertEqual(ComputerStore.all().first(where:{$0.id==credential})?.name,"Wait computer 2")
    _ = try await request("save")
    print("LIVE_WAIT seconds=125 socketsBeforeApproval=1 socketsAfterApproval=1 restartReusedCredential=true approvalAfterRestart=false")
  }
}

/// Player consent for the computer's settings panel, the origin strip over game-drawn screens and
/// the usage data build options (docs/player-consent.md, docs/usage-data-builds.md).
final class PlayerConsentTests: XCTestCase {
  @MainActor func testGameOfferingSettingsGetsNoAuthorityOverSavedChoices() {
    let channel = ControllerSettingsChannel()
    var frames = 0, applied = 0, asked = 0
    channel.rows = { [["id":"button-sound"]] }
    channel.send = { _ in frames += 1 }
    channel.apply = { _ in applied += 1 }
    channel.onConsentNeeded = { _ in asked += 1 }
    channel.welcome(1)
    channel.receive(["button-sound":"off","button-haptics":"0","game-rumble":"off","remote-motion":"off"])
    XCTAssertFalse(channel.enabled); XCTAssertEqual(frames, 0, "No report of personal settings to a game")
    XCTAssertEqual(applied, 0); XCTAssertEqual(asked, 0, "A game is never offered the panel")
    XCTAssertFalse(channel.grant("anything"), "Allow needs a remembered computer")
  }
  @MainActor func testRememberedComputerNeedsTheLocalAllowAndAuthorityStaysWithThatPeer() {
    let channel = ControllerSettingsChannel()
    var frames = 0, applied = 0, asked: [String] = []
    channel.send = { _ in frames += 1 }
    channel.apply = { _ in applied += 1 }
    channel.onConsentNeeded = { asked.append($0) }
    channel.welcome(1, peer: "pc-a", trusted: false)
    XCTAssertEqual(asked, ["pc-a"]); XCTAssertFalse(channel.enabled); XCTAssertEqual(frames, 0)
    channel.receive(["game-sounds":"off"]); XCTAssertEqual(applied, 0)
    XCTAssertFalse(channel.grant("pc-b"), "An Allow for another computer grants nothing")
    XCTAssertTrue(channel.grant("pc-a")); XCTAssertEqual(channel.authority, .local("pc-a")); XCTAssertEqual(frames, 1)
    channel.receive(["game-sounds":"off"]); XCTAssertEqual(applied, 1)
    // Disconnect, then a different computer: nothing carries over.
    channel.reset(); XCTAssertFalse(channel.enabled); XCTAssertNil(channel.peer)
    channel.welcome(1, peer: "pc-b", trusted: false)
    channel.receive(["game-sounds":"on"]); XCTAssertEqual(applied, 1); XCTAssertFalse(channel.enabled)
    // Reconnecting to an approved computer restores its authority; not offering withdraws it.
    channel.welcome(1, peer: "pc-a", trusted: true); XCTAssertEqual(channel.authority, .trusted("pc-a"))
    channel.welcome(nil, peer: "pc-a", trusted: true); XCTAssertFalse(channel.enabled)
  }
  @MainActor func testLaterPairingIdentifiesOnlyTheSamePeer() {
    let channel = ControllerSettingsChannel()
    var asked: [String] = []
    channel.onConsentNeeded = { asked.append($0) }
    channel.welcome(1)
    channel.identify("pc-a", trusted: false); XCTAssertEqual(asked, ["pc-a"])
    channel.identify("pc-b", trusted: true); XCTAssertFalse(channel.enabled, "Another peer cannot take over the offer")
  }
  @MainActor func testHostDeclarationsAloneNeverMakeASettingsPeer() throws {
    let session = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    defer { session.close() }
    var saved: [String] = []
    session.saveSettingsTrust = { saved.append($0) }
    session.pairing = try Pairing("http://127.0.0.1:49581/#v=1&room=CONSENT&token=" + String(repeating: "t", count: 24))
    XCTAssertNil(session.settingsPeer)
    session.computerID = "claimed"  // A room link with no pairing key or pinned certificate.
    XCTAssertNil(session.settingsPeer)
    session.allowComputerSettings("claimed"); XCTAssertEqual(saved, [], "Nothing is saved for an unauthenticated host")
  }
  func testOriginShowsTheHostAloneAndMarksAGameNameAsTheGamesOwn() {
    let relay = URL(string: "wss://Relay.Example.com/relay/ws?room=AB&token=SECRET#frag")
    XCTAssertEqual(ControllerSession.originLabel(endpoint: relay, relay: true, title: "Space\u{202e} Race\n"), "relay.example.com · \u{201c}Space Race\u{201d}")
    XCTAssertEqual(ControllerSession.originLabel(endpoint: relay, relay: true, title: nil), "relay.example.com")
    let direct = URL(string: "ws://192.168.1.5:8787/play?token=SECRET")
    XCTAssertEqual(ControllerSession.originLabel(endpoint: direct, relay: false, title: "controller.plus"), "192.168.1.5:8787", "A direct game's name is never its origin")
    XCTAssertEqual(ControllerSession.originLabel(endpoint: URL(string: "wss://game.example/ws"), relay: false, title: nil), "game.example")
    XCTAssertEqual(ControllerSession.originLabel(endpoint: nil, relay: false, title: "x"), "")
    for label in [ControllerSession.originLabel(endpoint: relay, relay: true, title: "Space"), ControllerSession.originLabel(endpoint: direct, relay: false, title: nil)] {
      XCTAssertFalse(label.contains("SECRET") || label.contains("frag") || label.contains("/"), label)
    }
  }
  @MainActor func testOriginStripNamesWhereTypedTextGoesAndHidesWithoutAnOrigin() {
    let strip = SurfaceOriginStrip(frame: CGRect(x: 0, y: 0, width: 320, height: SurfaceOriginStrip.height))
    strip.show(origin: "game.example", typing: true)
    XCTAssertFalse(strip.isHidden); XCTAssertTrue(strip.typing)
    strip.layoutIfNeeded()
    let key = strip.subviews.compactMap { $0 as? KeyButton }.first
    XCTAssertEqual(key?.accessibilityLabel, tr("Disconnect"))
    XCTAssertGreaterThanOrEqual(strip.bounds.insetBy(dx: 0, dy: -7).height, 44, "The slim key keeps a 44 point target")
    strip.show(origin: "", typing: false); XCTAssertTrue(strip.isHidden)
  }
  @MainActor func testUsageDataFollowsTheBuildOption() {
    let suite = "consent-usage-" + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
    let mode = Analytics.reporting, endpoint = Analytics.endpoint
    defer { Analytics.reporting = mode; Analytics.endpoint = endpoint; defaults.removePersistentDomain(forName: suite) }
    func make() -> Analytics { Analytics(defaults: defaults, launchArguments: [], attributionToken: { "token" }, reportMilestone: { _, _ in }) }
    // A personal build: nothing recorded, stored or sent, and Usage data cannot be turned on.
    Analytics.reporting = .off; Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")
    let personal = make()
    XCTAssertFalse(personal.enabled); personal.enabled = true; XCTAssertFalse(personal.enabled)
    personal.start(); personal.track("app_open")
    XCTAssertTrue(personal.pendingEvents.isEmpty); XCTAssertNil(Analytics.endpoint)
    XCTAssertNil(defaults.object(forKey: "analytics.install")); XCTAssertNil(defaults.object(forKey: "analytics.queue"))
    XCTAssertNil(defaults.object(forKey: "analytics.enabled")); XCTAssertEqual(defaults.integer(forKey: "analytics.skan"), 0)
    // Opt-in: off until the player turns it on.
    Analytics.reporting = .optIn
    let optIn = make()
    XCTAssertFalse(optIn.enabled); optIn.track("app_open"); XCTAssertTrue(optIn.pendingEvents.isEmpty)
    optIn.enabled = true; XCTAssertTrue(optIn.enabled)
    // First party: on by default, and an existing opt-out stays.
    Analytics.reporting = .firstParty
    defaults.removeObject(forKey: "analytics.enabled"); XCTAssertTrue(make().enabled)
    defaults.set(false, forKey: "analytics.enabled"); XCTAssertFalse(make().enabled)
  }
  func testOnlyAFullHttpsAddressIsAnEndpoint() {
    XCTAssertNil(Analytics.configuredEndpoint(nil)); XCTAssertNil(Analytics.configuredEndpoint(""))
    XCTAssertNil(Analytics.configuredEndpoint("$(CONTROLLER_PLUS_ANALYTICS_URL)"))
    XCTAssertNil(Analytics.configuredEndpoint("http://controller.plus/api/events"))
    XCTAssertNil(Analytics.configuredEndpoint("https://controller.plus/api/events?k=1"))
    XCTAssertEqual(Analytics.configuredEndpoint("https://controller.plus/api/events")?.absoluteString, "https://controller.plus/api/events")
    XCTAssertEqual(Analytics.Reporting(rawValue: "first-party"), .firstParty)
    XCTAssertNil(Analytics.Reporting(rawValue: "$(CONTROLLER_PLUS_USAGE_REPORTING)"))
  }
}
