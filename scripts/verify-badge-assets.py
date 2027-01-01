#!/usr/bin/env python3
"""Verify bundled token, issuer, ETF and security artwork before signing."""
import argparse
import hashlib
import json
import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "Sources/NativeLite/Resources"
PNG = b"\x89PNG\r\n\x1a\n"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def image_dimensions(data, path):
    if len(data) < 24 or data[:8] != PNG or data[12:16] != b"IHDR":
        raise SystemExit(f"Invalid PNG: {path}")
    width, height = struct.unpack(">II", data[16:24])
    if not width or not height:
        raise SystemExit(f"Invalid dimensions: {path}")
    return width, height


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, help="NativeLite resource bundle to compare")
    args = parser.parse_args()
    manifest = json.loads((ROOT / "Tests/NativeLiteTests/Fixtures/android-badge-assets.json").read_text())
    for asset in manifest["assets"]:
        path = RESOURCES / "Badges" / asset["file"]
        data = path.read_bytes()
        if image_dimensions(data, path) != (512, 512) or digest(data) != asset["sha256"]:
            raise SystemExit(f"Android badge mismatch: {path}")

    token_manifest = (RESOURCES / "token-badges.json").read_bytes()
    tokens = json.loads(token_manifest)
    if not tokens or any(not re.fullmatch(r"[0-9a-f]{64}", name) for name in tokens.values()):
        raise SystemExit("Invalid token badge manifest")
    expected_tokens = {name + ".png" for name in tokens.values()}
    token_files = {path.name for path in (RESOURCES / "TokenBadges").glob("*.png")}
    if token_files != expected_tokens:
        raise SystemExit("Token badge files do not match the manifest")
    if args.bundle and (args.bundle / "token-badges.json").read_bytes() != token_manifest:
        raise SystemExit("Packaged token badge manifest differs")

    count = 0
    for directory in ("TokenBadges", "Badges"):
        source = RESOURCES / directory
        files = {path.name for path in source.glob("*.png")}
        if not files:
            raise SystemExit(f"Empty artwork directory: {source}")
        if args.bundle:
            packaged = args.bundle / directory
            if not packaged.is_dir() or {path.name for path in packaged.glob("*.png")} != files:
                raise SystemExit(f"Packaged artwork list differs: {directory}")
        for name in sorted(files):
            path = source / name
            data = path.read_bytes()
            dimensions = image_dimensions(data, path)
            if directory == "TokenBadges" and (dimensions != (192, 192) or digest(data) != path.stem):
                raise SystemExit(f"Token badge checksum or dimensions differ: {path}")
            if args.bundle and digest((args.bundle / directory / name).read_bytes()) != digest(data):
                raise SystemExit(f"Packaged artwork checksum differs: {directory}/{name}")
            count += 1
    print(f"Verified {count} badge images and {len(tokens)} token symbols"
          + (" in the resource bundle" if args.bundle else ""))


if __name__ == "__main__":
    main()
