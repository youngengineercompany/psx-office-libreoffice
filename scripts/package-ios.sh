#!/usr/bin/env bash
# Turns a finished iOS build into what the app links:
#   PsxLibreOffice.xcframework  one static library (every LibreOffice library plus the
#                               component table from native-code.h) and LibreOfficeKit headers
#   psx-lo-ios-resources.zip    the runtime files LibreOffice reads (types, services,
#                               configuration, filters, fonts), unpacked into the app bundle
# A small program is linked against the library for iOS to prove nothing is missing; its
# result and any undefined symbols go into BUILDINFO.txt.
#
# usage: scripts/package-ios.sh <work-root> <out-dir>
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config/versions.env
. "$REPO/config/versions.env"
WORK=${1:?usage: package-ios.sh <work-root> <out-dir>}
OUT=${2:?usage: package-ios.sh <work-root> <out-dir>}
SRC="$WORK/src/libreoffice-$LO_VERSION"
IOS="$SRC/workdir/CustomTarget/ios"
TMP="$OUT/.tmp"
rm -rf "$OUT" && mkdir -p "$TMP/headers/LibreOfficeKit"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
CC=(xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=14.5 -isysroot "$SDK")

# 1. The component table: compiled once here, so the app needs no LibreOffice headers.
cat > "$TMP/psx_native_code.c" <<'C'
#include <native-code.h>
C
"${CC[@]}" -Os -DDISABLE_DYNLOADING -DIOS -I"$IOS" -I"$SRC/include" -c "$TMP/psx_native_code.c" -o "$TMP/psx_native_code.o"

# 2. Every static library, merged (the linker keeps only what is referenced).
tr ' ' '\n' < "$IOS/ios-all-static-libs.list" | sed '/^$/d' | while read -r lib; do
  [ -f "$lib" ] && echo "$lib"
done > "$TMP/libs.txt"
echo "$TMP/psx_native_code.o" >> "$TMP/libs.txt"
echo "merging $(wc -l < "$TMP/libs.txt") libraries"
xcrun libtool -static -no_warning_for_no_symbols -o "$TMP/libpsxlo.a" -filelist "$TMP/libs.txt" 2> "$TMP/libtool.log" || { tail -n 40 "$TMP/libtool.log"; exit 1; }
xcrun strip -S -x "$TMP/libpsxlo.a" 2>/dev/null || true
ls -lh "$TMP/libpsxlo.a"

cp "$SRC"/include/LibreOfficeKit/LibreOfficeKit*.h "$TMP/headers/LibreOfficeKit/"
cat > "$TMP/headers/PsxLibreOffice.h" <<'H'
// Entry point of the statically linked LibreOffice (desktop/source/lib/init.cxx).
#pragma once
#include <LibreOfficeKit/LibreOfficeKit.h>
#ifdef __cplusplus
extern "C" {
#endif
LibreOfficeKit *libreofficekit_hook_2(const char *install_path, const char *user_profile_url);
#ifdef __cplusplus
}
#endif
H

# 3. Link test.
cat > "$TMP/linktest.c" <<'C'
#include "PsxLibreOffice.h"
int main(void) { return libreofficekit_hook_2("", "") != 0; }
C
FRAMEWORKS=(-framework Foundation -framework UIKit -framework CoreFoundation -framework CoreGraphics
  -framework CoreText -framework ImageIO -framework MobileCoreServices -framework UniformTypeIdentifiers
  -framework QuartzCore -framework Security -liconv -lz -lc++)
if "${CC[@]}" -I"$TMP/headers" "$TMP/linktest.c" "$TMP/libpsxlo.a" "${FRAMEWORKS[@]}" -o "$TMP/linktest" 2> "$TMP/link.log"; then
  LINK="link test: OK"
else
  LINK="link test: FAILED (undefined symbols below)"
  grep -E '^ +"|Undefined symbols' "$TMP/link.log" | head -n 200 > "$OUT/undefined-symbols.txt" || true
  cp "$TMP/link.log" "$OUT/link.log"
fi
echo "$LINK"

xcodebuild -create-xcframework -library "$TMP/libpsxlo.a" -headers "$TMP/headers" -output "$TMP/PsxLibreOffice.xcframework" >/dev/null
(cd "$TMP" && ditto -c -k --keepParent PsxLibreOffice.xcframework "$OUT/PsxLibreOffice-$LO_VERSION-ios-arm64.xcframework.zip")
(cd "$IOS" && ditto -c -k --keepParent resources "$OUT/psx-lo-ios-resources-$LO_VERSION.zip")

{
  echo "LibreOffice $LO_VERSION for iOS (arm64, iphoneos SDK $(xcrun --sdk iphoneos --show-sdk-version)), PSX Office build"
  echo "Xcode: $(xcodebuild -version | head -n 1)"
  echo "Libraries merged: $(wc -l < "$TMP/libs.txt")"
  echo "Static library: $(ls -lh "$TMP/libpsxlo.a" | awk '{print $5}')"
  echo "$LINK"
  echo "Link with: ${FRAMEWORKS[*]}"
  echo "Source: $LO_TARBALL_URL (sha256 $LO_TARBALL_SHA256), patches in this repository."
} > "$OUT/BUILDINFO.txt"
(cd "$OUT" && shasum -a 256 *.zip > SHA256SUMS)
rm -rf "$TMP"
cat "$OUT/BUILDINFO.txt"
