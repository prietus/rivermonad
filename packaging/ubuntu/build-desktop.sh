#!/bin/bash
# Build .deb packages of the whole rivermonad desktop on Ubuntu (>= 26.10)
# or Debian (>= 13) from the checkouts of each repository, in dependency
# order, and install them. The counterpart of `paru -S rivermonad-dotfiles`.
#
#   packaging/ubuntu/build-desktop.sh [--river-fx] [--head] [--no-install] [SRCDIR]
#
# Neither has river: it is built too (river 0.5.2), or with --river-fx
# river-fx in its place (river drawn with SceneFX: rounded corners,
# translucency, blur, shadows), with the SceneFX library and a wlroots of
# its own (see below). Run the script again with or without the option to
# change your mind (and set pillAlpha in ~/.config/waymobar/waymobar.hs:
# glass only looks right on river-fx).
#
# Debian 13 has wlroots 0.18 and river needs 0.20: there river comes with
# its own wlroots either way, and with the libraries that wlroots needs
# newer than Debian's (wayland, libdrm, pixman, xkbcommon). grim 1.5 is
# built too (the overview of workspaces needs it).
#
# SRCDIR holds the checkouts (default: the directory this rivermonad
# checkout is in); a repository that is not there is cloned from GitHub.
# The releases are built (the version of each packaging/arch/PKGBUILD);
# --head builds the last commit of each checkout instead (work that is not
# released yet).
# Everything is built in ~/debbuild; the packages end up in ~/debbuild/debs.
# Afterwards, as your user:
#
#   rivermonad-setup
set -euo pipefail

install=yes fx=no head=no srcdir=
for a in "$@"; do
  case "$a" in
    --no-install) install=no ;;
    --river-fx) fx=yes ;;
    --head) head=yes ;;
    -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "$(basename "$0"): unknown option $a" >&2; exit 2 ;;
    *) srcdir=$a ;;
  esac
done

here="$(cd "$(dirname "$0")" && pwd)"
[ -n "$srcdir" ] || srcdir="$(cd "$here/../../.." && pwd)"
top="$HOME/debbuild"
debs="$top/debs"
arch=$(dpkg --print-architecture)
stamp=$(date +%Y%m%d%H%M)
maintainer='Carlos Prieto Ortiz <prietus@live.com>'

# What is not in a repository of prietus.
river_ver=0.5.2
scenefx_ver=0.5
wlroots_ver=0.20.2
grim_ver=1.5.0
# What wlroots needs and a distribution may have too old: the pkg-config
# name, the least version, and the release that is built in that case.
old_libs='wayland-server 1.24.0 https://gitlab.freedesktop.org/wayland/wayland/-/archive/1.24.0/wayland-1.24.0.tar.gz
wayland-protocols 1.47 https://gitlab.freedesktop.org/wayland/wayland-protocols/-/archive/1.47/wayland-protocols-1.47.tar.gz
libdrm 2.4.129 https://gitlab.freedesktop.org/mesa/drm/-/archive/libdrm-2.4.131/drm-libdrm-2.4.131.tar.gz
pixman-1 0.46.0 https://gitlab.freedesktop.org/pixman/pixman/-/archive/pixman-0.46.4/pixman-pixman-0.46.4.tar.gz
xkbcommon 1.12.0 https://github.com/xkbcommon/libxkbcommon/archive/refs/tags/xkbcommon-1.13.3.tar.gz'
zig_ver=0.17.1    # river needs it; Ubuntu 26.10 has 0.16
symbols_commit=10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7
symbols_date=20261023

log() { printf '\n==> %s\n' "$*"; }
die() { echo "$(basename "$0"): $*" >&2; exit 1; }

# has PACKAGE: apt can install it.
has() { [ -n "$(apt-cache policy "$1" 2>/dev/null | sed -n 's/ *Candidate: //p' | grep -v '(none)')" ]; }

log "Build tools"
sudo apt-get update
# The wlroots river needs: the distribution's, or one built here.
if [ "$fx" = no ] && has libwlroots-0.20-dev; then own_wlroots=no; else own_wlroots=yes; fi
# The GTK 4 bindings of Haskell, where there are any (Debian 13 has none:
# cabal builds them for hasklets).
gi4=
if has libghc-gi-gtk4-dev; then
  gi4='libghc-gi-gtk4-dev libghc-gi-gdk4-dev libghc-gi-graphene-dev'
fi
sudo apt-get install -y --no-install-recommends \
  build-essential git curl ca-certificates pkg-config xz-utils dpkg-dev \
  ghc cabal-install libghc-network-dev \
  libxkbcommon-dev libpango1.0-dev libcairo2-dev libglib2.0-dev \
  libgdk-pixbuf-2.0-dev libpulse-dev \
  libgtk-4-dev libgtk4-layer-shell-dev libgirepository1.0-dev gobject-introspection \
  libghc-aeson-dev libghc-xml-dev libghc-haskell-gi-dev libghc-haskell-gi-base-dev \
  $gi4 libghc-gi-gdkpixbuf-dev libghc-gi-gio-dev \
  libghc-gi-glib-dev libghc-gi-gobject-dev libghc-gi-pango-dev \
  libghc-gi-cairo-dev libghc-gi-cairo-render-dev libghc-gi-cairo-connector-dev c2hs \
  libinput-dev libevdev-dev libpixman-1-dev libwayland-dev \
  wayland-protocols scdoc python3 meson ninja-build foot
if [ "$own_wlroots" = yes ]; then
  sudo apt-get install -y --no-install-recommends \
    libdrm-dev libegl-dev libgles-dev libgbm-dev liblcms2-dev glslang-tools \
    hwdata xwayland patchelf libseat-dev libudev-dev libdisplay-info-dev libliftoff-dev \
    libvulkan-dev libffi-dev libexpat1-dev libxml2-dev bison \
    libxcb1-dev libxcb-composite0-dev libxcb-dri3-dev libxcb-ewmh-dev libxcb-icccm4-dev \
    libxcb-present-dev libxcb-render-util0-dev libxcb-render0-dev libxcb-res0-dev \
    libxcb-shm0-dev libxcb-xfixes0-dev libxcb-xinput-dev libxcb-errors-dev libx11-xcb-dev
else
  sudo apt-get install -y --no-install-recommends libwlroots-0.20-dev
fi
# grim: the distribution's if it is new enough for spacelet (grim -T).
own_grim=no
if dpkg --compare-versions "$(apt-cache policy grim | sed -n 's/ *Candidate: //p')" lt 1.5; then
  own_grim=yes
  sudo apt-get install -y --no-install-recommends libpng-dev libjpeg-dev
fi

mkdir -p "$debs"
built=()

# ---------------------------------------------------------------- helpers

# checkout REPO: the directory of its checkout, cloned if it is missing.
checkout() {
  local dir="$srcdir/$1"
  if [ ! -d "$dir" ]; then
    log "Clone $1" >&2
    git clone "https://github.com/prietus/$1" "$dir" >&2
  fi
  echo "$dir"
}

# version REPO: the release its PKGBUILD names.
version() {
  sed -n 's/^pkgver=//p' "$(checkout "$1")/packaging/arch/PKGBUILD" | head -1
}

# debver VERSION: the version of the package. A --head build sorts above
# the release it comes after, and below the next one.
debver() {
  if [ "$head" = yes ]; then echo "$1+git$stamp-1"; else echo "$1-1"; fi
}

# unpack REPO NAME: the source of the release (or of the last commit, with
# --head) in $top/NAME/src, and an empty $top/NAME/pkg. Sets $src and $pkg.
unpack() {
  local dir ver ref
  dir=$(checkout "$1"); ver=$(version "$1")
  src="$top/$2/src"; pkg="$top/$2/pkg"
  rm -rf "$top/$2"; mkdir -p "$src" "$pkg"
  if [ "$head" = yes ]; then
    ref=HEAD
    [ -z "$(git -C "$dir" status --porcelain -uno)" ] ||
      echo "$(basename "$0"): $dir has changes that are not committed: they are left out" >&2
  else
    ref="v$ver"
    git -C "$dir" rev-parse -q --verify "$ref^{commit}" >/dev/null ||
      git -C "$dir" fetch -q --tags origin
  fi
  git -C "$dir" archive "$ref" | tar -x -C "$src"
}

# shlibs FILE...: the packages of the shared libraries the files are
# linked with (not those the libraries need in turn: they are theirs to
# depend on).
shlibs() {
  local needed
  needed=$(objdump -p "$@" 2>/dev/null | awk '$1 == "NEEDED" {print $2}' | sort -u)
  ldd "$@" 2>/dev/null | awk '/=> \//{print $1, $3}' | sort -u |
    while read -r name lib; do
      grep -q -x -F "$name" <<<"$needed" || continue
      dpkg -S "$(readlink -f "$lib")" 2>/dev/null || dpkg -S "$lib" 2>/dev/null || true
    done | cut -d: -f1 | sort -u | grep -v -x -e libc6 -e libgcc-s1 | paste -sd, | sed 's/,/, /g'
}

# mkdeb NAME VERSION ARCH SUMMARY [Field: value]...: package $pkg.
# Maintainer scripts are files named postinst, postrm... in $pkg/DEBIAN.
mkdeb() {
  local name=$1 ver=$2 a=$3 summary=$4; shift 4
  mkdir -p "$pkg/DEBIAN"
  {
    echo "Package: $name"
    echo "Version: $ver"
    echo "Architecture: $a"
    echo "Maintainer: $maintainer"
    case " $* " in *"Section: "*) ;; *) echo "Section: x11" ;; esac
    echo "Priority: optional"
    echo "Installed-Size: $(du -sk --exclude=DEBIAN "$pkg" | cut -f1)"
    local f
    for f in "$@"; do
      # a field without a value (no libraries to depend on, say) is left out
      case "$f" in *': ') ;; *) echo "$f" ;; esac
    done
    echo "Description: $summary"
  } > "$pkg/DEBIAN/control"
  find "$pkg/DEBIAN" -type f ! -name control ! -name conffiles -exec chmod 0755 {} +
  dpkg-deb --root-owner-group --build "$pkg" "$debs/${name}_${ver}_${a}.deb" >/dev/null
  built+=("$debs/${name}_${ver}_${a}.deb")
  echo "Wrote: $debs/${name}_${ver}_${a}.deb"
}

# docs NAME: its README and its licence.
docs() {
  install -Dm644 "$src/README.md" -t "$pkg/usr/share/doc/$1"
  local l
  for l in LICENSE; do
    [ -f "$src/$l" ] && install -Dm644 "$src/$l" "$pkg/usr/share/doc/$1/copyright"
  done
  return 0
}

# ghcdb NAME: maintainer scripts that tell GHC about the library.
ghcdb() {
  mkdir -p "$pkg/DEBIAN"
  printf '#!/bin/sh\nset -e\nghc-pkg recache --global\n' > "$pkg/DEBIAN/postinst"
  printf '#!/bin/sh\nset -e\nif command -v ghc-pkg >/dev/null; then ghc-pkg recache --global || true; fi\n' > "$pkg/DEBIAN/postrm"
}

# haskell_lib REPO: build the library and the program of a package whose
# configuration (~/.config/REPO/REPO.hs) ghc compiles at run time: the
# library is installed and registered in GHC's package database, as
# Debian's libghc-*-dev packages are.
haskell_lib() {
  local name=$1 conf
  unpack "$name" "$name"
  log "$name: build"
  (
    cd "$src"
    runhaskell Setup configure -O --prefix=/usr \
      --docdir="/usr/share/doc/$name" --datasubdir="$name" \
      --libsubdir='$compiler/$pkgid' >/dev/null
    runhaskell Setup build "-j$(nproc)"
    runhaskell Setup copy --destdir="$pkg"
    runhaskell Setup register --gen-pkg-config="$name.conf"
  )
  conf="$(readlink -f "$(ghc --print-libdir)/package.conf.d")"
  install -Dm644 "$src/$name.conf" "$pkg$conf/$name-$(version "$name").conf"
  ghcdb
  docs "$name"
}

# python_script REPO: a package that is one Python script.
python_script() {
  unpack "$1" "$1"
  install -Dm755 "$src/$1" -t "$pkg/usr/bin"
  sed -i '1s|^#!.*python.*|#!/usr/bin/python3|' "$pkg/usr/bin/$1"
  docs "$1"
}

gtk_python='python3, python3-gi, gir1.2-gtk-4.0, gir1.2-gtk4layershell-1.0, libgtk4-layer-shell0'

# zig: the compiler of ziglang.org, kept in ~/debbuild.
zig() {
  local z="$top/zig-$(uname -m)-linux-$zig_ver"
  if [ ! -x "$z/zig" ]; then
    log "zig $zig_ver" >&2
    curl -fL "https://ziglang.org/download/$zig_ver/zig-$(uname -m)-linux-$zig_ver.tar.xz" | tar -xJ -C "$top"
  fi
  "$z/zig" "$@"
}

# river_build DIR VERSION: build the river in DIR (river or river-fx: the
# same build) into $pkg.
river_build() {
  local zon dep url hash libdir
  libdir="/usr/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH)"
  # The packages of build.zig.zon, where --system looks for them: kept in
  # ~/debbuild from one run to the next.
  zon="$1/build.zig.zon"
  mkdir -p "$top/zig-packages"
  paste -d' ' <(sed -n 's/^ *\.url = "\(.*\)",$/\1/p' "$zon") <(sed -n 's/^ *\.hash = "\(.*\)",$/\1/p' "$zon") |
    while read -r url hash; do
      [ -d "$top/zig-packages/$hash" ] && continue
      rm -rf "$top/zig-packages/$hash.part"; mkdir -p "$top/zig-packages/$hash.part"
      curl -fsSL --retry 5 --retry-all-errors "$url" | tar -xz -C "$top/zig-packages/$hash.part" --strip-components=1
      mv "$top/zig-packages/$hash.part" "$top/zig-packages/$hash"
    done
  # translate-c does not find the libraries of the headers it includes
  # (the patch of Arch's river, with Ubuntu's library directory).
  sed -i 's|^\( *\)translate_c.linkSystemLibrary("libinput", .{});|&\n\1translate_c.addCFlags(\&[_][]const u8{"-L", "'"$libdir"'"});|' "$1/build.zig"
  grep -q 'translate_c.addCFlags' "$1/build.zig" || die "river: build.zig is not as expected"
  (
    cd "$1"
    export ZIG_GLOBAL_CACHE_DIR="$1/zig-cache"
    DESTDIR="$pkg" zig build --prefix /usr --search-prefix /usr --system "$top/zig-packages" \
      -Dcpu=baseline -Dpie -Doptimize=ReleaseSafe -Dxwayland -Dman-pages -Dversion-string="$2"
  )
  install -Dm644 "$1/contrib/river.desktop" -t "$pkg/usr/share/wayland-sessions"
  install -Dm644 "$1/README.md" -t "$pkg/usr/share/doc/river"
}

# ---------------------------------------------------------------- packages

log "fonts-material-symbols-rounded"
src="$top/fonts-material-symbols-rounded/src"; pkg="$top/fonts-material-symbols-rounded/pkg"
rm -rf "$top/fonts-material-symbols-rounded"; mkdir -p "$src" "$pkg"
curl -fsSL --retry 5 --retry-all-errors -o "$src/MaterialSymbolsRounded.ttf" \
  "https://raw.githubusercontent.com/google/material-design-icons/$symbols_commit/variablefont/MaterialSymbolsRounded%5BFILL,GRAD,opsz,wght%5D.ttf"
curl -fsSL --retry 5 --retry-all-errors -o "$src/LICENSE" "https://raw.githubusercontent.com/google/material-design-icons/$symbols_commit/LICENSE"
install -Dm644 "$src/MaterialSymbolsRounded.ttf" -t "$pkg/usr/share/fonts/truetype/material-symbols"
install -Dm644 "$src/LICENSE" "$pkg/usr/share/doc/fonts-material-symbols-rounded/copyright"
mkdeb fonts-material-symbols-rounded "0~${symbols_date}-1" all \
  "Material Symbols Rounded, Google's variable icon font" "Section: fonts"

if [ "$own_wlroots" = yes ]; then
  # SceneFX takes the place of the scene functions of wlroots: the program
  # is linked with both, and those of SceneFX come first. But wlroots calls
  # some of them itself (for a layer surface, a subsurface...), and Ubuntu
  # links its libraries with -Bsymbolic-functions, so its wlroots goes on
  # calling its own: the two get mixed and river-fx crashes at the first
  # blur. So river-fx comes with a wlroots and a SceneFX of its own, in
  # /usr/lib/river-fx, which nothing else uses. And where the distribution
  # has no wlroots for river (Debian 13), river comes with its own as well,
  # in /usr/lib/river.
  if [ "$fx" = yes ]; then name=river-fx; else name=river; fi
  fxlib=/usr/lib/$name
  if [ "$fx" = yes ]; then
    unpack river-fx river-fx
    ver=$(version river-fx)
  else
    src="$top/river/src"; pkg="$top/river/pkg"
    rm -rf "$top/river"; mkdir -p "$src" "$pkg"
    curl -fsSL --retry 5 --retry-all-errors "https://codeberg.org/river/river/archive/v$river_ver.tar.gz" | tar -xz -C "$src" --strip-components=1
    ver=$river_ver
  fi
  fxsrc="$src"
  deps="$top/$name/deps"; mkdir -p "$deps/pc"
  export PKG_CONFIG_PATH="$deps/pc"
  # private_lib NAME URL [meson option]...: build it into $pkg$fxlib, and
  # leave a .pc that points there for what is built against it next.
  private_lib() {
    local name=$1 url=$2; shift 2
    log "$fxlib: $name"
    mkdir -p "$deps/$name"
    curl -fsSL --retry 5 --retry-all-errors "$url" | tar -xz -C "$deps/$name" --strip-components=1
    (
      cd "$deps/$name"
      PATH="$pkg$fxlib/bin:$PATH" LDFLAGS="-Wl,-rpath,$fxlib/lib" \
        meson setup build --prefix="$fxlib" --libdir=lib --buildtype=release "$@" >/dev/null
      ninja -C build
      DESTDIR="$pkg" ninja -C build install >/dev/null
    )
    local pc
    for pc in "$pkg$fxlib"/lib/pkgconfig/*.pc "$pkg$fxlib"/share/pkgconfig/*.pc; do
      [ -f "$pc" ] || continue
      sed "s|^prefix=.*|prefix=$pkg$fxlib|" "$pc" > "$deps/pc/$(basename "$pc")"
    done
  }
  # The libraries of the distribution that are too old for this wlroots.
  private=
  while read -r pc least url; do
    pkg-config --atleast-version="$least" "$pc" 2>/dev/null && continue
    private="$private $pc"
    case "$pc" in
      wayland-server) private_lib wayland "$url" -Dtests=false -Ddocumentation=false ;;
      wayland-protocols) private_lib "$pc" "$url" -Dtests=false ;;
      libdrm) private_lib "$pc" "$url" -Dtests=false -Dman-pages=disabled -Dvalgrind=disabled -Dcairo-tests=disabled ;;
      pixman-1) private_lib pixman "$url" -Dtests=disabled -Ddemos=disabled -Dgtk=disabled -Dlibpng=disabled ;;
      xkbcommon) private_lib "$pc" "$url" -Denable-tools=false -Denable-x11=false -Denable-docs=false -Denable-xkbregistry=false ;;
    esac
  done <<<"$old_libs"
  private_lib wlroots "https://gitlab.freedesktop.org/wlroots/wlroots/-/archive/$wlroots_ver/wlroots-$wlroots_ver.tar.gz" \
    -Dexamples=false -Dxwayland=enabled -Dbackends=drm,libinput,x11 -Drenderers=gles2,vulkan
  if [ "$fx" = yes ]; then
    private_lib scenefx "https://github.com/wlrfx/scenefx/archive/refs/tags/$scenefx_ver.tar.gz" -Dexamples=false
    [ "$(readelf -rW "$pkg$fxlib"/lib/libwlroots-*.so | grep -c wlr_scene_buffer_create)" -gt 0 ] ||
      die "river-fx: this wlroots calls its own scene functions, SceneFX cannot replace them"
  fi

  log "$name"
  river_build "$fxsrc" "$ver"
  unset PKG_CONFIG_PATH
  patchelf --set-rpath "$fxlib/lib" "$pkg/usr/bin/river"
  # only the libraries: nothing else is built against them
  rm -rf "$pkg$fxlib"/include "$pkg$fxlib"/lib/pkgconfig "$pkg$fxlib"/share "$pkg$fxlib"/bin
  find "$pkg$fxlib/lib" -name '*.a' -delete
  for l in wlroots $([ "$fx" = yes ] && echo scenefx) $private; do
    l=${l%-server}; l=${l%-1}; [ "$l" = wayland-protocols ] && continue
    for lic in "$deps/$l"/LICENSE "$deps/$l"/COPYING; do
      if [ -f "$lic" ]; then install -Dm644 "$lic" "$pkg/usr/share/doc/$name/copyright.$l"; break; fi
    done
  done
  libdeps=$(LD_LIBRARY_PATH="$pkg$fxlib/lib" shlibs "$pkg/usr/bin/river" "$pkg$fxlib"/lib/*.so)
  if [ "$fx" = yes ]; then
    mkdeb river-fx "$(debver "$ver")" "$arch" \
      "The river Wayland compositor drawn with SceneFX" \
      "Depends: $libdeps" "Recommends: xwayland" \
      "Provides: river (= $river_ver)" "Conflicts: river, scenefx" "Replaces: river, scenefx"
  else
    mkdeb river "$river_ver-1" "$arch" "Non-monolithic Wayland compositor" \
      "Depends: $libdeps" "Recommends: xwayland" \
      "Conflicts: river-fx" "Replaces: river-fx"
  fi
else
  log "river $river_ver"
  src="$top/river/src"; pkg="$top/river/pkg"
  rm -rf "$top/river"; mkdir -p "$src" "$pkg"
  curl -fsSL --retry 5 --retry-all-errors "https://codeberg.org/river/river/archive/v$river_ver.tar.gz" | tar -xz -C "$src" --strip-components=1
  river_build "$src" "$river_ver"
  mkdeb river "$river_ver-1" "$arch" "Non-monolithic Wayland compositor" \
    "Depends: $(shlibs "$pkg/usr/bin/river")" "Recommends: xwayland" \
    "Conflicts: river-fx" "Replaces: river-fx"
fi

if [ "$own_grim" = yes ]; then
  log "grim $grim_ver"
  src="$top/grim/src"; pkg="$top/grim/pkg"
  rm -rf "$top/grim"; mkdir -p "$src" "$pkg"
  curl -fsSL --retry 5 --retry-all-errors "https://gitlab.freedesktop.org/emersion/grim/-/archive/v$grim_ver/grim-v$grim_ver.tar.gz" | tar -xz -C "$src" --strip-components=1
  (
    cd "$src"
    meson setup build --prefix=/usr --buildtype=release >/dev/null
    ninja -C build
    DESTDIR="$pkg" ninja -C build install >/dev/null
  )
  install -Dm644 "$src/LICENSE" "$pkg/usr/share/doc/grim/copyright"
  mkdeb grim "$grim_ver-0rivermonad1" "$arch" "Grab images from a Wayland compositor" \
    "Depends: $(shlibs "$pkg/usr/bin/grim")" "Section: graphics"
fi

# The C libraries a configuration is linked with when ghc compiles it.
haskell_lib waymobar
mkdeb waymobar "$(debver "$(version waymobar)")" "$arch" \
  "Wayland status bar written and configured in Haskell" \
  "Depends: ghc, libghc-network-dev, libpango1.0-dev, libcairo2-dev, libglib2.0-dev, libgdk-pixbuf-2.0-dev, libpulse-dev, $(shlibs "$pkg/usr/bin/waymobar")" \
  "Recommends: curl, libnotify-bin"

haskell_lib bgmonad
mkdeb bgmonad "$(debver "$(version bgmonad)")" "$arch" \
  "Living wallpaper for Wayland, written and configured in Haskell" \
  "Depends: ghc, libghc-network-dev, libgdk-pixbuf-2.0-dev, $(shlibs "$pkg/usr/bin/bgmonad")" \
  "Recommends: libnotify-bin"

log "hasklets: build (the GTK 4 bindings the distribution lacks come from Hackage)"
unpack hasklets hasklets
# An older gtk4-layer-shell (1.0, Debian 13) does not say that the
# namespace may be null, and its binding takes a Text, not a Maybe.
gir=/usr/share/gir-1.0/Gtk4LayerShell-1.0.gir
if ! awk '/c:identifier="gtk_layer_set_namespace"/,/<\/function>/' "$gir" | grep -q 'nullable="1"'; then
  sed -i 's/\(LS\.setNamespace [a-z]*\) (Just "hasklets")/\1 "hasklets"/' "$src/app/Main.hs"
fi
(
  cd "$src"
  export CABAL_DIR="$top/cabal"
  cabal update >/dev/null
  cabal build -j2 exe:hasklets
  install -Dm755 "$(cabal list-bin exe:hasklets)" "$pkg/usr/bin/hasklets"
)
docs hasklets
mkdeb hasklets "$(debver "$(version hasklets)")" "$arch" \
  "Desktop widgets for Wayland in Haskell" \
  "Depends: $(shlibs "$pkg/usr/bin/hasklets")" "Recommends: curl, fonts-inter, upower"

python_script shotlet
mkdeb shotlet "$(debver "$(version shotlet)")" all \
  "Screenshot and screen recording toolbar for Wayland" \
  "Depends: $gtk_python, grim, wf-recorder, wl-clipboard" "Recommends: slurp, swappy, ffmpeg, curl"

python_script locklet
install -Dm644 "$src/pam/locklet" "$pkg/etc/pam.d/locklet"
mkdir -p "$pkg/DEBIAN"; echo /etc/pam.d/locklet > "$pkg/DEBIAN/conffiles"
mkdeb locklet "$(debver "$(version locklet)")" all \
  "Lock screen for river and rivermonad" \
  "Depends: $gtk_python, libpam0g" "Recommends: python3-pil, grim"

haskell_lib rivermonad
# The session: river-session starts river with /usr/share/rivermonad/init
# unless the user has a ~/.config/river/init.
install -Dm755 "$src/contrib/session/river-session" -t "$pkg/usr/bin"
install -Dm755 "$src/contrib/session/init" -t "$pkg/usr/share/rivermonad"
sed 's|@BINDIR@|/usr/bin|' "$src/contrib/session/rivermonad.desktop" |
  install -Dm644 /dev/stdin "$pkg/usr/share/wayland-sessions/rivermonad.desktop"
rmver=$(debver "$(version rivermonad)")
mkdeb rivermonad "$rmver" "$arch" \
  "Xmonad-style tiling window manager for the river Wayland compositor" \
  "Depends: river (>= 0.4), ghc, libghc-network-dev, libxkbcommon-dev, libpango1.0-dev, libcairo2-dev, $(shlibs "$pkg/usr/bin/rivermonad")" \
  "Recommends: foot, fuzzel, kanshi, libnotify-bin" "Suggests: rivermonad-dotfiles"

# rivermonad-dotfiles: the desktop of examples/dotfiles. A package must not
# write in /home: the files go to /usr/share/rivermonad/dotfiles and each
# user copies them to ~/.config with rivermonad-setup.
log "rivermonad-dotfiles"
dotsrc="$src"
pkg="$top/rivermonad-dotfiles/pkg"; rm -rf "$top/rivermonad-dotfiles"; mkdir -p "$pkg/usr/share/rivermonad/dotfiles"
cp -r "$dotsrc/examples/dotfiles/config" "$dotsrc/examples/dotfiles/local" "$pkg/usr/share/rivermonad/dotfiles/"
# The build scripts compile against a source checkout; with the packaged
# libraries plain ghc is used.
rm "$pkg"/usr/share/rivermonad/dotfiles/config/{rivermonad,waymobar,bgmonad}/build
# The polkit agent (Debian 13 no longer has GNOME's: MATE's there), the
# terminal's font (foot.ini names one with Powerline symbols that neither
# has) and the browser.
if has policykit-1-gnome; then
  polkit=policykit-1-gnome
  agent=/usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1
  agentid=polkit-gnome-authentication-agent-1
else
  polkit=mate-polkit
  agent=/usr/libexec/polkit-mate-authentication-agent-1
  agentid=polkit-mate-authentication-agent-1
fi
if has fonts-ubuntu; then
  fonts=fonts-ubuntu mono='Ubuntu Mono'
else
  fonts=fonts-jetbrains-mono mono='JetBrains Mono'
fi
# Where the agents are, and GeoClue's.
sed -i -e "s|/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1|$agent|" \
  -e "s|\"polkit-gnome-authentication-agent-1\"|\"$agentid\"|" \
  -e 's|/usr/lib/geoclue-2.0/demos/agent|/usr/libexec/geoclue-2.0/demos/agent|' \
  "$pkg/usr/share/rivermonad/dotfiles/config/rivermonad/rivermonad.hs"
grep -q -F "$agent" "$pkg/usr/share/rivermonad/dotfiles/config/rivermonad/rivermonad.hs" ||
  die "dotfiles: rivermonad.hs is not as expected (polkit agent)"
sed -i "s|^font=Ubuntu Mono derivative Powerline:|font=$mono:|" \
  "$pkg/usr/share/rivermonad/dotfiles/config/foot/foot.ini"
# An older foot (Debian 13 has 1.21) has the colours in [colors], not in
# [colors-dark], and one older still the cursor's in [cursor]: ask it.
footok() { printf '%b' "$1" > "$top/foot-probe.ini"; foot --check-config -c "$top/foot-probe.ini" 2>/dev/null; }
d="$pkg/usr/share/rivermonad/dotfiles"
if ! footok '[colors-dark]\ncursor=11111b cba6f7\n'; then
  sed -i 's/^\[colors-dark\]$/[colors]/' "$d/config/foot/foot.ini"
  if footok '[colors]\ncursor=11111b cba6f7\n'; then
    sed -i 's/^\[colors-dark\]$/[colors]/' "$d/config/foot/theme.ini"
    sed -i 's/\[colors-dark\]\\ncursor=/[colors]\\ncursor=/' "$d/local/bin/theme"
  else
    sed -i -e 's/^\[colors-dark\]$/[cursor]/' -e 's/^cursor=/color=/' "$d/config/foot/theme.ini"
    sed -i 's/\[colors-dark\]\\ncursor=/[cursor]\\ncolor=/' "$d/local/bin/theme"
  fi
  ! grep -q -F '[colors-dark]\ncursor=' "$d/local/bin/theme" || die "dotfiles: theme is not as expected (foot)"
  sed "s|^include=.*|include=$d/config/foot/theme.ini|" "$d/config/foot/foot.ini" > "$top/foot-probe.ini"
  foot --check-config -c "$top/foot-probe.ini" || die "dotfiles: foot does not take foot.ini"
fi
if ! has firefox && has firefox-esr; then
  # Debian's Firefox: firefox-esr, with its own name for the window too.
  sed -i -e 's|runOrRaise "firefox" isFirefox|runOrRaise "firefox-esr" isFirefox|' \
    -e 's|appId =? "firefox_firefox" <\|\|> appId =? "firefox"|appId =? "firefox-esr" <\|\|> appId =? "firefox"|' \
    "$pkg/usr/share/rivermonad/dotfiles/config/rivermonad/rivermonad.hs"
  sed -i 's|"firefox.desktop"|"firefox-esr.desktop"|' "$pkg/usr/share/rivermonad/dotfiles/config/docklet/config.json"
fi
install -Dm755 "$dotsrc/examples/dotfiles/install.sh" "$pkg/usr/bin/rivermonad-setup"
install -Dm644 "$dotsrc/examples/dotfiles/README.md" -t "$pkg/usr/share/doc/rivermonad-dotfiles"
mkdeb rivermonad-dotfiles "$rmver" all "A complete river + rivermonad desktop" \
  "Depends: rivermonad (= $rmver), waymobar (>= 0.7.0), bgmonad, hasklets (>= 0.1.10.0), shotlet (>= 0.1.3), locklet (>= 0.2.2), spacelet, docklet, rivernify, themelet, $polkit, cliphist, gammastep, geoclue-2.0, foot, fuzzel, kanshi, libnotify-bin, grim, slurp, swappy, wl-clipboard, wf-recorder, wtype, unicode-data, wireplumber, xdg-desktop-portal-wlr, xdg-desktop-portal-gtk, fonts-inter, $fonts, fonts-noto-color-emoji, fonts-material-symbols-rounded" \
  "Recommends: libglib2.0-bin" "Suggests: mako-notifier, firefox | firefox-esr, gcc, imagemagick"

# These two need rivermonad only to run.
python_script spacelet
mkdeb spacelet "$(debver "$(version spacelet)")" all \
  "Overview of rivermonad's workspaces with live window thumbnails" \
  "Depends: $gtk_python, grim (>= 1.5), rivermonad (>= 0.4.3)"

python_script docklet
mkdeb docklet "$(debver "$(version docklet)")" all \
  "Dock for river and rivermonad that hides at the edge of the screen" \
  "Depends: $gtk_python, rivermonad (>= 0.4.3)"

python_script rivernify
install -Dm644 "$src/examples/style.css" -t "$pkg/usr/share/doc/rivernify/examples"
mkdeb rivernify "$(debver "$(version rivernify)")" all \
  "Notifications and a notification centre for river and rivermonad" \
  "Depends: $gtk_python, python3-cairo, python3-gi-cairo, gir1.2-gdkpixbuf-2.0, gir1.2-graphene-1.0, gir1.2-pango-1.0" \
  "Recommends: rivermonad, libnotify-bin" "Provides: notification-daemon"

python_script themelet
mkdeb themelet "$(debver "$(version themelet)")" all \
  "The look of a river + rivermonad desktop in a window" \
  "Depends: python3, python3-gi, gir1.2-gtk-4.0, rivermonad (>= 0.9.0)"

# ---------------------------------------------------------------- install

if [ "$install" = no ]; then
  log "Built (not installed):"
  printf '%s\n' "${built[@]}"
  exit 0
fi

log "Install"
# scenefx only with river-fx; one river takes the place of the other.
sudo apt-get install -y --allow-downgrades --reinstall "${built[@]}"

log "Installed"
dpkg-query -W -f='${Package} ${Version}\n' river river-fx rivermonad rivermonad-dotfiles 2>/dev/null || true
echo "river -version: $(river -version 2>&1)"

log "Done"
cat <<'EOF'
Now, as your user:

  rivermonad-setup                          # copies the dotfiles to ~/.config
  rivermonad-setup --force                  # if you ran it before: replaces yours (keeps .bak)

Then log out and choose "river + rivermonad" on the login screen. The dock
is at the left edge, the panel to log out and power off at the right one,
and Super+Ctrl+T changes the accent colour and its wallpaper.
EOF
