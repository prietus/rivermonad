# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

inherit multiprocessing

DESCRIPTION="Desktop widgets for Wayland (weather, system, media, calendar...) in Haskell"
HOMEPAGE="https://github.com/prietus/hasklets"
SRC_URI="https://github.com/prietus/hasklets/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
# The GTK 4 bindings of Haskell (gi-gtk4 and what it needs) are not in
# ::gentoo: cabal takes them from Hackage, so the build needs the network.
RESTRICT="network-sandbox test"

RDEPEND="
	dev-libs/glib:2
	dev-libs/gmp:=
	dev-libs/gobject-introspection
	dev-libs/libffi:=
	gui-libs/gtk:4[introspection,wayland]
	gui-libs/gtk4-layer-shell[introspection]
	media-libs/graphene[introspection]
	x11-libs/cairo
	x11-libs/gdk-pixbuf:2[introspection]
	x11-libs/pango[introspection]
"
DEPEND="${RDEPEND}"
BDEPEND="
	>=dev-lang/ghc-9.6
	dev-haskell/cabal-install
	virtual/pkgconfig
"

# GHC links the binary itself, with its own flags.
QA_FLAGS_IGNORED="usr/bin/hasklets"

src_compile() {
	export CABAL_DIR="${T}/cabal"
	cabal update || die
	cabal build -j"$(makeopts_jobs)" exe:hasklets || die
}

src_install() {
	export CABAL_DIR="${T}/cabal"
	dobin "$(cabal list-bin exe:hasklets || die)"
	einstalldocs
}
