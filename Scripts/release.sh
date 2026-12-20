#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
version="$(cat Sources/WSB/VERSION)"
if [[ ! "$version" =~ ^[0-9]+\.([0-9]|[0-9]+[1-9])$ ]]; then
    echo "Invalid canonical WSB version: $version" >&2
    exit 1
fi

app="$PWD/.build/WSB.app"
destination="$PWD/.build/releases/v$version"
archive="WSB-v$version-macOS-universal.zip"
if [[ -e "$destination" ]]; then
    echo "Release artifacts already exist at $destination." >&2
    exit 1
fi

Scripts/check.sh "$@"
Scripts/build-app.sh "$@" -c release --arch arm64 --arch x86_64
lipo "$app/Contents/MacOS/WSBApp" -verify_arch arm64 x86_64
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
test "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" = "$version"
cli="$(swift build "$@" --show-bin-path)/wsb"
test "$("$cli" --version)" = "WSB v$version"

mkdir -p "$PWD/.build/releases"
staging="$(mktemp -d "$PWD/.build/releases/.wsb.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
ditto -c -k --keepParent "$app" "$staging/$archive"
if [[ -n "${WSB_NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$staging/$archive" --keychain-profile "$WSB_NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    rm "$staging/$archive"
    ditto -c -k --keepParent "$app" "$staging/$archive"
fi

ditto -x -k "$staging/$archive" "$staging/verify"
codesign --verify --strict "$staging/verify/WSB.app"
lipo "$staging/verify/WSB.app/Contents/MacOS/WSBApp" -verify_arch arm64 x86_64
rm -rf "$staging/verify"
(cd "$staging" && shasum -a 256 "$archive" > "$archive.sha256" && shasum -a 256 -c "$archive.sha256")
mv "$staging" "$destination"
echo "$destination/$archive"
