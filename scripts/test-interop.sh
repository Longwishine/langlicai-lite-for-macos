#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android=${1:?用法 bash scripts/test-interop.sh /path/to/android-repository}
android="$(cd "$android" && pwd)/app/src/main/java/com/langlicai/portfolio"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/classes"
javac -d "$tmp/classes" "$android/Ledger.java" "$android/LedgerCsv.java" scripts/interop/Interop.java
java -cp "$tmp/classes" com.langlicai.portfolio.Interop "$tmp" write
NATIVE_LITE_INTEROP_DIR="$tmp" swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone --filter MarketTests/testBackupIntegrity
java -cp "$tmp/classes" com.langlicai.portfolio.Interop "$tmp"
