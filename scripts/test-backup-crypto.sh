#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android="${1:-../../android-source}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/langlicai-crypto.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
javac -d "$tmp" "$android/app/src/main/java/com/langlicai/portfolio/BackupEncryption.java" scripts/interop/BackupCryptoInterop.java
java -cp "$tmp" com.langlicai.portfolio.BackupCryptoInterop create "$tmp"
LL_CRYPTO_INTEROP_DIR="$tmp" swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone --filter BackupCipherTests
java -cp "$tmp" com.langlicai.portfolio.BackupCryptoInterop check "$tmp"
echo "Android 与 Swift 加密备份双向互通通过"
