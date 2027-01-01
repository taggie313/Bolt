#!/bin/bash
# Build a universal macOS package. Signing and notarization are opt-in.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${NOTARY_PROFILE:-}${ASC_KEY_PATH:-}" && -z "${SIGNING_IDENTITY:-}" ]]; then
    echo "Set SIGNING_IDENTITY before notarizing." >&2
    exit 1
fi
./Scripts/bundle.sh
swift build -c release --product boltctl --arch arm64 --arch x86_64
bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Bolt.app/Contents/Info.plist)
beta=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/Bolt.app/Contents/Info.plist)
name="Bolt-$version-beta.$beta"
mkdir -p build/dist
stage=$(mktemp -d build/stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
target=build/Bolt.app
if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
    codesign --force --timestamp --options runtime --sign "$SIGNING_IDENTITY" "$target"
else
    codesign --force --sign - "$target"
fi
codesign --verify --strict --all-architectures "$target"
archs=$(lipo -archs "$bin/boltctl")
for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || { echo "Missing $arch" >&2; exit 1; }
done
"$bin/boltctl" --help >/dev/null
archive="$stage/$name.zip"
package_app() {
    ditto -c -k --norsrc --noextattr --keepParent "$target" "$archive"
}
package_app
if [[ -n "${NOTARY_PROFILE:-}${ASC_KEY_PATH:-}" ]]; then
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        credentials=(--keychain-profile "$NOTARY_PROFILE")
    else
        credentials=(--key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
    fi
    xcrun notarytool submit "$archive" "${credentials[@]}" --wait
    xcrun stapler staple "$target"
    rm "$archive"
    package_app
else
    echo "Local test build only. This package has not been notarized."
fi
unzip -q "$archive" -d "$stage/check"
codesign --verify --deep --strict --all-architectures "$stage/check/Bolt.app"
if [[ -n "${NOTARY_PROFILE:-}${ASC_KEY_PATH:-}" ]]; then
    xcrun stapler validate "$stage/check/Bolt.app"
    spctl -a -t execute -vv "$stage/check/Bolt.app"
fi
mv "$archive" build/dist/
cd build/dist
shasum -a 256 "$name.zip" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
