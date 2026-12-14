## Classic Explorer folder tree: expand/collapse boxes, dotted
## connector lines, lazy loading, keyboard navigation.
## Every node maps to a real directory (no fabricated entries);
## "My Computer" is a virtual root grouping real locations.

import uirelays
import std/[os, strutils]
import theme
import icons
import widgets
import fmlogic

type
  TreeNode* = ref object
    label*: string
    path*: string            ## "" for the virtual My Computer root
    expanded*: bool
    loaded*: bool
    children*: seq[TreeNode]

  TreeRow* = object
    node*: TreeNode
    depth*: int
    rect*: Rect
    boxRect*: Rect           ## the +/- box rect (empty when leaf marker)

  TreeView* = object
    roots*: seq[TreeNode]
    selectedPath*: string
    rows*: seq[TreeRow]      ## visible rows from the last draw
    scrollTop*: int          ## first visible row index
    showHidden*: bool
    scrollBar*: ScrollBar

const rowH = 18

proc folderChildren(path: string; showHidden: bool): seq[TreeNode] =
  result = @[]
  if path.len == 0 or not dirExists(path):
    return
  for item in listEntries(path, showHidden):
    if item.isFolder and not item.isParent:
      result.add(TreeNode(
        label: displayName(item),
        path: item.name,
        expanded: false,
        loaded: false))

proc ensureLoaded*(tv: var TreeView; node: TreeNode) =
  if node == nil or node.loaded:
    return
  if node.path.len > 0:
    node.children = folderChildren(node.path, tv.showHidden)
  node.loaded = true

proc buildRoots*(showHidden: bool): seq[TreeNode] =
  ## Desktop (when present) + My Computer grouping the real locations.
  result = @[]
  let home = getHomeDir()
  let desktop = home / "Desktop"
  if dirExists(desktop):
    result.add(TreeNode(label: "Desktop", path: desktop,
                        expanded: false, loaded: false))
  let mine = TreeNode(label: "My Computer", path: "",
                      expanded: true, loaded: true)
  mine.children.add(TreeNode(label: "Filesystem", path: "/",
                             expanded: false, loaded: false))
  mine.children.add(TreeNode(label: "Home", path: home,
                             expanded: false, loaded: false))
  for i in 0 ..< xdgUserDirs().len:
    let (label, path) = xdgUserDirs()[i]
    mine.children.add(TreeNode(label: label, path: path,
                               expanded: false, loaded: false))
  for mp in mountPoints():
    if mp == "/":
      continue
    let label = extractFilename(mp)
    mine.children.add(TreeNode(
      label: if label.len > 0: label else: mp,
      path: mp, expanded: false, loaded: false))
  result.add(mine)

proc flattenInto(tv: TreeView; node: TreeNode; depth: int; rows: var seq[TreeRow]) =
  rows.add(TreeRow(node: node, depth: depth))
  if node.expanded:
    # children must be loaded by caller before flattening when expanding
    for child in node.children:
      flattenInto(tv, child, depth + 1, rows)

proc flatten*(tv: var TreeView): seq[TreeRow] =
  result = @[]
  for root in tv.roots:
    tv.flattenInto(root, 0, result)

proc findNode(node: TreeNode; path: string): TreeNode =
  if node == nil:
    return nil
  if node.path == path and path.len > 0:
    return node
  for child in node.children:
    let found = findNode(child, path)
    if found != nil:
      return found
  nil

proc findByPath*(tv: TreeView; path: string): TreeNode =
  for root in tv.roots:
    let found = findNode(root, path)
    if found != nil:
      return found
  nil

proc revealPath*(tv: var TreeView; path: string): bool =
  ## Expands ancestors (loading as needed) so `path` becomes visible
  ## and selects it. Returns true when the node was found.
  if path.len == 0:
    return false
  proc descend(tv: var TreeView; node: TreeNode; target: string): bool =
    if node == nil:
      return false
    if node.path == target:
      return true
    if node.path.len == 0 or
        target.startsWith(node.path & "/") or node.path == "/":
      tv.ensureLoaded(node)
      for child in node.children:
        if descend(tv, child, target):
          node.expanded = true
          return true
    false
  for root in tv.roots:
    if descend(tv, root, path):
      tv.selectedPath = path
      return true
  false

proc rowOfPath*(tv: TreeView; rows: seq[TreeRow]; path: string): int =
  result = -1
  for i, row in rows:
    if row.node.path == path and path.len > 0:
      return i

proc loadExpanded(node: TreeNode; tv: var TreeView) =
  if node == nil:
    return
  if node.expanded:
    tv.ensureLoaded(node)
    for child in node.children:
      loadExpanded(child, tv)
  else:
    tv.ensureLoaded(node)

proc drawTree*(tv: var TreeView; r: Rect; focused: bool) =
  sunkenRect(r)
  let inner = rect(r.x + 2, r.y + 2, r.w - 4, r.h - 4)
  fillRect(inner, cWindow)

  for root in tv.roots:
    loadExpanded(root, tv)
  var rows = tv.flatten()
  let total = rows.len
  let visible = max(1, inner.h div rowH)
  let selIdx = tv.rowOfPath(rows, tv.selectedPath)
  if selIdx >= 0:
    if selIdx < tv.scrollTop:
      tv.scrollTop = selIdx
    elif selIdx >= tv.scrollTop + visible:
      tv.scrollTop = selIdx - visible + 1
  if tv.scrollTop > max(0, total - visible):
    tv.scrollTop = max(0, total - visible)
  if tv.scrollTop < 0:
    tv.scrollTop = 0

  setClipRect(inner)
  for vi in 0 ..< visible:
    let idx = tv.scrollTop + vi
    if idx >= total:
      break
    let row = rows[idx]
    let node = row.node
    let ry = inner.y + vi * rowH
    let indent = row.depth * 16

    # dotted connector lines to ancestors' last-child positions are drawn
    # as the classic vertical guides at each level
    for lvl in 1 ..< row.depth:
      let gx = inner.x + 4 + lvl * 16 + 4
      var yy = inner.y
      while yy < inner.y + inner.h:
        drawPoint(gx, yy, cMidShadow)
        yy += 3
    if row.depth > 0:
      # horizontal stub from parent guide to box
      let px = inner.x + 4 + (row.depth - 1) * 16 + 4
      let bx = inner.x + 4 + indent
      var xx = px
      while xx < bx + 1:
        drawPoint(xx, ry + rowH div 2, cMidShadow)
        xx += 3

    # expand/collapse box
    var boxR: Rect
    tv.ensureLoaded(node)
    let hasChildren = node.children.len > 0
    if hasChildren:
      boxR = rect(inner.x + 4 + indent, ry + 4, 9, 9)
      raisedThin(boxR)
      fillRect(rect(boxR.x + 1, boxR.y + 1, boxR.w - 2, boxR.h - 2), cWindow)
      let cx = boxR.x + 4
      let cy = boxR.y + 4
      drawLine(cx - 3, cy, cx + 3, cy, cText)
      if not node.expanded:
        drawLine(cx, cy - 3, cx, cy + 3, cText)

    let iconX = inner.x + 4 + indent + 13
    let kind =
      if node.path.len == 0: icComputer
      elif extractFilename(node.path) == "Desktop" and
           node.path == getHomeDir() / "Desktop": icDesktop
      elif node.expanded: icFolderOpen
      else: icFolder
    drawIcon(kind, iconX, ry + 1, 16)

    let labelX = iconX + 20
    let isSel = node.path.len > 0 and node.path == tv.selectedPath
    let rowRect = rect(inner.x, ry, inner.w, rowH)
    if isSel:
      fillRect(rowRect, cSelection)
      discard drawText(font, labelX, ry + 2, node.label,
                       cSelectionText, cSelection)
    else:
      discard drawText(font, labelX, ry + 2, node.label, cText, cWindow)
    if focused and isSel:
      dottedRect(rect(labelX - 2, ry + 1,
                      min(inner.w - (labelX - inner.x) - 2,
                          textWidth(node.label) + 5),
                      rowH - 3))
    rows[idx].rect = rowRect
    rows[idx].boxRect = boxR

  tv.rows = rows
  setClipRect(rect(0, 0, winW, winH))

  # vertical scrollbar when needed
  if total > visible:
    var sb: ScrollBar
    sb.total = total
    sb.visible = visible
    sb.first = tv.scrollTop
    drawScrollBar(sb, rect(r.x + r.w - 16, r.y + 2, 14, r.h - 4))
    tv.scrollBar = sb

proc ensureVisible*(tv: var TreeView; idx: int) =
  # visible count is recomputed in draw; use last rows + approx via height unknown here,
  # so this only clamps the top; draw() does the precise adjustment.
  if idx < tv.scrollTop:
    tv.scrollTop = idx

proc moveSelection*(tv: var TreeView; delta: int) =
  let rows = tv.flatten()
  if rows.len == 0:
    return
  var cur = tv.rowOfPath(rows, tv.selectedPath)
  if cur < 0:
    cur = 0
  let next = clamp(cur + delta, 0, rows.len - 1)
  tv.selectedPath = rows[next].node.path
  if next < tv.scrollTop:
    tv.scrollTop = next

proc toggleExpanded*(tv: var TreeView; node: TreeNode) =
  if node == nil:
    return
  if not node.expanded:
    tv.ensureLoaded(node)
  node.expanded = not node.expanded

proc selectAndExpandTo*(tv: var TreeView; path: string) =
  discard tv.revealPath(path)
