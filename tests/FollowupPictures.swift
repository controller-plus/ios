import UIKit
import XCTest
@testable import ControllerPlus

/// Pictures for the report, written only when FOLLOWUPS_PICTURES names a folder.
final class FollowupPictures: XCTestCase {
  private var folder: URL? { ProcessInfo.processInfo.environment["FOLLOWUPS_PICTURES"].map { URL(fileURLWithPath: $0) } }
  private func save(_ image: UIImage, _ name: String) throws {
    guard let folder else { return }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent(name + ".png"))
  }
  @MainActor func testIconSheet() throws {
    guard folder != nil else { throw XCTSkip("FOLLOWUPS_PICTURES is not set") }
    let icons = DeckIconsTests.older + DeckIconsTests.newer
    for (theme, colorFilled, colorGlass) in [(PadTheme.named("classic"), "#3b82f6", "#22b46b"), (PadTheme.named("neon"), "#ef4444", "#eab308")] {
      let size: CGFloat = 96, gap: CGFloat = 10, columns = 9, rows = Int(ceil(Double(icons.count) / Double(columns)))
      let sheet = CGSize(width: CGFloat(columns) * (size + gap) * 2 + gap * 3, height: CGFloat(rows) * (size + gap + 14) + gap)
      let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
      let image = UIGraphicsImageRenderer(size: sheet, format: format).image { c in
        UIColor.hex("#2b2b30").setFill(); c.fill(CGRect(origin: .zero, size: sheet))
        for (i, icon) in icons.enumerated() {
          for (half, fill) in [(0, true), (1, false)] {
            let x = gap + CGFloat(half) * (CGFloat(columns) * (size + gap) + gap) + CGFloat(i % columns) * (size + gap)
            let y = gap + CGFloat(i / columns) * (size + gap + 14)
            var key = SurfaceKey(id: icon, label: ""); key.icon = icon; key.color = fill ? colorFilled : colorGlass; key.fill = fill
            SurfacePaint.key(c.cgContext, key, CGRect(x: x, y: y, width: size, height: size), theme, shape: "screen")
            (icon as NSString).draw(at: CGPoint(x: x + 2, y: y + size + 1), withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.white])
          }
        }
      }
      try save(image, "icons-sheet-" + theme.id)
    }
  }
  /// The Remote's motion glass on a chosen screen (Amber) beside the default glass.
  @MainActor func testMotionGlassOnAChosenScreen() throws {
    guard folder != nil else { throw XCTSkip("FOLLOWUPS_PICTURES is not set") }
    let q = [0.18, 0.32, 0.05, 0.93], n = sqrt(q.reduce(0) { $0 + $1 * $1 })
    for (name, back, ink, custom) in [("default", "#b8c6a2", "#203323", false), ("amber", "#241600", "#ffd36a", true), ("paper", "#ffffff", "#171717", true)] {
      let glass = RemoteMotionGlass(frame: CGRect(x: 0, y: 0, width: 370, height: 260))
      glass.usesCustomGlass = custom
      glass.glassStyle = LCDScreen.Style(back: .hex(back), ink: .hex(ink), glow: false)
      glass.sample(RemoteMotion.Output(pointer: [0, 0], motion: ["orientation": q.map { $0 / n }, "gyro": [0, 0, 0], "accel": [0, 0, 0]], events: [], t: 0))
      let format = UIGraphicsImageRendererFormat(); format.scale = 3
      try save(UIGraphicsImageRenderer(size: glass.bounds.size, format: format).image { _ in glass.draw(glass.bounds) }, "motion-glass-" + name)
    }
  }
  /// The upright Remote's settings console, with its Get Pro key, on a small and a large phone.
  @MainActor func testUprightSettingsConsole() throws {
    guard folder != nil else { throw XCTSkip("FOLLOWUPS_PICTURES is not set") }
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    ControllerMode.saved = .remote
    for (name, size) in [("small", CGSize(width: 375, height: 667)), ("large", CGSize(width: 440, height: 956))] {
      let pad = ControllerPad(frame: CGRect(origin: .zero, size: size)); pad.console = true
      let rows = ["Mode","Motion","Hand","Buttons","Stick","Labels","Finish","Effects","Pixel FX","Button sound"].map { LCDMenu.Row(title: $0, value: { "ON" }, help: "Gamepad, wheel, flight stick or one-handed motion remote.") { _ in } }
      pad.screen.menu = LCDMenu(title: "Settings", rows: rows, footer: "< > change · B close") {}
      pad.setNeedsLayout(); pad.layoutIfNeeded()
      func display(_ layer: CALayer) { layer.setNeedsDisplay(); layer.displayIfNeeded(); layer.sublayers?.forEach(display) }
      display(pad.layer)
      let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
      try save(UIGraphicsImageRenderer(size: size, format: format).image { c in UIColor.black.setFill(); c.fill(CGRect(origin: .zero, size: size)); pad.layer.render(in: c.cgContext) }, "remote-settings-console-" + name)
    }
  }
  @MainActor func testDeckOnPhones() throws {
    guard folder != nil else { throw XCTSkip("FOLLOWUPS_PICTURES is not set") }
    let url = try XCTUnwrap(Bundle.main.url(forResource: "surface-demos", withExtension: "json"))
    let demos = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    for name in ["deck-everyday", "deck-shortcuts", "deck-zoom", "deck"] {
      let surface = try XCTUnwrap(((demos[name] as? [String: Any])?["view"] as? [String: Any])?["surface"] as? [String: Any])
      for (label, size) in [("iphone17pro", CGSize(width: 874, height: 402)), ("duo-inner", CGSize(width: 951, height: 669))] {
        let view = GameSurfaceView(frame: CGRect(origin: .zero, size: size)); defer { view.stop() }
        view.theme = PadTheme.named("classic")
        XCTAssertTrue(view.show(surface)); view.layoutIfNeeded()
        func display(_ layer: CALayer) { layer.setNeedsDisplay(); layer.displayIfNeeded(); layer.sublayers?.forEach(display) }
        display(view.layer)
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { view.layer.render(in: $0.cgContext) }
        try save(image, "\(name)-\(label)")
      }
    }
  }
  /// The gamepad's body in every layout, in Classic, Graphite and Crystal, on an iPhone in
  /// landscape (with its safe area), on two iPads and on the opened Duo: the gentle curves between
  /// the grips, and a real pad's proportions on the squarer screens (Kaan, 11 November 2026).
  @MainActor func testBodyShapePictures() throws {
    guard let folder else { throw XCTSkip("FOLLOWUPS_PICTURES is not set") }
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    let screens: [(String, CGSize, UIEdgeInsets, CGFloat, [String])] = [
      ("iphone-852x393", CGSize(width: 852, height: 393), UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59), 2, ["classic", "graphite", "crystal"]),
      ("ipad13-1376x1032", CGSize(width: 1376, height: 1032), UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), 1, ["classic", "graphite", "crystal"]),
      ("ipad11-1210x834", CGSize(width: 1210, height: 834), UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), 1, ["classic", "graphite", "crystal"]),
      ("duo-inner-951x669", CGSize(width: 951, height: 669), UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 0), 1, ["graphite"])]
    let layouts = ["classic", "two-sticks", "two-sticks-stacked", "two-sticks-no-triggers", "one-stick", "two-buttons", "compact-dpad", "compact-stick"]
    for (screen, size, insets, scale, finishes) in screens {
      try FileManager.default.createDirectory(at: folder.appendingPathComponent("body-shape/" + screen), withIntermediateDirectories: true)
      for layout in layouts { for finish in finishes { try autoreleasepool {
        let window = UIWindow(frame: CGRect(origin: .zero, size: size)), host = UIViewController()
        host.additionalSafeAreaInsets = insets; window.rootViewController = host; window.isHidden = false
        defer { window.isHidden = true }
        host.view.frame = window.bounds; host.view.layoutIfNeeded()
        PadLayout.Triggers.saved = layout == "two-sticks-stacked" ? .stacked : layout == "two-sticks-no-triggers" ? .off : .inner
        let p = ControllerPad(frame: host.view.bounds); host.view.addSubview(p)
        p.look = .matched(finish)
        p.completeControls = layout.hasPrefix("two-sticks"); p.twoButtons = layout == "two-buttons"; p.analog = layout == "one-stick"
        if layout == "compact-dpad" { p.compact = CompactPad(move: "dpad", labels: ["face.south": "A", "face.east": "B"], start: true) }
        if layout == "compact-stick" { p.compact = CompactPad(move: "stick", labels: ["face.south": "JUMP"], start: true) }
        p.animation = false; p.refreshLayout(); p.setNeedsLayout(); p.layoutIfNeeded()
        XCTAssertEqual(p.safeAreaInsets, insets, "\(screen): the pad sees the screen's safe area")
        func display(_ layer: CALayer) { layer.setNeedsDisplay(); layer.displayIfNeeded(); layer.sublayers?.forEach(display) }
        display(p.layer)
        let format = UIGraphicsImageRendererFormat(); format.scale = scale; format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { c in
          UIColor.black.setFill(); c.fill(CGRect(origin: .zero, size: size)); p.layer.render(in: c.cgContext)
        }
        try save(image, "body-shape/\(screen)/\(layout)-\(finish)")
      } } }
    }
  }
}
