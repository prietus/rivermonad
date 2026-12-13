# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

# From build.zig.zon
declare -g -r -A ZBS_DEPENDENCIES=(
	[pixman-0.3.0-LClMnz2VAAAs7QSCGwLimV5VUYx0JFnX5xWU6HwtMuDX.tar.gz]='https://codeberg.org/ifreund/zig-pixman/archive/v0.3.0.tar.gz'
	[wayland-0.7.0-lQa1kuP8AQD5dW7_o-VKLVD_QbqXe7Zob78r2su7Pyex.tar.gz]='https://codeberg.org/ifreund/zig-wayland/archive/v0.7.0.tar.gz'
	[wlroots-0.20.3-jmOlcsh0BACce9rpfvzUI4V3AalGg9GE0QQkvRFoHo1c.tar.gz]='https://codeberg.org/ifreund/zig-wlroots/archive/v0.20.3.tar.gz'
	[xkbcommon-0.5.0-VDqIe8y3AgDU-cGL02xZplwABH3WbpTimrrgbgTgD_3g.tar.gz]='https://codeberg.org/ifreund/zig-xkbcommon/archive/v0.5.0.tar.gz'
)
ZIG_SLOT="0.17"

inherit zig

# 0.5.2.fx6 upstream: river 0.5.2, a release of the effects.
MY_PV="${PV/_p/.fx}"

DESCRIPTION="The river Wayland compositor drawn with SceneFX: corners, blur, shadows"
HOMEPAGE="https://github.com/prietus/river-fx"
SRC_URI="
	https://github.com/prietus/river-fx/archive/v${MY_PV}.tar.gz -> ${PN}-${MY_PV}.tar.gz
	${ZBS_DEPENDENCIES_SRC_URI}
"
S="${WORKDIR}/${PN}-${MY_PV}"

# river: GPL-3-only; its protocols and the bindings: 0BSD, MIT
LICENSE="GPL-3 0BSD MIT CC-BY-SA-4.0"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
IUSE="+X man"

BDEPEND="
	dev-libs/wayland-protocols
	dev-util/wayland-scanner
	man? ( app-text/scdoc )
	|| (
		dev-lang/zig-bin:${ZIG_SLOT}
		dev-lang/zig:${ZIG_SLOT}
	)
"
DEPEND="
	dev-libs/libevdev
	dev-libs/libinput:=
	dev-libs/wayland
	gui-libs/scenefx:0.5[X?]
	gui-libs/wlroots:0.20[X?]
	x11-libs/libxkbcommon[wayland,X?]
	x11-libs/pixman
"
# It is river with one more protocol: it installs the same files.
RDEPEND="${DEPEND}
	!gui-wm/river
"

DOCS=( "README.md" )

BUILD_DIR="${S}"

src_configure() {
	local my_zbs_args=(
		-Dstrip=false # Let Portage control this
		-Dpie=true
		-Dllvm=$(usex amd64 false true)
		-Dman-pages=$(usex man true false)
		-Dxwayland=$(usex X true false)
		-Dversion-string="${MY_PV}"
	)

	zig_src_configure
}

src_install() {
	zig_src_install

	insinto /usr/share/wayland-sessions/
	doins contrib/river.desktop
}
