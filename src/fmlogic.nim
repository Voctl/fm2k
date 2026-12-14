## Core file-system logic for FileMan.
## Everything in this module is GUI-free so it can be unit tested headlessly.

import std/[algorithm, os, osproc, strutils, times]

type
  FileItem* = object
    name*: string      ## full path of the entry
    isFolder*: bool
    isParent*: bool    ## synthetic ".." entry pointing at the parent dir
    isSymlink*: bool
    isExecutable*: bool
    size*: int64       ## bytes; -1 for folders / unknown
    modified*: Time    ## last modification time

proc pathExists*(path: string): bool =
  fileExists(path) or dirExists(path) or symlinkExists(path)

proc normalizeAbsolutePath*(path: string): string =
  ## Lexically normalize `path` to an absolute path: expands `~`, resolves
  ## `.` and `..` segments and drops duplicate/trailing separators.
  ## Symlinks inside the path are intentionally left unresolved.
  var p = expandTilde(path)
  if not isAbsolute(p):
    p = absolutePath(p)

  var prefix = ""
  var rest = p
  when defined(windows):
    if rest.len >= 2 and rest[1] == ':':
      prefix = rest[0 .. 1]
      rest = rest[2 .. ^1]

  var seps: set[char] = {'/'}
  when defined(windows):
    seps.incl('\\')

  var parts: seq[string] = @[]
  for part in rest.split(seps):
    if part.len == 0 or part == ".":
      continue
    if part == "..":
      if parts.len > 0:
        parts.setLen(parts.len - 1)
      continue
    parts.add(part)

  if prefix.len > 0:
    result = prefix & "/" & parts.join("/")
  else:
    result = "/" & parts.join("/")

proc isRootPath*(path: string): bool =
  let n = normalizeAbsolutePath(path)
  if n == "/":
    return true
  when defined(windows):
    if n.len == 3 and n[1] == ':' and n[2] == '/':
      return true
  false

proc parentPath*(path: string): string =
  ## Parent of `path`, or "" when `path` is a root ("/", "C:\\").
  let n = normalizeAbsolutePath(path)
  if isRootPath(n):
    return ""
  result = parentDir(n)
  if result.len == 0:
    result = "/"

proc cmpItems(a, b: FileItem): int =
  if a.isFolder != b.isFolder:
    return (if a.isFolder: -1 else: 1)
  let an = extractFilename(a.name).toLowerAscii
  let bn = extractFilename(b.name).toLowerAscii
  if an < bn: -1
  elif an > bn: 1
  else: 0

proc listEntries*(path: string, showHidden = false): seq[FileItem] =
  ## Entries of `path` (folders first, then case-insensitive name order).
  ## Hidden files (leading `.`) are skipped unless `showHidden` is true.
  ## Returns an empty seq for missing/unreadable directories instead of
  ## raising, so the GUI can never crash on a vanished folder.
  result = @[]
  if not dirExists(path):
    return
  try:
    for kind, entry in walkDir(path):
      if not showHidden and extractFilename(entry).startsWith("."):
        continue
      var item = FileItem(name: entry, size: -1)
      item.isFolder = kind in {pcDir, pcLinkToDir}
      item.isSymlink = kind in {pcLinkToFile, pcLinkToDir}
      try:
        let info = getFileInfo(entry, followSymlink = false)
        item.modified = info.lastWriteTime
        item.isExecutable =
          info.permissions * {fpUserExec, fpGroupExec, fpOthersExec} != {}
        if not item.isFolder:
          item.size = info.size
      except OSError:
        discard
      result.add(item)
  except OSError:
    return @[]
  result.sort(cmpItems)

proc displayName*(item: FileItem): string =
  ## Name as shown in the (line based) listing. Newlines / carriage returns
  ## in file names are flattened so every item stays on exactly one line.
  if item.isParent:
    return ".."
  result = extractFilename(item.name)
  for i in 0 ..< result.len:
    if result[i] in {'\n', '\r'}:
      result[i] = ' '

proc findNextByPrefix*(items: seq[FileItem], current: int, prefix: string): int =
  ## Cyclic type-ahead search (like the Win98 list view): first entry after
  ## `current` whose display name starts with `prefix` (case-insensitive).
  ## The synthetic parent entry is skipped. Returns -1 when nothing matches.
  if prefix.len == 0 or items.len == 0:
    return -1
  let query = prefix.toLowerAscii
  for step in 1 .. items.len:
    let idx = (current + step) mod items.len
    if items[idx].isParent:
      continue
    if displayName(items[idx]).toLowerAscii.startsWith(query):
      return idx
  -1

proc humanSize*(bytes: int64): string =
  if bytes < 0:
    return "-"
  const units = ["B", "KB", "MB", "GB", "TB"]
  var value = bytes.float
  var unit = 0
  while value >= 1024 and unit < units.len - 1:
    value /= 1024
    unit += 1
  if unit == 0:
    result = $bytes & " B"
  else:
    result = formatFloat(value, ffDecimal, 1) & " " & units[unit]

proc validateName*(name: string): string =
  ## Returns "" when `name` is a usable single entry name, else an error.
  if name.len == 0:
    return "Name cannot be empty."
  if name == "." or name == "..":
    return "Invalid name."
  if '/' in name:
    return "Name cannot contain '/'."
  when defined(windows):
    if '\\' in name:
      return "Name cannot contain '\\'."
  ""

proc createFolder*(parent, name: string): string =
  ## Creates `parent/name`. Returns "" on success, an error message otherwise.
  let err = validateName(name)
  if err.len > 0:
    return err
  let dest = parent / name
  if pathExists(dest):
    return "An entry with that name already exists."
  try:
    createDir(dest)
  except OSError as e:
    return e.msg
  ""

proc renameItem*(path, newName: string): string =
  ## Renames the entry at `path` in place. Returns "" on success.
  let err = validateName(newName)
  if err.len > 0:
    return err
  let dest = parentDir(path) / newName
  if normalizeAbsolutePath(dest) == normalizeAbsolutePath(path):
    return ""
  if pathExists(dest):
    return "An entry with that name already exists."
  if not pathExists(path):
    return "The item no longer exists."
  try:
    let info = getFileInfo(path, followSymlink = false)
    if info.kind == pcDir:
      moveDir(path, dest)
    else:
      moveFile(path, dest)
  except OSError as e:
    return e.msg
  ""

proc deleteItem*(path: string): string =
  ## Permanently deletes `path` (a folder is removed recursively).
  ## Symlinks are removed themselves; their target is never touched.
  ## Returns "" on success. Callers should ask the user to confirm first.
  if not pathExists(path):
    return "The item no longer exists."
  try:
    let info = getFileInfo(path, followSymlink = false)
    if info.kind == pcDir:
      removeDir(path)
    else:
      removeFile(path)
  except OSError as e:
    return e.msg
  ""

proc copyRecursive(src, dest: string): string =
  ## Copies `src` to the not-yet-existing `dest`. "" on success.
  try:
    let info = getFileInfo(src, followSymlink = false)
    if info.kind == pcDir or info.kind == pcLinkToDir:
      createDir(dest)
      for _, entry in walkDir(src):
        let err = copyRecursive(entry, dest / extractFilename(entry))
        if err.len > 0:
          return err
    elif info.isSpecial:
      return "Cannot copy special file: " & src
    else:
      copyFile(src, dest)
  except OSError as e:
    return e.msg
  ""

proc copyItem*(src, destDir: string): string =
  ## Copies `src` into `destDir`, keeping its name.
  ## Returns "" on success, an error message otherwise (incl. name clash).
  if not pathExists(src):
    return "The item no longer exists."
  let dest = destDir / extractFilename(src)
  if pathExists(dest):
    return "An entry with that name already exists in the destination."
  copyRecursive(src, dest)

proc moveItemTo*(src, destDir: string): string =
  ## Moves `src` into `destDir`. Moving into the current folder is a no-op.
  ## Falls back to copy+delete when rename across devices is not possible.
  if not pathExists(src):
    return "The item no longer exists."
  if normalizeAbsolutePath(parentDir(src)) == normalizeAbsolutePath(destDir):
    return ""
  let dest = destDir / extractFilename(src)
  if pathExists(dest):
    return "An entry with that name already exists in the destination."
  try:
    let info = getFileInfo(src, followSymlink = false)
    if info.kind == pcDir:
      moveDir(src, dest)
    else:
      moveFile(src, dest)
  except OSError:
    let err = copyRecursive(src, dest)
    if err.len > 0:
      return err
    let delErr = deleteItem(src)
    if delErr.len > 0:
      return delErr
  ""

proc openItem*(path: string): string =
  ## Opens `path` with the OS default application, without involving a
  ## shell (file names with quotes/spaces/`$()`, etc. stay safe).
  ## Returns "" on success, an error message otherwise.
  when defined(windows):
    let opener = "explorer"
    let args = @[path]
  elif defined(macosx):
    let opener = "open"
    let args = @[path]
  else:
    let opener = "xdg-open"
    let args = @[path]
    if findExe(opener).len == 0:
      return "xdg-open not found. Install xdg-utils to open files."
  try:
    let procHandle = startProcess(opener, args = args)
    procHandle.close()
  except OSError as e:
    return e.msg
  ""

proc createEmptyFile*(parent, name: string): string =
  ## Creates an empty file `parent/name`. Returns "" on success.
  let err = validateName(name)
  if err.len > 0:
    return err
  let dest = parent / name
  if pathExists(dest):
    return "An entry with that name already exists."
  try:
    writeFile(dest, "")
  except OSError as e:
    return e.msg
  ""

proc openWith*(command, path: string): string =
  ## Opens `path` with a user given command (no shell involved).
  ## Returns "" on success, an error message otherwise.
  if command.len == 0:
    return "No command given."
  if findExe(command).len == 0 and not fileExists(command):
    return "Command not found: " & command
  try:
    let procHandle = startProcess(command, args = @[path])
    procHandle.close()
  except OSError as e:
    return e.msg
  ""

proc permissionString*(perms: set[FilePermission], isDir: bool): string =
  ## Classic `ls -l` style permission string, e.g. "drwxr-xr-x".
  result = (if isDir: "d" else: "-")
  let trip: array[9, tuple[p: FilePermission, ch: char]] = [
    (fpUserRead, 'r'), (fpUserWrite, 'w'), (fpUserExec, 'x'),
    (fpGroupRead, 'r'), (fpGroupWrite, 'w'), (fpGroupExec, 'x'),
    (fpOthersRead, 'r'), (fpOthersWrite, 'w'), (fpOthersExec, 'x')]
  for i in 0 ..< trip.len:
    let (perm, ch) = trip[i]
    result.add(if perm in perms: ch else: '-')

proc permissionsOf*(path: string): string =
  ## Permission string of `path` itself (symlinks not followed), "" on error.
  try:
    let info = getFileInfo(path, followSymlink = false)
    result = permissionString(info.permissions, info.kind == pcDir)
  except OSError:
    result = ""

proc linkTarget*(path: string): string =
  ## Raw target of a symlink (may be relative), "" when not a symlink
  ## or on platforms without readlink support here.
  when defined(linux) or defined(macosx):
    const libcName = (when defined(macosx): "libc.dylib" else: "libc.so.6")
    proc cReadlink(path: cstring, buf: ptr char, bufsiz: csize_t): cint {.
      importc: "readlink", cdecl, dynlib: libcName.}
    if not symlinkExists(path):
      return ""
    var buf: array[4096, char]
    let n = cReadlink(path.cstring, addr buf[0], csize_t(buf.len))
    if n <= 0:
      return ""
    result = newString(n)
    for i in 0 ..< n:
      result[i] = buf[i]
  else:
    discard path
    ""

proc fileSystemFreeSpace*(path: string): tuple[total, free: int64] =
  ## Total/free bytes of the filesystem holding `path` (statvfs).
  ## (-1, -1) when unavailable (unsupported platform or bad path).
  when defined(linux):
    type Statvfs = object
      f_bsize, f_frsize, f_blocks, f_bfree, f_bavail: culong
      f_files, f_ffree, f_favail, f_fsid, f_flag, f_namemax: culong
      f_spare: array[6, cint]
    proc cStatvfs(path: cstring, buf: ptr Statvfs): cint {.
      importc: "statvfs", cdecl, dynlib: "libc.so.6".}
    var buf: Statvfs
    if cStatvfs(path.cstring, addr buf) != 0 or buf.f_bsize == 0:
      return (-1, -1)
    let total = int64(buf.f_blocks) * int64(buf.f_frsize)
    let free = int64(buf.f_bavail) * int64(buf.f_frsize)
    (total, free)
  else:
    discard path
    (-1, -1)

proc mountPoints*(): seq[string] =
  ## Mount points worth showing in a sidebar: "/", /media/*, /run/media/*,
  ## /mnt/*. Returns @["/"] on non-Linux systems.
  when defined(linux):
    result = @[]
    try:
      for line in readFile("/proc/mounts").splitLines():
        let fields = line.splitWhitespace()
        if fields.len < 2:
          continue
        var mp = fields[1]
        mp = mp.replace("\\040", " ").replace("\\011", "\t").replace("\\012", "\n")
        if mp == "/" or mp.startsWith("/media/") or
            mp.startsWith("/run/media/") or mp.startsWith("/mnt/"):
          if mp notin result:
            result.add(mp)
    except OSError:
      discard
    if result.len == 0:
      result = @["/"]
  else:
    @["/"]

proc xdgUserDirs*(): seq[tuple[label: string, path: string]] =
  ## Standard user directories (Home is added by the caller).
  ## Reads ~/.config/user-dirs.dirs when present and only returns
  ## directories that actually exist.
  let home = getHomeDir()
  const defaults = [
    ("Desktop", "Desktop"), ("Documents", "Documents"),
    ("Downloads", "Downloads"), ("Pictures", "Pictures"),
    ("Music", "Music"), ("Videos", "Videos")]
  var byLabel: seq[tuple[label: string, path: string]] = @[]

  proc addIfExists(label, path: string) =
    if dirExists(path):
      for entry in byLabel:
        if entry.label == label:
          return
      byLabel.add((label, path))

  let configFile = home / ".config" / "user-dirs.dirs"
  if fileExists(configFile):
    let wanted = [
      ("XDG_DESKTOP_DIR", "Desktop"), ("XDG_DOCUMENTS_DIR", "Documents"),
      ("XDG_DOWNLOAD_DIR", "Downloads"), ("XDG_PICTURES_DIR", "Pictures"),
      ("XDG_MUSIC_DIR", "Music"), ("XDG_VIDEOS_DIR", "Videos")]
    try:
      for line in readFile(configFile).splitLines():
        let trimmed = line.strip()
        if trimmed.len == 0 or trimmed.startsWith("#"):
          continue
        let eq = trimmed.find('=')
        if eq < 0:
          continue
        let key = trimmed[0 ..< eq].strip()
        var value = trimmed[eq + 1 .. ^1].strip()
        if value.startsWith("\"") and value.endsWith("\"") and value.len >= 2:
          value = value[1 .. ^2]
        for wi in 0 ..< wanted.len:
          let (wantKey, label) = wanted[wi]
          if key == wantKey:
            if value.startsWith("$HOME"):
              value = normalizeAbsolutePath(home & value[5 .. ^1])
            addIfExists(label, value)
    except OSError:
      discard
  if byLabel.len == 0:
    for di in 0 ..< defaults.len:
      let (label, rel) = defaults[di]
      addIfExists(label, home / rel)
  result = byLabel
