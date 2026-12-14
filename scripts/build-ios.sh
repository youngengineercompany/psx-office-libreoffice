#!/usr/bin/env bash
# Configures and builds LibreOffice for iOS devices (arm64) from the source unpacked by
# scripts/fetch-source.sh. Resumable like scripts/build.sh: run it again and ccache turns the
# work already done into cache hits.
#
# usage: scripts/build-ios.sh <work-root> [time-budget-seconds]
# needs: macOS with Xcode (iphoneos SDK), Homebrew autoconf automake libtool gperf (and NO pkg-config on PATH)
#        bison flex ccache coreutils gnupg, and GNU coreutils first on PATH (timeout, nproc).
# exit:  0 finished, 124 stopped at the time budget (run again to continue), other = failure.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config/versions.env
. "$REPO/config/versions.env"

WORK=${1:?usage: build-ios.sh <work-root> [time-budget-seconds]}
BUDGET=${2:-0}
SRC="$WORK/src/libreoffice-$LO_VERSION"
LOGS="$WORK/logs"
START=$(date +%s)

[ -f "$SRC/.psx-patched" ] || { echo "error: run scripts/fetch-source.sh first" >&2; exit 1; }
xcrun --sdk iphoneos --show-sdk-path >/dev/null || { echo "error: no iphoneos SDK (install Xcode)" >&2; exit 1; }
mkdir -p "$LOGS" "$WORK/tarballs"

# Same cache rules as Android (see build.sh). Xcode moves between runner images, so compare
# compilers by content.
export CCACHE_DIR="${CCACHE_DIR:-$WORK/ccache}"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-4G}"
export CCACHE_COMPILERCHECK=content
export CCACHE_BASEDIR="$WORK"
export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-pch_defines,time_macros,include_file_mtime,include_file_ctime}"
ccache --zero-stats >/dev/null

sed -e "s|@TARBALLS@|$WORK/tarballs|" \
    -e "s|@JOBS@|$(nproc)|" \
    "$REPO/config/autogen-ios.input.in" > "$SRC/autogen.input"

cd "$SRC"
if [ ! -f config_host.mk ]; then
  echo "configuring (log: $LOGS/autogen.log)"
  if ! ./autogen.sh > "$LOGS/autogen.log" 2>&1; then
    tail -n 80 "$LOGS/autogen.log"
    exit 1
  fi
  tail -n 30 "$LOGS/autogen.log"
fi

if ! grep -q '^export OS=iOS$' config_host.mk; then
  echo "error: $SRC is not configured for iOS; use a separate work root per platform" >&2
  exit 1
fi
# Refuse to continue if a GPL-only component was enabled.
if grep -E '^export ENABLE_POPPLER=TRUE' config_host.mk; then
  echo "error: poppler (GPL) is enabled" >&2
  exit 1
fi

echo "fetching external sources (log: $LOGS/fetch.log)"
if ! make fetch > "$LOGS/fetch.log" 2>&1; then
  tail -n 60 "$LOGS/fetch.log"
  exit 1
fi

TIMEOUT=()
if [ "$BUDGET" -gt 0 ]; then
  LEFT=$(( BUDGET - ($(date +%s) - START) ))
  if [ "$LEFT" -le 300 ]; then
    echo "time budget used up before make started"
    exit 124
  fi
  TIMEOUT=(timeout --signal=TERM --kill-after=300 "$LEFT")
  echo "building with a budget of $(( LEFT / 60 )) minutes (log: $LOGS/make.log)"
else
  echo "building (log: $LOGS/make.log)"
fi

tail -n 0 -F "$LOGS/make.log" 2>/dev/null | grep --line-buffered -E '^\[build (MOD|ALL|MAK)\]' &
TAIL_PID=$!
set +e
"${TIMEOUT[@]}" make build >> "$LOGS/make.log" 2>&1
RC=$?
kill "$TAIL_PID" 2>/dev/null
set -e

ccache --show-stats | tee "$LOGS/ccache-stats.txt" | head -n 20
case "$RC" in
  0)
    [ -f workdir/CustomTarget/ios/native-code.h ] && [ -f workdir/CustomTarget/ios/ios-all-static-libs.list ] || {
      echo "error: make finished but the iOS setup target (native-code.h, static library list) is missing" >&2
      exit 1
    }
    echo "build finished"; exit 0 ;;
  124|137) echo "stopped at the time budget; run again to continue"; exit 124 ;;
  *) echo "make failed ($RC); last lines:"; grep -n -E 'error:|Error [0-9]+|\*\*\*' "$LOGS/make.log" | tail -n 40; tail -n 40 "$LOGS/make.log"; exit "$RC" ;;
esac
