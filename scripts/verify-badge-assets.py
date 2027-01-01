#!/usr/bin/env python3
"""Verify the Android-rendered badge files included in the native app."""
import hashlib
import json
import struct
from pathlib import Path

root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / 'Tests/NativeLiteTests/Fixtures/android-badge-assets.json').read_text())
badges = root / 'Sources/NativeLite/Resources/Badges'
for asset in manifest['assets']:
    data = (badges / asset['file']).read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n' or struct.unpack('>II', data[16:24]) != (512, 512):
        raise SystemExit(f"Invalid PNG dimensions: {asset['file']}")
    if hashlib.sha256(data).hexdigest() != asset['sha256']:
        raise SystemExit(f"Checksum mismatch: {asset['file']}")
print(f"Verified {len(manifest['assets'])} Android-rendered badges")
