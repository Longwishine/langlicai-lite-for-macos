#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android=$(cd "${1:?用法 bash scripts/test-session-parity.sh /path/to/android}" && pwd)/app/src/main/java/com/langlicai/portfolio
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
javac -d "$tmp" "$android/Ledger.java" "$android/MarketCalendar.java" "$android/TencentQuotes.java" "$android/ExtendedSession.java" "$android/SessionPnl.java" scripts/interop/SessionOracle.java
java -cp "$tmp" com.langlicai.portfolio.SessionOracle > "$tmp/oracle.txt"
NATIVE_LITE_SESSION_ORACLE="$tmp/oracle.txt" swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone --filter MarketTests/testAndroidSessionOracle
