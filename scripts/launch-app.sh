#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${1:-release}"

"$ROOT_DIR/scripts/package-app.sh" "$CONFIGURATION"

osascript >/dev/null 2>&1 <<'APPLESCRIPT' || true
tell application id "com.openai.codex.cowork"
    if running then
        quit
    end if
end tell
APPLESCRIPT

sleep 1
open -n "$ROOT_DIR/dist/Codex Cowork.app"
