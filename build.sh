#!/bin/zsh
# Builds "Dock Ordner.app" with the Swift compiler only – no Xcode project needed.
#
#   ./build.sh               build, install to /Applications (or ~/Applications) and launch
#   ./build.sh --no-install  only build into build/
#   ./build.sh --zip         build and create build/DockOrdner.zip (for releases)
set -e
cd "$(dirname "$0")"

APP="build/Dock Ordner.app"
ARCHS=(${=ARCHS:-$(uname -m)})   # e.g. ARCHS="arm64 x86_64" ./build.sh --zip for a universal build

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BINS=()
for arch in $ARCHS; do
  echo "Compiling for $arch …"
  swiftc -O -swift-version 5 \
    -target "$arch-apple-macos14.0" \
    -o "build/DockOrdner-$arch" \
    Sources/*.swift
  BINS+="build/DockOrdner-$arch"
done
lipo -create $BINS -output "$APP/Contents/MacOS/DockOrdner"
rm -f $BINS

cp Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
"$APP/Contents/MacOS/DockOrdner" --make-app-icon "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Built: $APP"

if [[ "$1" == "--zip" ]]; then
  rm -f build/DockOrdner.zip
  ditto -c -k --keepParent "$APP" build/DockOrdner.zip
  echo "Zipped: build/DockOrdner.zip"
  exit 0
fi
[[ "$1" == "--no-install" ]] && exit 0

DEST="/Applications"
[[ -w "$DEST" ]] || DEST="$HOME/Applications"
mkdir -p "$DEST"
pkill -f "/Dock Ordner.app/Contents/MacOS/DockOrdner" 2>/dev/null || true
sleep 0.5
rm -rf "$DEST/Dock Ordner.app"
cp -R "$APP" "$DEST/"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/Dock Ordner.app" >/dev/null 2>&1 || true
echo "Installed: $DEST/Dock Ordner.app"
open "$DEST/Dock Ordner.app"
