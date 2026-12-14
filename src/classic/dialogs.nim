## Classic modal dialogs drawn as centered panels on the main window
## (uirelays has a single window; dialogs are modal overlays).
## The app reads `result`/fields after the dialog closes and performs
## the filesystem operation itself.

import uirelays
import std/[os, strutils, times]
import theme
import widgets
import icons
import fmlogic

type
  DialogKind* = enum
    dkNone, dkInput, dkConfirm, dkError, dkAbout, dkProperties, dkOptions

  Dialog* = object
    kind*: DialogKind
    title*: string
    rect*: Rect
    # dkInput
    prompt*: string
    input*: TextInput
    # dkConfirm / dkError / dkAbout
    message*: string
    # routing back to the app
    purpose*: string
    purposePath*: string
    purposePaths*: seq[string]
    result*: string          ## "ok", "cancel", "" while open
    closedKind*: DialogKind  ## kind at close time (kind is reset to dkNone)
    # dkProperties
    propItem*: FileItem
    propTab*: int
    propTabRects*: seq[Rect]
    propPerms*: set[FilePermission]
    propIsDir*: bool
    propIsLink*: bool
    propLinkTarget*: string
    # dkOptions
    optHidden*: bool
    optTree*: bool
    optDirty*: bool
    okRect*: Rect
    cancelRect*: Rect
    closeRect*: Rect

proc dialogSize(d: Dialog): tuple[w, h: int] =
  case d.kind
  of dkInput: (380, 140)
  of dkConfirm: (380, 150)
  of dkError: (380, 150)
  of dkAbout: (340, 170)
  of dkProperties: (420, 280)
  of dkOptions: (340, 150)
  of dkNone: (0, 0)

proc centerRect(w, h: int): Rect =
  rect((winW - w) div 2, (winH - h) div 2, w, h)

proc openInput*(d: var Dialog; purpose, title, prompt, initial: string) =
  d.kind = dkInput
  d.title = title
  d.prompt = prompt
  d.purpose = purpose
  d.result = ""
  d.input.setText(initial)
  d.input.selectAll()

proc openConfirm*(d: var Dialog; message: string; paths: seq[string]) =
  d.kind = dkConfirm
  d.title = "FileMan"
  d.message = message
  d.purposePaths = paths
  d.result = ""

proc openError*(d: var Dialog; message: string) =
  d.kind = dkError
  d.title = "FileMan"
  d.message = message
  d.result = ""

proc openAbout*(d: var Dialog) =
  d.kind = dkAbout
  d.title = "About FileMan"
  d.result = ""

proc openProperties*(d: var Dialog; item: FileItem) =
  d.kind = dkProperties
  d.title = "Properties"
  d.propItem = item
  d.propTab = 0
  d.result = ""
  d.propIsDir = dirExists(item.name)
  d.propIsLink = symlinkExists(item.name)
  d.propLinkTarget = if d.propIsLink: linkTarget(item.name) else: ""
  try:
    d.propPerms = getFileInfo(item.name, followSymlink = false).permissions
  except OSError:
    d.propPerms = {}

proc openOptions*(d: var Dialog; showHidden, showTree: bool) =
  d.kind = dkOptions
  d.title = "Folder Options"
  d.optHidden = showHidden
  d.optTree = showTree
  d.optDirty = false
  d.result = ""

proc closeDialog*(d: var Dialog; result: string) =
  d.result = result
  d.closedKind = d.kind
  d.kind = dkNone

# ---------------------------------------------------------------------------
# drawing helpers
# ---------------------------------------------------------------------------

proc drawDialogFrame(d: var Dialog): Rect =
  ## Returns the interior rect (below the title bar).
  let (w, h) = dialogSize(d)
  let r = centerRect(w, h)
  # shadow
  fillRect(rect(r.x + 3, r.y + 3, r.w, r.h), cMidShadow)
  raisedRect(r)
  fillRect(rect(r.x + 2, r.y + 2, r.w - 4, r.h - 4), cFace)
  # title bar
  let tb = rect(r.x + 2, r.y + 2, r.w - 4, 18)
  fillRect(tb, cTitleBar)
  discard drawText(fontBold, tb.x + 4, tb.y + 2, d.title,
                   cSelectionText, cTitleBar)
  # close box (decorative for modal dialogs is avoided: no buttons here;
  # Esc and Cancel close. But classic dialogs have an X — draw it and let
  # the app hit-test it as "cancel".)
  let xr = rect(tb.x + tb.w - 16, tb.y + 1, 14, 16)
  raisedRect(xr)
  discard drawText(fontBold, xr.x + 3, xr.y + 1, "x", cText, cFace)
  d.closeRect = xr
  result = rect(r.x + 2, r.y + 20, r.w - 4, r.h - 22)

proc wrappedLines(text: string; maxW: int): seq[string] =
  result = @[]
  for para in text.split('\n'):
    if para.len == 0:
      result.add("")
      continue
    var rest = para
    while rest.len > 0:
      if textWidth(rest) <= maxW:
        result.add(rest)
        break
      var cut = rest.len
      while cut > 0 and textWidth(rest[0 ..< cut]) > maxW:
        dec cut
      let sp = rest[0 ..< cut].rfind(' ')
      if sp > 0:
        result.add(rest[0 ..< sp])
        rest = rest[sp + 1 .. ^1]
      else:
        result.add(rest[0 ..< cut])
        rest = rest[cut .. ^1]

proc drawIconBadge(x, y: int; kind: char) =
  # classic message icon: blue circle with white marking (drawn, no emoji)
  const ringOffs = [
    (8,-9),(11,-8),(13,-5),(14,-1),(14,2),(13,6),(11,9),(8,10),
    (4,9),(1,6),(0,2),(0,-1),(1,-5),(4,-8)]
  for i in 0 ..< ringOffs.len:
    let (dx, dy) = ringOffs[i]
    fillRect(rect(x + 8 + dx * 2, y + 9 + dy, 2, 2), color(0, 0, 192))
  let tx = x + 10
  let ty = y + 4
  if kind == '?':
    discard drawText(fontBold, tx, ty, "?", cSelectionText, color(0, 0, 192))
  else:
    discard drawText(fontBold, tx, ty, "!", cSelectionText, color(0, 0, 192))

proc itemTypeName(item: FileItem): string =
  if item.isSymlink and item.isFolder: "Folder link"
  elif item.isSymlink: "Shortcut"
  elif item.isFolder: "File Folder"
  elif item.isExecutable: "Application"
  else: "File"

proc propRows(d: Dialog; x, y, w: int): int =
  ## Draws label/value rows for General tab; returns next y.
  var cy = y
  proc row(key, value: string) =
    discard drawText(font, x, cy, key, cText, cFace)
    discard drawText(font, x + 130, cy, truncateText(value, w - 136), cText, cFace)
    cy += lineHeight() + 4

  let item = d.propItem
  row("Type:", itemTypeName(item))
  row("Location:", parentDir(item.name))
  if d.propIsDir:
    var filesSize: int64 = 0
    var count = 0
    try:
      for entry in listEntries(item.name, showHidden = true):
        inc count
        if not entry.isFolder and entry.size > 0:
          filesSize += entry.size
    except OSError:
      discard
    row("Contains:", $count & " items (" & humanSize(filesSize) & " in files)")
  else:
    row("Size:", humanSize(item.size) & "  (" & $item.size & " bytes)")
  if item.modified != fromUnix(0):
    row("Modified:", item.modified.format("yyyy-MM-dd HH:mm:ss"))
  if d.propIsLink:
    row("Target type:", if dirExists(item.name): "Folder" else: "File")
    row("Link target:", d.propLinkTarget)
  row("Attributes:", permissionString(d.propPerms, d.propIsDir))
  cy


proc drawSecurityTab(d: Dialog; x, y, w: int) =
  var cy = y
  discard drawText(fontBold, x, cy, "Permissions (read-only)", cText, cFace)
  cy += lineHeight() + 8
  let groups = ["Owner", "Group", "Others"]
  let trip: array[3, tuple[r, w, x: FilePermission]] = [
    (fpUserRead, fpUserWrite, fpUserExec),
    (fpGroupRead, fpGroupWrite, fpGroupExec),
    (fpOthersRead, fpOthersWrite, fpOthersExec)]
  for gi in 0 ..< 3:
    discard drawText(font, x, cy, groups[gi] & ":", cText, cFace)
    let (rp, wp, xp) = trip[gi]
    drawCheckBox(rect(x + 130, cy - 2, 90, 16), "Read", rp in d.propPerms, enabled = false)
    drawCheckBox(rect(x + 230, cy - 2, 90, 16), "Write", wp in d.propPerms, enabled = false)
    drawCheckBox(rect(x + 330, cy - 2, 90, 16), "Execute", xp in d.propPerms, enabled = false)
    cy += lineHeight() + 8

proc drawDialog*(d: var Dialog; caretOn: bool) =
  if d.kind == dkNone:
    return
  let inner = d.drawDialogFrame()
  d.rect = rect(inner.x - 2, inner.y - 20, inner.w + 4, inner.h + 22)

  case d.kind
  of dkInput:
    discard drawText(font, inner.x + 10, inner.y + 8, d.prompt, cText, cFace)
    d.input.drawTextInput(
      rect(inner.x + 10, inner.y + 28, inner.w - 20, 22), true, caretOn)
    let by = inner.y + inner.h - 34
    let bw = 84
    let bx = inner.x + inner.w - 10 - bw * 2 - 8
    drawButton(rect(bx, by, bw, 24), "OK", isDefault = true, focused = true)
    drawButton(rect(bx + bw + 8, by, bw, 24), "Cancel")
    d.okRect = rect(bx, by, bw, 24)
    d.cancelRect = rect(bx + bw + 8, by, bw, 24)
  of dkConfirm:
    drawIconBadge(inner.x + 12, inner.y + 10, '?')
    var ly = inner.y + 12
    for line in wrappedLines(d.message, inner.w - 90):
      discard drawText(font, inner.x + 70, ly, line, cText, cFace)
      ly += lineHeight() + 2
    let by = inner.y + inner.h - 34
    let bw = 84
    let bx = inner.x + inner.w - 10 - bw * 2 - 8
    drawButton(rect(bx, by, bw, 24), "Yes", isDefault = true, focused = true)
    drawButton(rect(bx + bw + 8, by, bw, 24), "No")
    d.okRect = rect(bx, by, bw, 24)
    d.cancelRect = rect(bx + bw + 8, by, bw, 24)
  of dkError:
    drawIconBadge(inner.x + 12, inner.y + 10, '!')
    var ly = inner.y + 12
    for line in wrappedLines(d.message, inner.w - 90):
      discard drawText(font, inner.x + 70, ly, line, cText, cFace)
      ly += lineHeight() + 2
    let by = inner.y + inner.h - 34
    let bw = 84
    let bx = inner.x + inner.w - 10 - bw
    drawButton(rect(bx, by, bw, 24), "OK", isDefault = true, focused = true)
    d.okRect = rect(bx, by, bw, 24)
    d.cancelRect = rect(0, 0, 0, 0)
  of dkAbout:
    drawIcon(icFolder, inner.x + 14, inner.y + 12, 32)
    var ly = inner.y + 14
    for line in wrappedLines(
        "FileMan 0.3.0\n\nClassic Windows 2000-style file manager.\n" &
        "Written in Nim with the uirelays library (X11 backend).\n\n" &
        "Lightweight. No Electron. No bloat.", inner.w - 80):
      discard drawText(font, inner.x + 60, ly, line, cText, cFace)
      ly += lineHeight() + 2
    let by = inner.y + inner.h - 34
    let bw = 84
    let bx = inner.x + inner.w - 10 - bw
    drawButton(rect(bx, by, bw, 24), "OK", isDefault = true, focused = true)
    d.okRect = rect(bx, by, bw, 24)
    d.cancelRect = rect(0, 0, 0, 0)
  of dkProperties:
    discard drawText(fontBold, inner.x + 10, inner.y + 6,
                     displayName(d.propItem), cText, cFace)
    let tabsR = rect(inner.x + 8, inner.y + 26, inner.w - 16, inner.h - 26 - 40)
    d.propTabRects = drawTabControl(tabsR, @["General", "Security"], d.propTab)
    let body = rect(tabsR.x + 4, tabsR.y + lineHeight() + 9, tabsR.w - 8, tabsR.h - lineHeight() - 20)
    if d.propTab == 0:
      discard propRows(d, body.x + 8, body.y + 8, body.w - 16)
    else:
      drawSecurityTab(d, body.x + 8, body.y + 8, body.w - 16)
    let by = inner.y + inner.h - 34
    let bw = 84
    let bx = inner.x + inner.w - 10 - bw
    drawButton(rect(bx, by, bw, 24), "OK", isDefault = true, focused = true)
    d.okRect = rect(bx, by, bw, 24)
    d.cancelRect = rect(0, 0, 0, 0)
  of dkOptions:
    drawCheckBox(rect(inner.x + 12, inner.y + 14, inner.w - 24, 18),
                 "Show hidden files", d.optHidden, focused = true)
    drawCheckBox(rect(inner.x + 12, inner.y + 38, inner.w - 24, 18),
                 "Show folders pane", d.optTree)
    let by = inner.y + inner.h - 34
    let bw = 84
    let bx = inner.x + inner.w - 10 - bw * 2 - 8
    drawButton(rect(bx, by, bw, 24), "OK", isDefault = true, focused = true)
    drawButton(rect(bx + bw + 8, by, bw, 24), "Cancel")
    d.okRect = rect(bx, by, bw, 24)
    d.cancelRect = rect(bx + bw + 8, by, bw, 24)
  of dkNone:
    discard

# Dialog button rects are stored on the Dialog during draw (see below).

proc handleDialogMouse*(d: var Dialog; e: Event): bool =
  ## Returns true when the event was consumed by the dialog.
  if d.kind == dkNone:
    return false
  let p = point(e.x, e.y)
  if e.kind == MouseDownEvent and e.button == LeftButton:
    if p in d.closeRect:
      d.closeDialog("cancel")
      return true
    if p in d.okRect:
      d.closeDialog("ok")
      return true
    if d.cancelRect.w > 0 and p in d.cancelRect:
      d.closeDialog("cancel")
      return true
    if d.kind == dkInput:
      # click inside the text field: place cursor
      let inputR = rect(d.rect.x + 12, d.rect.y + 48, d.rect.w - 24, 22)
      if p in inputR:
        d.input.cursor = d.input.inputPosAtX(inputR, p.x)
        d.input.clearSelection()
        return true
    if d.kind == dkProperties:
      for i, tr in d.propTabRects:
        if p in tr:
          d.propTab = i
          return true
    if d.kind == dkOptions:
      let r1 = rect(d.rect.x + 12, d.rect.y + 34, d.rect.w - 24, 18)
      let r2 = rect(d.rect.x + 12, d.rect.y + 58, d.rect.w - 24, 18)
      if p in r1:
        d.optHidden = not d.optHidden
        d.optDirty = true
        return true
      if p in r2:
        d.optTree = not d.optTree
        d.optDirty = true
        return true
    return true  # modal: swallow clicks outside controls
  false

proc handleDialogKey*(d: var Dialog; e: Event): bool =
  ## Returns true when consumed. Text editing keys go to the input
  ## field for dkInput; Enter/Esc are dialog-level everywhere.
  if d.kind == dkNone:
    return false
  if e.kind == TextInputEvent and d.kind == dkInput:
    var s = ""
    for c in e.text:
      if c == '\0':
        break
      s.add(c)
    if s.len > 0:
      d.input.inputHandleText(s)
    return true
  if e.kind != KeyDownEvent:
    return false
  if e.key == KeyEsc:
    d.closeDialog("cancel")
    return true
  if e.key == KeyTab:
    return true
  if e.key == KeyEnter:
    d.closeDialog("ok")
    return true
  if d.kind == dkInput:
    return d.input.inputHandleKey(e)
  false

proc inputTextOf*(d: Dialog): string =
  d.input.text
