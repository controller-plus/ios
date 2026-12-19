import StoreKit
import UIKit

/// Pro stays on controller hardware: live finishes, LCD prices and a paged LCD document.
final class ProView: UIView {
  var source: String?
  var onClose: (() -> Void)?
  private let aurora = AuroraLayer(), shell = SupportShell()
  private let phone = UIView(), screenView = UIView(), showcase = ControllerPad()
  let finishLCD = InsetLCD(), document = InsetLCD()
  private(set) var planCards: [PlanCard] = []
  private var selectedPlan = Purchases.monthlyID
  private var busy = false, requestedStore = false, storeUnavailable = false
  /// Whether the page last showed Pro as active (it follows `Purchases.changed`).
  private var shownActive = false
  private var finishTimer: Timer?, finishIndex = 0
  private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
  private var finishes: [PadTheme] { PadTheme.all.filter(\.pro) }
  private let ring = CAGradientLayer(), ringMask = CAShapeLayer()
  private lazy var cta = key(tr("GET PRO"), id:"pro-buy", style:.yellow) { [weak self] in self?.buy() }
  private lazy var up = key("", id:"pro-up", symbol:"chevron.up") { [weak self] in self?.document.move(-1) }
  private lazy var down = key("", id:"pro-down", symbol:"chevron.down") { [weak self] in self?.document.move(1) }
  private lazy var restore = key(tr("RESTORE"), id:"pro-restore") { [weak self] in self?.restorePurchase() }
  private lazy var manage = key(tr("MANAGE"), id:"pro-manage") { [weak self] in self?.manageSubscription() }
  private lazy var terms = key(tr("TERMS"), id:"pro-terms") { UIApplication.shared.open(URL(string:"https://controller.plus/terms")!) }
  private lazy var privacy = key(tr("PRIVACY"), id:"pro-privacy") { UIApplication.shared.open(URL(string:"https://controller.plus/privacy")!) }
  private lazy var close = key(tr("CLOSE"), id:"pro-close", style:.magenta) { [weak self] in self?.dismissPage() }

  override init(frame: CGRect) {
    super.init(frame:frame)
    backgroundColor = .black; accessibilityViewIsModal = true; accessibilityIdentifier = "pro-controller"
    layer.addSublayer(aurora); shell.theme = .cube
    showcase.isUserInteractionEnabled = false; showcase.backgroundColor = .clear
    showcase.isOpaque = false; showcase.animation = !reduceMotion
    showcase.player = "PRO"; showcase.connectionText = tr("EVERY FINISH")
    phone.backgroundColor = .hex("#16161b"); phone.layer.cornerRadius = 18
    phone.layer.borderWidth = 2; phone.layer.borderColor = UIColor.hex("#777092").cgColor
    screenView.backgroundColor = .black; screenView.clipsToBounds = true; screenView.layer.cornerRadius = 12
    phone.addSubview(screenView); screenView.addSubview(showcase)
    finishLCD.textSize = 10; finishLCD.fitsText = true
    document.heading = "CONTROLLER+ PRO"; document.textSize = 12; document.showsPosition = true
    document.editor.accessibilityIdentifier = "pro-document"
    document.onPosition = { [weak self] before, after in self?.up.isEnabled = before; self?.down.isEnabled = after }
    up.accessibilityLabel = tr("Read previous Pro page"); down.accessibilityLabel = tr("Read next Pro page")
    for part in [shell,phone,finishLCD,document,cta,up,down,restore,manage,terms,privacy,close] { addSubview(part) }
    planCards = Purchases.productIDs.map { id in
      let card = PlanCard(id:id)
      card.addAction(UIAction { [weak self] _ in self?.selectedPlan = id; self?.refresh() },for:.touchUpInside)
      addSubview(card); return card
    }
    ring.type = .conic
    ring.colors = ["#ff4f8b","#ffe259","#4dffb8","#4dc3ff","#a14dff","#ff4f8b"].map { UIColor.hex($0).cgColor }
    ring.startPoint = CGPoint(x:0.5,y:0.5); ring.endPoint = CGPoint(x:0.5,y:0)
    ring.mask = ringMask; shell.layer.addSublayer(ring)
    showFinish(animated:false); refresh()
    // An open page follows the store: a refund or expiry takes Pro away, an Ask to Buy approval
    // or a restore elsewhere brings it, without closing and reopening the page.
    NotificationCenter.default.addObserver(self, selector: #selector(entitlementChanged), name: Purchases.changed, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func entitlementChanged() {
    let wasActive = shownActive
    refresh()
    // Pro that arrives while the page is open, from outside its own keys (an approval), gets
    // the same thanks as a purchase made here; the keys' own work celebrates when it finishes.
    if !wasActive && shownActive && !busy { celebrate() }
  }
  private func key(_ text: String, id: String, symbol: String? = nil, style: KeyButton.Style = .dark, action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(text,symbol:symbol,style:style) { KeySounds.shared.play(.small); action() }
    key.title.font = Theme.pixel(10,bold:true); key.titleInset = 5; key.accessibilityIdentifier = id
    return key
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let l = ProPanelLayout(size:bounds.size,safe:safeAreaInsets,squarePhone:ScreenFit.isSquarePhone(bounds.size))
    shell.frame = l.shell; phone.frame = l.preview
    screenView.frame = phone.bounds.insetBy(dx:6,dy:6); showcase.frame = screenView.bounds
    finishLCD.frame = l.finish; document.frame = l.document
    for (card,rect) in zip(planCards,l.plans) { card.frame = rect }
    cta.frame = l.buy; up.frame = l.tools[0]; down.frame = l.tools[1]
    restore.frame = l.tools[2]; manage.frame = l.tools[2]
    terms.frame = l.links[0]; privacy.frame = l.links[1]; close.frame = l.links[2]
    CATransaction.begin(); CATransaction.setDisableActions(true)
    ring.frame = shell.bounds.insetBy(dx:5,dy:5); ringMask.frame = ring.bounds
    let outline = UIBezierPath(roundedRect:ring.bounds,cornerRadius:36)
    outline.append(UIBezierPath(roundedRect:ring.bounds.insetBy(dx:2,dy:2),cornerRadius:34).reversing())
    ringMask.path = outline.cgPath
    CATransaction.commit()
    aurora.place(in:bounds,moving:!reduceMotion)
    if !reduceMotion, ring.animation(forKey:"colour") == nil {
      let colour = CABasicAnimation(keyPath:"colors"); colour.fromValue = ring.colors
      colour.toValue = Array((ring.colors ?? []).reversed()); colour.duration = 3
      colour.autoreverses = true; colour.repeatCount = .infinity; ring.add(colour,forKey:"colour")
    }
  }
  private func showFinish(animated: Bool) {
    guard !finishes.isEmpty else { return }
    let finish = finishes[finishIndex % finishes.count]
    let apply = { [self] in showcase.skinName = finish.id; finishLCD.text = finish.name.uppercased()+(finish.fx == .none ? "" : " · "+tr("ANIMATED")) }
    if animated && !reduceMotion { UIView.transition(with:screenView,duration:0.45,options:.transitionCrossDissolve,animations:apply) }
    else { apply() }
  }
  override func didMoveToSuperview() {
    super.didMoveToSuperview(); finishTimer?.invalidate()
    guard superview != nil else { return }
    finishTimer = Timer.scheduledTimer(withTimeInterval:2.2,repeats:true) { [weak self] _ in
      guard let self else { return }; self.finishIndex += 1; self.showFinish(animated:true)
    }
  }
  /// A plan's price with its period: "$1.99 / month", "$14.99 / year" or "$39.99".
  private func priceText(_ id: String, short: Bool = false) -> String? {
    guard let product = Purchases.shared.products[id] else {
      // Captures only (the simulator has no store prices).
      guard Self.capturePrice != nil else { return nil }
      return ["pro.controller.plus.monthly": short ? "$1.99/mo" : "$1.99 / month", "pro.controller.plus.annual": short ? "$14.99/yr" : "$14.99 / year", "pro.controller.plus": "$39.99"][id]
    }
    guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
    // The store's own price, its period in the app's language.
    let price = product.displayPrice
    switch period.unit {
    case .day where period.value == 7, .week: return short ? tr("{0}/wk", price) : tr("{0} / week", price)
    case .day: return short ? tr("{0}/day", price) : tr("{0} / day", price)
    case .month: return period.value == 1 ? (short ? tr("{0}/mo", price) : tr("{0} / month", price)) : (short ? tr("{0}/{1} months", price, period.value) : tr("{0} / {1} months", price, period.value))
    case .year: return short ? tr("{0}/yr", price) : tr("{0} / year", price)
    @unknown default: return short ? tr("{0}/period", price) : tr("{0} / period", price)
    }
  }
  /// How much less a year costs than twelve months, from the store's prices ("SAVE 37%").
  private func yearlySaving() -> String? {
    if let m = Purchases.shared.products[Purchases.monthlyID]?.price, let y = Purchases.shared.products[Purchases.annualID]?.price, m > 0 {
      let saving = Int((1 - NSDecimalNumber(decimal: y).doubleValue / (NSDecimalNumber(decimal: m).doubleValue * 12)) * 100)
      return saving >= 5 ? tr("SAVE {0}%", saving) : nil
    }
    return Self.capturePrice != nil ? tr("SAVE {0}%", 37) : nil
  }
  private static var capturePrice: String? {
#if DEBUG
    let a = ProcessInfo.processInfo.arguments
    guard let i = a.firstIndex(of: "--fake-price"), a.count > i + 1 else { return nil }
    return a[i + 1]
#else
    return nil
#endif
  }
  func refresh() {
    let purchases = Purchases.shared, active = purchases.entitled
    shownActive = active
    let subscribed = active && purchases.entitledProduct != Purchases.lifetimeID
    for card in planCards {
      let name = [Purchases.monthlyID:tr("MONTHLY"),Purchases.annualID:tr("YEARLY"),Purchases.lifetimeID:tr("LIFETIME")][card.id] ?? ""
      card.set(name:name,price:priceText(card.id,short:true) ?? "…")
      card.isSelected = card.id == selectedPlan; card.isHidden = active
    }
    restore.isHidden = active; manage.isHidden = !subscribed
    // A lifetime owner has no subscription to manage; the restore key stays available.
    if active && !subscribed { restore.isHidden = false }
    cta.title.text = active ? tr("PRO IS ACTIVE") : tr("GET PRO")
    cta.isEnabled = !active && !busy && priceText(selectedPlan) != nil
    var text = [
      tr("YOUR CONTROLLER, YOUR LOOK"), tr("Animated finishes, Button sparks, sound packs and custom controller and LCD colours."), "",
      tr("MORE WAYS TO PLAY"), tr("Streamer controls, macros, saved decks and per-game profiles."), "",
      tr("THE PRO NETWORK"), tr("Direct play comes first. When it cannot connect, Pro can use the Pro relay network."), "",
      tr("SUPPORT CONTROLLER+"), tr("Pro helps keep the base controller free. All controller modes and SDK games stay free."), "", "",
    ].joined(separator: "\n")
    if active {
      text += tr("PRO IS ACTIVE")+"\n"+tr("Thank you for supporting Controller+!")+"\n"+(subscribed ? tr("Manage or cancel your plan with MANAGE.") : tr("Your lifetime purchase is active on this Apple Account."))
    } else if let price = priceText(selectedPlan) {
      let name = selectedPlan == Purchases.monthlyID ? tr("MONTHLY") : selectedPlan == Purchases.annualID ? tr("YEARLY") : tr("LIFETIME")
      text = tr("SELECTED: {0}", name)+"\n"+price+"\n\n"+text
      text += selectedPlan == Purchases.lifetimeID
        ? tr("ONE PAYMENT")+"\n"+tr("Pro is yours for life on this Apple Account, on every iPhone and iPad.")
        : tr("SUBSCRIPTION")+"\n"+tr("Renews automatically at {0} until you cancel. Cancel in Settings > your name > Subscriptions at least a day before renewal.", price)
      if selectedPlan == Purchases.annualID, let saving = yearlySaving() { text += "\n"+tr("{0} compared with twelve monthly payments.", saving) }
    } else {
      text = (storeUnavailable ? tr("App Store prices are unavailable. Close this page and try again.") : tr("Loading prices from the App Store…"))+"\n\n"+text
      if !requestedStore {
        requestedStore = true
        Task { [weak self] in
          do { try await Purchases.shared.load() } catch { self?.storeUnavailable = true }
          if Purchases.shared.plans.isEmpty { self?.storeUnavailable = true }
          self?.refresh()
        }
      }
    }
    document.text = text+"\n\n"+tr("TERMS AND PRIVACY")+"\n"+tr("Use the physical keys below to read the terms or privacy policy. RESTORE checks purchases on this Apple Account.")
    setNeedsLayout()
  }
  private func manageSubscription() {
    guard let scene = window?.windowScene else { return }
    Task { try? await AppStore.showManageSubscriptions(in:scene) }
  }
  private func buy() {
    guard !busy, cta.isEnabled else { return }
    busy = true; cta.isEnabled = false; document.heading = tr("OPENING THE APP STORE")
    Analytics.shared.track("paywall_cta")
    Task { [weak self] in
      let bought = (try? await Purchases.shared.buy(self?.selectedPlan ?? Purchases.monthlyID)) ?? false
      guard let self else { return }; self.busy = false; self.document.heading = "CONTROLLER+ PRO"
      self.refresh(); if bought { self.celebrate() }
    }
  }
  private func restorePurchase() {
    guard !busy else { return }; busy = true; restore.isEnabled = false
    document.heading = tr("CHECKING PURCHASES")
    Task { [weak self] in
      do { try await Purchases.shared.restore() } catch {
        guard let self else { return }
        self.busy = false; self.restore.isEnabled = true
        self.document.heading = tr("COULD NOT CHECK PURCHASES")
        return
      }
      guard let self else { return }; self.busy = false; self.restore.isEnabled = true; self.refresh()
      self.document.heading = Purchases.shared.entitled ? tr("PURCHASE RESTORED") : tr("NO PURCHASE FOUND")
      if Purchases.shared.entitled { self.celebrate() }
    }
  }
  /// Confetti from the top, once.
  private func celebrate() {
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    guard !reduceMotion else { return }
    let emitter = CAEmitterLayer()
    emitter.emitterPosition = CGPoint(x: bounds.midX, y: -10)
    emitter.emitterShape = .line
    emitter.emitterSize = CGSize(width: bounds.width, height: 1)
    emitter.emitterCells = ["#ff4f8b", "#ffe259", "#4dffb8", "#4dc3ff", "#a14dff", "#ffffff"].map { hex in
      let cell = CAEmitterCell()
      cell.birthRate = 18
      cell.lifetime = 4
      cell.velocity = 220
      cell.velocityRange = 120
      cell.emissionLongitude = .pi
      cell.emissionRange = .pi / 5
      cell.spin = 3
      cell.spinRange = 6
      cell.scale = 0.6
      cell.scaleRange = 0.3
      cell.color = UIColor.hex(hex).cgColor
      cell.contents = Self.confettiImage
      return cell
    }
    layer.addSublayer(emitter)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { emitter.birthRate = 0 }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { emitter.removeFromSuperlayer() }
  }
  private static let confettiImage: CGImage? = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 7)).image { ctx in
    UIColor.white.setFill()
    ctx.fill(CGRect(x: 0, y: 0, width: 12, height: 7))
  }.cgImage

  func present(in host: UIView) {
    frame = host.bounds; autoresizingMask = [.flexibleWidth,.flexibleHeight]; alpha = 0
    host.addSubview(self); Analytics.shared.track("paywall_view", source.map { ["source":$0] } ?? [:])
    UIView.animate(withDuration:0.25) { self.alpha = 1 }
    UIAccessibility.post(notification:.screenChanged,argument:document)
  }
  @objc func dismissPage() {
    finishTimer?.invalidate()
    UIView.animate(withDuration:0.2,animations:{ self.alpha = 0 }) { _ in self.removeFromSuperview(); self.onClose?() }
  }
}

struct ProPanelLayout {
  let shell: CGRect, preview: CGRect, finish: CGRect, document: CGRect, buy: CGRect
  let plans: [CGRect], tools: [CGRect], links: [CGRect]
  init(size: CGSize, safe: UIEdgeInsets, squarePhone: Bool = false) {
    let area = CGRect(x:max(12,safe.left),y:max(12,safe.top),width:size.width-max(12,safe.left)-max(12,safe.right),height:size.height-max(12,safe.top)-max(12,safe.bottom))
    shell = CGRect(x:area.midX-min(1280,area.width)/2,y:area.midY-min(1100,area.height)/2,width:min(1280,area.width),height:min(1100,area.height))
    let inner = shell.insetBy(dx:shell.width < 400 ? 18 : 24,dy:18), gap: CGFloat = 8
    let wide = inner.width > inner.height*1.25
    let compact = !wide && inner.height < 540
    var planHeight: CGFloat = compact ? 100 : 120, buyHeight: CGFloat = 44, planTop: CGFloat? = nil
    let rail: CGRect
    // The opened iPhone Duo's nearly square screen leaves half the right column empty in the
    // usual arrangement. There the left column is the whole Pro story on one tall LCD, and the
    // right column runs from the live finishes down to the plans, Get Pro and the footer keys.
    let tall = wide && squarePhone
    if tall {
      let width = (inner.width-gap)*0.48
      document = CGRect(x:inner.minX,y:inner.minY,width:width,height:inner.height-52)
      rail = CGRect(x:inner.minX+width+gap,y:inner.minY,width:inner.width-width-gap,height:inner.height)
      // Plans and Get Pro first take a little more height; the finishes take what is left, and
      // what the finishes cannot use makes the plans taller (bigger prices) and parts the keys.
      planHeight = 150; buyHeight = 60
      let room = rail.height-44-gap*5-42-planHeight-buyHeight
      let h = max(84,min(rail.width/2.05,room)), previewWidth = min(rail.width,h*2.05)
      preview = CGRect(x:rail.midX-previewWidth/2,y:rail.minY,width:previewWidth,height:h)
      finish = CGRect(x:rail.minX,y:preview.maxY+gap,width:rail.width,height:42)
      let spare = max(0,room-h), grow = min(spare/2,40)
      planHeight += grow
      planTop = finish.maxY+gap*2+(spare-grow)/2
    } else if wide {
      let width = (inner.width-gap)*0.48
      let h = min(width/2.05,inner.height*0.32,max(40,inner.height-206))
      let previewWidth = min(width,h*2.05)
      preview = CGRect(x:inner.minX+(width-previewWidth)/2,y:inner.minY,width:previewWidth,height:h)
      finish = CGRect(x:inner.minX,y:preview.maxY+gap,width:width,height:42)
      document = CGRect(x:inner.minX,y:finish.maxY+gap,width:width,height:inner.maxY-finish.maxY-gap-52)
      rail = CGRect(x:inner.minX+width+gap,y:inner.minY,width:inner.width-width-gap,height:inner.height)
    } else {
      let h = compact ? 84 : min(inner.width/2.05,max(84,inner.height*0.19))
      preview = CGRect(x:inner.minX,y:inner.minY,width:inner.width,height:h)
      finish = CGRect(x:inner.minX,y:preview.maxY+gap,width:inner.width,height:42)
      let railHeight = planHeight+156
      rail = CGRect(x:inner.minX,y:inner.maxY-railHeight,width:inner.width,height:railHeight)
      document = CGRect(x:inner.minX,y:finish.maxY+gap,width:inner.width,height:rail.minY-finish.maxY-gap*2)
    }
    let planWidth = (rail.width-gap*2)/3, top = planTop ?? rail.minY
    plans = (0..<3).map { CGRect(x:rail.minX+CGFloat($0)*(planWidth+gap),y:top,width:planWidth,height:planHeight) }
    let buyRect = CGRect(x:rail.minX,y:top+planHeight+gap,width:rail.width,height:buyHeight)
    buy = buyRect
    let keyWidth = (rail.width-gap*2)/3
    if tall {
      let footerWidth = (rail.width-gap*3)/4
      let footer = (0..<4).map { CGRect(x:rail.minX+CGFloat($0)*(footerWidth+gap),y:rail.maxY-44,width:footerWidth,height:44) }
      let scrollWidth = (document.width-gap)/2
      tools = [CGRect(x:document.minX,y:document.maxY+gap,width:scrollWidth,height:44),CGRect(x:document.minX+scrollWidth+gap,y:document.maxY+gap,width:scrollWidth,height:44),footer[0]]
      links = Array(footer.dropFirst())
    } else if wide {
      let footerWidth = (rail.width-gap*3)/4
      let footer = (0..<4).map { CGRect(x:rail.minX+CGFloat($0)*(footerWidth+gap),y:rail.maxY-44,width:footerWidth,height:44) }
      let scrollWidth = (document.width-gap)/2
      tools = [CGRect(x:document.minX,y:document.maxY+gap,width:scrollWidth,height:44),CGRect(x:document.minX+scrollWidth+gap,y:document.maxY+gap,width:scrollWidth,height:44),footer[0]]
      links = Array(footer.dropFirst())
    } else {
      let row = (0..<3).map { CGRect(x:rail.minX+CGFloat($0)*(keyWidth+gap),y:buyRect.maxY+gap,width:keyWidth,height:44) }
      tools = row; links = row.map { $0.offsetBy(dx:0,dy:52) }
    }
  }
}

/// Prices sit on glass; the physical key below chooses the plan.
final class PlanCard: UIControl {
  let id: String, display = InsetLCD()
  private var planName = "", planPrice = ""
  private lazy var key = KeyButton(tr("SELECT"),style:.dark) { [weak self] in self?.sendActions(for:.touchUpInside) }
  init(id: String) {
    self.id = id; super.init(frame:.zero)
    display.textSize = 10; display.fitsText = true; display.isUserInteractionEnabled = false
    key.title.font = Theme.pixel(9,bold:true); key.titleInset = 3
    key.accessibilityIdentifier = "pro-plan-"+id
    addSubview(display); addSubview(key)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(name: String, price: String) {
    planName = name; planPrice = price; updateDisplay()
    key.accessibilityLabel = tr("Choose {0}", name.lowercased(with: L10n.locale))+", "+price
  }
  private func updateDisplay() {
    let compact = bounds.height > 0 && bounds.height < 120
    display.heading = compact ? "" : planName
    display.text = compact ? planName+"\n"+planPrice : planPrice.replacingOccurrences(of:"/",with:"\n/")
  }
  override var isSelected: Bool { didSet {
    key.title.text = isSelected ? tr("SELECTED") : tr("SELECT")
    if isSelected { key.accessibilityTraits.insert(.selected) } else { key.accessibilityTraits.remove(.selected) }
    display.style = isSelected ? .init(back:.hex("#ffe293"),ink:.hex("#3b2c15"),glow:false) : .init(back:.hex("#a9b88d"),ink:.hex("#1f3020"),glow:false)
  } }
  override func layoutSubviews() {
    super.layoutSubviews(); updateDisplay()
    let height = max(0,bounds.height-52)
    display.frame = CGRect(x:0,y:0,width:bounds.width,height:height)
    key.frame = CGRect(x:0,y:height+8,width:bounds.width,height:44)
  }
}
