# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit python-single-r1

DESCRIPTION="Notifications and a notification centre for river and rivermonad"
HOMEPAGE="https://github.com/prietus/rivernify"
SRC_URI="https://github.com/prietus/rivernify/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	$(python_gen_cond_dep '
		dev-python/pygobject:3[${PYTHON_USEDEP},cairo]
		dev-python/pycairo[${PYTHON_USEDEP}]
	')
	gui-libs/gtk:4[introspection,wayland]
	gui-libs/gtk4-layer-shell[introspection]
	x11-libs/gdk-pixbuf:2[introspection]
	x11-libs/pango[introspection]
	x11-libs/libnotify
"

src_install() {
	python_doscript rivernify
	einstalldocs
	docinto examples
	dodoc examples/config.json examples/style.css
}
