#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android="$(cd "${1:?请指定 Android 仓库路径}" && pwd)/app/src/main/java/com/langlicai/portfolio"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/TencentQuotes.java" <<'JAVA'
package com.langlicai.portfolio;
public final class TencentQuotes {
    public static class Quote { public String currency; public java.math.BigDecimal price; public long sourceTime; }
}
JAVA
javac -encoding UTF-8 -d "$tmp" "$tmp/TencentQuotes.java" "$android/MarketCalendar.java" \
    "$android/ExtendedSession.java" "$android/NightQuotePolicy.java" scripts/interop/NightQuoteOracle.java
java -cp "$tmp" com.langlicai.portfolio.NightQuoteOracle > "$tmp/cases.txt"
NATIVE_LITE_NIGHT_ORACLE="$tmp/cases.txt" swift test --build-system native -debug-info-format none \
    -j 4 -Xswiftc -gnone --filter NightQuotePolicyTests
