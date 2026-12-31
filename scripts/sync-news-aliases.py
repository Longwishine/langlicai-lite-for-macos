#!/usr/bin/env python3
"""Rebuild the news issuer aliases from the Android whitelist and native catalog."""
import argparse
import json
from pathlib import Path
import re

parser = argparse.ArgumentParser()
parser.add_argument("android", type=Path, help="Android repository root")
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
resources = Path(__file__).resolve().parents[1] / "Sources/NativeLite/Resources"
source = args.android / "app/src/main/java/com/langlicai/portfolio/HoldingNewsKeywords.java"
aliases = json.loads((resources / "security_aliases.json").read_text())
for call in re.findall(r"add\(([^)]*)\)", source.read_text()):
    try:
        values = json.loads("[" + call + "]")
    except json.JSONDecodeError:
        continue
    if len(values) > 1:
        symbol, *names = values
        aliases[symbol] = list(dict.fromkeys(names + aliases.get(symbol, [])))
target = resources / "news_security_aliases.json"
if args.check:
    if json.loads(target.read_text()) != aliases:
        raise SystemExit("新闻标的别名需要同步")
else:
    target.write_text(json.dumps(aliases, ensure_ascii=False, sort_keys=True, separators=(",", ":")))
