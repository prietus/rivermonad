#!/bin/bash
# Install the whole rivermonad desktop on Gentoo with Portage: the Gentoo
# counterpart of `paru -S rivermonad-dotfiles`.
#
#   packaging/gentoo/build-desktop.sh [--river-fx] [--pretend]
#
# This directory is an ebuild repository (an overlay) with every program
# of the desktop. The script registers it where it is, enables GURU (river,
# SceneFX, fuzzel, cliphist, wtype and the Inter font are there), accepts
# the testing keywords the desktop needs and emerges
# gui-wm/rivermonad-dotfiles, which depends on everything else.
#
# --river-fx installs gui-wm/river-fx in place of gui-wm/river (river drawn
# with SceneFX: rounded corners, translucency, blur, shadows). Run the
# script again with or without the option to change your mind.
# --pretend only shows what emerge would do.
#
# GHC is built from source if it is not installed: allow an hour or two.
# Afterwards, as your user:
#
#   rivermonad-setup
set -euo pipefail

fx=no pretend=
for a in "$@"; do
  case "$a" in
    --river-fx) fx=yes ;;
    --pretend) pretend=--pretend ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "$(basename "$0"): unknown option $a" >&2; exit 2 ;;
  esac
done

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
log() { printf '\n==> %s\n' "$*"; }
sudo=; [ "$(id -u)" = 0 ] || sudo=sudo

log "Repositories"
if [ ! -d /var/db/repos/guru ]; then
  command -v eselect >/dev/null && eselect repository list >/dev/null 2>&1 ||
    $sudo emerge --noreplace --quiet app-eselect/eselect-repository dev-vcs/git
  $sudo eselect repository enable guru
  $sudo emaint sync -r guru
fi
$sudo mkdir -p /etc/portage/repos.conf
printf '[rivermonad]\nlocation = %s\nmasters = gentoo guru\nauto-sync = no\n' "$here" |
  $sudo tee /etc/portage/repos.conf/rivermonad.conf >/dev/null
echo "rivermonad: $here"

log "Keywords and USE flags"
# The desktop's own ebuilds and what they need that is not stable (GHC and
# zig are testing on arm64; some of GURU's are keyworded for amd64 alone).
$sudo tee /etc/portage/package.accept_keywords/rivermonad >/dev/null <<'KEYWORDS'
*/*::rivermonad ~amd64 ~arm64
dev-lang/ghc ~amd64 ~arm64
dev-haskell/* ~amd64 ~arm64
app-admin/haskell-updater ~amd64 ~arm64
dev-lang/zig ~amd64 ~arm64
dev-lang/zig-bin ~amd64 ~arm64
gui-wm/river ~amd64 ~arm64
gui-libs/scenefx ~amd64 ~arm64
app-eselect/eselect-zig ~amd64 ~arm64
gui-apps/kanshi ~amd64 ~arm64
dev-libs/libscfg ~amd64 ~arm64
media-libs/nanosvg ~amd64 ~arm64
gui-libs/xdg-desktop-portal-wlr ~amd64 ~arm64
# keyworded for amd64 alone
gui-apps/fuzzel ~amd64
gui-apps/wtype ~amd64
app-misc/cliphist ~amd64
media-fonts/inter ~amd64
gui-apps/swappy amd64 ~amd64
gui-apps/wf-recorder ~amd64
KEYWORDS
$sudo tee /etc/portage/package.use/rivermonad >/dev/null <<'USE'
gui-libs/gtk4-layer-shell introspection
gui-libs/gtk introspection wayland
gui-libs/wlroots X
gui-libs/scenefx X
dev-python/pygobject cairo
media-libs/graphene introspection
x11-libs/gdk-pixbuf introspection
x11-libs/pango introspection
x11-libs/libxkbcommon wayland X
x11-misc/gammastep geoclue wayland
gui-apps/fuzzel png svg
USE

log "emerge"
if [ "$fx" = yes ]; then river=gui-wm/river-fx; else river=gui-wm/river; fi
# One river takes the place of the other.
if [ -z "$pretend" ]; then
  if [ "$fx" = yes ]; then other=gui-wm/river; else other=gui-wm/river-fx; fi
  if [ -n "$(ls -d /var/db/pkg/$other-[0-9]* 2>/dev/null)" ]; then
    $sudo emerge --quiet --unmerge "$other"
  fi
fi
# zig: the binary of ziglang.org, unless a zig is installed (dev-lang/zig is
# built from source, with LLVM).
zig=
ls -d /var/db/pkg/dev-lang/zig-0.17* /var/db/pkg/dev-lang/zig-bin-0.17* >/dev/null 2>&1 || zig=dev-lang/zig-bin:0.17
[ -z "$zig" ] || $sudo emerge $pretend --quiet --oneshot "$zig"
$sudo emerge $pretend --verbose --noreplace --quiet-build=y "$river" gui-wm/rivermonad-dotfiles

[ -z "$pretend" ] || exit 0
log "Done"
echo "river -version: $(river -version 2>&1)"
cat <<'DONE'
Now, as your user:

  rivermonad-setup                          # copies the dotfiles to ~/.config
  rivermonad-setup --force                  # if you ran it before: replaces yours (keeps .bak)

Then log out and choose "river + rivermonad" on the login screen. The dock
is at the left edge, the panel to log out and power off at the right one,
and Super+Ctrl+T opens the settings of the look.
DONE
