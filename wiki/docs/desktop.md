# The desktop

rivermonad is only the window manager. These programs, written in the same
spirit (most of them in Haskell and configured in Haskell), make a whole
desktop with it. On Arch, `rivermonad-dotfiles` installs them all with a
ready configuration ([Installation](install.md#arch-linux)).

![hasklets, waymobar and bgmonad on a rivermonad desktop](img/hasklets.png)

## waymobar, the bar

[waymobar](https://github.com/prietus/waymobar) is a native bar written and
configured in Haskell, with rivermonad widgets built in (workspaces,
layout, window title) read from the [IPC socket](ipc.md): pills, popovers,
a Wi-Fi menu, the weather, media, a tray, a calendar, a side panel, hot
corners, a task bar, mako's notifications (with "do not disturb" and the recent ones)
and an on-screen display for volume, brightness and keyboard layout.

```haskell
  , startupHook = spawnOnce "waymobar"
```

### waybar instead

- **Native modules:** `contrib/waybar/` has a patch for waybar 0.15.0 adding
  `rivermonad/workspaces` (clickable), `rivermonad/window` and
  `rivermonad/layout`.
- **Unpatched waybar:** `withStatusBar def myConfig` makes rivermonad
  publish a status line, and `rivermonad --status` prints it as JSON lines
  for a `custom` module:

```jsonc
"modules-left": ["custom/rivermonad"],
"custom/rivermonad": {
  "exec": "rivermonad --status",
  "return-type": "json",
  "escape": false
}
```

Customise it with a `PP` like xmonad's (`ppCurrent`, `ppHidden`,
`ppTitle`, `ppOrder`...); the text uses Pango markup. See
[StatusBar](modules/hooks/StatusBar.md).

## bgmonad, the wallpaper

[bgmonad](https://github.com/prietus/bgmonad) is a living wallpaper: the
picture flows slowly and, through the IPC socket, it can change per
workspace, slide as you change workspace, and blur, dim or slow down
behind windows. Any other wallpaper program (swaybg...) works too.

```haskell
      spawnOnce "bgmonad"
```

## hasklets, desktop widgets

[hasklets](https://github.com/prietus/hasklets): weather, CPU, memory and
network, a media player, disks, processes and a calendar, on the desktop
above the wallpaper and below the windows (GTK 4 and cairo).

## shotlet, screenshots and recordings

[shotlet](https://github.com/prietus/shotlet) is a screenshot and screen
recording toolbar modelled on macOS's (⌘⇧5): the screen, a window or a
selection, recordings, a timer, and a thumbnail you can click to annotate
or drag into another program. Window mode asks rivermonad where the windows
are (the IPC request `"Windows"`).

```haskell
  , ("M-S-s", spawn "shotlet")
```

## spacelet, the overview

[spacelet](https://github.com/prietus/spacelet) shows the workspaces side by
side with live thumbnails of their windows, also those on hidden
workspaces (river can capture any window): click a window to go to it,
drag it onto another workspace to move it, type to find it. `Super+A` or
the top-left hot corner in the dotfiles.

## docklet, the dock

[docklet](https://github.com/prietus/docklet) is a dock: the pinned and the
running applications in a pill hidden at an edge of the screen, which comes
out when the pointer is pushed against it (the left edge in the dotfiles;
`~/.config/docklet/config.json`).

```haskell
      spawnOnce "docklet"
```

## rivernify, the notifications

[rivernify](https://github.com/prietus/rivernify) is the notification daemon
and a notification centre: a notification arrives as a banner in the corner
and then stays in the centre, a pile that spreads into a list
(`~/.config/rivernify/config.json`). It listens to rivermonad's
[IPC socket](ipc.md): a click on a notification goes to the window of its
application, focusing that window dismisses its notifications, and there are
no banners from the application you are looking at nor over a full screen
window.

```haskell
      spawnOnce "rivernify"
      ...
      , fxLayers = [ ..., (layerEffects "rivernify") { leBlur = 1 } ]   -- river-fx
```

In the dotfiles a click on the clock of the bar opens the centre
(`rivernify toggle`), and so does the top-right hot corner; a dot marks the
workspaces where an application has notifications waiting. mako is configured too
(`~/.config/mako`), for those who prefer it: start it in place of rivernify.

## Log out, reboot, power off

In the dotfiles they are in waymobar's side panel, hidden at the right
edge: push the pointer against it for a column of buttons (accent colour,
rebuild waymobar or rivermonad, lock, log out, reboot, power off; the last
three ask first). `Super+Shift+Q` ends the session too.

## locklet, the lock screen

[locklet](https://github.com/prietus/locklet) locks the screen over the
blurred bgmonad wallpaper and locks on its own after a while without input.

## A polkit agent

Applications that need administrator rights (Disks, date and time, package
installers) ask for your password through a polkit agent; without one they
fail without saying why. The dotfiles start `polkit-gnome` (on Fedora,
which no longer has it, the package starts `mate-polkit`):

```haskell
      spawnOnce "/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"
```

## Clipboard history and night light

The dotfiles keep a clipboard history with
[cliphist](https://github.com/sentriz/cliphist) (`Super+C` picks an earlier
entry in fuzzel and copies it again) and warm the colours after sunset with
[gammastep](https://gitlab.com/chinstrap/gammastep), located by GeoClue
(`Super+Shift+N` switches it off and on). river supports the protocols
both need; the night light needs an output that supports gamma, which real
hardware does and virtio-gpu virtual machines do not.

## One accent colour

The dotfiles are Catppuccin Mocha with one accent colour, and `theme`
changes it everywhere in a few seconds:

```sh
theme            # the current accent and the fourteen choices
theme blue       # switch
theme pick       # choose in fuzzel
```

## themelet, the look in a window

[themelet](https://github.com/prietus/themelet) is a window for the accent
(it runs `theme`) and for the look of the windows: shadows and animations,
and on river-fx the corner radius, the opacity and the dimming of the
windows without focus, the blur, the glow of the focused window and how
solid the bar, the widgets and the notifications are. `Super+Ctrl+T` in the
dotfiles, or the palette of the bar's side panel.

It keeps nothing: the values are lines of `rivermonad.hs`,

```haskell
cornerRadius :: Int
cornerRadius = 12
```

(`inactiveOpacity`, `windowBlur`, `inactiveDim`, `focusGlow`,
`windowShadows`, `windowAnimations`), which the configuration uses in
`effects`, `shadows` and `animations`. themelet shows a control for each
line it finds and rewrites only those lines. While you move a control
rivermonad shows the value at once ([`SetEffects`](ipc.md)); **Save** writes
the lines, recompiles and restarts. On plain river the controls that need
river-fx are not shown.

It rewrites the line `accent = "#cba6f7"` of `rivermonad.hs` and
`waymobar.hs` and recompiles and restarts both, sets `"accent"` in the
configuration of hasklets, locklet and shotlet, writes the small files foot, fuzzel
and mako include, applies the
[Mochawaita](https://aur.archlinux.org/packages/mochawaita-gtk-theme-git)
GTK theme of that accent if it is installed, and points
`~/.config/wallpaper` at `~/.config/theme/wallpapers/<accent>.*`. The
dotfiles come with a wallpaper for each accent; put your own there to use
them instead (an accent without a picture gets one drawn, which needs `cc`
and ImageMagick). The details are in the
[dotfiles' README](https://github.com/prietus/rivermonad/tree/main/examples/dotfiles#accent).

## Everything else

Anything that works on wlroots compositors works: fuzzel (launcher), mako
(notifications), kanshi (monitors), grim and slurp (screenshots),
wf-recorder, xdg-desktop-portal-wlr and -gtk (screen sharing, file pickers).
The author's whole configuration, with keys, a bar and all of the above, is
in [examples/dotfiles](https://github.com/prietus/rivermonad/tree/main/examples/dotfiles).
