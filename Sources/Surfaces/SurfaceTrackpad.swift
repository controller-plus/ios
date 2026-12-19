import UIKit

/// Same gesture states, logical-point distances and millisecond boundaries as the SDK/Android.
/// See the shared trackpad-vectors.json. Only scheduling and feedback are platform specific.
@MainActor final class SurfaceTrackpad {
  struct Finger { var node: SurfaceNode, at: CGPoint, start: CGPoint }
  private(set) var fingers: [AnyHashable: Finger] = [:], dragging = false
  var scale: CGFloat = 1, onEvent: ((String,[String:Any]) -> Void)?, onChanged: (() -> Void)?
  var clock: () -> Double = CACurrentMediaTime
  private var dx: CGFloat = 0, dy: CGFloat = 0, sx: CGFloat = 0, sy: CGFloat = 0
  private var began = 0.0, lastTap: Double?, contactsUsed = 0
  private var moved = false, didDrag = false, candidate = false
  private var holdTimer: Timer?, frame: FrameLink?, activeNode: SurfaceNode?
  private func stopHold() { holdTimer?.invalidate(); holdTimer = nil }
  private func stopFrame() { frame?.stop(); frame = nil }
  private func touch(cancelled: Bool = false) {
    guard let name = activeNode?.touchEvent else { return }
    var payload: [String:Any] = ["fingers":min(5,fingers.count)]
    if cancelled { payload["cancelled"] = true }
    onEvent?(name,payload)
  }
  private func button(_ down: Bool) {
    guard let node = activeNode else { return }
    onEvent?(node.clickEvent,["button":0,"down":down])
  }
  private func release() { if dragging { dragging = false; button(false) } }
  private func drag() {
    if !dragging { candidate = false; didDrag = true; dragging = true; PressFeedback.press(.button); button(true) }
  }
  func begin(_ id: AnyHashable, node: SurfaceNode, point: CGPoint) {
    guard fingers[id] == nil else { return }
    flush(force:true); stopHold()
    let now = clock()*1000
    if fingers.isEmpty {
      activeNode = node; began = now; contactsUsed = 0; moved = false; didDrag = false
      candidate = lastTap.map { now - $0 < 300 } ?? false; lastTap = nil
    }
    fingers[id] = Finger(node:node,at:point,start:point)
    contactsUsed += 1
    if fingers.count > 1 { candidate = false; release() }
    // `at` is each contact's own baseline; adding or removing a remote finger never moves it.
    if fingers.count == 1 {
      sx = 0; sy = 0
      holdTimer = Timer.scheduledTimer(withTimeInterval:0.45,repeats:false) { [weak self] _ in MainActor.assumeIsolated { self?.recognizeHold() } }
    } else { dx = 0; dy = 0 }
    touch(); onChanged?()
  }
  func recognizeHold() {
    stopHold()
    if fingers.count == 1 && contactsUsed == 1 && !moved && clock()*1000 - began >= 450 {
      drag(); flush(force:true); onChanged?()
    }
  }
  func move(_ id: AnyHashable, point: CGPoint) {
    guard var f = fingers[id] else { return }
    let x = (point.x - f.at.x)*scale*1.7, y = (point.y - f.at.y)*scale*1.7
    f.at = point; fingers[id] = f
    if hypot(point.x - f.start.x,point.y - f.start.y)*scale >= 6 {
      moved = true; stopHold()
      if candidate && fingers.count == 1 && contactsUsed == 1 { drag() }
    }
    if fingers.count >= 2 { sx += x/CGFloat(fingers.count)/3; sy += y/CGFloat(fingers.count)/3 }
    else { dx += x; dy += y }
    if frame == nil { frame = FrameLink(fps:60) { [weak self] _ in self?.flush() } }
    onChanged?()
  }
  func flush(force: Bool = false) {
    stopFrame()
    guard let node = activeNode, !candidate || force else { return }
    // Subtract each bounded packet. Fractions and excess totals never disappear.
    while dx != 0 || dy != 0 {
      let x = max(-200,min(200,dx)), y = max(-200,min(200,dy)); dx -= x; dy -= y
      onEvent?(node.event,["dx":x,"dy":y])
    }
    while sx != 0 || sy != 0 {
      let x = max(-50,min(50,sx)), y = max(-50,min(50,sy)); sx -= x; sy -= y
      onEvent?(node.scrollEvent,["dx":x,"dy":y])
    }
  }
  func end(_ id: AnyHashable, cancelled: Bool) {
    guard fingers[id] != nil else { return }
    if cancelled { cancel(); return }
    flush(force:true); stopHold(); fingers.removeValue(forKey:id)
    if fingers.count == 1 { sx = 0; sy = 0 } else { dx = 0; dy = 0 }
    touch()
    if fingers.isEmpty {
      let now = clock()*1000, elapsed = now - began
      if dragging { release() }
      else if !didDrag && !moved && (contactsUsed == 1 && elapsed < 260 || contactsUsed == 2 && elapsed < 320), let node = activeNode {
        let button = contactsUsed == 2 ? 2 : 0
        PressFeedback.press(.button); onEvent?(node.clickEvent,["button":button,"down":true]); onEvent?(node.clickEvent,["button":button,"down":false])
        if button == 0 { lastTap = now }
      }
      activeNode = nil; candidate = false
    }
    onChanged?()
  }
  func cancel() {
    stopHold(); stopFrame()
    let active = !fingers.isEmpty || dragging
    fingers.removeAll()
    if active { touch(cancelled:true) }
    release(); activeNode = nil; lastTap = nil; candidate = false
    dx = 0; dy = 0; sx = 0; sy = 0; onChanged?()
  }
}
