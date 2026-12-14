## Application state: current folder, navigation history and clipboard.
## Kept separate from the GUI (see ui.nim) so navigation can be tested
## without a display.

import std/os
import fmlogic

type
  AppState* = object
    currentPath*: string
    items*: seq[FileItem]        ## listing; first entry may be the ".." parent
    showHidden*: bool
    backStack*: seq[string]
    forwardStack*: seq[string]
    clipboard*: seq[string]      ## paths copied/cut most recently
    clipboardMove*: bool         ## true = cut (move), false = copy

var
  appState*: AppState

proc canGoBack*(state: AppState): bool =
  state.backStack.len > 0

proc canGoForward*(state: AppState): bool =
  state.forwardStack.len > 0

proc refreshState*(state: var AppState) =
  ## Re-reads the folder in `state`. If it was deleted/moved underneath us
  ## we walk up to the nearest existing ancestor instead of showing nothing.
  if state.currentPath.len == 0:
    state.currentPath = getCurrentDir()
  var path = normalizeAbsolutePath(state.currentPath)
  while not dirExists(path):
    let parent = parentPath(path)
    if parent.len == 0:
      path = normalizeAbsolutePath(getCurrentDir())
      break
    path = parent
  state.currentPath = path

  var res: seq[FileItem] = @[]
  let parent = parentPath(path)
  if parent.len > 0:
    res.add(FileItem(name: parent, isFolder: true, isParent: true, size: -1))
  res.add(listEntries(path, state.showHidden))
  state.items = res

proc refresh*() =
  refreshState(appState)

proc navigateTo*(path: string): bool =
  ## Navigates to `path` (pushing the old folder onto the back stack).
  ## Returns false - and changes nothing - when `path` is not a directory.
  let target = normalizeAbsolutePath(path)
  if not dirExists(target):
    return false
  if target == appState.currentPath:
    refresh()
    return true
  if appState.currentPath.len > 0:
    appState.backStack.add(appState.currentPath)
  appState.forwardStack.setLen(0)
  appState.currentPath = target
  refresh()
  true

proc popUsable(stack: var seq[string]): string =
  ## Pops history entries until one still exists; "" when exhausted.
  while stack.len > 0:
    let candidate = stack.pop()
    if dirExists(candidate):
      return candidate
  ""

proc goBack*(): bool =
  let target = popUsable(appState.backStack)
  if target.len == 0:
    return false
  appState.forwardStack.add(appState.currentPath)
  appState.currentPath = target
  refresh()
  true

proc goForward*(): bool =
  let target = popUsable(appState.forwardStack)
  if target.len == 0:
    return false
  appState.backStack.add(appState.currentPath)
  appState.currentPath = target
  refresh()
  true

proc goUp*(): bool =
  let parent = parentPath(appState.currentPath)
  if parent.len == 0:
    return false
  navigateTo(parent)

proc goHome*(): bool =
  navigateTo(getHomeDir())

proc selectedItem*(index: int): FileItem =
  ## Listing entry at `index`, or a nameless item when out of range.
  if index >= 0 and index < appState.items.len:
    result = appState.items[index]
  else:
    result = FileItem(name: "")

proc initState*(startPath = "") =
  ## Starts in `startPath` (a file path means its containing folder),
  ## falling back to the working directory.
  appState = AppState(currentPath: getCurrentDir(), showHidden: false)
  var start = startPath
  if start.len > 0 and fileExists(start):
    start = parentDir(absolutePath(start))
  if start.len > 0:
    let normalized = normalizeAbsolutePath(start)
    if dirExists(normalized):
      appState.currentPath = normalized
  refresh()
