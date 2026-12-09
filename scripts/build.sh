#!/usr/bin/env bash
# Configures and builds LibreOffice for one Android ABI from the source unpacked by
# scripts/fetch-source.sh. The build is resumable: run it again and ccache turns the work
# already done into cache hits.
#
# usage: ANDROID_ABI=<abi> scripts/build.sh <work-root> [time-budget-seconds]
#        Use one work root per ABI: LibreOffice builds in its source tree.
# needs: ANDROID_SDK_ROOT with ndk;$ANDROID_NDK_VERSION, platforms;$ANDROID_PLATFORM and
#        build-tools;$ANDROID_BUILD_TOOLS installed; JDK 17 on PATH; ccache.
# exit:  0 finished, 124 stopped at the time budget (run again to continue), other = failure.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../config/versions.env
. "$REPO/config/versions.env"
# shellcheck source=abi.sh
. "$REPO/scripts/abi.sh"

WORK=${1:?usage: build.sh <work-root> [time-budget-seconds]}
BUDGET=${2:-0}
SRC="$WORK/src/libreoffice-$LO_VERSION"
LOGS="$WORK/logs"
: "${ANDROID_SDK_ROOT:?ANDROID_SDK_ROOT must point at the Android SDK}"
NDK="$ANDROID_SDK_ROOT/ndk/$ANDROID_NDK_VERSION"
START=$(date +%s)

[ -f "$SRC/.psx-patched" ] || { echo "error: run scripts/fetch-source.sh first" >&2; exit 1; }
[ -f "$NDK/source.properties" ] || { echo "error: NDK $ANDROID_NDK_VERSION not installed at $NDK" >&2; exit 1; }
mkdir -p "$LOGS" "$WORK/tarballs"

# LibreOffice's configure turns ccache off when its size limit is under 1 GB (and only warns
# under 5 GB). 4 GB per ABI keeps two ABIs and the sources inside GitHub's 10 GB cache limit.
# The NDK is reinstalled on every CI run, so compare compilers by content, not modification time.
export CCACHE_DIR="${CCACHE_DIR:-$WORK/ccache}"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-4G}"
export CCACHE_COMPILERCHECK=content
export CCACHE_BASEDIR="$WORK"
ccache --zero-stats >/dev/null

sed -e "s|@DISTRO@|$LO_DISTRO|" \
    -e "s|@ANDROID_SDK@|$ANDROID_SDK_ROOT|" \
    -e "s|@ANDROID_NDK@|$NDK|" \
    -e "s|@ANDROID_PACKAGE_NAME@|$ANDROID_PACKAGE_NAME|" \
    -e "s|@TARBALLS@|$WORK/tarballs|" \
    -e "s|@JOBS@|$(nproc)|" \
    "$REPO/config/autogen.input.in" > "$SRC/autogen.input"

cd "$SRC"
if [ ! -f config_host.mk ]; then
  echo "configuring (log: $LOGS/autogen.log)"
  if ! ./autogen.sh > "$LOGS/autogen.log" 2>&1; then
    tail -n 60 "$LOGS/autogen.log"
    exit 1
  fi
  tail -n 30 "$LOGS/autogen.log"
fi

if ! grep -q "^export ANDROID_APP_ABI=$ANDROID_ABI\$" config_host.mk; then
  echo "error: $SRC is configured for another ABI; use a separate work root per ABI" >&2
  exit 1
fi

# Refuse to continue if a GPL-only component was enabled.
if grep -E '^export ENABLE_POPPLER=TRUE' config_host.mk; then
  echo "error: poppler (GPL) is enabled" >&2
  exit 1
fi

# The Android Makefile only runs Gradle (and so only makes the APK we package)
# when Java is enabled. --disable-scripting, for one, turns Java off.
if ! grep -qE '^export ENABLE_JAVA=TRUE' config_host.mk; then
  echo "error: Java is disabled, so no APK would be built (check autogen.input)" >&2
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

# Progress for the CI log: one line per finished module, not one per compiled file.
tail -n 0 -F "$LOGS/make.log" 2>/dev/null | grep --line-buffered -E '^\[build (MOD|ALL|MAK)\]' &
TAIL_PID=$!
# The last step (the upstream Gradle build) downloads build tools from Maven repositories,
# which sometimes refuse shared CI addresses (HTTP 429) or time out. make resumes where it
# stopped, so a failed download is retried a few times before the build counts as failed.
set +e
for TRY in 1 2 3 4; do
  MARK=$(wc -l < "$LOGS/make.log")
  if [ "${#TIMEOUT[@]}" -gt 0 ]; then
    LEFT=$(( BUDGET - ($(date +%s) - START) ))
    [ "$LEFT" -gt 120 ] || { RC=124; break; }
    TIMEOUT=(timeout --signal=TERM --kill-after=300 "$LEFT")
  fi
  "${TIMEOUT[@]}" make build >> "$LOGS/make.log" 2>&1
  RC=$?
  [ "$RC" -eq 0 ] || [ "$RC" -eq 124 ] || [ "$RC" -eq 137 ] && break
  if tail -n +"$((MARK + 1))" "$LOGS/make.log" | grep -q -E 'status code (429|5[0-9][0-9])|Could not (GET|HEAD|resolve)|Connection (reset|refused|timed out)|Read timed out'; then
    echo "network error during the build (try $TRY); retrying in $(( TRY * 90 )) s"
    sleep $(( TRY * 90 ))
    continue
  fi
  break
done
kill "$TAIL_PID" 2>/dev/null
set -e

ccache --show-stats
case "$RC" in
  0)   if ! compgen -G "android/source/build/outputs/apk/*/release/*-release-unsigned.apk" > /dev/null; then
         tail -n 60 "$LOGS/make.log"; echo "error: make finished but no release APK was produced" >&2; exit 1
       fi
       echo "build finished" ;;
  124|137) echo "build stopped at the time budget; run again to continue"; exit 124 ;;
  *)   tail -n 120 "$LOGS/make.log"; echo "build failed (exit $RC)"; exit "$RC" ;;
esac
