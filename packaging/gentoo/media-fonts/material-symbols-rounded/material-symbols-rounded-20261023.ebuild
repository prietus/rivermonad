# Copyright 2026 Carlos Prieto Ortiz
# Distributed under the terms of the BSD 3-Clause License

EAPI=8

inherit font

COMMIT="10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7"

DESCRIPTION="Material Symbols Rounded, Google's variable icon font"
HOMEPAGE="https://fonts.google.com/icons"
SRC_URI="https://raw.githubusercontent.com/google/material-design-icons/${COMMIT}/variablefont/MaterialSymbolsRounded%5BFILL,GRAD,opsz,wght%5D.ttf -> ${P}.ttf"
S="${WORKDIR}"

LICENSE="Apache-2.0"
SLOT="0"
KEYWORDS="~amd64 ~arm64"

FONT_SUFFIX="ttf"

src_unpack() {
	cp "${DISTDIR}/${P}.ttf" "${S}/MaterialSymbolsRounded.ttf" || die
}
