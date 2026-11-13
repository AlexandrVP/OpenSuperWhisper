#!/bin/bash
# Rebuild the macOS icon from the original transparent 1024x1024 PNG.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/osw-app-icon.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work/AppIcon.iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" docs/app-icon.png --out "$work/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" docs/app-icon.png --out "$work/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns "$work/AppIcon.iconset" --output OpenSuperWhisper/AppIcon.icns
