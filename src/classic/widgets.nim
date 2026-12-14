## Reusable classic Win98/2000 controls drawn with uirelays primitives.
## Immediate-mode style: the app passes layout rects in, widgets draw
## and report hit results through their state objects.

import uirelays
import std/unicode
import theme
import icons

# ---------------------------------------------------------------------------
# buttons
# ---------------------------------------------------------------------------

proc drawButton*(r: Rect; label: string; enabled = true; pressed = false;
                 focused = false; isDefault = false; underlineIdx = -1) =
  if pressed:
    # sunken reverse bevel
    fillRect(r, cFace)
    hLine(r.x, r.y, r.w, cMidShadow)
    vLine(r.x, r.y, r.h, cMidShadow)
    hLine(r.x + 1, r.y + 1, r.w - 2, cDarkShadow)
    vLine(r.x + 1, r.y + 1, r.h - 2, cDarkShadow)
    hLine(r.x, r.y + r.h - 1, r.w, cHighlight)
    vLine(r.x + r.w - 1, r.y, r.h, cHighlight)
  else:
    raisedRect(r)
  if isDefault and not pressed:
    # thick dark frame of the default push button
    hLine(r.x - 1, r.y - 1, r.w + 2, cText)
    hLine(r.x - 1, r.y + r.h, r.w + 2, cText)
    vLine(r.x - 1, r.y - 1, r.h + 2, cText)
    vLine(r.x + r.w, r.y - 1, r.h + 2, cText)

  let off = if pressed: 1 else: 0
  let tw = textWidth(label)
  let lh = lineHeight()
  let tx = r.x + max(0, (r.w - tw) div 2) + off
  let ty = r.y + max(0, (r.h - lh) div 2) + off
  if enabled:
    if underlineIdx >= 0:
      underlinedText(tx, ty, label, underlineIdx, cText, cFace)
    else:
      discard drawText(font, tx, ty, label, cText, cFace)
  else:
    engravedText(tx, ty, label)

  if focused and enabled:
    dottedRect(rect(r.x + 3, r.y + 3, r.w - 6, r.h - 6))

type
  ToolIcon* = enum
    tkNone, tkBack, tkForward, tkUp, tkSearch, tkFolders

proc drawToolIcon(kind: ToolIcon, x, y: int, enabled: bool) =
  let arrowColor =
    if enabled: color(32, 96, 200)
    else: cMidShadow
  case kind
  of tkBack: drawArrowGlyph(x, y, -1, arrowColor)
  of tkForward: drawArrowGlyph(x, y, 1, arrowColor)
  of tkUp:
    drawIcon(icFolder, x, y, 16)
    drawArrowGlyph(x + 6, y + 4, 2, arrowColor)
  of tkSearch:
    drawMagnifierGlyph(x, y, if enabled: cText else: cMidShadow)
  of tkFolders:
    drawTreeGlyph(x, y)
  of tkNone: discard

proc drawToolButton*(r: Rect; label: string; icon: ToolIcon;
                    enabled = true; pressed = false; hover = false;
                    focused = false) =
  ## Flat toolbar button: border only on hover/press (classic style).
  if pressed:
    sunkenThin(rect(r.x, r.y, r.w, r.h))
    fillRect(rect(r.x + 1, r.y + 1, r.w - 2, r.h - 2), color(210, 210, 210))
  elif hover and enabled:
    raisedThin(r)
  elif focused:
    raisedThin(r)

  let hasIcon = icon != tkNone
  let iconW = if hasIcon: 18 else: 0
  let tw = textWidth(label)
  var totalW = tw + iconW
  if hasIcon and label.len > 0:
    totalW += 4
  var tx = r.x + max(0, (r.w - totalW) div 2)
  let off = if pressed: 1 else: 0
  tx += off
  let ty = r.y + max(1, (r.h - lineHeight()) div 2) + off
  if hasIcon:
    drawToolIcon(icon, tx, ty, enabled)
    tx += iconW + 4
  if label.len > 0:
    if enabled:
      discard drawText(font, tx, ty, label, cText, cFace)
    else:
      engravedText(tx, ty, label)
  if focused and enabled:
    dottedRect(rect(r.x + 3, r.y + 3, r.w - 6, r.h - 6))

# ---------------------------------------------------------------------------
# single-line text input
# ---------------------------------------------------------------------------

type
  TextInput* = object
    text*: string
    cursor*: int       ## rune index
    selStart*: int     ## rune index, <= selEnd when selection non-empty
    selEnd*: int
    viewStart*: int    ## first visible rune index (updated by draw)
    placeholder*: string

proc runeLenOf(s: string): int =
  var n = 0
  for _ in s.runes:
    inc n
  n

proc runeSlice(s: string; a, b: int): string =
  ## runes[a ..< b]
  var idx = 0
  for r in s.runes:
    if idx >= a and idx < b:
      result.add($r)
    inc idx

proc runeWidthOf(s: string; fromRune, toRune: int): int =
  measureText(font, runeSlice(s, fromRune, toRune)).w

proc inputText*(ti: TextInput): seq[Rune] =
  var rs: seq[Rune] = @[]
  for r in ti.text.runes:
    rs.add(r)
  rs

proc setText*(ti: var TextInput; s: string) =
  ti.text = s
  ti.cursor = runeLenOf(s)
  ti.selStart = ti.cursor
  ti.selEnd = ti.cursor
  ti.viewStart = 0

proc selectAll*(ti: var TextInput) =
  ti.selStart = 0
  ti.selEnd = runeLenOf(ti.text)
  ti.cursor = ti.selEnd

proc clearSelection*(ti: var TextInput) =
  ti.selStart = ti.cursor
  ti.selEnd = ti.cursor

proc deleteSelection(ti: var TextInput): bool =
  ## Deletes selected runes. Returns true when something was deleted.
  if ti.selStart == ti.selEnd:
    return false
  let lo = min(ti.selStart, ti.selEnd)
  let hi = max(ti.selStart, ti.selEnd)
  ti.text = runeSlice(ti.text, 0, lo) & runeSlice(ti.text, hi, runeLenOf(ti.text))
  ti.cursor = lo
  ti.clearSelection()
  true

proc insertText(ti: var TextInput; s: string) =
  discard ti.deleteSelection()
  let lo = min(ti.cursor, runeLenOf(ti.text))
  ti.text = runeSlice(ti.text, 0, lo) & s & runeSlice(ti.text, lo, runeLenOf(ti.text))
  ti.cursor = lo + runeLenOf(s)
  ti.clearSelection()

proc inputHandleText*(ti: var TextInput; s: string) =
  ## Handles printable text input (TextInputEvent payload).
  var clean = ""
  for r in s.runes:
    if r.uint32 >= 32 and r.uint32 != 127:
      clean.add($r)
  if clean.len > 0:
    ti.insertText(clean)

proc inputHandleKey*(ti: var TextInput; e: Event): bool =
  ## Handles editing keys. Returns true when the key was consumed.
  let n = runeLenOf(ti.text)
  let ctrl = CtrlPressed in e.mods
  if ctrl:
    case e.key
    of KeyA:
      ti.selectAll()
      return true
    of KeyC:
      let lo = min(ti.selStart, ti.selEnd)
      let hi = max(ti.selStart, ti.selEnd)
      if hi > lo:
        putClipboardText(runeSlice(ti.text, lo, hi))
      return true
    of KeyX:
      let lo = min(ti.selStart, ti.selEnd)
      let hi = max(ti.selStart, ti.selEnd)
      if hi > lo:
        putClipboardText(runeSlice(ti.text, lo, hi))
        discard ti.deleteSelection()
      return true
    of KeyV:
      let clip = getClipboardText()
      if clip.len > 0:
        ti.insertText(clip)
      return true
    else:
      return false
  case e.key
  of KeyLeft:
    if ti.selStart != ti.selEnd:
      ti.cursor = min(ti.selStart, ti.selEnd)
    else:
      ti.cursor = max(0, ti.cursor - 1)
    ti.clearSelection()
    true
  of KeyRight:
    if ti.selStart != ti.selEnd:
      ti.cursor = max(ti.selStart, ti.selEnd)
    else:
      ti.cursor = min(n, ti.cursor + 1)
    ti.clearSelection()
    true
  of KeyHome:
    ti.cursor = 0
    ti.clearSelection()
    true
  of KeyEnd:
    ti.cursor = n
    ti.clearSelection()
    true
  of KeyBackspace:
    if not ti.deleteSelection() and ti.cursor > 0:
      let lo = ti.cursor - 1
      ti.text = runeSlice(ti.text, 0, lo) & runeSlice(ti.text, ti.cursor, n)
      ti.cursor = lo
      ti.clearSelection()
    true
  of KeyDelete:
    if not ti.deleteSelection() and ti.cursor < n:
      ti.text = runeSlice(ti.text, 0, ti.cursor) &
        runeSlice(ti.text, ti.cursor + 1, n)
      ti.clearSelection()
    true
  else:
    false

proc inputPosAtX*(ti: TextInput; r: Rect; x: int): int =
  ## Rune index for a click at window x (inside the input rect).
  let innerX = r.x + 3
  let n = runeLenOf(ti.text)
  var acc = 0
  result = n
  let start = ti.viewStart
  var rel = x - innerX
  if rel < 0:
    return start
  for i in start ..< n:
    let rw = runeWidthOf(ti.text, i, i + 1)
    if rel < acc + rw div 2:
      return i
    acc += rw

proc drawTextInput*(ti: var TextInput; r: Rect; focused: bool; caretOn: bool) =
  sunkenRect(r)
  let inner = rect(r.x + 2, r.y + 2, r.w - 4, r.h - 4)
  let n = runeLenOf(ti.text)
  let availW = inner.w - 2

  # keep cursor visible: adjust viewStart (in runes)
  if ti.cursor < ti.viewStart:
    ti.viewStart = ti.cursor
  while ti.viewStart < ti.cursor and
      runeWidthOf(ti.text, ti.viewStart, ti.cursor) > availW:
    inc ti.viewStart
  if ti.viewStart > n:
    ti.viewStart = n

  setClipRect(inner)
  block:
    let ty = inner.y + max(0, (inner.h - lineHeight()) div 2)
    if ti.text.len == 0 and ti.placeholder.len > 0 and not focused:
      discard drawText(font, inner.x + 1, ty, ti.placeholder,
                       cDisabledText, cWindow)
    else:
      var x = inner.x + 1
      let lo = min(ti.selStart, ti.selEnd)
      let hi = max(ti.selStart, ti.selEnd)
      # before selection
      if lo > ti.viewStart:
        let part = runeSlice(ti.text, ti.viewStart, lo)
        discard drawText(font, x, ty, part, cText, cWindow)
        x += measureText(font, part).w
      # selection
      if hi > lo:
        let part = runeSlice(ti.text, max(lo, ti.viewStart), hi)
        if part.len > 0:
          discard drawText(font, x, ty, part, cSelectionText, cSelection)
          x += measureText(font, part).w
      # after selection
      if hi < n:
        let part = runeSlice(ti.text, hi, n)
        discard drawText(font, x, ty, part, cText, cWindow)
      # caret
      if focused and caretOn:
        let cx = inner.x + 1 + runeWidthOf(ti.text, ti.viewStart, ti.cursor)
        drawLine(cx, ty + 1, cx, ty + lineHeight() - 2, cText)
  setClipRect(rect(0, 0, winW, winH))

# ---------------------------------------------------------------------------
# check box / radio button
# ---------------------------------------------------------------------------

proc drawCheckBox*(r: Rect; label: string; checked: bool; enabled = true;
                   focused = false) =
  let boxR = rect(r.x, r.y + max(0, (r.h - 13) div 2), 13, 13)
  sunkenThin(boxR)
  fillRect(rect(boxR.x + 1, boxR.y + 1, boxR.w - 2, boxR.h - 2), cWindow)
  if checked:
    let c = if enabled: cText else: cDisabledText
    drawLine(boxR.x + 2, boxR.y + 7, boxR.x + 5, boxR.y + 10, c)
    drawLine(boxR.x + 5, boxR.y + 10, boxR.x + 11, boxR.y + 3, c)
    drawLine(boxR.x + 3, boxR.y + 7, boxR.x + 5, boxR.y + 9, c)
    drawLine(boxR.x + 5, boxR.y + 9, boxR.x + 10, boxR.y + 4, c)
  let ty = r.y + max(0, (r.h - lineHeight()) div 2)
  if enabled:
    discard drawText(font, r.x + 18, ty, label, cText, cFace)
  else:
    engravedText(r.x + 18, ty, label)
  if focused and enabled:
    dottedRect(rect(r.x + 16, r.y + 2, r.w - 18, r.h - 4))

proc drawRadioButton*(r: Rect; label: string; selected: bool; enabled = true;
                      focused = false) =
  let cx = r.x + 7
  let cy = r.y + r.h div 2
  # circle outline via points
  const ringOffs = [
    (3,-6),(6,-5),(8,-3),(9,0),(8,3),(6,5),(3,6),(0,7),(-3,6),(-6,5),
    (-8,3),(-9,0),(-8,-3),(-6,-5),(-3,-6),(0,-7)]
  let c = if enabled: cText else: cDisabledText
  for ri in 0 ..< ringOffs.len:
    let (dx, dy) = ringOffs[ri]
    drawPoint(cx + dx, cy + dy, c)
    drawPoint(cx + dx + 1, cy + dy, c)
  if selected:
    fillRect(rect(cx - 2, cy - 2, 4, 4), c)
  let ty = r.y + max(0, (r.h - lineHeight()) div 2)
  if enabled:
    discard drawText(font, r.x + 20, ty, label, cText, cFace)
  else:
    engravedText(r.x + 20, ty, label)
  if focused and enabled:
    dottedRect(rect(r.x + 18, r.y + 2, r.w - 20, r.h - 4))

# ---------------------------------------------------------------------------
# combo box
# ---------------------------------------------------------------------------

type
  ComboBox* = object
    items*: seq[string]
    sel*: int
    open*: bool
    highlight*: int

proc drawComboBox*(cb: var ComboBox; r: Rect; enabled = true) =
  sunkenRect(rect(r.x, r.y, r.w - 16, r.h))
  fillRect(rect(r.x + 1, r.y + 1, r.w - 18, r.h - 2), cWindow)
  if cb.sel >= 0 and cb.sel < cb.items.len:
    let fg = if enabled: cText else: cDisabledText
    discard drawText(font, r.x + 3, r.y + max(0, (r.h - lineHeight()) div 2),
                     cb.items[cb.sel], fg, cWindow)
  # dropdown button
  let btnR = rect(r.x + r.w - 16, r.y, 16, r.h)
  if cb.open:
    sunkenThin(btnR)
  else:
    raisedRect(btnR)
  drawArrowGlyph(btnR.x + 1, btnR.y + (r.h - 16) div 2, 3, cText)

proc comboPopupRect*(cb: ComboBox; r: Rect): Rect =
  let itemH = lineHeight() + 4
  result = rect(r.x, r.y + r.h, r.w, cb.items.len * itemH + 4)

proc drawComboPopup*(cb: ComboBox; r: Rect) =
  let pr = comboPopupRect(cb, r)
  # shadow
  fillRect(rect(pr.x + 3, pr.y + 3, pr.w, pr.h), cMidShadow)
  raisedRect(pr)
  fillRect(rect(pr.x + 2, pr.y + 2, pr.w - 4, pr.h - 4), cWindow)
  let itemH = lineHeight() + 4
  for i, item in cb.items:
    let iy = pr.y + 2 + i * itemH
    if i == cb.highlight:
      fillRect(rect(pr.x + 2, iy, pr.w - 4, itemH), cSelection)
      discard drawText(font, pr.x + 5, iy + 2, item, cSelectionText, cSelection)
    else:
      discard drawText(font, pr.x + 5, iy + 2, item, cText, cWindow)

proc comboClickedItem*(cb: ComboBox; r: Rect; p: Point): int =
  result = -1
  let pr = comboPopupRect(cb, r)
  if p.x >= pr.x and p.x < pr.x + pr.w and p.y >= pr.y and p.y < pr.y + pr.h:
    let itemH = lineHeight() + 4
    let idx = (p.y - pr.y - 2) div max(1, itemH)
    if idx >= 0 and idx < cb.items.len:
      result = idx

# ---------------------------------------------------------------------------
# vertical scroll bar
# ---------------------------------------------------------------------------

type
  ScrollBar* = object
    total*: int
    visible*: int
    first*: int
    thumbRect*: Rect
    upRect*: Rect
    downRect*: Rect

proc scrollThumbOf*(sb: ScrollBar; track: Rect): Rect =
  if sb.total <= sb.visible or sb.total <= 0 or track.h <= 0:
    return track
  var th = track.h * sb.visible div sb.total
  if th < 17:
    th = min(track.h, 17)
  let ty = track.y + (track.h - th) * sb.first div max(1, sb.total - sb.visible)
  rect(track.x, ty, track.w, th)

proc drawScrollBar*(sb: var ScrollBar; r: Rect) =
  ## Classic vertical scrollbar: raised arrows, dithered track, raised thumb.
  let btnH = 16
  sb.upRect = rect(r.x, r.y, r.w, btnH)
  sb.downRect = rect(r.x, r.y + r.h - btnH, r.w, btnH)
  let track = rect(r.x, r.y + btnH, r.w, max(0, r.h - 2 * btnH))
  sb.thumbRect = scrollThumbOf(sb, track)

  let fitsAll = sb.total <= sb.visible
  # track: checkerboard dither
  fillRect(track, cFace)
  var yy = track.y
  var row = 0
  while yy < track.y + track.h:
    var xx = track.x + (row mod 2) * 2
    while xx < track.x + track.w:
      drawPoint(xx, yy, cHighlight)
      drawPoint(xx + 1, yy, cHighlight)
      xx += 4
    yy += 2
    inc row

  # thumb
  if not fitsAll:
    raisedRect(sb.thumbRect)

  # arrows
  raisedRect(sb.upRect)
  raisedRect(sb.downRect)
  let ax = sb.upRect.x + (sb.upRect.w - 8) div 2
  # up chevron: lines forming an arrow head
  drawLine(ax, sb.upRect.y + 10, ax + 4, sb.upRect.y + 5, cText)
  drawLine(ax + 4, sb.upRect.y + 5, ax + 8, sb.upRect.y + 10, cText)
  drawLine(ax, sb.downRect.y + 5, ax + 4, sb.downRect.y + 10, cText)
  drawLine(ax + 4, sb.downRect.y + 10, ax + 8, sb.downRect.y + 5, cText)

type
  ScrollAction* = enum
    saNone, saStepUp, saStepDown, saPageUp, saPageDown, saThumbHit

proc scrollBarHit*(sb: ScrollBar; p: Point): ScrollAction =
  if p in sb.upRect:
    return saStepUp
  if p in sb.downRect:
    return saStepDown
  if p in sb.thumbRect:
    return saThumbHit
  if p.y < sb.thumbRect.y:
    return saPageUp
  if p.y >= sb.thumbRect.y + sb.thumbRect.h:
    return saPageDown
  saNone

proc scrollBarDragTo*(sb: var ScrollBar; trackY, trackH, mouseY: int) =
  ## Moves `first` so the thumb follows the mouse (thumb grabbed at center offset
  ## handled by caller via grabOffset in the sb users; here: proportional).
  if sb.total <= sb.visible or trackH <= 0:
    return
  let track = rect(sb.thumbRect.x, trackY, sb.thumbRect.w, trackH)
  let thumb = scrollThumbOf(sb, track)
  let span = max(1, trackH - thumb.h)
  let num = clamp(mouseY - trackY - thumb.h div 2, 0, span)
  sb.first = (sb.total - sb.visible) * num div span

# ---------------------------------------------------------------------------
# tab control
# ---------------------------------------------------------------------------

proc drawTabControl*(r: Rect; tabs: seq[string]; active: int;
                     focused = false): seq[Rect] =
  ## Draws tab headers across the top of `r` and the raised body panel
  ## below them. Returns the tab rects for hit testing.
  result = @[]
  let lh = lineHeight() + 6
  var x = r.x + 4
  for i, label in tabs:
    let tw = textWidth(label) + 18
    let isActive = i == active
    let tabR = rect(x, r.y + (if isActive: 0 else: 3), tw, lh - (if isActive: 0 else: 3))
    if isActive:
      raisedRect(tabR)
    else:
      fillRect(tabR, cFace)
      # top/left/right edges only
      hLine(tabR.x, tabR.y, tabR.w, cHighlight)
      vLine(tabR.x, tabR.y, tabR.h, cHighlight)
      vLine(tabR.x + tabR.w - 1, tabR.y, tabR.h, cMidShadow)
      hLine(tabR.x, tabR.y + tabR.h - 1, tabR.w, cMidShadow)
    let fg = cText
    let tx = tabR.x + (tabR.w - textWidth(label)) div 2
    let ty = tabR.y + max(1, (tabR.h - lineHeight()) div 2)
    discard drawText(font, tx, ty, label, fg, cFace)
    if focused and isActive:
      dottedRect(rect(tabR.x + 3, tabR.y + 3, tabR.w - 6, tabR.h - 6))
    result.add(tabR)
    x += tw + 2

  let bodyY = r.y + lh
  let body = rect(r.x, bodyY, r.w, r.h - lh)
  raisedRect(body)
  fillRect(rect(body.x + 2, body.y + 2, body.w - 4, body.h - 4), cFace)
  # cover the top border under the active tab so tab and body join
  if active >= 0 and active < result.len:
    let ar = result[active]
    fillRect(rect(ar.x + 2, bodyY, ar.w - 4, 2), cFace)
