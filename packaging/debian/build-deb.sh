#!/usr/bin/env bash
# Builds e-ultra_<version>-1_all.deb from this checkout.
# Usage: packaging/debian/build-deb.sh [output dir]
set -euo pipefail
cd "$(dirname "$0")/../.."
V=$(sed -n 's/^VERSION="\(.*\)"/\1/p' e)
OUT="${1:-.}"
R=$(mktemp -d)
install -d "$R/DEBIAN" "$R/usr/bin" "$R/usr/share/e-ultra/lib/lang" "$R/usr/share/e-ultra/lib/cepro" "$R/usr/share/doc/e-ultra"
install -m755 e "$R/usr/share/e-ultra/e"
install -m644 lib/*.sh "$R/usr/share/e-ultra/lib/"
install -m644 lib/lang/*.sh "$R/usr/share/e-ultra/lib/lang/"
install -m644 lib/cepro/*.py lib/cepro/*.png "$R/usr/share/e-ultra/lib/cepro/"
install -m644 hooks.example.sh "$R/usr/share/e-ultra/"
ln -s ../share/e-ultra/e "$R/usr/bin/e"
install -m644 README.md "$R/usr/share/doc/e-ultra/README.md"
install -m644 LICENSE "$R/usr/share/doc/e-ultra/copyright"
cat > "$R/DEBIAN/control" <<CTL
Package: e-ultra
Version: ${V}-1
Architecture: all
Maintainer: kalshux <kalshux@users.noreply.github.com>
Depends: bash, coreutils, findutils, gawk | mawk, grep, procps, sed
Recommends: zip
Suggests: fzf, network-manager, libglib2.0-bin
Section: utils
Priority: optional
Homepage: https://github.com/kalshux/e-ultra-
Description: say what you want in plain words and get the right Linux command
 e turns plain requests like "what's eating my ram" into the matching shell
 command, explains it, and asks before anything risky. It understands
 English, Chinese, Hindi, Spanish, French, Arabic, Bengali, Portuguese,
 Russian, Urdu and Korean, and answers in the language you used.
CTL
mkdir -p "$OUT"
dpkg-deb --root-owner-group --build "$R" "$OUT/e-ultra_${V}-1_all.deb" >/dev/null
rm -rf "$R"
echo "$OUT/e-ultra_${V}-1_all.deb"
