#!/bin/bash
# Signs a local Release build and installs it, replacing the whole app.
# macOS ties permissions to the signature. `make release` is ad hoc signed, so
# its signature changes with every build and each update would lose them.
set -euo pipefail

if [[ $# != 1 || ! -d "$1/Contents" ]]; then
    echo "Usage: [SIGN_IDENTITY=...] [INSTALL_DIR=...] bash scripts/install-local.sh BetterShot.app" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$(cd "$1" && pwd)"
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    FOUND="$(security find-identity -v -p codesigning | grep '"Apple Development: ' || true)"
    if [[ -z "$FOUND" ]]; then
        echo "No Apple Development certificate in the keychain. Add one in Xcode > Settings > Accounts," >&2
        echo "or set SIGN_IDENTITY to another certificate. Nothing was installed." >&2
        exit 1
    fi
    if [[ "$(wc -l <<< "$FOUND")" -gt 1 ]]; then
        echo "Several Apple Development certificates found. Set SIGN_IDENTITY to the one to keep using:" >&2
        echo "$FOUND" >&2
        exit 1
    fi
    IDENTITY="$(awk '{print $2}' <<< "$FOUND")"
fi

INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
mkdir -p "$INSTALL_DIR"
INSTALL_DIR="$(cd "$INSTALL_DIR" && pwd -P)"
APP="$INSTALL_DIR/BetterShot.app"
# Stage beside the destination so the swap is a rename.
WORK_DIR="$(mktemp -d "$INSTALL_DIR/.bettershot-install.XXXXXX")"
cleanup() {
    # Put the previous app back if the swap stopped halfway.
    if [[ -d "$WORK_DIR/previous.app" && ! -d "$APP" ]]; then mv "$WORK_DIR/previous.app" "$APP"; fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

requirement() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/^\(# \)\{0,1\}designated => //p'; }
# shellcheck disable=SC2009 # pgrep can't match the full path literally
is_running() { ps -axo comm= | grep -Fx "$APP/Contents/MacOS/BetterShot" >/dev/null; }

ditto --noextattr "$SOURCE" "$WORK_DIR/BetterShot.app"
codesign --force --options runtime --entitlements "$SCRIPT_DIR/../Resources/BetterShot.entitlements" \
    --sign "$IDENTITY" "$WORK_DIR/BetterShot.app"
codesign --verify --strict "$WORK_DIR/BetterShot.app"
NEW_REQUIREMENT="$(requirement "$WORK_DIR/BetterShot.app")"
if [[ -z "$NEW_REQUIREMENT" || "$NEW_REQUIREMENT" == *cdhash* ]]; then
    echo "The signature would change with the next build. Use a certificate, not ad hoc signing." >&2
    exit 1
fi
OLD_REQUIREMENT=""
if [[ -d "$APP" ]]; then OLD_REQUIREMENT="$(requirement "$APP" || true)"; fi

WAS_RUNNING=no
if is_running; then
    WAS_RUNNING=yes
    echo "Quitting BetterShot..."
    osascript -e 'on run argv' -e 'tell application (item 1 of argv) to quit' -e 'end run' "$APP" >/dev/null 2>&1 || true
    for _ in {1..40}; do is_running || break; sleep 0.5; done
    if is_running; then
        echo "BetterShot is still open. Finish or save your work, quit it, then try again. Nothing was installed." >&2
        exit 1
    fi
fi

if [[ -d "$APP" ]]; then mv "$APP" "$WORK_DIR/previous.app"; fi
mv "$WORK_DIR/BetterShot.app" "$APP"
echo "Installed $APP"
if [[ -n "$OLD_REQUIREMENT" && "$OLD_REQUIREMENT" != "$NEW_REQUIREMENT" ]]; then
    echo "The previous copy was signed differently, so macOS may ask for permissions again."
fi
if [[ "$WAS_RUNNING" == yes ]]; then open "$APP"; fi
