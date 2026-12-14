# Package

version       = "0.3.0"
author        = "Denis-ctr"
description   = "Classic Windows 2000-style file manager (Nim + uirelays)"
license       = "MIT"
srcDir        = "src"
bin           = @["ui"]


# Dependencies

requires "nim >= 2.2.6"
requires "uirelays >= 0.8.0"

task test, "Run the unit tests":
  exec "nim c -r --hints:off --path:src tests/test_fmlogic.nim"
  exec "nim c -r --hints:off --path:src tests/test_appstate.nim"
