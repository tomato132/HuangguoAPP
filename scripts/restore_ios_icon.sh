#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="$ROOT/app/src/main/assets/app-icon.png"
DESTINATION="$ROOT/ios/Huangguo/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
mkdir -p "$(dirname "$DESTINATION")"

if ! command -v sips >/dev/null 2>&1; then
  printf 'sips is required; run this script on macOS.\n' >&2
  exit 1
fi

sips -z 1024 1024 "$SOURCE" --out "$DESTINATION"
test -s "$DESTINATION"
printf 'Restored %s\n' "$DESTINATION"
