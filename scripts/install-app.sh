#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/KindleCompanion.app"
DEST="${HOME}/Applications/伴读.app"

if [ ! -d "$APP" ]; then
  echo "Build first: $ROOT/scripts/build-app.sh" >&2
  exit 1
fi

mkdir -p "${HOME}/Applications"
rm -rf "$DEST"
ditto "$APP" "$DEST"
rm -rf "$APP"
echo "Installed: $DEST"
echo "Add this app in System Settings → Privacy & Security → Accessibility."
