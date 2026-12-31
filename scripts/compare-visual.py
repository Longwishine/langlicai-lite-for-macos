#!/usr/bin/env python3
"""Compare aligned screenshot regions with optional masks. Requires Pillow."""
import argparse
import json
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageStat


def rectangle(raw):
    try:
        values = raw.split(",") if isinstance(raw, str) else raw
        x, y, w, h = map(int, values)
        if min(x, y) < 0 or min(w, h) <= 0:
            raise ValueError
        return x, y, x + w, y + h
    except (TypeError, ValueError) as error:
        raise argparse.ArgumentTypeError("use x,y,width,height") from error


def compare(android, mac, region, ignored):
    boxes = [rectangle(region["android"]), rectangle(region["mac"])]
    crops = []
    for image, box in zip((android, mac), boxes):
        if box[2] > image.width or box[3] > image.height:
            raise ValueError("region exceeds screenshot bounds")
        crops.append(image.crop(box))
    if crops[0].size != crops[1].size:
        raise ValueError("regions must have identical pixel dimensions")
    diff = ImageChops.difference(*crops)
    mask = Image.new("L", diff.size, 255)
    draw = ImageDraw.Draw(mask)
    for raw in ignored:
        x, y, right, bottom = rectangle(raw)
        if right > diff.width or bottom > diff.height:
            raise ValueError("ignored region exceeds comparison region")
        draw.rectangle((x, y, right - 1, bottom - 1), fill=0)
    pixels = mask.histogram()[255]
    if not pixels:
        raise ValueError("all pixels are ignored")
    means = ImageStat.Stat(diff, mask).mean
    channels = diff.split()
    maximum = ImageChops.lighter(ImageChops.lighter(channels[0], channels[1]), channels[2])
    changed = sum(maximum.histogram(mask=mask)[17:])
    result = {"pixels": pixels, "mean_absolute_rgb": round(sum(means) / 3, 3),
              "fraction_over_16": round(changed / pixels, 4)}
    return result, Image.composite(diff, Image.new("RGB", diff.size), mask)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("android")
    parser.add_argument("mac")
    parser.add_argument("--android-region")
    parser.add_argument("--mac-region")
    parser.add_argument("--regions", help="JSON file containing named regions and optional relative ignore rectangles")
    parser.add_argument("--diff", help="save difference image for a single region")
    args = parser.parse_args()
    try:
        with Image.open(args.android) as image:
            android = image.convert("RGB")
        with Image.open(args.mac) as image:
            mac = image.convert("RGB")
        if args.regions:
            if args.android_region or args.mac_region or args.diff:
                parser.error("--regions cannot be combined with single-region options")
            config = json.loads(Path(args.regions).read_text())
            for key, image in (("android_size", android), ("mac_size", mac)):
                if key in config and tuple(config[key]) != image.size:
                    raise ValueError(f"{key} does not match screenshot")
            results = []
            for region in config["regions"]:
                result, _ = compare(android, mac, region, region.get("ignore", []))
                results.append({"name": region["name"], **result})
            print(json.dumps({"regions": results}, ensure_ascii=False, indent=2))
        else:
            if not args.android_region or not args.mac_region:
                parser.error("provide both regions or --regions")
            result, diff = compare(android, mac, {"android": args.android_region, "mac": args.mac_region}, [])
            print(json.dumps(result, indent=2))
            if args.diff:
                diff.save(args.diff)
    except (ValueError, KeyError, OSError, argparse.ArgumentTypeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
