#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android="$(cd "${1:?请指定 Android 仓库路径}" && pwd)/app/src/main/java/com/langlicai/portfolio"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
javac -encoding UTF-8 -d "$tmp" "$android/MarketCalendar.java" "$android/WeatherScoring.java" scripts/interop/WeatherOracle.java
java -cp "$tmp" com.langlicai.portfolio.WeatherOracle > "$tmp/cases.txt"
NATIVE_LITE_WEATHER_ORACLE="$tmp/cases.txt" swift test --build-system native -debug-info-format none \
  -j 4 -Xswiftc -gnone --filter AndroidWeatherParityTests
