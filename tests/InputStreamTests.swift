import UIKit
import CoreMotion
import XCTest
@testable import ControllerPlus

final class InputStreamTests: XCTestCase {
  private final class Finger: UITouch {
    var position = CGPoint.zero
    var stamp = 0.0
    override var timestamp: TimeInterval { stamp }
    override func location(in view: UIView?) -> CGPoint { position }
  }
  @MainActor func testStickContactOwnershipAndClicks() throws {
    let pad = ControllerPad(frame:CGRect(x:0,y:0,width:1000,height:450))
    pad.completeControls = true; pad.layoutIfNeeded()
    let center = try XCTUnwrap(pad.layout.leftStick)
    let scale = pad.drawnRect.width / pad.layout.size.width
    let f = Finger(), other = Finger()
    var state = Controls()
    pad.onInput = { state = $0 }
    func point(_ x:CGFloat) -> CGPoint {
      CGPoint(x: (center.x + x)*scale, y: center.y*scale+pad.drawnRect.minY)
    }
    for count in [3,6,12,24] {
      f.stamp += 1; f.position = point(0)
      pad.touchesBegan([f],with:nil)
      for i in 1...count {
        f.stamp += 0.1/Double(count); f.position = point(72*CGFloat(i)/CGFloat(count))
        pad.touchesMoved([f],with:nil)
      }
      XCTAssertGreaterThan(state.axes[0],0.7)
      other.position = point(-30); pad.touchesBegan([other],with:nil)
      pad.touchesEnded([other],with:nil)
      XCTAssertGreaterThan(state.axes[0],0.7)
      pad.touchesEnded([f],with:nil)
      XCTAssertEqual(state.axes[0],0); XCTAssertEqual(state.buttons[10],0)
    }
    f.position = point(10); f.stamp += 1; pad.touchesBegan([f],with:nil)
    XCTAssertEqual(state.axes[0],0)
    pad.touchesCancelled([f],with:nil); XCTAssertEqual(state.buttons[10],0)
    f.stamp += 1; pad.touchesBegan([f],with:nil)
    f.stamp += 0.06; pad.touchesEnded([f],with:nil); XCTAssertEqual(state.buttons[10],1)
    f.stamp += 0.15; pad.touchesBegan([f],with:nil)
    f.position = point(72); pad.touchesMoved([f],with:nil)
    XCTAssertGreaterThan(state.axes[0],0.7); XCTAssertEqual(state.buttons[10],1)
    pad.touchesEnded([f],with:nil); XCTAssertEqual(state.buttons[10],0)
  }

  @MainActor func testPartialReleaseAndFastReversalDoNotWait() {
    let pacer = InputPacer()
    defer { pacer.stop() }
    pacer.clock = { 1 }
    pacer.pacing = .turn
    var sent = 0
    pacer.send = { _,_,_ in sent += 1 }
    var controls = Controls()
    controls.axes = [0.6,0,0.2,0]
    controls.buttons[0] = 1; controls.buttons[7] = 0.25
    pacer.update(controls)
    controls.axes[0] = -0.6; pacer.update(controls)
    controls.axes[0] = 0; pacer.update(controls)
    controls.buttons[7] = 0; pacer.update(controls)
    XCTAssertEqual(sent, 4)
    XCTAssertEqual(pacer.snapshot.buttons[0],1)
    XCTAssertEqual(pacer.snapshot.axes[2],0.2)
  }

  @MainActor func testLossOfTiltKeepsPedalsAndFlightThrottle() {
    let g = CMAcceleration(x:0.5,y:-0.8,z:-0.2)
    let bad = CMAcceleration(x:0,y:0,z:-1)
    let wheel = WheelView(frame:CGRect(x:0,y:0,width:844,height:390))
    var sent = Controls()
    wheel.onInput = { sent = $0 }
    wheel.motion(g)
    XCTAssertNotEqual(sent.axes[0],0)
    wheel.motion(bad)
    XCTAssertEqual(sent.axes[0],0)
    let plane = FlightView(frame:wheel.bounds)
    plane.onInput = { sent = $0 }
    plane.restoreThrottle(0.75)
    plane.motion(g); plane.loseMotion()
    XCTAssertEqual(sent.axes,[0,0,0,-0.75])
    XCTAssertEqual(sent.buttons[7],0.75)
  }

  /// A game opens the cockpit while the phone still points at the TV: that is not the hold to fly from.
  func testLevelIsTheFirstFlyingHoldNotTheFirstReading() {
    var hold = FlyingHold()
    XCTAssertNil(hold.settle(roll: 0, pitch: 0, at: 0), "aimed like a gun, on its long edge")
    XCTAssertNil(hold.settle(roll: 0, pitch: 1, at: 1.2), "and resting there")
    XCTAssertNil(hold.settle(roll: 60, pitch: 30, at: 1.4), "on its way")
    XCTAssertNil(hold.settle(roll: 3, pitch: 44, at: 1.6))
    XCTAssertNil(hold.settle(roll: 2, pitch: 46, at: 1.8), "not at rest yet")
    XCTAssertEqual(hold.settle(roll: 2, pitch: 45, at: 1.95), 45)
    hold = FlyingHold()
    XCTAssertNil(hold.settle(roll: 0, pitch: 88, at: 0))
    XCTAssertEqual(hold.settle(roll: 0, pitch: 88, at: 2.6), FlyingHold.usual, "no flying hold in sight: the usual one")
  }

  /// The lever stays where it was while the menu, Control Center or a dropped connection lets go
  /// of everything, and the game gets its position again afterwards.
  @MainActor func testTheThrottleReturnsAfterEveryPause() throws {
    let saved = ControllerMode.saved, tilted = MotionSettings.tiltFlight, onTrigger = MotionSettings.triggerThrottle
    ControllerMode.saved = .flight; MotionSettings.tiltFlight = false; MotionSettings.triggerThrottle = true
    defer { ControllerMode.saved = saved; MotionSettings.tiltFlight = tilted; MotionSettings.triggerThrottle = onTrigger }
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x:0,y:0,width:844,height:390)
    c.render(["kind":"gamepad"])
    let plane = try XCTUnwrap(c.pad.mirror as? FlightView)
    // Once on the right stick and once on the right trigger.
    func throttle() -> Double {
      XCTAssertEqual(-c.session.controls.axes[3],c.session.controls.buttons[7],accuracy:0.001,"the stick and the trigger agree")
      return -c.session.controls.axes[3]
    }
    plane.restoreThrottle(0.7); XCTAssertEqual(throttle(),0.7,accuracy:0.001)
    plane.onMenu?(); XCTAssertEqual(throttle(),0,accuracy:0.001, "the open menu lets go of everything")
    c.pad.screen.goBack(); XCTAssertEqual(throttle(),0.7,accuracy:0.001, "closed again")
    XCTAssertTrue(c.pad.mirror === plane)
    c.render(["kind":"gamepad","phase":"race"]); XCTAssertEqual(throttle(),0.7,accuracy:0.001, "the game's next phase")
    NotificationCenter.default.post(name:UIApplication.willResignActiveNotification,object:nil)
    XCTAssertEqual(throttle(),0,accuracy:0.001, "Control Center lets go of everything")
    NotificationCenter.default.post(name:UIApplication.didBecomeActiveNotification,object:nil)
    XCTAssertEqual(throttle(),0.7,accuracy:0.001, "back in front")
    let id = UUID().uuidString; defer { ComputerStore.remove(id) }
    ComputerStore.save(RememberedComputer(id: id, name: "Desk", os: "macOS", host: "127.0.0.1", port: 49639, path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49639", lastUsed: Date()), secret: String(repeating: "s", count: 43))
    try c.session.connect(to:try XCTUnwrap(ComputerStore.all().first { $0.id == id }),name:"Player")
    c.session.ready = false; c.session.neutral()
    XCTAssertEqual(throttle(),0,accuracy:0.001, "no connection")
    c.session.ready = true; c.session.showIssue(nil)       // a welcome ends "Connecting"
    XCTAssertEqual(throttle(),0.7,accuracy:0.001, "the connection is back")
  }

  @MainActor func testAnalogSweepToDesktopPeer() throws {
    let (session, _, peer, _) = try fixture()
    for radius in [84.0, 122, 126] {
      var previous = 0
      for percent in stride(from: 5, through: 95, by: 5) {
        let distance = radius * Double(percent) / 100
        let v = TouchStick.vector(CGPoint(x: distance, y: 0), center: .zero, radius: radius)
        session.controls.axes[0] = v.x
        session.sendInput(force: true)
        let frame = try XCTUnwrap(peer.sentInput.last)
        guard frame.count >= 10 else { return XCTFail("Missing stick bytes") }
        let raw = Int(frame[6])
        XCTAssertGreaterThan(raw, previous)
        XCTAssertLessThan(raw, 127)
        previous = raw
      }
      let diagonal = TouchStick.vector(CGPoint(x: -radius * 3, y: radius * 4), center: .zero, radius: radius)
      XCTAssertEqual(diagonal.x, -0.6, accuracy: 0.0001)
      XCTAssertEqual(diagonal.y, 0.8, accuracy: 0.0001)
      session.neutral()
      XCTAssertEqual((peer.sentInput.last?[3] ?? 1) & 1, 0)
    }
  }

  @MainActor private func fixture() throws -> (ControllerSession, RememberedComputer, RecordingDrainPeer, RecordingDrainSocket) {
    let computer = RememberedComputer(id: "input-stream-test", name: "Test", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(computer, secret: String(repeating: "s", count: 43))
    let session = ControllerSession(), peer = RecordingDrainPeer(route: "lan"), socket = RecordingDrainSocket()
    session.computerID = computer.id; session.closed = false; session.ready = true
    session.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)).relayFallback()
    session.reviewInstallPeer(peer, old: socket)
    addTeardownBlock { @MainActor in session.close(); ComputerStore.remove(computer.id) }
    return (session, computer, peer, socket)
  }

  @MainActor func testLiveHoldRefreshesButReleaseBecomesSilentWithoutNewButtonRevisions() async throws {
    let (session, _, peer, _) = try fixture()
    session.controls.axes[0] = 1; session.controls.buttons[0] = 1
    session.sendInput(force: true)
    let revision = session.peerDrain.revision, epoch = session.peerDrain.epoch
    let count = peer.sentInput.count
    try await Task.sleep(for: .milliseconds(550))
    XCTAssertGreaterThan(peer.sentInput.count, count, "Live holds refresh before the desktop's stale deadline")
    XCTAssertEqual(session.peerDrain.revision, revision)
    XCTAssertEqual(session.peerDrain.epoch, epoch)
    XCTAssertTrue(peer.sentInput.allSatisfy { $0[4] & 1 == 1 })
    session.neutral()
    XCTAssertEqual(session.peerDrain.revision, revision + 1)
    XCTAssertTrue(session.peerDrain.inputs.last?.buttons.allSatisfy { $0 == 0 } == true)
    XCTAssertEqual(peer.sentInput.last?[4], 0)
    try await Task.sleep(for: .milliseconds(550)) // Let the bounded release copies finish.
    let releasedCount = peer.sentInput.count
    try await Task.sleep(for: .milliseconds(550))
    XCTAssertEqual(peer.sentInput.count, releasedCount, "Released input cannot keep an old hold alive")
  }

  @MainActor func testSuspensionClearsHeldInputAndStopsRefreshingTheOldPeer() async throws {
    let (session, _, peer, socket) = try fixture()
    session.controls.axes[0] = 1; session.controls.buttons[0] = 1; session.sendInput(force: true)
    let epoch = session.peerDrain.epoch
    session.suspend()
    XCTAssertTrue(peer.closed); XCTAssertFalse(session.ready)
    XCTAssertTrue(session.controls.axes.allSatisfy { $0 == 0 })
    XCTAssertTrue(session.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertNotEqual(session.peerDrain.epoch, epoch)
    XCTAssertTrue(session.peerDrain.inputs.isEmpty); XCTAssertNil(session.peerDrain.last)
    let peerCount = peer.sentInput.count + peer.sentReliable.count, socketCount = socket.sent.count
    try await Task.sleep(for: .milliseconds(900))
    XCTAssertEqual(peer.sentInput.count + peer.sentReliable.count, peerCount)
    XCTAssertEqual(socket.sent.count, socketCount)
  }

  @MainActor func testNewConnectionResetsEpochAndAllowsLegacyTapBeforeNegotiation() throws {
    let (session, computer, peer, _) = try fixture()
    session.controls.buttons[0] = 1; session.sendInput(force: true)
    let epoch = session.peerDrain.epoch, revision = session.peerDrain.revision
    // Exercise real reconnect initialization against a closed loopback endpoint.
    session.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43))
    session.open()
    XCTAssertTrue(peer.closed); XCTAssertFalse(session.inputOnPeer)
    XCTAssertNotEqual(session.peerDrain.epoch, epoch)
    XCTAssertEqual(session.peerDrain.revision, 0)
    XCTAssertFalse(session.peerDrain.negotiated); XCTAssertFalse(session.peerDrain.activated)
    XCTAssertTrue(session.peerDrain.inputs.isEmpty); XCTAssertNil(session.peerDrain.last)
    XCTAssertTrue(session.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertEqual(session.computerID, computer.id)
    session.receiveDesktopView(["peerInputAck": ["epoch": epoch, "revision": revision]])
    XCTAssertFalse(session.peerDrain.activated, "Old receipts cannot activate the new connection")
    let socket = RecordingDrainSocket()
    session.socket = socket; session.wire = true; session.ready = true
    session.controls.buttons[0] = 1; session.sendInput(force: true)
    session.controls.buttons[0] = 0; session.sendInput(force: true)
    let packets = socket.sent.compactMap { message -> Data? in
      if case let .data(bytes) = message { return bytes }; return nil
    }
    XCTAssertTrue(packets.contains { $0[4] & 1 == 1 })
    XCTAssertEqual(packets.last?[4], 0)
    XCTAssertTrue(session.peerDrain.inputs.isEmpty, "The new socket starts on the legacy contract")
  }
}
