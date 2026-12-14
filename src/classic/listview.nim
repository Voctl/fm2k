## Classic Explorer list view: Details / Small Icons / Large Icons / List.
## Sorting (folders first), multi-selection (click, Ctrl+click, Shift
## range, Ctrl+A), keyboard navigation by view kind, classic header
## buttons and scroll bars. The app owns the item list and operations;
## this widget reports intents (open, sort, context menu, selection).

import uirelays
import std/[algorithm, strutils, times]
import theme
import icons
import widgets
import fmlogic

type
  ViewKind* = enum
    vkDetails, vkSmallIcons, vkLargeIcons, vkList

  SortKey* = enum
    skName, skSize, skType, skDate

  ListAction* = enum
    laNone, laOpen, laSortBy, laContextMenu, laSelectionChanged

  ListView* = object
    kind*: ViewKind
    sortKey*: SortKey
    sortAsc*: bool
    items*: seq[FileItem]          ## sorted view items (parent ".." first)
    focusPath*: string
    anchorPath*: string
    selected*: seq[string]         ## selected full paths
    firstVisible*: int             ## details/small/large: first visible item
                                   ## index (icons: first visible row is
                                   ## derived); list view: first column*rows
    colScroll*: int                ## vkList: first visible column
    headerRects*: seq[Rect]
    itemRects*: seq[Rect]          ## per item index, from last draw
    scrollBar*: ScrollBar
    sortColHit*: int               ## column index of last header click
    menuPoint*: Point
    draggingThumb*: bool
    thumbGrabOff*: int
    heldScrollDir*: int          ## -1 = up arrow held, +1 = down held, 0 = none

const
  headerH = 19
  rowH = 18
  smallCellW = 176
  smallCellH = 19
  largeCellW = 104
  largeCellH = 104
  listColW = 190

proc typeNameOf(item: FileItem): string =
  if item.isSymlink and item.isFolder: "Folder link"
  elif item.isSymlink: "Shortcut"
  elif item.isFolder: "File Folder"
  elif item.isExecutable: "Application"
  else:
    let lower = item.name.toLowerAscii
    if lower.endsWith(".txt") or lower.endsWith(".md") or lower.endsWith(".log"):
      "Text Document"
    elif lower.endsWith(".nim") or lower.endsWith(".c") or lower.endsWith(".h"):
      "Source File"
    elif lower.endsWith(".png") or lower.endsWith(".jpg") or lower.endsWith(".jpeg") or
        lower.endsWith(".gif") or lower.endsWith(".bmp"):
      "Image"
    elif lower.endsWith(".zip") or lower.endsWith(".tar") or lower.endsWith(".gz"):
      "Compressed Folder"
    elif lower.endsWith(".html") or lower.endsWith(".htm"):
      "HTML Document"
    else: "File"

proc sortCompare(a, b: FileItem; key: SortKey; asc: bool): int =
  # folders first (both directions), then key, then name
  if a.isFolder != b.isFolder:
    return if a.isFolder: -1 else: 1
  var c = 0
  case key
  of skName:
    let an = displayName(a).toLowerAscii
    let bn = displayName(b).toLowerAscii
    c = if an < bn: -1 elif an > bn: 1 else: 0
  of skSize:
    let asz = if a.isFolder: 0 else: a.size
    let bsz = if b.isFolder: 0 else: b.size
    c = if asz < bsz: -1 elif asz > bsz: 1 else: 0
  of skType:
    let at = typeNameOf(a)
    let bt = typeNameOf(b)
    c = if at < bt: -1 elif at > bt: 1 else: 0
  of skDate:
    if a.modified < b.modified: c = -1
    elif a.modified > b.modified: c = 1
  if c == 0 and key != skName:
    let an = displayName(a).toLowerAscii
    let bn = displayName(b).toLowerAscii
    c = if an < bn: -1 elif an > bn: 1 else: 0
  if asc: c else: -c

proc sortedCopy*(items: seq[FileItem]; key: SortKey; asc: bool): seq[FileItem] =
  result = @[]
  for item in items:
    if not item.isParent:
      result.add(item)
  result.sort(proc(a, b: FileItem): int = sortCompare(a, b, key, asc))
  for item in items:
    if item.isParent:
      result.insert(item, 0)
      break

proc focusIndex*(lv: ListView): int =
  result = -1
  if lv.focusPath.len == 0:
    return
  for i, item in lv.items:
    if item.name == lv.focusPath:
      return i

proc focusItem*(lv: ListView): FileItem =
  let idx = lv.focusIndex()
  if idx >= 0 and idx < lv.items.len:
    result = lv.items[idx]
  else:
    result = FileItem(name: "")

proc anchorIndex*(lv: ListView): int =
  result = lv.focusIndex()
  for i, item in lv.items:
    if item.name == lv.anchorPath:
      return i

proc isSelected*(lv: ListView; item: FileItem): bool =
  item.name in lv.selected

proc selectSingle*(lv: var ListView; idx: int) =
  if idx >= 0 and idx < lv.items.len:
    lv.selected = @[lv.items[idx].name]
    lv.focusPath = lv.items[idx].name
    lv.anchorPath = lv.items[idx].name

proc selectRange*(lv: var ListView; a, b: int) =
  if lv.items.len == 0:
    return
  let lo = clamp(min(a, b), 0, lv.items.len - 1)
  let hi = clamp(max(a, b), 0, lv.items.len - 1)
  lv.selected = @[]
  for i in lo .. hi:
    lv.selected.add(lv.items[i].name)
  lv.focusPath = lv.items[b].name

proc toggleSelected*(lv: var ListView; idx: int) =
  if idx < 0 or idx >= lv.items.len:
    return
  let path = lv.items[idx].name
  if path in lv.selected:
    var kept: seq[string] = @[]
    for p in lv.selected:
      if p != path:
        kept.add(p)
    lv.selected = kept
  else:
    lv.selected.add(path)
  lv.focusPath = path

proc pruneSelection*(lv: var ListView) =
  var kept: seq[string] = @[]
  for p in lv.selected:
    for item in lv.items:
      if item.name == p:
        kept.add(p)
        break
  lv.selected = kept
  if lv.focusIndex() < 0:
    lv.focusPath = if lv.items.len > 0: lv.items[0].name else: ""
  if lv.selected.len == 0 and lv.items.len > 0:
    lv.selected = @[lv.focusPath]
    lv.anchorPath = lv.focusPath

# ---------------------------------------------------------------------------
# geometry
# ---------------------------------------------------------------------------

proc iconCols(lv: ListView; innerW: int): int =
  case lv.kind
  of vkDetails: 1
  of vkSmallIcons: max(1, innerW div smallCellW)
  of vkLargeIcons: max(1, innerW div largeCellW)
  of vkList: 1

proc visibleRowsFor(lv: ListView; innerH: int): int =
  case lv.kind
  of vkDetails: max(1, (innerH - headerH) div rowH)
  of vkSmallIcons: max(1, innerH div smallCellH)
  of vkLargeIcons: max(1, innerH div largeCellH)
  of vkList: max(1, innerH div rowH)

proc ensureVisible*(lv: var ListView; innerW, innerH: int) =
  let idx = lv.focusIndex()
  if idx < 0:
    return
  case lv.kind
  of vkDetails, vkSmallIcons, vkLargeIcons:
    let cols = lv.iconCols(innerW)
    let vis = lv.visibleRowsFor(innerH)
    let row = idx div cols
    let firstRow = lv.firstVisible div max(1, cols)
    if row < firstRow:
      lv.firstVisible = row * cols
    elif row >= firstRow + vis:
      lv.firstVisible = (row - vis + 1) * cols
  of vkList:
    let rows = lv.visibleRowsFor(innerH)
    let col = idx div max(1, rows)
    let visCols = max(1, innerW div listColW)
    if col < lv.colScroll:
      lv.colScroll = col
    elif col >= lv.colScroll + visCols:
      lv.colScroll = col - visCols + 1
    lv.firstVisible = lv.colScroll * rows

proc clampScroll*(lv: var ListView; innerW, innerH: int) =
  case lv.kind
  of vkDetails, vkSmallIcons, vkLargeIcons:
    let cols = lv.iconCols(innerW)
    let visRows = lv.visibleRowsFor(innerH)
    let maxFirst = max(0, ((lv.items.len + cols - 1) div cols) - visRows) * cols
    lv.firstVisible = clamp(lv.firstVisible, 0, maxFirst)
  of vkList:
    let rows = lv.visibleRowsFor(innerH)
    let totalCols = (lv.items.len + rows - 1) div rows
    let visCols = max(1, innerW div listColW)
    lv.colScroll = clamp(lv.colScroll, 0, max(0, totalCols - visCols))
    lv.firstVisible = lv.colScroll * rows

# ---------------------------------------------------------------------------
# drawing
# ---------------------------------------------------------------------------

proc drawSortArrow(x, y: int; asc: bool) =
  # small filled triangle, 7px wide
  if asc:
    drawLine(x, y + 5, x + 6, y + 5, cText)
    drawLine(x + 1, y + 4, x + 5, y + 4, cText)
    drawLine(x + 2, y + 3, x + 4, y + 3, cText)
    drawPoint(x + 3, y + 2, cText)
  else:
    drawPoint(x + 3, y + 5, cText)
    drawLine(x + 2, y + 4, x + 4, y + 4, cText)
    drawLine(x + 1, y + 3, x + 5, y + 3, cText)
    drawLine(x, y + 2, x + 6, y + 2, cText)

proc columnLayout(lv: ListView; innerW: int): tuple[nameW, typeX, sizeX, dateX: int] =
  let sizeW = 78
  let typeW = 118
  let dateW = 132
  let dateX = innerW - dateW
  let sizeX = dateX - sizeW - 6
  let typeX = sizeX - typeW - 6
  let nameW = max(60, typeX - 26)
  (nameW, typeX, sizeX, dateX)

proc itemFont(item: FileItem): Font =
  if item.isSymlink: fontItalic
  else: font

proc drawDetails(lv: var ListView; r: Rect; focused: bool) =
  let inner = rect(r.x + 2, r.y + 2, r.w - 4 - 16, r.h - 4)
  let (nameW, typeX, sizeX, dateX) = columnLayout(lv, inner.w)
  lv.headerRects = @[
    rect(inner.x, inner.y, nameW + 22, headerH),
    rect(inner.x + typeX, inner.y, 118, headerH),
    rect(inner.x + sizeX, inner.y, 78, headerH),
    rect(inner.x + dateX, inner.y, 132, headerH)]

  # header buttons
  let headers = ["Name", "Type", "Size", "Modified"]
  for i, hr in lv.headerRects:
    raisedThin(hr)
    fillRect(rect(hr.x + 1, hr.y + 1, hr.w - 2, hr.h - 2), cFace)
    let isSortCol = ord(lv.sortKey) == i
    discard drawText(if isSortCol: fontBold else: font,
                     hr.x + 4, hr.y + 3, headers[i],
                     if isSortCol: cText else: cText, cFace)
    if isSortCol:
      drawSortArrow(hr.x + hr.w - 12, hr.y + 6, lv.sortAsc)

  let vis = lv.visibleRowsFor(r.h - 4)
  let baseY = inner.y + headerH
  setClipRect(rect(inner.x, baseY, inner.w, r.h - 4 - headerH))
  for vi in 0 ..< vis:
    let idx = lv.firstVisible + vi
    if idx >= lv.items.len:
      break
    let item = lv.items[idx]
    let y = baseY + vi * rowH
    let rowR = rect(inner.x, y, inner.w, rowH)
    let sel = lv.isSelected(item)
    var f = itemFont(item)
    if sel:
      fillRect(rowR, cSelection)
    drawIcon(iconKindFor(item), inner.x + 3, y + 1, 16, item.isSymlink)
    let ty = y + 2
    let fg = if sel: cSelectionText else: cText
    let bgc = if sel: cSelection else: cWindow
    discard drawText(f, inner.x + 24, ty,
                     truncateText(displayName(item), nameW - 4), fg, bgc)
    discard drawText(font, inner.x + typeX, ty, typeNameOf(item), fg, bgc)
    let sizeStr = if item.isFolder: "" else: humanSize(item.size)
    let sw = measureText(font, sizeStr).w
    discard drawText(font, inner.x + sizeX + 78 - sw, ty, sizeStr, fg, bgc)
    let dateStr =
      if item.isParent or item.modified == fromUnix(0): ""
      else: item.modified.format("yyyy-MM-dd HH:mm")
    discard drawText(font, inner.x + dateX, ty, dateStr, fg, bgc)
    if lv.items[idx].name == lv.focusPath and focused:
      let nameEnd = inner.x + 24 +
        min(nameW, measureText(f, displayName(item)).w) + 2
      dottedRect(rect(inner.x + 1, y + 1, nameEnd - inner.x - 1, rowH - 3))
    lv.itemRects[idx] = rowR
  setClipRect(rect(0, 0, winW, winH))

proc drawIconCell(lv: var ListView; idx: int; cell: Rect; focused: bool) =
  let item = lv.items[idx]
  let sel = lv.isSelected(item)
  if sel:
    fillRect(rect(cell.x + 1, cell.y + 1, cell.w - 2, cell.h - 2), cSelection)
  let fg = if sel: cSelectionText else: cText
  let bgc = if sel: cSelection else: cWindow
  let f = itemFont(item)
  case lv.kind
  of vkSmallIcons, vkList:
    drawIcon(iconKindFor(item), cell.x + 3, cell.y + 1, 16, item.isSymlink)
    discard drawText(f, cell.x + 23, cell.y + 2,
                     truncateText(displayName(item), cell.w - 27), fg, bgc)
    if item.name == lv.focusPath and focused:
      let nameW = min(cell.w - 24, measureText(f, displayName(item)).w)
      dottedRect(rect(cell.x + 1, cell.y + 1, 21 + nameW + 2, cell.h - 3))
  of vkLargeIcons:
    drawIcon(iconKindFor(item), cell.x + (cell.w - 32) div 2, cell.y + 6, 32,
             item.isSymlink)
    # name wrapped to two centered lines
    var lines: seq[string] = @[]
    let nameMaxW = cell.w - 8
    let full = displayName(item)
    if measureText(f, full).w <= nameMaxW:
      lines.add(full)
    else:
      var first = full
      while first.len > 0 and measureText(f, first).w > nameMaxW:
        first.setLen(first.len - 1)
      let sp = first.rfind(' ')
      if sp > 0:
        first.setLen(sp)
      lines.add(first)
      lines.add(truncateEllipsis(full[first.len .. ^1].strip(), nameMaxW))
    var ly = cell.y + 44
    for line in lines:
      let tw = measureText(f, line).w
      discard drawText(f, cell.x + (cell.w - tw) div 2, ly, line, fg, bgc)
      ly += lineHeight()
    if item.name == lv.focusPath and focused:
      dottedRect(rect(cell.x + 2, cell.y + 2, cell.w - 4, cell.h - 4))
  else:
    discard

proc drawIcons(lv: var ListView; r: Rect; focused: bool) =
  let inner = rect(r.x + 2, r.y + 2, r.w - 4 - 16, r.h - 4)
  let cellW = if lv.kind == vkLargeIcons: largeCellW else: smallCellW
  let cellH = if lv.kind == vkLargeIcons: largeCellH else: smallCellH
  let cols = max(1, inner.w div cellW)
  let visRows = lv.visibleRowsFor(r.h - 4)
  setClipRect(inner)
  for vi in 0 ..< visRows * cols:
    let idx = lv.firstVisible + vi
    if idx >= lv.items.len:
      break
    let cx = inner.x + (vi mod cols) * cellW
    let cy = inner.y + (vi div cols) * cellH
    let cell = rect(cx, cy, cellW, cellH)
    lv.itemRects[idx] = cell
    lv.drawIconCell(idx, cell, focused)
  setClipRect(rect(0, 0, winW, winH))

proc drawListLayout(lv: var ListView; r: Rect; focused: bool) =
  let inner = rect(r.x + 2, r.y + 2, r.w - 4 - 16, r.h - 4)
  let rows = lv.visibleRowsFor(r.h - 4)
  let colsVisible = max(1, inner.w div listColW)
  setClipRect(inner)
  for ci in 0 ..< colsVisible:
    let col = lv.colScroll + ci
    for ri in 0 ..< rows:
      let idx = col * rows + ri
      if idx >= lv.items.len:
        break
      let cell = rect(inner.x + ci * listColW, inner.y + ri * rowH,
                     listColW, rowH)
      lv.itemRects[idx] = cell
      lv.drawIconCell(idx, cell, focused)
  setClipRect(rect(0, 0, winW, winH))

proc drawListView*(lv: var ListView; r: Rect; focused: bool) =
  sunkenRect(r)
  fillRect(rect(r.x + 2, r.y + 2, r.w - 4, r.h - 4), cWindow)
  lv.itemRects = newSeq[Rect](lv.items.len)
  lv.headerRects = @[]

  let innerW = r.w - 4 - 16
  let innerH = r.h - 4
  lv.clampScroll(innerW, innerH)

  case lv.kind
  of vkDetails: lv.drawDetails(r, focused)
  of vkSmallIcons, vkLargeIcons: lv.drawIcons(r, focused)
  of vkList: lv.drawListLayout(r, focused)

  # scrollbar (not for vkList; it scrolls horizontally with the wheel)
  if lv.kind != vkList:
    let (totalUnits, visUnits) =
      if lv.kind == vkDetails:
        (lv.items.len, lv.visibleRowsFor(innerH))
      else:
        let cellW = if lv.kind == vkLargeIcons: largeCellW else: smallCellW
        let cols = max(1, innerW div cellW)
        ((lv.items.len + cols - 1) div cols, lv.visibleRowsFor(innerH))
    let firstUnit =
      if lv.kind == vkDetails: lv.firstVisible
      else:
        let cellW = if lv.kind == vkLargeIcons: largeCellW else: smallCellW
        let cols = max(1, innerW div cellW)
        lv.firstVisible div cols
    var sb: ScrollBar
    sb.total = totalUnits
    sb.visible = visUnits
    sb.first = firstUnit
    drawScrollBar(sb, rect(r.x + r.w - 16, r.y + 2, 14, r.h - 4))
    lv.scrollBar = sb

# ---------------------------------------------------------------------------
# mouse
# ---------------------------------------------------------------------------

proc hitScrollbar(lv: ListView; p: Point): ScrollAction =
  if lv.kind == vkList:
    return saNone
  if p in lv.scrollBar.upRect or p in lv.scrollBar.thumbRect or
      p in lv.scrollBar.downRect or
      (p.x >= lv.scrollBar.thumbRect.x and
       p.x < lv.scrollBar.thumbRect.x + 16):
    return scrollBarHit(lv.scrollBar, p)
  saNone

proc applyScrollUnit(lv: var ListView; innerW, innerH: int; unit: int) =
  if lv.kind == vkList:
    return
  let cols =
    if lv.kind == vkDetails: 1
    else:
      let cellW = if lv.kind == vkLargeIcons: largeCellW else: smallCellW
      max(1, innerW div cellW)
  lv.firstVisible = unit * cols
  lv.clampScroll(innerW, innerH)

proc handleMouseDown*(lv: var ListView; r: Rect; p: Point;
                      button: MouseButton; clicks: int;
                      ctrl, shift: bool): ListAction =
  result = laNone
  let innerW = r.w - 4 - 16
  let innerH = r.h - 4

  # details header sort clicks
  if lv.kind == vkDetails and p in rect(r.x + 2, r.y + 2, innerW, headerH):
    for i, hr in lv.headerRects:
      if p in hr:
        lv.sortColHit = i
        return laSortBy

  # scrollbar
  if button == LeftButton:
    let act = lv.hitScrollbar(p)
    case act
    of saStepUp:
      lv.heldScrollDir = -1
      lv.applyScrollUnit(innerW, innerH,
        (if lv.kind == vkDetails: lv.firstVisible
         else: lv.firstVisible div max(1, lv.iconCols(innerW))) - 1)
    of saStepDown:
      lv.heldScrollDir = 1
      lv.applyScrollUnit(innerW, innerH,
        (if lv.kind == vkDetails: lv.firstVisible
         else: lv.firstVisible div max(1, lv.iconCols(innerW))) + 1)
    of saPageUp:
      let vis = lv.visibleRowsFor(innerH)
      let cur =
        if lv.kind == vkDetails: lv.firstVisible
        else: lv.firstVisible div max(1, lv.iconCols(innerW))
      lv.applyScrollUnit(innerW, innerH, cur - vis)
    of saPageDown:
      let vis = lv.visibleRowsFor(innerH)
      let cur =
        if lv.kind == vkDetails: lv.firstVisible
        else: lv.firstVisible div max(1, lv.iconCols(innerW))
      lv.applyScrollUnit(innerW, innerH, cur + vis)
    of saThumbHit:
      lv.draggingThumb = true
      lv.thumbGrabOff = p.y - lv.scrollBar.thumbRect.y
    of saNone:
      discard
    if act != saNone:
      return

  # item hit
  var idx = -1
  for i, ir in lv.itemRects:
    if ir.w > 0 and p in ir:
      idx = i
      break
  if idx < 0:
    return

  if button == RightButton:
    if not lv.isSelected(lv.items[idx]):
      lv.selectSingle(idx)
    lv.focusPath = lv.items[idx].name
    lv.menuPoint = p
    return laContextMenu

  if button != LeftButton:
    return

  if ctrl:
    lv.toggleSelected(idx)
  elif shift:
    lv.selectRange(lv.anchorIndex(), idx)
  else:
    lv.selectSingle(idx)
  result = laSelectionChanged
  if clicks >= 2:
    result = laOpen

proc handleMouseUp*(lv: var ListView) =
  lv.draggingThumb = false
  lv.heldScrollDir = 0

proc scrollStep*(lv: var ListView; innerW, innerH: int; dir: int) =
  ## One scrollbar arrow step in `dir` (-1 up, +1 down); used for key-hold repeat.
  if lv.kind == vkList:
    return
  let cur =
    if lv.kind == vkDetails: lv.firstVisible
    else: lv.firstVisible div max(1, lv.iconCols(innerW))
  lv.applyScrollUnit(innerW, innerH, cur + dir)

proc handleThumbDrag*(lv: var ListView; r: Rect; mouseY: int) =
  if not lv.draggingThumb:
    return
  let innerW = r.w - 4 - 16
  let innerH = r.h - 4
  let trackY = r.y + 2 + 16
  let trackH = r.h - 4 - 32
  let totalUnits =
    if lv.kind == vkDetails: lv.items.len
    else:
      let cols = lv.iconCols(innerW)
      (lv.items.len + cols - 1) div cols
  let visUnits = lv.visibleRowsFor(innerH)
  var sb = lv.scrollBar
  let thumb = scrollThumbOf(sb, rect(0, trackY, 14, trackH))
  if totalUnits > visUnits:
    let span = max(1, trackH - thumb.h)
    let num = clamp(mouseY - trackY - lv.thumbGrabOff, 0, span)
    let first = (totalUnits - visUnits) * num div span
    lv.applyScrollUnit(innerW, innerH, first)

proc handleWheel*(lv: var ListView; delta: int; innerW, innerH: int) =
  ## delta > 0 scrolls up (towards the top).
  let step = 3
  if lv.kind == vkList:
    lv.colScroll = clamp(lv.colScroll - delta, 0, 100000)
    lv.firstVisible = lv.colScroll * lv.visibleRowsFor(innerH)
    lv.clampScroll(innerW, innerH)
    return
  let cols =
    if lv.kind == vkDetails: 1
    else: lv.iconCols(innerW)
  lv.firstVisible -= delta * step * cols
  lv.clampScroll(innerW, innerH)

# ---------------------------------------------------------------------------
# keyboard
# ---------------------------------------------------------------------------

proc moveBy*(lv: var ListView; delta: int; extend: bool;
             innerW, innerH: int) =
  if lv.items.len == 0:
    return
  let cur = lv.focusIndex()
  let target = clamp(cur + delta, 0, lv.items.len - 1)
  if extend:
    lv.selectRange(lv.anchorIndex(), target)
  else:
    lv.selectSingle(target)
  lv.ensureVisible(innerW, innerH)

proc handleListKey*(lv: var ListView; e: Event; innerW, innerH: int): ListAction =
  ## Handles list navigation keys. Returns laOpen on Enter.
  ## Caller handles clipboard/delete/rename/F-keys before calling this
  ## for navigation keys, or afterwards when this returns laNone for
  ## non-navigation keys.
  result = laNone
  let extend = ShiftPressed in e.mods
  let cols =
    if lv.kind == vkDetails: 1
    elif lv.kind == vkSmallIcons: lv.iconCols(innerW)
    elif lv.kind == vkLargeIcons: lv.iconCols(innerW)
    else: lv.visibleRowsFor(innerH)  # vkList: down = next in column
  case e.key
  of KeyUp:
    lv.moveBy(-cols, extend, innerW, innerH)
    result = laSelectionChanged
  of KeyDown:
    lv.moveBy(cols, extend, innerW, innerH)
    result = laSelectionChanged
  of KeyLeft:
    if lv.kind == vkDetails:
      result = laSelectionChanged
    else:
      let step = if lv.kind == vkList: cols else: 1
      lv.moveBy(-step, extend, innerW, innerH)
      result = laSelectionChanged
  of KeyRight:
    if lv.kind == vkDetails:
      result = laSelectionChanged
    else:
      let step = if lv.kind == vkList: cols else: 1
      lv.moveBy(step, extend, innerW, innerH)
      result = laSelectionChanged
  of KeyHome:
    lv.moveBy(-high(int) div 4, extend, innerW, innerH)
    result = laSelectionChanged
  of KeyEnd:
    lv.moveBy(high(int) div 4, extend, innerW, innerH)
    result = laSelectionChanged
  of KeyPageUp:
    let visRows = lv.visibleRowsFor(innerH)
    let step =
      if lv.kind == vkList: visRows
      else: cols * visRows
    lv.moveBy(-step, extend, innerW, innerH)
    result = laSelectionChanged
  of KeyPageDown:
    let visRows = lv.visibleRowsFor(innerH)
    let step =
      if lv.kind == vkList: visRows
      else: cols * visRows
    lv.moveBy(step, extend, innerW, innerH)
    result = laSelectionChanged
  of KeySpace:
    let idx = lv.focusIndex()
    if idx >= 0:
      lv.toggleSelected(idx)
    result = laSelectionChanged
  of KeyEnter:
    result = laOpen
  else:
    discard
