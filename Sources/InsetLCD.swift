import UIKit

/// A recessed, pixel-type LCD. Its document moves only when a hardware key is pressed.
final class InsetLCD: UIView {
  let editor = LCDDocument()
  private let headingLabel = UILabel(), codeLabel = UILabel(), positionLabel = UILabel(), glass = UIView()
  private let scanlines = CAShapeLayer(), rim = CAGradientLayer()
  var heading = "" { didSet { headingLabel.text = heading.shownUppercased; setNeedsLayout() } }
  var code: String? { didSet { codeLabel.text = code; setNeedsLayout() } }
  var text: String {
    get { editor.text ?? "" }
    set { show(newValue) }
  }
  private var shownParts: [String] = []
  /// The app's own words, then English as written (a support log, report diagnostics): only the
  /// app's words take the language's letter forms, so a Turkish page dots its i and the log does not.
  func show(_ own: String, english: String = "") { show([(own, true), (english, false)]) }
  func show(_ parts: [(text: String, own: Bool)]) {
    let whole = parts.map(\.text).joined(), kinds = parts.map { ($0.own ? "+" : "-") + String($0.text.utf16.count) }
    guard editor.text != whole || shownParts != kinds else { return }
    shownParts = kinds
    editor.attributedText = L10n.pixelPage(parts, attributes: [.font: Theme.pixel(textSize), .foregroundColor: style.ink])
    if L10n.dotsSmallI { editor.typingAttributes[L10n.languageKey] = L10n.tag }
    editor.contentOffset = .zero; setNeedsLayout()
  }
  var textSize: CGFloat = 12 { didSet { updateStyle() } }
  /// Drawn larger on a bigger screen (the scanner on a tablet): its rim, glass, margins, small type
  /// and scan lines grow by this factor with its frame. The owner scales `textSize` to match. 1 on phones.
  var scale: CGFloat = 1 { didSet { guard oldValue != scale else { return }; applyScale(); updateStyle() } }
  var fitsText = false
  var showsPosition = false { didSet { setNeedsLayout() } }
  var style = LCDScreen.Style(back: .hex("#a9b88d"), ink: .hex("#1f3020"), glow: false) { didSet { updateStyle() } }
  var onPosition: ((Bool, Bool) -> Void)?
  override init(frame: CGRect) {
    super.init(frame: frame)
    layer.cornerRadius = 17
    layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.35
    layer.shadowRadius = 4; layer.shadowOffset = CGSize(width: 0, height: 3)
    rim.colors = [UIColor.hex("#68636a").cgColor, UIColor.hex("#27242d").cgColor, UIColor.hex("#77716f").cgColor]
    rim.locations = [0,0.7,1]; rim.cornerRadius = 17; layer.addSublayer(rim)
    glass.layer.cornerRadius = 9; glass.clipsToBounds = true; addSubview(glass)
    editor.backgroundColor = .clear; editor.isEditable = false; editor.isSelectable = false
    editor.textContainerInset = .zero; editor.textContainer.lineFragmentPadding = 0
    editor.showsVerticalScrollIndicator = false; editor.showsHorizontalScrollIndicator = false; editor.panGestureRecognizer.isEnabled = false
    editor.contentInsetAdjustmentBehavior = .never
    editor.inputView = UIView(frame: .zero)
    editor.autocorrectionType = .no; editor.spellCheckingType = .no
    editor.smartQuotesType = .no; editor.smartDashesType = .no
    editor.inputAssistantItem.leadingBarButtonGroups = []; editor.inputAssistantItem.trailingBarButtonGroups = []
    headingLabel.font = Theme.pixel(10,bold: true)
    headingLabel.adjustsFontSizeToFitWidth = true; headingLabel.minimumScaleFactor = 0.7
    // The heading starts where its text does.
    headingLabel.textAlignment = L10n.textStart
    codeLabel.font = Theme.pixel(9,bold:true); codeLabel.textAlignment = .center
    codeLabel.layer.cornerRadius = 2; codeLabel.clipsToBounds = true
    codeLabel.isAccessibilityElement = false
    positionLabel.font = Theme.pixel(8); positionLabel.textAlignment = .right
    for v in [headingLabel, codeLabel, editor, positionLabel] { glass.addSubview(v) }
    scanlines.strokeColor = UIColor.black.withAlphaComponent(0.06).cgColor
    scanlines.lineWidth = 1; glass.layer.addSublayer(scanlines)
    updateStyle()
  }
  required init?(coder: NSCoder) { fatalError() }
  private func applyScale() {
    let s = scale
    layer.cornerRadius = 17 * s; rim.cornerRadius = 17 * s
    layer.shadowRadius = 4 * s; layer.shadowOffset = CGSize(width: 0, height: 3 * s)
    glass.layer.cornerRadius = 9 * s; scanlines.lineWidth = s
    headingLabel.font = Theme.pixel(10 * s, bold: true); codeLabel.font = Theme.pixel(9 * s, bold: true); positionLabel.font = Theme.pixel(8 * s)
    codeLabel.layer.cornerRadius = 2 * s
  }
  private func updateStyle() {
    glass.backgroundColor = style.back
    headingLabel.textColor = style.ink; positionLabel.textColor = style.ink.withAlphaComponent(0.7)
    codeLabel.backgroundColor = style.ink; codeLabel.textColor = style.back
    editor.textColor = style.ink; editor.tintColor = style.ink
    editor.font = Theme.pixel(textSize)
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin(); CATransaction.setDisableActions(true)
    rim.frame = bounds
    let s = scale
    glass.frame = bounds.insetBy(dx: 7 * s,dy: 7 * s)
    let pad: CGFloat = 9 * s, head: CGFloat = heading.isEmpty && code == nil ? 0 : 18 * s
    let badgeWidth = code.map { ceil(($0 as NSString).size(withAttributes:[.font:Theme.pixel(9 * s,bold:true)]).width)+8 * s } ?? 0
    codeLabel.isHidden = code == nil
    let rtl = L10n.isRightToLeft, titleX = pad+(code == nil ? 0 : badgeWidth+7 * s)
    codeLabel.frame = CGRect(x:rtl ? glass.bounds.width-pad-badgeWidth : pad,y:8 * s,width:badgeWidth,height:14 * s)
    headingLabel.frame = CGRect(x:rtl ? pad : titleX,y:6 * s,width:glass.bounds.width-titleX-pad,height:head)
    positionLabel.isHidden = !showsPosition
    positionLabel.frame = CGRect(x:pad,y:glass.bounds.height-16 * s,width:glass.bounds.width-pad*2,height:12 * s)
    editor.frame = CGRect(x:pad,y:6 * s+head,width:max(1,glass.bounds.width-pad*2),height:max(1,glass.bounds.height-12 * s-head-(showsPosition ? 16 * s : 0)))
    if fitsText {
      var size = textSize
      while size > 8 * s {
        editor.font = Theme.pixel(size)
        let box = (text as NSString).boundingRect(with:CGSize(width:editor.bounds.width,height:.greatestFiniteMagnitude),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:Theme.pixel(size)],context:nil)
        if box.height <= editor.bounds.height { break }; size -= 0.5 * s
      }
      editor.font = Theme.pixel(size)
    }
    editor.setNeedsLayout(); editor.layoutIfNeeded()
    editor.layoutManager.ensureLayout(for:editor.textContainer)
    editor.contentSize = CGSize(width:editor.bounds.width,height:ceil(editor.sizeThatFits(CGSize(width:editor.bounds.width,height:.greatestFiniteMagnitude)).height))
    let path = UIBezierPath()
    for y in stride(from:CGFloat(0),to:glass.bounds.height,by:3 * s) {
      path.move(to:CGPoint(x:0,y:y)); path.addLine(to:CGPoint(x:glass.bounds.width,y:y))
    }
    scanlines.frame = glass.bounds; scanlines.path = path.cgPath
    CATransaction.commit()
    updatePosition()
  }
  func move(_ direction: Int) {
    editor.layoutManager.ensureLayout(for:editor.textContainer)
    let last = max(0,editor.contentSize.height-editor.bounds.height)
    editor.setContentOffset(CGPoint(x:0,y:min(last,max(0,editor.contentOffset.y+CGFloat(direction)*max(24,editor.bounds.height*0.7)))),animated:false)
    updatePosition()
  }
  func updatePosition() {
    let visible = max(1,editor.bounds.height), total = max(visible,editor.contentSize.height)
    let offset = min(max(0,editor.contentOffset.y),total-visible)
    let count = max(1,Int(ceil(total/visible))), current = offset >= total-visible-0.5 ? count : min(count,Int(floor(offset/visible))+1)
    positionLabel.text = "\(current)/\(count)"
    onPosition?(offset > 0.5, offset < total-visible-0.5)
  }
}

/// No system editing menu or keyboard; the report supplies its own physical keys.
final class LCDDocument: UITextView {
  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
}

/// A status code is a small LCD key, including on controllers other than Remote.
final class LCDNoticeKey: UIControl {
  let display = InsetLCD()
  let readout = LCDNoticeView()
  override init(frame: CGRect) {
    super.init(frame:frame)
    display.isUserInteractionEnabled = false; display.textSize = 10; display.fitsText = true
    addSubview(display); addSubview(readout)
    isAccessibilityElement = false
    readout.onDetails = { [weak self] in self?.sendActions(for:.touchUpInside) }
  }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ issue: ConnectionIssue) {
    show(LCDNotice(issue))
  }
  func show(_ notice: LCDNotice?) { readout.notice = notice }
  override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.75 : 1 } }
  override func layoutSubviews() {
    super.layoutSubviews(); display.frame = bounds
    readout.frame = bounds.insetBy(dx:7,dy:7); readout.style = display.style
  }
}
