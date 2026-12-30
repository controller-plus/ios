import UIKit
import XCTest
@testable import ControllerPlus

/// Your own colour for each part of a look, Glossy or Matte, and the light rim (LookColour),
/// against the browser's results: tests/look-colour-vectors.json is the SDK's
/// testing/look-colour-vectors.json. The maths must be the browser's byte for byte on the browser's
/// own colours; this app's finish colours, some of them computed in floating point, must be the
/// browser's within a level.
final class LookColourTests: XCTestCase {
  static let vectors: [String: Any] = {
    let url = Bundle(for: LookColourTests.self).url(forResource: "look-colour-vectors", withExtension: "json")
      ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("look-colour-vectors.json")
    return (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
  }()
  static func list(_ key: String) -> [[String: Any]] { vectors[key] as? [[String: Any]] ?? [] }
  /// The largest difference of any channel (alpha included) between two lists of colours. An opaque
  /// colour may be written with its alpha (Pop Camo's pattern is "#5c50bbff" in the catalogue).
  static func apart(_ a: [String], _ b: [String]) -> Double {
    guard a.count == b.count else { return 255 }
    func opaque(_ c: String) -> String { c.utf8.count == 9 && c.hasSuffix("ff") ? String(c.prefix(7)) : c }
    return zip(a.map(opaque), b.map(opaque)).map { x, y in
      guard x.utf8.count == y.utf8.count else { return 255.0 }
      return (0..<(x.utf8.count == 9 ? 4 : 3)).map { abs(LookColour.channel(x, $0) - LookColour.channel(y, $0)) }.max() ?? 0
    }.max() ?? 0
  }

  func testTheMathsIsTheBrowsersByteForByte() {
    let slots = Self.list("slots"), random = Self.list("random")
    XCTAssertGreaterThan(slots.count, 1000); XCTAssertEqual(random.count, 160)
    var wrong = [String]()
    for v in slots + random {
      let set = v["set"] as! [String], target = v["target"] as! String, out = v["out"] as! [String]
      let mine = LookColour.recolourSet(set, target)
      if mine != out { wrong.append("\(v["look"] ?? "random") \(v["slot"] ?? "") \(target): \(mine) for \(out)") }
    }
    XCTAssertTrue(wrong.isEmpty, wrong.prefix(20).joined(separator: "\n"))
  }
  func testThePickersColoursAreTheBrowsers() {
    let rows = Self.list("hsl")
    XCTAssertEqual(rows.count, 128)
    for v in rows {
      if let hsl = v["hsl"] as? [Int] { XCTAssertEqual(LookColour.hsl(v["colour"] as! String), hsl, v["colour"] as! String) }
      else { XCTAssertEqual(LookColour.hexOfHsl(v["h"] as! Int, v["s"] as! Int, v["l"] as! Int), v["colour"] as! String) }
    }
    XCTAssertEqual(LookColour.stepBar(.hue, [359, 50, 50], 1), [0, 50, 50])
    XCTAssertEqual(LookColour.stepBar(.hue, [0, 50, 50], -5), [355, 50, 50])
    XCTAssertEqual(LookColour.stepBar(.strength, [10, 99, 50], 5), [10, 100, 50])
    XCTAssertEqual(LookColour.stepBar(.light, [10, 50, 1], -5), [10, 50, 0])
  }
  func testTheMatteGrainIsTheBrowsersTile() throws {
    let grain = try XCTUnwrap(Self.vectors["grain"] as? [String: Any]), tile = LookColour.grainTile()
    var hash: UInt32 = 0x811c9dc5, alpha = 0
    for b in tile { hash ^= UInt32(b); hash = hash &* 0x01000193 }
    for i in stride(from: 3, to: tile.count, by: 4) { alpha += Int(tile[i]) }
    XCTAssertEqual(LookColour.grainSize, grain["size"] as? Int); XCTAssertEqual(Int(LookColour.grainSeed), grain["seed"] as? Int)
    XCTAssertEqual(LookColour.grainAmplitude, grain["amplitude"] as? Int)
    XCTAssertEqual(Int(hash), grain["hash"] as? Int); XCTAssertEqual(alpha, grain["alphaSum"] as? Int)
    XCTAssertEqual(Array(tile.prefix(32)).map(Int.init), grain["first"] as? [Int])
    XCTAssertEqual(tile, LookColour.grainTile(), "the same every time: it never flickers")
    XCTAssertNotNil(LookColour.grainImage)
  }
  func testEveryFinishsSlotsAreTheBrowsersWithinALevel() {
    var worst = 0.0, where_ = ""
    for v in Self.list("slots") where (v["target"] as? String) == "#3d6bff" {
      let id = v["look"] as! String, slot = v["slot"] as! String, set = v["set"] as! [String]
      let mine = PadTheme.named(id).slotSet(slot), d = Self.apart(mine, set.map { $0.lowercased() })
      if d > worst { worst = d; where_ = "\(id) \(slot): \(mine) for \(set)" }
    }
    XCTAssertLessThanOrEqual(worst, 1, where_)
  }
  /// The logo's + (LookColour.plusColour): the browser's rule and threshold, and the browser's plus
  /// on every finish as designed and on each sample body (within a level: the print may sit a level
  /// from the browser's).
  @MainActor func testThePlusIsTheBrowsersOnEveryFinishAndBody() throws {
    let pluses = try XCTUnwrap(Self.vectors["pluses"] as? [String: Any])
    XCTAssertEqual(LookColour.plusRed, pluses["red"] as? String); XCTAssertEqual(LookColour.plusNear, pluses["near"] as? Double)
    let bodies = try XCTUnwrap(pluses["bodies"] as? [String]), looks = try XCTUnwrap(pluses["looks"] as? [[String: Any]])
    XCTAssertEqual(looks.count, PadTheme.all.count)
    var worst = 0.0, at = ""
    for v in looks {
      let id = v["look"] as! String, want = v["plus"] as! [String]
      for (i, body) in ([nil] + bodies.map { Optional($0) }).enumerated() {
        let t = body.map { PadTheme.named(id).recoloured(["body": $0]) } ?? PadTheme.named(id), mine = LookColour.plusColour(t).lookHex
        let d = Self.apart([mine], [want[i].lowercased()])
        if d > worst { worst = d; at = "\(id) \(body ?? "as designed"): \(mine) for \(want[i])" }
      }
    }
    XCTAssertLessThanOrEqual(worst, 1, at)
    // Camo's plus is its print; a red Classic or Chrome takes the print for its red plus.
    XCTAssertEqual(LookColour.plusColour(PadTheme.named("camo")).lookHex, PadTheme.named("camo").print.lookHex)
    for id in ["classic", "chrome"] {
      let red = PadTheme.named(id).recoloured(["body": "#e5484d"])
      XCTAssertEqual(LookColour.plusColour(red).lookHex, red.print.lookHex, "\(id): a red body turns the red plus to the print")
    }
    // A mix draws the print, or the player's own accent.
    var mix = ControllerLook(body: "camo", buttons: "classic", screen: "paper", effect: "none")
    XCTAssertTrue(mix.theme.mixed)
    XCTAssertEqual(LookColour.plusColour(mix.theme).lookHex, mix.theme.print.lookHex)
    mix.colours = ",,,#ffd23f"
    XCTAssertEqual(LookColour.plusColour(mix.theme).lookHex, "#ffd23f")
  }
  /// The gloss sweep's numbers and sample bands (LookTilt.sweep) are the browser's.
  func testTheSweepIsTheBrowsers() throws {
    let sweep = try XCTUnwrap(Self.vectors["sweep"] as? [String: Any])
    XCTAssertEqual(LookTilt.sweepLead, sweep["lead"] as? CGFloat); XCTAssertEqual(LookTilt.sweepHalf, sweep["half"] as? CGFloat)
    XCTAssertEqual(LookTilt.sweepDrop, sweep["drop"] as? CGFloat)
    XCTAssertEqual(LookTilt.sweepPeriod * 1000, sweep["period"] as? Double); XCTAssertEqual(LookTilt.sweepCrystalPeriod * 1000, sweep["crystalPeriod"] as? Double)
    XCTAssertEqual(LookTilt.sweepAlpha, sweep["alpha"] as? Int); XCTAssertEqual(LookTilt.sweepCrystalAlpha, sweep["crystalAlpha"] as? Int)
    XCTAssertEqual(LookTilt.sweepTint, sweep["tint"] as? String); XCTAssertEqual(LookTilt.sweepAfterglowTint, sweep["afterglowTint"] as? String)
    let bands = try XCTUnwrap(sweep["bands"] as? [[String: Any]])
    XCTAssertEqual(bands.count, 6)
    for b in bands {
      let fx = try XCTUnwrap(PadTheme.FX(rawValue: b["fx"] as! String)), from = b["from"] as! [Double], to = b["to"] as! [Double]
      let mine = LookTilt.sweep((b["time"] as! Double) / 1000, width: b["width"] as! CGFloat, light: LookLight(mx: b["mx"] as! CGFloat, my: b["my"] as! CGFloat), fx: fx)
      XCTAssertEqual(mine.from.x, from[0], accuracy: 1e-6); XCTAssertEqual(mine.from.y, from[1], accuracy: 1e-6)
      XCTAssertEqual(mine.to.x, to[0], accuracy: 1e-6); XCTAssertEqual(mine.to.y, to[1], accuracy: 1e-6)
      XCTAssertEqual(mine.tint, b["tint"] as? String); XCTAssertEqual(mine.alpha, b["alpha"] as? Int)
    }
  }
  func testEveryFinishsRimIsTheBrowsers() {
    let rims = Self.list("rims")
    XCTAssertEqual(rims.count, PadTheme.all.count)
    for v in rims {
      let id = v["look"] as! String, rim = LookColour.rim(PadTheme.named(id))
      XCTAssertEqual(rim.top, v["top"] as? String, id); XCTAssertEqual(rim.bottom, v["bottom"] as? String, id)
      XCTAssertEqual(rim.width, v["width"] as! Double, accuracy: 0.002, id); XCTAssertEqual(rim.soft, v["soft"] as! Double, accuracy: 0.002, id)
    }
    // The four dark looks that met the glow now have the whole rim; the light ones none.
    for id in ["urban-camo", "gunmetal", "night-camo", "black-gold"] { XCTAssertEqual(LookColour.rim(PadTheme.named(id)).width, 3, id) }
    for id in ["classic", "snow", "sand", "camo", "cube", "cherry", "lagoon"] { XCTAssertEqual(LookColour.rim(PadTheme.named(id)).width, 0, id) }
    XCTAssertEqual(LookColour.glowEdge, "#3b3b44")
  }
  /// The rim maths on the browser's own shell colours: the same rim to the byte, whatever the
  /// app's own catalogue rounds. Every look, and every recoloured theme the vectors carry.
  func testEveryRimFromTheBrowsersShellIsTheBrowsers() {
    func shell(_ s: [String: Any]) -> LookColour.Shell {
      let texture: PadTheme.Texture = ["metal": .metal, "camo": .camo, "digital": .digital][s["texture"] as! String] ?? .none
      return LookColour.Shell(top: s["top"] as! String, bottom: s["bottom"] as! String, bumper: s["bumper"] as! String,
        split: s["split"] as! [String], texture: texture, pattern: s["pattern"] as! [String])
    }
    let rims = Self.list("rims").map { ($0["look"] as! String, $0) } + Self.list("themes").map { ("\($0["look"]!) \($0["colours"]!)", $0["rim"] as! [String: Any]) }
    XCTAssertEqual(rims.count, PadTheme.all.count + 84)
    var wide = 0
    for (name, v) in rims {
      let rim = LookColour.rim(shell(v["shell"] as! [String: Any]))
      XCTAssertEqual(rim.top, v["top"] as? String, name); XCTAssertEqual(rim.bottom, v["bottom"] as? String, name)
      XCTAssertEqual(rim.width, v["width"] as! Double, accuracy: 1e-9, name); XCTAssertEqual(rim.soft, v["soft"] as! Double, accuracy: 1e-9, name)
      if rim.width > 0 { wide += 1 }
    }
    XCTAssertGreaterThan(wide, 10)
  }
  @MainActor func testAShellOfYourOwnColourHasThePlainGlow() {
    let slate = ControllerLook.matched("slate")
    XCTAssertEqual(BodyGlow.color(slate.theme).lookHex, "#393944", "designed Slate keeps its shift")
    var own = slate; own.colours = "#4b4c55,,,"
    XCTAssertEqual(BodyGlow.color(own.theme).lookHex, "#41414c")
    var mixed = slate; mixed.buttons = "classic"
    XCTAssertEqual(BodyGlow.color(mixed.theme).lookHex, "#393944", "a mix keeps its body's shift")
    mixed.colours = "#4b4c55,,,"
    XCTAssertEqual(BodyGlow.color(mixed.theme).lookHex, "#41414c", "until the body is your own")
    var keys = slate; keys.colours = ",#3d6bff,,"
    XCTAssertEqual(BodyGlow.color(keys.theme).lookHex, "#393944", "other slots leave the body as designed")
  }
  func testRecolouredThemesAreTheBrowsersWithinALevel() {
    let themes = Self.list("themes")
    XCTAssertEqual(themes.count, 84)
    // The apps derive dish, recess, rubber and bumper themselves, a level from the browser's rounding
    // at most; recolouring near the edge of the colours a screen can show can double that.
    var worst = 0.0, where_ = "", worstDerived = 0.0, whereDerived = "", inks = [String]()
    let derived: Set<String> = ["dish", "recess", "rubber", "bumper"]
    for v in themes {
      let id = v["look"] as! String, colours = v["colours"] as! [String: String], want = v["theme"] as! [String: Any]
      let t = PadTheme.named(id).recoloured(colours)
      let mine: [String: [String]] = ["top": [t.bodyTop.lookHexAlpha], "bottom": [t.bodyBottom.lookHexAlpha], "bumper": [t.bumper.lookHexAlpha],
        "dish": [t.dish.lookHexAlpha], "recess": [t.dpadRecess.lookHexAlpha], "rubber": [t.rubber.lookHexAlpha], "buttons": t.buttons.map(\.lookHexAlpha),
        "dpad": [t.dpad.lookHexAlpha], "stick": [t.stick.lookHexAlpha], "accent": [t.plusHex], "accents": t.accent.map(\.lookHexAlpha)]
      for (key, got) in mine {
        let theirs: [String]
        if let one = want[key] as? String { theirs = [one] } else if let many = want[key] as? [String] { theirs = many } else { continue }
        let d = Self.apart(got, theirs.map { $0.lowercased() }), at = "\(id) \(colours) \(key): \(got) for \(theirs)"
        if derived.contains(key) { if d > worstDerived { worstDerived = d; whereDerived = at } } else if d > worst { worst = d; where_ = at }
      }
      // Ink and seams are black or white, chosen the same way.
      if let labels = want["labels"] as? [String], labels.map({ $0.lowercased() }) != t.labels.map(\.lookHex) { inks.append("\(id) labels \(t.labels.map(\.lookHex)) for \(labels)") }
      // The designed print can sit a level from the browser's (its middle colour is not rounded here).
      if let print = want["print"] as? String, Self.apart([t.print.lookHex], [print.lowercased()]) > 1 { inks.append("\(id) print \(t.print.lookHex) for \(print)") }
      if let pattern = want["pattern"] as? [String] {
        let d = Self.apart((t.pattern ?? []).map(\.lookHexAlpha), pattern.map { $0.lowercased() })
        if d > worst { worst = d; where_ = "\(id) \(colours) pattern" }
      }
      if let rims = want["buttonRims"] as? [Any] { let theirs = rims.map { ($0 as? String)?.lowercased() }; if theirs != t.buttonRims.map({ $0?.lookHex }) { inks.append("\(id) seams \(t.buttonRims.map { $0?.lookHex }) for \(theirs)") } }
      let rim = v["rim"] as! [String: Any], mineRim = LookColour.rim(t)
      XCTAssertEqual(mineRim.top, rim["top"] as? String, id); XCTAssertEqual(mineRim.width, rim["width"] as! Double, accuracy: 0.002, id)
    }
    XCTAssertLessThanOrEqual(worst, 1, where_)
    XCTAssertLessThanOrEqual(worstDerived, 2, whereDerived)
    XCTAssertTrue(inks.isEmpty, inks.prefix(12).joined(separator: "\n"))
  }
  @MainActor func testLooksCarryColoursAndASurfaceAndBothNeedPro() throws {
    let classic = ControllerLook.matched("classic")
    XCTAssertEqual(classic.colours, ""); XCTAssertEqual(classic.surface, "glossy"); XCTAssertFalse(classic.needsPro)
    var matte = classic; matte.surface = "matte"; XCTAssertTrue(matte.needsPro); XCTAssertEqual(matte.finish, "classic")
    var blue = classic; blue.colours = "#3d6bff,,,"; XCTAssertTrue(blue.needsPro); XCTAssertEqual(blue.finish, "classic")
    XCTAssertTrue(matte.theme.matte); XCTAssertFalse(classic.theme.matte)
    XCTAssertEqual(blue.theme.bodyTop.lookHex, "#3d6bff")
    // A look saved before colours and surfaces existed reads as its own colours, Glossy.
    let camoLook = ControllerLook.matched("camo"), four = ["body": camoLook.body, "buttons": camoLook.buttons, "screen": camoLook.screen, "effect": camoLook.effect]
    let old = try JSONDecoder().decode(ControllerLook.self, from: JSONSerialization.data(withJSONObject: four))
    XCTAssertEqual(old, .matched("camo")); XCTAssertTrue(old.valid)
    let saved = try JSONDecoder().decode(ControllerLook.self, from: JSONEncoder().encode(blue))
    XCTAssertEqual(saved, blue)
    XCTAssertFalse(ControllerLook.valid("look-colours", "#3d6bff")); XCTAssertFalse(ControllerLook.valid("look-surface", "satin"))
    XCTAssertEqual(LookColour.parse("#3d6bff,,,#ffd23f"), ["body": "#3d6bff", "accent": "#ffd23f"])
    XCTAssertEqual(LookColour.format(["body": "#3d6bff", "accent": "#ffd23f"]), "#3d6bff,,,#ffd23f"); XCTAssertEqual(LookColour.format([:]), "")
    // A new finish starts from its own colours and keeps the surface; the parts keep both.
    var mine = blue; mine.surface = "matte"
    let camo = try XCTUnwrap(mine.applying(["finish": "camo"]))
    XCTAssertEqual(camo.colours, ""); XCTAssertEqual(camo.surface, "matte")
    XCTAssertEqual(try XCTUnwrap(mine.applying(["look-body": "slate"])).colours, "#3d6bff,,,")
    // On the wire "designed" is the look's own colours, and an empty value is refused.
    XCTAssertEqual(try XCTUnwrap(mine.applying(["look-colours": "designed"])).colours, "")
    XCTAssertNil(mine.applying(["look-colours": ""])); XCTAssertNil(mine.applying(["look-colours": "#3d6bff"]))
    XCTAssertEqual(mine.coloursValue, "#3d6bff,,,"); XCTAssertEqual(classic.coloursValue, "designed")
    XCTAssertEqual(ControllerLook.surprise(surface: "matte").surface, "matte"); XCTAssertEqual(ControllerLook.surprise().colours, "")
    XCTAssertEqual(mine.fields["colours"], "#3d6bff,,,"); XCTAssertEqual(mine.fields["surface"], "matte")
  }
  @MainActor func testCamoAndMetalRecolourAsAWholeAndAMixTakesEachSlot() {
    for id in ["camo", "urban-camo", "night-camo", "pixel-camo", "pixel-blue"] {
      let t = PadTheme.named(id), set = t.slotSet("body"), out = LookColour.recolourSet(set, "#3d6bff")
      let steps = set.map { LookColour.oklab(String($0.prefix(7)))[0] - LookColour.oklab(String(set[0].prefix(7)))[0] }
      let now = out.map { LookColour.oklab(String($0.prefix(7)))[0] - LookColour.oklab(String(out[0].prefix(7)))[0] }
      for (i, d) in steps.enumerated() { XCTAssertEqual(now[i], d, accuracy: 0.02, "\(id) patch \(i)") }
      XCTAssertEqual(t.recoloured(["body": "#3d6bff"]).pattern?.count, t.patternHex?.count)
    }
    for id in ["chrome", "gunmetal"] {
      let t = PadTheme.named(id).recoloured(["body": "#3d6bff"]), L = { (c: UIColor) in LookColour.oklab(c.lookHex)[0] }
      XCTAssertGreaterThan(L(t.pattern![0]), L(t.bodyTop), id); XCTAssertLessThan(L(t.pattern![1]), L(t.bodyBottom), id)
    }
    var look = ControllerLook(body: "camo", buttons: "gold", screen: "paper", effect: "afterglow")
    look.colours = "#3d6bff,#e5484d,#101010,#19c3c9"
    let t = look.theme
    XCTAssertEqual(t.bodyTop.lookHex, "#3d6bff"); XCTAssertEqual(t.buttons[0].lookHex, "#e5484d"); XCTAssertEqual(t.dpad.lookHex, "#101010")
    XCTAssertEqual(t.plus?.lookHex, "#19c3c9"); XCTAssertEqual(t.accent.first?.lookHex, "#19c3c9")
    XCTAssertEqual(t.ownColours, ["body", "buttons", "dpad", "accent"])
    // The Remote wears the gamepad's own colours for the same letters, and the player's own ones too.
    var classic = ControllerLook.matched("classic"); classic.colours = ",#3d6bff,,"
    XCTAssertEqual(classic.theme.remotePalette.buttons[2].lookHex, classic.theme.buttons[2].lookHex)
    XCTAssertEqual(ControllerLook.matched("classic").theme.remotePalette.buttons.map(\.lookHex), PadTheme.named("classic").buttons.map(\.lookHex))
  }
  @MainActor func testMatteDropsTheSweepAndSlowsTheMetal() {
    var look = ControllerLook.matched("chrome")
    XCTAssertTrue(LookTilt.reacts(look.theme))
    look.surface = "matte"
    XCTAssertTrue(LookTilt.reacts(look.theme), "matte metal still catches the light")
    var plastic = ControllerLook.matched("cherry"); XCTAssertTrue(LookTilt.reacts(plastic.theme))
    plastic.surface = "matte"; XCTAssertFalse(LookTilt.reacts(plastic.theme), "a matte shell has no sheen to follow the tilt")
    XCTAssertEqual([LookColour.matteSweep, LookColour.matteHighlight, LookColour.matteEdge, LookColour.matteMetal, LookColour.matteMotion], [0, 0.35, 0.55, 0.3, 0.35])
  }
}
