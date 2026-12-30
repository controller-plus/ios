import Foundation
import CoreGraphics
import CoreFoundation

enum SurfaceSteps {
  static func run(_ steps: [() throws -> Void]) {
    for step in steps { do { try step() } catch { /* Continue old-screen cleanup. */ } }
  }
}

// Wire-format v1, ported from the public SDK's src/surface.mjs.
struct SurfaceKey {
  var id = "", label = "", icon: String?, color: String?, event: String?
  var payload: [String: Any] = [:], button: Int?, tool: String?, value: Any?
  var toggle: String?, selected = false, disabled = false, size: CGFloat?
  var send: String?, image: String?
  /// A screen key filled with its colour: a vivid keycap rather than a lit display.
  var fill = false
  /// The size every label of the same grid has, so neighbours never differ (0: its own).
  var labelSize: CGFloat = 0
  /// A short live value on the key (LIVE 1:02:11, REC, a count), and its tone ("alert", "good").
  var badge: String?, badgeTone: String?
  /// Gestures the sender also wants on this key ("hold", "double"), sent as payload.gesture.
  var gestures: [String] = []
  var repeats = false
}
struct SurfaceNode {
  var type: String
  var weight: CGFloat = 1, size: CGFloat?, id: String?
  var gap: CGFloat = 14, children: [SurfaceNode] = [], keys: [SurfaceKey] = []
  var shape = "round", columns: Int?
  var title = "", text = "", sub = "", tips: [String] = [], tone = "normal", entry = false
  var timer: SurfaceTimer?, meter: SurfaceMeter?, flash: SurfaceFlash?
  var secret = false, cover = "Hold to see", pageIndex = 0, pageCount: Int?
  var clickEvent = "click", scrollEvent = "scroll", touchEvent: String?
  var aspect: CGFloat = 1.5, event = "stroke", enabled = true, clearEvent: String?, undoEvent: String?, ink: SurfaceMeter?
  var language = "auto", charset = "letters", maxLength = 24, slots: Int?
  var submitEvent = "submit", submitLabel = "ENTER", inputEvent: String?
  var quick: SurfaceKey?
  /// On a nearly square phone screen (the opened iPhone Duo) screen keys grow to fill it, and a
  /// deck's keys, which run in reading order, take the column count that makes them biggest.
  var roomy = false, flows = false
  /// A layout limit in design units; never part of the wire description.
  var keyMinimum: CGFloat = 0
}
struct SurfaceTimer { var left: Double, total: Double }
struct SurfaceMeter { var label = ""; var value: Double; var max: Double }
struct SurfaceFlash { var text: String, tone: String, id: String }
struct SurfaceTurn { var you: Bool, name: String, color: String }
struct SurfaceDescription { var id: String, root: SurfaceNode, turn: SurfaceTurn?, accent: String? }
struct SurfacePart { var node: SurfaceNode, rect: CGRect, path: String; var menu = false }
struct SurfaceLayout { var content: CGRect, parts: [SurfacePart] }

enum SurfaceModel {
  static let version = 1
  private static let icons = Set("undo clear check cross back next play pause up down left right star heart eye lock bell mic mic-off speaker speaker-off volume-up volume-down plus minus skip-next skip-prev refresh gamepad tab home camera chat dot keyboard trackpad".split(separator: " ").map(String.init)).union(SurfacePaint.iconsTwo)
  private static let tones = Set(["normal", "good", "bad", "alert", "dim"])
  /// A keyboard's submit label is at most 10 UTF-16 code units (the protocol's limit).
  static let submitLabelUnits = 10
  static func string(_ value: Any?, _ max: Int = 120) -> String {
    guard let value, !(value is NSNull) else { return "" }
    let text: String
    if let s = value as? String { text = s }
    else if let n = value as? NSNumber { text = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : n.stringValue }
    else if value is [String: Any] { text = "[object Object]" }
    else if let a = value as? [Any] { text = a.map { string($0) }.joined(separator: ",") }
    else { text = String(describing: value) }
    return String(decoding: text.utf16.prefix(max), as: UTF16.self)
  }
  static func number(_ value: Any?, _ lo: Double, _ hi: Double, _ fallback: Double) -> Double {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return fallback }
    return min(hi, max(lo, n.doubleValue))
  }
  static func integer(_ value: Any?) -> Int? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
      n.doubleValue.rounded() == n.doubleValue, abs(n.doubleValue) < Double(Int.max) else { return nil }
    return n.intValue
  }
  /// A secret's cover: a game's own words exactly as it sent them, else the app's "Hold to see"
  /// in the app language's capitals (Turkish GÖRMEK İÇİN BASILI TUT, never IÇIN), as drawn.
  static func cover(_ given: Any?, words: L10n.Catalog = L10n.current) -> String {
    truth(given) ? string(given, 80) : words.capitals("Hold to see")
  }
  static func truth(_ value: Any?) -> Bool {
    guard let value, !(value is NSNull) else { return false }
    if let n = value as? NSNumber { return n.doubleValue != 0 && !n.doubleValue.isNaN }
    if let s = value as? String { return !s.isEmpty }
    return true
  }
  private static func enabled(_ value: Any?) -> Bool {
    guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return true }
    return n.boolValue
  }
  static func color(_ value: Any?) -> String? {
    guard let s = value as? String, s.range(of: "^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", options: .regularExpression) != nil else { return nil }
    return s
  }
  static func normalize(_ input: Any?) -> SurfaceDescription? {
    guard let d = input as? [String: Any], integer(d["v"]) == version, d["root"] != nil else { return nil }
    var budget = 160
    func node(_ raw: Any?, _ depth: Int) -> SurfaceNode? {
      guard let d = raw as? [String: Any], depth <= 6 else { return nil }
      budget -= 1
      guard budget >= 0, let type = d["type"] as? String else { return nil }
      var n = SurfaceNode(type: type)
      n.weight = number(d["weight"], 0, 50, 1)
      if let size = d["size"], !(size is NSNull) { n.size = number(size, 8, 2000, 40) }
      if let id = d["id"], !(id is NSNull) { n.id = string(id, 40) }
      if ["row", "column"].contains(type) {
        n.gap = number(d["gap"], 0, 80, 14)
        n.children = (d["children"] as? [Any] ?? []).prefix(12).compactMap { node($0, depth + 1) }
        return n.children.isEmpty ? nil : n
      }
      switch type {
      case "spacer": break
      case "lcd":
        n.title = string(d["title"], 80); n.text = string(d["text"], 512); n.sub = string(d["sub"], 256)
        if let t = d["timer"] as? [String: Any] { n.timer = SurfaceTimer(left: number(t["left"], 0, 86400, 0), total: number(t["total"], 1, 86400, 60)) }
        if let m = d["meter"] as? [String: Any] { n.meter = SurfaceMeter(label: string(m["label"], 24), value: number(m["value"], 0, 1e9, 0), max: number(m["max"], 1, 1e9, 1)) }
        n.tips = (d["tips"] as? [Any] ?? []).prefix(12).map { string($0, 256) }.filter { !$0.isEmpty }
        if let f = d["flash"] as? [String: Any] { n.flash = SurfaceFlash(text: string(f["text"], 120), tone: tones.contains(string(f["tone"])) ? string(f["tone"]) : "normal", id: string(f["id"] is NSNull ? f["text"] : f["id"] ?? f["text"], 40)) }
        if let q = d["quick"] as? [String:Any], let id = q["id"] as? String, let label = q["label"] as? String, let event = q["event"] as? String, let icon = q["icon"] as? String, icons.contains(icon) {
          n.quick = SurfaceKey(id:string(id,40),label:string(label,80),icon:icon,event:string(event,48),payload:q["payload"] as? [String:Any] ?? [:])
        }
        n.entry = truth(d["entry"])
        n.secret = truth(d["secret"])
        if n.secret { n.cover = cover(d["cover"]) }
        if let pages = d["pages"] as? [String: Any] { n.pageIndex = Int(number(pages["index"],0,63,0).rounded()); n.pageCount = Int(number(pages["count"],1,64,1).rounded()) }
        if tones.contains(string(d["tone"])) { n.tone = string(d["tone"]) }
      case "keys":
        n.keys = (d["keys"] as? [Any] ?? []).prefix(32).enumerated().compactMap { index, raw in
          guard let k = raw as? [String: Any] else { return nil }
          budget -= 1; guard budget >= 0 else { return nil }
          var key = SurfaceKey(id: string(k["id"] is NSNull ? "key-\(index)" : k["id"] ?? "key-\(index)", 40), label: string(k["label"], 96))
          if let icon = k["icon"] as? String, icons.contains(icon) { key.icon = icon }
          key.color = color(k["color"])
          if let event = k["event"] as? String { key.event = string(event, 48); key.payload = k["payload"] as? [String: Any] ?? [:] }
          if let button = integer(k["button"]), (0...15).contains(button) { key.button = button }
          if let tool = k["tool"] as? String, ["color", "width", "undo", "clear"].contains(tool) { key.tool = tool; key.value = tool == "color" ? color(k["value"]) : number(k["value"], 1, 24, 4) }
          if let toggle = k["toggle"] as? String { key.toggle = string(toggle, 20) }
          if key.tool == nil, let value = k["value"], !(value is NSNull) { key.value = string(value, 40) }
          if let send = k["send"] as? String { key.send = string(send,20) }
          if let image = k["image"] as? String, image.utf16.count <= 90000,
            image.range(of:"^data:image/(png|gif|jpeg|webp);base64,[A-Za-z0-9+/=]+$",options:.regularExpression) != nil { key.image = image }
          key.repeats = k["repeat"] as? Bool == true
          key.selected = truth(k["selected"]); key.disabled = truth(k["disabled"])
          key.fill = truth(k["fill"]) && key.color != nil
          if let badge = (k["badge"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !badge.isEmpty {
            key.badge = string(badge, 12)
            if let tone = k["badgeTone"] as? String, ["alert", "good"].contains(tone) { key.badgeTone = tone }
          }
          if let gestures = k["gestures"] as? [Any] { key.gestures = ["hold", "double"].filter { name in gestures.contains { ($0 as? String) == name } } }
          if let size = k["size"], !(size is NSNull) { key.size = number(size, 1, 24, 4) }
          return key
        }
        guard !n.keys.isEmpty else { return nil }
        if ["round", "square", "tile", "screen", "paddle"].contains(string(d["shape"])) { n.shape = string(d["shape"]) }
        if let columns = integer(d["columns"]) { n.columns = min(8, max(1, columns)) }
      case "canvas":
        n.aspect = number(d["aspect"], 0.5, 3, 1.5)
        n.event = string(truth(d["event"]) ? d["event"] : "stroke", 32)
        n.enabled = enabled(d["enabled"])
        if truth(d["clearEvent"]) { n.clearEvent = string(d["clearEvent"], 32) }
        if truth(d["undoEvent"]) { n.undoEvent = string(d["undoEvent"], 32) }
        if let ink = d["ink"] as? [String: Any] { n.ink = SurfaceMeter(value: number(ink["value"], 0, 1e6, 0), max: number(ink["max"], 1, 1e6, 1)) }
      case "trackpad":
        n.event = string(truth(d["event"]) ? d["event"] : "pointer",32)
        n.clickEvent = string(truth(d["clickEvent"]) ? d["clickEvent"] : "click",32)
        n.scrollEvent = string(truth(d["scrollEvent"]) ? d["scrollEvent"] : "scroll",32)
        if let event = d["touchEvent"] as? String, !event.isEmpty { n.touchEvent = string(event,32) }
        n.enabled = enabled(d["enabled"])
      case "keyboard":
        if let event = (d["input"] as? [String:Any])?["event"] as? String { n.inputEvent = string(event,48) }
        n.language = string(truth(d["language"]) ? d["language"] : "auto", 20)
        if ["letters", "text", "digits"].contains(string(d["charset"])) { n.charset = string(d["charset"]) }
        n.maxLength = Int(number(d["maxLength"], 1, 64, 24))
        if let slots = d["slots"], !(slots is NSNull) { n.slots = Int(number(slots, 1, 24, 6)) }
        let submit = d["submit"] as? [String: Any] ?? [:]
        n.submitEvent = string(truth(submit["event"]) ? submit["event"] : "submit", 32)
        n.submitLabel = truth(submit["label"]) ? string(submit["label"], submitLabelUnits) : tr("ENTER")
        n.enabled = enabled(d["enabled"])
      default: return nil
      }
      return n
    }
    guard let root = node(d["root"], 0) else { return nil }
    var turn: SurfaceTurn?
    if let t = d["turn"] as? [String: Any] { turn = SurfaceTurn(you: truth(t["you"]), name: string(t["name"], 24), color: color(t["color"]) ?? "#5ee08a") }
    return SurfaceDescription(id: string(d["id"], 60), root: root, turn: turn, accent: color(d["accent"]))
  }
  static func fit(width: CGFloat, height: CGFloat, side: CGFloat, bottom: CGFloat) -> ScreenFit {
    guard width > 1, height > 1 else { return ScreenFit(size: CGSize(width: 990, height: 450), scale: 0) }
    let long = max(width,height), short = min(width,height)
    let w = max(940, 450 * long / short), h = w * short / long, scale = short / h
    return ScreenFit(size: CGSize(width: w, height: h), scale: scale, side: max(12, side / scale), bottom: max(8, bottom / scale), corner: side > 0 || bottom > 0 ? 52 / scale : 0)
  }
  static func layout(_ desc: SurfaceDescription, _ fit: ScreenFit, top safeTop: CGFloat = 0) -> SurfaceLayout {
    // The screen is a controller of its own: a body with black all round it, clear of the island,
    // the corners and the home bar, like the gamepad's. Its parts keep inside that body.
    let side = max(12,fit.side), y = max(8,safeTop/max(0.001,fit.scale)-6)
    let body = CGRect(x:side,y:y,width:fit.size.width-side*2,height:fit.size.height-y-max(8,fit.bottom))
    let content = body.insetBy(dx:plateRoom.width,dy:plateRoom.height)
    var parts: [SurfacePart] = []
    let unit = 1/max(0.001,fit.scale)
    func keyMinimum(_ n: SurfaceNode) -> CGFloat {
      // A single game action has the same presence as a face key. Palette, number and
      // page keys still keep their full 44-point faces on the smallest phone.
      (n.keys.count == 1 && n.keys[0].tool == nil && n.shape != "paddle" ? 64 : 44)*unit
    }
    func minimumSpan(_ n: SurfaceNode, horizontal: Bool, cross: CGFloat) -> CGFloat {
      if n.type == "keys" {
        let key = keyMinimum(n)
        if let columns = n.columns {
          let capacity = max(1,Int(floor((max(0,cross-24)+12)/(key+12))))
          let cells = horizontal
            ? CGFloat(max(min(columns,n.keys.count),Int(ceil(Double(n.keys.count)/Double(capacity)))))
            : ceil(CGFloat(n.keys.count)/CGFloat(min(columns,capacity)))
          return 24+cells*key+max(0,cells-1)*12
        }
        let across = max(1,Int(floor((max(0,cross-24)+12)/(key+12))))
        let cells = ceil(CGFloat(n.keys.count)/CGFloat(across))
        return 24+cells*key+max(0,cells-1)*12
      }
      if n.type == "keyboard" {
        let rows = SurfaceKeyboard.shared.rows(n,language:n.language == "auto" ? "en" : n.language,player:"en",page:"letters",shift:false).rows
        if horizontal { return (rows.map { $0.reduce(CGFloat(0)) { $0+$1.width } }.max() ?? 10)*44*unit }
        let total = rows.flatMap { $0 }.reduce(CGFloat(0)) { $0+($1.kind == "char" ? $1.width : min(1,$1.width)) }
        let compactRows = ceil(total/max(1,cross/(44*unit)))
        let count = min(CGFloat(rows.count),compactRows)
        return count*44*unit+CGFloat(max(0,count-1))*unit+4*unit
      }
      if n.type == "lcd" { return (horizontal ? 140 : n.quick == nil ? 54 : 104)*unit }
      if n.type == "canvas" || n.type == "trackpad" { return (horizontal ? 144 : 96)*unit }
      if n.type == "row" || n.type == "column" {
        if n.type == "row", !horizontal {
          // A narrow tool tray can use another column. Measure the row by the
          // height at which all its children's minimum widths fit together.
          // It is never lower than one whole key.
          var low = n.children.filter { $0.type == "keys" }.map { 24+keyMinimum($0) }.max() ?? 0
          var high = max(low,n.children.map { minimumSpan($0,horizontal:false,cross:cross) }.max() ?? 0)
          for _ in 0..<24 {
            let height = (low+high)/2
            let width = n.children.reduce(CGFloat(0)) { $0+minimumSpan($1,horizontal:true,cross:height) }+CGFloat(max(0,n.children.count-1))*n.gap
            if width <= cross { high=height } else { low=height }
          }
          return high
        }
        let spans = n.children.map { minimumSpan($0,horizontal:horizontal,cross:cross) }
        return (n.type == "row") == horizontal
          ? spans.reduce(0,+)+CGFloat(max(0,n.children.count-1))*n.gap : spans.max() ?? 0
      }
      return 0
    }
    func place(_ n: SurfaceNode, _ r: CGRect, _ path: [Int]) {
      if n.type == "row" || n.type == "column" {
        let horizontal = n.type == "row", length = horizontal ? r.width : r.height
        let free = max(0, length - n.gap * CGFloat(n.children.count - 1))
        let cross = horizontal ? r.height : r.width
        var spans = n.children.map { minimumSpan($0,horizontal:horizontal,cross:cross) }
        let minimum = spans.reduce(0,+)
        if minimum > free {
          spans = spans.map { $0*free/max(1,minimum) }
        } else {
          var rest = free-minimum
          let extras = n.children.enumerated().map { i,c in max(0,(c.size ?? 0)-spans[i]) }
          let requested = extras.reduce(0,+), fraction = min(1,rest/max(1,requested))
          for i in spans.indices { spans[i] += extras[i]*fraction }
          rest -= requested*fraction
          let flexible = n.children.indices.filter { n.children[$0].size == nil }
          let weight = flexible.reduce(CGFloat(0)) { $0+n.children[$1].weight }
          for i in flexible { spans[i] += rest*n.children[i].weight/max(0.001,weight) }
          // Paper already fills its aspect. Give unused width to the physical
          // tools beside it, so roomy phones also get larger palette keys.
          if horizontal, let paper = n.children.firstIndex(where:{ $0.type == "canvas" }) {
            let spare = max(0,spans[paper]-r.height*n.children[paper].aspect)
            let tools = n.children.indices.filter { n.children[$0].type == "keys" }
            if !tools.isEmpty {
              spans[paper] -= spare
              for i in tools { spans[i] += spare/CGFloat(tools.count) }
            }
          }
        }
        let used = spans.reduce(0,+)
        var at = (horizontal ? r.minX : r.minY) + max(0,free-used)/2
        for (i, c) in n.children.enumerated() {
          let span = spans[i]
          place(c, horizontal ? CGRect(x: at, y: r.minY, width: span, height: r.height) : CGRect(x: r.minX, y: at, width: r.width, height: span), path + [i])
          at += span + n.gap
        }
        return
      }
      guard n.type != "spacer" else { return }
      var rect = r, node = n
      // The paper's frame ends where the key trays beside it end.
      if n.type == "canvas" { let room = r.insetBy(dx: 9, dy: 9), w = min(room.width, room.height * n.aspect), h = w / n.aspect; rect = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h) }
      if n.type == "keys" {
        node.keyMinimum = keyMinimum(n)
        node.roomy = fit.squarePhone && n.shape == "screen"
        node.flows = node.roomy && desc.id.hasPrefix("deck/")
        if let columns = n.columns {
          let rows = ceil(CGFloat(n.keys.count)/CGFloat(columns))
          if min((r.width-24-CGFloat(columns-1)*12)/CGFloat(columns),(r.height-24-(rows-1)*12)/rows) < node.keyMinimum-0.01 { node.columns = nil }
        }
      }
      if n.type == "keyboard" || n.type == "lcd" { node.keyMinimum = 44*unit }
      parts.append(SurfacePart(node: node, rect: rect, path: path.map(String.init).joined(separator: ".")))
    }
    place(desc.root, content, [])
    let lcds = parts.indices.filter { parts[$0].node.type == "lcd" }
    if let top = lcds.map({ parts[$0].rect.minY }).min(),
      let chosen = lcds.filter({ parts[$0].rect.minY - top < 1 }).max(by: { parts[$0].rect.minX < parts[$1].rect.minX }) { parts[chosen].menu = true }
    return SurfaceLayout(content: content, parts: parts)
  }
  /// The body's edge around its parts.
  static let plateRoom = CGSize(width: 14, height: 13)
  static func plate(_ layout: SurfaceLayout) -> CGRect { layout.content.insetBy(dx:-plateRoom.width,dy:-plateRoom.height) }
  static func keyGrid(_ n: SurfaceNode, _ r: CGRect) -> [(key: SurfaceKey, rect: CGRect)] {
    guard !n.keys.isEmpty else { return [] }
    let inner = r.insetBy(dx: 12, dy: 12), count = n.keys.count, gap: CGFloat = 12
    var columns = n.columns ?? 1
    if n.columns == nil {
      var best: CGFloat = 0
      for c in 1...count { let rows = ceil(CGFloat(count) / CGFloat(c)), size = min((inner.width - gap * CGFloat(c - 1)) / CGFloat(c), (inner.height - gap * (rows - 1)) / rows); if size > best { best = size; columns = c } }
    }
    /// A roomy screen key: as big as its cell allows, up to a quarter taller than wide.
    func roomyKey(_ c: Int) -> CGSize {
      let rows = ceil(CGFloat(count) / CGFloat(c)), cell = (inner.width - gap * CGFloat(c - 1)) / CGFloat(c)
      let h = min((inner.height - gap * (rows - 1)) / rows, cell * 1.25)
      return CGSize(width: min(cell, h * 1.75), height: h)
    }
    if n.flows {
      let area = { (c: Int) -> CGFloat in let s = roomyKey(c); return s.width * s.height }
      if let best = (1...count).max(by: { area($0) < area($1) }), area(best) >= area(columns) * 1.1 { columns = best }
    }
    let rows = Int(ceil(Double(count) / Double(columns)))
    var cw = (inner.width - gap * CGFloat(columns - 1)) / CGFloat(columns), ch = (inner.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
    if n.shape == "round" { cw = min(cw, ch, max(n.keyMinimum,count == 1 ? 190 : 96)); ch = cw }
    else if n.shape == "screen" && n.roomy { let s = roomyKey(columns); cw = s.width; ch = s.height }
    else if n.shape == "screen" { ch = min(ch,cw*1.1); cw = min(cw,ch*1.75) }
    else if n.shape == "paddle" { ch = min(ch,max(n.keyMinimum,100)); cw = min(cw,ch*3.5) }
    else if n.shape == "tile" && count == 1 { ch = min(ch,cw*1.8) }
    else { ch = min(ch,cw,max(n.keyMinimum,132)); cw = min(cw,ch*(n.shape == "tile" ? 3.6 : n.keys.contains { $0.icon != nil } ? 1 : 1.9)) }
    let bx = inner.midX - (CGFloat(columns) * cw + gap * CGFloat(columns - 1)) / 2, by = inner.midY - (CGFloat(rows) * ch + gap * CGFloat(rows - 1)) / 2
    return n.keys.enumerated().map { i, key in
      let c = i % columns, row = i / columns, inRow = row == rows - 1 ? count - columns * (rows - 1) : columns
      return (key, CGRect(x: bx + CGFloat(columns - inRow) * (cw + gap) / 2 + CGFloat(c) * (cw + gap), y: by + CGFloat(row) * (ch + gap), width: cw, height: ch))
    }
  }
  static func keyTray(_ n: SurfaceNode, _ r: CGRect) -> CGRect {
    let grid = keyGrid(n, r); guard !grid.isEmpty else { return r }
    let cluster = grid.reduce(CGRect.null) { $0.union($1.rect) }
    return CGRect(x: max(r.minX, cluster.minX - 12), y: max(r.minY, cluster.minY - 12), width: min(r.width, cluster.width + 24), height: min(r.height, cluster.height + 24))
  }
  static func timerLeft(_ timer: SurfaceTimer, receivedAt: Double, now: Double) -> Double { max(0, timer.left - max(0, now - receivedAt)) }

  /// Validate the whole patch before changing any retained state. No control mapping can change.
  static func patched(_ raw: [String: Any], _ input: Any?) -> [String: Any]? {
    guard let patch = input as? [String: Any], let surface = patch["surface"] as? String,
      validPatchID(surface,60), surface == raw["id"] as? String,
      Set(patch.keys).isSubset(of:["surface","parts","keys"]),
      let bytes = try? JSONSerialization.data(withJSONObject:patch, options:.withoutEscapingSlashes), bytes.count <= 14000,
      let root = raw["root"] as? [String: Any] else { return nil }
    var counts: [String: [String: Int]] = ["parts":[:],"keys":[:]], budget = 160
    func visit(_ n: [String: Any], _ depth: Int) -> Bool {
      budget -= 1; guard depth <= 6, budget >= 0 else { return false }
      if n["type"] as? String == "lcd", let id = n["id"] { counts["parts",default:[:]][string(id,40),default:0] += 1 }
      if n["type"] as? String == "keys" {
        for (i,k) in (n["keys"] as? [[String: Any]] ?? []).prefix(32).enumerated() {
          budget -= 1; guard budget >= 0 else { return false }
          counts["keys",default:[:]][string(k["id"] is NSNull ? "key-\(i)" : k["id"] ?? "key-\(i)",40),default:0] += 1
        }
      }
      for child in (n["children"] as? [[String: Any]] ?? []).prefix(12) { if !visit(child,depth+1) { return false } }
      return true
    }
    guard visit(root,0) else { return nil }
    var targets = 0
    for group in ["parts","keys"] {
      guard let value = patch[group] else { continue }
      guard let entries = value as? [String: Any] else { return nil }
      for (id,value) in entries {
        targets += 1
        guard targets <= 160, validPatchID(id,40), counts[group]?[id] == 1, let fields = value as? [String: Any] else { return nil }
        for (field,value) in fields {
          let limits = group == "parts" ? ["title":80,"text":512,"sub":256] : ["label":96,"badge":12]
          let known = limits[field] != nil || (group == "parts" ? ["meter","flash"] : ["badgeTone","selected","disabled","color"]).contains(field)
          guard known else { return nil }
          if value is NSNull { continue }
          if let limit = limits[field] { guard let s = value as? String, s.utf16.count <= limit else { return nil } }
          else if ["selected","disabled"].contains(field) { guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil } }
          else if field == "badgeTone" { guard let s = value as? String, ["normal","alert","good"].contains(s) else { return nil } }
          else if field == "color" { guard color(value) != nil else { return nil } }
          else {
            guard let display = value as? [String: Any] else { return nil }
            for (name,v) in display {
              if field == "meter" {
                if name == "label" { guard let s = v as? String, s.utf16.count <= 24 else { return nil } }
                else if ["value","max"].contains(name) {
                  guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
                    n.doubleValue >= (name == "max" ? 1 : 0), n.doubleValue <= 1e9 else { return nil }
                } else { return nil }
              } else if name == "text" || name == "id" { guard let s = v as? String, s.utf16.count <= (name == "text" ? 120 : 40) else { return nil } }
              else if name == "tone" { guard let s = v as? String, tones.contains(s) else { return nil } }
              else { return nil }
            }
          }
        }
      }
    }
    func merge(_ target: [String: Any], _ fields: Any?) -> [String: Any] {
      var next = target
      for (key,value) in fields as? [String: Any] ?? [:] { if value is NSNull { next.removeValue(forKey:key) } else { next[key] = value } }
      return next
    }
    func apply(_ node: [String: Any]) -> [String: Any] {
      var n = node
      if n["type"] as? String == "lcd", let id = n["id"] { n = merge(n,(patch["parts"] as? [String: Any])?[string(id,40)]) }
      if let children = n["children"] as? [[String: Any]] { n["children"] = children.map(apply) }
      if n["type"] as? String == "keys", let keys = n["keys"] as? [[String: Any]] {
        n["keys"] = keys.enumerated().map { i,k in merge(k,(patch["keys"] as? [String: Any])?[string(k["id"] is NSNull ? "key-\(i)" : k["id"] ?? "key-\(i)",40)]) }
      }
      return n
    }
    var next = raw; next["root"] = apply(root)
    // Count bytes as the SDK does (JSON.stringify does not escape "/"; a data URL is full of them).
    guard let bytes = try? JSONSerialization.data(withJSONObject:next, options:.withoutEscapingSlashes), bytes.count <= 14000, normalize(next) != nil else { return nil }
    return next
  }
  private static func validPatchID(_ s: String, _ length: Int) -> Bool {
    (1...length).contains(s.utf16.count) && !["__proto__","constructor","prototype"].contains(s)
  }
}


/// Packing and touch geometry shared by paint, input and macOS geometry tests.
enum ControllerGeometry {
  static func inlineBadge(width: CGFloat, pillWidth: CGFloat, gap: CGFloat) -> Bool {
    width-pillWidth-gap >= max(24,width*0.45)
  }
  static func letterbox(_ rect: CGRect, aspect: CGFloat) -> CGRect {
    let width = min(rect.width,rect.height*aspect), height = width/aspect
    return CGRect(x:rect.midX-width/2,y:rect.midY-height/2,width:width,height:height)
  }
  struct WrappedText {
    var lines: [String], size: CGFloat, scaleX: CGFloat, lineHeight: CGFloat
    var height: CGFloat { CGFloat(lines.count) * lineHeight }
  }
  /// Words in a script written without spaces (Chinese, Japanese, Thai, Lao, Khmer, Myanmar)
  /// split at the system's line-break opportunities, so they wrap between whole graphemes.
  /// `glue` marks a piece that joins the one before it with no space. Other words stay whole.
  struct WrapUnit: Equatable { var text: String, glue: Bool }
  static func wrapUnits(_ paragraph: String) -> [WrapUnit] {
    paragraph.split(whereSeparator: { $0.isWhitespace }).flatMap { word -> [WrapUnit] in
      let piece = String(word)
      guard piece.unicodeScalars.contains(where: unspaced) else { return [WrapUnit(text: piece, glue: false)] }
      let ns = piece as NSString
      let tokenizer = CFStringTokenizerCreate(nil, ns, CFRange(location: 0, length: ns.length), kCFStringTokenizerUnitLineBreak, nil)
      var pieces: [String] = [], covered = 0
      while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
        let r = CFStringTokenizerGetCurrentTokenRange(tokenizer)
        guard r.location >= covered, r.length > 0 else { continue }
        // Anything the tokenizer skipped stays attached to the piece before it.
        if r.location > covered, !pieces.isEmpty { pieces[pieces.count - 1] += ns.substring(with: NSRange(location: covered, length: r.location - covered)) }
        pieces.append(ns.substring(with: NSRange(location: r.location, length: r.length)))
        covered = r.location + r.length
      }
      if covered < ns.length { if pieces.isEmpty { pieces = [piece] } else { pieces[pieces.count - 1] += ns.substring(from: covered) } }
      guard pieces.joined() == piece, !pieces.isEmpty else { return [WrapUnit(text: piece, glue: false)] }
      return pieces.enumerated().map { WrapUnit(text: $0.element, glue: $0.offset > 0) }
    }
  }
  private static func unspaced(_ s: Unicode.Scalar) -> Bool {
    switch s.value {
    case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x19E0...0x19FF,  // Thai, Lao, Myanmar, Khmer
         0x2E80...0x2FDF, 0x3000...0x30FF, 0x3100...0x312F, 0x31A0...0x31FF,  // CJK radicals, punctuation, kana, bopomofo
         0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x3134F: return true
    default: return false
    }
  }
  /// Greedy word wrapping, 5% size steps down to 60%, then horizontal fitting.
  static func fitWrappedText(_ input: String, width: CGFloat, height: CGFloat, size: CGFloat,
    maxLines: Int = Int.max, breakLongWords: Bool = false, least: CGFloat? = nil, measure: (String, CGFloat) -> CGFloat) -> WrappedText {
    var text = input.trimmingCharacters(in:.whitespacesAndNewlines)
    let width = max(0.01,width), height = max(0.01,height), base = min(size,height/1.2), minimum = min(base*0.6,least ?? base)
    if text.isEmpty { return WrappedText(lines:[],size:size,scaleX:1,lineHeight:size*1.2) }
    func wrap(_ size: CGFloat, _ room: CGFloat) -> [String] {
      text.components(separatedBy:"\n").flatMap { paragraph -> [String] in
        var lines: [String] = [], line = ""
        for unit in wrapUnits(paragraph) {
          let word = unit.text
          if breakLongWords && measure(word,size) > room {
            if !line.isEmpty { lines.append(line); line = "" }
            for character in word {
              let next = line+String(character)
              if !line.isEmpty && measure(next,size) > room { lines.append(line); line = String(character) }
              else { line = next }
            }
            continue
          }
          let next = line.isEmpty ? word : line+(unit.glue ? "" : " ")+word
          if !line.isEmpty && measure(next,size) > room { lines.append(line); line = word } else { line = next }
        }
        lines.append(line); return lines
      }
    }
    var s = base, lines: [String] = [], count = 1
    while true {
      count = max(1,min(maxLines,Int(floor((height+0.000001)/(s*1.2)))))
      lines = wrap(s,width)
      if lines.count <= count && lines.allSatisfy({ measure($0,s) <= width }) || s <= minimum { break }
      s = max(minimum,s-base*0.05)
    }
    var scaleX: CGFloat = 1
    if lines.count > count || lines.contains(where:{ measure($0,s) > width }) {
      let flat = text.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
      var lo = width, hi = max(width,measure(flat,s))
      if text.components(separatedBy:"\n").count > count { text = flat }
      for _ in 0..<36 {
        let mid = (lo+hi)/2, test = wrap(s,mid)
        if test.count <= count && test.allSatisfy({ measure($0,s) <= mid }) { hi = mid } else { lo = mid }
      }
      lines = wrap(s,hi+0.001)
      scaleX = min(1,width/max(hi,lines.map { measure($0,s) }.max() ?? 0))
    }
    return WrappedText(lines:lines,size:s,scaleX:scaleX,lineHeight:s*1.2)
  }
  struct Compact {
    var move: CGPoint, face: CGPoint, radius: CGFloat, lcd: CGRect, positions: [CGPoint?]
  }
  static func compact(width: CGFloat, height: CGFloat, side: CGFloat, bottom: CGFloat, positions ids: [Int]) -> Compact {
    let cy = (8 + height - bottom) / 2, edge = side + 10
    let face = CGPoint(x:width-edge-160,y:cy)
    let positions: [CGPoint?] = (0..<4).map { i in
      guard let index = ids.firstIndex(of:i) else { return nil }
      if ids.count == 1 { return face }
      if ids.count == 2 { return CGPoint(x:face.x+(index == 0 ? 70 : -70),y:cy+(index == 0 ? -62 : 62)) }
      return CGPoint(x:face.x+[0,96,0,-96][i],y:cy+[-96,0,96,0][i])
    }
    return Compact(move:CGPoint(x:edge+152,y:cy),face:face,radius:ids.count == 1 ? 76 : ids.count == 2 ? 62 : 50,
      lcd:CGRect(x:width/2-92,y:cy-116,width:184,height:88),positions:positions)
  }
  static func wheel(_ radius: CGFloat, designY: CGFloat, bezelBottom: CGFloat, floor: CGFloat, lock: CGFloat = 45) -> (radius: CGFloat, y: CGFloat, above: CGFloat, below: CGFloat) {
    let up = sin(min(90,16 + lock) * .pi / 180), down = sin(max(0,min(90,lock - 16)) * .pi / 180)
    func envelope(_ r: CGFloat) -> (CGFloat,CGFloat) { (max(r,up * (r + 20) + 18),max(r,down * (r + 20) + 18)) }
    let top = bezelBottom + 6, available = floor - top
    var lo: CGFloat = 0, hi = radius
    for _ in 0..<40 { let r = (lo + hi) / 2, e = envelope(r); if e.0 + e.1 <= available { lo = r } else { hi = r } }
    let original = envelope(radius), r = original.0 + original.1 <= available ? radius : lo, e = envelope(r)
    return (r,max(top + e.0,min(designY,floor - e.1)),e.0,e.1)
  }
  /// Grow into free space, dividing each gap once so neighbouring keys never share touch slop.
  static func touchRects(_ rects: [CGRect], minimum: CGFloat, bounds: CGRect, slop: CGFloat = 0) -> [CGRect] {
    let wanted = rects.map { r in CGRect(x:r.midX-max(r.width+2*slop,minimum)/2,y:r.midY-max(r.height+2*slop,minimum)/2,width:max(r.width+2*slop,minimum),height:max(r.height+2*slop,minimum)).intersection(bounds) }
    return wanted.enumerated().map { i,a in
      let r = rects[i]
      var left=a.minX, right=a.maxX, top=a.minY, bottom=a.maxY
      for (j,s) in rects.enumerated() where i != j {
        let b = wanted[j]
        if a.maxX <= b.minX || b.maxX <= a.minX || a.maxY <= b.minY || b.maxY <= a.minY { continue }
        let gx=max(s.minX-r.maxX,r.minX-s.maxX), gy=max(s.minY-r.maxY,r.minY-s.maxY)
        if gx >= 0 && (gy < 0 || gx >= gy) {
          if s.midX > r.midX { right=min(right,max(r.maxX,min(s.minX,(a.maxX+b.minX)/2))) } else { left=max(left,max(s.maxX,min(r.minX,(b.maxX+a.minX)/2))) }
        } else if gy >= 0 {
          if s.midY > r.midY { bottom=min(bottom,max(r.maxY,min(s.minY,(a.maxY+b.minY)/2))) } else { top=max(top,max(s.maxY,min(r.minY,(b.maxY+a.minY)/2))) }
        }
      }
      return CGRect(x:left,y:top,width:max(0,right-left),height:max(0,bottom-top))
    }
  }
}
