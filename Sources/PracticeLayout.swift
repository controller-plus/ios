import UIKit

/// The bezel follows the integer zoom. Rounding the rectangle to points would unevenly stretch
/// pixel columns on 2x and 3x screens.
struct PracticeDisplay {
  let glass: CGRect, bezel: CGRect
  init(center: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat, density: CGFloat,
       side: CGFloat, end: CGFloat, remote: Bool = false, offset: CGFloat = 0) {
    let w = CGFloat(remote ? PK_TALL_W : PK_W), h = CGFloat(remote ? PK_TALL_H : PK_H)
    let z = max(1, floor(min(width * density / w, height * density / h)))
    glass = CGRect(x: (center * density - w * z / 2).rounded() / density,
                   y: ((top + end + offset) * density).rounded() / density - offset,
                   width: w * z / density, height: h * z / density)
    bezel = glass.insetBy(dx: -side, dy: -end)
  }
}

extension PadLayout {
  static func practice(screen: ScreenFit, dpr: CGFloat, sticks: Bool, acceptEast: Bool) -> PadLayout {
    var pad = PadLayout.console(screen: screen, game: true)
    let b = pad.bounds, x = b.midX, y = b.minY + b.height * 0.55
    let display = PracticeDisplay(center: x, top: b.minY + 12, width: b.width - 456, height: b.height - 172,
      density: screen.scale * dpr, side: 14, end: 11, offset: screen.offset / screen.scale)
    let row = display.bezel.maxY + 34
    pad.kind = .practice
    pad.gameConsole = false
    pad.lcd = display.bezel
    pad.select = CGPoint(x: x - 70, y: row)
    pad.menu = CGPoint(x: x, y: row)
    pad.start = CGPoint(x: x + 70, y: row)
    pad.brand = CGPoint(x: x, y: min(row + 82, (row + 40 + b.maxY) / 2))
    pad.dpad = CGPoint(x: b.minX + 114, y: y)
    pad.dpadArm = 74; pad.dpadRecess = 98
    // The room beside the picture is narrow and tall. So the four keys stand in a tall diamond, its
    // sides at 62 degrees instead of 45, and there is room for a thumb between any two (Kaan,
    // 31 December 2026). Their dish is an oval, as wide as the D-pad's well and as far from the edge.
    pad.face = CGPoint(x: b.maxX - 114, y: y)
    pad.faceSpread = 50; pad.faceRise = 96; pad.faceRadius = sticks ? 27 : 38; pad.faceDish = 98
    pad.twoButtons = sticks
    if sticks {
      pad.leftStick = pad.dpad; pad.rightStick = pad.face
      pad.stickWell = 96; pad.stickCap = 58
      pad.twoButtonOffsets = CGSize(width: acceptEast ? 42 : -42, height: 140)
    }
    return pad
  }

  var glass: CGRect { kind == .practice ? lcd.insetBy(dx: 14, dy: 11) : lcd.insetBy(dx: 12, dy: 12) }
}

/// Both cockpits leave the pedals at the edge. Only the spare space beside them belongs to a game.
struct PracticeSurfaceLayout {
  let display: PracticeDisplay
  let pods: [CGRect], keys: [[BigKey]]
  let menu: CGPoint, center: CGPoint, start: CGPoint, close: CGPoint
  let wheelRadius: CGFloat, hub: CGPoint, plate: CGRect

  init(bounds b: CGRect, density: CGFloat, cockpit: Cockpit, flight: Bool) {
    let panel = PracticeDisplay(center: b.midX, top: b.minY + 2, width: b.width - 484,
      height: min(290, b.height * 0.62), density: density, side: 12, end: 12)
    display = panel
    let pod = min(250, (b.width - panel.bezel.width - 16) / 2)
    let gap = b.width - pod * 2, bottom = panel.bezel.maxY
    pods = [b.minX, b.maxX - pod].map { CGRect(x: $0, y: b.minY, width: pod, height: b.height) }
    let y = b.minY + 38
    menu = CGPoint(x: b.minX + pod * 0.28, y: y)
    center = CGPoint(x: b.minX + pod * 0.72, y: y)
    start = CGPoint(x: b.maxX - pod * 0.72, y: y)
    close = CGPoint(x: b.maxX - pod * 0.28, y: y)
    let available = b.height - 86, middle = b.maxY - available / 2
    func besidePedal(_ key: CockpitButton, right: Bool) -> BigKey {
      let dx = (pod + 98) / 2
      return BigKey(button: key, center: CGPoint(x: right ? b.maxX - dx : b.minX + dx, y: middle),
                    radius: min(56, (pod - 98) / 2 - 10))
    }
    let pair = cockpit.right.count == 2
    let right = cockpit.right.enumerated().map { i, key -> BigKey in
      if !flight { return besidePedal(key, right: true) }
      let shift: CGFloat = pair ? (i == 0 ? 1 : -1) : 0
      let point = CGPoint(x: b.maxX - pod / 2 + shift * 16, y: middle + shift * available / 4)
      let radius = min(i == 0 ? 84 : 56, pod / 2 - abs(shift) * 16 - 10, available / (pair ? 4 : 2) - 10)
      return BigKey(button: key, center: point, radius: radius)
    }
    keys = [cockpit.left.map { besidePedal($0, right: false) }, right]
    wheelRadius = min(gap / 2 - 10, 176)
    hub = CGPoint(x: b.midX, y: bottom + 14 + wheelRadius)
    let side = min(150, gap - 16, b.maxY - bottom - 16)
    plate = CGRect(x: b.midX - side / 2, y: (bottom + b.maxY - side) / 2, width: side, height: side)
  }

  var paths: [CGPath] {
    pods.map { CGPath(roundedRect: $0, cornerWidth: 30, cornerHeight: 30, transform: nil) }
      + [CGPath(roundedRect: display.bezel, cornerWidth: 16, cornerHeight: 16, transform: nil)]
  }
  var hits: (menu: CGRect, centre: CGRect, start: CGRect, close: CGRect) {
    func zone(_ pod: CGRect, _ second: Bool) -> CGRect {
      CGRect(x: second ? pod.midX : pod.minX, y: pod.minY, width: pod.width / 2, height: 86)
    }
    return (zone(pods[0], false), zone(pods[0], true), zone(pods[1], false), zone(pods[1], true))
  }
}
