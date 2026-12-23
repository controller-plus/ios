import Foundation
import CoreGraphics

struct BoardKey: Equatable {
  var kind: String, text = "", width: CGFloat = 1, alt: [String] = []
  var id: String { kind + ":" + text }
}
struct KeyboardState: Codable, Equatable {
  struct Hangul: Codable, Equatable { var initial = "", medial = "", final = "" }
  var text = "", shift = false, hangul: Hangul?
  var recent = ""
  var displayValue: String { String((recent + value).suffix(64)) }
  var value: String { text + SurfaceKeyboard.hangulText(hangul) }
  mutating func commit() { text = value; hangul = nil }
}

/// The SDK's exported layouts are data, never system keyboard controls or an IME.
final class SurfaceKeyboard {
  struct Letter: Decodable { var t: String, a: [String]? }
  struct Page: Decodable { var lower: [[Letter?]], upper: [[Letter?]], pages: [String] }
  struct Layout: Decodable {
    var id: String, name: String, nativeName: String, script: String, direction: String
    var needsCandidates: Bool?, pages: [String: Page], digits: [[Letter?]]
  }
  struct Catalog: Decodable { var version: Int, layouts: [Layout] }
  static let shared = SurfaceKeyboard()
  let layouts: [Layout]
  private var byID: [String: Layout] = [:]
  private struct Indic { var consonants = Set<String>(), vowels = Set<String>(), signs: [String: String] = [:] }
  private var indic: [String: Indic] = [:], signScript: [String: String] = [:]
  private var kanaGroups: [[String]] = []
  init(data: Data? = nil) {
    let bundled = Bundle.main.url(forResource: "keyboards", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
    let catalog = (data ?? bundled).flatMap { try? JSONDecoder().decode(Catalog.self, from: $0) }
    layouts = catalog?.version == 1 ? catalog!.layouts : []
    byID = Dictionary(uniqueKeysWithValues: layouts.map { ($0.id.lowercased(), $0) })
    for l in layouts {
      if ["Deva", "Beng", "Orya", "Taml", "Telu", "Gujr", "Guru", "Knda", "Mlym"].contains(l.script) {
        var info = indic[l.script] ?? Indic()
        for k in l.pages["letters/letters"]?.lower.flatMap({ $0 }).compactMap({ $0 }) ?? [] where !Self.isMark(k.t) { info.consonants.insert(k.t) }
        for k in l.pages["letters/symbols"]?.lower.flatMap({ $0 }).compactMap({ $0 }) ?? [] {
          if !Self.isMark(k.t) {
            info.vowels.insert(k.t)
            for a in k.a ?? [] where Self.isMark(a) { info.signs[a] = "vowel" }
          } else {
            let ccc = k.t.unicodeScalars.first?.properties.canonicalCombiningClass.rawValue ?? 0
            info.signs[k.t] = ccc == 9 ? "virama" : ccc == 7 ? "nukta" : "mark"
          }
        }
        indic[l.script] = info
        for sign in info.signs.keys { signScript[sign] = l.script }
      }
      if l.id == "ja" {
        for page in ["letters/letters", "letters/symbols"] {
          for k in l.pages[page]?.lower.flatMap({ $0 }).compactMap({ $0 }) ?? [] {
            if let a = k.a, let cp = k.t.unicodeScalars.first?.value, (0x3041...0x30fa).contains(cp), cp != 0x309b { kanaGroups.append([k.t] + a) }
          }
        }
      }
    }
  }
  func preferredLayout(_ preferred: [String]) -> String {
    for tag in preferred {
      let id = layoutFor(tag)
      if id != "en" || tag.lowercased().prefix(while: { $0 != "-" && $0 != "_" }) == "en" { return id }
    }
    return "en"
  }
  func layoutFor(_ language: String?) -> String {
    let tag = (language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: "-").lowercased()
    if let exact = byID[tag] { return exact.id }
    let parts = tag.components(separatedBy: "-")
    guard var base = parts.first, base.range(of: "^[a-z]{2,3}$", options: .regularExpression) != nil,
      parts.dropFirst().allSatisfy({ $0.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) != nil }) else { return "en" }
    let core = parts.dropFirst().prefix { $0.count != 1 }, script = core.first { $0.range(of: "^[a-z]{4}$", options: .regularExpression) != nil }
    base = ["nb":"no", "nn":"no", "fil":"tl", "iw":"he", "in":"id", "sh":"sr", "yue":"zh", "mo":"ro"][base] ?? base
    if let region = core.first(where: { $0.count == 2 }), let regional = byID[base + "-" + region],
       script == nil || regional.script.lowercased() == script { return regional.id }
    if let s = script {
      if let exact = byID[base + "-" + s] { return exact.id }
      if base == "sr" { return s == "cyrl" ? "sr" : "en" }
      if base == "zh", ["hans", "hant", "hani", "latn"].contains(s) { return "zh" }
      if base == "ja", ["jpan", "hira", "kana"].contains(s) { return "ja" }
      if base == "ko", ["hang", "kore"].contains(s) { return "ko" }
      return byID[base]?.script.lowercased() == s ? byID[base]!.id : "en"
    }
    if base == "uz" { return "uz-Latn" }
    if parts[0] == "sh" { return "sr-Latn" }
    return byID[base]?.id ?? "en"
  }
  func languages(_ n: SurfaceNode, player: String) -> [String] {
    var result: [String] = []
    for id in [n.language != "auto" ? layoutFor(n.language) : nil, layoutFor(player), "en"].compactMap({ $0 }) where !result.contains(id) { result.append(id) }
    return result
  }
  func rows(_ n: SurfaceNode, language: String, player: String, page: String, shift: Bool) -> (rows: [[BoardKey]], rtl: Bool) {
    guard let l = byID[layoutFor(language).lowercased()] else { return ([], false) }
    if n.charset == "digits" {
      return ((["123", "456", "789"].map { $0.map { BoardKey(kind: "char", text: String($0)) } }) + [[BoardKey(kind: "delete"), BoardKey(kind: "char", text: "0"), BoardKey(kind: "enter")]], l.direction == "rtl")
    }
    // Exactly boardRows: the symbol page requests the exported text page, even in letters mode.
    let charset = page == "symbols" ? "text" : "letters"
    guard let p = l.pages[charset + "/" + page] ?? l.pages[charset + "/letters"] else { return ([], l.direction == "rtl") }
    let source = (shift ? p.upper : p.lower).map { $0.map { k in k.map { BoardKey(kind: "char", text: $0.t, alt: $0.a ?? []) } ?? BoardKey(kind: "gap") } }
    let table = source.filter { $0.count == 5 && $0.contains { $0.kind == "char" } }, kana = table.count >= 6
    var rows: [[BoardKey]]
    if kana { rows = (0..<5).map { i in table.map { $0[i] } } }
    else {
      rows = source.map { $0.filter { $0.kind == "char" } }.filter { !$0.isEmpty }
      guard !rows.isEmpty else { return ([], l.direction == "rtl") }
      if page != "symbols", n.charset == "text" { rows[rows.count - 1].insert(BoardKey(kind: "shift", width: 1.5), at: 0) }
      rows[rows.count - 1].append(BoardKey(kind: "delete", width: 1.5))
    }
    var bottom: [BoardKey] = []
    if n.charset == "text" || p.pages.count > 1 { bottom.append(BoardKey(kind: "page", width: 1.5)) }
    if languages(n, player: player).count > 1 { bottom.append(BoardKey(kind: "language", width: 1.2)) }
    if n.charset == "text" { bottom += [BoardKey(kind: "char", text: ","), BoardKey(kind: "space", width: 4.5), BoardKey(kind: "char", text: ".")] }
    if kana { bottom.append(BoardKey(kind: "delete", width: 1.5)) }
    bottom.append(BoardKey(kind: "enter", width: n.charset == "text" ? 2.2 : 4))
    rows.append(bottom)
    return (rows, l.direction == "rtl")
  }
  func keys(_ n: SurfaceNode, rect: CGRect, language: String, player: String, page: String, shift: Bool) -> [(key: BoardKey, rect: CGRect)] {
    let board = rows(n, language: language, player: player, page: page, shift: shift)
    var rows = board.rows.map { source -> [BoardKey] in
      var row = source
      var excess = row.reduce(CGFloat(0)) { $0+$1.width }-rect.width/max(1,n.keyMinimum)
      // A wide DELETE or SHIFT may give up its extra width before any letter
      // becomes smaller than a real key (notably Arabic on a 320-point phone).
      if n.keyMinimum > 0, excess > 0 {
        for i in row.indices where row[i].kind != "char" && row[i].width > 1 {
          let trim = min(row[i].width-1,excess); row[i].width -= trim; excess -= trim
        }
      }
      return row
    }
    if n.keyMinimum > 0 {
      let capacity = rect.width/n.keyMinimum, maxRows = max(1,Int(rect.height/n.keyMinimum))
      if rows.count > maxRows || rows.contains(where:{ $0.reduce(CGFloat(0)) { $0+$1.width } > capacity }) {
        // Dense alphabets keep every key. Repack their existing order only when
        // the usual rows cannot fit full-size keys in this controller.
        func pack(_ keys: [BoardKey]) -> [[BoardKey]] {
          var packed: [[BoardKey]] = [], row: [BoardKey] = [], used: CGFloat = 0
          for key in keys {
            if !row.isEmpty, used+key.width > capacity { packed.append(row); row = []; used = 0 }
            row.append(key); used += key.width
          }
          if !row.isEmpty { packed.append(row) }; return packed
        }
        let all = rows.flatMap { $0 }; rows = pack(all)
        if rows.count > maxRows {
          rows = pack(all.map { source in var key = source; if key.kind != "char" { key.width = min(1,key.width) }; return key })
        }
      }
    }
    guard !rows.isEmpty else { return [] }
    let units = rows.map { $0.reduce(CGFloat(0)) { $0 + $1.width } }.max() ?? 1
    var pad: CGFloat = 10, gap: CGFloat = 7
    if (rect.width-pad*2-gap*(units-1))/units < n.keyMinimum {
      gap = min(gap,max(0,rect.width-units*n.keyMinimum)/(units+1)); pad = min(pad,gap)
    }
    if n.keyMinimum > 0, (rect.height-pad*2-gap*CGFloat(rows.count-1))/CGFloat(rows.count) < n.keyMinimum {
      gap = min(gap,max(0,rect.height-CGFloat(rows.count)*n.keyMinimum)/CGFloat(rows.count+1)); pad = min(pad,gap)
    }
    let unit = max(1,(rect.width - pad * 2 - gap * (units - 1)) / units)
    let kh = min((rect.height - pad * 2 - gap * CGFloat(rows.count - 1)) / CGFloat(rows.count), unit * 1.4, 96)
    let top = rect.midY - (kh * CGFloat(rows.count) + gap * CGFloat(rows.count - 1)) / 2
    var out: [(key: BoardKey, rect: CGRect)] = []
    for (ri, row) in rows.enumerated() {
      let rowUnits = row.reduce(CGFloat(0)) { $0 + $1.width }, rowWidth = rowUnits * unit + gap * (rowUnits - 1)
      var x = rect.minX + (rect.width - rowWidth) / 2
      for k in board.rtl ? Array(row.reversed()) : row {
        let kw = k.width * unit + gap * (k.width - 1)
        out.append((k, CGRect(x: x, y: top + CGFloat(ri) * (kh + gap), width: kw, height: kh)))
        x += kw + gap
      }
    }
    return out
  }

  /// Painted alternate keys, anchored above the source key and clamped to the screen. They may lie
  /// over the LCD and the tray above the keyboard, as a phone keyboard's accents lie over what is
  /// above it, but never over a control in `avoid` (the two round keys beside the LCD): those must
  /// stay reachable while the chooser is open. The chooser slides sideways past them, in more and
  /// shorter rows when one long row cannot get past; with no clear place at all it stays centred.
  static func alternates(_ key: BoardKey, rect: CGRect, bounds: CGRect, minimum: CGFloat = 44, avoid: [CGRect] = []) -> [(key:BoardKey,rect:CGRect)] {
    var seen = Set<String>()
    let choices = key.alt.filter { !$0.isEmpty && $0 != key.text && seen.insert($0).inserted }
    guard !choices.isEmpty else { return [] }
    let gap: CGFloat = 6, margin: CGFloat = 8
    let size = min(max(minimum,rect.width),64,bounds.width-margin*2)
    let widest = max(1,min(choices.count,Int((bounds.width-margin*2+gap)/(size+gap))))
    func place(_ columns: Int) -> (columns: Int, x: CGFloat, y: CGFloat, clear: Bool) {
      let rows = Int(ceil(Double(choices.count)/Double(columns))), width = CGFloat(columns)*(size+gap)-gap, height = CGFloat(rows)*(size+gap)-gap
      let left = bounds.minX+margin, right = bounds.maxX-margin-width
      let x = max(left,min(right,rect.midX-width/2))
      // Two gaps above its key, in the arithmetic this has always used: nothing reserved, nothing moves.
      let y = max(bounds.minY+margin,min(bounds.maxY-margin-CGFloat(rows)*(size+gap)+gap,rect.minY-gap-CGFloat(rows)*(size+gap)))
      func blocked(_ at: CGFloat) -> Bool { avoid.contains { at < $0.maxX+gap && at+width > $0.minX-gap && y < $0.maxY+gap && y+height > $0.minY-gap } }
      if !blocked(x) { return (columns,x,y,true) }
      // Just left or just right of a reserved control, whichever clear place is nearest.
      let sides = avoid.flatMap { [$0.minX-gap-width,$0.maxX+gap] }.filter { $0 >= left && $0 <= right && !blocked($0) }
      guard let first = sides.first else { return (columns,x,y,false) }
      return (columns,sides.dropFirst().reduce(first) { abs($1-x) < abs($0-x) ? $1 : $0 },y,true)
    }
    var spot = place(widest)
    for columns in stride(from:widest-1,through:1,by:-1) where !spot.clear { let next = place(columns); if next.clear { spot = next } }
    return choices.enumerated().map { i,text in (BoardKey(kind:"char",text:text),CGRect(x:spot.x+CGFloat(i%spot.columns)*(size+gap),y:spot.y+CGFloat(i/spot.columns)*(size+gap),width:size,height:size)) }
  }
  /// How much of `old` (in UTF-16 units) `new` keeps at its start, in whole characters: an editor
  /// replaces only what a key changed, never half a character (an emoji, a Hangul block), so the
  /// text around it keeps its letter forms.
  static func keptPrefix(_ old: String, _ new: String) -> Int {
    var kept = 0
    for (a, b) in zip(old, new) {
      guard a.utf16.elementsEqual(b.utf16) else { break }
      kept += a.utf16.count
    }
    return kept
  }
  static func edit(before: String, after: String) -> [String:Any] {
    let a = Array(before), b = Array(after); var index = 0
    while index < a.count && index < b.count && a[index] == b[index] { index += 1 }
    return ["deleteBefore":a.count-index,"text":String(b.dropFirst(index))]
  }
  func live(_ state: KeyboardState, _ key: BoardKey) -> (KeyboardState, [String:Any]?) {
    if ["enter","Tab","Escape","ArrowLeft","ArrowRight","ArrowUp","ArrowDown"].contains(key.kind) { var next = KeyboardState();next.recent = state.displayValue;return (next,["key":key.kind == "enter" ? "Enter" : key.kind]) }
    var next = apply(state,key,maxLength:256)
    let delta = Self.edit(before:state.value,after:next.value), deleted = delta["deleteBefore"] as! Int, added = delta["text"] as! String
    next.text = String(next.text.suffix(64))
    if key.kind == "delete" && state.value.isEmpty { next.recent = String(state.recent.dropLast()) }
    if key.kind == "delete" && added.isEmpty { return (next,["key":"Backspace"]) }
    return (next, deleted > 0 || !added.isEmpty ? delta : nil)
  }

  static func cp(_ n: UInt32) -> String { UnicodeScalar(n).map(String.init) ?? "" }
  static let initials = [0x3131,0x3132,0x3134,0x3137,0x3138,0x3139,0x3141,0x3142,0x3143,0x3145,0x3146,0x3147,0x3148,0x3149,0x314a,0x314b,0x314c,0x314d,0x314e].map { cp(UInt32($0)) }
  static let medials = (0x314f...0x3163).map { cp(UInt32($0)) }
  static let finals = [""] + [0x3131,0x3132,0x3133,0x3134,0x3135,0x3136,0x3137,0x3139,0x313a,0x313b,0x313c,0x313d,0x313e,0x313f,0x3140,0x3141,0x3142,0x3144,0x3145,0x3146,0x3147,0x3148,0x314a,0x314b,0x314c,0x314d,0x314e].map { cp(UInt32($0)) }
  static let medialPairs: [String: String] = makePairs([[0x3157,0x314f,0x3158],[0x3157,0x3150,0x3159],[0x3157,0x3163,0x315a],[0x315c,0x3153,0x315d],[0x315c,0x3154,0x315e],[0x315c,0x3163,0x315f],[0x3161,0x3163,0x3162]])
  static let finalPairs: [String: String] = makePairs([[0x3131,0x3145,0x3133],[0x3134,0x3148,0x3135],[0x3134,0x314e,0x3136],[0x3139,0x3131,0x313a],[0x3139,0x3141,0x313b],[0x3139,0x3142,0x313c],[0x3139,0x3145,0x313d],[0x3139,0x314c,0x313e],[0x3139,0x314d,0x313f],[0x3139,0x314e,0x3140],[0x3142,0x3145,0x3144]])
  static let koreanShift = Dictionary(uniqueKeysWithValues: [[0x3142,0x3143],[0x3148,0x3149],[0x3137,0x3138],[0x3131,0x3132],[0x3145,0x3146],[0x3150,0x3152],[0x3154,0x3156]].map { (cp(UInt32($0[0])), cp(UInt32($0[1]))) })
  private static func makePairs(_ triples: [[UInt32]]) -> [String: String] { Dictionary(uniqueKeysWithValues: triples.map { (cp($0[0]) + cp($0[1]), cp($0[2])) }) }
  private static func split(_ value: String, _ pairs: [String: String]) -> [String]? { pairs.first { $0.value == value }.map { $0.key.map(String.init) } }
  static func hangulText(_ h: KeyboardState.Hangul?) -> String {
    guard let h else { return "" }
    if let i = initials.firstIndex(of: h.initial), let m = medials.firstIndex(of: h.medial), let f = finals.firstIndex(of: h.final) { return cp(UInt32(0xac00 + (i * 21 + m) * 28 + f)) }
    return !h.initial.isEmpty ? h.initial : !h.medial.isEmpty ? h.medial : h.final
  }
  private static func jamo(_ text: String) -> String? {
    guard text.unicodeScalars.count == 1, let cp = text.unicodeScalars.first?.value else { return nil }
    if (0x1100..<0x1113).contains(cp) { return initials[Int(cp - 0x1100)] }
    if (0x1161..<0x1176).contains(cp) { return medials[Int(cp - 0x1161)] }
    if (0x11a8..<0x11c3).contains(cp) { return finals[Int(cp - 0x11a7)] }
    return initials.contains(text) || medials.contains(text) || finals.contains(text) ? text : nil
  }
  private static func typeJamo(_ s: inout KeyboardState, _ letter: String) {
    let vowel = medials.contains(letter)
    guard var h = s.hangul else {
      if !vowel && !initials.contains(letter) { s.text += letter }
      else { s.hangul = vowel ? .init(medial: letter) : .init(initial: letter) }
      return
    }
    if vowel {
      if !h.final.isEmpty {
        let parts = split(h.final, finalPairs) ?? ["", h.final]
        h.final = parts[0]; s.hangul = h; s.commit(); s.hangul = .init(initial: parts[1], medial: letter)
      } else if h.medial.isEmpty { h.medial = letter; s.hangul = h }
      else if let combined = medialPairs[h.medial + letter] { h.medial = combined; s.hangul = h }
      else { s.commit(); s.hangul = .init(medial: letter) }
    } else if !h.initial.isEmpty && !h.medial.isEmpty && h.final.isEmpty && finals.contains(letter) { h.final = letter; s.hangul = h }
    else if let combined = finalPairs[h.final + letter], !h.final.isEmpty { h.final = combined; s.hangul = h }
    else { s.commit(); if initials.contains(letter) { s.hangul = .init(initial: letter) } else { s.text += letter } }
  }
  private static func erase(_ s: inout KeyboardState) {
    if var h = s.hangul {
      if !h.final.isEmpty { h.final = split(h.final, finalPairs)?.first ?? ""; s.hangul = h }
      else if !h.medial.isEmpty { h.medial = split(h.medial, medialPairs)?.first ?? ""; s.hangul = h.initial.isEmpty && h.medial.isEmpty ? nil : h }
      else { s.hangul = nil }
    } else { s.text = String(s.text.dropLast()) }
  }
  private func modifyKana(_ text: String, _ modifier: String) -> String {
    guard let last = text.last.map(String.init)?.precomposedStringWithCanonicalMapping,
      let group = kanaGroups.first(where: { $0.contains(last) }), let index = group.firstIndex(of: last) else { return text }
    var replacement: String
    if modifier == Self.cp(0x309c) {
      guard group.count == 3, let base = group[0].unicodeScalars.first?.value, [0x306f,0x3072,0x3075,0x3078,0x307b,0x30cf,0x30d2,0x30d5,0x30d8,0x30db].contains(base) else { return text }
      replacement = last == group[2] ? group[0] : group[2]
    } else { replacement = group[(index + 1) % group.count] }
    return String(text.dropLast()) + replacement
  }
  private static func isMarkScalar(_ scalar: UnicodeScalar) -> Bool { [.nonspacingMark, .spacingMark, .enclosingMark].contains(scalar.properties.generalCategory) }
  private static func isMark(_ text: String) -> Bool { text.unicodeScalars.first.map(isMarkScalar) ?? false }
  private static func isLetterScalar(_ scalar: UnicodeScalar) -> Bool { [.uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter].contains(scalar.properties.generalCategory) }
  private static func isLetter(_ text: String) -> Bool { text.unicodeScalars.contains(where: isLetterScalar) }
  private func attachIndic(_ text: String, _ sign: String, _ info: Indic, _ kind: String) -> String {
    let points = text.unicodeScalars.map(String.init)
    var baseIndex = points.count - 1
    while baseIndex >= 0 && Self.isMark(points[baseIndex]) { baseIndex -= 1 }
    guard baseIndex >= 0 else { return text }
    let base = points[baseIndex]
    guard info.consonants.contains(base) || (kind == "mark" && info.vowels.contains(base)) else { return text }
    var tail = Array(points.dropFirst(baseIndex + 1))
    if kind == "vowel" || kind == "virama" {
      tail.removeAll { ["vowel", "virama"].contains(info.signs[$0] ?? "") }
      let nukta = tail.filter { info.signs[$0] == "nukta" }, other = tail.filter { info.signs[$0] != "nukta" }
      if kind == "virama" && !other.isEmpty { return text }
      tail = nukta + [sign] + other
    } else if kind == "nukta" { tail = [sign] + tail.filter { info.signs[$0] != "nukta" } }
    else { if tail.contains(where: { info.signs[$0] == "virama" }) { return text }; tail = tail.filter { info.signs[$0] != "mark" } + [sign] }
    return points.prefix(baseIndex).joined() + ([base] + tail).joined().precomposedStringWithCanonicalMapping
  }
  private func append(_ state: inout KeyboardState, _ text: String) {
    if let letter = Self.jamo(text) { Self.typeJamo(&state, letter); return }
    state.commit()
    if [Self.cp(0x309b), Self.cp(0x309c)].contains(text) { state.text = modifyKana(state.text, text) }
    else if let script = signScript[text], let info = indic[script], let kind = info.signs[text] { state.text = attachIndic(state.text, text, info, kind) }
    else if Self.isMark(text) {
      let last = state.text.unicodeScalars.reversed().first { !Self.isMarkScalar($0) }
      let thai = text.unicodeScalars.first.map { (0x0e00...0x0e7f).contains($0.value) } ?? false
      if let last, Self.isLetterScalar(last), !thai || (0x0e00...0x0e7f).contains(last.value) { state.text += text }
    } else { state.text += text }
  }
  static func upper(_ text: String, turkic: Bool = false) -> String {
    if text == cp(0x00df) { return cp(0x1e9e) }
    // Unicode's own mapping, as Android and the browser use, except Turkish and Azeri's dotted
    // I. On iOS 27, Foundation's English uppercasing drops the Greek accent: ά became Α, not Ά.
    let mapped = turkic ? text.uppercased(with: Locale(identifier: "tr")) : text.uppercased()
    return mapped.count == 1 ? mapped : text
  }
  func apply(_ state: KeyboardState, _ key: BoardKey, maxLength: Int = 48) -> KeyboardState {
    var next = state
    if key.kind == "shift" { next.shift.toggle(); return next }
    if key.kind == "delete" { Self.erase(&next); return next }
    if ["enter", "page", "language"].contains(key.kind) { next.commit(); next.shift = false; return next }
    var text = key.kind == "space" ? " " : key.kind == "char" ? key.text : ""
    guard !text.isEmpty else { return next }
    let letter = Self.isLetter(text)
    if next.shift && letter { text = Self.koreanShift[text] ?? Self.upper(text, turkic: key.alt.contains(Self.cp(0x130))) }
    append(&next, text)
    if next.value.count > max(0, maxLength) && next.value.count > state.value.count { return state }
    if letter && next.value != state.value { next.shift = false }
    return next
  }
}
