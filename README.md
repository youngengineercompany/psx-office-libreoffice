# LibreOffice for Android, as built for PSX Office

This repository builds the LibreOffice core that PSX Office uses to open Word, PowerPoint, RTF
and OpenDocument files on the phone, with no network access. It contains only build
configuration, scripts and patches. The LibreOffice source is the unmodified upstream release,
verified against its signature before every build.

See [NOTICE.md](NOTICE.md) for where to get the complete source code of any shipped build.

## What gets built

| Input | Value (pinned in [`config/versions.env`](config/versions.env)) |
|---|---|
| LibreOffice | 26.8.3.1 release tarball, SHA-256 and GPG signature checked (LibreOffice Build Team key `C2839ECA D9408FBE 9531C3E9 F434A1EF AFEEAEA3`, copy in [`config/`](config/)) |
| Configuration | upstream distro `LibreOfficeAndroidAarch64` (arm64-v8a) or `LibreOfficeAndroid` (armeabi-v7a), plus [`config/autogen.input.in`](config/autogen.input.in); poppler (GPL) stays disabled and the build refuses to continue if it is enabled |
| Android NDK | 28.2.13676358 (64-bit libraries are checked for 16 KB page alignment) |
| ABIs | arm64-v8a and armeabi-v7a, built separately |
| Patches | [`patches/`](patches/): `0001` skips the upstream viewer app's lint step; `0002` leaves Calc out of the library (PSX Office has its own spreadsheet viewer) |
| Left out to save size | Calc, the BeanShell and JavaScript script engines (macros are never run), the CoinMP solver |

Upstream's Android build links LibreOffice and its UNO components statically into one
`liblo-native-code.so`, then assembles the LibreOffice Viewer APK. The package step takes the
native libraries and runtime assets from that APK and adds the unmodified LibreOfficeKit Java
bindings (`android/Bootstrap/src`).

## Outputs

Each ABI gets its own release. It contains:

- `psx-lo-android-<abi>-<version>.tar.zst`: `jniLibs/<abi>/*.so`, `assets/`
  (including `assets/unpack/`, which the app copies to its data directory at first run),
  `java/` and `licenses/`
- `psx-lo-android-<abi>-<version>-symbols.tar.zst`: the unstripped `liblo-native-code.so`,
  for native crash symbolication
- `BUILDINFO.txt` and `SHA256SUMS`: inputs, patches, external source tarballs and checksums of
  every shipped library
- the LibreOffice source tarball with its signature, the external source tarballs the build
  used, and the build scripts at the commit that ran

## Building

### On GitHub Actions

Run the **Build LibreOffice for Android** workflow from the Actions tab and pick the ABI. A full build
takes longer than one hosted job may run, so each run builds for about five and a half hours,
saves its ccache, and starts the next run. The run that finishes packages and publishes the
release. The first build needs two to four runs; builds after that reuse the cache. Each ABI
is its own chain with its own cache, so both can build at the same time.

### On your own machine (Linux x86_64)

Requirements: Ubuntu 24.04 or similar, about 16 GB of RAM, 60 GB of free disk, LibreOffice's
build dependencies (`apt-get build-dep libreoffice`), `ccache`, `zstd`, `gnupg`, JDK 17, and an
Android SDK with the NDK, platform and build-tools versions from `config/versions.env`.

```sh
export ANDROID_SDK_ROOT=/path/to/android-sdk
export ANDROID_ABI=arm64-v8a                      # or armeabi-v7a
scripts/fetch-source.sh "$PWD/work-$ANDROID_ABI"  # download, verify, unpack, patch
scripts/build.sh "$PWD/work-$ANDROID_ABI"         # configure and build; run again to resume
scripts/package.sh "$PWD/work-$ANDROID_ABI" "$PWD/out"
```

`scripts/build.sh` takes an optional time budget in seconds and exits with 124 when it stops at
it. Running it again continues the build. LibreOffice builds inside its source tree, so use
one work directory per ABI.

## Licences

- LibreOffice: MPL-2.0, with some files under other licences listed in its `LICENSE` and
  `NOTICE`. Both files are part of every package.
- The scripts, configuration and patches in this repository: MPL-2.0 ([LICENSE](LICENSE)).

This build is not made or endorsed by The Document Foundation. "LibreOffice" is a trademark of
The Document Foundation, used here only to identify the software.

## iOS

`.github/workflows/build-ios.yml` builds the same LibreOffice release for iOS devices (arm64,
`--with-distro=LibreOfficeiOS`) on GitHub's macOS runners, chained across runs with a
compiler cache like the Android build. `patches/0003-ios-leave-out-calc.patch` leaves Calc
out, as on Android. `scripts/package-ios.sh` publishes:

- `PsxLibreOffice-<version>-ios-arm64.xcframework.zip`: one static library with every
  LibreOffice library and the component table, plus the LibreOfficeKit headers. The entry
  point is `libreofficekit_hook_2(install_path, user_profile_url)`.
- `psx-lo-ios-resources-<version>.zip`: the files LibreOffice reads at run time.

Each release also carries the exact LibreOffice source tarball, its signature, every external
source tarball and these build scripts (MPL-2.0 source offer).
