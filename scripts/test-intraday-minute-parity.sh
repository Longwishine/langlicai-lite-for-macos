#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android="$(cd "${1:?请指定 Android 仓库路径}" && pwd)/app/src/main"
compiler="${KOTLINC:-$(command -v kotlinc || true)}"
[[ -x "$compiler" ]] || { echo '请指定 KOTLINC' >&2; exit 1; }
stdlib="${KOTLIN_STDLIB:-$(dirname "$compiler")/../lib/kotlin-stdlib.jar}"
[[ -f "$stdlib" ]] || { echo '请指定 KOTLIN_STDLIB' >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 - "$android" "$tmp" <<'PY'
from pathlib import Path
import sys
android,tmp=map(Path,sys.argv[1:])
source=(android/'kotlin/com/langlicai/portfolio/IntradaySeries.kt').read_text()
start=source.index('internal object IntradayAxis {')
(tmp/'Axis.kt').write_text('package com.langlicai.portfolio\nimport java.time.Instant\nimport java.time.format.DateTimeFormatter\nimport java.util.Locale\n'+source[start:])
PY
javac -d "$tmp" "$android/java/com/langlicai/portfolio/MarketCalendar.java"
"$compiler" -classpath "$tmp" "$tmp/Axis.kt" scripts/interop/IntradayMinuteOracle.kt -d "$tmp/oracle.jar"
java -cp "$tmp/oracle.jar:$tmp:$stdlib" com.langlicai.portfolio.IntradayMinuteOracleKt > "$tmp/cases.txt"
NATIVE_LITE_INTRADAY_ORACLE="$tmp/cases.txt" swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone --filter AndroidIntradayMinuteParityTests
