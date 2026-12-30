# Distribution packages

| Distribution | File | Needs |
|---|---|---|
| Arch Linux | [`arch/PKGBUILD`](arch/PKGBUILD) | river ≥ 0.4 (`extra/river` is 0.5) |
| Fedora ≥ 44 | [`fedora/rivermonad.spec`](fedora/rivermonad.spec) | river ≥ 0.4 (Fedora 43 still has 0.3) |
| Ubuntu ≥ 26.10 | [`ubuntu/build-desktop.sh`](ubuntu/build-desktop.sh) | builds river too: Ubuntu has none |
| Debian ≥ 13 | [`debian/build-desktop.sh`](debian/build-desktop.sh) (the same script) | builds river too, and the wlroots it needs |
| Gentoo | [`gentoo/`](gentoo/), an ebuild repository | GURU, for river and SceneFX |
| NixOS, Nix | [`flake.nix`](../flake.nix), [`nix/package.nix`](nix/package.nix) | river ≥ 0.4 (nixpkgs has 0.5) |

Like xmonad, rivermonad compiles `~/.config/rivermonad/rivermonad.hs` with
ghc at run time, so the packages install the Haskell library too and
depend on ghc:

* **Arch** ships Haskell libraries as shared objects only. The PKGBUILD
  builds them that way and enables the `dynamic-config` cabal flag, which
  makes rivermonad compile the configuration with `-dynamic`.
* **Fedora** splits it like other Haskell packages: `rivermonad` (the
  binary and the session) requires `ghc-rivermonad-devel` (the library).

Both install the session: `/usr/bin/river-session`,
`/usr/share/wayland-sessions/rivermonad.desktop` ("river + rivermonad" on
the login screen) and `/usr/share/rivermonad/init`, which river-session
uses when there is no `~/.config/river/init`.

## Arch Linux

```sh
cd packaging/arch
makepkg -si
```

The PKGBUILD builds two packages:

* **rivermonad**: the window manager, its library and the session.
* **rivermonad-dotfiles** (`any`): the desktop of
  [examples/dotfiles](../examples/dotfiles/README.md). A package must not
  write in `/home`, so the files are installed in
  `/usr/share/rivermonad/dotfiles` and each user copies them to `~/.config`
  with `rivermonad-setup` (it never overwrites; `--force` replaces and keeps
  a `.bak`, `--list` only shows what it would do). The first session without
  a `~/.config/rivermonad/rivermonad.hs` shows a notification that says so.

rivermonad-dotfiles depends on the rest of the desktop, whose PKGBUILDs are
in their repositories (`packaging/arch/`): build and install
[waymobar](https://github.com/prietus/waymobar),
[bgmonad](https://github.com/prietus/bgmonad),
[hasklets](https://github.com/prietus/hasklets),
[shotlet](https://github.com/prietus/shotlet),
[locklet](https://github.com/prietus/locklet),
[spacelet](https://github.com/prietus/spacelet),
[docklet](https://github.com/prietus/docklet) and
[rivernify](https://github.com/prietus/rivernify) first, and
[themelet](https://github.com/prietus/themelet) after rivermonad (spacelet and
docklet need rivermonad itself: `makepkg -si --pkg rivermonad` before
them), then:

```sh
makepkg -si                # both packages
rivermonad-setup           # as your user: copies the dotfiles to ~/.config
```

`makepkg -si --pkg rivermonad` builds only the window manager. The
`build` scripts of the dotfiles (they compile against a source checkout)
are left out of the package: plain ghc finds the packaged libraries.

## Fedora

The whole desktop, like `paru -S rivermonad-dotfiles` on Arch: one script
builds the RPMs of every repository (their `packaging/fedora/*.spec`) in
order and installs them.

```sh
packaging/fedora/build-desktop.sh             # see the options below
rivermonad-setup                              # as your user: copies the dotfiles to ~/.config
```

| Option | |
|---|---|
| `--river-fx` | build [river-fx](https://github.com/prietus/river-fx) (river drawn with SceneFX: rounded corners, translucency, blur, shadows) and install it in place of Fedora's river. Without the option Fedora's river is used, and a river-fx installed earlier is swapped back |
| `--head` | build the last commit of each checkout instead of the release its spec names: to try work that is not released yet |
| `--with-luna` | also build luna |
| `--no-install` | only build |

river-fx provides `river` and conflicts with it, so rivermonad's dependency
is met by either. The same configuration works on both: rivermonad uses
the effects only when the compositor offers them. The one difference is
the bar, whose pills are glass on river-fx and nearly opaque on river
(`pillAlpha` in `waymobar.hs`; `rivermonad-setup` writes the one for the
river that is installed).

It uses the checkouts next to this one (`../waymobar`, `../bgmonad`...)
and clones the ones that are missing. The order is
`material-symbols-rounded-fonts` (the bar's icon font, not in Fedora; its
spec is here), waymobar, bgmonad, hasklets, shotlet, locklet, spacelet,
docklet, rivernify, themelet and rivermonad. Like the PKGBUILD, `rivermonad.spec` builds
**rivermonad-dotfiles** (`noarch`) too, which depends on all of them.

hasklets takes longest: Fedora lacks some of the GTK 4 bindings it needs
(gi-gtk4-layer-shell, gi-pangocairo...), so its spec builds them from
Hackage as `ghc-*` subpackages.

The window manager alone:

```sh
sudo dnf install rpm-build rpmdevtools dnf-plugins-core
sudo dnf builddep packaging/fedora/rivermonad.spec
spectool -g -R packaging/fedora/rivermonad.spec
rpmbuild -bb packaging/fedora/rivermonad.spec
sudo dnf install ~/rpmbuild/RPMS/*/{,ghc-}rivermonad{,-devel}-0.10.2-*.rpm
```

The specs build in [COPR](https://copr.fedorainfracloud.org/) too (luna's
needs its vendored crates uploaded as a source).

## Ubuntu and Debian

The whole desktop, as on Fedora: one script builds a `.deb` of every
repository and installs them with apt. It is the same script for both
(`packaging/debian/build-desktop.sh` is a link to it): it looks at what
the distribution has and builds what is missing.

```sh
packaging/ubuntu/build-desktop.sh             # see the options below
rivermonad-setup                              # as your user: copies the dotfiles to ~/.config
```

| Option | |
|---|---|
| `--river-fx` | build [river-fx](https://github.com/prietus/river-fx) in place of river, with the SceneFX library and a wlroots of its own |
| `--head` | build the last commit of each checkout instead of its release |
| `--no-install` | only build |

Ubuntu has no river package, so the script builds it (river 0.5.2, or
river-fx), with the zig compiler of ziglang.org: river needs zig 0.17 and
Ubuntu 26.10 has 0.16. Everything is built in `~/debbuild`, and the
packages are left in `~/debbuild/debs`:

* `river` or `river-fx`, `fonts-material-symbols-rounded`;
* `rivermonad`, `waymobar` and `bgmonad`, each with its Haskell library,
  registered in GHC's package database like Debian's `libghc-*-dev`
  packages, so plain ghc compiles your configuration;
* `hasklets` (the GTK 4 bindings Ubuntu lacks come from Hackage),
  `shotlet`, `locklet`, `spacelet`, `docklet`, `rivernify`, `themelet`;
* `rivermonad-dotfiles`, which depends on all of them.

river-fx does not use Ubuntu's wlroots. SceneFX takes the place of the
scene functions of wlroots, also where wlroots calls them itself, and
Ubuntu links its libraries with `-Bsymbolic-functions`, which makes its
wlroots call its own: the two get mixed and river-fx crashes at the first
blur. So the package has a wlroots and a SceneFX of its own in
`/usr/lib/river-fx`, which nothing else uses.

Debian 13 is older, and the script makes up for it:

* its wlroots is 0.18 and river needs 0.20, so river has its own wlroots
  there too (in `/usr/lib/river`, or `/usr/lib/river-fx`), with the
  libraries wlroots needs newer than Debian's: wayland, wayland-protocols,
  libdrm, pixman and xkbcommon. Only river is linked with them;
* `grim` 1.5 is built (Debian has 1.4, without the `grim -T` the overview
  of workspaces takes its thumbnails with);
* the dotfiles are adapted to what Debian has: MATE's polkit agent (GNOME's
  is gone), JetBrains Mono in the terminal, `firefox-esr`, the colour
  sections of foot 1.21, and the older binding of gtk4-layer-shell in
  hasklets.

There is no Debian source package: the versions are those of the
PKGBUILDs, and `apt remove` takes any of them away. Running the script
again rebuilds and reinstalls everything; what it downloads for river is
kept in `~/debbuild`.

## Gentoo

`packaging/gentoo` is an ebuild repository (an overlay) with every program
of the desktop, and a script that sets Portage up and emerges it:

```sh
packaging/gentoo/build-desktop.sh             # --river-fx: river-fx in place of river
rivermonad-setup                              # as your user: copies the dotfiles to ~/.config
```

The script registers the overlay where the checkout is
(`/etc/portage/repos.conf/rivermonad.conf`), enables
[GURU](https://wiki.gentoo.org/wiki/Project:GURU) (river, SceneFX, fuzzel,
cliphist, wtype and the Inter font are there), writes the testing keywords
and the USE flags the desktop needs to `package.accept_keywords/rivermonad`
and `package.use/rivermonad`, and runs
`emerge gui-wm/rivermonad-dotfiles`. `--pretend` only shows what would be
installed. By hand it is the same: those files, then `emerge`.

| Ebuild | |
|---|---|
| `gui-wm/rivermonad`, `gui-apps/waymobar`, `gui-apps/bgmonad` | with `haskell-cabal.eclass`: the library is registered in GHC's package database, so plain ghc compiles your configuration |
| `gui-wm/river-fx` | blocks `gui-wm/river` (GURU's); rivermonad takes either |
| `gui-apps/hasklets` | the GTK 4 bindings of Haskell are not in ::gentoo: cabal takes them from Hackage, so the ebuild has `RESTRICT=network-sandbox` |
| `gui-apps/{shotlet,locklet,spacelet,docklet,rivernify,themelet}` | `python-single-r1` |
| `media-fonts/material-symbols-rounded` | the icons of the bar |
| `gui-wm/rivermonad-dotfiles` | depends on all of them |

GHC is testing on arm64 and amd64 and Portage builds it from source: an
hour or two the first time. zig is installed as `dev-lang/zig-bin` unless
there is one already.

A new release there: copy the ebuild to its new version and run
`ebuild <file> manifest` (the `Manifest` files are in git).

## Nix

The flake at the root of the repository has the package (`x86_64-linux` and
`aarch64-linux`) and a development shell. On NixOS, add it to the inputs of
your flake:

```nix
inputs.rivermonad.url = "github:prietus/rivermonad";
```

and install it with river, in a module that gets `inputs` (`specialArgs`):

```nix
environment.systemPackages = [
  inputs.rivermonad.packages.${pkgs.stdenv.hostPlatform.system}.default
  pkgs.river                                  # 0.4 or later
  pkgs.foot pkgs.fuzzel                       # the default terminal and launcher
];
hardware.graphics.enable = true;
security.polkit.enable = true;
```

Then `river -c rivermonad` from a TTY starts it. There is no module for the
login screen yet, and `programs.river` of NixOS is not for this: it is
river-classic, the 0.3 series.

The effects (rounded corners, blur, shadows, fades) and touch as clicks
need [river-fx](https://github.com/prietus/river-fx), which is not in
nixpkgs. With plain river everything else works and those options do nothing.

* **The configuration** is compiled with a ghc that comes with the package
  and sees the library, so there is no ghc to install. For more Haskell
  packages in `rivermonad.hs`, install this instead of `default`:

  ```nix
  (inputs.rivermonad.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
    extraPackages = hp: [ hp.aeson ];
  })
  ```

  That ghc is first in the `PATH` of rivermonad, and so of the programs
  started from it: a `ghc` typed in one of its terminals is this one, unless
  the shell sets its own `PATH` (`nix develop` does).
* **After an update** (or a rollback) the next session compiles the
  configuration again, against the library of the rivermonad installed then.
  mod-q does it in the running session. If it does nothing, because the
  package was built before the configuration was last compiled, run
  `rivermonad --recompile && rivermonad --restart`.
* **Development**: `nix develop`, then `cabal build` and `cabal test`.

[`nix/package.nix`](nix/package.nix) reads the version and the Haskell
dependencies from `rivermonad.cabal`, so a release needs no change there.
`nix flake update` moves to a newer nixpkgs. The Nix workflow of GitHub
Actions builds the package and compiles `examples/rivermonad.hs` with it.

## A new release

1. Bump `version:` in `rivermonad.cabal`, `pkgver` in the PKGBUILD and
   `Version:` in the spec (plus a `%changelog` entry).
2. Tag it: `git tag -a v0.10.2 -m "rivermonad 0.10.2" && git push --tags`.
3. Update `sha256sums` in the PKGBUILD with `updpkgsums` (it is `SKIP`
   until the tag exists).
