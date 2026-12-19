#if os(macOS) || os(iOS)
import CoreGraphics
import Foundation
import XCTest
#if os(iOS)
@testable import ControllerPlus
#endif

/// Build your own controller, number for number against the developer kit (tests/parts-vectors.json,
/// written by tests/generate-parts-vectors.mjs from the kit's own module). Runs on macOS with
/// `python3 tests/run-parts-macos.py <work directory>`, and in the app's unit tests.
final class PartsVectorTests: XCTestCase {
  static let vectors: [String: Any] = {
    #if os(iOS)
    let url = Bundle(for: PartsVectorTests.self).url(forResource: "parts-vectors", withExtension: "json")!
    #else
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("parts-vectors.json")
    #endif
    return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
  }()
  static func choice(_ key: String) -> PartsChoice {
    let bits = key.split(separator: "+").map(String.init)
    return PartsChoice(left: bits[0], right: bits[1], shoulders: bits[2])
  }
  static func screen(_ name: String) -> PartsScreen {
    let s = (vectors["screens"] as! [String: [String: Any]])[name]!, b = (s["bounds"] as! [Double]).map { CGFloat($0) }
    func n(_ k: String) -> CGFloat { CGFloat((s[k] as! NSNumber).doubleValue) }
    return PartsScreen(width: n("w"), height: n("h"), scale: n("scale"), side: n("side"), bottom: n("bottom"), bounds: (b[0], b[1], b[2], b[3]))
  }
  static let standardLabels = ["face.south": "A", "face.east": "B", "face.west": "X", "face.north": "Y"]
  static func number(_ v: Any?) -> CGFloat? { (v as? NSNumber).map { CGFloat($0.doubleValue) } }
  /// Within the vectors' rounding (three decimals).
  func near(_ a: CGFloat?, _ b: Any?, _ what: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
    let expected = Self.number(b)
    if a == nil && expected == nil { return }
    guard let a, let expected else { return XCTFail("\(what()): \(String(describing: a)) against \(String(describing: b))", file: file, line: line) }
    if abs(a - expected) > 0.0016 { XCTFail("\(what()): \(a) against \(expected)", file: file, line: line) }
  }
  func point(_ p: CGPoint?, _ v: Any?, _ what: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
    guard let v = v as? [Any] else { return XCTAssertNil(p, what(), file: file, line: line) }
    guard let p else { return XCTFail("\(what()): missing", file: file, line: line) }
    near(p.x, v[0], what() + " x", file: file, line: line); near(p.y, v[1], what() + " y", file: file, line: line)
  }

  func testNamesAndNamedCombinations() {
    let names = Self.vectors["names"] as! [String: Any]
    XCTAssertEqual(PartsChoice.partIDs, names["parts"] as! [String])
    XCTAssertEqual(PartsChoice.shoulderIDs, names["shoulders"] as! [String])
    XCTAssertEqual(PartsChoice.partNames, names["partNames"] as! [String: String])
    XCTAssertEqual(PartsChoice.partShort, names["partShort"] as! [String: String])
    XCTAssertEqual(PartsChoice.shoulderNames, names["shoulderNames"] as! [String: String])
    XCTAssertEqual(PartsChoice.shoulderShort, names["shoulderShort"] as! [String: String])
    XCTAssertEqual(PartsChoice.help, names["help"] as! [String: String])
    for (id, parts) in names["named"] as! [String: [String: String]] {
      XCTAssertEqual(PartsChoice.named[id], PartsChoice(left: parts["left"]!, right: parts["right"]!, shoulders: parts["shoulders"]!), id)
      XCTAssertEqual(PartsChoice.named[id]?.namedLayout, id)
    }
    for (key, nearest) in Self.vectors["nearest"] as! [String: String] { XCTAssertEqual(Self.choice(key).nearestLayout, nearest, key) }
    for (name, floors) in Self.vectors["floors"] as! [String: [String: NSNumber]] {
      for (part, floor) in floors { near(PartsGeometry.scaleFloor(part, screen: Self.screen(name)), floor, "floor of \(part) on \(name)") }
    }
  }
  func testTwoPartsOnASide() {
    let v = Self.vectors
    XCTAssertEqual(PartsChoice.firstIDs, v["first"] as! [String]); XCTAssertEqual(PartsChoice.secondIDs, v["second"] as! [String])
    for (id, stack) in v["sides"] as! [String: [String]] { XCTAssertEqual(PartsChoice.sideParts(id), stack, id) }
    for (id, list) in v["under"] as! [String: [String]] { XCTAssertEqual(PartsChoice.under(id), list, id) }
    var choices = 0
    for case let row as [Any] in v["pairPart"] as! [Any] {
      XCTAssertEqual(PartsChoice.pairPart(row[0] as! String, row[1] as? String), row[2] as? String, "\(row[0]) with \(row[1])"); choices += 1
    }
    XCTAssertEqual(choices, 63)
    for (id, needs) in v["needsTwoParts"] as! [String: Bool] { XCTAssertEqual(PartsChoice(left: id, right: "none", shoulders: "lr").needsTwoParts, needs, id) }
    // A side reads back as the part it is, and every part a picker can make is a part.
    for id in PartsChoice.partIDs {
      let side = PartsChoice(left: id, right: "none", shoulders: "lr").sideChoice("left")
      XCTAssertEqual(PartsChoice.pairPart(side.first, side.second), id, id)
    }
    for first in PartsChoice.firstIDs { for second in PartsChoice.under(first) { XCTAssertTrue(PartsChoice.partIDs.contains(PartsChoice.pairPart(first, second) ?? ""), first + " over " + second) } }
    XCTAssertEqual(PartsChoice.help["part-left-2"], (v["names"] as! [String: Any])["help"].flatMap { ($0 as? [String: String])?["part-left-2"] })
  }
  func testRequestsAreCheckedLikeTheKit() {
    for case let pair as [Any] in Self.vectors["normalize"] as! [Any] {
      let got = PartsChoice.normalize(pair[0]), expected = pair[1] as? [String: Any]
      guard let expected else { XCTAssertNil(got, "\(pair[0])"); continue }
      XCTAssertEqual(got?.left, expected["left"] as? String); XCTAssertEqual(got?.right, expected["right"] as? String); XCTAssertEqual(got?.shoulders, expected["shoulders"] as? String)
      XCTAssertEqual(got?.names, expected["names"] as? [String: String])
      XCTAssertEqual(got?.colors, (expected["colors"] as? [String: NSNumber])?.mapValues(\.intValue))
    }
    // JSON's own values: a number that is a whole number, never a boolean.
    XCTAssertNil(PartsChoice.normalize(["left": "dpad", "right": "buttons-6", "colors": ["part.right.3": true]])?.colors)
    XCTAssertEqual(PartsChoice.normalize(["left": "dpad", "right": "buttons-6", "colors": ["part.right.3": 2.0]])?.colors, ["part.right.3": 2])
    XCTAssertNil(PartsChoice.normalize(["left": "dpad", "right": "buttons-6", "shoulders": NSNull()]))
    XCTAssertNil(PartsChoice.normalize(["left": "dpad", "right": "buttons-6", "names": ["part.right.3": "A B"]])?.names, "no spaces")
  }
  func testEveryCombinationSendsWhatTheKitSends() {
    var lists = 0
    for (key, list) in Self.vectors["controls"] as! [String: [[Any]]] {
      let compact = key.hasSuffix("@compact"), parts = Self.choice(key.replacingOccurrences(of: "@compact", with: ""))
      let got = PartsGeometry.controls(parts, compact: compact)
      XCTAssertEqual(got.count, list.count, key); lists += 1
      for (c, v) in zip(got, list) {
        XCTAssertEqual(c.id, v[0] as? String, key); XCTAssertEqual(c.kind.rawValue, v[1] as? String, key)
        XCTAssertEqual(c.sends, v[2] as? String, "\(key) \(c.id) sends"); XCTAssertEqual(c.press, v[3] as? String, "\(key) \(c.id) press")
        XCTAssertEqual(c.name, v[4] as? String, "\(key) \(c.id) name"); XCTAssertEqual(c.color, (v[5] as? NSNumber)?.intValue, "\(key) \(c.id) colour")
        if c.kind == .button { XCTAssertEqual(c.capName(Self.standardLabels), v[6] as? String, "\(key) \(c.id) cap") }
      }
      XCTAssertEqual(PartsGeometry.extras(parts, compact: compact), list.filter { $0[1] as? String == "button" && $0[2] is NSNull }.map { $0[0] as! String }, key)
    }
    XCTAssertEqual(lists, 726)
  }
  func testEveryLayoutIsTheKitsLayout() {
    var layouts = 0, controls = 0, targets = 0, dropped = 0, closedGaps = 0
    for case let v as [String: Any] in Self.vectors["layouts"] as! [Any] where v["named"] == nil {
      let parts = Self.choice(v["parts"] as! String), compact = v["body"] as? String == "compact"
      let name = "\(v["parts"]!) \(v["body"]!) \(v["triggerStyle"]!) on \(v["screen"]!)"
      guard let l = PartsGeometry.layout(parts, screen: Self.screen(v["screen"] as! String), triggerStyle: v["triggerStyle"] as! String, compact: compact,
        start: v["compactStart"] as? Bool ?? false, engine: true) else { XCTFail(name); continue }
      layouts += 1
      XCTAssertEqual(l.kind.rawValue, v["kind"] as? String, name)
      let fit = v["fit"] as! [Any]
      near(l.fit.left, fit[0], name + " left scale"); near(l.fit.right, fit[1], name + " right scale")
      XCTAssertEqual(l.fit.scaled, fit[2] as? Bool, name); XCTAssertEqual(l.fit.tight, fit[3] as? Bool, name)
      // The sides whose second part this screen has no room for.
      XCTAssertEqual(l.fit.dropped, v["dropped"] as? [String] ?? [], name + " left out"); if !l.fit.dropped.isEmpty { dropped += 1 }
      let lcd = v["lcd"] as! [Any]
      for (i, n) in [l.lcd.x, l.lcd.y, l.lcd.w, l.lcd.h].enumerated() { near(n, lcd[i], name + " screen \(i)") }
      point(l.brand, v["brand"], name + " brand"); near(l.brandSize, v["brandSize"], name)
      point(l.select, v["select"], name + " SELECT"); point(l.start, v["start"], name + " START"); point(l.menu, v["menu"], name + " MENU")
      near(l.menuRadius, v["menuRadius"], name); near(l.pillLength, v["pillLength"], name); near(l.pillThickness, v["pillThickness"], name)
      // The names' gap, recorded only where it closed below the design's.
      near(l.nameGap, v["nameGap"] ?? NSNumber(value: Double(PartsGeometry.centreNameGap(complete: l.kind == .complete))), name + " name gap")
      if v["nameGap"] != nil { closedGaps += 1 }
      XCTAssertEqual(l.triggers, v["triggers"] as? Bool, name); XCTAssertEqual(l.triggerStyle, v["triggerStyleOut"] as? String, name)
      XCTAssertEqual(l.shoulderRow, v["shoulderRow"] as? String, name)
      if let grips = v["grips"] as? [[Any]] {
        XCTAssertEqual(l.grips.count, 2, name)
        for (g, w) in zip(l.grips, grips) { point(g.peak, w[0], name + " peak"); point(g.side, w[1], name + " side"); point(g.base, w[2], name + " base") }
        near(l.topDip, v["topDip"], name + " dip"); near(l.waist, v["waist"], name + " waist")
      }
      if let b = v["bounds"] as? [Any] { for (i, n) in [l.bounds.left, l.bounds.top, l.bounds.right, l.bounds.bottom].enumerated() { near(n, b[i], name + " bounds \(i)") } }
      if let t = v["partTriggers"] as? [[Any]] {
        XCTAssertEqual(l.partTriggers?.count, 2, name)
        for (p, w) in zip(l.partTriggers ?? [], t) { near(p.center.x, w[0], name + " trigger x"); near(p.center.y, w[1], name + " trigger y"); near(p.angle, w[4], name) }
      } else { XCTAssertNil(l.partTriggers, name) }
      let list = v["controls"] as! [[Any]]
      XCTAssertEqual(l.controls.map(\.id), list.map { $0[0] as! String }, name)
      for (c, w) in zip(l.controls, list) {
        let what = name + " " + c.id
        XCTAssertEqual(c.target, w[1] as? String, what); near(c.center.x, w[2], what + " x"); near(c.center.y, w[3], what + " y")
        near(c.radius, w[4], what + " radius"); near(c.width, w[5], what + " width")
        if !(w[6] is NSNull) { near(c.cap, w[6], what + " cap") }
        if !(w[7] is NSNull) { near(c.arm, w[7], what + " arm") }
        if !(w[8] is NSNull) { near(c.travel, w[8], what + " travel") }
        controls += 1
      }
      if let list = v["targets"] as? [[Any]] {
        let got = l.targets()
        XCTAssertEqual(got.map(\.id), list.map { $0[0] as! String }, name + " hit order")
        for (t, w) in zip(got, list) {
          let what = name + " target " + t.id
          XCTAssertEqual(t.kind, w[1] as? String, what)
          if w.count == 3 { XCTAssertEqual(t.control, w[2] as? String, what); continue }
          near(t.center.x, w[2], what + " x"); near(t.center.y, w[3], what + " y")
          switch (t.shape, w[4] as! String) {
          case (.rect(let r), "rect"): for (i, n) in [r.x, r.y, r.w, r.h].enumerated() { near(n, w[5 + i], what + " rect \(i)") }
          case (.circle(let r), "circle"): near(r, w[5], what + " radius")
          case (.box(let width, let height, let angle), "box"): near(width, w[5], what + " width"); near(height, w[6], what + " height"); near(angle, w[7], what + " angle")
          default: XCTFail(what + " shape \(t.shape) against \(w[4])")
          }
          targets += 1
        }
      }
      if let pods = v["pods"] as? [[String: Any]] {
        XCTAssertEqual(l.pods.count, pods.count, name)
        for (e, w) in zip(l.pods, pods) {
          let what = name + " " + e.side + " " + e.type.rawValue
          XCTAssertEqual(e.part, w["part"] as? String, what); XCTAssertEqual(e.role, w["role"] as? String, what); XCTAssertEqual(e.shape?.rawValue, w["shape"] as? String, what)
          point(e.center, w["center"], what); near(e.radius, w["radius"], what + " radius")
          for (k, value) in [("dish", e.dish), ("cap", e.cap), ("spread", e.spread), ("recess", e.recess), ("arm", e.arm), ("well", e.well), ("pitch", e.pitch)] where w[k] != nil { near(value, w[k], what + " " + k) }
          if w["outer"] != nil { near(e.outer, w["outer"], what + " outer") }
          if let plate = w["plate"] as? [Any] { near(e.plate?.half, plate[0], what); near(e.plate?.corner, plate[1], what) }
          if let caps = w["caps"] as? [Any] { XCTAssertEqual(e.caps.count, caps.count, what); for (c, p) in zip(e.caps, caps) { point(c.center, p, what + " cap \(c.slot)") } }
          if let rows = w["rows"] as? [[Any]] {
            for (r, x) in zip(e.rows, rows) { near(r.pivot.x, x[0], what); near(r.pivot.y, x[1], what); near(r.radius, x[2], what); near(r.from, x[3], what); near(r.to, x[4], what); near(r.half, x[5], what) }
          }
        }
      }
      if let dpads = v["dpadTargets"] as? [[Any]] {
        let got = l.controls.filter { $0.kind == .dpad }.flatMap { c in c.directions.map { (c.target, $0) } }
        XCTAssertEqual(got.count, dpads.count, name)
        for ((pad, d), w) in zip(got, dpads) {
          XCTAssertEqual(d.id, w[0] as? String, name); near(d.center.x, w[1], name + " " + d.id); near(d.center.y, w[2], name + " " + d.id)
          near(d.size, w[3], name + " " + d.id); XCTAssertEqual(d.button, (w[4] as? NSNumber)?.intValue, name); XCTAssertEqual(pad, w[5] as? String, name)
        }
      }
      if let captions = v["captions"] as? [String: [Any]] {
        let got = l.captionBoxes()
        XCTAssertEqual(Set(got.keys), Set(captions.keys), name + " captions")
        for (id, b) in captions { if let r = got[id] { for (i, n) in [r.x, r.y, r.w, r.h].enumerated() { near(n, b[i], name + " caption " + id) } } }
      }
    }
    print("PARTS_VECTORS \(layouts) layouts, \(controls) placed controls and \(targets) other targets match the developer kit (\(closedGaps) with names closer than the design's gap)")
    XCTAssertEqual(layouts, 1693); XCTAssertEqual(dropped, 15); XCTAssertEqual(closedGaps, 124)
  }
}

#if os(macOS)
@main struct PartsTestRunner {
  static func main() {
    let suite = PartsVectorTests.defaultTestSuite
    suite.run()
    exit(suite.testRun?.hasSucceeded == true ? 0 : 1)
  }
}
#endif

#endif
