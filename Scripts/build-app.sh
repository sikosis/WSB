#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-cache}"
swift build "$@" --product WSBApp
bin="$(swift build "$@" --show-bin-path)/WSBApp"
version="$(cat Sources/WSB/VERSION)"

app="$PWD/.build/WSB.app"
staging="$(mktemp -d "$PWD/.build/wsb-app.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/WSB.app/Contents/"{MacOS,Resources}
iconset="$staging/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/AppIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" Assets/AppIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns --output "$staging/WSB.app/Contents/Resources/AppIcon.icns" "$iconset"
install -m 755 "$bin" "$staging/WSB.app/Contents/MacOS/WSBApp"
install -m 644 LICENSE "$staging/WSB.app/Contents/Resources/LICENSE"
cat > "$staging/WSB.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>WSBApp</string>
    <key>CFBundleIdentifier</key><string>org.slavesmith.wsb</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundleName</key><string>WSB</string>
    <key>CFBundleDisplayName</key><string>WHDLoad Slave Builder</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plist="$staging/WSB.app/Contents/Info.plist"
plutil -insert CFBundleShortVersionString -string "$version" "$plist"
plutil -insert CFBundleVersion -string "$version" "$plist"
identity="${WSB_SIGN_IDENTITY:--}"
if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$staging/WSB.app"
else
    codesign --force --options runtime --timestamp --sign "$identity" "$staging/WSB.app"
fi
codesign --verify --strict "$staging/WSB.app"
rm -rf "$app"
mv "$staging/WSB.app" "$app"
echo "$app"
