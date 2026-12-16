#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v python3 >/dev/null 2>&1; then
    echo "Error: python3 was not found on PATH." >&2
    echo "SteamOS includes python3 by default; on other distros install it first:" >&2
    echo "  Ubuntu/Debian: sudo apt install python3 | Arch: sudo pacman -S python | Fedora: sudo dnf install python3" >&2
    exit 1
fi

exec python3 "$SCRIPT_DIR/install_fallout_london.py" "$@"

