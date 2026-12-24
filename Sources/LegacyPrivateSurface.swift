import Foundation
import CryptoKit

/// Older public game views use the same bundled hardware and privacy boundary as surfaces.
enum LegacyPrivateSurface {
  static func make(_ view: [String: Any], shared: [String: Any] = [:], selectedDial: Int = 0) -> [String: Any]? {
    guard let kind = view["kind"] as? String, ["choices","secret-role","drawing","keypad"].contains(kind) else { return nil }
    // The game's own title is a name: capitals by the name rule.
    let title = (view["title"] as? String).map { L10n.current.surfaceName(SurfaceModel.string($0,80), keeping: L10n.englishNames) } ?? SurfaceModel.string(view["title"] ?? "Controller+",80)
    let phase = view["phase"] as? String ?? "", submitted = view["submitted"] as? Bool == true
    var stable = view
    for field in ["feedback","ink","dials"] { stable.removeValue(forKey:field) }
    let data = (try? JSONSerialization.data(withJSONObject:stable,options:.sortedKeys)) ?? Data()
    let identity = SHA256.hash(data:data).prefix(12).map { String(format:"%02x",$0) }.joined()
    var parts = [[String: Any]]()
    func lcd(_ text: String, sub: String = "", entry: Bool = false) -> [String: Any] {
      ["type":"lcd","size":96,"title":title,"text":text,"sub":sub,"entry":entry]
    }
    func keys(_ values: [[String: Any]], columns: Int? = nil) -> [String: Any] {
      var node: [String: Any] = ["type":"keys","shape":"tile","keys":values]
      if let columns { node["columns"] = columns }; return node
    }
    switch kind {
    case "choices", "secret-role":
      if kind == "secret-role" {
        var secret = lcd(SurfaceModel.string(view["role"]),sub:SurfaceModel.string(view["clue"],256))
        secret["secret"] = true; secret["cover"] = L10n.current.capitals("Hold to view")
        parts.append(secret)
      }
      parts.append(lcd(SurfaceModel.string(view["text"],512),sub:kind == "choices" && submitted ? SurfaceModel.string(view["status"],256) : ""))
      // An event left empty is none: engines write every field of a choice.
      let usual = kind == "choices" ? "choice" : "choose"
      let choices = (view["choices"] as? [[String: Any]] ?? []).prefix(24).enumerated().map { index, choice -> [String: Any] in
        ["id":"choice-\(index)","label":choice["label"].map { SurfaceModel.string($0,96) } ?? L10n.current.surfaceCapitals(tr("Choose")),
         "event":(choice["event"] as? String).map { SurfaceModel.string($0,48) }.flatMap { $0.isEmpty ? nil : $0 } ?? usual,"payload":["target":choice["id"] ?? ""],"disabled":submitted]
      }
      if !choices.isEmpty { parts.append(keys(choices)) }
    case "drawing":
      let artist = view["artist"] as? Bool == true, playing = phase == "play"
      let feedback = SurfaceModel.string(view["feedback"],256)
      let text = artist ? L10n.current.surfaceCapitals(tr("Draw: {0}", SurfaceModel.string(view["prompt"]).uppercased())) : view["text"].map { SurfaceModel.string($0,512) } ?? L10n.current.surfaceCapitals(tr("Guess the sketch."))
      parts.append(lcd(text,sub:feedback,entry:!artist && playing && !submitted))
      let paper: [String: Any] = ["type":"canvas","event":"stroke","enabled":artist && playing,"clearEvent":"clear"]
      if artist && playing {
        let colors = ["#292d37","#e7604e","#eebc42","#4c9a75","#417ac5","#9867b5"]
        let tools = colors.enumerated().map { index, color -> [String: Any] in
          ["id":"ink-\(index)","label":[tr("Ink"),tr("Red"),tr("Gold"),tr("Green"),tr("Blue"),tr("Purple")].map(L10n.current.surfaceCapitals)[index],
           "tool":"color","value":color,"color":color,"fill":true,"toggle":"ink","selected":index == 0]
        } + [["id":"clear","label":tr("CLEAR"),"tool":"clear","icon":"clear"]]
        var tray = keys(tools); tray["size"] = 144
        parts.append(["type":"row","children":[paper,tray]])
      } else if playing && !submitted {
        parts.append(["type":"keyboard","charset":"text","maxLength":48,"submit":["event":"guess","label":L10n.whole(tr("GUESS"),units:SurfaceModel.submitLabelUnits)]])
      } else { parts.append(paper) }
    default:
      var fragments = [String]()
      if let fragment = view["fragment"] as? [String: Any] {
        if let order = fragment["order"] as? [String] { fragments.append(order.enumerated().map { "\($0.offset+1). \($0.element)" }.joined(separator:"   ")) }
        if let pairs = fragment["pairs"] as? [[String: Any]] { fragments.append(pairs.map { SurfaceModel.string($0["glyph"])+" = "+SurfaceModel.string($0["digit"]) }.joined(separator:"\n")) }
      }
      let text = ([SurfaceModel.string(view["text"],256)]+fragments).filter { !$0.isEmpty }.joined(separator:"\n")
      parts.append(lcd(text))
      if phase == "sync" {
        parts.append(keys([["id":"pulse","label":tr("HOLD"),"button":0,"disabled":submitted]]))
      } else {
        let dials = shared["dials"] as? [Int] ?? view["dials"] as? [Int] ?? []
        let selectors = (0..<4).map { index -> [String: Any] in
          ["id":"dial-\(index)","label":String(dials.indices.contains(index) ? dials[index] : 0),
           "event":"legacy-select","payload":["index":index],"selected":index == selectedDial,"disabled":submitted]
        }
        let digits = [1,2,3,4,5,6,7,8,9,0].map { value -> [String: Any] in
          ["id":"digit-\(value)","label":String(value),"event":"legacy-dial","payload":["value":value],"disabled":submitted]
        }
        parts.append(["type":"row","children":[
          ["type":"column","children":[keys(selectors,columns:4),keys([["id":"open","label":tr("OPEN"),"event":"submit","disabled":submitted]])]],
          keys(digits,columns:3)]])
      }
    }
    return ["v":1,"id":"local/legacy/"+identity,"root":["type":"column","children":parts]]
  }
}
