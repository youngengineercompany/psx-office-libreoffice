#!/usr/bin/env bash
# Downloads the pinned LibreOffice source release, verifies its SHA-256 and the LibreOffice
# Build Team signature, unpacks it and applies every patch in patches/ (in name order).
#
# usage: scripts/fetch-source.sh <work-root>
# result: <work-root>/src/libreoffice-<LO_VERSION>, ready for scripts/build.sh
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config/versions.env
. "$REPO/config/versions.env"

WORK=${1:?usage: fetch-source.sh <work-root>}
DL="$WORK/dl"
SRC_PARENT="$WORK/src"
SRC="$SRC_PARENT/libreoffice-$LO_VERSION"
mkdir -p "$DL" "$SRC_PARENT"

if [ ! -f "$DL/$LO_TARBALL" ]; then
  curl -fL --retry 5 --retry-all-errors -o "$DL/$LO_TARBALL.part" "$LO_TARBALL_URL"
  mv "$DL/$LO_TARBALL.part" "$DL/$LO_TARBALL"
fi
curl -fL --retry 5 --retry-all-errors -o "$DL/$LO_TARBALL.asc" "$LO_TARBALL_URL.asc"

echo "$LO_TARBALL_SHA256  $DL/$LO_TARBALL" | sha256sum -c -

GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
gpg --batch --quiet --import "$REPO/config/libreoffice-build-team.asc"
if ! gpg --batch --with-colons --fingerprint | grep -q "^fpr:::::::::$LO_SIGNING_KEY_FPR:"; then
  echo "error: config/libreoffice-build-team.asc is not key $LO_SIGNING_KEY_FPR" >&2
  exit 1
fi
STATUS=$(gpg --batch --status-fd 1 --verify "$DL/$LO_TARBALL.asc" "$DL/$LO_TARBALL" 2>/dev/null || true)
if ! echo "$STATUS" | awk -v fpr="$LO_SIGNING_KEY_FPR" '$2 == "VALIDSIG" && $NF == fpr { ok = 1 } END { exit !ok }'; then
  echo "error: $LO_TARBALL is not signed by $LO_SIGNING_KEY_FPR" >&2
  echo "$STATUS" >&2
  exit 1
fi
echo "signature OK: $LO_TARBALL signed by $LO_SIGNING_KEY_FPR"

if [ ! -f "$SRC/.psx-patched" ]; then
  rm -rf "$SRC"
  tar -C "$SRC_PARENT" -xf "$DL/$LO_TARBALL"
  for p in "$REPO"/patches/*.patch; do
    echo "applying $(basename "$p")"
    patch -p1 -d "$SRC" --forward --no-backup-if-mismatch < "$p"
  done
  touch "$SRC/.psx-patched"
fi
echo "source ready: $SRC"
