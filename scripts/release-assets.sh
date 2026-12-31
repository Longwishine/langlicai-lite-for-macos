#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" != "--skip-build" ]]; then bash scripts/package.sh; fi
app="$PWD/dist/浪理财Lite 原生.app"
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本号无效" >&2; exit 1; }
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/LangLiCaiLiteNative.app"
mkdir -p dist/release
name="LangLiCai-Lite-Native-${version}-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$stage/LangLiCaiLiteNative.app" "$PWD/dist/release/$name"
(cd dist/release && shasum -a 256 "$name" > "$name.sha256")
python3 - "$PWD/dist/release" "$name" "$version" <<'PY'
import hashlib,json,os,sys
folder,name,version=sys.argv[1:]
archive=os.path.join(folder,name)
h=hashlib.sha256()
with open(archive,"rb") as stream:
    for chunk in iter(lambda:stream.read(1024*1024),b""):
        h.update(chunk)
digest=h.hexdigest()
manifest={"version":version,"archiveSize":os.path.getsize(archive),
          "checksumSize":os.path.getsize(archive+".sha256"),"sha256":digest,
          "notes":os.environ.get("RELEASE_NOTES","")}
with open(os.path.join(folder,"native-manifest.json"),"w",encoding="utf-8") as stream:
    json.dump(manifest,stream,ensure_ascii=False,indent=2)
PY
echo "$PWD/dist/release/$name"
