#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to an Android NDK installation}"

DROPBEAR_COMMIT="c83774d6d8271172def0d430af521b4605133e0d" # upstream DROPBEAR_2026.95
API="${ANDROID_API_LEVEL:-24}"
TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
CC="$TOOLCHAIN/aarch64-linux-android${API}-clang"

for tool in "$CC" "$TOOLCHAIN/llvm-ar" "$TOOLCHAIN/llvm-ranlib" "$TOOLCHAIN/llvm-strip"; do
  [[ -x "$tool" ]] || { echo "Missing NDK tool: $tool" >&2; exit 1; }
done

WORK="${TMPDIR:-/tmp}/tsra-dropbear-build"
rm -rf "$WORK"
mkdir -p "$WORK"
git init -q "$WORK/src"
git -C "$WORK/src" remote add origin https://github.com/mkj/dropbear.git
git -C "$WORK/src" fetch --depth 1 origin refs/tags/DROPBEAR_2026.95:refs/tags/DROPBEAR_2026.95
git -C "$WORK/src" checkout -q tags/DROPBEAR_2026.95
ACTUAL="$(git -C "$WORK/src" rev-parse HEAD)"
[[ "$ACTUAL" == "$DROPBEAR_COMMIT" ]] || { echo "Dropbear source commit mismatch" >&2; exit 1; }

# Android's /data is commonly group-writable (0771), which upstream Dropbear
# rejects while walking every parent of authorized_keys. The actual trust
# boundary for KernelSU modules is /data/adb (root:root, 0700). Patch Dropbear
# to verify every path component through /data/adb, then stop checking the
# shared /data parent while continuing to validate the SSH directory and file.
git -C "$WORK/src" apply "$ROOT/patches/dropbear-android-data-adb-authorized-keys.patch"
git -C "$WORK/src" diff --check

cd "$WORK/src"
export CC
export AR="$TOOLCHAIN/llvm-ar"
export RANLIB="$TOOLCHAIN/llvm-ranlib"
export STRIP="$TOOLCHAIN/llvm-strip"
export CFLAGS="-O2 -fPIE"
export LDFLAGS="-pie -Wl,-z,relro,-z,now"

# Runtime -s disables password authentication for this daemon instance, but
# Dropbear also needs password authentication compiled out on Android because
# the NDK target does not provide crypt(). localoptions.h is included by
# src/options.h and overrides the upstream defaults at compile time.
cat > localoptions.h <<'EOF'
#define DROPBEAR_SVR_PASSWORD_AUTH 0
#define DROPBEAR_SVR_PAM_AUTH 0
#define DROPBEAR_SVR_PUBKEY_AUTH 1
EOF

./configure --host=aarch64-linux-android --disable-zlib
make clean >/dev/null 2>&1 || true
make -j2 PROGRAMS="dropbear dropbearkey"

OUT="$ROOT/bin/arm64-v8a"
mkdir -p "$OUT"
cp dropbear dropbearkey "$OUT/"
# Preserve notices for the bundled crypto libraries from the exact source tree.
cp libtomcrypt/LICENSE "$ROOT/LICENSE.libtomcrypt"
cp libtommath/LICENSE "$ROOT/LICENSE.libtommath"
"$STRIP" "$OUT/dropbear" "$OUT/dropbearkey"
chmod 755 "$OUT/dropbear" "$OUT/dropbearkey"

file "$OUT/dropbear" "$OUT/dropbearkey"
readelf -h "$OUT/dropbear" | grep -E 'Class:|Machine:'
"$OUT/dropbear" -V 2>&1 | head -n 2 || true
printf 'Built Dropbear commit %s for Android API %s\n' "$ACTUAL" "$API"
