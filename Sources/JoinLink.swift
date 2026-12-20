import Foundation

/// The computer's QR code comes in two forms, and both join the same way.
///
/// - The local link every desktop has printed so far:
///   `http://<computer's address>:<port>/join#v=1&room=…&token=…&tlsPort=…&pin=…&key=…&relay=…`
/// - The controller.plus link: `https://controller.plus/j#v=1&local=<address>:<port>&room=…`.
///   The computer's address moves into `local`; every other field keeps its meaning and spelling.
///   With the app installed, the phone's camera opens it straight in the app (a universal link).
///   Without the app, controller.plus shows its join screen: the app first, the browser second.
///
/// A /j link is read as the local link it stands for, so it gets exactly the same checks, trust,
/// pairing and fallbacks: the computer's own address first, then the relay. Never more.
enum JoinLink {
  static let host = "controller.plus"
  /// Usage data for a link the phone handed to the app (`qr_scan` with via=link); tests replace it.
  @MainActor static var track: (String, [String: Any]) -> Void = { Analytics.shared.track($0, $1) }

  /// The camera uses the main domain. The website's explicit Open button uses a
  /// distinct associated subdomain so Safari can leave the current site. Map it
  /// back to the original host before deciding where to connect.
  static func invitation(_ raw: String) -> String? {
    guard raw.utf8.count < 4096, raw.filter({ $0 == "#" }).count == 1,
      let parts = URLComponents(string: raw), parts.scheme?.lowercased() == "https",
      parts.user == nil, parts.password == nil, parts.port == nil || parts.port == 443,
      let fragment = parts.percentEncodedFragment, !fragment.isEmpty else { return nil }
    let path: String
    switch (parts.host?.lowercased(), parts.percentEncodedPath) {
    case (host, "/j"), ("www.controller.plus", "/open/j"): path = "/j"
    case (host, "/g"), ("www.controller.plus", "/open/g"): path = "/g"
    default: return nil
    }
    return "https://" + host + path + "#" + fragment
  }

  /// A controller.plus /j link, whatever its fields say.
  static func isControllerPlus(_ raw: String) -> Bool { components(raw) != nil }

  /// The local link a /j link stands for: `http://<local>/join#` and the same fields. Any other
  /// link comes back as it is. Nil: a /j link with a user name or password or a second #, or
  /// without exactly one address in `local`.
  static func localForm(_ raw: String) -> String? {
    guard let url = components(raw) else { return raw }
    // The desktops' URLSearchParams escapes #; parsers disagree on what follows a second one.
    guard raw.filter({ $0 == "#" }).count == 1, url.user == nil, url.password == nil, let fields = url.percentEncodedFragment,
      let items = URLComponents(string: "?" + fields)?.queryItems
    else { return nil }
    let local = items.filter { $0.name == "local" }
    guard local.count == 1, let value = local[0].value, let address = address(value) else { return nil }
    // The fields go on exactly as written; the local link's reader ignores `local`.
    return "http://" + address + "/join#" + fields
  }

  /// `local`, one rule on every client (QR-LINK-CONTRACT section 1): an IPv4 address or a DNS host
  /// name, then `:` and a port from 1 to 65535, which is required. No IPv6, user name, path, query,
  /// escapes, spaces or other characters. Comes back as `host:port` with the host in lower case,
  /// nil when it is anything else.
  static func address(_ local: String) -> String? {
    guard local.utf8.count <= 260, let colon = local.lastIndex(of: ":") else { return nil }
    let host = local[..<colon], port = local[local.index(after: colon)...]
    guard port.range(of: #"\A[1-9][0-9]{0,4}\z"#, options: .regularExpression) != nil, let number = Int(port), number <= 65535,
      host.range(of: ipv4, options: .regularExpression) != nil || isDNSName(host)
    else { return nil }
    return host.lowercased() + ":" + port
  }

  /// The name a join link gives itself, if any: a game's name, or a computer's on its /j link.
  /// The desktops and the kit write the fields form-encoded, so a + is a space.
  static func name(in link: String, limit: Int = 32) -> String? {
    guard let fields = URLComponents(string: link)?.percentEncodedFragment,
      let items = URLComponents(string: "?" + fields.replacingOccurrences(of: "+", with: "%20"))?.queryItems,
      let raw = items.first(where: { ["name", "title"].contains($0.name) })?.value
    else { return nil }
    let clean = String(raw.unicodeScalars.filter { ![.control, .format].contains($0.properties.generalCategory) })
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return clean.isEmpty ? nil : String(clean.prefix(limit))
  }

  /// https, controller.plus (port 443 when one is given), the path exactly /j: the link's parts,
  /// else nil. /j/ and an escaped /%6A are other links.
  private static func components(_ raw: String) -> URLComponents? {
    guard raw.utf8.count < 4096, let url = URLComponents(string: raw), url.scheme?.lowercased() == "https",
      url.host?.lowercased() == host, url.port == nil || url.port == 443, url.percentEncodedPath == "/j"
    else { return nil }
    return url
  }
  /// Four decimal numbers from 0 to 255 without leading zeros (010 is refused, not read as 8 or 10).
  private static let octet = "(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])"
  private static let ipv4 = "\\A\(octet)(\\.\(octet)){3}\\z"
  /// Labels of letters, digits and inner hyphens, at most 63 characters each and 253 in all. A name
  /// whose last label is a number, decimal or 0x hex, must be a whole IPv4 address instead: URL
  /// parsers and resolvers read 1.2.3, 999.1.1.1 and 0x7f000001 as other addresses.
  private static func isDNSName(_ host: Substring) -> Bool {
    guard (1...253).contains(host.utf8.count) else { return false }
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard let last = labels.last,
      labels.allSatisfy({ $0.range(of: #"\A[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\z"#, options: .regularExpression) != nil })
    else { return false }
    return !last.allSatisfy({ ("0"..."9").contains($0) }) && last.range(of: #"\A0[xX][0-9A-Fa-f]*\z"#, options: .regularExpression) == nil
  }
}
