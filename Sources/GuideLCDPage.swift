import UIKit

/// A guide page is a controller panel, including its demo, document and navigation.
final class GuideLCDPage: UIView {
  let header = InsetLCD(), document = InsetLCD(), visual = UIView()
  private let shell = SupportShell()
  var tick: ((Double) -> Void)?
  var arrange: ((CGRect) -> Void)?
  var onPrevious: (() -> Void)?, onNext: (() -> Void)?, onClose: (() -> Void)?
  var hardwareOnly = false
  var actions: [KeyButton] = [] {
    didSet { oldValue.forEach { $0.removeFromSuperview() }; actions.forEach(addSubview); setNeedsLayout() }
  }
  private lazy var up = key("",symbol:"chevron.up",id:"guide-up") { [weak self] in self?.document.move(-1) }
  private lazy var down = key("",symbol:"chevron.down",id:"guide-down") { [weak self] in self?.document.move(1) }
  private lazy var previous = key(tr("BACK"),id:"guide-previous") { [weak self] in self?.onPrevious?() }
  private lazy var nextKey = key(tr("NEXT"),id:"guide-next") { [weak self] in self?.onNext?() }
  private lazy var close = key(tr("CLOSE"),id:"guide-close",style:.magenta) { [weak self] in self?.onClose?() }

  init(eyebrow: String, title: String, body: String) {
    super.init(frame:.zero)
    backgroundColor = .black
    header.heading = eyebrow; header.text = title; header.textSize = 13; header.fitsText = true
    header.editor.accessibilityIdentifier = "guide-heading"
    document.heading = tr("GUIDE"); document.text = body; document.textSize = 11; document.showsPosition = true
    document.editor.accessibilityIdentifier = "guide-text"; document.editor.accessibilityLabel = title
    document.onPosition = { [weak self] before, after in self?.up.isEnabled = before; self?.down.isEnabled = after }
    visual.accessibilityIdentifier = "guide-preview"; visual.accessibilityElementsHidden = true
    up.accessibilityLabel = tr("Scroll up"); down.accessibilityLabel = tr("Scroll down")
    close.accessibilityLabel = tr("Close the guide")
    for part in [shell,header,visual,document,up,down,previous,nextKey,close] { addSubview(part) }
  }
  required init?(coder: NSCoder) { fatalError() }
  func number(_ index: Int, of count: Int) {
    header.code = "\(index+1)/\(count)"; previous.isEnabled = index > 0
  }
  private func key(_ title: String, symbol: String? = nil, id: String, style: KeyButton.Style = .dark, action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(title,symbol:symbol,style:style) { KeySounds.shared.play(.small); action() }
    key.title.font = Theme.pixel(10,bold:true); key.accessibilityIdentifier = id
    return key
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    for part in [shell,header,document,up,down,previous,nextKey,close] { part.isHidden = hardwareOnly }
    if hardwareOnly { visual.frame = bounds; arrange?(visual.bounds); return }
    let l = GuidePanelLayout(size:bounds.size,safe:safeAreaInsets,actions:actions.count)
    shell.frame = l.shell; header.frame = l.header; visual.frame = l.preview; document.frame = l.document
    up.frame = l.up; down.frame = l.down
    for (key,rect) in zip([previous,nextKey,close],l.navigation) { key.frame = rect }
    for (key,rect) in zip(actions,l.actions) { key.frame = rect }
    header.layoutIfNeeded(); document.layoutIfNeeded(); arrange?(visual.bounds)
  }
}

struct GuidePanelLayout {
  let shell: CGRect, header: CGRect, preview: CGRect, document: CGRect, up: CGRect, down: CGRect
  let navigation: [CGRect], actions: [CGRect]
  init(size: CGSize, safe: UIEdgeInsets, actions count: Int) {
    let available = CGRect(x:max(12,safe.left),y:max(12,safe.top),
      width:size.width-max(12,safe.left)-max(12,safe.right),height:size.height-max(12,safe.top)-max(12,safe.bottom))
    let width = min(940,available.width), height = min(900,available.height)
    shell = CGRect(x:available.midX-width/2,y:available.midY-height/2,width:width,height:height)
    let inner = shell.insetBy(dx:width < 400 ? 22 : 28,dy:22), gap: CGFloat = 12, keyH: CGFloat = 44
    let wide = size.width > size.height
    let navWidth = (inner.width-16)/3
    navigation = (0..<3).map { CGRect(x:inner.minX+CGFloat($0)*(navWidth+8),y:inner.maxY-keyH,width:navWidth,height:keyH) }
    let columns = max(1,min(count,wide ? 4 : count == 4 ? 2 : 3)), rows = Int(ceil(Double(count)/Double(columns)))
    let actionsHeight = CGFloat(rows)*keyH+CGFloat(max(0,rows-1))*8
    let actionTop = navigation[0].minY-gap-actionsHeight
    let actionWidth = (inner.width-CGFloat(columns-1)*8)/CGFloat(columns)
    actions = (0..<count).map { CGRect(x:inner.minX+CGFloat($0%columns)*(actionWidth+8),y:actionTop+CGFloat($0/columns)*(keyH+8),width:actionWidth,height:keyH) }
    let bottom = count == 0 ? navigation[0].minY-gap : actionTop-gap
    if wide {
      let leftWidth = (inner.width-16)*0.5, rightX = inner.minX+leftWidth+16
      header = CGRect(x:inner.minX,y:inner.minY,width:leftWidth,height:min(76,bottom-inner.minY-56))
      preview = CGRect(x:inner.minX,y:header.maxY+gap,width:leftWidth,height:bottom-header.maxY-gap)
      document = CGRect(x:rightX,y:inner.minY,width:inner.maxX-rightX-56,height:bottom-inner.minY)
    } else {
      header = CGRect(x:inner.minX,y:inner.minY,width:inner.width,height:68)
      let bodyTop = header.maxY+gap, bodyHeight = bottom-bodyTop
      let previewHeight = min(250,max(100,bodyHeight*0.42))
      preview = CGRect(x:inner.minX,y:bodyTop,width:inner.width,height:previewHeight)
      document = CGRect(x:inner.minX,y:preview.maxY+gap,width:inner.width-56,height:bottom-preview.maxY-gap)
    }
    up = CGRect(x:document.maxX+12,y:document.midY-48,width:44,height:44)
    down = up.offsetBy(dx:0,dy:52)
  }
}
