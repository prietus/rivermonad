# A complete rivermonad desktop

The configuration of a working river + rivermonad desktop on Arch Linux:
tiling with 6 px gaps, the [waymobar](https://github.com/prietus/waymobar)
status bar as floating pills, the [bgmonad](https://github.com/prietus/bgmonad)
living wallpaper, the [hasklets](https://github.com/prietus/hasklets) desktop
widgets, the [docklet](https://github.com/prietus/docklet) dock, the
[shotlet](https://github.com/prietus/shotlet) screenshot and
recording toolbar, notifications, a Spotlight-like launcher and an emoji
picker, all in Catppuccin Mocha colours with an accent you change with one
command (`theme blue`). The layout mirrors the home directory: `config/` is
`~/.config/`, `local/bin/` is `~/.local/bin/`, `local/share/` is
`~/.local/share/`.

| File | What it is |
|---|---|
| `config/rivermonad/rivermonad.hs` | the window manager: layouts, rules, keys |
| `config/rivermonad/build` | compiles it against a rivermonad checkout (`$RIVERMONAD_SRC`) |
| `config/waymobar/waymobar.hs` | the bar: applications grid, workspaces, layout, hidden windows, task bar, media, network (Wi-Fi menu), weather, volume, CPU, memory, battery, shotlet button, tray, clock with the calendar's agenda; at the right edge of the screen, a side panel: accent colour, rebuild, lock, log out, reboot, power off; Material Symbols icons |
| `config/waymobar/build` | compiles it against a waymobar checkout (`$WAYMOBAR_SRC`) |
| `config/bgmonad/bgmonad.hs` | the wallpaper: `~/.config/wallpaper` with a slow flow and a parallax between workspaces |
| `config/bgmonad/build` | compiles it against a bgmonad checkout (`$BGMONAD_SRC`) |
| `config/hasklets/config.json` | the desktop widgets: weather, CPU/memory/network, media player, disks, processes, calendar |
| `config/docklet/config.json` | the dock, hidden at the left edge: the pinned applications and the running ones |
| `config/theme/wallpapers/` | a wallpaper for each accent colour (`theme` links `~/.config/wallpaper` to the one of the accent) |
| `config/river/init` | session start: environment, portals, kanshi, rivermonad |
| `config/kanshi/config` | monitor resolution, scale and VRR |
| `config/rivernify/config.json` | notifications and the notification centre ([rivernify](https://github.com/prietus/rivernify)): a click on the clock opens it |
| `config/mako/config` | mako, for notifications without rivernify: start it in `rivermonad.hs` in place of rivernify |
| `config/fuzzel/fuzzel.ini` | Spotlight-style launcher (also used by the emoji picker) |
| `config/foot/foot.ini` | terminal: font, zoom keys, Catppuccin Mocha colours (Nord ones commented out) |
| `config/gammastep/config.ini` | night light: warmer colours after sunset, located by GeoClue |
| `config/xdg-desktop-portal/river-portals.conf` | portals: screen sharing via wlr, the rest via GTK |
| `config/xdg-desktop-portal-wlr/config` | what screen sharing offers: a fuzzel menu of the screens and the windows |
| `config/waybar/` | the alternative bar, if you use waybar with the rivermonad modules |
| `local/bin/shot` | screenshots: full, region, annotate (grim, slurp, swappy) |
| `local/bin/screenrec` | screen recording on/off (wf-recorder) |
| `local/bin/emoji` | emoji picker: type a name, Enter, it is typed in the focused window |
| `local/bin/theme` | the accent colour of the whole desktop: `theme blue`, `theme pick` (see [Accent](#accent)) |
| `local/share/theme/mocha-gen.c` | what drew those wallpapers; `theme` draws again one that is missing |
| `config/{foot/theme.ini,fuzzel/theme.ini,mako/theme}` | the accent of the terminal, the launcher and the notifications: written by `theme`, included by their configurations |

## Install

On Arch Linux there is a package (see [packaging](../../packaging/README.md)):
`rivermonad-dotfiles` depends on everything below, and `rivermonad-setup`
copies these files into your home. By hand, from a checkout:

```sh
sudo pacman -S foot fuzzel kanshi grim slurp swappy wl-clipboard \
  wf-recorder wtype unicode-emoji libnotify gdk-pixbuf2 \
  inter-font noto-fonts-emoji xdg-desktop-portal-wlr xdg-desktop-portal-gtk \
  gtk4 gtk4-layer-shell gobject-introspection curl python-gobject python-cairo
examples/dotfiles/install.sh          # never overwrites (use --force to replace, keeps .bak)
contrib/session/install.sh --system   # river-session + login screen entry
```

(The package names are Arch's; on Debian/Ubuntu they are
`unicode-data`, `libnotify-bin`, `libgdk-pixbuf-2.0-dev`, `fonts-inter` and
`fonts-noto-color-emoji`; the last line is what hasklets, shotlet, docklet
and rivernify need.)

Build rivermonad, [waymobar](https://github.com/prietus/waymobar) and
[bgmonad](https://github.com/prietus/bgmonad) (their READMEs), then point the
three `build` scripts at the checkouts if they are not in `~/xmonad`,
`~/waymobar` and `~/bgmonad` (`RIVERMONAD_SRC`, `WAYMOBAR_SRC`,
`BGMONAD_SRC`). If you installed the libraries with `cabal install --lib`
instead, delete the `build` scripts: plain ghc is used then.

[hasklets](https://github.com/prietus/hasklets) is a plain program: `cabal
install --installdir ~/.local/bin` in its checkout. Set your own place in
`config/hasklets/config.json` (`weather`), or right-click a widget for the
settings window; without hasklets, remove `spawnOnce "hasklets"` from
`rivermonad.hs`.

[shotlet](https://github.com/prietus/shotlet) is one Python file: clone it
and link it into `~/.local/bin` (its README). `Super+Shift+S` and the button
in the bar open it; the `Print` keys keep using the plain `shot` and
`screenrec` scripts, and either can stop a recording started by the other.

[docklet](https://github.com/prietus/docklet) is one Python file too: push
the pointer against the left edge of the screen for the dock. Right-click
an icon to pin it or unpin it; the pinned ones are kept in
`config/docklet/config.json`.

The right edge has waymobar's side panel: the accent colour, rebuild and
restart waymobar or rivermonad, lock, log out, reboot and power off (the
last three ask first).

On [river-fx](https://github.com/prietus/river-fx) (river drawn with
SceneFX) windows get rounded corners, translucency, blur and shadows, and
the pills of the bar and the cards of hasklets are glass, with a shadow
under the cards. On plain river none of that is drawn, and `install.sh`
makes the pills nearly opaque (`pillAlpha` in `waymobar.hs`: `"99"` for
river-fx, `"e6"` for river) and the cards opaque (no `"opacity"` in
hasklets' `config.json`).

[locklet](https://github.com/prietus/locklet) locks the screen
(`Super+Shift+L`, the bottom-right hot corner, and on its own after 10
minutes without input). [orion](https://github.com/prietus/orion) (mail)
and [luna](https://github.com/prietus/luna) (Borg backups) are started only
if they are installed; they are not packaged.

`rivermonad-setup` also makes GTK and libadwaita applications dark
(`gsettings`: `color-scheme` `prefer-dark`, `gtk-theme` `Adwaita-dark`),
unless you already chose something else.

The agenda under the clock is empty until you add your calendar accounts
to `myCalendar` in `waymobar.hs`. Passwords stay out of these files: they go
in a separate file (`~/.config/waymobar/icloud-password`, `chmod 600`), and
hasklets keeps its own in `~/.config/hasklets/accounts.json`. Neither is
ever copied by `install.sh`, which only installs the files it lists.

The wallpaper is whatever `~/.config/wallpaper` links to: `install.sh`
links it to the wallpaper of the accent, unless you already have one. Point
the link at another image and bgmonad crossfades to it. For a plain, still wallpaper,
swap `spawnOnce "bgmonad"` for the swaybg line in `rivermonad.hs`.

## Accent

Everything is Catppuccin Mocha with one accent colour, mauve to begin with.
`theme <accent>` changes it everywhere in a few seconds; `theme` alone lists
the fourteen (`rosewater` `flamingo` `pink` `mauve` `red` `maroon` `peach`
`yellow` `green` `teal` `sky` `sapphire` `blue` `lavender`) and `theme pick`
offers them in fuzzel.

[themelet](https://github.com/prietus/themelet) is a window for it
(`Super+Ctrl+T`, or the palette in the bar's side panel) and for the look of
the windows: shadows, animations, and on river-fx the corner radius, the
opacity of the windows without focus, the blur, the glow and the glass of
the bar, the widgets and the notifications. Each is a line at the top of
`rivermonad.hs` (`cornerRadius = 12`...), which themelet rewrites when you
save; while you move a control rivermonad shows the value at once.

| What | How it follows |
|---|---|
| rivermonad (border, tabs) and waymobar (workspace, agenda, OSD) | the line `accent = "#cba6f7"` of `rivermonad.hs` and `waymobar.hs` is rewritten; both are recompiled and restarted |
| hasklets, rivernify, locklet, shotlet | `"accent"` in their `config.json` (hasklets and rivernify reload at once, locklet at the next lock, shotlet the next time it opens); needs versions that know the key |
| foot (cursor), fuzzel, mako | `foot/theme.ini`, `fuzzel/theme.ini` and `mako/theme`, included by their configurations |
| rofi, if you use it | `~/.config/rofi/accent.rasi` (it sets `accent`), when a theme of yours there has `@import "accent.rasi"` |
| GTK applications and icons | `mochawaita apply <accent>`, if [Mochawaita](https://aur.archlinux.org/packages/mochawaita-gtk-theme-git) is installed |
| wallpaper | `~/.config/wallpaper` is pointed at `~/.config/theme/wallpapers/<accent>.*` |

`~/.config/theme/wallpapers/` has a picture for each accent, flat bands
from the dark base to the accent; replace them with your own, named after
the accent (`blue.jpg`). For an accent without one, `theme` draws
`<accent>.png` there with `mocha-gen.c` (it needs `cc` and ImageMagick). `THEME_WALLPAPER_SIZE=2560x1440`
and `THEME_WALLPAPER_SEED=9` change its size and its shape; delete the
picture to have it drawn again.

Fonts: the bar, the launcher and the notifications use **Inter**; the bar's
icons are **Material Symbols** (the variable font, Rounded cut:
`ttf-material-symbols-variable` on Arch, or the `.ttf` from
[google/material-design-icons](https://github.com/google/material-design-icons)
in `~/.local/share/fonts/`, then `fc-cache -f`); **Noto Color Emoji** is for
the emoji picker. The terminal uses *Ubuntu Mono derivative Powerline* (from
[powerline/fonts](https://github.com/powerline/fonts)); change `font=` in
`foot.ini` if you don't have it.

## Keys

`Super+F1` (or `Super+?`) lists every key with what it does, in fuzzel (and
runs the one you pick): the ones of this configuration first, then
rivermonad's defaults. The main ones:

| Keys | Action |
|---|---|
| `Super+Shift+Enter` | terminal |
| `Super+P` | launcher (apps open on the workspace it was opened on) |
| `Super+B` | Firefox: focus it, or start it |
| `Super+A` | overview of the workspaces with live thumbnails ([spacelet](https://github.com/prietus/spacelet)) |
| `Super+G`, `Super+Shift+G` | go to a window / bring it here, picked in fuzzel |
| `Super+I` | emoji picker |
| `Super+C`, `Super+Ctrl+C` | clipboard history in fuzzel (the entry picked is copied again), clear it |
| `Super+Shift+N` | night light off / on |
| `Super+Ctrl+T` | accent colour and look of the desktop (themelet) |
| `Super+J` / `Super+K`, `Super+Enter` | focus next / previous, swap with master |
| `Super+Ctrl+arrows`, `Super+Ctrl+Shift+arrows` | focus / swap with the window beside it on screen |
| `Alt+Tab`, `Super+Ctrl+W` | previous window anywhere, every window by recent use |
| `Super+H` / `Super+L` | shrink / grow the master area |
| `Super+Ctrl+R` | resize mode: `h`/`l`, `r` rotate and `s` swap in BSP, Esc to leave |
| `Super+Space`, `Super+Z` | next layout (Tall, Mirror, three columns, BSP, two panes), full screen without borders |
| `Super+Backspace` | maximise the window over the others (again: back) |
| `Super+X`, `Super+Shift+X`, `Super+Shift+Z` | mirror / reflect the layout, magnify the focused window |
| `Super+[`, `Super+]` | show one window fewer / more |
| `Super+=` / `Super+-` | wider / narrower gaps |
| `Super+1…9`, `Super+Shift+1…9` | go to / move to workspace (`Super+←/→` cycle, `Super+Tab` previous, `Super+Ctrl+Tab` by recent use) |
| `Super+V`, `Super+Shift+V` | the window on every workspace / only on this one |
| `` Super+` `` | scratchpad terminal |
| `Super+Shift+O`, `Super+O`, `Super+Ctrl+O` | hide the window / bring the last hidden one back / pick one in fuzzel (the bar counts them) |
| `Super+drag`, `Super+right drag`, `Super+T` | move, resize (makes it float), back to tiling |
| `Super+Shift+S` | shotlet: the screenshot and recording toolbar |
| `Super+Shift+L` | lock the screen ([locklet](https://github.com/prietus/locklet)) |
| `Print`, `Shift+Print`, `Ctrl+Print` | screenshot: screen, region, region + annotate |
| `F13` instead of `Print` | the same from a Mac keyboard through UTM, where Print Screen arrives as F13 |
| `Super+Print`, `Super+Shift+Print` | record screen / region (again to stop) |
| `Super+Q`, `Super+Shift+Q` | recompile and restart rivermonad, end the session |

The pointer follows the focus when you change window with the keyboard;
closing a window focuses the one you used before it; `mpv`, `imv` and
`zathura` started from a terminal take its place until they close. In the
screen's corners (waymobar's hot corners): top left opens the overview of the workspaces,
bottom right locks the screen.

## Notes for virtual machines

This setup runs in a UTM/QEMU VM on Apple silicon. Three things there come
from the virtual GPU (virtio-gpu, virgl over Metal), not from river:

* the hardware cursor is drawn upside down and clicks miss: `river-session`
  in `contrib/session` turns on a software cursor;
* Firefox shows no text with GPU rendering: set `gfx.webrender.software` to
  `true`;
* no VRR or HDR: the kanshi profile for real hardware is left commented out,
  because a setting the output rejects makes kanshi drop the whole profile.
