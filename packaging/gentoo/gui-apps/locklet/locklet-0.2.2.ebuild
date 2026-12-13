# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit pam python-single-r1

DESCRIPTION="Lock screen for river and rivermonad"
HOMEPAGE="https://github.com/prietus/locklet"
SRC_URI="https://github.com/prietus/locklet/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	$(python_gen_cond_dep '
		dev-python/pygobject:3[${PYTHON_USEDEP}]
		dev-python/pillow[${PYTHON_USEDEP}]
	')
	gui-libs/gtk:4[introspection,wayland]
	gui-libs/gtk4-layer-shell[introspection]
	sys-libs/pam
	gui-apps/grim
"

src_install() {
	python_doscript locklet
	einstalldocs
	newpamd pam/locklet locklet
}
