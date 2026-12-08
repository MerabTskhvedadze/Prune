#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="debug"
RESET_TCC=false

for arg in "$@"; do
    case "$arg" in
        --release) CONFIG="release" ;;
        --reset-tcc) RESET_TCC=true ;;
        *)
            echo "Usage: $0 [--release] [--reset-tcc]" >&2
            exit 1
            ;;
    esac
done

if [[ "$RESET_TCC" == "true" ]]; then
    echo "==> Resetting Accessibility TCC entry for com.prune.app..."
    tccutil reset Accessibility com.prune.app || true
fi

# Quit any existing instance cleanly so the newly built bundle launches fresh.
pkill -x Prune 2>/dev/null || true

"$ROOT_DIR/Scripts/build-app.sh" "$CONFIG"

APP_BUNDLE="$ROOT_DIR/.build/Prune.app"
echo "==> Launching $APP_BUNDLE..."
open "$APP_BUNDLE"
