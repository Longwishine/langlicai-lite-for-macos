#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android=${1:?用法 bash scripts/test-ledger-parity.sh /path/to/android-repository}
android="$(cd "$android" && pwd)/app/src/main/java/com/langlicai/portfolio"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/classes" "$tmp/fixtures"
javac -d "$tmp/classes" "$android/Ledger.java" "$android/LedgerCsv.java" scripts/interop/LedgerOracle.java
java -cp "$tmp/classes" com.langlicai.portfolio.LedgerOracle "$tmp/fixtures"
for sample in 00 01 02 03 04 05 06 07; do
  for extension in csv expected; do
    cmp "$tmp/fixtures/$sample.$extension" "Tests/NativeLiteTests/Fixtures/LedgerOracle/$sample.$extension"
  done
done
NATIVE_LITE_LEDGER_ORACLE="$tmp/fixtures" swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone --filter LedgerParityTests
