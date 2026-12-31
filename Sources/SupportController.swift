import MessageUI
import UIKit
import UniformTypeIdentifiers

/// Help is another controller: a framed document LCD and a dock of physical keys.
@MainActor final class SupportController: UIViewController, @preconcurrency MFMailComposeViewControllerDelegate {
  enum Page { case details, report, contact, version, computer }
  /// The installed version as one line, without parentheses when the bundle has no build number.
  static func versionLine(_ version: String = AppVersion.current, build: String = AppVersion.build) -> String {
    let build = build.trimmingCharacters(in:.whitespacesAndNewlines)
    return build.isEmpty ? "Controller+ \(version)" : "Controller+ \(version) (\(build))"
  }
  let page: Page
  let report: ProblemReport
  var screenshot: UIImage?
  var onReport: (() -> Void)?
  /// SCAN QR on the page that shows the way to a computer.
  var onScan: (() -> Void)?
  private lazy var way = ComputerWay()
  var onRetryDirect: (() -> Void)?
  var notice: ConnectionIssue?
  var noticeTitle: String?
  /// Opened because a tap on the address found no mail app: the page says so over the address.
  var mailUnavailable = false
  private let shell = SupportShell(), header = InsetLCD(), document = InsetLCD(), picture = UIImageView()
  private var keys: [KeyButton] = [], includeScreenshot = false, editingReport = false
  private let keyboard = ReportKeyboard()
  private(set) lazy var pasteControl: UIPasteControl = {
    let configuration = UIPasteControl.Configuration()
    configuration.displayMode = .iconAndLabel; configuration.cornerStyle = .capsule
    configuration.baseBackgroundColor = .clear; configuration.baseForegroundColor = Theme.cream
    let control = UIPasteControl(configuration:configuration)
    control.target = self; control.accessibilityIdentifier = "report-paste"
    return control
  }()
  private lazy var up = key("", id:"support-up", symbol:"chevron.up") { [weak self] in self?.document.move(-1) }
  private lazy var down = key("", id:"support-down", symbol:"chevron.down") { [weak self] in self?.document.move(1) }
  init(page: Page, report: ProblemReport, screenshot: UIImage? = nil) {
    self.page = page; self.report = report; self.screenshot = screenshot
    super.init(nibName:nil,bundle:nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { Orientation.mask(for: traitCollection) }
  override var prefersStatusBarHidden: Bool { true }
  override var prefersHomeIndicatorAutoHidden: Bool { true }
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black; view.accessibilityIdentifier = "support-controller"
    if page == .report { pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers:[UTType.plainText.identifier]) }
    title = noticeTitle ?? (page == .details ? tr("Connection details") : page == .report ? tr("Report a problem") : page == .version ? tr("Version") : page == .computer ? tr("Play on your computer") : tr("Contact & desktop app"))
    header.heading = title ?? ""
    header.textSize = 10; header.fitsText = true
    header.text = page == .contact ? ProblemReport.recipient : page == .report ? tr("Edit, copy or email. Nothing sends itself.") : tr("Email {0}.", ProblemReport.recipient)
    if notice != nil { header.text = tr("Update this phone to connect.") }
    if mailUnavailable { header.heading = tr("Mail could not open") }
    // Before the first game most questions are about the code: where it is stands over the address.
    else if page == .contact, Newcomer.here { header.heading = tr("Scan QR code"); header.text = Newcomer.scan }
    if page == .version { header.heading = tr("Version"); header.text = Self.versionLine() }
    if page == .computer { header.heading = tr("PLAY ON YOUR COMPUTER"); header.text = tr("The game runs on your computer. Nothing to install there.") }
    header.accessibilityIdentifier = "support-header"
    document.showsPosition = true
    document.editor.accessibilityIdentifier = page == .report ? "report-body" : page == .details ? "connection-log" : page == .version ? "version-text" : "support-text"
    document.editor.accessibilityLabel = title
    document.onPosition = { [weak self] before, after in self?.up.isEnabled = before; self?.down.isEnabled = after }
    up.accessibilityLabel = tr("Scroll up"); down.accessibilityLabel = tr("Scroll down")
    picture.image = screenshot; picture.contentMode = .scaleAspectFit
    picture.backgroundColor = .black; picture.layer.cornerRadius = 8; picture.clipsToBounds = true
    picture.layer.borderWidth = 4; picture.layer.borderColor = UIColor.hex("#48454d").cgColor
    picture.isAccessibilityElement = true; picture.accessibilityLabel = tr("Controller screenshot preview. Not attached.")
    picture.isHidden = screenshot == nil || page != .report
    for v in [shell,header,document,picture,up,down,keyboard] { view.addSubview(v) }
    if page == .computer { document.showsPosition = false; up.isHidden = true; down.isHidden = true; view.addSubview(way) }
    keyboard.isHidden = true
    keyboard.onKey = { [weak self] key in self?.type(key) }
    buildPage()
    rebuildKeys()
  }
  private func key(_ text: String, id: String, symbol: String? = nil, style: KeyButton.Style = .dark, _ action: @escaping () -> Void) -> KeyButton {
    let b = KeyButton(text,symbol:symbol,style:style) { KeySounds.shared.play(.small); action() }
    b.accessibilityIdentifier = id; b.title.font = Theme.pixel(10,bold:true)
    return b
  }
  private func add(_ text: String, id: String, style: KeyButton.Style = .dark, _ action: @escaping () -> Void) {
    let b = key(text,id:id,style:style,action); keys.append(b); view.addSubview(b)
  }
  private func buildPage() {
    if page == .computer { return }
    if page == .version {
      // The header holds the version; this document is only the address and how to report a bug.
      document.heading = tr("CONTACT")
      document.text = ProblemReport.recipient + "\n\n" + tr("For a bug, tell us what happened. Add a screenshot or screen recording if it helps.")
    } else if page == .contact {
      document.heading = tr("CONTACT + DESKTOP")
      document.text = [tr("Questions or a problem?"), tr("Email {0}.", ProblemReport.recipient), "",
        tr("For a bug, tell us what happened. Add a screenshot or screen recording if it helps."), "",
        tr("PLAY ON YOUR COMPUTER"), tr("Install Controller+ on your Mac, Windows or Linux computer. Open it, then scan its code with this phone."), "",
        tr("Use your phone in games that accept a controller or game keys."), "", "controller.plus/downloads"].joined(separator: "\n")
    } else if page == .details {
      document.code = (notice ?? report.issue)?.code
      document.heading = notice == nil ? tr("CONNECTION") : tr("UPDATE")
      // The labels in the app's language; the values and steps are diagnostics, kept in English
      // (and in English letter forms: no Turkish İ in them).
      func labelled(_ template: String, _ value: String) -> [(text: String, own: Bool)] {
        let line = tr(template, value)
        guard !value.isEmpty, let at = line.range(of: value, options: .backwards) else { return [(line, true)] }
        return [(String(line[..<at.lowerBound]), true), (value, false), (String(line[at.upperBound...]), true)]
      }
      let issue = notice ?? report.issue
      // A computer's or game's name in them is marked by the name rule (the language's letter
      // forms only for a name with a letter English lacks).
      let names = ComputerStore.all().map(\.name) + [report.target]
      var parts: [L10n.Part] = L10n.parts(issue?.shownDiagnosticExplanation ?? tr("No current error."), own: issue?.fromHost != true, names: issue?.names ?? [])
      parts += [("\n\n", true)] + L10n.parts(report.target, own: false, names: [report.target]) + [("\n", true)]
      parts += labelled("Route: {0}", report.route) + [("\n", true)] + labelled("Player: {0}", report.player) + [("\n", true)] + labelled("Network: {0}", report.network)
      parts += [("\n\n" + tr("LAST {0} STEPS", report.journal.steps.count) + "\n" + tr("Local time. Kept until the app closes.") + "\n\n", true)]
      parts += report.journal.text.isEmpty ? [(tr("No steps yet."), true)] : L10n.parts(report.journal.text, own: false, names: names)
      document.show(parts)
      if let notice { document.show(L10n.parts(notice.shownExplanation, own: !notice.fromHost, names: notice.names)) }
    } else {
      document.heading = tr("REPORT · PHOTO OFF")
      // The questions are the app's words; the diagnostics under the marker stay English.
      let body = report.body
      if let marker = body.range(of: ProblemReport.detailsMarker) {
        // The details stay English, with a computer's or game's name in them by the name rule.
        let names = ComputerStore.all().map(\.name) + [report.target]
        document.show([(String(body[..<marker.lowerBound]), true)] + L10n.parts(String(body[marker.lowerBound...]), own: false, names: names))
      } else { document.text = body }
      // Somebody who has never played is most often here for want of a code: where it is comes first.
      // Without a mail account the page still names the address: COPY, then paste it there.
      header.text = Newcomer.here ? Newcomer.scan : SupportEmail.canSendMail() ? tr("To: {0}", ProblemReport.recipient) : tr("Paste into an email to {0}.", ProblemReport.recipient)
    }
  }
  private func rebuildKeys() {
    keys.forEach { $0.removeFromSuperview() }; keys.removeAll()
    if page == .computer {
      // The link goes to the computer the way this phone sends things: AirDrop, mail, a message.
      add(tr("SEND LINK"),id:"computer-send",style:.teal) { [weak self] in
        guard let self, let key = keys.first else { return }; DesktopLink.share(surface:"computer",from:key)
      }
      add(tr("SCAN QR"),id:"computer-scan",style:.green) { [weak self] in
        guard let self else { return }; dismiss(animated:true) { self.onScan?() }
      }
      add(tr("OPEN ON PHONE"),id:"computer-open") { DesktopLink.open(surface:"computer") }
      add(tr("CLOSE"),id:"support-close") { [weak self] in self?.dismiss(animated:true) }
      for key in keys { key.title.font = Theme.pixel(13,bold:true) }
    } else if editingReport {
      add(tr("ALL"),id:"report-select-all") { [weak self] in
        guard let self else { return }; document.editor.selectedRange = NSRange(location:0,length:(document.text as NSString).length)
      }
      add("",id:"report-paste-well") {}
      keys.last?.isAccessibilityElement = false; keys.last?.isUserInteractionEnabled = false
      pasteControl.removeFromSuperview(); view.addSubview(pasteControl)
      add(tr("DONE"),id:"report-edit-done",style:.magenta) { [weak self] in self?.edit(false) }
    } else {
      pasteControl.removeFromSuperview()
      if page == .report {
        add(tr("COPY"),id:"report-copy",style:.dark) { [weak self] in self?.copyReport() }
        add(tr("EDIT"),id:"report-edit") { [weak self] in self?.edit(true) }
        if screenshot != nil {
          add(includeScreenshot ? tr("PHOTO ON") : tr("PHOTO OFF"),id:"report-screenshot") { [weak self] in
            guard let self else { return }; includeScreenshot.toggle()
            document.heading = includeScreenshot ? tr("REPORT · PHOTO ON") : tr("REPORT · PHOTO OFF")
            picture.accessibilityLabel = includeScreenshot ? tr("Controller screenshot preview. Attached.") : tr("Controller screenshot preview. Not attached.")
            header.text = includeScreenshot ? tr("Controller picture selected. Check it below.") : tr("Controller picture stays off your report.")
            rebuildKeys()
          }
          keys.last?.accessibilityLabel = tr("Attach controller screenshot")
          keys.last?.accessibilityValue = includeScreenshot ? tr("On") : tr("Off")
        }
        if SupportEmail.canSendMail() { add(tr("EMAIL"),id:"report-email") { [weak self] in self?.emailReport() } }
      } else {
        if page == .version {
          // COPY puts the version line alone on the clipboard, only on this tap.
          add(tr("COPY"),id:"version-copy") { [weak self] in self?.copyVersion() }
          keys.last?.accessibilityLabel = tr("Copy") + " " + tr("Version")
        } else if notice == nil {
          add(tr("REPORT"),id:page == .contact ? "contact-report" : "support-report",style:.dark) { [weak self] in
            guard let self else { return }; dismiss(animated:true) { self.onReport?() }
          }
        }
        if page == .details, notice == nil, let retry = onRetryDirect {
          add(tr("RETRY"),id:"support-retry") { [weak self] in retry(); self?.dismiss(animated:true) }
        }
        if page == .contact {
          add(tr("DOWNLOADS"),id:"desktop-downloads") { UIApplication.shared.open(URL(string:"https://controller.plus/downloads")!) }
          // An email to the address on show, apart from the report: nothing is attached.
          add(tr("EMAIL"),id:"contact-email") { [weak self] in self?.email() }
          add(tr("COPY EMAIL"),id:"contact-copy") { [weak self] in
            UIPasteboard.general.string = ProblemReport.recipient; self?.header.text = tr("Email copied: {0}", ProblemReport.recipient)
          }
        } else if page == .details, let issue = notice ?? report.issue {
          if ["L1","S1","M1","M2"].contains(issue.code) {
            add(tr("SETTINGS"),id:"support-settings") { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
          }
          if issue.code == "V1" {
            add(tr("UPDATE"),id:"support-update") { UIApplication.shared.open(URL(string:"https://controller.plus/update?platform=ios")!) }
          }
        }
        if page == .version { add(tr("EMAIL"),id:"version-email") { [weak self] in self?.email() } }
        else if page == .details, notice == nil { add(tr("EMAIL"),id:"support-email") { [weak self] in self?.email() } }
      }
      add(notice != nil ? tr("NOT NOW") : tr("CLOSE"),id:"support-close",style:.dark) { [weak self] in self?.dismiss(animated:true) }
    }
    view.setNeedsLayout()
  }
  private func email() {
    SupportEmail.start(from: self) { [weak self] in
      self?.header.heading = tr("Mail could not open"); self?.header.text = ProblemReport.recipient
    }
  }
  private func copyVersion() {
    UIPasteboard.general.string = Self.versionLine()
    header.heading = tr("Details copied"); header.text = Self.versionLine()
    UIAccessibility.post(notification:.announcement,argument:tr("Details copied"))
  }
  private func copyReport() {
    UIPasteboard.general.string = "To: \(ProblemReport.recipient)\nSubject: \(report.subject)\n\n" + document.text
    header.heading = tr("REPORT COPIED")
    header.text = tr("Paste into an email to {0}.", ProblemReport.recipient)
    UIAccessibility.post(notification:.announcement,argument:tr("Report copied. Paste it into an email to {0}.", ProblemReport.recipient))
  }
  override func paste(itemProviders: [NSItemProvider]) {
    guard editingReport, let provider = itemProviders.first(where:{ $0.canLoadObject(ofClass:NSString.self) }) else { return }
    _ = provider.loadObject(ofClass:NSString.self) { [weak self] value, _ in
      let text = value as? String
      Task { @MainActor in
        guard let self, self.editingReport, let text else { return }
        let editor = self.document.editor
        let room = max(0,20000-(editor.text as NSString).length+editor.selectedRange.length)
        editor.insertText(String(text.prefix(room)))
        self.document.updatePosition(); self.header.text = tr("Text pasted. Copy or email when ready.")
        KeySounds.shared.play(.small); Theme.tap(.light,0.7)
      }
    }
  }
  private func edit(_ value: Bool) {
    editingReport = value
    document.editor.isEditable = value; document.editor.isSelectable = value
    keyboard.isHidden = !value; picture.isHidden = value || screenshot == nil
    if value {
      document.editor.becomeFirstResponder()
      // Nothing written yet: the cursor waits on the line under the first question.
      let text = document.text as NSString, line = text.range(of:"\n").location
      if !ProblemReport.written(document.text), line != NSNotFound {
        document.editor.selectedRange = NSRange(location:line+1,length:0); document.editor.scrollRangeToVisible(document.editor.selectedRange)
      }
    } else { document.editor.resignFirstResponder() }
    header.heading = value ? tr("EDIT REPORT") : tr("REPORT A PROBLEM")
    header.text = value ? tr("Tap text. ALL selects all.") : tr("Copy or email when ready. Nothing sends itself.")
    rebuildKeys()
  }
  private var typingState = KeyboardState()
  private func type(_ key: BoardKey) {
    let editor = document.editor, range = editor.selectedRange, source = editor.text as NSString? ?? ""
    guard range.location != NSNotFound, NSMaxRange(range) <= source.length else { return }
    if key.kind == "shift" {
      typingState = SurfaceKeyboard.shared.apply(typingState,key)
      keyboard.shift = typingState.shift
      return
    }
    if key.kind == "delete", range.length > 0 {
      editor.deleteBackward(); typingState = KeyboardState(text:source.substring(to:range.location))
      document.updatePosition(); return
    }
    let prefix = source.substring(to:range.location)
    if range.length > 0 || prefix != typingState.value { typingState = KeyboardState(text:prefix,shift:typingState.shift) }
    if key.kind == "enter" { typingState.commit(); typingState.text += "\n" }
    else { typingState = SurfaceKeyboard.shared.apply(typingState,key,maxLength:20000) }
    // Only what the key changed is replaced (a selection always is), so the text around it keeps
    // its letter forms (the report's English details and the names in them); what was typed is in
    // the app's language.
    let typed = typingState.value as NSString
    let kept = SurfaceKeyboard.keptPrefix(prefix, typingState.value)
    let start = editor.position(from:editor.beginningOfDocument,offset:kept)!
    let end = editor.position(from:editor.beginningOfDocument,offset:NSMaxRange(range))!
    editor.replace(editor.textRange(from:start,to:end)!,withText:typed.substring(from:kept))
    if L10n.dotsSmallI, L10n.pixelFaceFits, typed.length > kept {
      editor.textStorage.addAttribute(L10n.languageKey,value:L10n.tag,range:NSRange(location:kept,length:typed.length-kept))
    }
    editor.selectedRange = NSRange(location:typed.length,length:0)
    editor.scrollRangeToVisible(editor.selectedRange)
    keyboard.shift = typingState.shift; document.updatePosition()
  }
  /// A report nobody wrote in tells nothing, and the mail sheet sends it with one tap: EMAIL opens
  /// it for writing until something is written.
  private func emailReport() {
    guard ProblemReport.written(document.text) else {
      edit(true); header.heading = tr("What happened?")
      return
    }
    compose()
  }
  private func compose() {
    guard SupportEmail.canSendMail() else { return }
    let mail = MFMailComposeViewController(); mail.mailComposeDelegate = self
    mail.setToRecipients([ProblemReport.recipient]); mail.setSubject(report.subject)
    mail.setMessageBody(document.text,isHTML:false)
    if includeScreenshot, let data = screenshot?.pngData() { mail.addAttachmentData(data,mimeType:"image/png",fileName:"controller-screen.png") }
    present(mail,animated:true)
  }
  func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) { controller.dismiss(animated:true) }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let widths: [CGFloat] = editingReport ? [44,44,44,max(88,pasteControl.intrinsicContentSize.width),44] : []
    let l = SupportPanelLayout(size:view.bounds.size,safe:view.safeAreaInsets,actions:keys.count,editing:editingReport,minimumKeyWidths:widths)
    shell.frame = l.shell; header.frame = l.header; document.frame = l.document
    up.frame = l.up; down.frame = l.down
    for (key,rect) in zip(keys,l.keys) { key.frame = rect }
    if editingReport, let well = keys.first(where:{ $0.accessibilityIdentifier == "report-paste-well" }) { pasteControl.frame = well.frame }
    keyboard.frame = l.keyboard
    if page == .computer, l.down.minX < l.document.maxX {
      // An upright screen: the picture with its steps, and the four keys below it.
      let room = CGRect(x:l.document.minX,y:l.document.minY,width:l.document.width,height:max(l.down.maxY,l.keys.map(\.maxY).max() ?? 0)-l.document.minY), n = CGFloat(keys.count), gap: CGFloat = 12
      let drawn = min((room.width-28)*ComputerWay.tall/ComputerWay.wide+28,room.height-n*(44+gap)), h = min(64,(room.height-drawn)/n-gap)
      document.frame = CGRect(x:room.minX,y:room.minY,width:room.width,height:drawn)
      for (i,key) in keys.enumerated() { key.frame = CGRect(x:room.minX,y:room.minY+drawn+gap+CGFloat(i)*(h+gap),width:room.width,height:h) }
      way.frame = document.frame.insetBy(dx:14,dy:14)
    } else if page == .computer {
      // Four keys, one under the other, as tall as the picture beside them.
      let dock = l.up.union(l.down).union(l.document.offsetBy(dx:l.up.minX-l.document.minX,dy:0).intersection(l.up.union(l.down).insetBy(dx:0,dy:-900)))
      let h = (l.document.height-CGFloat(keys.count-1)*10)/CGFloat(keys.count)
      for (i,key) in keys.enumerated() { key.frame = CGRect(x:dock.minX,y:l.document.minY+CGFloat(i)*(h+10),width:l.down.maxX-l.up.minX,height:h) }
      way.frame = l.document.insetBy(dx:14,dy:14)
    }
    if !picture.isHidden {
      // The preview lives in its own recessed window, below the report's text.
      let height = min(112,l.document.height*0.3)
      picture.frame = CGRect(x:l.document.minX+14,y:l.document.maxY-height-20,width:l.document.width-28,height:height)
      document.frame.size.height -= height+18
    }
    document.layoutIfNeeded()
  }
}

/// A bounded molded shell, with grip scallops and screw heads instead of sheet chrome.
final class SupportShell: UIView {
  var theme = PadTheme.classic { didSet { setNeedsDisplay() } }
  override init(frame: CGRect) { super.init(frame:frame); backgroundColor = .clear; contentMode = .redraw; isUserInteractionEnabled = false }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    let body = UIBezierPath(roundedRect:bounds.insetBy(dx:2,dy:2),cornerRadius:min(48,bounds.width*0.12)).cgPath
    Kit.body(c,body,theme)
    for x in [CGFloat(14),bounds.width-14] { for y in [CGFloat(30),bounds.height-30] {
      c.setFillColor(UIColor.hex("#8a8582").cgColor); c.fillEllipse(in:CGRect(x:x-3,y:y-3,width:6,height:6))
      c.setStrokeColor(UIColor.hex("#514e51").cgColor); c.setLineWidth(1)
      c.move(to:CGPoint(x:x-2,y:y)); c.addLine(to:CGPoint(x:x+2,y:y)); c.strokePath()
    } }
    let attrs: [NSAttributedString.Key:Any] = [.font:Theme.pixel(8),.foregroundColor:UIColor.hex("#625d61")]
    let text = "CONTROLLER+", width = (text as NSString).size(withAttributes:attrs).width
    (text as NSString).draw(at:CGPoint(x:bounds.midX-width/2,y:bounds.height-19),withAttributes:attrs)
  }
}

/// An email to hello@controller.plus, only ever started by a tap: the system's compose sheet with
/// the address and a subject, nothing else (no text, report or picture), else the phone's own mail
/// app, else `unavailable` (the caller shows the address with COPY EMAIL). Separate from Report a
/// problem, which prepares connection details.
@MainActor enum SupportEmail {
  /// Says where the email comes from. Without it one short sentence arrives as an email about nothing.
  static var subject: String { "Controller+ iOS question · " + AppVersion.current }
  static var url: URL { URL(string: "mailto:" + ProblemReport.recipient + "?subject=" + (subject.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))! }
  enum Route: Equatable { case compose, mailApp }
  static func route(canSendMail: Bool) -> Route { canSendMail ? .compose : .mailApp }
  /// What the paths do; tests replace them, so a test never opens a compose sheet or mail app.
  static var canSendMail: () -> Bool = { MFMailComposeViewController.canSendMail() }
  static var composer: (UIViewController) -> Void = { presentCompose(from: $0) }
  static var opener: (URL) async -> Bool = { await UIApplication.shared.open($0) }
  static func start(from host: UIViewController, unavailable: @escaping () -> Void) {
    switch route(canSendMail: canSendMail()) {
    case .compose: composer(host)
    case .mailApp: Task { if await !opener(url) { unavailable() } }
    }
  }
  /// The compose sheet with the address and the subject.
  static func composeSheet() -> MFMailComposeViewController {
    let mail = MFMailComposeViewController()
    mail.mailComposeDelegate = closer
    mail.setToRecipients([ProblemReport.recipient]); mail.setSubject(subject)
    return mail
  }
  private static func presentCompose(from host: UIViewController) { host.present(composeSheet(), animated: true) }
  private static let closer = Closer()
  @MainActor private final class Closer: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) { controller.dismiss(animated: true) }
  }
}

struct SupportPanelLayout {
  let shell: CGRect, header: CGRect, document: CGRect, up: CGRect, down: CGRect, keyboard: CGRect
  let keys: [CGRect]
  init(size: CGSize, safe: UIEdgeInsets, actions: Int, editing: Bool, minimumKeyWidths: [CGFloat] = []) {
    let area = CGRect(x:max(12,safe.left),y:max(12,safe.top),width:max(1,size.width-max(12,safe.left)-max(12,safe.right)),height:max(1,size.height-max(12,safe.top)-max(12,safe.bottom)))
    let width = min(940,area.width), height = min(900,area.height)
    shell = CGRect(x:area.midX-width/2,y:area.midY-height/2,width:width,height:height)
    let pad: CGFloat = width < 400 ? 22 : 28, gap: CGFloat = 12
    let inner = shell.insetBy(dx:pad,dy:pad), wide = width > height*1.25
    if wide && editing {
      let count = actions+2, keyGap: CGFloat = 8
      let minima = (0..<count).map { max(44,minimumKeyWidths.indices.contains($0) ? minimumKeyWidths[$0] : 44) }
      let minimumRow = minima.reduce(0,+)+CGFloat(count-1)*keyGap
      let textWidth = min(280,inner.width*0.33,max(44,inner.width-minimumRow-gap))
      let rightX = inner.minX+textWidth+gap, rightWidth = inner.maxX-rightX
      header = CGRect(x:inner.minX,y:inner.minY,width:textWidth,height:76)
      document = CGRect(x:inner.minX,y:header.maxY+gap,width:textWidth,height:inner.maxY-header.maxY-gap-8)
      keyboard = CGRect(x:rightX,y:document.minY,width:rightWidth,height:document.height)
      let available = rightWidth-CGFloat(count-1)*keyGap, total = minima.reduce(0,+)
      let extra = max(0,available-total)/CGFloat(count), scale = min(1,available/total)
      var x = rightX
      let row = minima.map { width -> CGRect in
        let rect = CGRect(x:x,y:inner.minY,width:width*scale+extra,height:44)
        x = rect.maxX+keyGap; return rect
      }
      up = row[0]; down = row[1]; keys = Array(row.dropFirst(2))
      return
    }
    header = CGRect(x:inner.minX,y:inner.minY,width:inner.width,height:wide ? 56 : 68)
    let top = header.maxY+gap, bottom = inner.maxY-8
    let rows = max(1,Int(ceil(Double(actions)/2))), keyH: CGFloat = 44, keyGap: CGFloat = wide ? 8 : 12
    let dockHeight = 44+keyGap+CGFloat(rows)*keyH+CGFloat(rows-1)*keyGap
    let dock: CGRect
    if wide {
      let dockWidth: CGFloat = editing ? min(200,inner.width*0.27) : min(248,inner.width*0.32)
      dock = CGRect(x:inner.maxX-dockWidth,y:top,width:dockWidth,height:bottom-top)
      let contentWidth = inner.width-dockWidth-gap
      if editing {
        let textWidth = max(120,contentWidth*0.34)
        document = CGRect(x:inner.minX,y:top,width:textWidth,height:bottom-top)
        keyboard = CGRect(x:document.maxX+8,y:top,width:max(1,contentWidth-textWidth-8),height:bottom-top)
      } else {
        document = CGRect(x:inner.minX,y:top,width:contentWidth,height:bottom-top)
        keyboard = .zero
      }
    } else {
      dock = CGRect(x:inner.minX,y:bottom-dockHeight,width:inner.width,height:dockHeight)
      let keyboardH = editing ? min(244,height*0.37) : 0
      keyboard = editing ? CGRect(x:inner.minX,y:dock.minY-gap-keyboardH,width:inner.width,height:keyboardH) : .zero
      document = CGRect(x:inner.minX,y:top,width:inner.width,height:max(44,(editing ? keyboard.minY : dock.minY)-gap-top))
    }
    let keyW = (dock.width-keyGap)/2
    up = CGRect(x:dock.minX,y:dock.minY,width:keyW,height:keyH)
    down = up.offsetBy(dx:keyW+keyGap,dy:0)
    keys = (0..<actions).map { i in CGRect(x:dock.minX+CGFloat(i%2)*(keyW+keyGap),y:dock.minY+keyH+keyGap+CGFloat(i/2)*(keyH+keyGap),width:keyW,height:keyH) }
  }
}

/// The guide's settings page shares the help panel's LCD, shell and key layout.
final class SettingsLCDPanel: UIView {
  var onClose: (() -> Void)?
  private let shell = SupportShell(), header = InsetLCD(), document = InsetLCD()
  private lazy var up = makeKey("",symbol:"chevron.up",id:"settings-guide-up") { [weak self] in self?.document.move(-1) }
  private lazy var down = makeKey("",symbol:"chevron.down",id:"settings-guide-down") { [weak self] in self?.document.move(1) }
  private lazy var done = makeKey(tr("DONE"),id:"settings-guide-close",style:.dark) { [weak self] in self?.onClose?() }
  override init(frame: CGRect) {
    super.init(frame:frame); backgroundColor = .black
    header.heading = tr("SETTINGS GUIDE"); header.textSize = 10; header.fitsText = true
    header.text = tr("UP/DOWN to read. MENU changes settings.")
    document.heading = tr("EVERY SETTING"); document.showsPosition = true
    document.text = SettingsGuide.sections.map { section in
      section.title.shownUppercased+"\n\n"+section.items.map { $0.name.shownUppercased+"\n"+$0.text }.joined(separator:"\n\n")
    }.joined(separator:"\n\n\n")
    document.editor.accessibilityIdentifier = "settings-guide-text"
    document.editor.accessibilityLabel = tr("Settings guide")
    document.onPosition = { [weak self] before, after in self?.up.isEnabled = before; self?.down.isEnabled = after }
    up.accessibilityLabel = tr("Scroll up"); down.accessibilityLabel = tr("Scroll down")
    for v in [shell,header,document,up,down,done] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }
  private func makeKey(_ title: String, symbol: String? = nil, id: String, style: KeyButton.Style = .dark, action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(title,symbol:symbol,style:style) { KeySounds.shared.play(.small); action() }
    key.title.font = Theme.pixel(10,bold:true); key.accessibilityIdentifier = id
    return key
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let l = SupportPanelLayout(size:bounds.size,safe:safeAreaInsets,actions:1,editing:false)
    shell.frame = l.shell; header.frame = l.header; document.frame = l.document
    up.frame = l.up; down.frame = l.down; done.frame = l.keys[0]
    done.center.x = (up.frame.minX+down.frame.maxX)/2
  }
}

/// The same bundled layouts and composition rules used by game screens, on plastic keys.
final class ReportKeyboard: UIView {
  var onKey: ((BoardKey) -> Void)?
  var identifierPrefix = "report-key-" { didSet { rebuild() } }
  var shift = false { didSet { if shift != oldValue { rebuild() } } }
  private var page = "letters"
  /// Use the first supported keyboard until the player switches with the globe.
  var language = SurfaceKeyboard.shared.preferredLayout(L10n.keyboardLanguages) { didSet { if language != oldValue { rebuild() } } }
  private var keys: [(BoardKey,KeyButton)] = []
  private var node: SurfaceNode { var n = SurfaceNode(type:"keyboard"); n.charset = "text"; return n }
  override init(frame: CGRect) { super.init(frame:frame); rebuild() }
  required init?(coder: NSCoder) { fatalError() }
  private func rebuild() {
    keys.forEach { $0.1.removeFromSuperview() }; keys.removeAll()
    let rows = SurfaceKeyboard.shared.rows(node,language:language,player:SurfaceKeyboard.shared.preferredLayout(L10n.keyboardLanguages),page:page,shift:shift).rows
    for k in rows.flatMap({ $0 }) where k.kind != "gap" {
      let title = ["space":tr("SPACE"),"enter":tr("RETURN"),"page":page == "letters" ? "?123" : "ABC","language":language.uppercased(),"delete":"⌫","shift":"⇧"][k.kind] ?? k.text
      let b = KeyButton(title,style:k.kind == "enter" ? .magenta : .dark) { [weak self] in self?.press(k) }
      b.title.font = Theme.pixel(11); b.titleInset = 2
      // A layout's letters in that layout's language: the Turkish layout's i keeps its dot (the
      // pixel face's Turkish form) beside its ı, and the English layout's i never takes one on a
      // Turkish phone. The keyboard's own words (SPACE, RETURN) keep the app's language.
      if k.kind == "char" { Self.markLetters(b.title,language:language) }
      b.accessibilityIdentifier = identifierPrefix+k.id
      addSubview(b); keys.append((k,b))
      if !k.alt.isEmpty {
        let hold = UILongPressGestureRecognizer(target:self,action:#selector(alternate(_:))); b.addGestureRecognizer(hold)
      }
    }
    setNeedsLayout()
  }
  /// Marks a letter key's printed letters with the layout's language, for the font's own letter
  /// forms ('locl'): the Turkish layout's i is drawn dotted in the pixel face. The key's font,
  /// ink and alignment stay as they were.
  static func markLetters(_ label: UILabel, language: String) {
    let font = label.font, ink = label.textColor, alignment = label.textAlignment
    label.attributedText = NSAttributedString(string:label.text ?? "",attributes:[L10n.languageKey:language])
    label.font = font; label.textColor = ink; label.textAlignment = alignment
  }
  @objc private func alternate(_ gesture: UILongPressGestureRecognizer) {
    guard gesture.state == .began, let key = keys.first(where: { $0.1 === gesture.view })?.0, let alternate = key.alt.first else { return }
    PressFeedback.press(.small); onKey?(BoardKey(kind:"char",text:alternate))
  }
  private func press(_ key: BoardKey) {
    KeySounds.shared.play(.small)
    if key.kind == "page" { page = page == "letters" ? "symbols" : "letters"; rebuild() }
    else if key.kind == "language" {
      let languages = SurfaceKeyboard.shared.languages(node,player:SurfaceKeyboard.shared.preferredLayout(L10n.keyboardLanguages))
      language = languages[((languages.firstIndex(of:language) ?? 0)+1)%languages.count]
    } else { onKey?(key) }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let places = SurfaceKeyboard.shared.keys(node,rect:bounds,language:language,player:SurfaceKeyboard.shared.preferredLayout(L10n.keyboardLanguages),page:page,shift:shift).filter { $0.key.kind != "gap" }
    for ((_,view),place) in zip(keys,places) { view.frame = place.rect }
  }
}

/// The way to a computer as a picture on the LCD: a laptop with the address and its QR code, and this
/// phone pointing at it. Two steps in words stand under the two drawings, one under the other and in
/// larger letters where an upright screen leaves the height for it.
final class ComputerWay: UIView {
  /// The grid's columns, and its rows with the steps side by side or one under the other.
  static let wide: CGFloat = 126, rows: CGFloat = 66, tall: CGFloat = 86
  private let ink = UIColor.hex("#1f3020")
  override init(frame: CGRect) { super.init(frame:frame); backgroundColor = .clear; contentMode = .redraw; isUserInteractionEnabled = false; isAccessibilityElement = true
    accessibilityLabel = tr("Open controller.plus on your computer. Point your phone at the QR code on that page.") }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    // Everything sits on one grid of square pixels, as the pixel letters do.
    let upright = bounds.height*Self.wide >= bounds.width*(Self.rows+Self.tall)/2, rows = upright ? Self.tall : Self.rows
    let u = floor(min(bounds.width/Self.wide,bounds.height/rows)*UIScreen.main.scale)/UIScreen.main.scale
    let ox = (bounds.width-Self.wide*u)/2, oy = (bounds.height-rows*u)/2
    func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ a: CGFloat = 1) {
      c.setFillColor(ink.withAlphaComponent(a).cgColor); c.fill(CGRect(x:ox+CGFloat(x)*u,y:oy+CGFloat(y)*u,width:CGFloat(w)*u,height:CGFloat(h)*u))
    }
    func clear(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { c.clear(CGRect(x:ox+CGFloat(x)*u,y:oy+CGFloat(y)*u,width:CGFloat(w)*u,height:CGFloat(h)*u)) }
    func frame(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ t: Int) { box(x+t,y,w-2*t,t); box(x+t,y+h-t,w-2*t,t); box(x,y+t,t,h-2*t); box(x+w-t,y+t,t,h-2*t) }
    func words(_ s: String, _ x: Int, _ y: Int, _ w: Int, _ size: CGFloat) {
      Pix.text(c,s.shownUppercased,CGRect(x:ox+CGFloat(x)*u,y:oy+CGFloat(y)*u,width:CGFloat(w)*u,height:size*u*1.5),size:size*u,ink:ink,align:.center,glow:false)
    }
    // The laptop: a screen with the address on top and the code in the middle, and its keyboard.
    frame(6,1,58,38,2)
    box(10,5,50,5,0.16); words("controller.plus",10,5,50,3.4)
    let qx = 26, qy = 14, code = ["111010111","101001101","111010111","000110010","101101101","011010110","111001011","101100100","111011101"]
    for (row,line) in code.enumerated() { for (col,bit) in line.enumerated() where bit == "1" { box(qx+col*2,qy+row*2,2,2) } }
    box(2,41,66,3); box(28,41,14,1,0.35)
    // The phone's look at it.
    for i in 0..<9 { box(48+i*4+(i > 3 ? 1 : 0),22,2,2,i % 2 == 0 ? 1 : 0.55) }
    // The phone, held sideways, is the controller.
    frame(86,10,36,26,2)
    box(92,21,9,3); box(95,18,3,9)
    for (x,y) in [(110,17),(114,21),(110,25),(106,21)] { box(x,y,3,3) }
    // The two steps.
    if upright {
      words("1",2,52,10,9); words(tr("On your computer:"),13,49,111,6.4); words("controller.plus",13,58,111,6.4)
      words("2",2,72,10,9)
      SurfacePaint.wrapped(c,tr("Scan the QR code").shownUppercased,CGRect(x:ox+13*u,y:oy+70*u,width:111*u,height:16*u),6.4*u,ink,pixel:true,least:3.4*u)
      return
    }
    words("1",2,49,8,7); words(tr("On your computer:"),10,48,58,4.2); words("controller.plus",9,55,60,4.6)
    words("2",78,49,8,7)
    let step = CGRect(x:ox+87*u,y:oy+47*u,width:39*u,height:17*u)
    SurfacePaint.wrapped(c,tr("Scan the QR code").shownUppercased,step,4.6*u,ink,pixel:true,least:2.6*u)
  }
}

@MainActor private enum Pix {
  static func text(_ ctx: CGContext, _ s: String, _ rect: CGRect, size: CGFloat, ink: UIColor, align: NSTextAlignment = .left, glow: Bool) {
    let style = NSMutableParagraphStyle()
    style.alignment = align
    style.lineBreakMode = .byClipping
    var attrs: [NSAttributedString.Key: Any] = [.font: Theme.pixel(size, bold: true), .foregroundColor: ink, .paragraphStyle: style]
    // A translation wider than its place is drawn smaller (down to 55 %) instead of being clipped.
    if !L10n.isEnglish, rect.width > 0 {
      let wide = (s as NSString).size(withAttributes: attrs).width
      if wide > rect.width { attrs[.font] = Theme.pixel(max(size * 0.55, size * rect.width / wide), bold: true) }
    }
    let h = (s as NSString).size(withAttributes: attrs).height
    ctx.saveGState()
    if glow { ctx.setShadow(offset: .zero, blur: 4, color: ink.withAlphaComponent(0.8).cgColor) }
    (s as NSString).draw(in: CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h), withAttributes: attrs)
    ctx.restoreGState()
  }
}
