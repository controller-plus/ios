import StoreKit
import UIKit

/// Get Pro on light handheld plastic: the real controller in a graphite well, three plans with
/// the store's own prices, the chosen plan's terms and one gold key.
final class ProView: UIView {
  var source: String?
  var onClose: (() -> Void)?
  /// The user's own mix, set by the caller right after init. While it is set the hero shows that
  /// exact look under "Mix and match" and never switches to a finish of its own.
  var previewLook: ControllerLook? { didSet { showFinish(animated:false); updateSummary(); setNeedsLayout() } }

  private(set) var planCards: [PlanCard] = []
  private var selectedPlan = Purchases.monthlyID
  private var busy = false, requestedStore = false, loadingPrices = false, closing = false
  /// The store answered and still has no price for the chosen plan: the key reads Retry.
  private var storeUnavailable: Bool { requestedStore && !loadingPrices && priceText(selectedPlan) == nil }
  /// Whether the page last showed Pro as active (it follows `Purchases.changed`).
  private var shownActive = false
  /// Gold is shown first; the keys go through every Pro finish from there.
  private lazy var finishIndex = finishes.firstIndex { $0.id == "gold" } ?? 0
  private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
  private var finishes: [PadTheme] { PadTheme.all.filter(\.pro) }

  // Casing colours: warm ivory plastic, charcoal print, a graphite well and an amber badge.
  static let ivory = UIColor.hex("#f3f1e9"), ink = UIColor.hex("#22211d"), softInk = UIColor.hex("#58544a")
  static let hairline = UIColor.hex("#d9d3c3"), graphite = UIColor.hex("#2d2c31"), amber = UIColor.hex("#e8a417")

  private let header = UIView(), wordmark = UILabel(), badge = UILabel()
  private let closeKey = UIButton(type:.custom)
  private let leftScroll = UIScrollView(), rightScroll = UIScrollView()
  private let well = UIView(), showcase = ControllerPad(), finishName = UILabel()
  private let previousFinish = UIButton(type:.custom), nextFinish = UIButton(type:.custom)
  private var screws: [CAShapeLayer] = []
  private let lead = UILabel(), plansBox = UIView(), status = UILabel(), terms = UILabel()
  private let activeTitle = UILabel(), activeBody = UILabel()
  private var separators: [UIView] = []
  private let benefits = UILabel(), benefitsRule = UIView()
  private let restoreKey = UIButton(type:.custom), manageKey = UIButton(type:.custom)
  private let termsKey = UIButton(type:.custom), privacyKey = UIButton(type:.custom)
  private var statusText: String?
  private lazy var cta: KeyButton = {
    let key = KeyButton(tr("Get Pro"),style:.yellow) { [weak self] in KeySounds.shared.play(.small); self?.buy() }
    key.accessibilityIdentifier = "pro-buy"; key.titleInset = 14
    key.layer.shadowOpacity = 0.16; key.layer.shadowRadius = 3; key.layer.shadowOffset = CGSize(width:0,height:2)
    return key
  }()

  override init(frame: CGRect) {
    super.init(frame:frame)
    backgroundColor = Self.ivory; accessibilityViewIsModal = true; accessibilityIdentifier = "pro-controller"
    wordmark.text = "Controller+"; wordmark.textColor = Self.ink
    wordmark.accessibilityTraits = .header; wordmark.accessibilityLabel = "Controller+ Pro"
    badge.text = "★ PRO"; badge.textColor = .hex("#2a1d00"); badge.backgroundColor = Self.amber
    badge.textAlignment = .center; badge.layer.cornerRadius = 7; badge.clipsToBounds = true; badge.isAccessibilityElement = false
    closeKey.setImage(UIImage(systemName:"arrow.uturn.backward",withConfiguration:UIImage.SymbolConfiguration(pointSize:17,weight:.bold)),for:.normal)
    closeKey.tintColor = Self.ink; closeKey.backgroundColor = .hex("#e6e2d6")
    closeKey.layer.borderWidth = 1; closeKey.layer.borderColor = UIColor.hex("#cbc4b1").cgColor
    closeKey.accessibilityIdentifier = "pro-close"; closeKey.accessibilityLabel = tr("Close")
    closeKey.addAction(UIAction { [weak self] _ in KeySounds.shared.play(.small); self?.dismissPage() },for:.touchUpInside)
    for v in [wordmark,badge,closeKey] as [UIView] { header.addSubview(v) }

    well.backgroundColor = Self.graphite; well.layer.cornerRadius = 20
    well.layer.borderWidth = 1; well.layer.borderColor = UIColor.hex("#1b1a1e").cgColor
    showcase.isUserInteractionEnabled = false; showcase.backgroundColor = .clear; showcase.isOpaque = false
    showcase.animation = !reduceMotion; showcase.player = "PRO"; showcase.connectionText = tr("EVERY FINISH")
    showcase.isAccessibilityElement = false; showcase.accessibilityElementsHidden = true
    finishName.textColor = .hex("#f4f1e8"); finishName.textAlignment = .center
    finishName.adjustsFontSizeToFitWidth = true; finishName.minimumScaleFactor = 0.7
    // Right to left, previous sits on the right and points right.
    let back = L10n.isRightToLeft ? "chevron.right" : "chevron.left", ahead = L10n.isRightToLeft ? "chevron.left" : "chevron.right"
    for (key,symbol,id,label,step) in [(previousFinish,back,"pro-finish-previous",tr("Previous finish"),-1),(nextFinish,ahead,"pro-finish-next",tr("Next finish"),1)] {
      key.setImage(UIImage(systemName:symbol,withConfiguration:UIImage.SymbolConfiguration(pointSize:15,weight:.bold)),for:.normal)
      key.tintColor = .hex("#f4f1e8"); key.backgroundColor = .hex("#3d3c42"); key.layer.cornerRadius = 18
      key.accessibilityIdentifier = id; key.accessibilityLabel = label
      key.addAction(UIAction { [weak self] _ in self?.stepFinish(step) },for:.touchUpInside)
    }
    for v in [showcase,finishName,previousFinish,nextFinish] as [UIView] { well.addSubview(v) }
    screws = (0..<4).map { _ in
      let screw = CAShapeLayer(); screw.fillColor = UIColor.hex("#4a494f").cgColor
      screw.strokeColor = UIColor.hex("#1d1c20").cgColor; screw.lineWidth = 1; well.layer.addSublayer(screw); return screw
    }

    for label in [lead,status,terms,activeTitle,activeBody,benefits] { label.numberOfLines = 0; label.textAlignment = L10n.textStart }
    lead.textColor = Self.ink; status.textColor = Self.ink; terms.textColor = Self.softInk
    activeTitle.textColor = Self.ink; activeBody.textColor = Self.softInk; benefits.textColor = Self.ink
    status.accessibilityIdentifier = "pro-status"; terms.accessibilityIdentifier = "pro-plan-terms"
    activeTitle.accessibilityIdentifier = "pro-active"; benefits.accessibilityIdentifier = "pro-benefits"
    lead.accessibilityIdentifier = "pro-summary"
    benefitsRule.backgroundColor = Self.hairline

    plansBox.backgroundColor = .hex("#fbfaf6"); plansBox.layer.cornerRadius = 16; plansBox.clipsToBounds = true
    plansBox.layer.borderWidth = 1; plansBox.layer.borderColor = Self.hairline.cgColor
    planCards = Purchases.productIDs.map { id in
      let card = PlanCard(id:id)
      card.addAction(UIAction { [weak self] _ in
        // The plan is fixed while a purchase or restore runs.
        guard let self, !self.busy, !self.closing, self.selectedPlan != id else { return }
        Theme.tap(); self.selectedPlan = id; self.statusText = nil; self.refresh()
        UIAccessibility.post(notification:.layoutChanged,argument:card)
      },for:.touchUpInside)
      plansBox.addSubview(card); return card
    }
    separators = (0..<2).map { _ in let line = UIView(); line.backgroundColor = Self.hairline; plansBox.addSubview(line); return line }

    for (key,title,id) in [(restoreKey,tr("Restore"),"pro-restore"),(manageKey,tr("Manage"),"pro-manage"),(termsKey,tr("Terms"),"pro-terms"),(privacyKey,tr("Privacy"),"pro-privacy")] {
      key.setTitle(title,for:.normal); key.setTitleColor(Self.ink,for:.normal); key.setTitleColor(Self.softInk,for:.highlighted)
      key.setTitleColor(Self.softInk.withAlphaComponent(0.5),for:.disabled)
      key.titleLabel?.adjustsFontSizeToFitWidth = true; key.titleLabel?.minimumScaleFactor = 0.7
      key.titleLabel?.numberOfLines = 2; key.titleLabel?.textAlignment = .center
      key.accessibilityIdentifier = id
    }
    restoreKey.addAction(UIAction { [weak self] _ in self?.restorePurchase() },for:.touchUpInside)
    manageKey.addAction(UIAction { [weak self] _ in self?.manageSubscription() },for:.touchUpInside)
    termsKey.addAction(UIAction { _ in UIApplication.shared.open(URL(string:"https://controller.plus/terms")!) },for:.touchUpInside)
    privacyKey.addAction(UIAction { _ in UIApplication.shared.open(URL(string:"https://controller.plus/privacy")!) },for:.touchUpInside)

    for scroll in [leftScroll,rightScroll] {
      scroll.alwaysBounceVertical = false; scroll.showsHorizontalScrollIndicator = false
      scroll.contentInsetAdjustmentBehavior = .never; scroll.indicatorStyle = .black; addSubview(scroll)
    }
    addSubview(header)
    applyFonts(); showFinish(animated:false); refresh()
    registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _: UITraitCollection) in self.applyFonts(); self.setNeedsLayout() }
    // An open page follows the store: a refund or expiry takes Pro away, an Ask to Buy approval
    // or a restore elsewhere brings it, without closing and reopening the page.
    NotificationCenter.default.addObserver(self, selector: #selector(entitlementChanged), name: Purchases.changed, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(motionChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc private func entitlementChanged() {
    let arrived = !shownActive && Purchases.shared.entitled && !busy
    // A pending or failed notice is stale once Pro arrives.
    if arrived { statusText = nil }
    refresh()
    // Pro that arrives while the page is open, from outside its own keys (an approval), gets
    // the same thanks as a purchase made here; the keys' own work celebrates when it finishes.
    if arrived { celebrate() }
  }
  @objc private func motionChanged() { showcase.animation = !reduceMotion }

  // MARK: Type

  /// Rounded system type that follows Dynamic Type, within limits the layout can hold.
  private func font(_ size: CGFloat, _ weight: UIFont.Weight, cap: CGFloat = 1.35) -> UIFont {
    UIFontMetrics(forTextStyle:.body).scaledFont(for:Theme.rounded(size,weight),maximumPointSize:size*cap,compatibleWith:traitCollection)
  }
  private func applyFonts() {
    let compact = bounds.height > 0 && bounds.height < 430
    wordmark.font = font(compact ? 21 : 24,.heavy,cap:1.15); badge.font = font(13,.heavy,cap:1.15)
    finishName.font = font(16,.semibold,cap:1.2)
    lead.font = font(compact ? 15 : 16,.medium); status.font = font(15,.semibold)
    terms.font = font(14,.regular); activeTitle.font = font(20,.bold); activeBody.font = font(15,.regular)
    cta.title.font = font(19,.heavy,cap:1.25); cta.title.textColor = .hex("#14110a")
    for key in [restoreKey,manageKey,termsKey,privacyKey] { key.titleLabel?.font = font(15,.semibold,cap:1.25) }
    for card in planCards { card.applyFonts(name:font(17,.semibold),price:font(17,.bold)) }
    benefits.attributedText = benefitText()
  }
  private func benefitText() -> NSAttributedString {
    let pairs = [
      (tr("YOUR CONTROLLER, YOUR LOOK"), tr("Animated finishes, Button sparks, sound packs and custom controller and LCD colours.")),
      (tr("MORE WAYS TO PLAY"), tr("Streamer controls, macros, saved decks and per-game profiles.")),
      (tr("THE PRO NETWORK"), tr("Direct play comes first. When it cannot connect, Pro can use the Pro relay network.")),
      (tr("SUPPORT CONTROLLER+"), tr("Pro helps keep the base controller free. All controller modes and SDK games stay free.")),
    ]
    let text = NSMutableAttributedString(), heading = font(13,.heavy), body = font(15,.regular)
    let gap = NSMutableParagraphStyle(); gap.paragraphSpacing = 12; gap.lineSpacing = 2
    let tight = NSMutableParagraphStyle(); tight.paragraphSpacing = 3
    for (i,(title,line)) in pairs.enumerated() {
      text.append(NSAttributedString(string:title+"\n",attributes:[.font:heading,.foregroundColor:Self.softInk,.kern:0.6,.paragraphStyle:tight]))
      text.append(NSAttributedString(string:line+(i == pairs.count-1 ? "" : "\n"),attributes:[.font:body,.foregroundColor:Self.ink,.paragraphStyle:gap]))
    }
    return text
  }

  // MARK: Layout

  override func layoutSubviews() {
    super.layoutSubviews()
    arrange(safe:safeAreaInsets)
  }
  private var wasCompact: Bool?
  /// Places every part for this size inside `safe`. Short landscape gives the controller the
  /// leading 43% and the plans the rest; upright screens stack the controller, plans, terms and
  /// Get Pro. Get Pro always follows the chosen plan's price and terms in the same scroll view,
  /// so nobody sees it before what they pay; where that does not fit, the column scrolls to it.
  func arrange(safe: UIEdgeInsets) {
    let compact = bounds.height < 430
    if wasCompact != compact { wasCompact = compact; applyFonts() }
    let rtl = L10n.isRightToLeft
    let side = max(16,max(safe.left,safe.right)+(max(safe.left,safe.right) > 0 ? 4 : 0))
    let top = max(10,safe.top+(safe.top > 0 ? 2 : 0)), bottom = max(10,safe.bottom)
    let wide = bounds.width > bounds.height*1.15
    let maxWidth: CGFloat = wide ? 1040 : 560
    let usable = min(bounds.width-side*2,maxWidth), x0 = (bounds.width-usable)/2
    // Header: the wordmark and badge on the leading side, Close on the trailing side.
    let headerHeight: CGFloat = 52
    header.frame = CGRect(x:x0,y:top,width:usable,height:headerHeight)
    let mark = wordmark.sizeThatFits(CGSize(width:usable-120,height:headerHeight))
    let badgeSize = CGSize(width:badge.sizeThatFits(.zero).width+14,height:max(24,badge.font.lineHeight+6))
    var parts = [CGRect(x:0,y:(headerHeight-mark.height)/2,width:min(mark.width,usable-120),height:mark.height),
                 CGRect(x:min(mark.width,usable-120)+10,y:(headerHeight-badgeSize.height)/2,width:badgeSize.width,height:badgeSize.height),
                 CGRect(x:usable-48,y:(headerHeight-48)/2,width:48,height:48)]
    if rtl { parts = parts.map { mirror($0,usable) } }
    wordmark.frame = parts[0]; badge.frame = parts[1]; closeKey.frame = parts[2]; closeKey.layer.cornerRadius = 24
    let bodyTop = header.frame.maxY+(wide ? 6 : 8), bodyBottom = bounds.height-bottom
    let available = bodyBottom-bodyTop
    let active = shownActive
    if wide {
      let gap: CGFloat = usable > 900 ? 32 : 20
      var leftWidth = floor((usable-gap)*0.43), rightWidth = usable-gap-leftWidth
      // Tall tablets keep the plans a comfortable reading width.
      if rightWidth > 520 { rightWidth = 520; leftWidth = usable-gap-rightWidth }
      var left = CGRect(x:x0,y:bodyTop,width:leftWidth,height:available)
      var right = CGRect(x:x0+leftWidth+gap,y:bodyTop,width:rightWidth,height:available)
      if rtl { left = mirror(left,bounds.width); right = mirror(right,bounds.width) }
      // Leading column: the controller and benefits scroll, the account links stay at its foot.
      let links: CGFloat = 46, short = bounds.height < 340
      // Trailing column: plans, the chosen plan's terms and then Get Pro, one scroll view that
      // is only as tall as they are. With room to spare the account links sit under it too.
      let keyHeight: CGFloat = bounds.height < 400 ? 52 : 58
      let rowHeight: CGFloat = short ? 46 : bounds.height < 400 ? 50 : bounds.height > 700 ? 64 : 58
      let planBottom = placePlans(in:rightScroll,y:0,width:right.width,rowHeight:rowHeight,active:active)
      adopt(cta,in:rightScroll); cta.frame = CGRect(x:0,y:planBottom+16,width:right.width,height:keyHeight)
      // A key that fits never leaves a few points of padding to scroll; one that does not keeps
      // room for its shadow at the end.
      let fits = cta.frame.maxY <= right.height
      let content = fits ? min(cta.frame.maxY+6,right.height) : cta.frame.maxY+10
      let linksRight = cta.frame.maxY+6+links <= right.height
      rightScroll.frame = CGRect(x:right.minX,y:right.minY,width:right.width,height:min(right.height,content))
      rightScroll.contentSize = CGSize(width:right.width,height:content)
      // Leading column: the controller and benefits scroll; the account links stay at its foot
      // unless they found room under Get Pro.
      leftScroll.isHidden = false
      leftScroll.frame = CGRect(x:left.minX,y:left.minY,width:left.width,height:left.height-(linksRight ? 0 : links+4))
      // The controller takes what the benefit line leaves, so both show without scrolling.
      let leadHeight = ceil(lead.sizeThatFits(CGSize(width:left.width,height:.greatestFiniteMagnitude)).height)
      var y = placeHero(in:leftScroll,y:0,width:left.width,maxHeight:max(short ? 120 : 150,leftScroll.frame.height-leadHeight-14))
      y = place(lead,in:leftScroll,y:y+12,width:left.width)+14
      y = placeBenefits(in:leftScroll,y:y+wholeLines(below:y+Self.benefitsInset,width:left.width),width:left.width)
      leftScroll.contentSize = CGSize(width:left.width,height:y+8)
      placeLinks(in:self,frame:linksRight ? CGRect(x:right.minX,y:rightScroll.frame.maxY,width:right.width,height:links)
                                          : CGRect(x:left.minX,y:left.maxY-links,width:left.width,height:links))
    } else {
      leftScroll.isHidden = true
      rightScroll.frame = CGRect(x:0,y:bodyTop,width:bounds.width,height:bodyBottom-bodyTop+bottom)
      let width = usable, inset = x0
      var y: CGFloat = 4
      let heroLimit = max(150,available*(bounds.height < 700 ? 0.30 : 0.34))
      y = placeHero(in:rightScroll,y:y,width:width,maxHeight:heroLimit,x:inset)
      y = place(lead,in:rightScroll,y:y+12,width:width,x:inset)
      y = placePlans(in:rightScroll,y:y+14,width:width,rowHeight:56,active:active,x:inset)
      // Get Pro follows the terms; on short screens the page scrolls to it.
      adopt(cta,in:rightScroll); cta.frame = CGRect(x:inset,y:y+12,width:width,height:58); y = cta.frame.maxY
      placeLinks(in:rightScroll,frame:CGRect(x:inset,y:y+6,width:width,height:46)); y += 52
      y = placeBenefits(in:rightScroll,y:y+14,width:width,x:inset)
      rightScroll.contentSize = CGSize(width:bounds.width,height:y+bottom+12)
      if rtl { for v in rightScroll.subviews where !(v is UIImageView) { v.frame = mirror(v.frame,bounds.width) } }
    }
    if wide && rtl {
      for v in leftScroll.subviews where !(v is UIImageView) { v.frame = mirror(v.frame,leftScroll.frame.width) }
      for v in rightScroll.subviews where !(v is UIImageView) { v.frame = mirror(v.frame,rightScroll.frame.width) }
    }
    // After a rotation or a shorter page, a scroller never rests past its new end.
    for scroll in [leftScroll,rightScroll] where !scroll.isTracking && !scroll.isDecelerating {
      let end = max(0,scroll.contentSize.height-scroll.bounds.height)
      if scroll.contentOffset.x != 0 || scroll.contentOffset.y > end { scroll.contentOffset = CGPoint(x:0,y:min(scroll.contentOffset.y,end)) }
    }
  }
  private func mirror(_ r: CGRect, _ width: CGFloat) -> CGRect { CGRect(x:width-r.maxX,y:r.minY,width:r.width,height:r.height) }
  private func adopt(_ view: UIView, in parent: UIView) { if view.superview !== parent { parent.addSubview(view) } }
  @discardableResult private func place(_ label: UILabel, in parent: UIView, y: CGFloat, width: CGFloat, x: CGFloat = 0) -> CGFloat {
    adopt(label,in:parent)
    guard !label.isHidden, (label.attributedText?.length ?? 0) > 0 else { label.frame = CGRect(x:x,y:y,width:width,height:0); return y }
    let h = ceil(label.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude)).height)
    label.frame = CGRect(x:x,y:y,width:width,height:h); return label.frame.maxY
  }
  /// The graphite well: the live controller, and under it the finish's name between previous
  /// and next keys (or "Mix and match" for the user's own look).
  private func placeHero(in parent: UIView, y: CGFloat, width: CGFloat, maxHeight: CGFloat, x: CGFloat = 0) -> CGFloat {
    adopt(well,in:parent)
    let caption: CGFloat = 46, pad: CGFloat = 12
    let padHeight = max(70,min((width-pad*2)/2.05,maxHeight-caption-pad))
    let padWidth = min(width-pad*2,padHeight*2.05)
    well.frame = CGRect(x:x,y:y,width:width,height:padHeight+caption+pad)
    showcase.frame = CGRect(x:(width-padWidth)/2,y:pad,width:padWidth,height:padHeight)
    let row = CGRect(x:0,y:pad+padHeight,width:width,height:caption)
    let mixing = previewLook != nil
    previousFinish.isHidden = mixing; nextFinish.isHidden = mixing
    previousFinish.frame = CGRect(x:10,y:row.minY+3,width:36,height:36)
    nextFinish.frame = CGRect(x:width-46,y:row.minY+3,width:36,height:36)
    if L10n.isRightToLeft { swap(&previousFinish.frame,&nextFinish.frame) }
    finishName.frame = CGRect(x:54,y:row.minY,width:width-108,height:42)
    let s: CGFloat = 7, inset: CGFloat = 9
    for (screw,(px,py)) in zip(screws,[(inset,inset),(width-inset-s,inset),(inset,well.frame.height-inset-s),(width-inset-s,well.frame.height-inset-s)]) {
      screw.frame = CGRect(x:px,y:py,width:s,height:s)
      let path = UIBezierPath(ovalIn:CGRect(x:0,y:0,width:s,height:s))
      path.move(to:CGPoint(x:1.6,y:s/2)); path.addLine(to:CGPoint(x:s-1.6,y:s/2))
      screw.path = path.cgPath
    }
    return well.frame.maxY
  }
  /// The three plans (or the thank-you when Pro is active), any store message, and the chosen
  /// plan's renewal or one-payment terms.
  private func placePlans(in parent: UIView, y start: CGFloat, width: CGFloat, rowHeight: CGFloat, active: Bool, x: CGFloat = 0) -> CGFloat {
    var y = start
    adopt(plansBox,in:parent); plansBox.isHidden = active
    for v in [activeTitle,activeBody] { v.isHidden = !active }
    if active {
      plansBox.frame = CGRect(x:x,y:y,width:width,height:0)
      y = place(activeTitle,in:parent,y:y+2,width:width,x:x)
      y = place(activeBody,in:parent,y:y+6,width:width,x:x)
    } else {
      var rowY: CGFloat = 0
      for (i,card) in planCards.enumerated() {
        let h = max(rowHeight,card.height(for:width))
        card.frame = CGRect(x:0,y:rowY,width:width,height:h); rowY += h
        if i < separators.count {
          let scale = window?.screen.scale ?? 2
          separators[i].frame = CGRect(x:0,y:rowY-1/scale,width:width,height:1/scale)
        }
      }
      plansBox.frame = CGRect(x:x,y:y,width:width,height:rowY); y = plansBox.frame.maxY
    }
    status.isHidden = statusText == nil; status.text = statusText
    if statusText != nil { y = place(status,in:parent,y:y+10,width:width,x:x) } else { adopt(status,in:parent); status.frame = .zero }
    terms.isHidden = active || (terms.text ?? "").isEmpty
    if !terms.isHidden { y = place(terms,in:parent,y:y+10,width:width,x:x) } else { adopt(terms,in:parent); terms.frame = .zero }
    return y
  }
  private static let benefitsInset: CGFloat = 14
  private func placeBenefits(in parent: UIView, y: CGFloat, width: CGFloat, x: CGFloat = 0) -> CGFloat {
    adopt(benefitsRule,in:parent)
    benefitsRule.frame = CGRect(x:x,y:y,width:width,height:1)
    return place(benefits,in:parent,y:y+Self.benefitsInset,width:width,x:x)
  }
  /// How far down the benefits move so the leading column ends between two of their lines, never
  /// through one. Scrolling shows the rest. With no room for a line they move a little further:
  /// Urdu letters rise above their own line.
  private func wholeLines(below start: CGFloat, width: CGFloat) -> CGFloat {
    let room = leftScroll.frame.height-start, open = CGRect(x:0,y:0,width:width,height:.greatestFiniteMagnitude)
    guard room > 0, benefits.textRect(forBounds:open,limitedToNumberOfLines:0).height > room else { return 0 }
    var whole: CGFloat = 0, lines = 1
    while true {
      let height = benefits.textRect(forBounds:open,limitedToNumberOfLines:lines).height
      if height > room || height <= whole { break }
      whole = height; lines += 1
    }
    return whole == 0 ? room+10 : room-whole
  }
  /// Restore (or Manage for a running subscription), Terms and Privacy as plain printed keys.
  private func placeLinks(in parent: UIView, frame: CGRect) {
    let keys = [restoreKey.isHidden ? manageKey : restoreKey,termsKey,privacyKey]
    for key in [restoreKey,manageKey,termsKey,privacyKey] { adopt(key,in:parent) }
    let width = max(44,(frame.width-16)/3)
    for (i,key) in keys.enumerated() { key.frame = CGRect(x:frame.minX+CGFloat(i)*(width+8),y:frame.minY,width:width,height:frame.height) }
    if L10n.isRightToLeft && parent === self {
      let a = keys.first!.frame, c = keys.last!.frame; keys.first!.frame = c; keys.last!.frame = a
    }
  }

  // MARK: Finishes

  private func stepFinish(_ step: Int) {
    guard previewLook == nil, !finishes.isEmpty else { return }
    Theme.tap(); finishIndex = (finishIndex+step+finishes.count) % finishes.count
    showFinish(animated:true)
    UIAccessibility.post(notification:.announcement,argument:finishName.text)
  }
  private func showFinish(animated: Bool) {
    let apply: () -> Void
    if let look = previewLook {
      apply = { [self] in showcase.look = look; showcase.connectionText = tr("MY LOOK"); finishName.text = tr("Mix and match") }
    } else {
      guard !finishes.isEmpty else { return }
      let finish = finishes[finishIndex % finishes.count]
      apply = { [self] in showcase.skinName = finish.id; showcase.connectionText = tr("EVERY FINISH"); finishName.text = tr(finish.name) }
    }
    if animated && !reduceMotion { UIView.transition(with:well,duration:0.3,options:.transitionCrossDissolve,animations:apply) }
    else { apply() }
    well.accessibilityLabel = finishName.text
  }

  // MARK: Store

  /// A plan's price with its period: "$1.99 / month", "$14.99 / year" or "$39.99".
  private func priceText(_ id: String) -> String? {
    guard let product = Purchases.shared.products[id] else {
      // Captures only (the simulator has no store prices).
      guard Self.capturePrice != nil else { return nil }
      return [Purchases.monthlyID: tr("{0} / month", "$1.99"), Purchases.annualID: tr("{0} / year", "$14.99"), Purchases.lifetimeID: "$39.99"][id]
    }
    guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
    // The store's own price, its period in the app's language.
    let price = product.displayPrice
    switch period.unit {
    case .day where period.value == 7, .week: return tr("{0} / week", price)
    case .day: return tr("{0} / day", price)
    case .month: return period.value == 1 ? tr("{0} / month", price) : tr("{0} / {1} months", price, period.value)
    case .year: return tr("{0} / year", price)
    @unknown default: return tr("{0} / period", price)
    }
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
  private func planName(_ id: String) -> String {
    [Purchases.monthlyID:tr("Monthly"),Purchases.annualID:tr("Yearly"),Purchases.lifetimeID:tr("Lifetime")][id] ?? ""
  }
  func refresh() {
    let purchases = Purchases.shared, active = purchases.entitled
    shownActive = active
    let subscribed = active && purchases.entitledProduct != Purchases.lifetimeID
    for card in planCards {
      card.set(name:planName(card.id),price:priceText(card.id))
      card.isSelected = card.id == selectedPlan; card.isHidden = active
    }
    // A lifetime owner has no subscription to manage; the restore key stays available.
    restoreKey.isHidden = subscribed; manageKey.isHidden = !subscribed
    let price = priceText(selectedPlan)
    // No price after the store answered: the key only asks the store again.
    let title = active ? tr("Pro is active") : storeUnavailable ? tr("Retry") : tr("Get Pro")
    cta.title.text = title; cta.accessibilityLabel = title
    cta.isEnabled = !active && !busy && !closing && (price != nil || storeUnavailable)
    // Pro that is active reads as a gold plate, not a faded key.
    if active { cta.alpha = 1 }
    activeTitle.text = tr("Pro is active")
    activeBody.text = tr("Thank you for supporting Controller+!")+"\n"+(subscribed ? tr("Manage or cancel your plan with MANAGE.") : tr("Your lifetime purchase is active on this Apple Account."))
    if active {
      terms.text = nil
    } else if let price {
      terms.attributedText = termsText(selectedPlan == Purchases.lifetimeID
        ? (tr("One payment"),tr("Pro is yours for life on this Apple Account, on every iPhone and iPad."))
        : (tr("Subscription"),tr("Renews automatically at {0} until you cancel. Cancel in Settings > your name > Subscriptions at least a day before renewal.", price)))
      if statusText == tr("Loading prices from the App Store…") || statusText == tr("App Store prices are unavailable. Close this page and try again.") { statusText = nil }
    } else {
      terms.text = nil
      statusText = storeUnavailable ? tr("App Store prices are unavailable. Close this page and try again.") : tr("Loading prices from the App Store…")
      if !requestedStore { loadPrices() }
    }
    if active, statusText == tr("Loading prices from the App Store…") { statusText = nil }
    updateSummary()
    setNeedsLayout()
  }
  /// The line under the controller. Pro already active keeps the plain description (the thanks
  /// sits where the plans were); a held mix says what Get Pro and Close each do with it;
  /// otherwise the page says the controller is free and what Pro adds.
  private func updateSummary() {
    if Purchases.shared.entitled { lead.text = tr("Every finish and effect, the Pro network, and support for Controller+.") }
    else if previewLook != nil { lead.text = tr("Get Pro to keep this look. Closing brings back your previous look.") }
    else { lead.text = tr("Play for free. Pro adds custom looks, sounds and effects.") }
  }
  private func termsText(_ parts: (String, String)) -> NSAttributedString {
    let text = NSMutableAttributedString(string:parts.0+". ",attributes:[.font:font(14,.bold),.foregroundColor:Self.ink])
    text.append(NSAttributedString(string:parts.1,attributes:[.font:font(14,.regular),.foregroundColor:Self.softInk]))
    return text
  }
  /// Asks the store for prices once at a time. Whether the chosen plan then has one is read
  /// from the products themselves, so one missing plan never hides the others or loads forever.
  private func loadPrices() {
    guard !loadingPrices else { return }
    requestedStore = true; loadingPrices = true
    Task { [weak self] in
      try? await Purchases.shared.load()
      guard let self else { return }
      self.loadingPrices = false; self.refresh()
    }
  }
  private func manageSubscription() {
    guard let scene = window?.windowScene else { return }
    Task { try? await AppStore.showManageSubscriptions(in:scene) }
  }
  private func buy() {
    guard !busy, !closing, cta.isEnabled, !Purchases.shared.entitled else { return }
    // The plan the user sees chosen now is the one bought, whatever happens to the page later.
    let plan = selectedPlan
    guard Purchases.shared.products[plan] != nil else {
      // No store product. Without a price the key is Retry and only asks the store again; a
      // capture's made-up price never buys anything.
      if priceText(plan) == nil { statusText = nil; loadPrices(); refresh() }
      return
    }
    busy = true; statusText = tr("Opening the App Store"); refresh()
    Analytics.shared.track("paywall_cta")
    Task { [weak self] in
      var outcome: Purchases.Outcome
      do { outcome = try await Purchases.shared.purchase(plan) }
      catch StoreKitError.userCancelled { outcome = .cancelled }
      catch { outcome = .failed }
      guard let self else { return }
      self.busy = false
      switch outcome {
      case .active, .cancelled: self.statusText = nil
      case .pending: self.statusText = tr("Purchase pending.")
      case .failed: self.statusText = tr("The purchase could not be completed. Try again later.")
      }
      self.refresh(); if outcome == .active { self.celebrate() }
    }
  }
  private func restorePurchase() {
    guard !busy else { return }; busy = true; restoreKey.isEnabled = false
    statusText = tr("CHECKING PURCHASES"); refresh()
    Task { [weak self] in
      do { try await Purchases.shared.restore() } catch {
        guard let self else { return }
        self.busy = false; self.restoreKey.isEnabled = true
        self.statusText = tr("Could not check purchases. Try Restore again."); self.refresh()
        return
      }
      guard let self else { return }; self.busy = false; self.restoreKey.isEnabled = true
      self.statusText = Purchases.shared.entitled ? tr("Purchase restored. Pro is active.") : tr("No Pro purchase found")
      self.refresh()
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
    emitter.emitterCells = ["#e8a417", "#ffd35a", "#d33a3a", "#2458c4", "#2e9a52", "#22211d"].map { hex in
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
    UIView.animate(withDuration:reduceMotion ? 0 : 0.25) { self.alpha = 1 }
    UIAccessibility.post(notification:.screenChanged,argument:wordmark)
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    // Say once that there is more to read below.
    if window != nil { DispatchQueue.main.async { [weak self] in self?.leftScroll.flashScrollIndicators(); self?.rightScroll.flashScrollIndicators() } }
  }
  /// The VoiceOver two-finger scrub (the system back gesture) closes the page like Close.
  override func accessibilityPerformEscape() -> Bool { dismissPage(); return true }
  @objc func dismissPage() {
    guard !closing else { return }; closing = true
    UIView.animate(withDuration:0.2,animations:{ self.alpha = 0 }) { _ in self.removeFromSuperview(); self.onClose?() }
  }
}

/// One full-width plan row: a radio, the plan's name and its full price with period. A tap
/// anywhere on the row chooses it.
final class PlanCard: UIControl {
  let id: String
  let nameLabel = UILabel(), priceLabel = UILabel()
  private let radio = CAShapeLayer(), tick = CAShapeLayer()
  private(set) var price: String?
  init(id: String) {
    self.id = id; super.init(frame:.zero)
    for label in [nameLabel,priceLabel] {
      label.textColor = ProView.ink; label.isUserInteractionEnabled = false; addSubview(label)
    }
    nameLabel.textAlignment = L10n.textStart; nameLabel.numberOfLines = 2; nameLabel.adjustsFontSizeToFitWidth = true; nameLabel.minimumScaleFactor = 0.8
    priceLabel.numberOfLines = 2; priceLabel.textAlignment = .right
    radio.lineWidth = 2; tick.lineWidth = 2.6; tick.fillColor = UIColor.clear.cgColor
    tick.strokeColor = UIColor.hex("#22180a").cgColor; tick.lineCap = .round; tick.lineJoin = .round
    layer.addSublayer(radio); layer.addSublayer(tick)
    isAccessibilityElement = true; accessibilityIdentifier = "pro-plan-"+id
    updateLook()
  }
  required init?(coder: NSCoder) { fatalError() }
  func applyFonts(name: UIFont, price: UIFont) { nameLabel.font = name; priceLabel.font = price; setNeedsLayout() }
  func set(name: String, price: String?) {
    self.price = price
    nameLabel.text = name; priceLabel.text = price ?? "…"
    accessibilityLabel = name+", "+(price ?? tr("Loading prices from the App Store…"))
    setNeedsLayout()
  }
  private var leading: CGFloat { 54 }
  /// Name and price share a line when they fit; otherwise the price goes under the name.
  private func stacked(_ width: CGFloat) -> Bool {
    let room = width-leading-16
    return nameLabel.intrinsicContentSize.width+priceLabel.intrinsicContentSize.width+14 > room
  }
  func height(for width: CGFloat) -> CGFloat {
    guard stacked(width) else { return 0 }
    let room = width-leading-16
    let name = nameLabel.sizeThatFits(CGSize(width:room,height:.greatestFiniteMagnitude)).height
    let price = priceLabel.sizeThatFits(CGSize(width:room,height:.greatestFiniteMagnitude)).height
    return ceil(name+price+22)
  }
  override var isSelected: Bool { didSet { updateLook() } }
  override var isHighlighted: Bool { didSet { updateLook() } }
  private func updateLook() {
    backgroundColor = isSelected ? .hex("#fcedc2") : isHighlighted ? .hex("#f1eee4") : .clear
    radio.fillColor = (isSelected ? ProView.amber : UIColor.hex("#fbfaf6")).cgColor
    radio.strokeColor = (isSelected ? UIColor.hex("#9a6b05") : UIColor.hex("#8a8474")).cgColor
    tick.isHidden = !isSelected
    if isSelected { accessibilityTraits = [.button,.selected] } else { accessibilityTraits = .button }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let rtl = L10n.isRightToLeft
    func flip(_ r: CGRect) -> CGRect { rtl ? CGRect(x:bounds.width-r.maxX,y:r.minY,width:r.width,height:r.height) : r }
    let d: CGFloat = 26, circle = flip(CGRect(x:16,y:(bounds.height-d)/2,width:d,height:d))
    CATransaction.begin(); CATransaction.setDisableActions(true)
    radio.frame = circle; radio.path = UIBezierPath(ovalIn:CGRect(x:1,y:1,width:d-2,height:d-2)).cgPath
    tick.frame = circle
    let path = UIBezierPath(); path.move(to:CGPoint(x:7.5,y:13.5)); path.addLine(to:CGPoint(x:11.5,y:17.5)); path.addLine(to:CGPoint(x:18.5,y:9))
    tick.path = path.cgPath
    CATransaction.commit()
    let room = bounds.width-leading-16
    priceLabel.textAlignment = rtl ? .left : .right
    if stacked(bounds.width) {
      let name = ceil(nameLabel.sizeThatFits(CGSize(width:room,height:.greatestFiniteMagnitude)).height)
      let price = ceil(priceLabel.sizeThatFits(CGSize(width:room,height:.greatestFiniteMagnitude)).height)
      let y = (bounds.height-name-price-2)/2
      nameLabel.frame = flip(CGRect(x:leading,y:y,width:room,height:name))
      priceLabel.textAlignment = L10n.textStart
      priceLabel.frame = flip(CGRect(x:leading,y:y+name+2,width:room,height:price))
    } else {
      let priceWidth = ceil(priceLabel.intrinsicContentSize.width)
      priceLabel.frame = flip(CGRect(x:bounds.width-16-priceWidth,y:0,width:priceWidth,height:bounds.height))
      nameLabel.frame = flip(CGRect(x:leading,y:0,width:room-priceWidth-14,height:bounds.height))
    }
  }
}
