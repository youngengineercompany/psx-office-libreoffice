#!/usr/bin/env bash
# Collects a finished build into the package the PSX Office app vendors:
#
#   psx-lo-android-<abi>-<version>/
#     jniLibs/<abi>/*.so   liblo-native-code.so, the NSS libraries, libc++_shared.so
#     assets/              LibreOffice's runtime files, exactly as in the upstream viewer APK
#                          (assets/unpack/ is copied to the app's data directory at first run)
#     java/                upstream LibreOfficeKit Java bindings (android/Bootstrap/src), unmodified
#     licenses/            LibreOffice LICENSE and NOTICE, plus this repository's notice
#     BUILDINFO.txt        pinned inputs, patches, external tarballs, checksums
#
# The unstripped liblo-native-code.so goes into a separate symbols archive.
#
# usage: ANDROID_ABI=<abi> scripts/package.sh <work-root> <out-dir>
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config/versions.env
. "$REPO/config/versions.env"
# shellcheck source=abi.sh
. "$REPO/scripts/abi.sh"

WORK=${1:?usage: package.sh <work-root> <out-dir>}
OUT=${2:?usage: package.sh <work-root> <out-dir>}
SRC="$WORK/src/libreoffice-$LO_VERSION"
NAME="psx-lo-android-$ANDROID_ABI-$LO_VERSION"
PKG="$OUT/$NAME"
NDK="$ANDROID_SDK_ROOT/ndk/$ANDROID_NDK_VERSION"
READELF="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf"

shopt -s nullglob
APKS=("$SRC"/android/source/build/outputs/apk/strippedUI/release/*-release-unsigned.apk)
[ "${#APKS[@]}" -eq 1 ] || { echo "error: expected one release APK, found ${#APKS[@]}" >&2; exit 1; }
APK=${APKS[0]}
UNSTRIPPED="$SRC/android/obj/local/$ANDROID_ABI/liblo-native-code.so"
[ -f "$UNSTRIPPED" ] || { echo "error: $UNSTRIPPED missing" >&2; exit 1; }

rm -rf "$PKG" "$OUT/$NAME-symbols"
mkdir -p "$PKG/jniLibs/$ANDROID_ABI" "$PKG/java" "$PKG/licenses" "$OUT/$NAME-symbols"

# Native libraries and assets come from the APK upstream's own Gradle build produced, so the
# set of files is exactly the one the LibreOffice Viewer runs with.
X=$(mktemp -d)
unzip -q "$APK" "lib/$ANDROID_ABI/*" "assets/*" -d "$X"
cp "$X/lib/$ANDROID_ABI/"*.so "$PKG/jniLibs/$ANDROID_ABI/"
mv "$X/assets" "$PKG/assets"
rm -rf "$X"
[ -f "$PKG/jniLibs/$ANDROID_ABI/liblo-native-code.so" ] || { echo "error: liblo-native-code.so not in APK" >&2; exit 1; }
[ -d "$PKG/assets/unpack" ] || { echo "error: assets/unpack missing" >&2; exit 1; }

cp -R "$SRC/android/Bootstrap/src/." "$PKG/java/"
cp "$SRC/instdir/LICENSE" "$PKG/licenses/LibreOffice-LICENSE.txt"
cp "$SRC/instdir/NOTICE" "$PKG/licenses/LibreOffice-NOTICE.txt"
cp "$REPO/NOTICE.md" "$PKG/licenses/BUILD-NOTICE.md"
cp "$UNSTRIPPED" "$OUT/$NAME-symbols/"

# Google Play requires 16 KB page alignment for 64-bit native code (Android 15+ devices).
if [ "$NEEDS_16K" -eq 1 ]; then
  echo "16 KB alignment:"
  BAD=0
  for so in "$PKG/jniLibs/$ANDROID_ABI/"*.so; do
    MIN=$("$READELF" -lW "$so" | awk '$1 == "LOAD" { print $NF }' | while read -r a; do echo $(( a )); done | sort -n | head -n 1)
    MIN=${MIN:-0}
    if [ "$MIN" -lt 16384 ]; then
      printf '  FAIL %-28s min LOAD align %d\n' "$(basename "$so")" "$MIN"
      BAD=1
    else
      printf '  ok   %-28s min LOAD align %d\n' "$(basename "$so")" "$MIN"
    fi
  done
  [ "$BAD" -eq 0 ] || { echo "error: a library is not 16 KB aligned" >&2; exit 1; }
fi

{
  echo "LibreOffice for Android, built for PSX Office"
  echo
  echo "LibreOffice version : $LO_VERSION"
  echo "source tarball      : $LO_TARBALL_URL"
  echo "source sha256       : $LO_TARBALL_SHA256"
  echo "signed by           : $LO_SIGNING_KEY_FPR (LibreOffice Build Team)"
  echo "build repository    : ${GITHUB_SERVER_URL:-local}/${GITHUB_REPOSITORY:-}"
  echo "build commit        : ${GITHUB_SHA:-$(git -C "$REPO" rev-parse HEAD)}"
  echo "build run           : ${GITHUB_RUN_ID:-local}"
  echo "built at (UTC)      : $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "Android NDK         : $ANDROID_NDK_VERSION"
  echo "ABI                 : $ANDROID_ABI (distro $LO_DISTRO)"
  echo "application id      : $ANDROID_PACKAGE_NAME"
  echo
  echo "autogen.input:"
  sed 's/^/  /' "$SRC/autogen.input"
  echo
  echo "patches (sha256):"
  (cd "$REPO/patches" && sha256sum ./*.patch | sed 's/^/  /')
  echo
  echo "external source tarballs used (sha256):"
  (cd "$WORK/tarballs" && find . -maxdepth 1 -type f ! -name '*.part' -printf '%f\n' | sort | xargs -r sha256sum | sed 's/^/  /')
  echo
  echo "native libraries (sha256):"
  (cd "$PKG/jniLibs/$ANDROID_ABI" && sha256sum ./*.so | sed 's/^/  /')
} > "$PKG/BUILDINFO.txt"
cp "$PKG/BUILDINFO.txt" "$OUT/BUILDINFO.txt"

tar -C "$OUT" -cf - "$NAME" | zstd -q -19 -T0 -o "$OUT/$NAME.tar.zst"
tar -C "$OUT" -cf - "$NAME-symbols" | zstd -q -19 -T0 -o "$OUT/$NAME-symbols.tar.zst"
"$REPO/scripts/app-zip.sh" "$PKG" "$OUT/$NAME-app.zip"
(cd "$OUT" && sha256sum "$NAME.tar.zst" "$NAME-symbols.tar.zst" "$NAME-app.zip" > SHA256SUMS)

du -sh "$PKG/jniLibs" "$PKG/assets" "$OUT/$NAME.tar.zst" "$OUT/$NAME-app.zip"
echo "package: $OUT/$NAME.tar.zst"
