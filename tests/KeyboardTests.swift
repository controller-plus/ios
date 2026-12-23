import XCTest
@testable import ControllerPlus

final class KeyboardTests: XCTestCase {
  func testFirstSupportedKeyboardAndRegionalOverrides() {
    let keyboard = SurfaceKeyboard.shared
    XCTAssertEqual(keyboard.preferredLayout(["xx","de-CH-u-ca-iso8601","en"]), "de-CH")
    XCTAssertEqual(keyboard.preferredLayout(["fr-Arab-CA","fr-Latn-CA"]), "fr-CA")
    XCTAssertEqual(keyboard.preferredLayout(["en-GB","tr"]), "en")
    XCTAssertEqual(keyboard.preferredLayout(["yue-HK"]), "zh")
    XCTAssertEqual(keyboard.layoutFor("de-x-CH"),"de")
    XCTAssertEqual(keyboard.layoutFor("mo-MD"),"ro")
  }
  func testReplacementRunsEveryOldStepEvenWhenEachThrows() {
    enum Fault: Error { case oldScreen }
    for failure in 0..<4 {
      var calls: [Int] = []
      SurfaceSteps.run((0..<4).map { i in { calls.append(i); if i == failure { throw Fault.oldScreen } } })
      calls.append(4) // installation is independent of old-screen work
      XCTAssertEqual(calls,[0,1,2,3,4])
    }
  }
  func testAccentKeysStayAboveSourceAndInsideEveryScreenEdge() {
    let key=BoardKey(kind:"char",text:"e",alt:["é","è","ê","ë"])
    for width: CGFloat in [568,844,932] { for x: CGFloat in [8,width/2,width-50] {
      let choices=SurfaceKeyboard.alternates(key,rect:CGRect(x:x,y:200,width:44,height:44),bounds:CGRect(x:0,y:0,width:width,height:320))
      XCTAssertEqual(choices.map { $0.key.text },key.alt)
      for choice in choices { XCTAssertGreaterThanOrEqual(choice.rect.minX,0);XCTAssertLessThanOrEqual(choice.rect.maxX,width);XCTAssertLessThan(choice.rect.maxY,200);XCTAssertGreaterThanOrEqual(choice.rect.minY,0) }
    } }
  }
  // Where the painted accent keys go. They sit above their key, inside the screen, and slide
  // sideways rather than lie on a control the caller reserves (the round keys beside the LCD).
  typealias Placed = [(key:BoardKey,rect:CGRect)]
  func accented(_ count: Int) -> BoardKey { BoardKey(kind:"char",text:"e",alt:Array(["é","è","ê","ë","ē","ė","ę"].prefix(count))) }
  func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x:x,y:y,width:width,height:height) }
  func overlap(_ a: CGRect, _ b: CGRect) -> Bool { a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY }
  func same(_ a: Placed, _ b: Placed) -> Bool { a.map(\.key) == b.map(\.key) && a.map(\.rect) == b.map(\.rect) }
  func testAccentKeysWithoutReservedControlsAreCentredAboveTheirKey() {
    let cells=SurfaceKeyboard.alternates(accented(3),rect:box(400,150,60,50),bounds:box(0,0,844,390))
    XCTAssertEqual(cells.count,3)
    XCTAssertEqual((cells[0].rect.minX+cells[2].rect.maxX)/2,430,"centred on the key")
    XCTAssertTrue(cells.allSatisfy { $0.rect.maxY <= 150 },"above the key")
    XCTAssertTrue(same(SurfaceKeyboard.alternates(accented(3),rect:box(400,150,60,50),bounds:box(0,0,844,390),minimum:44,avoid:[]),cells))
  }
  /// The chooser exactly as it was placed before controls could be reserved.
  private func former(_ key: BoardKey, rect: CGRect, bounds: CGRect, minimum: CGFloat) -> Placed {
    var seen = Set<String>()
    let choices = key.alt.filter { !$0.isEmpty && $0 != key.text && seen.insert($0).inserted }
    guard !choices.isEmpty else { return [] }
    let gap: CGFloat = 6, margin: CGFloat = 8
    let size = min(max(minimum,rect.width),64,bounds.width-margin*2)
    let columns = max(1,min(choices.count,Int((bounds.width-margin*2+gap)/(size+gap))))
    let rows = Int(ceil(Double(choices.count)/Double(columns))), width = CGFloat(columns)*(size+gap)-gap
    let x = max(bounds.minX+margin,min(bounds.maxX-margin-width,rect.midX-width/2))
    let y = max(bounds.minY+margin,min(bounds.maxY-margin-CGFloat(rows)*(size+gap)+gap,rect.minY-gap-CGFloat(rows)*(size+gap)))
    return choices.enumerated().map { i,text in (BoardKey(kind:"char",text:text),CGRect(x:x+CGFloat(i%columns)*(size+gap),y:y+CGFloat(i/columns)*(size+gap),width:size,height:size)) }
  }
  func testAccentKeysWithNothingReservedAreExactlyWhereTheyWereBefore() {
    var checked=0, moved: [String] = []
    let letters=["é","è","","ê","e","ë","é","ē","ė","ę","œ"]
    for screen in [box(0,0,844,390),box(0,0,390,844),box(0,0,1024,768),box(0,0,568,320),box(0,0,940,450),box(12,-6,300,200)] {
      for minimum: CGFloat in [44,44/0.83,44/1.092,61.75] { for count in 0...letters.count { for width: CGFloat in [28,50,71.5] {
        let key=BoardKey(kind:"char",text:"e",alt:Array(letters.prefix(count)))
        for y in stride(from:screen.minY+4,through:screen.maxY-40,by:47) { for x in stride(from:screen.minX-10,through:screen.maxX-20,by:29) {
          let rect=box(x,y,width,46), before=former(key,rect:rect,bounds:screen,minimum:minimum)
          let unchanged=same(SurfaceKeyboard.alternates(key,rect:rect,bounds:screen,minimum:minimum),before) && same(SurfaceKeyboard.alternates(key,rect:rect,bounds:screen,minimum:minimum,avoid:[]),before)
          checked += 1;if !unchanged { moved.append("screen \(screen), minimum \(minimum), count \(count), key \(rect)") }
        } }
      } } }
    }
    XCTAssertGreaterThan(checked,100000)
    XCTAssertEqual(moved.count,0,"of \(checked) placements, first at "+(moved.first ?? ""))
    // Two gaps above its key, as it has always been.
    XCTAssertEqual(SurfaceKeyboard.alternates(accented(3),rect:box(400,150,60,50),bounds:box(0,0,844,390)).map(\.rect),[box(334,78,60,60),box(400,78,60,60),box(466,78,60,60)])
  }
  func testAccentKeysNeverLieOnAReservedControlForEveryKeyPositionCountAndScreen() {
    var moved=0, checked=0, outside: [String] = [], covered: [String] = [], crowded: [String] = [], disturbed: [String] = []
    for (width,height) in [(844,390),(390,844),(1024,768),(568,320)] as [(CGFloat,CGFloat)] {
      for reserved in [[box(width*0.42,20,44,44),box(width*0.42,64,44,44)],[box(width-70,20,44,88)],[box(30,30,44,44)]] {
        for count in 1...7 { for x in stride(from:CGFloat(0),through:width-50,by:13) {
          let rect=box(x,140,50,46), screen=box(0,0,width,height), place="width \(width), count \(count), x \(x), reserved \(reserved[0])"
          let plain=SurfaceKeyboard.alternates(accented(count),rect:rect,bounds:screen)
          let cells=SurfaceKeyboard.alternates(accented(count),rect:rect,bounds:screen,minimum:44,avoid:reserved)
          XCTAssertEqual(cells.count,count,place);checked += 1
          if cells.contains(where: { $0.rect.minX < 0 || $0.rect.minY < 0 || $0.rect.maxX > width || $0.rect.maxY > height }) { outside.append(place) }
          if cells.contains(where: { cell in reserved.contains { overlap(cell.rect,$0) } }) { covered.append(place) }
          // "Clear" keeps a 6-unit gap, the same gap as between the accent keys themselves.
          if cells.contains(where: { cell in reserved.contains { overlap(cell.rect,$0.insetBy(dx:-5.999,dy:-5.999)) } }) { crowded.append(place) }
          let near=plain.contains { cell in reserved.contains { overlap(cell.rect,$0.insetBy(dx:-6,dy:-6)) } }
          if near { moved += 1 } else if !same(cells,plain) { disturbed.append(place) }
        } }
      }
    }
    XCTAssertEqual(outside.count,0,"outside the screen, first at "+(outside.first ?? ""))
    XCTAssertEqual(covered.count,0,"an accent key lies on a reserved control, first at "+(covered.first ?? ""))
    XCTAssertEqual(crowded.count,0,"an accent key is closer than 6 units to a reserved control, first at "+(crowded.first ?? ""))
    XCTAssertEqual(disturbed.count,0,"moved although it was already clear, first at "+(disturbed.first ?? ""))
    XCTAssertTrue(moved > 50 && checked > 1000,"the reserved controls were really in the way \(moved) times of \(checked)")
  }
  func testAccentKeysSlideToTheNearestClearSideOfAReservedControl() {
    // One row of three, 6 units clear of the control on its nearer side and no higher or lower than before.
    let reserved=box(380,20,44,88)
    for (x,first) in [(330,212),(400,430)] as [(CGFloat,CGFloat)] {
      let cells=SurfaceKeyboard.alternates(accented(3),rect:box(x,140,50,46),bounds:box(0,0,844,390),minimum:44,avoid:[reserved])
      XCTAssertEqual(cells.map(\.rect.minX),[first,first+56,first+112],"key at \(x)")
      XCTAssertEqual(cells.map(\.rect.minY),[78,78,78],"key at \(x)")
    }
  }
  func testALongAccentRowWrapsIntoShorterRowsBesideAReservedControl() {
    let reserved=box(164,20,44,88), cells=SurfaceKeyboard.alternates(accented(7),rect:box(170,140,50,46),bounds:box(0,0,390,844),minimum:44,avoid:[reserved])
    XCTAssertEqual(cells.count,7)
    XCTAssertGreaterThan(Set(cells.map(\.rect.minY)).count,1,"more than one row")
    XCTAssertTrue(cells.allSatisfy { !overlap($0.rect,reserved) && $0.rect.minX >= 0 && $0.rect.maxX <= 390 && $0.rect.minY >= 0 })
  }
  func testAccentKeysStayCentredWhereNoPlaceIsClear() {
    // A reserved band across the whole width and height above the key: nothing to slide past.
    let plain=SurfaceKeyboard.alternates(accented(4),rect:box(100,140,50,46),bounds:box(0,0,320,300))
    let cells=SurfaceKeyboard.alternates(accented(4),rect:box(100,140,50,46),bounds:box(0,0,320,300),minimum:44,avoid:[box(0,0,320,200)])
    XCTAssertEqual(cells.count,4);XCTAssertTrue(same(cells,plain))
    XCTAssertTrue(cells.allSatisfy { $0.rect.minX >= 0 && $0.rect.maxX <= 320 })
  }

  let keyboard = SurfaceKeyboard.shared
  func cp(_ points: UInt32...) -> String { points.compactMap(UnicodeScalar.init).map(String.init).joined() }
  func type(_ value: String, max: Int = 48) -> KeyboardState { value.unicodeScalars.reduce(KeyboardState()) { keyboard.apply($0,BoardKey(kind:"char",text:String($1)),maxLength:max) } }
  func testDesktopVariantsAndIndicInput() {
    for id in ["tr-x-f","en-dvorak","en-colemak","fr-CA","af","ca","ne","or"] {
      XCTAssertEqual(keyboard.layoutFor(id),id)
    }
    for sequence in ["କା", "କ୍ଷ", "କି", "ने", "कि"] { XCTAssertEqual(type(sequence).value,sequence) }
    XCTAssertEqual(keyboard.layoutFor("or-IN"),"or")
    XCTAssertEqual(keyboard.layoutFor("ne-NP"),"ne")
  }
  func testExportedLayoutsAndEveryBoardPage() {
    let expected = "en tr de fr es pt it nl sv no da fi pl cs sk hu ro hr sl sr-Latn lt lv et is ga cy mt vi id ms tl sw ha yo az uz-Latn en-dvorak en-colemak en-workman en-qwertz en-azerty tr-x-f fr-CA de-CH cs-qwerty sk-qwerty af ca eu gl bs sq eo fo mi ku lb gd br ru uk be bg sr mk kk ky mn el he ar fa ur hy ka hi mr ne or bn ta te gu pa kn ml th ko ja zh".split(separator:" ").map(String.init)
    XCTAssertEqual(Set(keyboard.layouts.map(\.id)),Set(expected))
    XCTAssertEqual(keyboard.layouts.filter { $0.direction == "rtl" }.map(\.id).sorted(),["ar","fa","he","ur"])
    XCTAssertEqual(keyboard.layouts.filter { $0.needsCandidates == true }.map(\.id),["zh"])
    for layout in keyboard.layouts {
      XCTAssertEqual(keyboard.layoutFor(layout.id),layout.id)
      for charset in ["letters","text","digits"] { for page in ["letters","symbols"] { for shift in [false,true] {
        var n = SurfaceNode(type:"keyboard"); n.charset = charset; n.language = layout.id
        let rows = keyboard.rows(n,language:layout.id,player:"en",page:page,shift:shift)
        XCTAssertFalse(rows.rows.isEmpty); XCTAssertEqual(rows.rtl,layout.direction == "rtl")
        XCTAssertTrue(rows.rows.flatMap { $0 }.contains { $0.kind == "delete" }); XCTAssertTrue(rows.rows.flatMap { $0 }.contains { $0.kind == "enter" })
        let keys = keyboard.keys(n,rect:CGRect(x:0,y:0,width:814,height:290),language:layout.id,player:"en",page:page,shift:shift)
        for key in keys {
          XCTAssertGreaterThan(key.rect.width,0); XCTAssertGreaterThan(key.rect.height,0)
          XCTAssertTrue(CGRect(x:9.99,y:9.99,width:794.02,height:270.02).contains(key.rect),"\(layout.id) \(charset) \(page) \(key.key.id)")
        }
        for row in Dictionary(grouping:keys,by:{ $0.rect.minY }).values {
          let box = row.reduce(CGRect.null) { $0.union($1.rect) }
          XCTAssertEqual(box.midX,407,accuracy:0.001,"\(layout.id) \(charset) \(page)")
        }
        for (i,key) in keys.enumerated() { for other in keys.dropFirst(i + 1) { XCTAssertFalse(key.rect.insetBy(dx:0.01,dy:0.01).intersects(other.rect)) } }
      } } }
    }
  }
  func testLanguageResolution() {
    let examples = ["en-US":"en","pt-BR":"pt","tr-TR":"tr","SR-lATN-rs":"sr-Latn","sr-Cyrl-BA":"sr","uz":"uz-Latn","uz-Cyrl-UZ":"en","az-Arab":"en","zh-Hant":"zh","ja-Kana":"ja","ko-Kore-KR":"ko","pa-Arab":"en","nb-NO":"no","nn-NO":"no","fil-PH":"tl","iw-IL":"he","in-ID":"id","sh":"sr-Latn","en-US-u-nu-arab":"en","sr-x-latn":"sr","pt_BR":"pt"," de-DE ":"de","xx":"en","en--US":"en"]
    for (tag,id) in examples { XCTAssertEqual(keyboard.layoutFor(tag),id,tag) }
  }
  func testHangulCompositionDeletionAndBoundaries() {
    let input = cp(0x314e,0x314f,0x3134,0x3131,0x3161,0x3139)
    let state = type(input); XCTAssertEqual(state.value,cp(0xd55c,0xae00)); XCTAssertEqual(state.text,cp(0xd55c))
    var current = type(cp(0x3137,0x314f,0x3139,0x3131))
    for expected in [cp(0xb2ec),cp(0xb2e4),cp(0x3137),"",""] { current = keyboard.apply(current,BoardKey(kind:"delete")); XCTAssertEqual(current.value,expected) }
    XCTAssertEqual(type(cp(0x3137,0x314f,0x3139,0x3131,0x314f)).value,cp(0xb2ec,0xac00))
    XCTAssertEqual(type(cp(0x1112,0x1161,0x11ab)).value,cp(0xd55c))
    let active = type(cp(0x3137,0x314f,0x3139,0x3131),max:1)
    XCTAssertEqual(keyboard.apply(active,BoardKey(kind:"char",text:cp(0x314f)),maxLength:1),active)
    for kind in ["enter","page","language"] { let committed = keyboard.apply(active,BoardKey(kind:kind)); XCTAssertNil(committed.hangul); XCTAssertEqual(committed.text,cp(0xb2ed)) }
  }
  func testAnEditorReplacesOnlyWhatAKeyChanged() {
    // The report and name editors replace only what a key changed, so the text around it keeps its
    // letter forms (English details, a name in them), and never half a character.
    XCTAssertEqual(SurfaceKeyboard.keptPrefix("Hello","Hellos"),5)
    XCTAssertEqual(SurfaceKeyboard.keptPrefix("Hello","Hell"),4)
    XCTAssertEqual(SurfaceKeyboard.keptPrefix("ab"+cp(0x1f600),"ab"+cp(0x1f609)),2)
    XCTAssertEqual(SurfaceKeyboard.keptPrefix("x"+cp(0x1f600),"x"+cp(0x1f600)+"y"),3)
    XCTAssertEqual(SurfaceKeyboard.keptPrefix("","a"),0)
    // A Hangul block a key changes is replaced whole.
    XCTAssertEqual(SurfaceKeyboard.keptPrefix("a"+type(cp(0x3137,0x314f,0x3139)).value,"a"+type(cp(0x3137,0x314f,0x3139,0x3131)).value),1)
  }
  @MainActor func testEachLayoutPrintsItsLettersInItsLanguage() throws {
    // A layout's letters take that layout's letter forms: the Turkish layout's i is dotted beside
    // its ı in the pixel face, and the English layout's i never is, whatever the phone's language.
    let board = ReportKeyboard(frame:CGRect(x:0,y:0,width:400,height:200))
    func key(_ title: String) throws -> KeyButton { try XCTUnwrap(board.subviews.compactMap { $0 as? KeyButton }.first { $0.title.text == title }, title) }
    func language(_ letter: String) throws -> String? { try key(letter).title.attributedText?.attribute(L10n.languageKey,at:0,effectiveRange:nil) as? String }
    board.language = "en"; XCTAssertEqual(try language("i"),"en")
    let ink = try key("i").title.textColor
    board.language = "tr"; XCTAssertEqual(try language("i"),"tr"); XCTAssertEqual(try language(cp(0x131)),"tr")
    // The key keeps its type, ink and centring.
    XCTAssertEqual(try key("i").title.textAlignment,.center); XCTAssertEqual(try key("i").title.textColor,ink)
    XCTAssertEqual(try key("i").title.font,Theme.pixel(11))
    // The keyboard's own words keep the app's language.
    XCTAssertNil(try key(tr("SPACE")).title.attributedText?.attribute(L10n.languageKey,at:0,effectiveRange:nil))
    // A game's keyboard prints a layout's letters in that layout's capitals: İ and I, never two I keys.
    XCTAssertEqual(GameSurfaceView.printedLetters(BoardKey(kind:"char",text:"i"),"i",language:"tr"),cp(0x130))
    XCTAssertEqual(GameSurfaceView.printedLetters(BoardKey(kind:"char",text:cp(0x131)),cp(0x131),language:"tr"),"I")
    XCTAssertEqual(GameSurfaceView.printedLetters(BoardKey(kind:"char",text:"i"),"i",language:"en"),"I")
    XCTAssertEqual(GameSurfaceView.printedLetters(BoardKey(kind:"enter"),"SEND",language:"tr"),"SEND")
  }
  func testShiftTurkishAndKana() {
    var state = keyboard.apply(KeyboardState(),BoardKey(kind:"shift"))
    state = keyboard.apply(state,BoardKey(kind:"char",text:"i",alt:[cp(0x130)])); XCTAssertEqual(state.value,cp(0x130)); XCTAssertFalse(state.shift)
    XCTAssertEqual(keyboard.apply(state,BoardKey(kind:"char",text:"i")).value,cp(0x130) + "i")
    state = keyboard.apply(KeyboardState(),BoardKey(kind:"shift")); state = keyboard.apply(state,BoardKey(kind:"char",text:"1")); XCTAssertTrue(state.shift)
    XCTAssertEqual(keyboard.apply(state,BoardKey(kind:"char",text:"a")).value,"1A")
    var kana = KeyboardState(text:cp(0x306f))
    for expected in [0x3070,0x3071,0x306f] { kana = keyboard.apply(kana,BoardKey(kind:"char",text:cp(0x309b))); XCTAssertEqual(kana.value,cp(UInt32(expected))) }
    XCTAssertEqual(keyboard.apply(KeyboardState(text:cp(0x306f)),BoardKey(kind:"char",text:cp(0x309c))).value,cp(0x3071))
    var n = SurfaceNode(type:"keyboard"); n.language = "ja"
    let rows = keyboard.rows(n,language:"ja",player:"en",page:"letters",shift:false)
    XCTAssertEqual(rows.rows.count,6); XCTAssertTrue(rows.rows[1].contains { $0.kind == "gap" })
  }
  func testGraphemesAndIndicMarks() {
    let clusters = [cp(0x1f44d,0x1f3fd),cp(0x915,0x94d,0x937),cp(0x1f1f9,0x1f1f7),cp(0x65,0x301),cp(0x1f469,0x200d,0x1f4bb),cp(0x31,0xfe0f,0x20e3)]
    for cluster in clusters {
      XCTAssertEqual(cluster.count,1)
      XCTAssertEqual(keyboard.apply(KeyboardState(text:"a" + cluster),BoardKey(kind:"delete")).value,"a")
      let s = keyboard.apply(KeyboardState(),BoardKey(kind:"char",text:cluster),maxLength:1); XCTAssertEqual(s.value,cluster)
      XCTAssertEqual(keyboard.apply(s,BoardKey(kind:"char",text:"a"),maxLength:1).value,cluster)
    }
    let consonant = cp(0x915), sign = cp(0x93e)
    XCTAssertEqual(keyboard.apply(KeyboardState(text:consonant),BoardKey(kind:"char",text:sign),maxLength:1).value,consonant + sign)
    for text in ["","a","1"," ",cp(0xac00)] { XCTAssertEqual(keyboard.apply(KeyboardState(text:text),BoardKey(kind:"char",text:sign)).value,text) }
    XCTAssertEqual(type(cp(0x915,0x94d,0x937),max:1).value,cp(0x915,0x94d,0x937))
    XCTAssertEqual(keyboard.apply(KeyboardState(text:cp(0x915,0x93e)),BoardKey(kind:"char",text:cp(0x93f))).value,cp(0x915,0x93f))
    XCTAssertEqual(type(String(repeating:"a",count:49)).value.count,48)
  }
  func testSDKEditingVectors() throws {
    let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"keyboard-vectors",withExtension:"json"))
    let sequences = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [[String:Any]])
    for sequence in sequences {
      var state = KeyboardState(text:sequence["start"] as? String ?? "")
      for step in sequence["steps"] as? [[String:Any]] ?? [] {
        let k = try XCTUnwrap(step["key"] as? [String:Any])
        state = keyboard.apply(state,BoardKey(kind:k["kind"] as? String ?? "",text:k["text"] as? String ?? "",alt:k["alt"] as? [String] ?? []),maxLength:step["limit"] as? Int ?? 48)
        XCTAssertEqual(state.value,step["value"] as? String,"\(sequence["id"] ?? "") key=\(k)")
        XCTAssertEqual(state.shift,step["shift"] as? Bool ?? false,"\(sequence["id"] ?? "") key=\(k)")
      }
    }
  }
}
