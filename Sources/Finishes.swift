import UIKit

/// More finishes: classic colour schemes and controller looks (our own names), translucents,
/// pastels, metals, moulded materials and animated effects. Each states its key colours; the
/// dish, wells, rubber, print and button letters follow from them so every finish is coherent.
extension PadTheme {
  /// Light or dark ink for text on a colour.
  private static func ink(on color: UIColor, dark: UIColor = .hex("#26222e")) -> UIColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    return 0.299 * r + 0.587 * g + 0.114 * b > 0.62 ? dark : .white
  }
  static func finish(
    _ id: String, _ name: String, pro: Bool = true, fx: FX = .sheen,
    body: (String, String), alpha: (CGFloat, CGFloat) = (1, 1), buttons: [String], labels: [String]? = nil,
    dpad: String = "#26262b", dish: String? = nil, recess: String? = nil, print: String? = nil,
    bumper: String? = nil, stick: String = "#25252b", bezel: String = "#3f3d49",
    lcd: (String, String) = ("#a9b88d", "#1f3020"), lcdGlow: Bool = false,
    rim: String = "#ffffff", rimAlpha: CGFloat = 0.6, accent: [String] = [],
    split: [String]? = nil, texture: Texture = .none
  ) -> PadTheme {
    let top = UIColor.hex(body.0).withAlphaComponent(alpha.0), bottom = UIColor.hex(body.1).withAlphaComponent(alpha.1)
    let face = buttons.map { UIColor.hex($0) }
    let mid = UIColor.hex(body.0).mix(.hex(body.1), 0.5)
    var t = PadTheme(
      id: id, name: name, pro: pro, fx: fx,
      bodyTop: top, bodyBottom: bottom, rimLight: UIColor.hex(rim).withAlphaComponent(rimAlpha),
      dish: dish.map { .hex($0) } ?? mid.shade(-0.16).withAlphaComponent(alpha.1),
      dpadRecess: recess.map { .hex($0) } ?? UIColor.hex(body.0).shade(-0.07).withAlphaComponent(alpha.0),
      dpad: .hex(dpad),
      buttons: face, labels: labels.map { $0.map { .hex($0) } } ?? face.map { ink(on: $0) },
      rubber: UIColor.hex(body.1).mix(.black, 0.45), print: print.map { .hex($0) } ?? ink(on: mid, dark: mid.shade(-0.55)),
      bumper: bumper.map { .hex($0) } ?? UIColor.hex(body.0).shade(0.05).withAlphaComponent(alpha.0),
      stick: .hex(stick), bezel: .hex(bezel), lcdBack: .hex(lcd.0), lcdInk: .hex(lcd.1), lcdGlow: lcdGlow,
      accent: accent.map { .hex($0) })
    t.split = split?.map { .hex($0) }
    t.texture = texture
    return t
  }

  // MARK: Free

  static let graphite = finish("graphite", "Graphite", pro: false, fx: .none, body: ("#4b4c55", "#2a2b31"),
    buttons: ["#f2c12e", "#e0473f", "#3fb35f", "#3a78d8"], dpad: "#18181c", print: "#a9a9b6", bezel: "#202026")
  static let snow = finish("snow", "Snow", pro: false, fx: .none, body: ("#f7f7f5", "#dadad6"),
    buttons: ["#2d2d33", "#2d2d33", "#2d2d33", "#2d2d33"], labels: ["#f2c12e", "#ff5a52", "#4cd47a", "#58a6ff"], dpad: "#2d2d33", print: "#8b8b96")
  static let brick = finish("brick", "Brick", pro: false, fx: .none, body: ("#cbc7c1", "#aaa6a0"),
    buttons: ["#9e2a5e", "#9e2a5e", "#9e2a5e", "#9e2a5e"], dpad: "#2b2b2e", print: "#2f2c6e", bezel: "#5c5a66",
    lcd: ("#8bac0f", "#0f380f"))

  // MARK: Pro classics

  static let superPurple = finish("super-purple", "Super Purple", body: ("#d6d3cd", "#b5b1ab"),
    buttons: ["#c4bdea", "#5b4fa6", "#5b4fa6", "#c4bdea"], labels: ["#3c3375", "#ffffff", "#ffffff", "#3c3375"],
    dpad: "#2b2a30", dish: "#a9a3c8", print: "#5b4fa6")
  static let eightBit = finish("eight-bit", "Eight-Bit", body: ("#dcd9d3", "#bdb9b3"),
    buttons: ["#c8202f", "#c8202f", "#c8202f", "#c8202f"], dpad: "#151517", dish: "#1f1f22", recess: "#2a2a2e", print: "#c8202f")
  static let cube = finish("cube", "Cube", body: ("#5c50bb", "#372d84"),
    buttons: ["#cbc8dc", "#e5393b", "#2fbf5b", "#cbc8dc"], labels: ["#372d84", "#ffffff", "#ffffff", "#372d84"],
    dpad: "#241f5c", print: "#d9d5ff", bezel: "#1f1a4f", rim: "#d9d5ff")
  static let spice = finish("spice", "Spice", body: ("#f6932d", "#c85e0e"),
    buttons: ["#f3dcc2", "#e5393b", "#2fbf5b", "#f3dcc2"], labels: ["#8a3f05", "#ffffff", "#ffffff", "#8a3f05"],
    dpad: "#5a2c05", print: "#fff1df", bezel: "#4a2405", rim: "#ffe2c2")
  static let robotWhite = finish("robot-white", "Robot White", body: ("#f3f4f6", "#d2d5db"),
    buttons: ["#1b1c20", "#1b1c20", "#1b1c20", "#1b1c20"], labels: ["#f2c12e", "#ff5a52", "#4cd47a", "#58a6ff"],
    dpad: "#1b1c20", dish: "#c9ccd3", print: "#7c808b", accent: ["#4fc3f7"])
  static let midnightSix = finish("midnight-six", "Midnight Six", body: ("#2c2c31", "#121214"),
    buttons: ["#3b3b42", "#3b3b42", "#3b3b42", "#3b3b42"], labels: ["#ff5252", "#ff5252", "#ff5252", "#ff5252"],
    dpad: "#0e0e10", print: "#d8d8de", bezel: "#0b0b0d", rim: "#9a9aa6", rimAlpha: 0.35, accent: ["#ff5252"])
  static let swirl = finish("swirl", "Swirl", body: ("#f3f1ec", "#d4d1c9"),
    buttons: ["#f2c12e", "#e0473f", "#3a78d8", "#3fb35f"], dpad: "#3a3a40", print: "#e8721c",
    lcd: ("#16161b", "#ff8a2a"), lcdGlow: true, accent: ["#ff8a2a"])
  static let redVisor = finish("red-visor", "Red Visor", fx: .neon, body: ("#1c0a0d", "#0a0304"),
    buttons: ["#c1121f", "#c1121f", "#c1121f", "#c1121f"], labels: ["#ffd6d9", "#ffd6d9", "#ffd6d9", "#ffd6d9"],
    dpad: "#2a0b0e", print: "#ff6b6b", bumper: "#2a0e12", bezel: "#120304", lcd: ("#120000", "#ff2b2b"), lcdGlow: true,
    rim: "#ff2b2b", rimAlpha: 0.35, accent: ["#ff2b2b", "#ff6a6a", "#b3001b", "#ff2b2b"])
  static let arcade = finish("arcade", "Arcade", body: ("#1e1e25", "#0d0d11"),
    buttons: ["#ffd400", "#ff2e3d", "#00c853", "#1e88e5"], dpad: "#e8e8ec", print: "#ffffff", bezel: "#0a0a0d",
    lcd: ("#050508", "#39ff8e"), lcdGlow: true, rim: "#ff2e3d", rimAlpha: 0.3, accent: ["#ff2e3d", "#ffd400"])

  // MARK: Pro translucents (the electronics show through)

  private static func clear(_ id: String, _ name: String, _ top: String, _ bottom: String, lcdInk: String, ink: String) -> PadTheme {
    finish(id, name, fx: .crystal, body: (top, bottom), alpha: (0.55, 0.72),
      buttons: ["#f2c12e", "#e5393b", "#3a78d8", "#2fbf5b"], dpad: "#1d2530", print: ink,
      stick: "#1d2530", bezel: "#14141a", lcd: ("#0d0d14", lcdInk), lcdGlow: true, rimAlpha: 0.85, accent: ["#ffffff", lcdInk])
  }
  static let atomic = clear("atomic", "Atomic", "#7d4bb3", "#3e2066", lcdInk: "#e0c8ff", ink: "#eadcff")
  static let jungle = clear("jungle", "Jungle", "#43a851", "#1d5a26", lcdInk: "#c8ffcf", ink: "#e2ffe6")
  static let ice = clear("ice", "Ice", "#8fd3ff", "#2c6c9c", lcdInk: "#d6f1ff", ink: "#eaf8ff")
  static let fire = clear("fire", "Fire", "#ff6d3f", "#a3201b", lcdInk: "#ffd2bf", ink: "#fff0e8")
  static let smoke = clear("smoke", "Smoke", "#6d6d78", "#1d1d23", lcdInk: "#e6e6f0", ink: "#f2f2f7")

  // MARK: Pro pastels and metals

  static let mint = finish("mint", "Mint", body: ("#c4f2de", "#94d8bc"),
    buttons: ["#ff9ec7", "#ffd6a5", "#a0c4ff", "#cdb4db"], labels: ["#5a2b45", "#5a3a12", "#1f3b6b", "#3e2a4f"], dpad: "#4f6b62", print: "#3f6b5c")
  static let bubblegum = finish("bubblegum", "Bubblegum", body: ("#ffc6df", "#f59ac2"),
    buttons: ["#ffffff", "#7ee0e0", "#ffffff", "#7ee0e0"], labels: ["#c2457e", "#1e6b6b", "#c2457e", "#1e6b6b"], dpad: "#b8417a", print: "#a8346a")
  static let lavender = finish("lavender", "Lavender", body: ("#dccbf7", "#b9a1e8"),
    buttons: ["#fff3b0", "#ffb3c6", "#bde0fe", "#caffbf"], labels: ["#5b4b8a", "#5b4b8a", "#5b4b8a", "#5b4b8a"], dpad: "#5b4b8a", print: "#5b4b8a")
  static let peach = finish("peach", "Peach", body: ("#ffdcbd", "#f4b087"),
    buttons: ["#118ab2", "#ff8fab", "#ffd166", "#06d6a0"], dpad: "#8a4b3a", print: "#8a4b3a")
  static let gold = finish("gold", "Gold", body: ("#f7da7d", "#b5832a"),
    buttons: ["#1c1c1f", "#1c1c1f", "#1c1c1f", "#1c1c1f"], labels: ["#f7da7d", "#f7da7d", "#f7da7d", "#f7da7d"],
    dpad: "#1c1c1f", dish: "#9a6e1f", print: "#5a3d08", bumper: "#ecca66", rim: "#fff6d0", rimAlpha: 0.9, accent: ["#fff1b8"])
  static let chrome = finish("chrome", "Chrome", body: ("#eef0f3", "#959ca7"),
    buttons: ["#2b2f36", "#2b2f36", "#2b2f36", "#2b2f36"], labels: ["#f2c12e", "#ff5a52", "#4cd47a", "#58a6ff"],
    dpad: "#2b2f36", dish: "#7b828d", print: "#3b4049", rim: "#ffffff", rimAlpha: 0.95, accent: ["#ffffff"])

  // MARK: Pro materials

  static let splitNeon = finish("split-neon", "Split Neon", body: ("#22c6f0", "#0a96bd"),
    buttons: ["#2b2b30", "#2b2b30", "#2b2b30", "#2b2b30"], labels: ["#ffffff", "#ffffff", "#ffffff", "#ffffff"],
    dpad: "#2b2b30", print: "#ffffff", bezel: "#18181c", split: ["#0ab9e6", "#ff3c28"])
  static let woodgrain = finish("woodgrain", "Woodgrain", body: ("#28252a", "#121013"),
    buttons: ["#3a3539", "#f08a24", "#f08a24", "#3a3539"], dpad: "#151314", dish: "#1d1a1c", print: "#e9d8b8", bezel: "#0c0b0c", texture: .wood)
  static let carbon = finish("carbon", "Carbon", body: ("#2d2f34", "#16171a"),
    buttons: ["#e6e6ea", "#ff4d4d", "#4dd0ff", "#ffd24d"], dpad: "#0f1012", print: "#c8cad2", bezel: "#0a0a0c",
    rim: "#c8cad2", rimAlpha: 0.4, accent: ["#ff4d4d"], texture: .carbon)
  static let camo = finish("camo", "Camo", body: ("#6c7b50", "#4a5536"),
    buttons: ["#c2b280", "#8b5a2b", "#c2b280", "#8b5a2b"], dpad: "#2e3324", print: "#e6dcc0", bezel: "#262a1e", texture: .camo)

  // MARK: Pro animated

  static let galaxy = finish("galaxy", "Galaxy", fx: .galaxy, body: ("#1c1344", "#070513"),
    buttons: ["#b388ff", "#ff80ab", "#80d8ff", "#ccff90"], dpad: "#0d0a24", print: "#c9bfff", bezel: "#05030e",
    lcd: ("#05030f", "#d1c4ff"), lcdGlow: true, rim: "#b388ff", rimAlpha: 0.4, accent: ["#b388ff", "#80d8ff", "#ff80ab"])
  static let lava = finish("lava", "Lava", fx: .lava, body: ("#3c0e0c", "#170403"),
    buttons: ["#ffb300", "#ff3d00", "#ffd180", "#ff6e40"], dpad: "#200605", print: "#ffb08a", bezel: "#120302",
    lcd: ("#1a0500", "#ff9e40"), lcdGlow: true, rim: "#ff6e40", rimAlpha: 0.45, accent: ["#ff6e40", "#ffb300", "#ff3d00"])
  static let synthwave = finish("synthwave", "Synthwave", fx: .synthwave, body: ("#2d0b45", "#6b0f5a"),
    buttons: ["#00e5ff", "#ff2e88", "#ffe259", "#7c4dff"], dpad: "#180626", print: "#ff9be6", bezel: "#0f0318",
    lcd: ("#12001f", "#ff8ae2"), lcdGlow: true, rim: "#ff2e88", rimAlpha: 0.5, accent: ["#ff2e88", "#00e5ff", "#ffe259"])
  static let aurora = finish("aurora", "Aurora", fx: .aurora, body: ("#0d2d3c", "#05111a"),
    buttons: ["#69f0ae", "#40c4ff", "#b388ff", "#ffff8d"], dpad: "#06161f", print: "#a7ffeb", bezel: "#03090d",
    lcd: ("#021018", "#9fffe0"), lcdGlow: true, rim: "#69f0ae", rimAlpha: 0.4, accent: ["#69f0ae", "#40c4ff", "#b388ff"])
  static let rainbow = finish("rainbow", "Rainbow", fx: .rainbow, body: ("#1d1d25", "#0c0c11"),
    buttons: ["#ff5252", "#ffd740", "#69f0ae", "#40c4ff"], dpad: "#101015", print: "#e0e0ea", bezel: "#08080b",
    lcd: ("#07070a", "#ffffff"), lcdGlow: true, accent: ["#ff5252", "#ffd740", "#69f0ae", "#40c4ff", "#b388ff", "#ff5252"])

}
