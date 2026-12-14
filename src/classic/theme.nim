## Windows 98/2000 "Windows Classic" theme on top of uirelays.
## Palette, bevel drawing primitives and text helpers shared by all
## classic widgets. Everything is drawn with fillRect/drawLine —
## no images, no anti-aliased chrome, square edges everywhere.

import uirelays
import std/unicode

const
  cFace* = color(192, 192, 192)        ## button face #C0C0C0
  cHighlight* = color(255, 255, 255)   ## white      #FFFFFF
  cLightShadow* = color(223, 223, 223) ## light gray #DFDFDF
  cMidShadow* = color(128, 128, 128)   ## mid gray   #808080
  cDarkShadow* = color(64, 64, 64)     ## dark gray  #404040
  cWindow* = color(255, 255, 255)      ## window bg  #FFFFFF
  cSelection* = color(0, 0, 128)       ## active selection #000080
  cSelectionText* = color(255, 255, 255)
  cText* = color(0, 0, 0)
  cDisabledText* = color(128, 128, 128)
  cTitleBar* = color(0, 0, 128)        ## dialog title bar (active)
  cTitleBarInactive* = color(128, 128, 128)

var
  font*: Font        ## regular UI font (DejaVu Sans, Tahoma fallback look)
  fontBold*: Font    ## bold variant, opened lazily via styledFont
  fontItalic*: Font  ## italic variant (symlinks)
  fontMetrics*: FontMetrics

proc ensureFonts*() =
  ## Opens the UI fonts. DejaVu Sans stands in for MS Sans Serif/Tahoma;
  ## the X11 driver maps any path containing "dejavu" to that family.
  if font.int != 0:
    return
  font = openFont("DejaVuSans.ttf", 11, fontMetrics)
  fontBold = styledFont(font, {FontStyle.bold})
  fontItalic = styledFont(font, {FontStyle.italics})

proc textWidth*(s: string): int =
  if font.int == 0 or s.len == 0:
    return 0
  measureText(font, s).w

proc boldTextWidth*(s: string): int =
  if fontBold.int == 0 or s.len == 0:
    return 0
  measureText(fontBold, s).w

proc lineHeight*(): int =
  if fontMetrics.lineHeight > 0:
    fontMetrics.lineHeight
  else:
    14

proc truncateText*(s: string; maxW: int; bold = false): string =
  ## Longest prefix of `s` fitting `maxW` pixels, rune-safe.
  if maxW <= 0 or s.len == 0:
    return ""
  let f = if bold: fontBold else: font
  if measureText(f, s).w <= maxW:
    return s
  var outp = ""
  for rune in s.runes:
    let cand = outp & $rune
    if measureText(f, cand).w > maxW:
      break
    outp = cand
  outp

proc truncateEllipsis*(s: string; maxW: int; bold = false): string =
  ## Prefix of `s` fitting `maxW`, with "…" appended when truncated.
  let f = if bold: fontBold else: font
  if measureText(f, s).w <= maxW:
    return s
  let ell = "…"
  let ellW = measureText(f, ell).w
  if maxW <= ellW:
    return ""
  var outp = ""
  for rune in s.runes:
    let cand = outp & $rune
    if measureText(f, cand & ell).w > maxW:
      break
    outp = cand
  outp & ell

proc textAt*(x, y, w: int; s: string; fg, bg: Color; bold = false) =
  ## Draws text clipped to `w` pixels (draws nothing past it).
  let t = truncateText(s, w, bold)
  if t.len > 0:
    let f = if bold: fontBold else: font
    discard drawText(f, x, y, t, fg, bg)

proc textCentered*(r: Rect; s: string; fg, bg: Color; bold = false) =
  let f = if bold: fontBold else: font
  let tw = measureText(f, s).w
  let lh = measureText(f, s).h
  let x = r.x + max(0, (r.w - tw) div 2)
  let y = r.y + max(0, (r.h - lh) div 2)
  discard drawText(f, x, y, s, fg, bg)

proc engravedText*(x, y: int; s: string) =
  ## Disabled-button engraved label: white shadow copy offset by (1,1),
  ## then the gray text on top.
  discard drawText(font, x + 1, y + 1, s, cHighlight, cFace)
  discard drawText(font, x, y, s, cDisabledText, cFace)

proc underlinedText*(x, y: int; s: string; underlineIdx: int; fg, bg: Color) =
  ## Text with a classic mnemonic underline under character `underlineIdx`
  ## (-1 = none). The underline is drawn as a 1px line below the letter.
  discard drawText(font, x, y, s, fg, bg)
  if underlineIdx >= 0 and underlineIdx < s.len:
    let before = measureText(font, s[0 ..< underlineIdx]).w
    let ch = measureText(font, s[underlineIdx .. underlineIdx]).w
    var ly = y + fontMetrics.ascent + 2
    if fontMetrics.descent == 0:
      ly = y + lineHeight() - 1
    drawLine(x + before, ly, x + before + max(1, ch), ly, fg)

# ---------------------------------------------------------------------------
# bevels
# ---------------------------------------------------------------------------

proc hLine*(x, y, w: int; c: Color) =
  fillRect(rect(x, y, max(0, w), 1), c)

proc vLine*(x, y, h: int; c: Color) =
  fillRect(rect(x, y, 1, max(0, h)), c)

proc raisedRect*(r: Rect) =
  ## Classic raised button edge: white/light top-left, dark bottom-right.
  if r.w <= 0 or r.h <= 0:
    return
  fillRect(r, cFace)
  hLine(r.x, r.y, r.w, cHighlight)
  vLine(r.x, r.y, r.h, cHighlight)
  hLine(r.x + 1, r.y + 1, r.w - 1, cLightShadow)
  vLine(r.x + 1, r.y + 1, r.h - 1, cLightShadow)
  hLine(r.x, r.y + r.h - 1, r.w, cDarkShadow)
  vLine(r.x + r.w - 1, r.y, r.h, cDarkShadow)
  hLine(r.x, r.y + r.h - 2, r.w - 1, cMidShadow)
  vLine(r.x + r.w - 2, r.y, r.h - 1, cMidShadow)

proc sunkenRect*(r: Rect) =
  ## Classic sunken edge (text fields, list view, status panels):
  ## dark top-left, white bottom-right.
  if r.w <= 0 or r.h <= 0:
    return
  fillRect(r, cWindow)
  hLine(r.x, r.y, r.w, cMidShadow)
  vLine(r.x, r.y, r.h, cMidShadow)
  hLine(r.x + 1, r.y + 1, r.w - 1, cDarkShadow)
  vLine(r.x + 1, r.y + 1, r.h - 1, cDarkShadow)
  hLine(r.x, r.y + r.h - 1, r.w, cHighlight)
  vLine(r.x + r.w - 1, r.y, r.h, cHighlight)
  hLine(r.x + 1, r.y + r.h - 2, r.w - 1, cLightShadow)
  vLine(r.x + r.w - 2, r.y + 1, r.h - 2, cLightShadow)

proc sunkenThin*(r: Rect) =
  ## Single-pixel etched-in border (status bar sections, group boxes).
  if r.w <= 0 or r.h <= 0:
    return
  hLine(r.x, r.y, r.w, cMidShadow)
  vLine(r.x, r.y, r.h, cMidShadow)
  hLine(r.x, r.y + r.h - 1, r.w, cHighlight)
  vLine(r.x + r.w - 1, r.y, r.h, cHighlight)

proc raisedThin*(r: Rect) =
  if r.w <= 0 or r.h <= 0:
    return
  hLine(r.x, r.y, r.w, cHighlight)
  vLine(r.x, r.y, r.h, cHighlight)
  hLine(r.x, r.y + r.h - 1, r.w, cMidShadow)
  vLine(r.x + r.w - 1, r.y, r.h, cMidShadow)

proc etchedHLine*(x, y, w: int) =
  ## Horizontal etched separator (groove + highlight below).
  hLine(x, y, w, cMidShadow)
  hLine(x, y + 1, w, cHighlight)

proc dottedRect*(r: Rect) =
  ## Focus rectangle: 1px dots (drawn points every 2px).
  if r.w < 2 or r.h < 2:
    return
  var x = r.x
  while x < r.x + r.w:
    drawPoint(x, r.y, cText)
    drawPoint(x, r.y + r.h - 1, cText)
    x += 2
  var y = r.y + 1
  while y < r.y + r.h - 1:
    drawPoint(r.x, y, cText)
    drawPoint(r.x + r.w - 1, y, cText)
    y += 2

proc fillAll*(r: Rect; c: Color) =
  if r.w > 0 and r.h > 0:
    fillRect(r, c)

var
  winW* = 800
  winH* = 600

proc setWinSize*(w, h: int) =
  winW = w
  winH = h

proc clipDraw*(r: Rect; body: proc()) =
  setClipRect(r)
  body()
  setClipRect(rect(0, 0, winW, winH))
