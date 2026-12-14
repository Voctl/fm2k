## Classic menu bar + popup menus (also used for context menus).
## Labels may contain '&' before the mnemonic letter ("E&dit"):
## the '&' is not drawn, the following letter is underlined.

import uirelays
import std/strutils
import theme

type
  MenuItem* = object
    label*: string          ## may contain '&' mnemonic marker
    id*: string             ## action identifier for the app
    enabled*: bool
    checked*: bool
    radio*: bool            ## draw a bullet instead of a check mark
    separator*: bool

  MenuDef* = object
    label*: string
    items*: seq[MenuItem]

  PopupMenu* = object
    items*: seq[MenuItem]
    rect*: Rect
    itemRects*: seq[Rect]
    highlight*: int
    open*: bool

  MenuBar* = object
    menus*: seq[MenuDef]
    openIdx*: int           ## -1 = closed
    highlight*: int
    barRects*: seq[Rect]
    popup*: PopupMenu

proc parseMnemonic(label: string): tuple[clean: string, idx: int, ch: char] =
  ## Splits "E&dit" into ("Edit", 1, 'd').
  result = ("", -1, '\0')
  var i = 0
  var outp = ""
  var runeIdx = 0
  while i < label.len:
    if label[i] == '&' and i + 1 < label.len:
      result.idx = runeIdx
      result.ch = label[i + 1].toLowerAscii()
      outp.add(label[i + 1])
      inc runeIdx
      i += 2
    else:
      outp.add(label[i])
      inc runeIdx
      inc i
  result.clean = outp

proc cleanLabel*(label: string): string =
  parseMnemonic(label).clean

proc itemHeight(): int = lineHeight() + 5

proc popupHeight(items: seq[MenuItem]): int =
  var h = 4
  for item in items:
    h += (if item.separator: 7 else: itemHeight())
  h

proc drawCheck(x, y: int; checked, radio: bool) =
  if radio:
    fillRect(rect(x + 3, y + 3, 4, 4), cText)
  elif checked:
    drawLine(x + 1, y + 5, x + 4, y + 8, cText)
    drawLine(x + 4, y + 8, x + 9, y + 1, cText)
    drawLine(x + 2, y + 5, x + 4, y + 7, cText)
    drawLine(x + 4, y + 7, x + 8, y + 2, cText)

proc drawPopupItems(pop: var PopupMenu) =
  let r = pop.rect
  # drop shadow
  fillRect(rect(r.x + 3, r.y + 3, r.w, r.h), cMidShadow)
  raisedThin(r)
  fillRect(rect(r.x + 1, r.y + 1, r.w - 2, r.h - 2), cWindow)
  pop.itemRects = @[]
  var y = r.y + 2
  for i, item in pop.items:
    if item.separator:
      let sy = y + 3
      hLine(r.x + 3, sy, r.w - 6, cMidShadow)
      hLine(r.x + 3, sy + 1, r.w - 6, cHighlight)
      pop.itemRects.add(rect(r.x + 2, y, r.w - 4, 7))
      y += 7
      continue
    let ir = rect(r.x + 2, y, r.w - 4, itemHeight())
    pop.itemRects.add(ir)
    let (clean, uidx, _) = parseMnemonic(item.label)
    if i == pop.highlight and item.enabled:
      fillRect(ir, cSelection)
      if item.checked or item.radio:
        let cx = ir.x + 3
        let cy = ir.y + (ir.h - 10) div 2
        if item.radio:
          fillRect(rect(cx + 3, cy + 3, 4, 4), cSelectionText)
        else:
          drawLine(cx + 1, cy + 5, cx + 4, cy + 8, cSelectionText)
          drawLine(cx + 4, cy + 8, cx + 9, cy + 1, cSelectionText)
      underlinedText(ir.x + 18, ir.y + 2, clean, uidx, cSelectionText, cSelection)
    else:
      if item.checked or item.radio:
        drawCheck(ir.x + 3, ir.y + (ir.h - 10) div 2, item.checked, item.radio)
      if item.enabled:
        underlinedText(ir.x + 18, ir.y + 2, clean, uidx, cText, cWindow)
      else:
        # engraved on white: white offset copy under gray text
        discard drawText(font, ir.x + 19, ir.y + 3, clean, cHighlight, cWindow)
        discard drawText(font, ir.x + 18, ir.y + 2, clean, cDisabledText, cWindow)
    y += itemHeight()

proc openPopupAt*(pop: var PopupMenu; items: seq[MenuItem]; x, y: int) =
  pop.items = items
  let w = 190
  pop.rect = rect(x, y, w, popupHeight(items))
  pop.highlight = -1
  for i, item in items:
    if item.enabled and not item.separator:
      pop.highlight = i
      break
  pop.open = true

proc drawPopup*(pop: var PopupMenu) =
  if pop.open:
    pop.drawPopupItems()

proc popupItemAt*(pop: PopupMenu; p: Point): int =
  result = -1
  if not pop.open:
    return
  for i, ir in pop.itemRects:
    if p in ir and not pop.items[i].separator and pop.items[i].enabled:
      return i

proc barItemAt*(mb: MenuBar; p: Point): int =
  result = -1
  for i, r in mb.barRects:
    if p in r:
      return i

proc drawMenuBar*(mb: var MenuBar; r: Rect) =
  ## Draws the menu bar strip. The app hit-tests with barRects and
  ## opens popups via openMenu().
  fillRect(r, cFace)
  etchedHLine(r.x, r.y + r.h - 1, r.w)
  mb.barRects = @[]
  var x = r.x + 4
  for i, menu in mb.menus:
    let (clean, uidx, _) = parseMnemonic(menu.label)
    let tw = textWidth(clean) + 12
    let ir = rect(x, r.y + 1, tw, r.h - 3)
    mb.barRects.add(ir)
    if mb.openIdx == i:
      sunkenThin(ir)
      fillRect(rect(ir.x + 1, ir.y + 1, ir.w - 2, ir.h - 2), cFace)
    discard drawText(font, ir.x + 6, ir.y + 2, clean, cText, cFace)
    if uidx >= 0:
      let before = if uidx > 0: textWidth(clean[0 ..< uidx]) else: 0
      let chW = textWidth(clean[uidx .. uidx])
      hLine(ir.x + 6 + before, ir.y + fontMetrics.ascent + 3,
            max(1, chW), cText)
    x += tw + 2

proc openMenu*(mb: var MenuBar; idx: int) =
  if idx < 0 or idx >= mb.menus.len:
    mb.openIdx = -1
    mb.popup.open = false
    return
  mb.openIdx = idx
  mb.highlight = -1
  let anchor = mb.barRects[idx]
  mb.popup.openPopupAt(mb.menus[idx].items, anchor.x, anchor.y + anchor.h)
  mb.highlight = mb.popup.highlight

proc closeMenu*(mb: var MenuBar) =
  mb.openIdx = -1
  mb.popup.open = false
  mb.highlight = -1

proc moveHighlight*(mb: var MenuBar; delta: int) =
  if mb.openIdx < 0 or mb.popup.items.len == 0:
    return
  var idx = mb.popup.highlight
  for _ in 0 ..< mb.popup.items.len * 2 + 1:
    idx += delta
    if idx < 0:
      idx = mb.popup.items.len - 1
    if idx >= mb.popup.items.len:
      idx = 0
    let item = mb.popup.items[idx]
    if item.enabled and not item.separator:
      break
  mb.popup.highlight = idx
  mb.highlight = idx

proc highlightedId*(mb: MenuBar): string =
  if mb.openIdx >= 0 and mb.popup.highlight >= 0 and
      mb.popup.highlight < mb.popup.items.len:
    result = mb.popup.items[mb.popup.highlight].id

proc mnemonicInPopup*(pop: PopupMenu; ch: char): int =
  ## Index of item whose mnemonic letter matches `ch` (lowercase), or -1.
  result = -1
  for i, item in pop.items:
    if item.separator or not item.enabled:
      continue
    let (_, _, mch) = parseMnemonic(item.label)
    if mch == ch:
      return i

proc mnemonicInBar*(mb: MenuBar; ch: char): int =
  result = -1
  for i, menu in mb.menus:
    let (_, _, mch) = parseMnemonic(menu.label)
    if mch == ch:
      return i
