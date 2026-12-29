import Foundation

/// The short code a computer shows under its QR. Typed on the phone, it is looked up at
/// controller.plus, which answers with that computer's current join link: the same link its QR
/// carries. The link is then used exactly as a scanned QR code with that link.
enum JoinCode {
  /// No 0/O, no 1/I/L, and no S or Z (the LCD pixel font draws them like 5 and 2): the computer
  /// never shows a character that reads as another.
  static let alphabet = "ABCDEFGHJKMNPQRTUVWXY23456789"
  static let length = 6
  static let defaultOrigin = "https://controller.plus"
  /// controller.plus. Debug builds' UI tests may point it at a loopback stub (--join-code-origin).
  static var origin = defaultOrigin
  /// The whole lookup, connecting included, gives up after this long.
  static let timeout: TimeInterval = 5

  /// What a typed code is made of, for Usage data about codes that were not found.
  static func shape(of code: String) -> String {
    code.allSatisfy(\.isNumber) ? "digits" : code.allSatisfy(\.isLetter) ? "letters" : "mixed"
  }
  /// Capitals; spaces, dashes and anything else that is not a plain letter or digit are dropped.
  /// A typed S counts as 5 and a typed Z as 2, the characters the code really shows.
  static func normalized(_ raw: String) -> String {
    var out = ""
    for scalar in raw.unicodeScalars {
      switch scalar.value {
      case 0x30...0x39: out.unicodeScalars.append(scalar)
      case 0x41...0x5A, 0x61...0x7A:
        let letter = String(scalar).uppercased()
        out += letter == "S" ? "5" : letter == "Z" ? "2" : letter
      default: continue
      }
    }
    return out
  }
  /// Six characters, all from the code alphabet. Anything else cannot be a computer's code.
  static func isValid(_ code: String) -> Bool {
    code.count == length && code.allSatisfy { alphabet.contains($0) }
  }
  static func endpoint(_ code: String, origin: String = origin) -> URL? {
    guard isValid(code), var c = URLComponents(string: origin), let scheme = c.scheme, ["https", "http"].contains(scheme), c.host != nil
    else { return nil }
    c.path = "/api/join-codes/" + code
    c.query = nil
    c.fragment = nil
    return c.url
  }

  enum Outcome: Equatable {
    case found(String)
    /// Not found or expired (the server never says which).
    case notFound
    case limited
    /// The phone could not reach controller.plus in time.
    case offline
    /// controller.plus answered with something this phone cannot use.
    case unavailable
    /// BACK was pressed while asking.
    case cancelled
  }
  /// What controller.plus's answer means: 200 {"link"}, 404 or 429; a failed request is offline.
  static func outcome(status: Int?, data: Data?, error: Error?) -> Outcome {
    if let error {
      if error is CancellationError || (error as? URLError)?.code == .cancelled { return .cancelled }
      return .offline
    }
    switch status {
    case 200:
      guard let data, let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let link = body["link"] as? String, !link.isEmpty, link.utf16.count <= 4096
      else { return .unavailable }
      return .found(link)
    case 400, 404, 410: return .notFound
    case 429: return .limited
    default: return .unavailable
    }
  }

  private static let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = timeout
    c.timeoutIntervalForResource = timeout
    c.waitsForConnectivity = false
    c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    c.urlCache = nil
    c.httpCookieStorage = nil
    c.httpShouldSetCookies = false
    return URLSession(configuration: c)
  }()
  /// GET <origin>/api/join-codes/<CODE>. Never written to the log, the journal or usage data.
  static func lookup(_ code: String) async -> Outcome {
    guard let url = endpoint(code) else { return .notFound }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    do {
      let (data, response) = try await session.data(for: request)
      return outcome(status: (response as? HTTPURLResponse)?.statusCode, data: data, error: nil)
    } catch {
      return outcome(status: nil, data: nil, error: error)
    }
  }

  /// Usage data: `join_code` with ok, miss or limited. Never the code.
  @MainActor static var track: (String, [String: Any]) -> Void = { Analytics.shared.track($0, $1) }

  /// The LCD's words, as the owner's contract gives them.
  enum Message {
    static var prompt: String { Newcomer.here ? Newcomer.type.shownUppercased : tr("TYPE THE CODE UNDER THE QR") }
    static var checking: String { tr("CHECKING THE CODE…") }
    static var notFound: String { Newcomer.here ? Newcomer.notFound.shownUppercased : tr("CODE NOT FOUND. CHECK IT ON YOUR COMPUTER.") }
    static var limited: String { tr("TOO MANY TRIES. WAIT A MINUTE.") }
    static var offline: String { tr("NO INTERNET. SCAN THE QR INSTEAD.") }
    static var unavailable: String { tr("CAN'T CHECK THE CODE RIGHT NOW. SCAN THE QR INSTEAD.") }
    static func joining(_ name: String?) -> String {
      guard let name, !name.isEmpty else { return tr("COMPUTER FOUND. JOINING…") }
      // The computer's name in capitals by the name rule: MINI PC, never MİNİ PC.
      return tr("JOINING {0}…", L10n.nameCapitals(name))
    }
  }
  /// The name a join link gives itself, if any (games may name themselves; a computer's
  /// controller.plus link carries its name).
  static func name(in link: String) -> String? { JoinLink.name(in: link, limit: 32) }
}
