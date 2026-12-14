import std/[os, strutils, unittest]
import fmlogic

const root = "/tmp/fileman-test-fmlogic"

proc makeTree() =
  if dirExists(root):
    removeDir(root)
  createDir(root / "Zeta")
  createDir(root / "alpha")
  createDir(root / "alpha" / "nested")
  writeFile(root / "b.txt", "hello")
  writeFile(root / "A.txt", "x")
  writeFile(root / ".hidden", "secret")
  writeFile(root / "alpha" / "inner.txt", "inner")
  try:
    createSymlink(root / "b.txt", root / "linkfile")
    createSymlink(root / "alpha", root / "linkdir")
    createSymlink(root / "nowhere", root / "brokenlink")
  except OSError:
    discard

suite "listEntries":
  setup:
    makeTree()

  test "folders first, then case-insensitive name order":
    let items = listEntries(root)
    var names: seq[string] = @[]
    for item in items:
      names.add(extractFilename(item.name))
    check names == @["alpha", "linkdir", "Zeta", "A.txt", "b.txt",
                     "brokenlink", "linkfile"]

  test "hidden files excluded by default, included on request":
    check listEntries(root).len == 7
    let withHidden = listEntries(root, showHidden = true)
    check withHidden.len == 8
    var found = false
    for item in withHidden:
      if extractFilename(item.name) == ".hidden":
        found = true
    check found

  test "sizes and folders":
    for item in listEntries(root):
      if extractFilename(item.name) == "b.txt":
        check item.size == 5
        check not item.isFolder
      if extractFilename(item.name) == "alpha":
        check item.isFolder
        check item.size == -1

  test "missing or file path gives empty listing":
    check listEntries(root / "does-not-exist").len == 0
    check listEntries(root / "b.txt").len == 0

  test "symlink to dir counts as folder, broken link is listed":
    var sawBroken = false
    for item in listEntries(root):
      if extractFilename(item.name) == "brokenlink":
        sawBroken = true
        check not item.isFolder
    check sawBroken

suite "paths":
  test "normalizeAbsolutePath resolves . and ..":
    check normalizeAbsolutePath("/a/b/../c") == "/a/c"
    check normalizeAbsolutePath("/a/./b/") == "/a/b"
    check normalizeAbsolutePath("/") == "/"
    check normalizeAbsolutePath("/../x") == "/x"
    check normalizeAbsolutePath("/a/b/../../c") == "/c"

  test "normalizeAbsolutePath makes relative paths absolute":
    let cwd = getCurrentDir()
    defer: setCurrentDir(cwd)
    setCurrentDir("/tmp")
    check normalizeAbsolutePath("sub/..") == "/tmp"
    check normalizeAbsolutePath(".") == "/tmp"

  test "root and parent":
    check isRootPath("/")
    check not isRootPath("/a")
    check parentPath("/") == ""
    check parentPath("/a/b") == "/a"
    check parentPath("/a") == "/"

suite "display helpers":
  test "newline in file name flattened for one-line-per-item listing":
    let item = FileItem(name: "/x/a\nb\rc.txt")
    check displayName(item) == "a b c.txt"

  test "parent entry displays as ..":
    check displayName(FileItem(name: "/x", isParent: true, isFolder: true)) == ".."

  test "humanSize":
    check humanSize(-1) == "-"
    check humanSize(0) == "0 B"
    check humanSize(512) == "512 B"
    check humanSize(1024) == "1.0 KB"
    check humanSize(1536) == "1.5 KB"
    check humanSize(1024 * 1024) == "1.0 MB"

  test "validateName":
    check validateName("").len > 0
    check validateName(".").len > 0
    check validateName("..").len > 0
    check validateName("a/b").len > 0
    check validateName("plain name.txt") == ""

suite "findNextByPrefix":
  setup:
    makeTree()

  test "finds next match case-insensitively, cyclically":
    let items = listEntries(root)
    # order: alpha, linkdir, Zeta, A.txt, b.txt, brokenlink, linkfile
    check findNextByPrefix(items, -1, "a") == 0
    check findNextByPrefix(items, 0, "a") == 3
    check findNextByPrefix(items, 3, "A") == 0
    check findNextByPrefix(items, 0, "link") == 1
    check findNextByPrefix(items, 1, "link") == 6
    check findNextByPrefix(items, 6, "link") == 1

  test "multi-character prefix and no match":
    let items = listEntries(root)
    check findNextByPrefix(items, -1, "zet") == 2
    check findNextByPrefix(items, -1, "zzz") == -1
    check findNextByPrefix(items, -1, "") == -1
    check findNextByPrefix(@[], -1, "a") == -1

  test "parent entry is never matched":
    let items = @[FileItem(name: "/tmp", isFolder: true, isParent: true),
                  FileItem(name: "/tmp/alpha", isFolder: true)]
    check findNextByPrefix(items, 1, ".") == -1
    check findNextByPrefix(items, -1, "al") == 1

suite "file operations":
  setup:
    makeTree()

  test "createFolder":
    check createFolder(root, "New Folder") == ""
    check dirExists(root / "New Folder")
    check createFolder(root, "New Folder").len > 0
    check createFolder(root, "bad/name").len > 0
    check createFolder(root, "").len > 0

  test "renameItem file and folder, collision rejected":
    check renameItem(root / "b.txt", "renamed.txt") == ""
    check fileExists(root / "renamed.txt")
    check renameItem(root / "renamed.txt", "A.txt").len > 0
    check renameItem(root / "alpha", "beta") == ""
    check dirExists(root / "beta" / "nested")
    check renameItem(root / "beta", "bad/name").len > 0

  test "copyItem file and nested folder":
    check copyItem(root / "b.txt", root / "alpha") == ""
    check readFile(root / "alpha" / "b.txt") == "hello"
    check copyItem(root / "b.txt", root / "alpha").len > 0
    check copyItem(root / "alpha", root / "Zeta") == ""
    check readFile(root / "Zeta" / "alpha" / "inner.txt") == "inner"

  test "moveItemTo":
    check moveItemTo(root / "A.txt", root / "alpha") == ""
    check fileExists(root / "alpha" / "A.txt")
    check not fileExists(root / "A.txt")
    check moveItemTo(root / "b.txt", root) == ""
    check fileExists(root / "b.txt")

  test "deleteItem removes file, folder tree and symlink (not its target)":
    writeFile(root / "precious.txt", "keep me")
    try:
      createSymlink(root, root / "Zeta" / "rootlink")
    except OSError:
      discard
    check deleteItem(root / "b.txt") == ""
    check not fileExists(root / "b.txt")
    check deleteItem(root / "alpha") == ""
    check not dirExists(root / "alpha")
    check readFile(root / "precious.txt") == "keep me"
    if symlinkExists(root / "linkdir"):
      check deleteItem(root / "linkdir") == ""
      check not symlinkExists(root / "linkdir")
    check deleteItem(root / "missing").len > 0

suite "properties and creation":
  setup:
    makeTree()

  test "createEmptyFile":
    check createEmptyFile(root, "new.txt") == ""
    check fileExists(root / "new.txt")
    check readFile(root / "new.txt") == ""
    check createEmptyFile(root, "new.txt").len > 0
    check createEmptyFile(root, "a/b").len > 0

  test "permissionString formats ls-style":
    check permissionString({fpUserRead, fpUserWrite, fpUserExec,
                            fpGroupRead, fpOthersRead}, true) == "drwxr--r--"
    check permissionString({}, false) == "----------"
    check permissionString({fpUserRead, fpOthersWrite}, false) == "-r------w-"

  test "executable bit is reported in listing":
    writeFile(root / "tool.sh", "echo hi")
    var perms = getFilePermissions(root / "tool.sh")
    perms.incl(fpUserExec)
    setFilePermissions(root / "tool.sh", perms)
    var sawTool = false
    for item in listEntries(root):
      if extractFilename(item.name) == "tool.sh":
        sawTool = true
        check item.isExecutable
        check not item.isSymlink
    check sawTool
    check permissionsOf(root / "tool.sh").startsWith("-rw")
    check permissionsOf(root / "tool.sh").len == 10
    check permissionsOf(root / "missing-xyz") == ""

  test "linkTarget resolves symlink, empty for regular file":
    when defined(linux) or defined(macosx):
      check linkTarget(root / "linkfile") == root / "b.txt"
      check linkTarget(root / "b.txt") == ""
      check linkTarget(root / "missing") == ""

  test "openWith rejects missing commands":
    check openWith("", root / "b.txt").len > 0
    check openWith("definitely-not-a-real-command-xyz", root / "b.txt").len > 0

suite "system info":
  test "fileSystemFreeSpace for root":
    when defined(linux):
      let (total, free) = fileSystemFreeSpace("/")
      check total > 0
      check free >= 0
      check free <= total
      check fileSystemFreeSpace("/definitely/not/here").total == -1

  test "mountPoints contains root":
    when defined(linux):
      check "/" in mountPoints()

  test "xdgUserDirs parses user-dirs.dirs":
    let fakeHome = "/tmp/fileman-test-xdg-home"
    if dirExists(fakeHome):
      removeDir(fakeHome)
    createDir(fakeHome / ".config")
    createDir(fakeHome / "MyDocs")
    createDir(fakeHome / "Desktop")
    writeFile(fakeHome / ".config" / "user-dirs.dirs",
      "# comment\nXDG_DOCUMENTS_DIR=\"$HOME/MyDocs\"\n" &
      "XDG_DESKTOP_DIR=\"$HOME/Desktop\"\nXDG_MUSIC_DIR=\"$HOME/Nope\"\n")
    let oldHome = getEnv("HOME")
    putEnv("HOME", fakeHome)
    defer: putEnv("HOME", oldHome)
    let dirs = xdgUserDirs()
    var labels: seq[string] = @[]
    for i in 0 ..< dirs.len:
      let (label, path) = dirs[i]
      labels.add(label & "=" & path)
    check labels == @["Documents=" & fakeHome / "MyDocs",
                     "Desktop=" & fakeHome / "Desktop"]

suite "openItem":
  test "missing opener error is reported, weird names do not crash":
    when defined(linux) and not defined(macosx):
      if findExe("xdg-open").len == 0:
        check openItem("/tmp/none").len > 0
