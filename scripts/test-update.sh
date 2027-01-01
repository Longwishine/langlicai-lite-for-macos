#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/浪理财Lite 原生.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
RELEASE_OUTPUT_DIR="$tmp/release" RELEASE_ZIP_ONLY=1 bash scripts/release-assets.sh --skip-build >/dev/null
mkdir -p "$tmp/old" "$tmp/new"
helper="$app/Contents/Helpers/NativeLiteUpdater"
archive="$tmp/release/LangLiCai-Lite-Native-${version}-macOS.zip"
(cd "$(dirname "$archive")" && shasum -a 256 -c "$(basename "$archive").sha256")
python3 - "$(dirname "$archive")/native-manifest.json" "$archive" "$version" <<'PY'
import hashlib,json,os,sys
manifest,archive,version=sys.argv[1:]
with open(manifest,encoding="utf-8") as f:
    data=json.load(f)
with open(archive,"rb") as f:
    digest=hashlib.sha256(f.read()).hexdigest()
assert data["version"]==version and data["sha256"]==digest
assert data["archiveSize"]==os.path.getsize(archive)
assert data["checksumSize"]==os.path.getsize(archive+".sha256")
PY
"$helper" --verify-archive "$archive" "$tmp/new" "$version"
old="$tmp/old/浪理财Lite 原生.app"
ditto "$app" "$old"
/usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString 0.0.1' "$old/Contents/Info.plist"
codesign --force --deep --sign - "$old" >/dev/null
oldHelper="$old/Contents/Helpers/NativeLiteUpdater"
"$oldHelper" --install "$tmp/new/LangLiCaiLiteNative.app" "$old" 0 "$version" --no-reopen
"$helper" --verify "$old"
if "$helper" --install "$tmp/new/LangLiCaiLiteNative.app" "$old" 0 "$version" --no-reopen 2>/dev/null; then
  echo "相同版本不应重复安装" >&2; exit 1
fi
codesign --verify --deep --strict "$old"
echo "原生更新归档、签名、替换和版本保护测试通过"
