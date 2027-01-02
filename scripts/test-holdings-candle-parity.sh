#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android="$(cd "${1:?请指定 Android 仓库路径}" && pwd)/app/src/main/kotlin/com/langlicai/portfolio/HoldingsChartSeries.kt"
compiler="${KOTLINC:-$(command -v kotlinc || true)}"
[[ -x "$compiler" ]] || { echo '请指定 KOTLINC' >&2; exit 1; }
stdlib="${KOTLIN_STDLIB:-$(dirname "$compiler")/../lib/kotlin-stdlib.jar}"
[[ -f "$stdlib" ]] || { echo '请指定 KOTLIN_STDLIB' >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 - "$android" "$tmp/Reducer.kt" <<'PY'
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index('    internal fun buildWeightedCandles(')
end=source.index('    private fun toUsdRate(',start)
Path(sys.argv[2]).write_text('package com.langlicai.portfolio\nimport java.math.BigDecimal\nimport java.util.TreeMap\ninternal object AndroidHoldingsReducer {\n'+source[start:end]+'}\n')
PY
"$compiler" "$tmp/Reducer.kt" scripts/interop/HoldingsCandleOracle.kt -d "$tmp/oracle.jar"
java -cp "$tmp/oracle.jar:$stdlib" com.langlicai.portfolio.HoldingsCandleOracleKt > "$tmp/cases.txt"
java -cp "$tmp/oracle.jar:$stdlib" com.langlicai.portfolio.HoldingsCandleOracleKt sparse > "$tmp/sparse.txt"
NATIVE_LITE_CANDLE_ORACLE="$tmp/cases.txt" NATIVE_LITE_CANDLE_SPARSE_ORACLE="$tmp/sparse.txt" swift test --build-system native -debug-info-format none \
  -j 4 -Xswiftc -gnone --filter AndroidHoldingsCandleParityTests
