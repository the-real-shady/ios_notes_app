"""Split scans at low-ink gaps. Requires macOS 26+, Swift, NumPy and Pillow."""

import argparse
import json
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image


def gutter(mask, lines, axis):
    # Score both the cut itself and the surrounding strip to protect indices.
    profile = mask.mean(axis=1 - axis)
    size = len(profile)
    radius = max(1, round(size * 0.012))
    cost = profile + np.convolve(
        profile, np.ones(2 * radius + 1) / (2 * radius + 1), "same"
    )
    for line in lines:
        start, end = line[1 - axis], line[3 - axis]
        cost[max(0, start) : min(size, end)] += 0.12
    positions = np.arange(size)
    cost += 0.04 * abs(positions / size - 0.5)
    margin = round(size * 0.3)
    return int(margin + cost[margin : size - margin].argmin())


def blocks(image, observations, footer=0):
    w, h = image.size
    ink = np.asarray(image.convert("L")) < 125
    lines = [tuple(map(round, line)) for line in observations]
    # Landscape lecture scans have a footer with logos.
    bottom = round(h * (1 - footer)) if w > h else h
    pad = round(min(w, h) * 0.025)

    def split(box):
        x, y, right, base = box
        mask = ink[y:base, x:right]
        height, width = mask.shape
        local = [
            (a - x, b - y, c - x, d - y)
            for a, b, c, d in lines
            if a < right and c > x and b < base and d > y
        ]
        if width >= 8 and width > 1.15 * height and width > 0.7 * w and w > h:
            cut = x + gutter(mask, local, 1)
            yield from split((x, y, cut, base))
            yield from split((cut, y, right, base))
        elif (
            height >= 8
            and height > 0.38 * h
            and mask.any()
            and np.ptp(np.flatnonzero(mask.any(axis=1))) > 0.32 * h
        ):
            cut = y + gutter(mask, local, 0)
            yield from split((x, y, right, cut))
            yield from split((x, cut, right, base))
        else:
            rows, cols = np.where(mask)
            if not len(rows) or (len(rows) < 0.001 * mask.size and not local):
                return
            # Duplicate a line across adjacent crops when no clean cut exists.
            left, top = x + int(cols.min()), y + int(rows.min())
            end, last = x + int(cols.max()) + 1, y + int(rows.max()) + 1
            for a, b, c, d in local:
                overlap_x = min(c, width) - max(a, 0)
                overlap_y = min(d, height) - max(b, 0)
                if overlap_x >= 0.45 * (c - a) and overlap_y >= 0.25 * (d - b):
                    left, top = min(left, x + a), min(top, y + b)
                    end, last = max(end, x + c), max(last, y + d)
            yield (
                max(0, left - pad),
                max(0, top - pad),
                min(w, end + pad),
                min(h, last + pad),
            )

    crops = list(split((0, 0, w, bottom)))
    # Rejoin short fragments of the same line across a column boundary.
    for i in reversed(range(len(crops))):
        x, y, r, b = crops[i]
        if r - x >= 0.18 * w or b - y >= 0.14 * h:
            continue
        for j, (left, top, right, base) in enumerate(crops):
            if j >= i or max(x, left) > min(r, right):
                continue
            if max(b, base) - min(y, top) <= 0.16 * h:
                crops[j] = (min(x, left), min(y, top), max(r, right), max(b, base))
                crops.pop(i)
                break
    yield from crops


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("images", type=Path, nargs="+")
    parser.add_argument(
        "--footer", type=float, default=0, help="Fraction to skip on landscape pages"
    )
    args = parser.parse_args()
    if not 0 <= args.footer < 0.5:
        parser.error("footer must be between 0 and 0.5")
    if len({p.stem for p in args.images}) != len(args.images):
        parser.error("PNG names must be unique")
    args.output.mkdir(parents=True, exist_ok=True)
    if any(args.output.glob("gap-*.png")):
        parser.error("output already contains crops")
    result = subprocess.run(
        ["swift", Path(__file__).with_name("lines.swift"), *args.images],
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    )
    for path, row in zip(args.images, result.stdout.splitlines(), strict=True):
        with Image.open(path) as image:
            for i, box in enumerate(blocks(image, json.loads(row), args.footer), 1):
                name = f"gap-{path.stem}-{i:02}"
                image.crop(box).save(args.output / f"{name}.png")
                print(json.dumps({"page": path.stem, "block": name, "box": box}))


if __name__ == "__main__":
    main()
