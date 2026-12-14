# FileMan

a classic Windows 2000-style file manager, written in Nim on top of
[uirelays](https://github.com/nim-lang/uirelays). lightweight. no electron.
no browser runtime — every button, bevel and pixel is drawn by hand
with uirelays drawing primitives.

![screenshot](screenshot.png)

---

## what it is

an authentic 1998–2001 Explorer clone for Linux: menu bar, toolbar,
address bar, folder tree on the left, file list on the right, status
bar at the bottom. everything is real filesystem data — no fake
drives, no placeholder entries.

## features

- **menu bar** — File / Edit / View / Go / Favorites / Tools / Help,
  with underlined mnemonics and working check/radio marks
- **toolbar** — Back, Forward, Up, Search, Folders toggle, Views combo
- **address bar** — type a path, press Enter or Go (`Ctrl+L` to focus)
- **folder tree** — Desktop + My Computer (Filesystem, Home, XDG
  folders, mounted volumes), lazy loading, +/- boxes, dotted
  connector lines, keyboard navigation
- **four views** — Large Icons, Small Icons, List, Details
  (sortable Name / Type / Size / Modified columns)
- **hand-drawn icons** — yellow folders, documents, images, archives,
  executables, shortcut arrows. no emoji, no image files
- **search** — live filtering as you type (`Ctrl+F`)
- **multi-selection** — click, `Ctrl+click`, `Shift+click`,
  `Ctrl+A`, `Space` toggles; status bar shows selected count and size
- **file operations** — copy / cut / paste, rename (`F2`), delete
  (confirmation dialog), new folder, new file, properties dialog
  (General + Security tabs), open-with, folder options, favorites
  (persisted in `~/.config/fileman/favorites`)
- **background work** — copy/move/delete of large trees runs on a
  worker thread; the UI stays responsive and shows progress in the
  status bar
- **hidden files** toggle, free-space readout, empty-folder handling,
  type-ahead search in the list (`type "src"` to jump)

## keyboard

| key | action |
|---|---|
| `Up/Down/Left/Right`, `Home/End`, `PgUp/PgDn` | move in list / tree |
| `Enter` | open |
| `Alt+Enter` | properties |
| `Backspace` | up one folder |
| `Alt+Left/Right/Up/Home` | back / forward / up / home |
| `Delete`, `F2` | delete / rename |
| `Ctrl+C/X/V/A` | copy / cut / paste / select all |
| `Ctrl+L` | focus address bar |
| `Ctrl+F` | search |
| `Ctrl+T` | new folder |
| `F5` | refresh |
| `F6` / `Tab` | cycle panes (list → tree → address → search) |
| `Alt+F/E/V/G/T/H` | open menus |
| letters | type-ahead jump in the list |

## install

requirements: nim >= 2.2.6. on Linux the **X11 backend** of uirelays
is used by default (designed and tested on Void Linux + X11); the
window manager keeps its own decorations, only the client area is
classic-styled.

```sh
git clone https://github.com/Voctl/FileMan
cd FileMan
nimble install uirelays
nimble build -d:release
./ui                 # optional start folder: ./ui /some/path
```

run the tests:

```sh
nimble test
```

## structure

```
FileMan/
├── src/
│   ├── ui.nim               # app: layout, event dispatch, actions
│   ├── fmlogic.nim          # filesystem backend (pure, tested)
│   ├── appstatefile.nim     # navigation history + clipboard state
│   └── classic/
│       ├── theme.nim        # Win98 palette, bevels, text helpers
│       ├── icons.nim        # hand-drawn 16px/32px icons
│       ├── widgets.nim      # buttons, text input, combo, scrollbar…
│       ├── treeview.nim     # folder tree pane
│       ├── listview.nim     # details/small/large/list views
│       ├── menus.nim        # menu bar + popup/context menus
│       └── dialogs.nim      # modal classic dialogs
├── tests/                   # headless unit tests (backend)
├── config.nims              # threads:on (background file operations)
├── fileman.nimble
├── screenshot.png
└── LICENSE
```

## why not electron

because a file manager doesn't need a javascript runtime.
uirelays talks directly to X11. that's it.

---

## license

MIT.
