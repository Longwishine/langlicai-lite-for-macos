#!/usr/bin/env python3
"""Compare the Android tile palette with the native export palette."""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
android = Path(sys.argv[1]) / "app/src/main/kotlin/com/langlicai/portfolio/HeatmapCanvas.kt"
native = root / "Sources/NativeLite/HeatmapPage.swift"
kotlin = android.read_text().split("internal object HeatmapTileLayout", 1)[0]
swift = native.read_text().split("enum HeatmapPalette", 1)[1].split("enum HeatmapQuoteMerge", 1)[0]

for theme in ("dark", "light"):
    k = re.search(rf"val {theme}Colors\s*=\s*intArrayOf\((.*?)\n\s*\)", kotlin, re.S)
    s = re.search(rf"static let {theme}:\[UInt32\]\s*=\s*\[(.*?)\]", swift, re.S)
    if not k or not s:
        raise SystemExit(f"Cannot locate {theme} palette")
    android_rgb = [int(x, 16) & 0xffffff for x in re.findall(r"0xff([0-9a-fA-F]{6})", k.group(1))]
    native_rgb = [int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]{6})", s.group(1))]
    if len(android_rgb) != 9 or android_rgb != native_rgb:
        raise SystemExit(f"{theme} palette differs: {android_rgb} != {native_rgb}")
print("Android and native heatmap export palettes match (18 colors)")
