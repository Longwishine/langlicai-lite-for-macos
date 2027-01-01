#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -r "$tmp"' EXIT
iconutil -c iconset Assets/AppIcon.icns -o "$tmp/AppIcon.iconset"
swift scripts/verify-app-icon.swift Assets/AppIcon.png "$tmp/AppIcon.iconset/icon_512x512@2x.png"
