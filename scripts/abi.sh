# Sourced by the build scripts. Maps ANDROID_ABI to LibreOffice's upstream Android distro and
# says whether Google Play's 16 KB page-size rule applies to it (64-bit ABIs only).
: "${ANDROID_ABI:?set ANDROID_ABI to arm64-v8a or armeabi-v7a}"
case "$ANDROID_ABI" in
  arm64-v8a)   LO_DISTRO=LibreOfficeAndroidAarch64; NEEDS_16K=1 ;;
  armeabi-v7a) LO_DISTRO=LibreOfficeAndroid;        NEEDS_16K=0 ;;
  *) echo "error: unsupported ANDROID_ABI '$ANDROID_ABI' (arm64-v8a or armeabi-v7a)" >&2; exit 1 ;;
esac
