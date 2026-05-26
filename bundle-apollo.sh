#!/bin/sh
# Wraps the xcodebuild output into a signed Apollo.app so macOS Services work.
# Usage: ./bundle-apollo.sh [--release|--debug]   (default: --debug)

set -e

CONFIGURATION=Debug
[ "$1" = "--release" ] && CONFIGURATION=Release
[ "$1" = "--debug" ] && CONFIGURATION=Debug

SRC="$(pwd)/build/Build/Products/$CONFIGURATION"
APP="$SRC/Apollo.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
FRAMEWORKS="$CONTENTS/Frameworks"

if [ ! -f "$SRC/Apollo" ]; then
    echo "Apollo binary not found at $SRC/Apollo"
    echo "Build first: xcodebuild -scheme Apollo -configuration $CONFIGURATION \\"
    echo "  -derivedDataPath build -destination 'platform=macOS' build"
    exit 1
fi

echo "Bundling Apollo.app from $SRC…"

rm -rf "$APP"
mkdir -p "$MACOS" "$RESOURCES" "$FRAMEWORKS"

cp "$SRC/Apollo" "$MACOS/Apollo"

if [ -f "$SRC/ApolloCLI" ]; then
    cp "$SRC/ApolloCLI" "$MACOS/ApolloCLI"
fi

if [ -d "$SRC/mlx-swift_Cmlx.bundle" ]; then
    cp -R "$SRC/mlx-swift_Cmlx.bundle" "$RESOURCES/"
fi

for bundle in "$SRC"/*.bundle; do
    [ -d "$bundle" ] && cp -R "$bundle" "$RESOURCES/" 2>/dev/null || true
done

ICON_SRC="$(pwd)/Tools/Apollo.icns"
if [ ! -f "$ICON_SRC" ]; then
    echo "Generating app icon (one-time, ~3s)…"
    swift "$(pwd)/Tools/make-icon.swift" "$ICON_SRC"
fi
cp "$ICON_SRC" "$RESOURCES/Apollo.icns"

PLIST_SRC="$(pwd)/Info.plist"
if [ ! -f "$PLIST_SRC" ]; then
    echo "Info.plist not found at $PLIST_SRC"
    exit 1
fi
cp "$PLIST_SRC" "$CONTENTS/Info.plist"

codesign --force --deep --sign - "$APP" 2>&1 | grep -v "replacing existing" || true

echo "Built: $APP"
echo ""
echo "Next steps:"
echo "  1. Launch once so macOS sees it:  open '$APP'"
echo "  2. macOS will index its Services within a few seconds"
echo "  3. Select text in any app → right-click → Services → Speak with Apollo"
echo "  4. (Optional) Assign a shortcut in System Settings → Keyboard"
echo "     → Keyboard Shortcuts → Services → 'Speak with Apollo'"
