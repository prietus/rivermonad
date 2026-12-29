# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

CABAL_FEATURES="lib profile"
inherit haskell-cabal

DESCRIPTION="Xmonad-style tiling window manager for the river Wayland compositor"
HOMEPAGE="https://github.com/prietus/rivermonad"
SRC_URI="https://github.com/prietus/rivermonad/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0/${PV}"
KEYWORDS="~amd64 ~arm64"

# ghc is needed at run time too: ~/.config/rivermonad/rivermonad.hs is compiled against
# the library this package installs (like xmonad).
RDEPEND="
	>=dev-lang/ghc-9.2:=
	>=dev-haskell/network-3.1:=
	|| ( gui-wm/river-fx >=gui-wm/river-0.4 )
	x11-libs/cairo
	x11-libs/libxkbcommon
	x11-libs/pango
"
DEPEND="${RDEPEND}"
BDEPEND="virtual/pkgconfig"

src_install() {
	haskell-cabal_src_install

	# The session: river-session starts river with /usr/share/rivermonad/init
	# unless the user has a ~/.config/river/init.
	dobin contrib/session/river-session
	exeinto /usr/share/rivermonad
	doexe contrib/session/init
	sed 's|@BINDIR@|/usr/bin|' contrib/session/rivermonad.desktop > "${T}/rivermonad.desktop" || die
	insinto /usr/share/wayland-sessions
	doins "${T}/rivermonad.desktop"
}

pkg_postinst() {
	haskell-cabal_pkg_postinst
	elog "A complete desktop (bar, wallpaper, widgets, dock...):"
	elog "  emerge gui-wm/rivermonad-dotfiles && rivermonad-setup"
}
