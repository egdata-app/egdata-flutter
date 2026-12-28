#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:?Usage: build-dmg.sh <version>}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DIST="$ROOT/dist"
STAGE_DIR="$DIST/dmg-stage"
APP_DIR="$STAGE_DIR/egdata.app.app"

rm -rf "$STAGE_DIR"
mkdir -p "$DIST" "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

# Update Cargo.toml version so APP_VERSION matches the release tag
python3 - "$ROOT/Cargo.toml" "$VERSION" <<'PY'
import re, sys
path, ver = sys.argv[1], sys.argv[2]
with open(path, 'r', encoding='utf-8') as f:
    text = f.read()
text = re.sub(r'^version\s*=\s*"[^"]+"', f'version = "{ver}"', text, count=1, flags=re.M)
with open(path, 'w', encoding='utf-8') as f:
    f.write(text)
PY

# Build universal binary (Apple Silicon + Intel)
cargo build --release --manifest-path "$ROOT/Cargo.toml" --target aarch64-apple-darwin
cargo build --release --manifest-path "$ROOT/Cargo.toml" --target x86_64-apple-darwin

lipo -create \
  "$ROOT/target/aarch64-apple-darwin/release/egdata_desktop" \
  "$ROOT/target/x86_64-apple-darwin/release/egdata_desktop" \
  -output "$APP_DIR/Contents/MacOS/egdata_flutter"
chmod +x "$APP_DIR/Contents/MacOS/egdata_flutter"

# Stamp version into Info.plist
python3 - "$SCRIPT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist" "$VERSION" <<'PY'
import re, sys
src, dst, ver = sys.argv[1], sys.argv[2], sys.argv[3]
with open(src, 'r', encoding='utf-8') as f:
    text = f.read()
text = re.sub(r'(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+(</string>)', rf'\g<1>{ver}\g<2>', text)
text = re.sub(r'(<key>CFBundleVersion</key>\s*<string>)[^<]+(</string>)', rf'\g<1>{ver}\g<2>', text)
with open(dst, 'w', encoding='utf-8') as f:
    f.write(text)
PY

# Build macOS .icns from assets/icon.png
ICONSET="$DIST/icon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$ROOT/assets/icon.png" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  dbl=$((sz * 2))
  sips -z "$dbl" "$dbl" "$ROOT/assets/icon.png" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/icon.icns"
rm -rf "$ICONSET"
cp "$ROOT/assets/icon.png" "$APP_DIR/Contents/Resources/icon.png"

# Add /Applications symlink so Finder offers drag-to-replace
ln -s /Applications "$STAGE_DIR/Applications"

DMG_PATH="$DIST/egdata-app-${VERSION}-macos.dmg"
rm -f "$DMG_PATH"
hdiutil create -volname "egdata.app" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
shasum -a 256 "$DMG_PATH" | sed "s#  $DIST/#  #" > "${DMG_PATH}.sha256"
echo "Created $DMG_PATH"
