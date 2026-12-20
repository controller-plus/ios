import Foundation

/// Where the scanner's parts go, in points. Every phone keeps the layout it has always had; a
/// bigger screen (an iPad, an opened iPhone Duo) gets the phone's layout scaled up by one factor,
/// so its words and keys read as they do on a phone instead of sitting small in a black screen.
///
/// The factor (`scale`) is the screen's shorter side over the largest iPhone's (440 points, a Pro
/// Max on its side), held to its longer side over a small phone's (640 points), so the scaled
/// layout always has at least a phone's room across; from 1 to `largest`. It depends on the screen
/// alone, so turning an iPad round never resizes anything. The layout is made for the screen that
/// many times smaller, exactly as on a phone, and every frame is then scaled up; each part scales
/// its own type, corners and lines by the same factor. On a bigger screen the camera window and the
/// NO COMPUTER YET? module are also centred together: side by side on a wide screen (a phone centres
/// the window and gives the module what is left, which at 4:3 would be a sliver), one over the
/// other between the instructions and the bottom keys on a tall one.
///
/// Pure geometry (CoreGraphics only), so `tests/run-geometry-macos.py` checks it without a simulator.
struct ScannerLayout: Equatable {
  struct Insets: Equatable {
    var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0
  }
  /// The largest iPhone's shorter side and a small phone's longer side, in points.
  static let phoneShort: CGFloat = 440, phoneLong: CGFloat = 640
  /// Large enough to read across a desk, small enough never to look like a toy.
  static let largest: CGFloat = 2
  static func scale(for size: CGSize) -> CGFloat {
    let short = min(size.width, size.height), long = max(size.width, size.height)
    return min(largest, max(1, min(short / phoneShort, long / phoneLong)))
  }

  let scale: CGFloat
  /// The camera window: the hole in the shade, the brackets' square.
  let window: CGRect
  /// The instructions strip at the top, the close key, the bottom keys (ENTER CODE, REPORT A
  /// PROBLEM), OPEN SETTINGS on the window and a camera notice over it.
  let screen: CGRect, close: CGRect, code: CGRect, report: CGRect, settings: CGRect, issue: CGRect
  /// NO COMPUTER YET? (its LCD) and its WEBSITE / APP and SHARE keys, laid out even while hidden.
  let desktopLine: CGRect, website: CGRect, share: CGRect

  /// `desktop`: the module shows (no computer saved). `settingsShown`: OPEN SETTINGS shows (the
  /// camera is off), which lifts the camera notice.
  init(size: CGSize, safe insets: Insets, desktop: Bool, settingsShown: Bool) {
    let k = Self.scale(for: size), big = k > 1
    // The phone's room: the screen and its safe area, k times smaller (the screen itself on a phone).
    let b = CGRect(x: 0, y: 0, width: size.width / k, height: size.height / k)
    let safe = Insets(top: insets.top / k, left: insets.left / k, bottom: insets.bottom / k, right: insets.right / k)
    let side = min(b.height - safe.top - safe.bottom - 170, b.width * 0.5, 320)
    var win = CGRect(x: b.midX - side / 2, y: (b.height - side) / 2, width: side, height: side)
    let top = max(safe.top, 12) + 4
    let screenWidth = min(480, b.width - safe.left - safe.right - 100)
    var screen = CGRect(x: b.midX - screenWidth / 2 + 22, y: top, width: screenWidth, height: 58)
    let close = CGRect(x: max(safe.left, 16) + 4, y: top - 4, width: 54, height: 46)
    // An upright screen's strip can reach the close key on a phone; a bigger one keeps it clear.
    if big && screen.minX < close.maxX + 8 {
      screen = CGRect(x: close.maxX + 8, y: screen.minY, width: screen.maxX - close.maxX - 8, height: screen.height)
    }
    let bottom = b.height - max(safe.bottom, 12) - 48
    // The room between the side margins, and its middle: the screen's own wherever the safe area is
    // even (every iPhone); a camera housing on one side only (a closed iPhone Duo) moves it over.
    let start = max(safe.left, 16) + 16, end = b.width - max(safe.right, 16) - 16
    let mid = safe.left == safe.right ? b.midX : (start + end) / 2
    let keyWidth = min(300, (b.width - safe.left - safe.right - 44) / 2)
    let code = CGRect(x: mid - keyWidth - 6, y: bottom, width: keyWidth, height: 44)
    let report = CGRect(x: mid + 6, y: bottom, width: keyWidth, height: 44)
    // The module: its LCD, then WEBSITE / APP with the smaller SHARE beside it.
    var line: CGRect, keysY: CGFloat
    if b.width > b.height {
      var left = win.maxX + 24, width = min(300, b.width - max(safe.right, 16) - 16 - left)
      if big && desktop {
        // The window and the module, centred together between the margins.
        width = min(300, end - start - side - 24)
        let group = side + 24 + width
        win.origin.x = start + (end - start - group) / 2
        left = win.maxX + 24
      }
      line = CGRect(x: left, y: win.midY - 62, width: width, height: 68)
      keysY = win.midY + 14
    } else {
      let width = min(360, b.width - max(safe.left, 16) - max(safe.right, 16))
      if big {
        // The window and the module, centred together between the strip and the bottom keys,
        // with even room above, between and below.
        let module: CGFloat = desktop ? 126 : 0, room = bottom - screen.maxY
        let gap = max(12, (room - side - module) / (desktop ? 3 : 2))
        win.origin.y = screen.maxY + gap
        line = CGRect(x: b.midX - width / 2, y: win.maxY + gap, width: width, height: 68)
      } else {
        line = CGRect(x: b.midX - width / 2, y: win.maxY + (bottom - win.maxY - 130) / 2, width: width, height: 68)
      }
      keysY = line.minY + 78
    }
    let shareWidth = min(96, line.width * 0.34)
    let website = CGRect(x: line.minX, y: keysY, width: line.width - shareWidth - 8, height: 48)
    let share = CGRect(x: line.minX + line.width - shareWidth, y: keysY, width: shareWidth, height: 48)
    let settingsWidth = min(200, win.width - 28)
    let settings = CGRect(x: win.midX - settingsWidth / 2, y: win.midY + 14, width: settingsWidth, height: 44)
    var issue = CGRect(x: b.midX - min(480, b.width - 80) / 2, y: win.midY - (settingsShown ? 58 : 30), width: min(480, b.width - 80), height: 60)
    // A camera notice keeps to the left of the module.
    if b.width > b.height && desktop {
      issue = CGRect(x: start, y: issue.minY, width: min(480, line.minX - 12 - start), height: issue.height)
    }
    func up(_ r: CGRect) -> CGRect { CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k) }
    scale = k
    window = up(win); self.screen = up(screen); self.close = up(close); self.code = up(code); self.report = up(report)
    self.settings = up(settings); self.issue = up(issue)
    desktopLine = up(line); self.website = up(website); self.share = up(share)
  }
}
