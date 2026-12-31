#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android=$(cd "${1:?用法 bash scripts/test-trend-parity.sh /path/to/android-repository}" && pwd)/app/src/main/java/com/langlicai/portfolio
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
javac -d "$tmp" "$android/Ledger.java" "$android/MarketCalendar.java" \
  "$android/TencentQuotes.java" "$android/ExtendedSession.java" \
  "$android/TrendRanges.java" "$android/TrendGrouping.java" scripts/interop/TrendProjectionOracle.java
java -cp "$tmp" com.langlicai.portfolio.TrendProjectionOracle > "$tmp/oracle.txt"
NATIVE_LITE_TREND_ORACLE="$tmp/oracle.txt" swift test --build-system native \
  -debug-info-format none -j 4 -Xswiftc -gnone --filter AndroidFinancialProjectionTests
