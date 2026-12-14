## FileMan — classic Windows 2000 Explorer interface on uirelays (X11).
##
## Layers:
##   fmlogic.nim        filesystem backend (unchanged)
##   appstatefile.nim   navigation state (unchanged)
##   classic/theme.nim  Win98 palette + bevel primitives
##   classic/icons.nim  hand-drawn 16px icons
##   classic/widgets.nim buttons, text inputs, combo, scrollbars, tabs
##   classic/treeview.nim folder tree pane
##   classic/listview.nim details/small/large/list file view
##   classic/menus.nim  menu bar + popup/context menus
##   classic/dialogs.nim modal classic dialogs
##   ui.nim (this file)  app state, layout, event dispatch, actions

import uirelays
import std/[os, strutils, threadpool]
import appstatefile
import fmlogic
import classic/[theme, widgets, treeview, listview, menus, dialogs]

type
  FocusArea = enum
    faList, faTree, faAddress, faSearch

  Layout = object
    menubar, toolbar, addressRow, searchRow: Rect
    tree, splitter, list, status: Rect
    backBtn, fwdBtn, upBtn, searchBtn, foldersBtn: Rect
    viewsLabel: Rect
    viewCombo: Rect
    addressLabel: Rect
    addressInput: Rect
    goBtn: Rect
    searchInput: Rect

  ExplorerApp = object
    W, H: int
    mouseX, mouseY: int
    mouseDown: bool
    splitterDrag: bool
    focus: FocusArea
    address: TextInput
    search: TextInput
    showSearch: bool
    showTree: bool
    treeWidth: int
    tree: TreeView
    list: ListView
    menubar: MenuBar
    contextPopup: PopupMenu
    dialog: Dialog
    viewCombo: ComboBox
    favorites: seq[string]
    caretOn: bool
    lastCaretTick: int
    lastScrollRepeat: int
    treeScrollHeld: int
    busyFlow: FlowVar[seq[string]]
    busyLabel: string
    busyActive: bool

const
  menuBarH = 21
  toolbarH = 27
  addressH = 25
  searchH = 25
  statusH = 22

# ---------------------------------------------------------------------------
# favorites persistence (~/.config/fileman/favorites, one path per line)
# ---------------------------------------------------------------------------

proc favoritesPath(): string =
  getHomeDir() / ".config" / "fileman" / "favorites"

proc loadFavorites(app: var ExplorerApp) =
  app.favorites = @[]
  let path = favoritesPath()
  if fileExists(path):
    try:
      for line in readFile(path).splitLines():
        let t = line.strip()
        if t.len > 0 and dirExists(t) and t notin app.favorites:
          app.favorites.add(t)
    except OSError:
      discard

proc saveFavorites(app: ExplorerApp) =
  let path = favoritesPath()
  try:
    createDir(parentDir(path))
    writeFile(path, app.favorites.join("\n") & (if app.favorites.len > 0: "\n" else: ""))
  except OSError:
    discard

proc addFavorite(app: var ExplorerApp; path: string) =
  if path.len > 0 and dirExists(path) and path notin app.favorites:
    app.favorites.add(path)
    app.saveFavorites()

# ---------------------------------------------------------------------------
# layout
# ---------------------------------------------------------------------------

proc computeLayout(app: ExplorerApp): Layout =
  let lh = lineHeight()
  var y = 0
  result.menubar = rect(0, y, app.W, menuBarH)
  y += menuBarH
  result.toolbar = rect(0, y, app.W, toolbarH)
  # toolbar button rects
  var bx = 4
  proc btn(w: int): Rect =
    result = rect(bx, y + 2, w, toolbarH - 5)
    bx += w + 3
  result.backBtn = btn(84)
  result.fwdBtn = btn(96)
  result.upBtn = btn(64)
  result.searchBtn = btn(86)
  result.foldersBtn = btn(88)
  let viewsLabelW = textWidth("Views:") + 4
  result.viewsLabel = rect(app.W - 150 - viewsLabelW, y + 5, viewsLabelW, lh)
  result.viewCombo = rect(app.W - 150, y + 3, 144, toolbarH - 6)
  y += toolbarH
  result.addressRow = rect(0, y, app.W, addressH)
  let addrLabelW = textWidth("Address:") + 10
  result.addressLabel = rect(6, y + 4, addrLabelW, lh)
  result.goBtn = rect(app.W - 52, y + 2, 46, addressH - 4)
  result.addressInput = rect(6 + addrLabelW, y + 2,
                             app.W - 52 - (6 + addrLabelW) - 4, addressH - 4)
  y += addressH
  if app.showSearch:
    result.searchRow = rect(0, y, app.W, searchH)
    result.searchInput = rect(6 + textWidth("Search:") + 10, y + 2,
                              app.W - 6 - (6 + textWidth("Search:") + 10), searchH - 4)
    y += searchH
  else:
    result.searchRow = rect(0, y, 0, 0)

  let bodyY = y
  let bodyH = app.H - y - statusH
  var x = 0
  if app.showTree:
    result.tree = rect(0, bodyY, app.treeWidth, bodyH)
    result.splitter = rect(app.treeWidth, bodyY, 5, bodyH)
    x = app.treeWidth + 5
  else:
    result.tree = rect(0, bodyY, 0, 0)
    result.splitter = rect(0, bodyY, 0, 0)
  result.list = rect(x, bodyY, app.W - x, bodyH)
  result.status = rect(0, app.H - statusH, app.W, statusH)

# ---------------------------------------------------------------------------
# view-model refresh
# ---------------------------------------------------------------------------

proc filteredItems(app: ExplorerApp): seq[FileItem] =
  result = @[]
  let q = app.search.text.strip().toLowerAscii
  for item in appState.items:
    if q.len > 0:
      if item.isParent:
        continue
      if not displayName(item).toLowerAscii.contains(q):
        continue
    result.add(item)

proc rebuildListItems(app: var ExplorerApp) =
  let filtered = app.filteredItems()
  var withParent: seq[FileItem] = @[]
  for item in filtered:
    if item.isParent:
      withParent.add(item)
  var rest: seq[FileItem] = @[]
  for item in filtered:
    if not item.isParent:
      rest.add(item)
  let sorted = sortedCopy(rest, app.list.sortKey, app.list.sortAsc)
  app.list.items = withParent & sorted
  app.list.pruneSelection()
  let r = app.computeLayout().list
  app.list.ensureVisible(max(0, r.w - 4 - 16), max(0, r.h - 4))
  app.list.clampScroll(max(0, r.w - 4 - 16), max(0, r.h - 4))

proc rebuildTreePreserving(app: var ExplorerApp) =
  var expandedPaths: seq[string] = @[]
  proc collect(node: TreeNode) =
    if node == nil:
      return
    if node.expanded and node.path.len > 0:
      expandedPaths.add(node.path)
    for child in node.children:
      collect(child)
  for root in app.tree.roots:
    collect(root)
  app.tree = TreeView(showHidden: appState.showHidden)
  app.tree.roots = buildRoots(appState.showHidden)
  for path in expandedPaths:
    discard app.tree.revealPath(path)
  discard app.tree.revealPath(appState.currentPath)
  app.tree.selectedPath = appState.currentPath

proc refreshAll(app: var ExplorerApp; reloadDir = true) =
  if reloadDir:
    appstatefile.refresh()
  app.tree.showHidden = appState.showHidden
  app.rebuildListItems()
  setWindowTitle(appState.currentPath)
  if app.address.text != appState.currentPath and app.focus != faAddress:
    app.address.setText(appState.currentPath)

proc afterNavigate(app: var ExplorerApp) =
  app.list.focusPath = if app.list.items.len > 0: app.list.items[0].name else: ""
  app.list.selected = @[]
  app.list.anchorPath = app.list.focusPath
  app.list.firstVisible = 0
  app.list.colScroll = 0
  if app.tree.revealPath(appState.currentPath):
    discard
  app.tree.selectedPath = appState.currentPath
  app.refreshAll()

proc navigateToReset(app: var ExplorerApp; path: string): bool =
  if navigateTo(path):
    app.refreshAll()
    app.afterNavigate()
    true
  else:
    false

# ---------------------------------------------------------------------------
# async work (paste / delete) — pure filesystem ops on a worker thread
# ---------------------------------------------------------------------------

proc pasteWork(items: seq[string]; moveIt: bool; dest: string): seq[string] =
  result = @[]
  for src in items:
    if not pathExists(src):
      result.add(src & ": no longer exists")
      continue
    let err = if moveIt: moveItemTo(src, dest) else: copyItem(src, dest)
    if err.len > 0:
      result.add(extractFilename(src) & ": " & err)

proc deleteWork(paths: seq[string]): seq[string] =
  result = @[]
  for p in paths:
    let err = deleteItem(p)
    if err.len > 0:
      result.add(extractFilename(p) & ": " & err)

proc startBusy(app: var ExplorerApp; label: string; flow: FlowVar[seq[string]]) =
  app.busyFlow = flow
  app.busyLabel = label
  app.busyActive = true

proc pollBusy(app: var ExplorerApp): bool =
  ## Returns true when a busy operation just finished.
  if not app.busyActive:
    return false
  if isReady(app.busyFlow):
    let errors = ^app.busyFlow
    app.busyActive = false
    app.busyLabel = ""
    app.rebuildTreePreserving()
    app.refreshAll()
    if errors.len > 0:
      app.dialog.openError(errors.join("\n"))
    return true
  false

# ---------------------------------------------------------------------------
# actions
# ---------------------------------------------------------------------------

proc actionTargets(app: ExplorerApp): seq[FileItem] =
  result = @[]
  for item in app.list.items:
    if item.name in app.list.selected and not item.isParent:
      result.add(item)
  if result.len == 0:
    let idx = app.list.focusIndex()
    if idx >= 0 and not app.list.items[idx].isParent:
      result.add(app.list.items[idx])

proc doBack(app: var ExplorerApp) =
  if goBack():
    app.refreshAll()
    app.afterNavigate()

proc doForward(app: var ExplorerApp) =
  if goForward():
    app.refreshAll()
    app.afterNavigate()

proc doUp(app: var ExplorerApp) =
  if goUp():
    app.refreshAll()
    app.afterNavigate()

proc doHome(app: var ExplorerApp) =
  if goHome():
    app.refreshAll()
    app.afterNavigate()

proc openItemAt(app: var ExplorerApp; idx: int) =
  if idx < 0 or idx >= app.list.items.len:
    return
  let item = app.list.items[idx]
  if item.isFolder:
    discard app.navigateToReset(item.name)
  else:
    let err = openItem(item.name)
    if err.len > 0:
      app.dialog.openError(
        "Could not open \"" & displayName(item) & "\".\n\n" & err)

proc openFocused(app: var ExplorerApp) =
  let targets = app.actionTargets()
  if targets.len > 0:
    for i, item in app.list.items:
      if item.name == targets[0].name:
        app.openItemAt(i)
        return
  app.openItemAt(app.list.focusIndex())

proc deleteSelected(app: var ExplorerApp) =
  if app.busyActive:
    return
  let targets = app.actionTargets()
  if targets.len == 0:
    return
  var msg =
    if targets.len == 1:
      "Delete this " & (if targets[0].isFolder: "folder" else: "file") &
        "?\n\n" & targets[0].name
    else:
      "Delete these " & $targets.len & " items?\n\n" & targets[0].name &
        (if targets.len > 1: "\n" & targets[1].name else: "") &
        (if targets.len > 2: "\n…" else: "")
  msg &= "\n\nThis cannot be undone."
  var paths: seq[string] = @[]
  for t in targets:
    paths.add(t.name)
  app.dialog.openConfirm(msg, paths)

proc startClipboard(app: var ExplorerApp; moveIt: bool) =
  let targets = app.actionTargets()
  if targets.len == 0:
    return
  appState.clipboard = @[]
  for t in targets:
    appState.clipboard.add(t.name)
  appState.clipboardMove = moveIt
  putClipboardText(appState.clipboard.join("\n"))

proc pasteClipboard(app: var ExplorerApp) =
  if app.busyActive or appState.clipboard.len == 0:
    return
  let dest = appState.currentPath
  let flow = spawn pasteWork(appState.clipboard, appState.clipboardMove, dest)
  let label = if appState.clipboardMove: "Moving…" else: "Copying…"
  if appState.clipboardMove:
    appState.clipboard = @[]
  app.startBusy(label, flow)

proc renameSelected(app: var ExplorerApp) =
  let targets = app.actionTargets()
  if targets.len != 1:
    return
  app.dialog.openInput("rename", "Rename", "New name:",
                       extractFilename(targets[0].name))
  app.dialog.purposePath = targets[0].name

proc createNewFolder(app: var ExplorerApp) =
  app.dialog.openInput("newfolder", "New Folder", "Folder name:", "")

proc createNewFile(app: var ExplorerApp) =
  app.dialog.openInput("newfile", "New File", "File name:", "")

proc showPropertiesForFocus(app: var ExplorerApp) =
  let targets = app.actionTargets()
  if targets.len > 0:
    app.dialog.openProperties(targets[0])
  else:
    let idx = app.list.focusIndex()
    if idx >= 0:
      app.dialog.openProperties(app.list.items[idx])

proc finishDialog(app: var ExplorerApp) =
  ## Runs after a dialog closed with a result.
  let d = app.dialog
  if d.result != "ok":
    return
  case d.closedKind
  of dkInput:
    let text = d.input.text.strip()
    case d.purpose
    of "rename":
      let err = renameItem(d.purposePath, text)
      if err.len > 0:
        app.dialog.openError(err)
      else:
        app.list.focusPath = parentDir(d.purposePath) / text
        app.list.selected = @[app.list.focusPath]
        app.rebuildTreePreserving()
        app.refreshAll()
    of "newfolder":
      let err = createFolder(appState.currentPath, text)
      if err.len > 0:
        app.dialog.openError(err)
      else:
        app.rebuildTreePreserving()
        app.refreshAll()
        app.list.focusPath = appState.currentPath / text
        app.list.selected = @[app.list.focusPath]
    of "newfolderIn":
      let err = createFolder(d.purposePath, text)
      if err.len > 0:
        app.dialog.openError(err)
      else:
        app.rebuildTreePreserving()
        app.refreshAll()
    of "newfile":
      let err = createEmptyFile(appState.currentPath, text)
      if err.len > 0:
        app.dialog.openError(err)
      else:
        app.refreshAll()
        app.list.focusPath = appState.currentPath / text
        app.list.selected = @[app.list.focusPath]
    of "openwith":
      let err = openWith(text, d.purposePath)
      if err.len > 0:
        app.dialog.openError(err)
    else:
      discard
  of dkConfirm:
    if d.purposePaths.len > 0:
      let flow = spawn deleteWork(d.purposePaths)
      app.startBusy("Deleting…", flow)
  of dkOptions:
    appState.showHidden = d.optHidden
    app.showTree = d.optTree
    app.rebuildTreePreserving()
    app.refreshAll()
  else:
    discard

# ---------------------------------------------------------------------------
# menus
# ---------------------------------------------------------------------------

proc mi(label, id: string; enabled = true; checked = false;
        radio = false; sep = false): MenuItem =
  MenuItem(label: label, id: id, enabled: enabled, checked: checked,
           radio: radio, separator: sep)

proc viewKindId(kind: ViewKind): string =
  case kind
  of vkLargeIcons: "view_large"
  of vkSmallIcons: "view_small"
  of vkList: "view_list"
  of vkDetails: "view_details"

proc buildMenus(app: ExplorerApp): seq[MenuDef] =
  let hasSel = app.actionTargets().len > 0
  let hasClip = appState.clipboard.len > 0
  result = @[
    MenuDef(label: "&File", items: @[
      mi("&New Folder…", "newfolder"),
      mi("New &File…", "newfile"),
      mi("", "", sep = true),
      mi("&Open", "open", enabled = hasSel),
      mi("Open &With…", "openwith", enabled = hasSel),
      mi("&Properties", "properties", enabled = hasSel),
      mi("", "", sep = true),
      mi("E&xit", "exit"),
    ]),
    MenuDef(label: "&Edit", items: @[
      mi("&Copy\tCtrl+C", "copy", enabled = hasSel),
      mi("C&ut\tCtrl+X", "cut", enabled = hasSel),
      mi("&Paste\tCtrl+V", "paste", enabled = hasClip),
      mi("", "", sep = true),
      mi("&Delete", "delete", enabled = hasSel),
      mi("&Rename\tF2", "rename", enabled = app.actionTargets().len == 1),
      mi("", "", sep = true),
      mi("Select &All\tCtrl+A", "selectall", enabled = app.list.items.len > 0),
    ]),
    MenuDef(label: "&View", items: @[
      mi("&Large Icons", "view_large", checked = app.list.kind == vkLargeIcons, radio = true),
      mi("&Small Icons", "view_small", checked = app.list.kind == vkSmallIcons, radio = true),
      mi("&List", "view_list", checked = app.list.kind == vkList, radio = true),
      mi("&Details", "view_details", checked = app.list.kind == vkDetails, radio = true),
      mi("", "", sep = true),
      mi("Sort by &Name", "sort_name", checked = app.list.sortKey == skName, radio = true),
      mi("Sort by &Size", "sort_size", checked = app.list.sortKey == skSize, radio = true),
      mi("Sort by &Type", "sort_type", checked = app.list.sortKey == skType, radio = true),
      mi("Sort by &Modified", "sort_date", checked = app.list.sortKey == skDate, radio = true),
      mi("", "", sep = true),
      mi("&Folders", "toggle_folders", checked = app.showTree),
      mi("Show &Hidden Files", "toggle_hidden", checked = appState.showHidden),
    ]),
    MenuDef(label: "&Go", items: @[
      mi("&Back\tAlt+Left", "back", enabled = appState.canGoBack),
      mi("&Forward\tAlt+Right", "forward", enabled = appState.canGoForward),
      mi("&Up\tAlt+Up", "up", enabled = parentPath(appState.currentPath).len > 0),
      mi("&Home", "home"),
      mi("&Root", "root"),
    ]),
    MenuDef(label: "Fa&vorites", items: @[
      mi("&Home", "fav:" & getHomeDir()),
      mi("&Root", "fav:/"),
    ]),
    MenuDef(label: "&Tools", items: @[
      mi("&Search…\tCtrl+F", "search"),
      mi("Folder &Options…", "options"),
    ]),
    MenuDef(label: "&Help", items: @[
      mi("&About FileMan", "about"),
    ]),
  ]
  # favorites section
  var favItems: seq[MenuItem] = @[
    mi("&Home", "fav:" & getHomeDir()),
    mi("&Root", "fav:/"),
  ]
  for p in app.favorites:
    favItems.add(mi(extractFilename(p) & "  (" & p & ")", "fav:" & p))
  favItems.add(mi("", "", sep = true))
  favItems.add(mi("&Add Current Folder", "fav_add"))
  result[4].items = favItems

proc buildContextMenu(app: ExplorerApp): seq[MenuItem] =
  let hasSel = app.actionTargets().len > 0
  let single = app.actionTargets().len == 1
  let focusItem = app.list.focusItem()
  result = @[
    mi("&Open", "open", enabled = hasSel),
    mi("Open &With…", "openwith",
       enabled = hasSel and not focusItem.isFolder),
    mi("", "", sep = true),
    mi("&Copy", "copy", enabled = hasSel),
    mi("C&ut", "cut", enabled = hasSel),
    mi("&Paste", "paste", enabled = appState.clipboard.len > 0),
    mi("", "", sep = true),
    mi("&Rename", "rename", enabled = single),
    mi("&Delete", "delete", enabled = hasSel),
    mi("", "", sep = true),
    mi("&Properties", "properties", enabled = hasSel),
    mi("", "", sep = true),
    mi("New &Folder…", "newfolder"),
    mi("New &File…", "newfile"),
    mi("", "", sep = true),
    mi("Select &All", "selectall", enabled = app.list.items.len > 0),
  ]

proc itemFromPath(path: string): FileItem =
  result = FileItem(name: path, isFolder: dirExists(path), size: -1)
  try:
    let info = getFileInfo(path, followSymlink = false)
    result.modified = info.lastWriteTime
    result.isSymlink = info.kind in {pcLinkToFile, pcLinkToDir}
    result.isExecutable =
      info.permissions * {fpUserExec, fpGroupExec, fpOthersExec} != {}
    if not result.isFolder:
      result.size = info.size
  except OSError:
    discard

proc runMenuAction(app: var ExplorerApp; id: string) =
  if id.len == 0:
    return
  if id.startsWith("fav:"):
    discard app.navigateToReset(id[4 .. ^1])
    return
  if id.startsWith("treeprops:"):
    let path = id[len("treeprops:") .. ^1]
    if path.len > 0:
      app.dialog.openProperties(itemFromPath(path))
    return
  if id.startsWith("treenewfolder:"):
    let path = id[len("treenewfolder:") .. ^1]
    if path.len > 0:
      app.dialog.openInput("newfolderIn", "New Folder", "Folder name:", "")
      app.dialog.purposePath = path
    return
  case id
  of "open":
    app.openFocused()
  of "openwith":
    let targets = app.actionTargets()
    if targets.len > 0 and not targets[0].isFolder:
      app.dialog.openInput("openwith", "Open With", "Command:", "")
      app.dialog.purposePath = targets[0].name
  of "copy":
    app.startClipboard(moveIt = false)
  of "cut":
    app.startClipboard(moveIt = true)
  of "paste":
    app.pasteClipboard()
  of "rename":
    app.renameSelected()
  of "delete":
    app.deleteSelected()
  of "properties":
    app.showPropertiesForFocus()
  of "newfolder":
    app.createNewFolder()
  of "newfile":
    app.createNewFile()
  of "selectall":
    app.list.selected = @[]
    for item in app.list.items:
      app.list.selected.add(item.name)
  of "exit":
    quit(0)
  of "back":
    app.doBack()
  of "forward":
    app.doForward()
  of "up":
    app.doUp()
  of "home":
    app.doHome()
  of "root":
    discard app.navigateToReset("/")
  of "view_large":
    app.list.kind = vkLargeIcons
    app.viewCombo.sel = 0
    app.list.firstVisible = 0
  of "view_small":
    app.list.kind = vkSmallIcons
    app.viewCombo.sel = 1
    app.list.firstVisible = 0
  of "view_list":
    app.list.kind = vkList
    app.viewCombo.sel = 2
    app.list.colScroll = 0
  of "view_details":
    app.list.kind = vkDetails
    app.viewCombo.sel = 3
    app.list.firstVisible = 0
  of "sort_name", "sort_size", "sort_type", "sort_date":
    let key =
      case id
      of "sort_name": skName
      of "sort_size": skSize
      of "sort_type": skType
      else: skDate
    if app.list.sortKey == key:
      app.list.sortAsc = not app.list.sortAsc
    else:
      app.list.sortKey = key
      app.list.sortAsc = true
    app.rebuildListItems()
  of "toggle_folders":
    app.showTree = not app.showTree
  of "toggle_hidden":
    appState.showHidden = not appState.showHidden
    app.rebuildTreePreserving()
    app.rebuildListItems()
  of "search":
    app.showSearch = true
    app.focus = faSearch
    app.search.selectAll()
  of "options":
    app.dialog.openOptions(appState.showHidden, app.showTree)
  of "about":
    app.dialog.openAbout()
  of "fav_add":
    app.addFavorite(appState.currentPath)
  else:
    discard

# ---------------------------------------------------------------------------
# drawing the main window
# ---------------------------------------------------------------------------

proc drawStatusBar(app: ExplorerApp; r: Rect) =
  etchedHLine(r.x, r.y, r.w)
  var folders = 0
  var files = 0
  for item in app.list.items:
    if item.isParent:
      continue
    if item.isFolder: inc folders
    else: inc files
  var panels: seq[tuple[label: string, w: int]] = @[]
  var left = $folders & " folders, " & $files & " files"
  if app.search.text.len > 0 and app.showSearch:
    left &= "  |  results for \"" & app.search.text & "\""
  panels.add((left, 0))
  let selItems = app.actionTargets()
  if app.busyActive:
    panels.add((app.busyLabel, 160))
  elif selItems.len > 0:
    var selSize: int64 = 0
    for it in selItems:
      if it.size > 0:
        selSize += it.size
    var mid = $selItems.len & " selected"
    if selSize > 0:
      mid &= " (" & humanSize(selSize) & ")"
    panels.add((mid, 170))
  let (total, free) = fileSystemFreeSpace(appState.currentPath)
  let right =
    if total > 0: humanSize(free) & " free of " & humanSize(total)
    else: ""
  panels.add((right, 190))

  var x = r.x + 3
  for i in 0 ..< panels.len:
    let (label, w) = panels[i]
    let pw =
      if i == 0: r.w - 3 - 170 - 190 - 8
      elif i == panels.len - 1: w
      else: w
    let pr = rect(x, r.y + 3, max(20, pw), r.h - 5)
    sunkenThin(pr)
    let fg = cText
    if i == panels.len - 1:
      let tw = textWidth(label)
      discard drawText(font, pr.x + pr.w - tw - 5, pr.y + 3, label, fg, cFace)
    else:
      discard drawText(font, pr.x + 5, pr.y + 3, label, fg, cFace)
    x += pw + 4

proc drawApp(app: var ExplorerApp) =
  let L = app.computeLayout()
  fillRect(rect(0, 0, app.W, app.H), cFace)

  # menu bar
  app.menubar.menus = app.buildMenus()
  app.menubar.drawMenuBar(L.menubar)

  # toolbar
  etchedHLine(L.toolbar.x, L.toolbar.y + L.toolbar.h - 1, L.toolbar.w)
  let backEnabled = appState.canGoBack
  let fwdEnabled = appState.canGoForward
  drawToolButton(L.backBtn, "Back", tkBack, enabled = backEnabled,
                 focused = app.focus == faList)
  drawToolButton(L.fwdBtn, "Forward", tkForward, enabled = fwdEnabled)
  drawToolButton(L.upBtn, "Up", tkUp,
                 enabled = parentPath(appState.currentPath).len > 0)
  drawToolButton(L.searchBtn, "Search", tkSearch, pressed = app.showSearch)
  drawToolButton(L.foldersBtn, "Folders", tkFolders, pressed = app.showTree)
  discard drawText(font, L.viewsLabel.x, L.viewsLabel.y, "Views:", cText, cFace)
  app.viewCombo.drawComboBox(L.viewCombo)

  # address bar
  discard drawText(font, L.addressLabel.x, L.addressLabel.y, "Address:", cText, cFace)
  app.address.drawTextInput(L.addressInput, app.focus == faAddress, app.caretOn)
  drawButton(L.goBtn, "Go", isDefault = app.focus == faAddress)

  # search row
  if app.showSearch:
    fillRect(L.searchRow, cFace)
    etchedHLine(L.searchRow.x, L.searchRow.y, L.searchRow.w)
    discard drawText(font, 6, L.searchRow.y + 5, "Search:", cText, cFace)
    app.search.drawTextInput(L.searchInput, app.focus == faSearch, app.caretOn)

  # tree pane
  if app.showTree:
    app.tree.drawTree(L.tree, app.focus == faTree)
    # splitter groove
    fillRect(L.splitter, cFace)
    vLine(L.splitter.x + 1, L.splitter.y, L.splitter.h, cHighlight)
    vLine(L.splitter.x + 3, L.splitter.y, L.splitter.h, cMidShadow)
    # grip dots pattern in the middle
    var gy = L.splitter.y + 8
    while gy < L.splitter.y + L.splitter.h - 8:
      drawPoint(L.splitter.x + 2, gy, cMidShadow)
      drawPoint(L.splitter.x + 2, gy + 1, cMidShadow)
      gy += 4

  # file list
  app.list.drawListView(L.list, app.focus == faList)

  # status bar
  app.drawStatusBar(L.status)

  # popups (menu bar dropdown / context menu / combo)
  if app.menubar.openIdx >= 0:
    app.menubar.popup.drawPopup()
  if app.contextPopup.open:
    app.contextPopup.drawPopup()
  if app.viewCombo.open:
    app.viewCombo.drawComboPopup(L.viewCombo)

  # cursor by hover region
  let mp = point(app.mouseX, app.mouseY)
  let newCursor =
    if app.busyActive and mp in L.list: curWait
    elif app.showTree and mp in L.splitter: curSizeWE
    elif mp in L.addressInput or (app.showSearch and mp in L.searchInput): curIbeam
    else: curDefault
  setCursor(newCursor)

  # modal dialog on top
  if app.dialog.kind != dkNone:
    app.dialog.drawDialog(app.caretOn)

  screen.refresh()

# ---------------------------------------------------------------------------
# event handling
# ---------------------------------------------------------------------------

proc setFocusArea(app: var ExplorerApp; area: FocusArea) =
  app.focus = area

proc treeKey(app: var ExplorerApp; e: Event): bool =
  ## Returns true when consumed.
  let rows = app.tree.flatten()
  if rows.len == 0:
    return false
  var cur = app.tree.rowOfPath(rows, app.tree.selectedPath)
  if cur < 0:
    cur = 0
  case e.key
  of KeyDown:
    let next = min(rows.len - 1, cur + 1)
    app.tree.selectedPath = rows[next].node.path
    if rows[next].node.path.len > 0:
      discard app.navigateToReset(rows[next].node.path)
    true
  of KeyUp:
    let next = max(0, cur - 1)
    app.tree.selectedPath = rows[next].node.path
    if rows[next].node.path.len > 0:
      discard app.navigateToReset(rows[next].node.path)
    true
  of KeyRight:
    let node = rows[cur].node
    if not node.expanded:
      app.tree.toggleExpanded(node)
    true
  of KeyLeft:
    let node = rows[cur].node
    if node.expanded:
      app.tree.toggleExpanded(node)
    elif cur > 0:
      var p = cur - 1
      while p > 0 and rows[p].depth >= rows[cur].depth:
        dec p
      app.tree.selectedPath = rows[p].node.path
      if rows[p].node.path.len > 0:
        discard app.navigateToReset(rows[p].node.path)
    true
  of KeyHome:
    app.tree.selectedPath = rows[0].node.path
    if rows[0].node.path.len > 0:
      discard app.navigateToReset(rows[0].node.path)
    true
  of KeyEnd:
    let last = rows[rows.len - 1]
    app.tree.selectedPath = last.node.path
    if last.node.path.len > 0:
      discard app.navigateToReset(last.node.path)
    true
  of KeyEnter:
    if rows[cur].node.path.len > 0:
      discard app.navigateToReset(rows[cur].node.path)
    true
  else:
    false

# type-ahead state (module globals, only used when list pane focused)
var
  taBuffer = ""
  taLastTick = 0

proc listTypeAhead(app: var ExplorerApp; ch: string) =
  let now = getTicks()
  if now - taLastTick > 800:
    taBuffer = ch
  else:
    taBuffer &= ch
  taLastTick = now
  var query = taBuffer
  if query.len > 1:
    var allSame = true
    for c in query:
      if c != query[0]:
        allSame = false
    if allSame:
      query = query[0 .. 0]
  let found = findNextByPrefix(app.list.items, app.list.focusIndex(), query)
  if found >= 0:
    app.list.selectSingle(found)
    let L = app.computeLayout()
    app.list.ensureVisible(max(0, L.list.w - 4 - 16), max(0, L.list.h - 4))

proc openMenuBarMenu(app: var ExplorerApp; idx: int) =
  app.menubar.menus = app.buildMenus()
  app.menubar.openMenu(idx)

proc activateMenuItem(app: var ExplorerApp; id: string) =
  app.menubar.closeMenu()
  app.contextPopup.open = false
  app.runMenuAction(id)

proc movePopupHighlight(pop: var PopupMenu; delta: int) =
  if pop.items.len == 0:
    return
  var idx = pop.highlight
  for _ in 0 ..< pop.items.len * 2 + 1:
    idx += delta
    if idx < 0:
      idx = pop.items.len - 1
    if idx >= pop.items.len:
      idx = 0
    if pop.items[idx].enabled and not pop.items[idx].separator:
      break
  pop.highlight = idx

proc highlightedPopupId(pop: PopupMenu): string =
  if pop.highlight >= 0 and pop.highlight < pop.items.len:
    result = pop.items[pop.highlight].id

# MenuBar neighbor helper (kept here to avoid editing menus.nim signatures)
proc openMenuNeighbor(mb: MenuBar; delta: int): int =
  let n = mb.menus.len
  result = ((mb.openIdx + delta) mod n + n) mod n

proc backEnabled(app: ExplorerApp): bool = appState.canGoBack
proc forwardEnabled(app: ExplorerApp): bool = appState.canGoForward

proc openContextMenuAt(app: var ExplorerApp) =
  let items = app.buildContextMenu()
  app.menubar.closeMenu()
  app.contextPopup.openPopupAt(items, app.mouseX, app.mouseY)

proc openTreeContextMenu(app: var ExplorerApp; node: TreeNode; p: Point) =
  let items: seq[MenuItem] = @[
    mi("&Open", "open"),
    mi("", "", sep = true),
    mi("&Properties", "treeprops:" & node.path, enabled = node.path.len > 0),
    mi("", "", sep = true),
    mi("New &Folder…", "treenewfolder:" & node.path,
       enabled = node.path.len > 0),
  ]
  app.contextPopup.openPopupAt(items, p.x, p.y)

proc handleMenuKey(app: var ExplorerApp; e: Event): bool =
  ## Keys while a menu popup is open. Returns true when consumed.
  let isBarMenu = app.menubar.openIdx >= 0
  if e.kind == KeyDownEvent:
    case e.key
    of KeyEsc:
      app.menubar.closeMenu()
      app.contextPopup.open = false
      return true
    of KeyUp:
      if AltPressed in e.mods:
        return false
      if isBarMenu:
        app.menubar.moveHighlight(-1)
      else:
        movePopupHighlight(app.contextPopup, -1)
      return true
    of KeyDown:
      if isBarMenu:
        app.menubar.moveHighlight(1)
      else:
        movePopupHighlight(app.contextPopup, 1)
      return true
    of KeyLeft:
      if isBarMenu:
        let n = app.menubar.openMenuNeighbor(-1)
        app.openMenuBarMenu(n)
        return true
      return false
    of KeyRight:
      if isBarMenu:
        let n = app.menubar.openMenuNeighbor(1)
        app.openMenuBarMenu(n)
        return true
      return false
    of KeyEnter:
      if isBarMenu:
        let id = app.menubar.highlightedId()
        app.activateMenuItem(id)
      else:
        let id = highlightedPopupId(app.contextPopup)
        app.menubar.closeMenu()
        app.contextPopup.open = false
        app.runMenuAction(id)
      return true
    else:
      if AltPressed in e.mods and e.key >= KeyA and e.key <= KeyZ:
        let ch = char(ord('a') + (ord(e.key) - ord(KeyA)))
        # popup mnemonic first, then bar switching
        let pop = if isBarMenu: app.menubar.popup else: app.contextPopup
        let hit = mnemonicInPopup(pop, ch)
        if hit >= 0:
          let id = pop.items[hit].id
          app.activateMenuItem(id)
          return true
        if isBarMenu:
          let barHit = mnemonicInBar(app.menubar, ch)
          if barHit >= 0:
            app.openMenuBarMenu(barHit)
            return true
      return false
  false

proc handleMouseDown(app: var ExplorerApp; e: Event) =
  let L = app.computeLayout()
  let p = point(e.x, e.y)

  # combo popup first
  if app.viewCombo.open:
    let hit = comboClickedItem(app.viewCombo, L.viewCombo, p)
    if hit >= 0:
      app.viewCombo.sel = hit
      app.viewCombo.open = false
      app.runMenuAction(viewKindId(
        case hit
        of 0: vkLargeIcons
        of 1: vkSmallIcons
        of 2: vkList
        else: vkDetails))
      return
    if p notin L.viewCombo:
      app.viewCombo.open = false
      return

  # open menus intercept mouse
  if app.menubar.openIdx >= 0:
    let hit = app.menubar.popup.popupItemAt(p)
    if hit >= 0:
      let id = app.menubar.popup.items[hit].id
      app.activateMenuItem(id)
      return
    let barHit = app.menubar.barItemAt(p)
    if barHit >= 0:
      app.openMenuBarMenu(barHit)
      return
    app.menubar.closeMenu()
    return

  if app.contextPopup.open:
    let hit = app.contextPopup.popupItemAt(p)
    if hit >= 0:
      let id = app.contextPopup.items[hit].id
      app.contextPopup.open = false
      app.runMenuAction(id)
      return
    app.contextPopup.open = false
    return

  if e.button != LeftButton and e.button != RightButton:
    return

  let ctrl = CtrlPressed in e.mods
  let shift = ShiftPressed in e.mods

  # menu bar
  if p in L.menubar and e.button == LeftButton:
    let idx = app.menubar.barItemAt(p)
    if idx >= 0:
      app.openMenuBarMenu(idx)
    else:
      app.menubar.closeMenu()
    return

  # address input
  if p in L.addressInput and e.button == LeftButton:
    app.focus = faAddress
    app.address.cursor = app.address.inputPosAtX(L.addressInput, p.x)
    app.address.clearSelection()
    return

  # search input
  if app.showSearch and p in L.searchInput and e.button == LeftButton:
    app.focus = faSearch
    app.search.cursor = app.search.inputPosAtX(L.searchInput, p.x)
    app.search.clearSelection()
    return

  # Go button
  if p in L.goBtn and e.button == LeftButton:
    let target = app.address.text.strip()
    if target.len > 0 and not app.navigateToReset(target):
      app.dialog.openError("Not a folder:\n" & target)
      app.address.setText(appState.currentPath)
    app.focus = faList
    return

  # toolbar buttons
  if e.button == LeftButton:
    if p in L.backBtn and backEnabled(app):
      app.doBack()
      app.focus = faList
      return
    if p in L.fwdBtn and forwardEnabled(app):
      app.doForward()
      app.focus = faList
      return
    if p in L.upBtn:
      app.doUp()
      app.focus = faList
      return
    if p in L.searchBtn:
      app.showSearch = not app.showSearch
      if app.showSearch:
        app.focus = faSearch
      else:
        app.focus = faList
      return
    if p in L.foldersBtn:
      app.showTree = not app.showTree
      return
    if p in L.viewCombo:
      app.viewCombo.open = not app.viewCombo.open
      app.viewCombo.highlight = app.viewCombo.sel
      return

  # splitter drag start
  if app.showTree and p in L.splitter and e.button == LeftButton:
    app.splitterDrag = true
    return

  # tree pane
  if app.showTree and p in L.tree:
    app.focus = faTree
    # scrollbar inside tree
    let sb = app.tree.scrollBar
    if sb.thumbRect.w > 0 and (p in sb.upRect or p in sb.downRect or
        p in sb.thumbRect or p.x >= L.tree.x + L.tree.w - 18):
      let act = scrollBarHit(sb, p)
      case act
      of saStepUp:
        app.tree.scrollTop = max(0, app.tree.scrollTop - 1)
        app.treeScrollHeld = -1
      of saStepDown:
        app.tree.scrollTop += 1
        app.treeScrollHeld = 1
      of saPageUp:
        app.tree.scrollTop = max(0, app.tree.scrollTop - 10)
      of saPageDown:
        app.tree.scrollTop += 10
      else:
        discard
      return
    # rows
    for row in app.tree.rows:
      if row.rect.w > 0 and p in row.boxRect:
        app.tree.toggleExpanded(row.node)
        return
      if row.rect.w > 0 and p in row.rect:
        app.tree.selectedPath = row.node.path
        if e.button == RightButton:
          if row.node.path.len > 0:
            discard app.navigateToReset(row.node.path)
          app.openTreeContextMenu(row.node, p)
        elif row.node.path.len > 0:
          discard app.navigateToReset(row.node.path)
        return
    return

  # file list
  if p in L.list:
    app.focus = faList
    let act = app.list.handleMouseDown(L.list, p, e.button, e.clicks, ctrl, shift)
    case act
    of laOpen:
      app.openFocused()
    of laSortBy:
      let col = app.list.sortColHit
      let key = [skName, skType, skSize, skDate][col]
      if app.list.sortKey == key:
        app.list.sortAsc = not app.list.sortAsc
      else:
        app.list.sortKey = key
        app.list.sortAsc = true
      app.rebuildListItems()
    of laContextMenu:
      app.openContextMenuAt()
    else:
      discard
    return

proc handleKeyDown(app: var ExplorerApp; e: Event)

proc handleEvent(app: var ExplorerApp; e: Event) =
  case e.kind
  of MouseMoveEvent:
    app.mouseX = e.x
    app.mouseY = e.y
    if app.splitterDrag:
      let L = app.computeLayout()
      discard L
      app.treeWidth = clamp(e.x, 110, max(110, app.W - 260))
  of MouseDownEvent:
    app.mouseX = e.x
    app.mouseY = e.y
    if e.button == LeftButton:
      app.mouseDown = true
    if app.dialog.kind != dkNone:
      discard app.dialog.handleDialogMouse(e)
      return
    app.handleMouseDown(e)
  of MouseUpEvent:
    app.mouseX = e.x
    app.mouseY = e.y
    app.mouseDown = false
    app.splitterDrag = false
    app.list.handleMouseUp()
    app.treeScrollHeld = 0
  of MouseWheelEvent:
    let L = app.computeLayout()
    let mp = point(app.mouseX, app.mouseY)
    if mp in L.list:
      app.list.handleWheel(e.y, max(0, L.list.w - 4 - 16), max(0, L.list.h - 4))
      app.focus = faList
    elif app.showTree and mp in L.tree:
      app.tree.scrollTop = clamp(app.tree.scrollTop - e.y * 3, 0, high(int) div 4)
  of WindowMetricsEvent, WindowResizeEvent:
    app.W = e.x
    app.H = e.y
    setWinSize(app.W, app.H)
  of WindowCloseEvent, QuitEvent:
    quit(0)
  of TextInputEvent:
    if app.dialog.kind != dkNone:
      discard app.dialog.handleDialogKey(e)
      return
    var s = ""
    for c in e.text:
      if c == '\0':
        break
      s.add(c)
    if s.len == 0:
      return
    case app.focus
    of faAddress:
      app.address.inputHandleText(s)
    of faSearch:
      app.search.inputHandleText(s)
      app.refreshAll(reloadDir = false)
    of faList:
      if s != " ":
        app.listTypeAhead(s)
    of faTree:
      discard
  of KeyDownEvent:
    app.handleKeyDown(e)
  else:
    discard

proc focusNextArea(app: var ExplorerApp; dir: int) =
  let order = [faList, faTree, faAddress, faSearch]
  var idx = 0
  for i, a in order:
    if a == app.focus:
      idx = i
  var nextIdx = ((idx + dir) mod order.len + order.len) mod order.len
  # skip tree when hidden, skip search when row hidden
  for _ in 0 ..< order.len:
    let cand = order[nextIdx]
    if cand == faTree and not app.showTree:
      nextIdx = (nextIdx + dir + order.len) mod order.len
      continue
    if cand == faSearch and not app.showSearch:
      nextIdx = (nextIdx + dir + order.len) mod order.len
      continue
    break
  app.focus = order[nextIdx]
  if app.focus == faAddress:
    app.address.selectAll()
  elif app.focus == faSearch:
    app.search.selectAll()

proc handleKeyDown(app: var ExplorerApp; e: Event) =
  # dialog has priority
  if app.dialog.kind != dkNone:
    discard app.dialog.handleDialogKey(e)
    return

  # open menus consume keys first (arrows/esc/enter/mnemonics)
  if app.menubar.openIdx >= 0 or app.contextPopup.open:
    if app.handleMenuKey(e):
      return

  let ctrl = CtrlPressed in e.mods
  let alt = AltPressed in e.mods
  let shift = ShiftPressed in e.mods

  # global ctrl shortcuts (work from any pane except text-field editing
  # clipboard keys, which the text inputs own)
  if ctrl:
    case e.key
    of KeyL:
      app.focus = faAddress
      app.address.setText(appState.currentPath)
      app.address.selectAll()
      return
    of KeyF:
      app.showSearch = true
      app.focus = faSearch
      app.search.selectAll()
      return
    of KeyT:
      if not app.busyActive:
        app.createNewFolder()
      return
    else:
      discard

  if e.key == KeyF6:
    app.focusNextArea(if shift: -1 else: 1)
    return
  if e.key == KeyF5:
    app.refreshAll()
    return
  if e.key == KeyTab:
    app.focusNextArea(if shift: -1 else: 1)
    return

  # alt navigation + menu mnemonics (any pane)
  if alt:
    case e.key
    of KeyLeft:
      app.doBack()
      return
    of KeyRight:
      app.doForward()
      return
    of KeyUp:
      app.doUp()
      return
    of KeyHome:
      app.doHome()
      return
    else:
      if e.key >= KeyA and e.key <= KeyZ:
        let ch = char(ord('a') + (ord(e.key) - ord(KeyA)))
        let barHit = mnemonicInBar(app.menubar, ch)
        if barHit >= 0 and app.focus != faAddress and app.focus != faSearch:
          app.openMenuBarMenu(barHit)
          return
        return
      return

  # text inputs own the rest of the keys while focused
  case app.focus
  of faAddress:
    if e.key == KeyEnter:
      let target = app.address.text.strip()
      if target.len > 0 and not app.navigateToReset(target):
        app.dialog.openError("Not a folder:\n" & target)
        app.address.setText(appState.currentPath)
      app.focus = faList
      return
    if e.key == KeyEsc:
      app.address.setText(appState.currentPath)
      app.focus = faList
      return
    discard app.address.inputHandleKey(e)
    return
  of faSearch:
    if e.key == KeyEsc:
      app.search.setText("")
      app.showSearch = false
      app.focus = faList
      app.refreshAll(reloadDir = false)
      return
    if e.key == KeyEnter:
      if app.list.items.len > 0:
        app.list.selectSingle(0)
        app.openItemAt(0)
      return
    discard app.search.inputHandleKey(e)
    return
  of faTree:
    discard app.treeKey(e)
    return
  of faList:
    discard

  # list pane keys
  if ctrl:
    case e.key
    of KeyC:
      app.startClipboard(moveIt = false)
      return
    of KeyX:
      app.startClipboard(moveIt = true)
      return
    of KeyV:
      app.pasteClipboard()
      return
    of KeyA:
      app.list.selected = @[]
      for item in app.list.items:
        app.list.selected.add(item.name)
      return
    else:
      return

  if e.key == KeyEnter and alt:
    app.showPropertiesForFocus()
    return

  case e.key
  of KeyDelete:
    app.deleteSelected()
    return
  of KeyF2:
    app.renameSelected()
    return
  of KeyBackspace:
    app.doUp()
    return
  else:
    discard

  let L = app.computeLayout()
  let act = app.list.handleListKey(e, max(0, L.list.w - 4 - 16),
                                   max(0, L.list.h - 4))
  if act == laOpen:
    app.openFocused()

proc main() =
  var startPath = ""
  if paramCount() >= 1:
    startPath = paramStr(1)
  initState(startPath)

  var app = ExplorerApp()
  app.W = 1024
  app.H = 680
  app.showTree = true
  app.treeWidth = 210
  app.tree.showHidden = appState.showHidden
  app.tree.roots = buildRoots(appState.showHidden)
  discard app.tree.revealPath(appState.currentPath)
  app.tree.selectedPath = appState.currentPath
  app.list.kind = vkDetails
  app.list.sortKey = skName
  app.list.sortAsc = true
  app.viewCombo.items = @["Large Icons", "Small Icons", "List", "Details"]
  app.viewCombo.sel = 3
  app.loadFavorites()
  app.address.setText(appState.currentPath)
  app.search.placeholder = ""
  app.address.placeholder = ""
  app.focus = faList

  let created = createWindow(app.W, app.H)
  app.W = created.width
  app.H = created.height
  setWinSize(app.W, app.H)
  ensureFonts()
  setWindowTitle(appState.currentPath)

  app.menubar.menus = app.buildMenus()
  app.refreshAll()
  app.afterNavigate()

  var running = true
  while running:
    var e = default Event
    let got = waitEvent(e, 50)
    if got:
      app.handleEvent(e)
      var e2 = default Event
      while pollEvent(e2):
        app.handleEvent(e2)

    # dialog just closed?
    if app.dialog.kind == dkNone and app.dialog.result.len > 0:
      app.finishDialog()
      app.dialog.result = ""

    # busy operation finished?
    discard app.pollBusy()

    # caret blink (500 ms)
    let now = getTicks()
    if now - app.lastCaretTick > 500:
      app.lastCaretTick = now
      app.caretOn = not app.caretOn

    # scrollbar hold-repeat
    if app.list.heldScrollDir != 0 and now - app.lastScrollRepeat > 70:
      app.lastScrollRepeat = now
      let L = app.computeLayout()
      app.list.scrollStep(max(0, L.list.w - 4 - 16), max(0, L.list.h - 4),
                         app.list.heldScrollDir)
    if app.treeScrollHeld != 0 and now - app.lastScrollRepeat > 70:
      app.lastScrollRepeat = now
      app.tree.scrollTop = max(0, app.tree.scrollTop + app.treeScrollHeld)

    # thumb dragging follows the mouse
    if app.list.draggingThumb:
      let L = app.computeLayout()
      app.list.handleThumbDrag(L.list, app.mouseY)

    app.drawApp()

  shutdown()

main()
