# rivermonad

An xmonad-style tiling window manager for Wayland. It is to xmonad what sway is
to i3: the same model and the same kind of Haskell configuration file, on a
Wayland compositor.

**Documentation: [rivermonad.priet.us](https://rivermonad.priet.us)**:
installation, a getting-started tutorial, the configuration reference, a
page for every module, IPC and FAQ.

![rivermonad demo: tiling, layouts, floating, workspaces, emoji picker, screenshot, launcher and scratchpad](docs/demo.gif)

*Tall, Mirror and three-column layouts with 1 px gaps, resizing, full
screen, a window floated and resized with the mouse, workspaces, the emoji
picker, a region screenshot, the launcher and a scratchpad, with the
[waymobar](https://github.com/prietus/waymobar) bar. Full quality:
[docs/demo.mp4](docs/demo.mp4) (56 s). The setup is in
[examples/dotfiles](examples/dotfiles/README.md).*

![rivermonad screenshot: nvim, fastfetch and a music player tiled in the Tall layout under waymobar](docs/screenshot.png)

*The Tall layout with 6 px gaps: the configuration file in nvim, fastfetch
and a terminal music player, under waymobar.*

rivermonad is **not** a compositor. It runs as the window manager process of
[river](https://codeberg.org/river/river) ≥ 0.4, which splits the compositor
(rendering, input, protocols, Xwayland) from the window manager, connected by
the stable `river-window-management-v1` protocol. Because of this split:

* if rivermonad crashes or restarts, your windows survive;
* rivermonad contains no wlroots, C or FFI code: the Wayland wire protocol is
  implemented in pure Haskell (`Rivermonad.Wayland.Wire`) and the bindings are
  generated from river's XML files (`tools/gen-protocol.py`).

## What works

* `StackSet` with an API compatible with `XMonad.StackSet`: workspaces,
  multiple monitors, floating layer
* layouts `Tall`, `Mirror`, `Full` and `|||`, plus the `Shrink`/`Expand`,
  `IncMasterN`, `NextLayout` and `JumpToLayout` messages
* `ManageHook` with `appId`/`className`, `title`, `isDialog`, `doShift`,
  `doFloat`, `doCenterFloat`, `doFullscreen` and friends
* xmonad's default key bindings (with Super as the modifier), mouse move and
  resize of floating windows, focus follows mouse
* gestures on a touchscreen (`touchBindings`): swipes with several fingers,
  from an edge, pinches
* compositor-drawn borders, client fullscreen requests and `mod-f`
* keyboard, key repeat, touchpad and mouse settings in the config file
  (river's input protocols): xkb layouts/variants/options compiled with
  libxkbcommon, `nextKeyboardLayout`, tap to click, natural scrolling,
  disable while typing, acceleration… The active layout is published over
  IPC (`keyboard_layout`, action `"NextKeyboardLayout"`):

  ```haskell
  , input = def
      { keyboard = def { kbLayout = "us,es", kbOptions = "grp:alt_shift_toggle,caps:escape"
                       , kbRepeat = Just (40, 250) }
      , touchpad = def { tapToClick = Just True, naturalScroll = Just True }
      , mouse    = def { accelProfile = Just AccelFlat }
      }
  ```
* tearing for games: a fullscreen window that asks for it
  (`wp_tearing_control`) makes its output present without vsync, back to
  vsync when it leaves; `allowTearing = False` turns it off. Pair it with
  variable refresh rate (`adaptive_sync on` in kanshi) on real hardware
* drop shadows, drawn by rivermonad as river decorations below windows
  (only under floating windows unless `shadowTiled = True`; none in
  fullscreen):

  ```haskell
  , shadows = Just def { shadowRadius = 18, shadowOffset = (0, 5)
                       , shadowColor = "#000000", shadowOpacity = 0.5 }
  ```
* animations: windows slide to their new place when the layout changes
  and workspaces slide in and out (`animations = Just def`)
* on [river-fx](https://github.com/prietus/river-fx), river drawn with
  SceneFX: rounded corners, translucent windows and blur
  (`effects = Just def`), shadows that follow the corners, and fades when
  windows appear, close and change workspace; bars, launchers and desktop
  widgets take corners, blur, shadows and fades too (`fxLayers`). On plain river none of it
  applies and everything else works the same
* layer-shell (waybar, fuzzel, …), with the space taken by bars excluded
* `~/.config/rivermonad/rivermonad.hs` recompiled with ghc; `mod-q`
  recompiles and restarts while keeping each window's workspace, stack
  position and focus, every workspace's layout state and persistent
  extensible state
* an IPC socket (newline-delimited JSON, like niri's): a state event stream
  and actions, usable from scripts with `rivermonad --ipc`: workspaces,
  layout, windows chosen by app id or title (like sway's criteria), shell
  commands and any action of your configuration by name, which makes room
  for touchpad gestures through libinput-gestures (see
  [the IPC page](https://rivermonad.priet.us/ipc/))
* xmonad's extension points: layouts in `X` (`doLayout`, `handleMessage`),
  `LayoutModifier`, `ExtensibleState`, `handleEventHook`

## Contrib modules

Ports of the most used xmonad-contrib modules ship in the same package, with
the `XMonad.` prefix replaced by `Rivermonad.` (each one is documented on
[the site](https://rivermonad.priet.us/modules/)):

| Module | What it does |
|---|---|
| `Rivermonad.Util.EZConfig` | `additionalKeysP` with `"M-S-<Return>"`-style strings |
| `Rivermonad.Util.SpawnOnce` | `spawnOnce`: start programs once per session, not per restart |
| `Rivermonad.Util.NamedScratchpad` | toggleable scratchpad windows |
| `Rivermonad.Util.ExtensibleState` | typed state for your own modules (`XS.get`/`XS.put`) |
| `Rivermonad.Actions.CycleWS` | `nextWS`, `prevWS`, `toggleWS`, `moveTo Next EmptyWS`, screens |
| `Rivermonad.Actions.WindowGo` | `runOrRaise "firefox" (appId =? "firefox")`: focus a window, or start it |
| `Rivermonad.Actions.WindowBringer` | `gotoMenu`, `bringMenu`: pick a window by name in fuzzel |
| `Rivermonad.Actions.Navigation2D` | `windowGo L`, `windowSwap R`: the neighbour on screen, across monitors |
| `Rivermonad.Actions.Minimize` | `minimizeWindow`, `withLastMinimized maximizeWindowAndFocus`, `restoreMenu` (sway's scratchpad) |
| `Rivermonad.Hooks.WindowSwallowing` | `swallowWindows (appId =? "foot") (appId =? "mpv")`: a program takes its terminal's place |
| `Rivermonad.Actions.CopyWindow` | `windows copyToAll`, `kill1`: one window on several workspaces |
| `Rivermonad.Actions.SpawnOn` | `spawnHere`, `spawnOn "web"` with `manageSpawn`: open where it was started |
| `Rivermonad.Actions.UpdatePointer` | `updatePointer (0.5, 0.5) (1, 1)` in the log hook: the pointer follows the focus |
| `Rivermonad.Actions.MostRecentlyUsed` | `focusPreviousWindow`, `mruMenu`: windows by recent use |
| `Rivermonad.Actions.DynamicWorkspaces` | `selectWorkspace`, `withWorkspace`, `renameWorkspace`, `removeEmptyWorkspace`: workspaces made and removed as you go |
| `Rivermonad.Actions.DynamicProjects` | `dynamicProjects`, `switchProjectPrompt`: a workspace per project, with its directory and the programs it starts with |
| `Rivermonad.Hooks.PositionStoreHooks` | `positionStore`: floating windows open where you left them |
| `Rivermonad.Actions.WithAll` | `sinkAll`: every floating window back into the layout; `killAll`, `withAll` |
| `Rivermonad.Actions.Submap` | `submapP`, `modeP`: key sequences and modes (`M-r` then `h`/`l`) |
| `Rivermonad.Hooks.RefocusLast` | `refocusLast`: closing a window focuses the one used before it |
| `Rivermonad.Hooks.OnPropertyChange` | `onTitleChange`, `onAppIdChange`: rules for windows that rename themselves |
| `Rivermonad.Hooks.WorkspaceHistory` | `workspaceHistoryHook`, `recentWorkspacesMenu` |
| `Rivermonad.Util.NamedActions` | `addDescrKeysP "M-<F1>"`: keys with descriptions and a cheat sheet in fuzzel |
| `Rivermonad.Util.Dmenu` | `menu`, `menuMap`: menus in fuzzel (or any dmenu) without blocking the window manager |
| `Rivermonad.Hooks.ManageHelpers` | `composeOne`, `-?>`, `doRectFloat`, `doFullFloat`, `transience` |
| `Rivermonad.Hooks.InsertPosition` | `insertPosition Below Newer` |
| `Rivermonad.Hooks.StatusBar` | status line for waybar (see below) |
| `Rivermonad.Layout.LayoutModifier` | write your own layout modifiers |
| `Rivermonad.Layout.NoBorders` | `noBorders`, `smartBorders` |
| `Rivermonad.Layout.Spacing` | `spacing`, `spacingWithEdge`, `smartSpacing` (xmonad style) and `gaps`, `gapsWithEdge`, `smartGaps` (exact gap, e.g. 1 px), `incSpacing` |
| `Rivermonad.Layout.ToggleLayouts` | `toggleLayouts (noBorders Full) myLayouts` |
| `Rivermonad.Layout.PerWorkspace` | `onWorkspace "web" Full myLayouts` |
| `Rivermonad.Layout.ThreeColumns` | `ThreeCol`, `ThreeColMid` |
| `Rivermonad.Layout.Grid` | `Grid` |
| `Rivermonad.Layout.CenteredIfSingle` | `centeredIfSingle 0.6 1 tiled`: a lone window centred, not stretched |
| `Rivermonad.Layout.CenteredMaster` | `centerMaster Grid`, `topRightMaster`: the master floats over the others |
| `Rivermonad.Layout.BinarySpacePartition` | `emptyBSP`: each window splits the focused one (`Rotate`, `Swap`, `Shrink`/`Expand`) |
| `Rivermonad.Layout.TwoPane` | `TwoPane (3/100) (1/2)`: master and focused window side by side |
| `Rivermonad.Layout.Tabbed` | `simpleTabbed`, `tabbed theme`: one window at a time under a bar of tabs with their titles |
| `Rivermonad.Layout.Dwindle` | `Dwindle R CW 1 1.1` (Hyprland's dwindle), `Spiral`, `Squeeze` |
| `Rivermonad.Layout.Spiral` | `spiral (6/7)`: a Fibonacci spiral |
| `Rivermonad.Layout.Accordion` | `Accordion`: the focused window open, the others folded into strips |
| `Rivermonad.Layout.Magnifier` | `magnifier Grid`: the focused window drawn bigger |
| `Rivermonad.Layout.Maximize` | `maximize`, `maximizeRestore`: one window over the rest, gaps and bar kept |
| `Rivermonad.Layout.LimitWindows` | `limitWindows 3`, `increaseLimit`: show at most n windows |
| `Rivermonad.Layout.MultiToggle` | `mkToggle [FULL, MIRROR, NOBORDERS, REFLECTX]`, `Toggle MIRROR` |
| `Rivermonad.Layout.ResizableTile` | `ResizableTall` with `MirrorShrink`/`MirrorExpand` |

Not ported: modules that draw their own UI in X11 (`Prompt`, `GridSelect`,
`Tabbed`, decorations); use fuzzel & co. instead of prompts.

### Status bar

**[waymobar](https://github.com/prietus/waymobar)** is a native bar written
and configured in Haskell, with rivermonad widgets built in (workspaces,
layout, window title) read from rivermonad's IPC socket. It lives in its
own repository.

With waybar instead:

**Native modules:** `contrib/waybar/` has a patch for waybar 0.15.0 adding
`rivermonad/workspaces` (clickable), `rivermonad/window` and
`rivermonad/layout`, which read rivermonad's IPC socket. See
[contrib/waybar/README.md](contrib/waybar/README.md).

**Unpatched waybar:** `withStatusBar def myConfig` makes rivermonad publish
a status line; `rivermonad --status` prints it as JSON lines, which a waybar
`custom` module reads:

```jsonc
"modules-left": ["custom/rivermonad"],
"custom/rivermonad": {
  "exec": "rivermonad --status",
  "return-type": "json",
  "escape": false
}
```

Customise it with a `PP` like xmonad's (`ppCurrent`, `ppHidden`, `ppTitle`,
`ppOrder`, …); the text uses Pango markup (`pangoColor "#88c0d0"`).

### Wallpaper

**[bgmonad](https://github.com/prietus/bgmonad)** is a living wallpaper,
also written and configured in Haskell: the picture flows slowly, and through
rivermonad's IPC socket it can be different on each workspace, slide as you
change workspace, and blur or dim behind windows. Start it from the
`startupHook` (`spawnOnce "bgmonad"`) instead of swaybg. It lives in its own
repository; any other wallpaper program (swaybg, …) works too.

### Desktop widgets

**[hasklets](https://github.com/prietus/hasklets)** are desktop widgets
written in Haskell with GTK 4 and cairo: weather, CPU, memory and network,
a media player, disks and the top processes, on the desktop above the
wallpaper and below the windows. Start them from the `startupHook`
(`spawnOnce "hasklets"`). They live in their own repository.

![hasklets on a rivermonad desktop: weather with the week ahead, the journal, processes, disks, CPU, memory and network, and the media player, under waymobar and over the bgmonad wallpaper](docs/hasklets.png)

*hasklets, waymobar and bgmonad on a rivermonad desktop.*

### Screenshots and recordings

**[shotlet](https://github.com/prietus/shotlet)** is a screenshot and
screen recording toolbar modelled on the one of macOS (⌘⇧5): capture the
entire screen, a window or a selected portion, record the screen or a
portion, with a timer and a thumbnail of the result to annotate. It is one
Python file (GTK 4, grim, wf-recorder); window mode asks rivermonad where
the windows are with the IPC request `"Windows"`. Bind a key to it,
`("M-S-s", spawn "shotlet")`. It lives in its own repository.

### Workspaces overview

**[spacelet](https://github.com/prietus/spacelet)** shows the workspaces
side by side with live thumbnails of their windows, like GNOME's
Activities: click a window to go to it, drag it onto another workspace,
type to find one. It lives in its own repository.

### Theme

The [dotfiles](examples/dotfiles/README.md#accent) are Catppuccin Mocha with
one accent colour, and `theme <accent>` changes it everywhere in a few
seconds: the borders and tabs of rivermonad, waymobar, hasklets, the
terminal, the launcher, the notifications, GTK and the wallpaper. `theme`
alone lists the fourteen accents and `theme pick` offers them in fuzzel.
[themelet](https://github.com/prietus/themelet) is a window for it and for
the look of the windows (corner radius, blur, glow, shadows...), which
shows each value as you move its control.

![theme: the accent colour of the whole desktop changing, one accent after another: bar, widgets, window border and wallpaper](docs/themes.webp)

*`theme` run for one accent after another, at twice the speed. Full quality:
[docs/themes.mp4](docs/themes.mp4) (41 s).*

## Installation

Arch Linux, Fedora (≥ 44), Ubuntu (≥ 26.10), Debian (≥ 13) and Gentoo: build the package from
[packaging/](packaging/README.md); it installs rivermonad, the library your
configuration is compiled against and the login-screen session. On Fedora,
Ubuntu and Debian one script builds and installs the whole desktop
(`packaging/fedora/build-desktop.sh`, `packaging/ubuntu/build-desktop.sh`,
which is `packaging/debian/build-desktop.sh` too); on Gentoo
`packaging/gentoo` is an overlay, and its `build-desktop.sh` emerges it all.
The repository is also a Nix flake with rivermonad alone
([packaging/README.md](packaging/README.md#nix)).

```sh
cd packaging/arch && makepkg -si                 # Arch
```

### Arch Linux, with the whole desktop

On Arch the packages are in the AUR. `rivermonad` alone is the window
manager; `rivermonad-dotfiles` is the complete desktop of
[examples/dotfiles](examples/dotfiles/README.md) (bar, living wallpaper,
widgets, launcher, screenshots). It depends on the other programs, so
install them in this order:

1. [waymobar](https://aur.archlinux.org/packages/waymobar), the bar
2. [bgmonad](https://aur.archlinux.org/packages/bgmonad), the wallpaper
3. [hasklets](https://aur.archlinux.org/packages/hasklets), the desktop
   widgets (the first build compiles the GTK bindings and takes a while)
4. [shotlet](https://aur.archlinux.org/packages/shotlet), the screenshot
   and recording toolbar
5. [locklet](https://aur.archlinux.org/packages/locklet), the lock screen
6. [rivermonad](https://aur.archlinux.org/packages/rivermonad), the window manager
7. [spacelet](https://aur.archlinux.org/packages/spacelet), the overview of
   the workspaces, and [docklet](https://aur.archlinux.org/packages/docklet),
   the dock (both need rivermonad);
   [rivernify](https://aur.archlinux.org/packages/rivernify), the notifications;
   [themelet](https://aur.archlinux.org/packages/themelet), the window for
   the accent colour and the look (it needs rivermonad)
8. [rivermonad-dotfiles](https://aur.archlinux.org/packages/rivermonad-dotfiles),
   built from the same PKGBUILD as rivermonad

By hand:

```sh
for p in waymobar bgmonad hasklets shotlet locklet rivermonad spacelet docklet rivernify themelet; do
  git clone https://aur.archlinux.org/$p.git
  case $p in
    rivermonad) (cd $p && makepkg -si --pkg rivermonad) ;;   # the window manager alone
    *) (cd $p && makepkg -si) ;;
  esac
done
(cd rivermonad && makepkg -si)                               # and rivermonad-dotfiles
```

An AUR helper works out the order by itself: `paru -S rivermonad-dotfiles`
(or `yay -S ...`).

A package does not write in your home, so the configuration is installed in
`/usr/share/rivermonad/dotfiles`. Copy it to `~/.config` as your user:

```sh
rivermonad-setup           # never overwrites; --force replaces and keeps a .bak, --list only shows
```

Then log out and choose "river + rivermonad" on the login screen. The
wallpaper is the one of the accent colour (themelet, `Super+Ctrl+T`);
for a picture of your own, `ln -sfn /path/to/image ~/.config/wallpaper`. If you
log in before running `rivermonad-setup`, rivermonad starts with its
defaults (`Super+Shift+Enter` opens a terminal) and a notification reminds
you of the command.

From source:

```sh
sudo apt install ghc cabal-install libxkbcommon-dev libpango1.0-dev   # or ghcup
cabal update
cabal install --lib rivermonad        # so ghc can compile your config
cabal install exe:rivermonad
```

River ≥ 0.4 must be built separately (see its README; it needs zig and
wlroots). To try it, run it nested in your current session or from a TTY:

```sh
river -c rivermonad
```

For a full session listed on the login screen (with a river init, kanshi
for monitors and fixes for virtual machines), use
[contrib/session](contrib/session/README.md):

```sh
contrib/session/install.sh --system
```

## Configuration

Copy `examples/rivermonad.hs` to `~/.config/rivermonad/rivermonad.hs`. For a
whole desktop (bar, notifications, launcher, emoji picker, screenshots,
recording, monitors, portals) see [examples/dotfiles](examples/dotfiles/README.md).
Moving over from xmonad mostly means:

| xmonad                          | rivermonad                          |
|---------------------------------|-------------------------------------|
| `import XMonad`                 | `import Rivermonad`                 |
| `import qualified XMonad.StackSet as W` | `import qualified Rivermonad.StackSet as W` |
| `main = xmonad def {...}`       | `main = rivermonad def {...}`       |
| `layoutHook = a ||| b`          | `layoutHook = Layout (a ||| b)`     |
| `className =? "Firefox"`        | `appId =? "firefox"` (`className` is an alias) |
| `dmenu_run`                     | `fuzzel`, `bemenu-run`, `wmenu-run` |

If you'd rather not install the library globally, put an executable
`~/.config/rivermonad/build` script next to the config; rivermonad runs it
with the output binary as `$1`. For example, to build against a rivermonad
checkout in `~/src/rivermonad` (it also works when run by hand):

```sh
#!/bin/sh
set -e
CFG="$(cd "$(dirname "$0")" && pwd)"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/rivermonad"
OUT="${1:-$CACHE/rivermonad-$(uname -m)-linux}"
mkdir -p "$(dirname "$OUT")"
cd ~/src/rivermonad
exec env -u XDG_CACHE_HOME -u XDG_CONFIG_HOME cabal -v0 exec -- \
  ghc --make -package rivermonad "$CFG/rivermonad.hs" -i"$CFG/lib" -threaded -v0 \
  -outputdir "$(dirname "$OUT")/build" -o "$OUT"
```

Key bindings take xkbcommon keysyms (`xK_*`, the same values as in X11), using
the unshifted key together with `shiftMask`.

### Logging out

`exitSession` ends the session at once (river closes every client).
`logoutGracefully` asks every window to close first, as if its close button
was clicked, so applications can save or ask; the session ends when the
last one is gone, and with GDM or another display manager you are back at
the login screen. If a window is still open after 10 seconds (an
unsaved-changes dialog, say) the logout is cancelled and that window is
focused (`logoutGracefullyWith` changes the timeout). Bind it in place of
the default `mod-shift-q`:

```haskell
myKeys = [ ("M-S-q", logoutGracefully) ]
```

The same is available on the IPC socket (`rivermonad --ipc
'{"Action":"Logout"}'`) and as waymobar's `logoutButton`.

### Differences from xmonad

* xmonad-contrib itself does not compile against rivermonad (it depends on
  X11); the modules above are ports.
* `layoutHook` takes a `Layout`: write `Layout (a ||| b)`.
* New Wayland windows have no position of their own, so floating windows are
  centred at the size they choose.
* Restarts identify windows by river's stable window identifier.

## Development

The documentation site is built from `wiki/` (the module pages are
generated from each module's header comment):
`tools/wiki/publish.sh --serve` to preview, `--upload` to publish.

```sh
tools/regen.sh      # regenerate Rivermonad/Wayland/Protocol.hs from protocol/*.xml
cabal build
cabal test
```

Protocol files come from river v0.5.0. To try it without leaving your current
session, run river nested inside another Wayland compositor:
`river -c 'rivermonad'` from a terminal.

### Reordering tiles with the mouse

Bind `mouseInsertWindow` with `additionalMouseBindings` from
`Rivermonad.Util.EZConfig`:

```haskell
main = rivermonad $ def `additionalMouseBindings`
  [ ((mod4Mask, button1), mouseInsertWindow) ]
```

Drag a tiled window over another tile on the same workspace. Drop near the
left or top to insert before it, right or bottom to insert after it, or in
the centre to swap. A uniform translucent fill covers the dragged window's
predicted destination, including layout spacing. It uses the focused border
colour at 80% of its configured opacity and ignores pointer input.
Release over a gap to cancel. Floating windows still move freely.
Bind `mouseSwapWindow` for swap only.
