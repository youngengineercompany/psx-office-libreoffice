# LibreOffice for Android (arm64), as built for PSX Office

This repository builds the LibreOffice core that PSX Office uses to open Word, PowerPoint, RTF
and OpenDocument files on the phone, with no network access. It contains only build
configuration, scripts and patches. The LibreOffice source is the unmodified upstream release,
verified against its signature before every build.

See [NOTICE.md](NOTICE.md) for where to get the complete source code of any shipped build.

## What gets built

| Input | Value (pinned in [`config/versions.env`](config/versions.env)) |
|---|---|
| LibreOffice | 26.8.3.1 release tarball, SHA-256 and GPG signature checked (LibreOffice Build Team key `C2839ECA D9408FBE 9531C3E9 F434A1EF AFEEAEA3`, copy in [`config/`](config/)) |
| Configuration | upstream distro `LibreOfficeAndroidAarch64` plus [`config/autogen.input.in`](config/autogen.input.in); poppler (GPL) stays disabled and the build refuses to continue if it is enabled |
| Android NDK | 28.2.13676358 (native libraries are checked for 16 KB page alignment) |
| ABI | arm64-v8a |
| Patches | [`patches/`](patches/): one change, which skips the upstream viewer app's lint step |

Upstream's Android build links LibreOffice and its UNO components statically into one
`liblo-native-code.so`, then assembles the LibreOffice Viewer APK. The package step takes the
native libraries and runtime assets from that APK and adds the unmodified LibreOfficeKit Java
bindings (`android/Bootstrap/src`).

## Outputs

Each finished build publishes a GitHub release containing:

- `psx-lo-android-arm64-v8a-<version>.tar.zst`: `jniLibs/arm64-v8a/*.so`, `assets/`
  (including `assets/unpack/`, which the app copies to its data directory at first run),
  `java/` and `licenses/`
- `psx-lo-android-arm64-v8a-<version>-symbols.tar.zst`: the unstripped `liblo-native-code.so`,
  for native crash symbolication
- `BUILDINFO.txt` and `SHA256SUMS`: inputs, patches, external source tarballs and checksums of
  every shipped library
- the LibreOffice source tarball with its signature, the external source tarballs the build
  used, and the build scripts at the commit that ran

## Building

### On GitHub Actions

Run the **Build LibreOffice for Android (arm64)** workflow from the Actions tab. A full build
takes longer than one hosted job may run, so each run builds for about five and a half hours,
saves its ccache, and starts the next run. The run that finishes packages and publishes the
release. The first build needs two to four runs; builds after that reuse the cache.

### On your own machine (Linux x86_64)

Requirements: Ubuntu 24.04 or similar, about 16 GB of RAM, 60 GB of free disk, LibreOffice's
build dependencies (`apt-get build-dep libreoffice`), `ccache`, `zstd`, `gnupg`, JDK 17, and an
Android SDK with the NDK, platform and build-tools versions from `config/versions.env`.

```sh
export ANDROID_SDK_ROOT=/path/to/android-sdk
scripts/fetch-source.sh "$PWD/work"   # download, verify, unpack, patch
scripts/build.sh "$PWD/work"          # configure and build; run again to resume
scripts/package.sh "$PWD/work" "$PWD/out"
```

`scripts/build.sh` takes an optional time budget in seconds and exits with 124 when it stops at
it. Running it again continues the build.

## Licences

- LibreOffice: MPL-2.0, with some files under other licences listed in its `LICENSE` and
  `NOTICE`. Both files are part of every package.
- The scripts, configuration and patches in this repository: MPL-2.0 ([LICENSE](LICENSE)).

This build is not made or endorsed by The Document Foundation. "LibreOffice" is a trademark of
The Document Foundation, used here only to identify the software.
