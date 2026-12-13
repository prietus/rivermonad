# Installation

rivermonad needs **river ≥ 0.4** (0.5 for everything, e.g.
`updatePointer`) and **ghc**: like xmonad, it compiles your configuration
file at run time, so the Haskell library is installed too.

## Arch Linux

The packages are in the AUR. `rivermonad` is the window manager alone;
`rivermonad-dotfiles` is a complete desktop (bar, living wallpaper, widgets,
launcher, screenshots) and depends on the other programs, so build them in
this order:

1. [waymobar](https://aur.archlinux.org/packages/waymobar), the bar
2. [bgmonad](https://aur.archlinux.org/packages/bgmonad), the wallpaper
3. [hasklets](https://aur.archlinux.org/packages/hasklets), the desktop widgets
   (the first build compiles the GTK bindings and takes a while)
4. [shotlet](https://aur.archlinux.org/packages/shotlet), the screenshot and recording toolbar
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

An AUR helper works the order out by itself: `paru -S rivermonad-dotfiles`
(or `yay -S ...`). For the window manager alone, `paru -S rivermonad`.

A package does not write in your home, so the desktop's configuration is
installed in `/usr/share/rivermonad/dotfiles`. Copy it to `~/.config` as
your user:

```sh
rivermonad-setup           # never overwrites; --force replaces and keeps a .bak, --list only shows
```

Then log out and choose **river + rivermonad** on the login screen. The
wallpaper is the one of the accent colour (themelet, `Super+Ctrl+T`);
for a picture of your own, `ln -sfn /path/to/image ~/.config/wallpaper`. If you
log in before running `rivermonad-setup`, rivermonad starts with its
defaults (`Super+Shift+Enter` opens a terminal) and a notification
reminds you of the command.

!!! note "Shared Haskell libraries"
    Arch ships Haskell libraries as shared objects only, so the package
    builds rivermonad with the `dynamic-config` flag: your configuration is
    compiled with `-dynamic`.

## Fedora ≥ 44

Every repository has its spec in `packaging/fedora/` (Fedora 43 still has
river 0.3). For the complete desktop, one script builds the RPMs in order
(waymobar, bgmonad, hasklets, shotlet, locklet, spacelet, docklet,
rivernify, themelet, rivermonad and rivermonad-dotfiles) and installs them, cloning the
repositories that are not next to the rivermonad checkout:

```sh
git clone https://github.com/prietus/rivermonad
rivermonad/packaging/fedora/build-desktop.sh   # --river-fx: river-fx instead of river; --with-luna adds luna
rivermonad-setup                               # as your user, like on Arch
```

With `--river-fx` the script also builds
[river-fx](https://github.com/prietus/river-fx) (river drawn with SceneFX:
rounded corners, translucency, blur, shadows) and installs it in place of
Fedora's river; run the script again without the option to go back.

hasklets takes a while: its spec also builds the GTK 4 bindings Fedora
does not have. Like other Haskell packages, rivermonad is split in two:
`rivermonad` (the binary and the session) requires `ghc-rivermonad-devel`
(the library). See [packaging/README.md](https://github.com/prietus/rivermonad/blob/main/packaging/README.md).

## Ubuntu ≥ 26.10 and Debian ≥ 13

The same for Ubuntu and Debian: one script builds a `.deb` of every program and
installs them with apt, cloning the repositories that are not next to the
rivermonad checkout:

```sh
git clone https://github.com/prietus/rivermonad
rivermonad/packaging/ubuntu/build-desktop.sh   # --river-fx: river-fx instead of river
rivermonad-setup                               # as your user, like on Arch
```

Neither has a river package, so the script builds river as well (or, with
`--river-fx`, [river-fx](https://github.com/prietus/river-fx) with the
SceneFX library and a wlroots of its own), with the zig compiler of
ziglang.org. On Debian 13, whose wlroots is too old for river, river
comes with its own either way, and grim 1.5 is built too. The
packages are left in `~/debbuild/debs`; `apt remove` takes any of them
away. See [packaging/README.md](https://github.com/prietus/rivermonad/blob/main/packaging/README.md#ubuntu-and-debian).

## Gentoo

`packaging/gentoo` is an ebuild repository with the whole desktop; a
script registers it, enables GURU (river is there), accepts the testing
keywords it needs and emerges everything:

```sh
git clone https://github.com/prietus/rivermonad
rivermonad/packaging/gentoo/build-desktop.sh   # --river-fx: river-fx instead of river
rivermonad-setup                               # as your user, like on Arch
```

GHC is built from source the first time. See
[packaging/README.md](https://github.com/prietus/rivermonad/blob/main/packaging/README.md#gentoo).

## From source

```sh
sudo pacman -S ghc cabal-install libxkbcommon pango   # or apt install ghc cabal-install libxkbcommon-dev libpango1.0-dev, or ghcup
git clone https://github.com/prietus/rivermonad
cd rivermonad
cabal update
cabal install --lib rivermonad        # so ghc can compile your config
cabal install exe:rivermonad
```

river must be installed separately (`pacman -S river`; or build it, it
needs zig and wlroots).

If you'd rather not install the library in your global GHC environment,
see [building against a checkout](configuration.md#building-against-a-checkout).

## Starting it

To try it without leaving your session, run river nested inside your
current compositor, or from a TTY:

```sh
river -c rivermonad
```

For a real session listed on the login screen, with a river `init`,
[kanshi](https://sr.ht/~emersion/kanshi/) for monitors and fixes for
virtual machines, install the session files (the packages already do):

```sh
contrib/session/install.sh            # for your user
contrib/session/install.sh --system   # also list it in GDM (uses sudo)
```

Then pick **river + rivermonad** on the login screen (GDM: the gear
button, before typing the password), or run `river-session` from a TTY.

| File | Installed to | What it does |
|---|---|---|
| `river-session` | `~/.local/bin/` | sets up the environment and starts river |
| `init` | `~/.config/river/init` | started by river: kanshi, then rivermonad (restarted if it crashes) |
| `rivermonad.desktop` | `~/.local/share/wayland-sessions/`, `/usr/share/wayland-sessions/` | the entry on the login screen |

The session takes care of a few things for you:

- `PATH` includes `~/.local/bin` first, since the session does not read
  `~/.bashrc`.
- `XDG_CURRENT_DESKTOP=river` is exported to D-Bus and systemd, so
  [portals](faq.md#screen-sharing-and-file-pickers) (screen sharing, file
  pickers) work.
- In virtual machines with virtio-gpu it asks wlroots for a software
  cursor (see the [FAQ](faq.md#virtual-machines)).

Everything else, the bar, notifications, the wallpaper, is started from
your `rivermonad.hs` with `spawnOnce`: see [Getting started](tutorial.md).
