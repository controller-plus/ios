import UIKit

/// The phone owns the four independent parts. Values follow the settings wire grammar.
struct ControllerLook: Codable, Equatable {
  var body: String, buttons: String, screen: String, effect: String
  /// The player's own colours (LookColour.parse: "" for the look's own) and the surface, glossy
  /// or matte. A look saved before they existed reads as its own colours, Glossy.
  var colours = "", surface = "glossy"
  static let rowIDs = ["look-body", "look-buttons", "look-screen", "look-effect"]
  /// The two rows that change a look without changing its parts.
  static let extraIDs = ["look-colours", "look-surface"]
  static let fieldIDs = rowIDs + extraIDs
  static let free = ["classic", "brick", "graphite", "snow", "sand", "slate", "olive"]
  static let effectIDs = ["none", "sheen", "neon", "crystal", "afterglow", "indigo", "galaxy", "lava", "synthwave", "aurora", "rainbow"]
  struct Screen {
    let id: String, name: String, glass: String, ink: String
  }
  static let screens: [Screen] = [
    Screen(id:"green",name:"Green",glass:"#a9b88d",ink:"#132013"),
    Screen(id:"brick-green",name:"Brick green",glass:"#8bac0f",ink:"#080e00"),
    Screen(id:"amber",name:"Amber",glass:"#241600",ink:"#ffd36a"),
    Screen(id:"ice",name:"Ice",glass:"#071c29",ink:"#bfe8ff"),
    Screen(id:"paper",name:"Paper",glass:"#ffffff",ink:"#171717"),
    Screen(id:"night",name:"Night",glass:"#08090c",ink:"#f4f6ff")]
  static let swatches = [
    ["#e5484d","Cherry"],["#ff9330","Orange"],["#ffd23f","Yellow"],["#b6f23a","Lime"],
    ["#2f9b55","Green"],["#19c3c9","Lagoon"],["#3d6bff","Blue"],["#9b5cff","Purple"],
    ["#ff7ab8","Pink"],["#ddd3bd","Sand"],["#989c78","Olive"],["#8a94a3","Slate"],
    ["#ffffff","White"],["#b9b6ae","Warm grey"],["#4b4c55","Graphite"],["#171717","Black"]]
  static func matched(_ id: String) -> ControllerLook {
    let t = PadTheme.named(id == "classic_dual" ? "classic" : id)
    return Self(body:t.id,buttons:t.id,screen:"finish:"+t.id,effect:t.fx.rawValue)
  }
  var finish: String {
    guard body == buttons, screen == "finish:"+body,
      let t = PadTheme.all.first(where: { $0.id == body }), effect == t.fx.rawValue else { return "mix" }
    return body
  }
  /// A finish outside the free shelf, a Matte surface or any colour of your own needs Pro.
  var needsPro: Bool { !Self.free.contains(finish) || surface == "matte" || !colours.isEmpty }
  static func colour(_ s: String) -> Bool { s.utf8.count == 7 && s.range(of:"^#[0-9a-f]{6}$",options:.regularExpression) != nil }
  static func valid(_ id: String, _ value: String) -> Bool {
    let finish = PadTheme.all.contains { $0.id == value }
    switch id {
    case "look-body": return finish || colour(value)
    case "look-buttons": return finish || value.split(separator:",",omittingEmptySubsequences:false).count == 4 && value.split(separator:",",omittingEmptySubsequences:false).allSatisfy { colour(String($0)) }
    case "look-screen": return screens.contains { $0.id == value } || PadTheme.all.contains { "finish:"+$0.id == value }
    case "look-effect": return effectIDs.contains(value)
    case "look-colours": return LookColour.valid(value)
    case "look-surface": return LookColour.surfaces.contains(value)
    default: return false
    }
  }
  var valid: Bool { zip(Self.fieldIDs,[body,buttons,screen,effect,colours,surface]).allSatisfy { Self.valid($0.0,$0.1) } }
  subscript(_ id: String) -> String {
    get {
      switch id {
      case "look-body": return body; case "look-buttons": return buttons; case "look-screen": return screen
      case "look-colours": return colours; case "look-surface": return surface; default: return effect
      }
    }
    set {
      switch id {
      case "look-body": body=newValue; case "look-buttons": buttons=newValue; case "look-screen": screen=newValue
      case "look-colours": colours=newValue; case "look-surface": surface=newValue; default: effect=newValue
      }
    }
  }
  /// The colours row's value on the wire: "designed" for the look's own colours.
  var coloursValue: String { colours.isEmpty ? LookColour.designed : colours }
  /// One candidate per frame prevents a sequence of valid changes from committing a partial mix.
  /// A whole finish starts from its own colours and keeps the surface; a saved look is all of itself.
  func applying(_ set: [String: Any], saved: [SavedLook] = []) -> ControllerLook? {
    var next = self
    if let raw = set["finish"] {
      guard let id = raw as? String else { return nil }
      if let slot = saved.first(where: { $0.id == id }) { next=slot.look }
      else if PadTheme.all.contains(where: { $0.id == id }) || id == "classic_dual" { next=Self.matched(id);next.surface=surface }
      else if id != "mix" { return nil }
    }
    for id in Self.fieldIDs where set[id] != nil {
      // On the wire the colours row is "designed" or four entries, never empty.
      guard var value = set[id] as? String, id != "look-colours" || !value.isEmpty else { return nil }
      if id == "look-colours" && value == LookColour.designed { value = "" }
      guard Self.valid(id,value) else { return nil }
      next[id]=value
    }
    return next.valid ? next : nil
  }
  var fields: [String: String] { ["body":body,"buttons":buttons,"screen":screen,"effect":effect,"colours":colours,"surface":surface] }
  /// A random body, buttons, screen and effect in their own colours; the surface stays.
  static func surprise(surface: String = "glossy") -> ControllerLook {
    Self(body:PadTheme.all.randomElement()!.id,buttons:PadTheme.all.randomElement()!.id,
      screen:screens.randomElement()!.id,effect:effectIDs.randomElement()!,surface:surface)
  }
  func options(_ id: String) -> [[String]] {
    var choices: [[String]]
    switch id {
    case "look-body", "look-buttons": choices=PadTheme.all.map { [$0.id,$0.name] }
    case "look-screen": choices=Self.screens.map { [$0.id,$0.name] } + PadTheme.all.map { ["finish:"+$0.id,$0.name+" screen"] }
    default: choices=Self.effectIDs.map { [$0,$0 == "none" ? "None" : $0.capitalized] }
    }
    if !choices.contains(where: { $0[0] == self[id] }) { choices.append([self[id],id == "look-body" ? "Own colour" : "Own colours"]) }
    return choices
  }
  /// This look's choice on a look row as the glass shows it (`options` stays English for the
  /// computer): screen and colour words in the app's language, finish names as they are.
  func shownOption(_ id: String) -> String {
    let value = self[id]
    switch id {
    case "look-screen":
      if let screen = Self.screens.first(where: { $0.id == value }) { return tr(screen.name) }
      if let theme = PadTheme.all.first(where: { "finish:" + $0.id == value }) { return tr("{0} screen", theme.name) }
    case "look-effect":
      if value == "none" { return tr("None") }
      if Self.effectIDs.contains(value) { return value.capitalized }
    default:
      if let theme = PadTheme.all.first(where: { $0.id == value }) { return theme.name }
    }
    return id == "look-body" ? tr("Own colour") : tr("Own colours")
  }
  var theme: PadTheme {
    var t = composed
    t.matte = surface == "matte"
    return t
  }
  /// Each slot's colour recolours the part it belongs to (LookColour), before the parts are put together.
  private var composed: PadTheme {
    let mine = LookColour.parse(self.colours)
    if finish != "mix" { return PadTheme.named(finish).recoloured(mine) }
    func only(_ slot: String) -> [String: String] { mine[slot].map { [slot: $0] } ?? [:] }
    var t: PadTheme
    if Self.colour(body) {
      let c = UIColor.hex(body)
      t=PadTheme.finish("mix","Mix",fx:.none,body:(body,c.shade(-0.25).lookHex),buttons:["#26262b","#26262b","#26262b","#26262b"])
      t.bumper=c;t.dish=c.shade(-0.24);t.dpadRecess=c.shade(-0.12);t.rubber=c.shade(-0.5);t.rimLight = .white.withAlphaComponent(0.6)
    } else { t=PadTheme.named(body) }
    t=t.recoloured(only("body"),fixInk:false)
    let own = buttons.split(separator:",").map(String.init)
    var set = PadTheme.named(buttons)
    if own.count == 4 { set.buttons=own.map(UIColor.hex);set.dpad=set.buttons[0];set.stick=set.buttons[0];set.keyMetal=nil }
    set=set.recoloured(only("buttons"),fixInk:false).recoloured(only("dpad"),fixInk:false)
    let colours = set.buttons
    t.bodyID=body;t.buttonsID=buttons;t.screenID=screen
    t.id="mix"; t.name="Mix"; t.pro=true; t.mixed=true
    t.buttons=colours
    t.labels=colours.map { LookContrast.ink(on:$0) }
    t.buttonFX=own.count == 4 ? .none : set.fx;t.buttonAccent=own.count == 4 ? [] : set.accent
    t.dpad=set.dpad
    // Gold keys glint as the phone tilts wherever their buttons go (look-mix.mjs keyMetal).
    t.keyMetal=own.count == 4 ? nil : set.keyMetal
    t.stick=set.stick
    // Rubber keys and wells belong to the body.
    t.print=LookContrast.ink(on:t.bodyTop.mix(t.bodyBottom,0.5))
    t.bodyFX=t.fx
    t.fx=PadTheme.FX(rawValue:effect) ?? .none
    let lit=(PadTheme.all.first { $0.fx == t.fx } ?? .classic).recoloured(only("accent"),fixInk:false)
    t.accent=lit.accent;t.plus=lit.plus
    t.ownColours=Set(mine.keys)
    if let s=Self.screens.first(where: { $0.id == screen }) {
      t.lcdBack = .hex(s.glass); t.lcdInk = .hex(s.ink); t.lcdGlow=false; t.bezel = .hex("#35343e")
    } else {
      let s=PadTheme.named(String(screen.dropFirst(7)))
      t.lcdBack=s.lcdBack; t.lcdInk=s.lcdInk; t.lcdGlow=s.lcdGlow; t.bezel=s.bezel
    }
    if LookContrast.ratio(t.lcdBack,t.lcdInk)<7 { t.lcdInk=LookContrast.ink(on:t.lcdBack) }
    let surrounds=[t.bodyTop,t.bodyBottom,t.dish,t.dpadRecess]
    // Relief shadows and textures can reduce the nominal palette contrast: keep a thin edge on every mixed control.
    t.buttonRims=colours.map { LookContrast.rim($0,against:surrounds) ?? LookContrast.ink(on:$0) }
    t.dpadRim=LookContrast.rim(t.dpad,against:[t.dpadRecess]+surrounds) ?? LookContrast.ink(on:t.dpad)
    t.stickRim=LookContrast.rim(t.stick,against:[t.dpadRecess]+surrounds) ?? LookContrast.ink(on:t.stick)
    return t
  }
}

extension ControllerLook {
  private enum CodingKeys: String, CodingKey { case body, buttons, screen, effect, colours, surface }
  /// Looks saved before colours and surfaces read as their own colours, Glossy.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    body = try c.decode(String.self, forKey: .body); buttons = try c.decode(String.self, forKey: .buttons)
    screen = try c.decode(String.self, forKey: .screen); effect = try c.decode(String.self, forKey: .effect)
    colours = try c.decodeIfPresent(String.self, forKey: .colours) ?? ""
    surface = try c.decodeIfPresent(String.self, forKey: .surface) ?? "glossy"
  }
}

enum LookContrast {
  static func luminance(_ c: UIColor) -> Double {
    var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0; c.getRed(&r,green:&g,blue:&b,alpha:&a)
    func linear(_ x:CGFloat)->Double { let v=Double(x*a);return v<=0.04045 ? v/12.92 : pow((v+0.055)/1.055,2.4) }
    return 0.2126*linear(r)+0.7152*linear(g)+0.0722*linear(b)
  }
  static func ratio(_ a: UIColor,_ b: UIColor)->Double { let x=luminance(a),y=luminance(b);return (max(x,y)+0.05)/(min(x,y)+0.05) }
  static func ink(on c: UIColor)->UIColor { ratio(.black,c)>=ratio(.white,c) ? .black : .white }
  static func rim(_ c: UIColor,against backgrounds:[UIColor])->UIColor? {
    guard backgrounds.contains(where:{ ratio(c,$0)<1.6 }) else { return nil }
    return ink(on:c)
  }
}
extension UIColor {
  var lookHex: String {
    var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0;getRed(&r,green:&g,blue:&b,alpha:&a)
    return String(format:"#%02x%02x%02x",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))
  }
}
struct SavedLook: Codable, Equatable {
  var id: String, name: String, look: ControllerLook
  var metadata: [String:String] { look.fields.merging(["id":id,"name":name]) { _,b in b } }
}
/// Disk data is validated again on load; a preview never writes the active look.
final class LookStore {
  let defaults: UserDefaults
  init(_ defaults: UserDefaults = .standard) { self.defaults=defaults }
  var committed: ControllerLook {
    if let data=defaults.data(forKey:"controller-look"), let look=try? JSONDecoder().decode(ControllerLook.self,from:data),look.valid { return look }
    return .matched(defaults.string(forKey:"controller-skin") ?? "classic")
  }
  func commit(_ look: ControllerLook) {
    guard look.valid, let data=try? JSONEncoder().encode(look) else { return }
    defaults.set(data,forKey:"controller-look");defaults.set(look.finish,forKey:"controller-skin")
  }
  var saved: [SavedLook] {
    guard let data=defaults.data(forKey:"controller-looks"),let values=try? JSONDecoder().decode([SavedLook].self,from:data) else {return []}
    var seen=Set<String>()
    return values.filter { (1...6).map({"saved-\($0)"}).contains($0.id) && $0.look.valid && Self.clean($0.name)==$0.name && !$0.name.isEmpty && seen.insert($0.id).inserted }.prefix(6).map { $0 }
  }
  static func clean(_ name:String)->String {
    let printable=name.unicodeScalars.map { CharacterSet.whitespacesAndNewlines.contains($0) ? " " : ![.control,.format,.surrogate,.privateUse,.unassigned].contains($0.properties.generalCategory) ? String($0) : "" }.joined().split(whereSeparator: \.isWhitespace).joined(separator:" ")
    var result="";for ch in printable {if result.utf16.count+String(ch).utf16.count>24{break};result.append(ch)};return result
  }
  @discardableResult func save(_ look:ControllerLook,name:String,replacing:String?=nil)->Bool {
    let name=Self.clean(name);guard look.valid,!name.isEmpty else {return false}
    var list=saved
    let id=replacing ?? (1...6).map { "saved-\($0)" }.first { id in !list.contains { $0.id==id } }
    guard let id,(1...6).map({"saved-\($0)"}).contains(id),replacing==nil || list.contains(where:{$0.id==id}) else{return false}
    let entry=SavedLook(id:id,name:name,look:look)
    if let index=list.firstIndex(where:{$0.id==id}) {list[index]=entry}else{list.append(entry)}
    guard let data=try? JSONEncoder().encode(list) else{return false};defaults.set(data,forKey:"controller-looks");return true
  }
}

extension PadTheme {
  var sourceBody: String { bodyID ?? id }
  var sourceButtons: String { buttonsID ?? id }
  var sourceScreen: String { screenID ?? "finish:"+id }
  /// Remote's original Classic mould and two keys stay Classic when another part changes.
  var remotePalette: PadTheme {
    var t=self
    // Colours of the player's own replace the mould's keys and stick.
    if sourceButtons=="classic" && !ownColours.contains("buttons") {
      t.buttons[2] = .hex("#a32c59");t.buttons[1] = .hex("#3d64a2")
      t.labels[2] = mixed ? LookContrast.ink(on:t.buttons[2]) : .hex("#fff8ef")
      t.labels[1] = mixed ? LookContrast.ink(on:t.buttons[1]) : .hex("#fff8ef")
      if mixed {t.buttonRims=t.buttons.map {LookContrast.ink(on:$0)}}
    }
    if sourceButtons=="classic" && !ownColours.contains("dpad") {
      t.stick = .hex("#615d68")
      if mixed {t.stickRim=LookContrast.ink(on:t.stick)}
    }
    if sourceScreen=="finish:classic" {t.lcdBack = .hex("#b8c6a2");t.lcdInk = .hex("#203323");t.bezel = .hex("#49464e");t.lcdGlow=false}
    return t
  }
}
