import XCTest
@testable import ControllerPlus

private final class MaturitySocket: SessionCandidate, @unchecked Sendable {
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  var closed = false, incoming: [String] = [], frames: [[String:Any]] = []
  var opened: (@Sendable (SessionSocket) -> Void)?
  func resume() { opened?(self) }
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
    switch message {
    case .data(let data): frames.append(["direction":"client","hex":data.map { String(format:"%02x",$0) }.joined()])
    case .string(let text): if let json = (try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any] { frames.append(["direction":"client","json":json]) }
    @unknown default: break
    }
    completionHandler(nil)
  }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) { closed = true; closeCode = code }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while !closed {
      if !incoming.isEmpty { return .string(incoming.removeFirst()) }
      try await Task.sleep(for:.milliseconds(1))
    }
    throw URLError(.cancelled)
  }
  func host(_ frame: [String:Any]) throws {
    frames.append(["direction":"host","json":frame])
    incoming.append(String(decoding:try JSONSerialization.data(withJSONObject:frame),as:UTF8.self))
  }
}
final class MaturityNetworkTests: XCTestCase {
  @MainActor func testUnknownControllerReleasesInputBeforeLoadingAnyUI() {
    let controller = GameViewController()
    defer { controller.session.close() }
    controller.session.controls.buttons[0] = 1
    controller.render(["kind":"future-controller","id":"future-controller"])
    XCTAssertTrue(controller.session.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertEqual(controller.session.issue?.code,"V3")
    XCTAssertFalse(controller.isViewLoaded,"The fallback guard must not need the launch or store flow")
  }
  @MainActor private func until(_ predicate: () -> Bool) async throws {
    for _ in 0..<500 { if predicate() { return }; try await Task.sleep(for:.milliseconds(2)) }
    XCTFail("The local mock conversation did not finish")
  }
  @MainActor func testNetworkConversationAndUpdateRefusal() async throws {
    let session = ControllerSession(observeNetwork:false,automaticHeartbeat:false), socket = MaturitySocket()
    defer { session.close() }
    var received: [String] = []
    session.onFrame = { type,_ in received.append(type) }
    session.pairing = try Pairing("http://127.0.0.1:49581/#v=1&room=MATURE&token="+String(repeating:"t",count:24))
    session.socketFactory = { _,_ in socket }
    session.closed = false; session.open()
    try socket.host(["v":1,"type":"welcome","role":"player","room":"MATURE","playerId":"p1","resume":"fixture-resume","wire":1,"settings":1,"features":["input-time","motion-state","future-extension"]])
    try socket.host(["v":1,"type":"view","view":["kind":"gamepad","completeControls":true,"title":"Compatibility fixture"]])
    try await until { session.ready && received.contains("view") }
    XCTAssertEqual(session.features,Set(["input-time","motion-state"]))
    session.controls.buttons[0] = 1; session.controls.motion = ["gyro":[1,2,3],"accel":[0,0,1],"orientation":[0,0,0,1]]
    session.sendInput(force:true)
    session.event("controller-mode",["mode":"remote","hand":"right"])
    let before = received.count
    socket.incoming.append(contentsOf:["{","null","[]","{\"v\":true,\"type\":\"view\"}","{\"v\":2,\"type\":\"view\"}"])
    try socket.host(["v":1,"type":"future-extension","value":true])
    try await until { received.contains("future-extension") }
    XCTAssertEqual(received.count,before+1); XCTAssertTrue(session.ready)
    session.showIssue(.make("V3"))
    session.controls.buttons[0] = 1; session.sendInput(force:true)
    XCTAssertTrue(session.controls.buttons.allSatisfy { $0 == 0 },"An unsupported controller cannot keep held input alive")
    let eventCount = socket.frames.count
    session.event("remote-center",["t":ProcessInfo.processInfo.systemUptime*1000])
    XCTAssertEqual(socket.frames.count,eventCount,"Unsupported motion cannot leak a gesture into the previous game")
    session.showIssue(nil)
    session.controls.buttons[1] = 1; session.sendInput(force:true)
    XCTAssertEqual(session.pacer.snapshot.buttons[1],1,"A supported controller can resume ordinary input")
    try socket.host(["v":1,"type":"update-required","minimum":"2.0.0","game":"Compatibility fixture"])
    try socket.host(["v":1,"type":"error","code":"app_update_required","message":"https://untrusted.invalid"])
    try await until { !session.ready }
    XCTAssertEqual(session.issue?.code,"V1")
    XCTAssertTrue(session.issue?.text.contains("Update Controller+") == true)
    XCTAssertTrue(session.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertFalse(session.issue?.text.contains("untrusted") == true)
    let hello = socket.frames.compactMap { $0["json"] as? [String:Any] }.first { $0["type"] as? String == "hello" }
    XCTAssertNotNil(hello)
    let artifact: [String:Any] = ["schema":1,"kind":"ios","version":AppVersion.current,"frames":socket.frames,
      "observations":["updateCode":session.issue?.code ?? "","readyAfterRefusal":session.ready,"received":received]]
    let file = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("compatibility-recording.json")
    try JSONSerialization.data(withJSONObject:artifact,options:[.prettyPrinted,.sortedKeys]).write(to:file)
  }
}
