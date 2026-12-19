import XCTest
@testable import ControllerPlus

/// The desktop's button deck (and any game) can send every icon in the SDK's list. The 18
/// `surface-icons-2` pictures go only to phones that announce the feature; this phone does, so
/// it must draw each of them, and every older one, as a picture: never a blank or a letter.
final class DeckIconsTests: XCTestCase {
  /// The SDK's `ICONS` (runtime/sdk/src/surface.mjs) before `surface-icons-2`.
  static let older = ["undo","clear","check","cross","back","next","play","pause","up","down","left","right","star","heart","eye","lock","bell","mic","mic-off","speaker","speaker-off","volume-up","volume-down","plus","minus","skip-next","skip-prev","refresh","gamepad","tab","home","camera","chat","dot","keyboard","trackpad"]
  /// `SURFACE_ICONS_2`, in the SDK's order.
  static let newer = ["search","screenshot","copy","paste","cut","save","folder","windows","desktop","code","slides","hand","share","call-end","globe","settings","trash","music"]
  /// Pairs the SDK painter itself draws alike (one picture, two names).
  static let aliases: Set<Set<String>> = [["clear","cross"],["back","left"],["next","right"]]

  @MainActor func testThePhoneAnnouncesTheNewIconsAndKeepsThemOnKeys() throws {
    XCTAssertTrue(ControllerSession.supportedFeatures.contains("surface-icons-2"))
    XCTAssertEqual(Set(Self.newer), SurfacePaint.iconsTwo)
    let all = Self.older + Self.newer + ["not-an-icon"]
    let raw: [String: Any] = ["v": 1, "id": "deck/home/home", "root": ["type": "keys", "shape": "screen",
      "keys": all.enumerated().map { i, icon in ["id": "k\(i)", "label": icon, "icon": icon, "color": "#3b82f6", "fill": true, "event": "deck-key"] }]]
    // Keys arrive 32 at a time at most; check them in pages.
    var kept: [String?] = []
    for start in stride(from: 0, to: all.count, by: 32) {
      var page = raw, root = raw["root"] as! [String: Any]
      root["keys"] = Array((root["keys"] as! [[String: Any]])[start..<min(all.count, start + 32)])
      page["root"] = root
      kept += try XCTUnwrap(SurfaceModel.normalize(page)).root.keys.map(\.icon)
    }
    XCTAssertEqual(kept, Self.older + Self.newer + [nil], "every SDK icon survives; an unknown one is dropped so the name fills the key")
  }

  /// The ink a key's picture adds: the key with its icon against the same key without one.
  private func ink(_ icon: String?, fill: Bool, color: String, theme: PadTheme, size: Int = 96) -> [UInt8] {
    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { c in
      UIColor.black.setFill(); c.fill(rect)
      var key = SurfaceKey(id: "k", label: ""); key.icon = icon; key.color = color; key.fill = fill
      SurfacePaint.key(c.cgContext, key, rect, theme, shape: "screen")
    }
    var bytes = [UInt8](repeating: 0, count: size * size * 4)
    let space = CGColorSpaceCreateDeviceRGB()
    bytes.withUnsafeMutableBytes { buffer in
      let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      context.draw(image.cgImage!, in: rect)
    }
    return bytes
  }
  private struct Picture { var mask: [Bool], count: Int, outside: Int }
  private func picture(_ icon: String, fill: Bool, color: String, theme: PadTheme, blank: [UInt8]) -> Picture {
    let size = 96, data = ink(icon, fill: fill, color: color, theme: theme)
    // The glass sits 7.5% inside the key (at least 5 points); the picture must stay on it.
    let inset = Int(ceil(max(5, CGFloat(size) * 0.075))), lo = inset, hi = size - inset
    var mask = [Bool](repeating: false, count: size * size), count = 0, outside = 0
    for y in 0..<size { for x in 0..<size {
      let i = (y * size + x) * 4
      let d = abs(Int(data[i]) - Int(blank[i])) + abs(Int(data[i + 1]) - Int(blank[i + 1])) + abs(Int(data[i + 2]) - Int(blank[i + 2]))
      if d > 60 { mask[y * size + x] = true; count += 1; if x < lo || x >= hi || y < lo || y >= hi { outside += 1 } }
    } }
    return Picture(mask: mask, count: count, outside: outside)
  }

  /// Every icon, filled keycap and dark glass, in every finish: a real picture inside the glass.
  /// The 18 new pictures differ from each other and from every older picture (checked on the
  /// Classic finish, in all three key styles).
  func testEveryIconIsItsOwnPictureInsideTheGlassInEveryFinish() {
    let all = Self.older + Self.newer
    var failures: [String] = []
    for theme in PadTheme.all {
      for (fill, color) in [(true, "#3b82f6"), (false, "#3b82f6"), (true, "#e9edf5")] {
        let blank = ink(nil, fill: fill, color: color, theme: theme)
        var drawn: [String: Picture] = [:]
        for icon in all {
          let p = picture(icon, fill: fill, color: color, theme: theme, blank: blank)
          drawn[icon] = p
          if p.count < 50 { failures.append("\(theme.id) \(fill ? "filled" : "glass") \(color) \(icon): no picture (\(p.count) px)") }
          if p.outside > 0 { failures.append("\(theme.id) \(fill ? "filled" : "glass") \(color) \(icon): \(p.outside) px outside the glass") }
        }
        // Distinct: a new icon must differ from every other icon by a real part of its picture.
        // The shapes do not depend on the finish (only the ink does), so one finish shows it.
        guard theme.id == "classic" else { continue }
        for icon in Self.newer {
          guard let a = drawn[icon] else { continue }
          for other in all where other != icon {
            guard let b = drawn[other], !Self.aliases.contains([icon, other]) else { continue }
            let differing = zip(a.mask, b.mask).filter { $0 != $1 }.count
            if differing < max(40, min(a.count, b.count) / 5) { failures.append("\(theme.id) \(fill ? "filled" : "glass") \(color): \(icon) looks like \(other) (\(differing) px differ)") }
          }
        }
      }
    }
    XCTAssertEqual(failures, [], failures.prefix(20).joined(separator: "\n"))
  }

  /// The same pictures on the deck's other key shapes (paddles, tiles, round keys) are drawn too.
  func testTheNewIconsDrawOnEveryKeyShape() {
    let theme = PadTheme.named("classic")
    for shape in ["round", "square", "tile", "paddle"] {
      let blank = shapeInk(nil, shape: shape, theme: theme)
      for icon in Self.newer {
        let data = shapeInk(icon, shape: shape, theme: theme)
        let changed = stride(from: 0, to: data.count, by: 4).filter { i in abs(Int(data[i]) - Int(blank[i])) + abs(Int(data[i + 1]) - Int(blank[i + 1])) + abs(Int(data[i + 2]) - Int(blank[i + 2])) > 60 }.count
        XCTAssertGreaterThan(changed, 40, "\(icon) on a \(shape) key")
      }
    }
  }
  private func shapeInk(_ icon: String?, shape: String, theme: PadTheme) -> [UInt8] {
    let size = 96, format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { c in
      UIColor.black.setFill(); c.fill(rect)
      var key = SurfaceKey(id: "k", label: ""); key.icon = icon; key.color = "#6366f1"
      SurfacePaint.key(c.cgContext, key, rect.insetBy(dx: 8, dy: 8), theme, shape: shape)
    }
    var bytes = [UInt8](repeating: 0, count: size * size * 4)
    bytes.withUnsafeMutableBytes { buffer in
      let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      context.draw(image.cgImage!, in: rect)
    }
    return bytes
  }
}
