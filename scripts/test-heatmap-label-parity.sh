#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android="$(cd "${1:?用法：KOTLINC=/path/to/kotlinc KOTLIN_STDLIB=/path/to/kotlin-stdlib.jar bash scripts/test-heatmap-label-parity.sh /path/to/android}" && pwd)"
compiler="${KOTLINC:-$(command -v kotlinc || true)}"
[[ -x "$compiler" ]] || { echo "请指定 KOTLINC" >&2; exit 1; }
stdlib="${KOTLIN_STDLIB:-$(dirname "$compiler")/../lib/kotlin-stdlib.jar}"
[[ -f "$stdlib" ]] || { echo "请指定 KOTLIN_STDLIB" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'python3 -c '\''import shutil,sys; shutil.rmtree(sys.argv[1])'\'' "$tmp"' EXIT
source_path="app/src/main/kotlin/com/langlicai/portfolio/HeatmapCanvas.kt"
if [[ -n "${ANDROID_REF:-}" ]]; then
  git -C "$android" show "$ANDROID_REF:$source_path" > "$tmp/HeatmapCanvas.kt"
else
  cp "$android/$source_path" "$tmp/HeatmapCanvas.kt"
fi
python3 - "$tmp/HeatmapCanvas.kt" "$tmp" <<'PY'
from pathlib import Path
import sys
canvas,tmp=map(Path,sys.argv[1:])
source=canvas.read_text()
start=source.index('internal object HeatmapTileLayout {')
end=source.index('/** Geometry is in unzoomed dp.',start)
(tmp/'Layout.kt').write_text('import kotlin.math.min\n'+source[start:end])
PY
"$compiler" "$tmp/Layout.kt" scripts/interop/HeatmapLabelOracle.kt -d "$tmp/oracle.jar"
java -cp "$tmp/oracle.jar:$stdlib" HeatmapLabelOracleKt > "$tmp/cases.txt"
cp scripts/interop/HeatmapLabelCompare.swift "$tmp/main.swift"
swiftc Sources/NativeLite/HeatmapTileLabelSpec.swift "$tmp/main.swift" -o "$tmp/compare"
"$tmp/compare" < "$tmp/cases.txt"
echo "Android 图块排版规则对照通过 · $(wc -l < "$tmp/cases.txt" | tr -d ' ') 组"
