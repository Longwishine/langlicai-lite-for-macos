#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android=$(cd "${1:?用法 bash scripts/test-session-clock-parity.sh /path/to/android}" && pwd)/app/src/main/java/com/langlicai/portfolio
tmp=$(mktemp -d)
trap 'find "$tmp" -depth -delete' EXIT
javac -d "$tmp" "$android/Ledger.java" "$android/MarketCalendar.java" "$android/TencentQuotes.java" "$android/ExtendedSession.java" scripts/interop/SessionClockOracle.java
java -cp "$tmp" com.langlicai.portfolio.SessionClockOracle > "$tmp/clock.txt"
NATIVE_LITE_CLOCK_ORACLE="$tmp/clock.txt" swift test -j 4 --filter SessionClockParityTests
