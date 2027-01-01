#!/bin/bash
# Build a universal macOS package. Signing and notarization are opt-in.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${NOTARY_PROFILE:-}" && -z "${SIGNING_IDENTITY:-}" ]]; then
    echo "Set SIGNING_IDENTITY before notarizing." >&2
    exit 1
fi
./Scripts/bundle.sh
swift build -c release --product boltctl --arch arm64 --arch x86_64
bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Bolt.app/Contents/Info.plist)
name="Bolt-$version-beta.3-macOS-universal"
mkdir -p build/dist
stage=$(mktemp -d build/stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
folder="$stage/$name"
mkdir "$folder"
ditto build/Bolt.app "$folder/Bolt.app"
cp "$bin/boltctl" README.md CHANGELOG.md "$folder/"
if [[ -f LICENSE ]]; then cp LICENSE "$folder/"; fi
for target in "$folder/Bolt.app" "$folder/boltctl"; do
    if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
        codesign --force --timestamp --options runtime --sign "$SIGNING_IDENTITY" "$target"
    else
        codesign --force --sign - "$target"
    fi
    codesign --verify --strict --all-architectures "$target"
done
archs=$(lipo -archs "$folder/boltctl")
for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || { echo "Missing $arch" >&2; exit 1; }
done
"$folder/boltctl" --help >/dev/null
archive="$stage/$name.zip"
ditto -c -k --keepParent "$folder" "$archive"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$archive" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$folder/Bolt.app"
    xcrun stapler validate "$folder/Bolt.app"
    rm "$archive"
    ditto -c -k --keepParent "$folder" "$archive"
else
    echo "Local test build only. This package has not been notarized."
fi
mv "$archive" build/dist/
cd build/dist
shasum -a 256 "$name.zip" > "$name.zip.sha256"
shasum -a 256 -c "$name.zip.sha256"
