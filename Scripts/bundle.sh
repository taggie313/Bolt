#!/bin/bash
# Builds Bolt.app as a universal (arm64 + x86_64) native bundle — no Rosetta.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Bolt.app"
BETA=5
CONF="${1:-release}"

echo "==> Building ($CONF, universal)"
swift build -c "$CONF" --product BoltApp \
    --arch arm64 --arch x86_64 >/dev/null

BIN="$(swift build -c "$CONF" --product BoltApp --arch arm64 --arch x86_64 --show-bin-path)/BoltApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Bolt"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>Bolt</string>
    <key>CFBundleDisplayName</key>       <string>Bolt</string>
    <key>CFBundleIdentifier</key>        <string>net.elusive.bolt</string>
    <key>CFBundleExecutable</key>        <string>Bolt</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key>           <string>$BETA</string>
    <key>LSMinimumSystemVersion</key>    <string>13.0</string>
    <key>NSHighResolutionCapable</key>   <true/>
    <key>NSHumanReadableCopyright</key>  <string>Beta $BETA · Not affiliated with Godox.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"

echo "==> Built $APP"
lipo -info "$APP/Contents/MacOS/Bolt" | sed 's/^/    /'
archs=$(lipo -archs "$APP/Contents/MacOS/Bolt")
for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || { echo "Missing $arch" >&2; exit 1; }
done
codesign --verify --strict "$APP"
