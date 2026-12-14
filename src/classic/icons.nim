## Hand-drawn classic 16x16-style icons (scaled x2 for large view).
## Everything is fillRect/drawLine based — authentic Win98 yellow
## folders, white pages, shortcut arrows. No emoji, no image files.

import uirelays
import std/strutils
import fmlogic

type
  IconKind* = enum
    icFolder, icFolderOpen, icFile, icText, icImage, icArchive,
    icExecutable, icDesktop, icComputer

const
  folderFill = color(255, 251, 158)
  folderShade = color(232, 208, 112)
  folderEdge = color(128, 124, 60)
  pageEdge = color(64, 64, 64)
  pageLine = color(128, 128, 128)
  arrowBlue = color(0, 0, 200)

proc fr(x, y, w, h, u: int; c: Color) =
  fillRect(rect(x * u, y * u, max(1, w * u), max(1, h * u)), c)

proc ln(x1, y1, x2, y2, u: int; c: Color) =
  drawLine(x1 * u, y1 * u, x2 * u, y2 * u, c)

proc drawFolderGlyph(ox, oy, u: int, open: bool) =
  let bodyY = if open: 5 else: 4
  # back flap
  fr(ox, oy + 2, 7, 3, u, folderFill)
  # body
  fr(ox, oy + bodyY, 16, 11, u, folderFill)
  # bottom shade
  fr(ox, oy + bodyY + 9, 16, 2, u, folderShade)
  # outline
  ln(ox, oy + bodyY, ox + 15, oy + bodyY, u, folderEdge)
  ln(ox, oy + bodyY, ox, oy + bodyY + 10, u, folderEdge)
  ln(ox + 15, oy + bodyY, ox + 15, oy + bodyY + 10, u, folderEdge)
  ln(ox, oy + bodyY + 10, ox + 15, oy + bodyY + 10, u, folderEdge)
  # flap edge
  ln(ox, oy + 2, ox + 6, oy + 2, u, folderEdge)
  ln(ox + 7, oy + 2, ox + 7, oy + bodyY, u, folderEdge)
  if open:
    # open flap hint: darker inner top line
    ln(ox + 1, oy + bodyY + 1, ox + 14, oy + bodyY + 1, u, folderShade)

proc drawPageBase(ox, oy, u: int) =
  fr(ox + 3, oy + 1, 10, 14, u, color(255, 255, 255))
  # outline (leave top-right corner for the fold)
  ln(ox + 3, oy + 1, ox + 9, oy + 1, u, pageEdge)
  ln(ox + 3, oy + 1, ox + 3, oy + 14, u, pageEdge)
  ln(ox + 3, oy + 14, ox + 12, oy + 14, u, pageEdge)
  ln(ox + 12, oy + 4, ox + 12, oy + 14, u, pageEdge)
  # folded corner
  ln(ox + 9, oy + 1, ox + 9, oy + 4, u, pageEdge)
  ln(ox + 9, oy + 4, ox + 12, oy + 4, u, pageEdge)
  ln(ox + 4, oy + 5, ox + 8, oy + 2, u, pageLine)

proc drawShortcutArrow(ox, oy, u: int) =
  # little white box with the blue curved shortcut arrow
  fr(ox + 8, oy + 8, 8, 8, u, color(255, 255, 255))
  ln(ox + 8, oy + 8, ox + 15, oy + 8, u, pageEdge)
  ln(ox + 8, oy + 15, ox + 15, oy + 15, u, pageEdge)
  ln(ox + 8, oy + 8, ox + 8, oy + 15, u, pageEdge)
  ln(ox + 15, oy + 8, ox + 15, oy + 15, u, pageEdge)
  ln(ox + 10, oy + 14, ox + 13, oy + 11, u, arrowBlue)
  ln(ox + 13, oy + 11, ox + 11, oy + 11, u, arrowBlue)
  ln(ox + 13, oy + 11, ox + 13, oy + 13, u, arrowBlue)

proc drawIcon*(kind: IconKind, x, y, size: int, symlink = false) =
  ## Draws the icon in a size x size box at (x, y). size 16 = small, 32 = large.
  let u = max(1, size div 16)
  let ox = x
  let oy = y
  case kind
  of icFolder:
    drawFolderGlyph(ox, oy, u, open = false)
  of icFolderOpen:
    drawFolderGlyph(ox, oy, u, open = true)
  of icFile, icText:
    drawPageBase(ox, oy, u)
    if kind == icText:
      for row in [6, 9, 12]:
        ln(ox + 5, oy + row, ox + 10, oy + row, u, pageLine)
  of icImage:
    drawPageBase(ox, oy, u)
    # sun
    fr(ox + 5, oy + 4, 2, 2, u, color(220, 180, 40))
    # mountains
    ln(ox + 4, oy + 13, ox + 7, oy + 9, u, color(60, 140, 60))
    ln(ox + 7, oy + 9, ox + 9, oy + 12, u, color(60, 140, 60))
    ln(ox + 9, oy + 12, ox + 11, oy + 10, u, color(60, 140, 60))
    ln(ox + 11, oy + 10, ox + 12, oy + 13, u, color(60, 140, 60))
  of icArchive:
    drawPageBase(ox, oy, u)
    # zipper down the middle
    ln(ox + 8, oy + 4, ox + 8, oy + 13, u, pageEdge)
    for row in [5, 7, 9, 11]:
      fr(ox + 7, oy + row, 3, 1, u, pageEdge)
  of icExecutable:
    # little application window
    fr(ox + 2, oy + 3, 12, 11, u, color(255, 255, 255))
    fr(ox + 2, oy + 3, 12, 3, u, color(0, 0, 128))
    ln(ox + 2, oy + 3, ox + 13, oy + 3, u, pageEdge)
    ln(ox + 2, oy + 13, ox + 13, oy + 13, u, pageEdge)
    ln(ox + 2, oy + 3, ox + 2, oy + 13, u, pageEdge)
    ln(ox + 13, oy + 3, ox + 13, oy + 13, u, pageEdge)
    fr(ox + 10, oy + 4, 2, 1, u, color(255, 255, 255))
    fr(ox + 4, oy + 8, 4, 3, u, color(192, 192, 192))
  of icDesktop, icComputer:
    # CRT monitor
    fr(ox + 1, oy + 2, 14, 10, u, color(160, 200, 230))
    ln(ox + 1, oy + 2, ox + 14, oy + 2, u, pageEdge)
    ln(ox + 1, oy + 11, ox + 14, oy + 11, u, pageEdge)
    ln(ox + 1, oy + 2, ox + 1, oy + 11, u, pageEdge)
    ln(ox + 14, oy + 2, ox + 14, oy + 11, u, pageEdge)
    ln(ox + 6, oy + 12, ox + 10, oy + 12, u, pageEdge)
    ln(ox + 8, oy + 12, ox + 8, oy + 14, u, pageEdge)
    ln(ox + 4, oy + 14, ox + 12, oy + 14, u, pageEdge)
  if symlink:
    drawShortcutArrow(ox, oy, u)

proc iconKindFor*(item: FileItem): IconKind =
  if item.isFolder:
    return icFolder
  let ext = item.name.toLowerAscii
  if ext.endsWith(".png") or ext.endsWith(".jpg") or ext.endsWith(".jpeg") or
      ext.endsWith(".gif") or ext.endsWith(".bmp") or ext.endsWith(".svg") or
      ext.endsWith(".webp") or ext.endsWith(".ico"):
    return icImage
  if ext.endsWith(".zip") or ext.endsWith(".tar") or ext.endsWith(".gz") or
      ext.endsWith(".bz2") or ext.endsWith(".xz") or ext.endsWith(".7z") or
      ext.endsWith(".rar"):
    return icArchive
  let isTextExt = ext.endsWith(".txt") or ext.endsWith(".md") or
    ext.endsWith(".log") or ext.endsWith(".nim") or ext.endsWith(".c") or
    ext.endsWith(".h") or ext.endsWith(".py") or ext.endsWith(".json") or
    ext.endsWith(".xml") or ext.endsWith(".html") or ext.endsWith(".htm") or
    ext.endsWith(".css") or ext.endsWith(".js") or ext.endsWith(".ini") or
    ext.endsWith(".sh")
  if item.isExecutable and not isTextExt:
    return icExecutable
  if isTextExt:
    return icText
  icFile

# ---------------------------------------------------------------------------
# small toolbar glyphs (drawn in a 16x16 box)
# ---------------------------------------------------------------------------

proc drawArrowGlyph*(x, y: int; dir: int; c: Color) =
  ## dir: -1 left, 1 right, 2 up. Filled triangle-ish arrow.
  case dir
  of -1:
    fillRect(rect(x + 3, y + 1, 3, 14), c)
    fillRect(rect(x + 6, y + 3, 3, 10), c)
    fillRect(rect(x + 9, y + 5, 3, 6), c)
    fillRect(rect(x + 12, y + 7, 2, 2), c)
  of 1:
    fillRect(rect(x + 10, y + 1, 3, 14), c)
    fillRect(rect(x + 7, y + 3, 3, 10), c)
    fillRect(rect(x + 4, y + 5, 3, 6), c)
    fillRect(rect(x + 2, y + 7, 2, 2), c)
  of 3: # down
    fillRect(rect(x + 7, y + 12, 2, 2), c)
    fillRect(rect(x + 5, y + 9, 6, 3), c)
    fillRect(rect(x + 3, y + 6, 10, 3), c)
    fillRect(rect(x + 1, y + 3, 14, 3), c)
  else: # up
    fillRect(rect(x + 1, y + 3, 14, 3), c)
    fillRect(rect(x + 3, y + 6, 10, 3), c)
    fillRect(rect(x + 5, y + 9, 6, 3), c)
    fillRect(rect(x + 7, y + 12, 2, 2), c)

proc drawMagnifierGlyph*(x, y: int; c: Color) =
  # circle outline from points, handle diagonal
  const ring: array[12, Point] = [
    point(5, 1), point(9, 1), point(12, 3), point(13, 6),
    point(12, 10), point(9, 12), point(5, 12), point(2, 10),
    point(1, 6), point(2, 3), point(4, 1), point(11, 2)]
  for p in ring:
    drawPoint(x + p.x, y + p.y, c)
    drawPoint(x + p.x + 1, y + p.y, c)
  drawLine(x + 10, y + 10, x + 14, y + 14, c)
  drawLine(x + 11, y + 10, x + 15, y + 14, c)

proc drawTreeGlyph*(x, y: int) =
  # little hierarchy glyph for the Folders toggle
  drawFolderGlyph(x, y + 2, 1, open = false)
  drawLine(x + 3, y + 14, x + 3, y + 15, pageEdge)
