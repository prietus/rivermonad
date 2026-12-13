# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

DESCRIPTION="A complete river + rivermonad desktop: bar, wallpaper, widgets, dock"
HOMEPAGE="https://github.com/prietus/rivermonad"
SRC_URI="https://github.com/prietus/rivermonad/archive/v${PV}.tar.gz -> rivermonad-${PV}.tar.gz"
S="${WORKDIR}/rivermonad-${PV}/examples/dotfiles"

LICENSE="BSD"
SLOT="0"
KEYWORDS="~amd64 ~arm64"

RDEPEND="
	~gui-wm/rivermonad-${PV}
	>=gui-apps/waymobar-0.7.0
	gui-apps/bgmonad
	>=gui-apps/hasklets-0.1.10.0
	>=gui-apps/shotlet-0.1.3
	>=gui-apps/locklet-0.2.2
	gui-apps/spacelet
	gui-apps/docklet
	gui-apps/rivernify
	gui-apps/themelet
	app-i18n/unicode-emoji
	app-misc/cliphist
	app-misc/geoclue:2.0
	dev-libs/glib:2
	gnome-extra/polkit-gnome
	gui-apps/fuzzel
	gui-apps/grim
	gui-apps/kanshi
	gui-apps/slurp
	gui-apps/swappy
	gui-apps/wf-recorder
	gui-apps/wl-clipboard
	gui-apps/wtype
	gui-libs/xdg-desktop-portal-wlr
	gui-terms/foot
	media-fonts/inter
	media-fonts/material-symbols-rounded
	media-fonts/noto-emoji
	media-fonts/ubuntu-font-family
	media-video/wireplumber
	sys-apps/xdg-desktop-portal-gtk
	x11-libs/libnotify
	x11-misc/gammastep[geoclue]
"

src_prepare() {
	default
	# The build scripts compile against a source checkout; with the
	# installed libraries plain ghc is used.
	rm config/{rivermonad,waymobar,bgmonad}/build || die
	# Where Gentoo has the polkit agent and GeoClue's.
	sed -i -e 's|/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1|/usr/libexec/polkit-gnome-authentication-agent-1|' \
		-e 's|/usr/lib/geoclue-2.0/demos/agent|/usr/libexec/geoclue-2.0/demos/agent|' \
		config/rivermonad/rivermonad.hs || die
	grep -q /usr/libexec/polkit-gnome-authentication-agent-1 config/rivermonad/rivermonad.hs ||
		die "rivermonad.hs is not as expected (polkit agent)"
	# The terminal's font: Ubuntu Mono (media-fonts/ubuntu-font-family),
	# without the Powerline symbols of the one in foot.ini.
	sed -i 's|^font=Ubuntu Mono derivative Powerline:|font=Ubuntu Mono:|' config/foot/foot.ini || die
}

src_install() {
	# A package must not write in /home: each user copies the files to
	# ~/.config with rivermonad-setup.
	insinto /usr/share/rivermonad/dotfiles
	doins -r config local
	fperms -R a+x /usr/share/rivermonad/dotfiles/local/bin
	fperms a+x /usr/share/rivermonad/dotfiles/config/river/init
	newbin install.sh rivermonad-setup
	dodoc README.md
}

pkg_postinst() {
	elog "As your user: rivermonad-setup"
	elog "Then log out and choose \"river + rivermonad\" on the login screen."
	elog "gui-wm/river-fx in place of gui-wm/river gives the rounded corners,"
	elog "the blur and the shadows."
}
