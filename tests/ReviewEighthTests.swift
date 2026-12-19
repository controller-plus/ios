import XCTest
@testable import ControllerPlus

// Accessors exercise the real send and watchdog paths with recording transports.
extension ControllerSession {
  func eighthRepeat() { if let last = peerDrain.last { sendBytes(last, isRepeat: true, edge: false) } }
  func eighthWatchdogLoss() { connectionLost() }
  var eighthPacer: InputPacer { pacer }
  var eighthHasTransport: Bool { transportSession != nil }
  func eighthInstallTransport(_ transport: URLSession) { transportSession = transport }
}
@MainActor private final class EighthPeer: SessionPeer {
  let id="eighth-peer"; let route: String?="lan"
  var closed=false, rejectInput=false
  var signals=0
  var isOpen: Bool { !closed }
  var input: [Data]=[], reliable: [Data]=[]
  func receive(_ data: [String:Any]) { signals += 1 }
  func sendInput(_ data: Data) -> Bool { if closed || rejectInput { return false };input.append(data);return true }
  func sendReliable(_ data: Data) -> Bool { if closed { return false };reliable.append(data);return true }
  func close(notify: Bool) { closed=true }
}
final class ReviewEighthTests: XCTestCase {
  @MainActor private func fixture() throws -> (ControllerSession,EighthPeer,RecordingDrainSocket) {
    let c=RememberedComputer(id:"eighth-test",name:"Review",os:"macOS",host:"127.0.0.1",port:49639,path:"/ws",
      fingerprint:PinFixtures.leafPin,origin:"http://127.0.0.1:49631",lastUsed:Date(),relayOrigin:"https://controller.plus",relayID:String(repeating:"r",count:22))
    ComputerStore.save(c,secret:String(repeating:"s",count:43))
    let s=ControllerSession(),peer=EighthPeer(),old=RecordingDrainSocket()
    s.closed=false;s.ready=true;s.computerID=c.id
    s.pairing=try Pairing(remembered:c,secret:String(repeating:"s",count:43)).relayFallback()
    s.socket=old;s.peer=peer;s.wire=true;s.inputOnPeer=true
    s.peerDrain.negotiated=true;s.peerDrain.acknowledge(0)
    s.controls.buttons[0]=1;s.sendInput(force:true)
    addTeardownBlock { @MainActor in s.close();ComputerStore.remove(c.id) }
    return(s,peer,old)
  }
  @MainActor func testFailedPeerRefreshMustFallBackToSocketInput() throws {
    let(s,peer,old)=try fixture();old.sent.removeAll();peer.rejectInput=true
    s.eighthRepeat()
    let binary=old.sent.compactMap { message -> Data? in if case let .data(data)=message{return data};return nil }
    let events=old.sent.compactMap { message -> [String:Any]? in
      guard case let .string(text)=message else{return nil};return try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any]
    }
    print("IOS_FAILED_REFRESH inputOnPeer=\(s.inputOnPeer) socketBinary=\(binary.count) events=\(events.compactMap{$0["event"] as? String})")
    XCTAssertTrue(events.contains{$0["event"] as? String == "peer-buttons"})
    XCTAssertEqual(binary.count,1,"An unsuccessful peer refresh must refresh input over the working socket")
  }
  @MainActor func testAnExplicitPeerFallbackDoesSendTheHeldSocketSnapshot() throws {
    let(s,peer,old)=try fixture();old.sent.removeAll();peer.rejectInput=true
    s.usePeer(false)
    let binary=old.sent.compactMap { message -> Data? in if case let .data(data)=message{return data};return nil }
    XCTAssertFalse(binary.isEmpty);XCTAssertEqual(binary.last?[4],1)
  }
  @MainActor func testWatchdogRetryMustDisposeTheSameResourcesAsReceiveFailure() throws {
    let(s,peer,_)=try fixture()
    s.eighthInstallTransport(URLSession(configuration:.ephemeral,delegate:nil,delegateQueue:nil))
    s.eighthWatchdogLoss()
    print("IOS_WATCHDOG_RETRY state=\(s.connectionState) pacerHeld=\(s.eighthPacer.state.buttons[0]) pendingWork=\(s.eighthPacer.hasPendingWork) wire=\(s.wire) transport=\(s.eighthHasTransport) socket=\(s.socket != nil)")
    XCTAssertEqual(s.connectionState,.retrying);XCTAssertTrue(peer.closed)
    XCTAssertTrue(s.controls.buttons.allSatisfy{$0==0})
    XCTAssertFalse(s.eighthPacer.hasPendingWork,"A departed connection cannot own scheduled refresh work")
    XCTAssertEqual(s.eighthPacer.state.buttons[0],0)
    XCTAssertFalse(s.wire);XCTAssertNil(s.socket);XCTAssertFalse(s.eighthHasTransport)
  }
  @MainActor func testReceiveFailureDisposesPacerAndTransportBeforeRetry() throws {
    let(s,peer,_)=try fixture()
    s.eighthInstallTransport(URLSession(configuration:.ephemeral,delegate:nil,delegateQueue:nil))
    s.receiveFailed(NSError(domain:NSURLErrorDomain,code:NSURLErrorNetworkConnectionLost),closeCode:0,current:s.generation)
    XCTAssertEqual(s.connectionState,.retrying);XCTAssertTrue(peer.closed)
    XCTAssertFalse(s.eighthPacer.hasPendingWork);XCTAssertEqual(s.eighthPacer.state.buttons[0],0)
    XCTAssertFalse(s.wire);XCTAssertNil(s.socket);XCTAssertFalse(s.eighthHasTransport)
  }
  @MainActor func testJsonFallbackCarriesTheFailedPacketsSnapshotAndIdentity() throws {
    let(s,peer,old)=try fixture();s.wire=false;s.usePeer(false);s.usePeer(true)
    s.controls.axes[0]=0.75;s.sendInput(force:true)
    peer.rejectInput=true;old.sent.removeAll();s.eighthRepeat()
    let frames=old.sent.compactMap { message -> [String:Any]? in
      guard case let .string(text)=message else { return nil }
      return try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any]
    }
    let frame=try XCTUnwrap(frames.last { $0["type"] as? String == "input" })
    XCTAssertEqual((frame["axes"] as? [Double])?.first,95.0/127)
    XCTAssertEqual(frame["inputEpoch"] as? String,s.peerDrain.epoch)
    XCTAssertEqual(frame["inputSeq"] as? Int,s.peerDrain.last.map(PeerInputDrain.sequence))
  }


  @MainActor func testNinthMalformedAnswersCannotDowngradeAnActivatedButtonStream() throws {
    var results: [Int] = []
    for bad: Any? in [nil,NSNull(),1,true,String(repeating:"x",count:6100)] {
      let(s,peer,_)=try fixture()
      var d: [String:Any] = ["type":"answer"]; if let bad { d["sdp"]=bad }
      let before=peer.reliable.count
      s.receivePeerSignal(["description":d],on:peer)
      s.controls.buttons[0]=0;s.controls.axes[0]=0.75;s.sendInput(force:true)
      print("NINTH_BAD_ANSWER kind=\(bad.map{String(describing:type(of:$0))} ?? "missing") negotiated=\(s.peerDrain.negotiated) revision=\(s.peerDrain.revision) reliableDelta=\(peer.reliable.count-before) unorderedMask=\(peer.input.last?[4] ?? 255)")
      results.append(s.peerDrain.revision);s.close()
    }
    XCTAssertEqual(results,Array(repeating:2,count:5),"Rejected answers cannot suppress the next numbered release")
  }
  @MainActor func testNinthValidMatchingAnswerKeepsTheButtonContract() throws {
    let(s,peer,_)=try fixture()
    s.receivePeerSignal(["description":["type":"answer","sdp":"test"],"extensions":["peer-drain"],"peerDrain":["epoch":s.peerDrain.epoch]],on:peer)
    s.controls.buttons[0]=0;s.sendInput(force:true);XCTAssertEqual(s.peerDrain.revision,2)
  }
  @MainActor func testCompleteSignalValidationPrecedesNegotiationAndPeerReceive() throws {
    let bad: [[String:Any]] = [
      ["description":[]], ["description":["type":"answer","sdp":true]],
      ["candidate":[]], ["candidate":["candidate":1]], ["candidate":["candidate":"ice","sdpMid":1]],
      ["candidate":["candidate":"ice","sdpMLineIndex":true]], ["candidate":["candidate":"ice","sdpMLineIndex":-1]],
      ["candidate":["candidate":"ice","sdpMLineIndex":65536]], ["candidate":["candidate":"ice","sdpMLineIndex":1.5]],
      ["candidate":["candidate":"ice","sdpMLineIndex":"0"]],
      ["description":["type":"answer","sdp":"ok"],"extensions":NSNull()],
      ["description":["type":"answer","sdp":"ok"],"extensions":[7]],
      ["description":["type":"answer","sdp":"ok"],"peerDrain":["epoch":7]],
      ["description":["type":"answer","sdp":"ok"],"candidate":["candidate":"ice"]],
      ["bye":"true"], ["bye":1],
      ["description":["type":"answer","sdp":String(repeating:"é",count:3000)]],
      ["candidate":["candidate":String(repeating:"é",count:256)]],
      ["candidate":["candidate":"ice"],"padding":String(repeating:"x",count:6000)]]
    let(s,peer,_)=try fixture()
    let before=try JSONSerialization.data(withJSONObject:s.peerDrain.payload,options:.sortedKeys)
    for data in bad {
      XCTAssertFalse(PeerSignal.valid(data))
      s.receivePeerSignal(data,on:peer)
      XCTAssertTrue(s.peerDrain.negotiated);XCTAssertEqual(peer.signals,0)
      XCTAssertEqual(try JSONSerialization.data(withJSONObject:s.peerDrain.payload,options:.sortedKeys),before)
    }
    for data: [String:Any] in [["description":["type":"answer","sdp":"valid"]],
      ["description":["type":"answer","sdp":"valid"],"extensions":["peer-drain"],"peerDrain":["epoch":"old-epoch"]]] {
      s.receivePeerSignal(data,on:peer);XCTAssertTrue(s.peerDrain.negotiated);XCTAssertEqual(peer.signals,0)
    }
    let good: [String:Any] = ["candidate":["candidate":String(repeating:"é",count:255),"sdpMid":NSNull(),"sdpMLineIndex":65535]]
    XCTAssertTrue(PeerSignal.valid(good));s.receivePeerSignal(good,on:peer);XCTAssertEqual(peer.signals,1)
  }

}
