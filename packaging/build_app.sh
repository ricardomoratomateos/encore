#!/bin/sh
# Builds dist/Encore.app and its disk image. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc.
set -eu
identity=${SIGN_IDENTITY:--}
cd "$(dirname "$0")/.."
app=dist/Encore.app
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Encore.iconset"
blood build encore.main --release --opt z --lto full -o "$app/Contents/MacOS/encore"
cp packaging/Info.plist "$app/Contents/Info.plist"

clang -fobjc-arc packaging/icon.m -framework AppKit -o "$work/icon"
"$work/icon" "$work/icon.png"
for size in 16 32 128 256; do
    double=$((size * 2))
    sips -z $size $size "$work/icon.png" --out "$work/Encore.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z $double $double "$work/icon.png" --out "$work/Encore.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$work/Encore.iconset" -o "$app/Contents/Resources/Encore.icns"

codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "built $app"

# The download: the app next to a link to Applications.
mkdir "$work/disk"
cp -R "$app" "$work/disk/"
ln -s /Applications "$work/disk/Applications"
rm -f dist/Encore.dmg
hdiutil create -quiet -volname Encore -srcfolder "$work/disk" -fs APFS -format ULMO dist/Encore.dmg
echo "built dist/Encore.dmg"
