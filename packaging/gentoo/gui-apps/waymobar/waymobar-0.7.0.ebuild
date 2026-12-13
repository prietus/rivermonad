# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

CABAL_FEATURES="lib profile"
inherit haskell-cabal

DESCRIPTION="Wayland status bar written and configured in Haskell"
HOMEPAGE="https://github.com/prietus/waymobar"
SRC_URI="https://github.com/prietus/waymobar/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0/${PV}"
KEYWORDS="~amd64 ~arm64"

# ghc is needed at run time too: ~/.config/waymobar/waymobar.hs is compiled against
# the library this package installs (like xmonad).
RDEPEND="
	>=dev-lang/ghc-9.2:=
	>=dev-haskell/network-3.1:=
	dev-libs/glib:2
	media-libs/libpulse
	x11-libs/cairo
	x11-libs/gdk-pixbuf:2
	x11-libs/pango
"
DEPEND="${RDEPEND}"
BDEPEND="virtual/pkgconfig"
