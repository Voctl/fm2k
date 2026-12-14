import std/[os, unittest]
import appstatefile
import fmlogic

const root = "/tmp/fileman-test-appstate"

proc makeTree() =
  if dirExists(root):
    removeDir(root)
  createDir(root / "a" / "b")
  writeFile(root / "a" / "b" / "deep.txt", "deep")
  writeFile(root / "a" / "mid.txt", "mid")
  writeFile(root / ".hiddenfile", "h")

suite "navigation state":
  setup:
    makeTree()

  test "initState lists parent entry first, hidden excluded":
    initState(root)
    check appState.currentPath == root
    check appState.items[0].isParent
    check appState.items[0].name == "/tmp"
    var sawHidden = false
    for item in appState.items:
      if extractFilename(item.name) == ".hiddenfile":
        sawHidden = true
    check not sawHidden

  test "showHidden toggle affects refresh":
    initState(root)
    appState.showHidden = true
    refresh()
    var sawHidden = false
    for item in appState.items:
      if extractFilename(item.name) == ".hiddenfile":
        sawHidden = true
    check sawHidden

  test "root has no parent entry":
    initState("/")
    check appState.items.len == 0 or not appState.items[0].isParent

  test "goUp, goBack, goForward and history clearing":
    initState(root)
    check navigateTo(root / "a")
    check navigateTo(root / "a" / "b")
    check appState.canGoBack
    check goUp()
    check appState.currentPath == root / "a"
    check goBack()
    check appState.currentPath == root / "a" / "b"
    check goForward()
    check appState.currentPath == root / "a"
    check navigateTo(root)
    check not appState.canGoForward

  test "navigateTo rejects files and missing paths without side effects":
    initState(root)
    check not navigateTo(root / "a" / "mid.txt")
    check not navigateTo(root / "missing")
    check appState.currentPath == root
    check not appState.canGoBack

  test "navigateTo same folder refreshes without growing history":
    initState(root)
    check navigateTo(root)
    check not appState.canGoBack

  test "refresh climbs out of a deleted folder":
    initState(root / "a" / "b")
    removeDir(root / "a" / "b")
    refresh()
    check appState.currentPath == root / "a"

  test "goHome lands in the home directory":
    initState(root)
    check goHome()
    check appState.currentPath == normalizeAbsolutePath(getHomeDir())

  test "selectedItem guards bounds":
    initState(root)
    check selectedItem(-1).name == ""
    check selectedItem(9999).name == ""
    check selectedItem(0).isParent

  test "initState accepts a file path and uses its folder":
    initState(root / "a" / "mid.txt")
    check appState.currentPath == root / "a"
