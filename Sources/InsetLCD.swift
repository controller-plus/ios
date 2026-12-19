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
    set { guard editor.text != newValue else { return }; editor.text = newValue; editor.contentOffset = .zero; setNeedsLayout() }
  }
  var textSize: CGFloat = 12 { didSet { updateStyle() } }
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
    glass.frame = bounds.insetBy(dx: 7,dy: 7)
    let pad: CGFloat = 9, head: CGFloat = heading.isEmpty && code == nil ? 0 : 18
    let badgeWidth = code.map { ceil(($0 as NSString).size(withAttributes:[.font:Theme.pixel(9,bold:true)]).width)+8 } ?? 0
    codeLabel.isHidden = code == nil
    codeLabel.frame = CGRect(x:pad,y:8,width:badgeWidth,height:14)
    let titleX = pad+(code == nil ? 0 : badgeWidth+7)
    headingLabel.frame = CGRect(x:titleX,y:6,width:glass.bounds.width-titleX-pad,height:head)
    positionLabel.isHidden = !showsPosition
    positionLabel.frame = CGRect(x:pad,y:glass.bounds.height-16,width:glass.bounds.width-pad*2,height:12)
    editor.frame = CGRect(x:pad,y:6+head,width:max(1,glass.bounds.width-pad*2),height:max(1,glass.bounds.height-12-head-(showsPosition ? 16 : 0)))
    if fitsText {
      var size = textSize
      while size > 8 {
        editor.font = Theme.pixel(size)
        let box = (text as NSString).boundingRect(with:CGSize(width:editor.bounds.width,height:.greatestFiniteMagnitude),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:Theme.pixel(size)],context:nil)
        if box.height <= editor.bounds.height { break }; size -= 0.5
      }
      editor.font = Theme.pixel(size)
    }
    editor.setNeedsLayout(); editor.layoutIfNeeded()
    editor.layoutManager.ensureLayout(for:editor.textContainer)
    editor.contentSize = CGSize(width:editor.bounds.width,height:ceil(editor.sizeThatFits(CGSize(width:editor.bounds.width,height:.greatestFiniteMagnitude)).height))
    let path = UIBezierPath()
    for y in stride(from:CGFloat(0),to:glass.bounds.height,by:3) {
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
