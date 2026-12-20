import Foundation

/// Adapt the older desktop packet to the same bundled controller hardware as SDK games.
/// Nothing from the computer is executed or displayed as a form.
enum LegacyDesktopSurface {
  static func make(_ view: [String:Any], typing: Bool = false) -> [String:Any] {
    let allowed = view["textInput"] as? Bool != false, typing = typing && allowed
    let controls: [String:Any] = typing
      ? ["type":"keyboard","charset":"text","maxLength":64,"submit":["event":"desktop-text","label":L10n.whole(tr("SEND"),units:SurfaceModel.submitLabelUnits)]]
      : ["type":"trackpad","event":"desktop-pointer","clickEvent":"desktop-click","scrollEvent":"desktop-scroll"]
    return ["v":1,"id":"local/legacy-desktop/"+(allowed ? "text" : "pointer"),"root":["type":"column","children":[
      // The computer's own title is a name: capitals by the name rule.
      ["type":"lcd","size":100,"title":(view["title"] as? String).map { L10n.current.surfaceName(SurfaceModel.string($0,80), keeping: L10n.englishNames) } ?? SurfaceModel.string(view["title"] ?? tr("COMPUTER CONTROLS"),80),"entry":typing,
       "text":typing ? "" : L10n.current.surfaceCapitals(tr("TRACKPAD READY")),
       "sub":L10n.current.surfaceCapitals(typing ? tr("Type here. SEND sends text. TRACK returns to the trackpad.") : tr("Slide to move. Tap to click. Hold to drag. Two fingers scroll. TYPE opens the keyboard."))],
      controls,
      ["type":"keys","size":100,"shape":"tile","keys":[
        ["id":"desktop-type","label":typing ? tr("TRACK") : tr("TYPE"),"event":"desktop-typing","disabled":!allowed],
        ["id":"desktop-enter","label":tr("ENTER"),"event":"desktop-key","payload":["key":"Enter"]],
        ["id":"desktop-play","label":tr("PLAY"),"icon":"pause","event":"desktop-key","payload":["key":"MediaPlayPause"]],
        ["id":"desktop-mute","label":tr("MUTE"),"icon":"speaker-off","event":"desktop-key","payload":["key":"VolumeMute"]],
        ["id":"desktop-pad","label":tr("PAD"),"icon":"gamepad","color":"#bb4268","event":"desktop-pad"]
      ]]
    ]]]
  }
  static func events(_ name: String, _ payload: [String:Any]) -> [(String,[String:Any])] {
    switch name {
    case "desktop-pointer": return [("system",["action":"move","x":payload["dx"] ?? 0,"y":payload["dy"] ?? 0])]
    case "desktop-scroll": return [("system",["action":"scroll","x":payload["dx"] ?? 0,"y":payload["dy"] ?? 0])]
    case "desktop-click":
      // The surface uses web button numbers; the older system event uses 1 for right.
      return [("system",["action":"click","button":payload["button"] as? Int == 2 ? 1 : 0,"down":payload["down"] ?? false])]
    case "desktop-text": return [("system",["action":"text","text":String((payload["text"] as? String ?? "").prefix(256))])]
    case "desktop-key":
      guard let key = payload["key"] as? String, ["Enter","MediaPlayPause","VolumeMute"].contains(key) else { return [] }
      return [true,false].map { ("system",["action":"key","key":key,"down":$0]) }
    case "desktop-pad": return [("desktop-mode",["enabled":false])]
    default: return []
    }
  }
}
