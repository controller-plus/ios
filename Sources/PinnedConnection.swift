import CryptoKit
import Foundation
import Security

// The user obtains this fingerprint from the computer's QR, not from an untrusted network response.
final class PinnedConnection: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
  let fingerprint: String?
  let keyPin: String?
  let opened: (@Sendable (URLSessionWebSocketTask) -> Void)?
  private let mismatch: @Sendable () -> Void
  private let lock = NSLock()
  private var changed = false, turnedDown = false
  private var verifiedPin: String?
  private var observedPin: String?
  var observedKeyPin: String? { lock.lock(); defer { lock.unlock() }; return observedPin }
  var authenticatedKeyPin: String? { lock.lock(); defer { lock.unlock() }; return verifiedPin }
  var identityChanged: Bool { lock.lock(); defer { lock.unlock() }; return changed }
  /// The computer's own certificate, but its dates or address did not pass: this phone turned it down.
  var refused: Bool { lock.lock(); defer { lock.unlock() }; return turnedDown }
  init(fingerprint: String?, keyPin: String? = nil,
    opened: (@Sendable (URLSessionWebSocketTask) -> Void)? = nil,
    mismatch: @escaping @Sendable () -> Void = {}) {
    self.fingerprint = fingerprint; self.keyPin = keyPin; self.opened = opened
    self.mismatch = mismatch
  }
  func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
    opened?(webSocketTask)
  }
  func urlSession(
    _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
      fingerprint != nil || keyPin != nil, let trust = challenge.protectionSpace.serverTrust,
      let certificates = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
      let leaf = certificates.first
    else {
      completionHandler(.performDefaultHandling, nil)
      return
    }
    let actual = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map {
      String(format: "%02x", $0)
    }.joined()
    let observed = Self.publicKeyPin(leaf)
    lock.lock(); observedPin = observed; lock.unlock()
    guard actual == fingerprint || (keyPin != nil && observed == keyPin) else {
      lock.lock(); changed = true; lock.unlock()
      mismatch()
      completionHandler(.cancelAuthenticationChallenge, nil)
      return
    }
    // The leaf or SPKI pin authenticates the key; SSL policy still checks host and dates.
    SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, challenge.protectionSpace.host as CFString))
    SecTrustSetAnchorCertificates(trust, [leaf] as CFArray)
    SecTrustSetAnchorCertificatesOnly(trust, true)
    guard SecTrustEvaluateWithError(trust, nil) else {
      lock.lock(); turnedDown = true; lock.unlock()
      completionHandler(.cancelAuthenticationChallenge, nil)
      return
    }
    lock.lock(); verifiedPin = Self.publicKeyPin(leaf); lock.unlock()
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
  static func publicKeyPin(_ certificate: SecCertificate) -> String? {
    let bytes = [UInt8](SecCertificateCopyData(certificate) as Data)
    // Certificate -> TBSCertificate -> optional version, serial, signature, issuer,
    // validity, subject, SubjectPublicKeyInfo. Every read is bounded by its parent.
    func item(_ offset: inout Int, end: Int) -> (tag: UInt8, whole: Range<Int>, body: Range<Int>)? {
      let start = offset
      guard offset + 2 <= end else { return nil }
      let tag = bytes[offset]; offset += 1
      var length = Int(bytes[offset]); offset += 1
      if length & 0x80 != 0 {
        let count = length & 0x7f
        guard count > 0, count <= 4, offset + count <= end else { return nil }
        length = 0
        for _ in 0..<count { length = (length << 8) | Int(bytes[offset]); offset += 1 }
      }
      guard length <= end - offset else { return nil }
      let body = offset..<(offset + length); offset += length
      return (tag, start..<offset, body)
    }
    var cursor = 0
    guard let root = item(&cursor, end: bytes.count), root.tag == 0x30 else { return nil }
    cursor = root.body.lowerBound
    guard let tbs = item(&cursor, end: root.body.upperBound), tbs.tag == 0x30 else { return nil }
    cursor = tbs.body.lowerBound
    if cursor < tbs.body.upperBound && bytes[cursor] == 0xa0 {
      guard item(&cursor, end: tbs.body.upperBound) != nil else { return nil }
    }
    for _ in 0..<5 { guard item(&cursor, end: tbs.body.upperBound) != nil else { return nil } }
    guard let spki = item(&cursor, end: tbs.body.upperBound), spki.tag == 0x30 else { return nil }
    return Data(SHA256.hash(data: Data(bytes[spki.whole]))).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }

}
