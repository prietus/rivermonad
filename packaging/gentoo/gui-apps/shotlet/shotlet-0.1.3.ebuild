# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

PYTHON_COMPAT=( python3_{11..14} )
inherit python-single-r1

DESCRIPTION="Screenshot and screen recording toolbar for Wayland"
HOMEPAGE="https://github.com/prietus/shotlet"
SRC_URI="https://github.com/prietus/shotlet/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
REQUIRED_USE="${PYTHON_REQUIRED_USE}"

RDEPEND="
	${PYTHON_DEPS}
	$(python_gen_cond_dep '
		dev-python/pygobject:3[${PYTHON_USEDEP}]
	')
	gui-libs/gtk:4[introspection,wayland]
	gui-libs/gtk4-layer-shell[introspection]
	gui-apps/grim
	gui-apps/wf-recorder
	gui-apps/wl-clipboard
	gui-apps/slurp
"

src_install() {
	python_doscript shotlet
	einstalldocs
}
