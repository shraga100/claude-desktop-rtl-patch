#!/bin/sh
# Claude Desktop RTL patch for macOS. Runs mac/patch-mac.cjs with the system Node.js.
# Usage: ./patch-mac.sh [apply|restore|status] [options]   (./patch-mac.sh --help)
set -e
if [ "$(uname -s)" != "Darwin" ]; then
    echo "This script is for macOS. On Windows use patch.ps1." >&2
    exit 1
fi
if ! command -v node >/dev/null 2>&1; then
    echo "Node.js 22.12 or newer is required: https://nodejs.org/ (or: brew install node)" >&2
    exit 1
fi
if ! node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a===22&&b>=12)?0:1)'; then
    echo "Node.js 22.12 or newer is required (found $(node -v))." >&2
    exit 1
fi
exec node "$(cd "$(dirname "$0")" && pwd)/mac/patch-mac.cjs" "$@"
