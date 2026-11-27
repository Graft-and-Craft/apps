#!/bin/zsh
# Regenerates OpenClipboard's icon: icon/logo-1024.png and Resources/AppIcon.icns.
# Only needed after editing icon/make-icon.swift; ./gc build uses the saved files.
set -euo pipefail
cd "${0:A:h}/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

swiftc -swift-version 5 icon/make-icon.swift -o "$WORK/make-icon"
"$WORK/make-icon"

SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for px in 16 32 128 256 512; do
  sips -z $px $px icon/logo-1024.png --out "$SET/icon_${px}x${px}.png" >/dev/null
  sips -z $((px * 2)) $((px * 2)) icon/logo-1024.png --out "$SET/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "wrote Resources/AppIcon.icns"
