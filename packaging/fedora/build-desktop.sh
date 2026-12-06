#!/bin/sh
# Build the RPMs of the whole rivermonad desktop on Fedora (>= 44) from the
# specs in packaging/fedora/ of each repository, in dependency order, and
# install them. The Fedora counterpart of `paru -S rivermonad-dotfiles`.
#
#   packaging/fedora/build-desktop.sh [--river-fx] [--head] [--no-install] [--with-luna] [SRCDIR]
#
# --river-fx builds river-fx (river drawn with SceneFX: rounded corners,
# translucency, blur, shadows) and installs it in place of Fedora's river.
# Without it Fedora's river is used; run the script again with or without
# the option to change your mind (and set pillAlpha in
# ~/.config/waymobar/waymobar.hs: glass only looks right on river-fx).
#
# SRCDIR holds the checkouts (default: the directory this rivermonad
# checkout is in); a repository that is not there is cloned from GitHub.
# The releases the specs name are built; --head builds the last commit of
# each checkout instead (work that is not released yet), under the version
# of its spec.
# The RPMs are built in ~/rpmbuild as usual. Afterwards, as your user:
#
#   rivermonad-setup
set -eu

install=yes
luna=no
fx=no
head=no
srcdir=
for a in "$@"; do
  case "$a" in
    --no-install) install=no ;;
    --with-luna) luna=yes ;;
    --river-fx) fx=yes ;;
    --head) head=yes ;;
    -h|--help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "$(basename "$0"): unknown option $a" >&2; exit 2 ;;
    *) srcdir=$a ;;
  esac
done

here="$(cd "$(dirname "$0")" && pwd)"
[ -n "$srcdir" ] || srcdir="$(cd "$here/../../.." && pwd)"

# repository:spec, in the order they have to be built. hasklets takes
# longest: it builds the GTK 4 bindings Fedora does not have.
specs='
rivermonad:material-symbols-rounded-fonts
waymobar:waymobar
bgmonad:bgmonad
hasklets:hasklets
shotlet:shotlet
locklet:locklet
spacelet:spacelet
docklet:docklet
rivernify:rivernify
themelet:themelet
rivermonad:rivermonad
'
[ "$fx" = yes ] && specs="river-fx:river-fx $specs"
[ "$luna" = yes ] && specs="$specs luna:luna"

log() { printf '\n==> %s\n' "$*"; }

log "Build tools"
sudo dnf install -y rpm-build rpmdevtools dnf-plugins-core git

# --head: the packages get a release above the one of the spec (2 becomes
# 2.<date>git), or dnf would say the release is already installed and
# leave the old files there.
stamp=$(date +%Y%m%d%H%M)

built=$(mktemp)
trap 'rm -f "$built"' EXIT

for entry in $specs; do
  repo=${entry%%:*}
  name=${entry#*:}
  dir="$srcdir/$repo"
  if [ ! -d "$dir" ]; then
    log "Clone $repo"
    git clone "https://github.com/prietus/$repo" "$dir"
  fi
  spec="$dir/packaging/fedora/$name.spec"
  [ -f "$spec" ] || { echo "no $spec" >&2; exit 1; }

  log "$name: build dependencies"
  sudo dnf builddep -y "$spec"

  # --head: the source is the checkout's last commit, not the release.
  # (A tarball made that way earlier is not the release: away with it.)
  if [ "$name" = "$repo" ]; then
    ver=$(rpmspec -q --srpm --qf '%{version}' "$spec" 2>/dev/null)
    tarball="$(rpm --eval '%{_sourcedir}')/$(spectool -l -s 0 "$spec" | sed 's|.*/||')"
    if [ -e "$tarball.head" ]; then rm -f "$tarball" "$tarball.head"; fi
    if [ "$head" = yes ]; then
      log "$name: the checkout ($(git -C "$dir" describe --tags --always)) as $ver"
      [ -z "$(git -C "$dir" status --porcelain -uno)" ] ||
        echo "$(basename "$0"): $dir has changes that are not committed: they are left out" >&2
      mkdir -p "$(dirname "$tarball")"
      git -C "$dir" archive --format=tar.gz --prefix="$name-$ver/" -o "$tarball" HEAD
      touch "$tarball.head"
    fi
  fi
  spectool -g -R "$spec"

  if [ "$name" = luna ]; then
    # luna's crates are vendored (Source1): make the tarball from Cargo.lock.
    vendor="$(rpm --eval '%{_sourcedir}')/luna-$(sed -n 's/^version *= *"\(.*\)"/\1/p' "$dir/Cargo.toml" | head -1)-vendor.tar.xz"
    if [ ! -f "$vendor" ]; then
      log "luna: vendor the crates"
      (cd "$dir" && cargo vendor --locked vendor >/dev/null && tar cJf "$vendor" vendor && rm -rf vendor)
    fi
  fi

  log "$name: rpmbuild"
  if [ "$head" = yes ] && [ "$name" = "$repo" ]; then
    set -- --define "dist .${stamp}git$(rpm --eval '%{?dist}')"
  else
    set --
  fi
  rpmbuild -bb "$@" "$spec" 2>&1 | tee "$built.log" | grep -E '^(Wrote|error)' || true
  # tee hides rpmbuild's exit status: a failed build writes no RPMs.
  if ! grep -q '^Wrote:' "$built.log"; then
    tail -30 "$built.log" >&2
    echo "$(basename "$0"): $name did not build" >&2
    exit 1
  fi
  sed -n 's/^Wrote: //p' "$built.log" >> "$built"
done
rm -f "$built.log"

# Debug information, profiling libraries and API documentation are left
# out (they are in ~/rpmbuild/RPMS if you want them), unless an older
# version is installed: it would pin the old -devel and block the update.
rpms=
for rpm in $(grep '\.rpm$' "$built"); do
  case "$rpm" in
    *-debuginfo-*|*-debugsource-*|*-prof-*|*-doc-*)
      rpm -q --quiet "$(rpm -qp --qf '%{NAME}' "$rpm" 2>/dev/null)" || continue ;;
  esac
  rpms="$rpms $rpm"
done

if [ "$install" = no ]; then
  log "Built (not installed):"
  echo "$rpms"
  exit 0
fi

log "Install"
if [ "$fx" = yes ]; then
  # river-fx takes the place of Fedora's river.
  # shellcheck disable=SC2086
  sudo dnf install -y --allowerasing $rpms
else
  # Back from river-fx to Fedora's river, if it was installed.
  if rpm -q --quiet river-fx; then
    sudo dnf swap -y river-fx river
  fi
  # shellcheck disable=SC2086
  sudo dnf install -y $rpms
fi

# dnf leaves a package alone when a newer one is installed (a --head build
# from before, say): what was built now is what has to be there.
older=
for rpm in $rpms; do
  rpm -q --quiet "$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$rpm")" || older="$older $rpm"
done
if [ -n "$older" ]; then
  log "Replace newer builds"
  # shellcheck disable=SC2086
  sudo dnf downgrade -y $older
fi

log "Installed"
rpm -q river-fx 2>/dev/null || rpm -q river || true
rpm -q rivermonad rivermonad-dotfiles
echo "river -version: $(river -version 2>&1)"
if [ "$fx" = yes ] && ! rpm -q --quiet river-fx; then
  echo "$(basename "$0"): river-fx was built but is not installed (see dnf's messages above)" >&2
  exit 1
fi

log "Done"
cat <<'EOF'
Now, as your user:

  rivermonad-setup                          # copies the dotfiles to ~/.config
  rivermonad-setup --force                  # if you ran it before: replaces yours (keeps .bak)

Then log out and choose "river + rivermonad" on the login screen. The dock
is at the left edge, the panel to log out and power off at the right one,
and Super+Ctrl+T changes the accent colour and its wallpaper.
EOF
