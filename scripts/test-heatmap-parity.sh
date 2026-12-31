#!/bin/bash
set -euo pipefail
android="$(cd "${1:?用法：KOTLINC=/path/to/kotlinc bash scripts/test-heatmap-parity.sh /path/to/android [--write]}" && pwd)"
cd "$(dirname "$0")/.."
compiler="${KOTLINC:-$(command -v kotlinc || true)}"
[[ -x "$compiler" ]] || { echo "请通过 KOTLINC 指定 Kotlin 编译器" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
source="$android/app/src/main/kotlin/com/langlicai/portfolio/HeatmapTreemap.kt"
python3 - "$source" "$tmp/Treemap.kt" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
start = source.index("internal data class MapBox")
end = source.index("internal data class MapTile", start)
Path(sys.argv[2]).write_text("package com.langlicai.portfolio\nimport kotlin.math.min\nimport kotlin.math.max\n" + source[start:end])
PY
"$compiler" "$tmp/Treemap.kt" scripts/interop/HeatmapLayoutOracle.kt -include-runtime -d "$tmp/oracle.jar"
java -jar "$tmp/oracle.jar" > "$tmp/layout.json"
fixture="Tests/NativeLiteTests/Fixtures/heatmap-layout.json"
if [[ "${2:-}" == "--write" ]]; then
  mkdir -p "$(dirname "$fixture")"
  cp "$tmp/layout.json" "$fixture"
else
  cmp "$fixture" "$tmp/layout.json"
  swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone --filter HeatmapLayoutParityTests
fi
