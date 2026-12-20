import UIKit

/// First joins use the same LCD, plastic and bundled keyboard as the rest of the controller.
@MainActor final class JoinNameController: UIViewController {
  var onFinish: ((String?) -> Void)?
  var initialName = "", renaming = false, namingLook = false
  let header = InsetLCD(), nameLCD = InsetLCD(), keyboard = ReportKeyboard()
  private let shell = SupportShell()
  private(set) var entry = KeyboardState()
  private lazy var clear = key(tr("CLEAR"),id:"join-clear") { [weak self] in self?.setName("") }
  private lazy var paste = key(tr("PASTE"),id:"join-paste") { [weak self] in self?.setName(UIPasteboard.general.string ?? "") }
  private lazy var skip = key(tr("SKIP"),id:"join-skip") { [weak self] in guard let self else { return }; onFinish?(renaming ? initialName : "Player") }
  private lazy var cancel = key(tr("CANCEL"),id:"join-cancel") { [weak self] in self?.onFinish?(nil) }
  private lazy var play = key(tr("PLAY"),id:"join-play",style:.magenta) { [weak self] in guard let self else { return }; finishName() }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
  override var prefersStatusBarHidden: Bool { true }
  override var prefersHomeIndicatorAutoHidden: Bool { true }
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black; view.accessibilityIdentifier = "join-name-controller"
    header.heading = tr("YOUR NAME"); header.text = tr("What should the game call you?"); header.textSize = 11; header.fitsText = true
    nameLCD.heading = tr("NAME"); nameLCD.fitsText = true; nameLCD.textSize = 18
    nameLCD.editor.accessibilityIdentifier = "join-name"; nameLCD.editor.accessibilityLabel = tr("Name")
    keyboard.identifierPrefix = "join-key-"; keyboard.onKey = { [weak self] in self?.type($0) }
    for part in [shell,header,nameLCD,keyboard,clear,paste,skip,cancel,play] { view.addSubview(part) }
    if renaming {
      skip.title.text = tr("KEEP"); skip.accessibilityLabel = tr("Keep current name")
      play.title.text = tr("SAVE"); play.accessibilityLabel = tr("Save name")
    }
    if namingLook { header.heading=tr("SAVE THIS LOOK"); header.text=tr("Give this look a name."); skip.isHidden=true; play.title.text=tr("SAVE"); play.accessibilityLabel=tr("Save look") }
    setName(initialName)
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    presentingViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations:supportedInterfaceOrientations))
  }
  private func key(_ title: String, id: String, style: KeyButton.Style = .dark, _ action: @escaping () -> Void) -> KeyButton {
    let key = KeyButton(title,style:style,action:action)
    key.title.font = Theme.pixel(10,bold:true); key.accessibilityIdentifier = id
    return key
  }
  func setName(_ raw: String) {
    let trimmed = raw.trimmingCharacters(in:.whitespacesAndNewlines)
    entry = KeyboardState(text:trimmed.isEmpty ? "" : PlayerName.clean(trimmed))
    refresh()
  }
  func type(_ key: BoardKey) {
    if key.kind == "enter" { finishName(); return }
    let next = SurfaceKeyboard.shared.apply(entry,key,maxLength:24)
    if next.value.utf16.count <= 24 { entry = next }
    refresh()
  }
  private func finishName() {
    let value=namingLook ? LookStore.clean(entry.value) : PlayerName.clean(entry.value)
    guard !value.isEmpty else{return};onFinish?(value)
  }
  private func refresh() {
    play.isEnabled = !namingLook || !LookStore.clean(entry.value).isEmpty
    // The player's own name in the phone's language: a Turkish page dots its i (ELİF).
    if entry.value.isEmpty { nameLCD.text = "_" } else { nameLCD.show([L10n.playerPart(entry.value)]) }
    keyboard.shift = entry.shift
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let l = SupportPanelLayout(size:view.bounds.size,safe:view.safeAreaInsets,actions:3,editing:true)
    header.text = view.bounds.width > view.bounds.height && L10n.isEnglish ? "What should the game\ncall you?" : tr("What should the game call you?")
    shell.frame = l.shell; header.frame = l.header; nameLCD.frame = l.document; keyboard.frame = l.keyboard
    clear.frame = l.up; paste.frame = l.down
    for (key,rect) in zip([skip,cancel,play],l.keys) { key.frame = rect }
    if view.bounds.height > view.bounds.width { play.frame.size.width = l.down.maxX-l.up.minX }
    header.layoutIfNeeded(); nameLCD.layoutIfNeeded()
  }
}
