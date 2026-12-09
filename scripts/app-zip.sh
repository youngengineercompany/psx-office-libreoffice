#!/usr/bin/env bash
# Make the app-ready zip from an unpacked package directory.
#
#   scripts/app-zip.sh <package-dir> <out.zip>
#
# The app's Gradle build downloads this zip (checked against SHA256SUMS) and
# merges it into the APK, so it holds only what the app ships:
#   jniLibs/<abi>/*.so   without libc++_shared.so: the app already ships the
#                        NDK's copy, and LibreOffice needs no symbol beyond it
#                        (checked when this script was written, NDK 27 vs 28)
#   assets/program, assets/share, assets/unpack
#   licenses/
# Left out: java/ (the app vendors those four MPL files) and assets/dexopt
# (the upstream viewer's baseline profile).
set -euo pipefail
PKG=$(cd "$1" && pwd)
OUT=$2
[ -d "$PKG/jniLibs" ] && [ -d "$PKG/assets" ] || { echo "error: $PKG is not a package directory" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/assets"
cp -R "$PKG/jniLibs" "$STAGE/jniLibs"
find "$STAGE/jniLibs" -name 'libc++_shared.so' -delete
for d in program share unpack; do cp -R "$PKG/assets/$d" "$STAGE/assets/$d"; done
cp -R "$PKG/licenses" "$STAGE/licenses"
cp "$PKG/BUILDINFO.txt" "$STAGE/BUILDINFO.txt"

# Fixed timestamps and sorted entries so the same input gives the same zip.
find "$STAGE" -exec touch -h -t 202601010000 {} +
rm -f "$OUT"
(cd "$STAGE" && find . -type f | LC_ALL=C sort | sed 's|^\./||' | zip -q -X -9 -@ "$OLDPWD/$OUT.tmp")
mv "$OUT.tmp" "$OUT"
echo "app zip: $OUT ($(du -h "$OUT" | cut -f1))"
