# Source code notice

PSX Office for Android includes a build of **LibreOffice**, made by this repository.

LibreOffice is free software from The Document Foundation and its contributors. Most of it is
licensed under the **Mozilla Public License, v. 2.0** (MPL-2.0); some files are under other
licences listed in LibreOffice's own `LICENSE` and `NOTICE` files, which ship with the app.

The Source Code Form of the LibreOffice build in the app is available here:

- the exact upstream release, with its signature, in this repository's
  [Releases](../../releases) (`libreoffice-<version>.tar.xz` and `.asc`), as also published at
  <https://download.documentfoundation.org/libreoffice/src/>;
- every change we make to it, in [`patches/`](patches/);
- the configuration and scripts that turn it into the shipped library, in
  [`config/`](config/), [`scripts/`](scripts/) and
  [`.github/workflows/build.yml`](.github/workflows/build.yml);
- the third-party source tarballs the build used, in each release
  (`libreoffice-<version>-external-sources.tar`).

Each release's `BUILDINFO.txt` lists the checksums tying a shipped library to these sources.

This build is not made or endorsed by The Document Foundation. "LibreOffice" is a trademark of
The Document Foundation, used here only to identify the software.
