#!/usr/bin/env python3
"""Import StockBadges.render(..., 192) output from the isolated Android probe."""
import hashlib
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1])
resources = root / "Sources/NativeLite/Resources"
expected = json.loads((resources / "token_pool_us.json").read_text())
expected += json.loads((resources / "token_pool_cn.json").read_text())
design = (root / "Sources/NativeLite/Design.swift").read_text()
hk = re.search(r'static let hk = \[(.*?)\]', design).group(1)
expected += re.findall(r'"(HK[0-9]+)"', hk)
expected = set(expected)
rows = [row for path in sorted(source.glob("manifest-*.json"))
        for row in json.loads(path.read_text())]
assert len(rows) == len(expected) and {r["symbol"] for r in rows} == expected
assert all(row["ok"] for row in rows)
mapping = {}
for row in rows:
    data = (source / row["file"]).read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    assert digest == row["sha256"]
    (resources / "TokenBadges" / (digest + ".png")).write_bytes(data)
    mapping[row["symbol"]] = digest
(resources / "token-badges.json").write_text(json.dumps(mapping, sort_keys=True, indent=2) + "\n")
print(f"Imported {len(mapping)} symbols, {len(set(mapping.values()))} distinct badges")
