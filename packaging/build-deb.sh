#!/usr/bin/env bash
# Build a Debian/Ubuntu package for Beholder.
#
#   ./packaging/build-deb.sh            # -> dist/beholder_<version>_<arch>.deb
#   sudo apt install ./dist/beholder_*.deb
#
# Requires: cargo, dpkg-deb, dpkg-shlibdeps (package dpkg-dev).
set -euo pipefail
umask 022

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PKG=beholder
MAINTAINER="${DEB_MAINTAINER:-Beholder Contributors <noreply@beholder.invalid>}"
HOMEPAGE="${DEB_HOMEPAGE:-https://github.com/newsand/Beholder}"

for tool in cargo dpkg-deb dpkg-shlibdeps; do
    command -v "$tool" >/dev/null || { echo "error: '$tool' not found (apt install dpkg-dev / rustup)" >&2; exit 1; }
done

# Cargo "1.0.0-beta" -> Debian "1.0.0~beta" so the final 1.0.0 sorts higher.
CARGO_VERSION="$(sed -n '/^\[workspace.package\]/,/^\[/{s/^version *= *"\(.*\)"/\1/p}' Cargo.toml)"
VERSION="${CARGO_VERSION//-/\~}"
ARCH="$(dpkg --print-architecture)"
DEB="dist/${PKG}_${VERSION}_${ARCH}.deb"

echo "==> Building ${PKG} ${CARGO_VERSION} (release)"
cargo build --release -p beholder

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
PKGROOT="$STAGE/root"

echo "==> Staging files"
install -Dm755 target/release/beholder "$PKGROOT/usr/bin/beholder"
strip --strip-unneeded "$PKGROOT/usr/bin/beholder"

install -Dm644 packaging/beholder.desktop "$PKGROOT/usr/share/applications/beholder.desktop"
for icon in assets/icons/beholder-*.png; do
    size="$(basename "$icon" .png)"; size="${size#beholder-}"
    install -Dm644 "$icon" "$PKGROOT/usr/share/icons/hicolor/${size}x${size}/apps/beholder.png"
done
install -Dm644 assets/icons/beholder-256.png "$PKGROOT/usr/share/pixmaps/beholder.png"

DOC="$PKGROOT/usr/share/doc/$PKG"
install -d "$DOC"
{
    echo "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/"
    echo "Upstream-Name: Beholder"
    echo "Source: $HOMEPAGE"
    echo
    echo "Files: *"
    echo "Copyright: Beholder Contributors"
    echo "License: MIT"
    sed 's/^$/./; s/^/ /' LICENSE
} > "$DOC/copyright"
install -m644 README.md "$DOC/README.md"
if [[ -f docs/CHANGELOG.md ]]; then
    gzip -9n < docs/CHANGELOG.md > "$DOC/changelog.gz"
fi

echo "==> Resolving shared library dependencies"
# dpkg-shlibdeps wants a debian/control next to it; give it a throwaway one.
mkdir -p "$STAGE/shlib/debian"
printf 'Source: %s\n\nPackage: %s\nArchitecture: any\n' "$PKG" "$PKG" > "$STAGE/shlib/debian/control"
SHLIBS="$(cd "$STAGE/shlib" && dpkg-shlibdeps -O "$PKGROOT/usr/bin/beholder" 2>/dev/null | sed -n 's/^shlibs:Depends=//p')"
# winit/glutin dlopen() these at runtime, so shlibdeps can't see them.
# (The file dialog talks to xdg-desktop-portal over D-Bus, hence Recommends.)
DLOPEN_DEPS="libgl1, libegl1, libxkbcommon0, libwayland-client0, libwayland-egl1, libx11-6, libxcursor1, libxrandr2, libxi6"
DEPENDS="${SHLIBS:+$SHLIBS, }$DLOPEN_DEPS"

INSTALLED_SIZE="$(du -sk --apparent-size "$PKGROOT" | cut -f1)"

install -d "$PKGROOT/DEBIAN"
cat > "$PKGROOT/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Architecture: $ARCH
Maintainer: $MAINTAINER
Installed-Size: $INSTALLED_SIZE
Depends: $DEPENDS
Recommends: xdg-desktop-portal
Suggests: libnvidia-compute | nvidia-driver
Section: utils
Priority: optional
Homepage: $HOMEPAGE
Description: Process and NVIDIA VRAM monitor for Linux
 Beholder is a desktop process monitor that tracks RSS, CPU% and NVIDIA
 VRAM usage of selected processes over time, built for hunting memory
 leaks in RAM and VRAM.
 .
 It also offers a headless MCP mode (beholder --mcp) so AI agents can
 query live metrics over stdio. VRAM features need the NVIDIA driver
 (NVML); without it RAM/CPU monitoring still works.
EOF

if command -v desktop-file-validate >/dev/null; then
    desktop-file-validate "$PKGROOT/usr/share/applications/beholder.desktop"
fi

echo "==> Building $DEB"
mkdir -p dist
dpkg-deb --root-owner-group -Zxz --build "$PKGROOT" "$DEB" >/dev/null

echo
dpkg-deb --info "$DEB" | sed -n '/Package:/,$p'
echo
echo "Done: $DEB ($(du -h "$DEB" | cut -f1))"
echo "Install with: sudo apt install ./$DEB"
