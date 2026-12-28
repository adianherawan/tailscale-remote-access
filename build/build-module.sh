#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT/dist"
VERSION="$(sed -n 's/^version=//p' "$ROOT/module.prop" | head -n 1 | sed 's/^v//')"
ZIP_NAME="tailscale-remote-access-v${VERSION}.zip"

for binary in "$ROOT/bin/arm64-v8a/dropbear" "$ROOT/bin/arm64-v8a/dropbearkey"; do
  [[ -x "$binary" ]] || { echo "Missing executable $binary. Run build/compile-dropbear-android.sh first." >&2; exit 1; }
done
mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR/$ZIP_NAME"
cd "$ROOT"
zip -X -r "$OUT_DIR/$ZIP_NAME" \
  module.prop service.sh control.sh action.sh customize.sh uninstall.sh \
  scripts bin webroot LICENSE LICENSE.dropbear LICENSE.libtomcrypt LICENSE.libtommath CHANGELOG.md update.json skip_mount \
  >/dev/null
unzip -t "$OUT_DIR/$ZIP_NAME"
sha256sum "$OUT_DIR/$ZIP_NAME"
echo "Module ZIP: $OUT_DIR/$ZIP_NAME"
