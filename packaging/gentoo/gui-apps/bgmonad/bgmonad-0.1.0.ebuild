# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

CABAL_FEATURES="lib profile"
inherit haskell-cabal

DESCRIPTION="Living wallpaper for Wayland, written and configured in Haskell"
HOMEPAGE="https://github.com/prietus/bgmonad"
SRC_URI="https://github.com/prietus/bgmonad/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0/${PV}"
KEYWORDS="~amd64 ~arm64"

# ghc is needed at run time too: ~/.config/bgmonad/bgmonad.hs is compiled against
# the library this package installs (like xmonad).
RDEPEND="
	>=dev-lang/ghc-9.2:=
	>=dev-haskell/network-3.1:=
	x11-libs/gdk-pixbuf:2
"
DEPEND="${RDEPEND}"
BDEPEND="virtual/pkgconfig"
