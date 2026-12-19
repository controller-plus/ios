import UIKit

extension PadTheme {
  @MainActor static func finishMenu(selected: @escaping () -> String, saved: [SavedLook] = [], highlight: @escaping (String) -> Void = { _ in }, choose: @escaping (String) -> Void, back: @escaping () -> Void) -> LCDMenu {
    var rows = saved.map { item in
      var row=LCDMenu.Row(title:item.name,help:"Use this look saved on this phone.",adjustable:false) { _ in choose(item.id) }
      row.label=item.name;row.section="My looks";return row
    }
    if selected()=="mix" { var row=LCDMenu.Row(title:"Mix",value:{selected()=="mix" ? tr("Selected") : ""},help:"Your body, buttons, screen and effect are chosen separately.",adjustable:false) { _ in };row.section="Current look";rows.append(row) }
    rows += shelves.flatMap { shelf in shelf.finishes.map { finish in
      var row = LCDMenu.Row(title: finish.name, value: { selected() == finish.id ? tr("Selected") : "" },
        help: shelf.pro ? "Try this finish. Keeping it needs Pro on this phone." : "A free finish. Choose it to use it on this phone.", adjustable: false) { _ in choose(finish.id) }
      row.label = finish.name
      row.section = shelf.name + (shelf.pro ? " · PRO" : "")
      row.sectionLabel = shelf.shownName.shownUppercased + (shelf.pro ? " · PRO" : "")
      return row
    } }
    let menu = LCDMenu(title: "Finish", rows: rows, footer: "A choose · B back", back: back)
    let ids = saved.map(\.id) + (selected() == "mix" ? ["mix"] : []) + all.map(\.id)
    menu.cursor = ids.firstIndex(of: selected()) ?? 0
    menu.shelfNavigation = true
    menu.onHighlight = { index in if ids.indices.contains(index) { highlight(ids[index]) } }
    return menu
  }
}
