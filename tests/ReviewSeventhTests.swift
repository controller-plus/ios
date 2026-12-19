import XCTest
@testable import ControllerPlus

final class ReviewSeventhTests: XCTestCase {
  @MainActor private func fixture() throws -> (ControllerSession, RememberedComputer, RecordingDrainPeer, RecordingDrainSocket) {
    let computer=RememberedComputer(id:"seventh-test",name:"Review",os:"macOS",host:"127.0.0.1",port:49639,path:"/ws",
      fingerprint:PinFixtures.leafPin,origin:"http://127.0.0.1:49631",lastUsed:Date(),relayOrigin:"https://controller.plus",relayID:String(repeating:"r",count:22))
    ComputerStore.save(computer,secret:String(repeating:"s",count:43))
    let s=ControllerSession(),peer=RecordingDrainPeer(route:"lan"),old=RecordingDrainSocket()
    s.computerID=computer.id;s.closed=false;s.ready=true
    s.pairing=try Pairing(remembered:computer,secret:String(repeating:"s",count:43)).relayFallback()
    s.reviewInstallPeer(peer,old:old)
    addTeardownBlock { @MainActor in s.close();ComputerStore.remove(computer.id) }
    return (s,computer,peer,old)
  }
  @MainActor func testJsonOnlyRetainedSocketReceivesNoUnnegotiatedBinaryFlush() throws {
    let (s,computer,peer,old)=try fixture()
    s.wire=false; s.controls.axes[0]=0.75
    s.controls.buttons[0]=1;s.sendInput(force:true)
    s.controls.buttons[0]=0;s.sendInput(force:true)
    peer.isOpen=false;s.usePeer(false)
    old.sent.removeAll()
    s.promoteDirect(ReviewCandidateSocket(),transport:URLSession(configuration:.ephemeral,delegate:nil,delegateQueue:nil),
      pairing:try Pairing(remembered:computer,secret:String(repeating:"s",count:43)),computer:computer,
      welcome:["playerId":"p1","wire":1,"handoff":true,"handoffDrain":"json-token","peerDrain":true])
    let binary=old.sent.filter { if case .data = $0 { return true };return false }
    print("IOS_JSON_ONLY_FLUSH binary=\(binary.count)")
    XCTAssertEqual(binary.count,0,"A JSON-only socket cannot accept a raw binary drain flush")
    let events=old.sent.compactMap { message -> [String:Any]? in
      guard case let .string(text)=message else { return nil }
      return try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any]
    }
    XCTAssertEqual(events.compactMap { $0["type"] as? String },["input","event","event"])
    let flush=try XCTUnwrap(events.first),boundary=try XCTUnwrap(events.last?["payload"] as? [String:Any])
    XCTAssertEqual((flush["axes"] as? [Double])?.first,95.0/127)
    XCTAssertEqual((flush["buttons"] as? [Double])?.first,0)
    XCTAssertEqual(flush["seq"] as? Int,boundary["seq"] as? Int)
    XCTAssertEqual(boundary["transfer"] as? Bool,true)
    XCTAssertEqual(events.dropFirst().compactMap { $0["event"] as? String },["peer-buttons","handoff-end"])
  }
  @MainActor func testTerminalCloseStopsLivePeerAndRefreshes() async throws {
    let (s,_,peer,_)=try fixture()
    s.controls.buttons[0]=1;s.sendInput(force:true)
    s.receiveFailed(NSError(domain:NSURLErrorDomain,code:NSURLErrorNetworkConnectionLost),closeCode:4003,current:s.generation)
    XCTAssertTrue(peer.closed);XCTAssertTrue(s.closed)
    let count=peer.sentInput.count+peer.sentReliable.count
    try await Task.sleep(for:.milliseconds(500))
    XCTAssertEqual(peer.sentInput.count+peer.sentReliable.count,count)
    XCTAssertTrue(s.controls.buttons.allSatisfy { $0==0 })
  }

}
