#!/bin/sh
set -e

DEST_DIR="/Applications"
CONFIGURATION="Release"
CLI_DIR="$HOME/.local/bin"
INSTALL_CLI=1
SKIP_CLI=0

while [ $# -gt 0 ]; do
    case "$1" in
        --user)     DEST_DIR="$HOME/Applications"; shift ;;
        --system)   CLI_DIR="/usr/local/bin"; shift ;;
        --debug)    CONFIGURATION="Debug"; shift ;;
        --release)  CONFIGURATION="Release"; shift ;;
        --no-cli)   SKIP_CLI=1; shift ;;
        *) echo "unknown arg: $1"; exit 1 ;;
    esac
done

SRC_APP="$(pwd)/build/Build/Products/$CONFIGURATION/Apollo.app"
DEST_APP="$DEST_DIR/Apollo.app"
DEST_CLI="$CLI_DIR/apollo"

echo "Installing $CONFIGURATION build:"
echo "  App   → $DEST_APP"
if [ "$SKIP_CLI" = "0" ]; then
    echo "  CLI   → $DEST_CLI"
fi
echo ""

if [ ! -d "$SRC_APP" ]; then
    echo "Apollo.app not found at $SRC_APP"
    echo "Build first: ./bundle-apollo.sh"
    exit 1
fi

if [ ! -d "$DEST_DIR" ]; then
    mkdir -p "$DEST_DIR"
fi

killall Apollo 2>/dev/null && echo "Stopped running Apollo" || true
sleep 1

echo "Installing Apollo.app…"
if [ -d "$DEST_APP" ]; then
    rm -rf "$DEST_APP"
fi
ditto "$SRC_APP" "$DEST_APP"

echo "Registering with Launch Services…"
/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister -f "$DEST_APP"
/System/Library/CoreServices/pbs -update

if [ "$SKIP_CLI" = "0" ] && [ "$INSTALL_CLI" = "1" ]; then
    APP_CLI="$DEST_APP/Contents/MacOS/ApolloCLI"
    if [ ! -f "$APP_CLI" ]; then
        echo "Warning: ApolloCLI not found inside the bundled .app"
        echo "  Rebuild: xcodebuild -scheme ApolloCLI -configuration $CONFIGURATION -derivedDataPath build -destination 'platform=macOS' build"
        echo "  Then re-run ./bundle-apollo.sh --$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')"
        echo "  (skipping CLI install)"
    else
        echo "Installing CLI wrapper…"
        if [ ! -d "$CLI_DIR" ]; then
            mkdir -p "$CLI_DIR" 2>/dev/null || sudo mkdir -p "$CLI_DIR"
        fi
        WRAPPER_CONTENT='#!/bin/sh
exec "'"$APP_CLI"'" "$@"
'
        if [ -w "$CLI_DIR" ]; then
            printf "%s" "$WRAPPER_CONTENT" > "$DEST_CLI"
            chmod +x "$DEST_CLI"
        else
            echo "  (using sudo for $CLI_DIR)"
            printf "%s" "$WRAPPER_CONTENT" | sudo tee "$DEST_CLI" >/dev/null
            sudo chmod +x "$DEST_CLI"
        fi
        echo "  CLI wrapper installed: $DEST_CLI"
        echo "  Targets:               $APP_CLI"
    fi
fi

echo ""
echo "✓ Installed: $DEST_APP"
if [ "$SKIP_CLI" = "0" ] && [ -f "$DEST_CLI" ]; then
    echo "✓ CLI:       $DEST_CLI"
fi
echo ""
echo "Next steps:"
echo "  1. Launch from Finder, Spotlight (type 'Apollo'), or Launchpad"
echo "  2. The menu bar icon appears, ready to narrate"
echo "  3. From terminal: apollo \"Hello, world.\""
echo "  4. apollo --help to see all CLI options"
