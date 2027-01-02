#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android=${1:?用法 bash scripts/test-news-keyword-parity.sh /path/to/android}
python3 scripts/sync-holding-news-aliases.py "$android" --check
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
javac -d "$tmp" "$android/app/src/main/java/com/langlicai/portfolio/NewsKeywordMatcher.java" scripts/interop/NewsKeywordOracle.java
java -cp "$tmp" com.langlicai.portfolio.NewsKeywordOracle > "$tmp/cases"
python3 - "$tmp/cases" <<'PY'
import base64, json, sys
from pathlib import Path
rows=[]
for line in Path(sys.argv[1]).read_text().splitlines():
    word,text,result=line.split("|")
    rows.append(dict(word=base64.b64decode(word).decode(),text=base64.b64decode(text).decode(),matches=result=="true"))
fixture=Path("Tests/NativeLiteTests/Fixtures/news-keywords.json")
if json.loads(fixture.read_text()) != rows:
    raise SystemExit("安卓新闻匹配样本已变化")
PY
swift test -j 4 --filter NewsKeywordParityTests
