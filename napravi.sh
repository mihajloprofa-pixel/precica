#!/bin/sh
# Sklapa Prečicu i otvara instalaciju.
set -eu
cd "$(dirname "$0")"

[ "$(uname)" = "Darwin" ] || { echo "Ovo se pokreće na Macu."; exit 1; }
if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Nedostaju besplatni Apple alati. Otvaram njihovu instalaciju."
    echo "Kad se završi, pokreni ovu skriptu ponovo."
    xcode-select --install || true
    exit 1
fi

identity="$(sh scripts/potpis.sh)"
# Proba potpisa: ako sertifikat ne radi, koristi se privremeni potpis.
probe="$(mktemp)"
cp /usr/bin/true "$probe"
if [ "$identity" != "-" ] && ! codesign --force --sign "$identity" "$probe" >/dev/null 2>&1; then identity="-"; fi
rm -f "$probe"
[ "$identity" != "-" ] || echo "Napomena: nema stalnog potpisa, pa će macOS posle svake nove verzije ponovo tražiti dozvole."

echo "Sklapam aplikaciju, sačekaj…"
make pkg SIGN_IDENTITY="$identity"
pkg="$(ls -t build/Precica-*.pkg | head -1)"
echo "Gotovo: $pkg"
open "$pkg"
