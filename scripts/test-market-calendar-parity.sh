#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source=${1:?用法 bash scripts/test-market-calendar-parity.sh /path/to/android-or-MarketCalendar.java}
if [[ -d "$source" ]]; then
    source="$source/app/src/main/java/com/langlicai/portfolio/MarketCalendar.java"
fi
[[ -f "$source" ]] || { echo "找不到 Android MarketCalendar.java" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'find "$tmp" -depth -delete' EXIT
cp "$source" "$tmp/MarketCalendar.java"
javac -d "$tmp" "$tmp/MarketCalendar.java" scripts/interop/MarketCalendarOracle.java
java -cp "$tmp" com.langlicai.portfolio.MarketCalendarOracle > "$tmp/calendar.txt"
NATIVE_LITE_MARKET_CALENDAR_ORACLE="$tmp/calendar.txt" swift test -j 4 --filter MarketCalendarParityTests
