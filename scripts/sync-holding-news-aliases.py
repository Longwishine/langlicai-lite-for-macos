#!/usr/bin/env python3
"""Sync Android's holding-news aliases and issuer-specific extras."""
import argparse
import json
from pathlib import Path
import re

parser = argparse.ArgumentParser()
parser.add_argument("android", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
root = args.android / "app/src/main"
java = (root / "java/com/langlicai/portfolio/HoldingNewsKeywords.java").read_text()
kotlin = (root / "kotlin/com/langlicai/portfolio/SecurityDirectory.kt").read_text()
aliases = {}
for call in re.findall(r"add\(([^)]*)\)", java):
    try:
        values = json.loads("[" + call + "]")
    except json.JSONDecodeError:
        continue
    if len(values) > 1:
        aliases[values[0]] = values[1:]
if len(aliases) < 100:
    raise SystemExit("Android 新闻别名解析不完整")
extra = kotlin.split("private val extra = mapOf(", 1)[1].split("\n        )", 1)[0]
for symbol, values in re.findall(r'"([^"]+)"\s+to\s+listOf\(([^)]*)\)', extra):
    names = json.loads("[" + values + "]")
    aliases[symbol] = list(dict.fromkeys(aliases.get(symbol, []) + names))
target = Path(__file__).resolve().parents[1] / "Sources/NativeLite/Resources/holding_news_aliases.json"
if args.check:
    if json.loads(target.read_text()) != aliases:
        raise SystemExit("持仓新闻别名需要同步")
else:
    target.write_text(json.dumps(aliases, ensure_ascii=False, sort_keys=True, separators=(",", ":")))
