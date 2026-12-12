"""Prepare one higher-resolution retry pass from model-scan-bench output."""

import argparse
import json
import math
import re
import subprocess
from fractions import Fraction
from pathlib import Path
from uuid import uuid4

import numpy as np
from PIL import Image

PIXEL_LIMIT = 1_003_520


def reason(row):
    text = "".join(row["answer"].split())
    if "Дословноперепиши" in text:
        return "prompt"
    if not text or "[неразборчиво]" in text.lower():
        return "unreadable"
    if row["output_tokens"] >= 512 or text.count("{") != text.count("}"):
        return "incomplete"
    if re.search(r"(.{2,32})\1{4}", text):
        return "repetition"
    # Handwritten |σ| is easily confused with the digits 16.
    if r"\sigma" in text and re.search(r"\\frac\{\|?16\|?\}", text):
        return "ambiguous-symbol"
    fractions = re.findall(r"([a-zA-Z])(\^\{2\})?=\\frac\{(\d+)\}\{([1-9]\d*)\}", text)
    values = {(v, power): Fraction(int(n), int(d)) for v, power, n, d in fractions}
    for (v, power), value in values.items():
        if power and (v, "") in values and values[v, ""] ** 2 != value:
            return "inconsistent-square"
    return None


def zoom(image):
    # Split large blocks near a blank row, leaving overlap for superscripts.
    w, h = image.size
    parts = [(0, h)]
    if h >= 3 and w * h > PIXEL_LIMIT * 0.7:
        ink = (np.asarray(image.convert("L")) < 125).mean(axis=1)
        cut = h // 3 + int(ink[h // 3 : 2 * h // 3].argmin())
        pad = round(0.06 * h)
        parts = [(0, cut + pad), (cut - pad, h)]
    for top, bottom in parts:
        scale = min(2, math.sqrt(PIXEL_LIMIT / (w * (bottom - top))))
        size = (max(1, int(w * scale)), max(1, int((bottom - top) * scale)))
        yield image.crop((0, top, w, bottom)).resize(size, Image.Resampling.LANCZOS)


def run(device, directory, prefix, pending):
    cli = Path(__file__).resolve().parents[1] / "iphone-cli.sh"
    subprocess.run(
        [
            "xcrun",
            "devicectl",
            "device",
            "copy",
            "to",
            "--device",
            device,
            "--domain-type",
            "appDataContainer",
            "--domain-identifier",
            "online.nandt.konspekt",
            "--source",
            directory.resolve(),
            "--destination",
            "Documents/AutoTileBenchmark",
        ],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    with subprocess.Popen(
        ["bash", cli, device, "model-scan-bench", prefix],
        stdout=subprocess.PIPE,
        text=True,
    ) as process:
        try:
            for line in process.stdout:
                if line.startswith("KONSPEKT_SCAN_FAILED"):
                    raise RuntimeError(line.strip())
                if line.startswith("KONSPEKT_SCAN_DONE"):
                    break
                if line.startswith("KONSPEKT_SCAN_RESULT "):
                    row = json.loads(line.split(" ", 1)[1])
                    source = pending.pop(row["page"])
                    print(
                        json.dumps({**source, "result": row}, ensure_ascii=False),
                        flush=True,
                    )
        finally:
            process.terminate()
    if pending:
        raise RuntimeError(f"Missing results: {list(pending)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("images", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument(
        "--device", help="Run on an iPhone with the Debug build installed"
    )
    args = parser.parse_args()
    prefix = f"retry-{uuid4().hex[:12]}-" if args.device else "retry-"
    pending = {}
    args.output.mkdir(parents=True)
    seen = set()
    lines = [
        line
        for line in args.log.read_text().splitlines()
        if line.startswith("KONSPEKT_SCAN_RESULT ")
    ]
    if not lines:
        parser.error("no model-scan-bench results in log")
    for line in lines:
        row = json.loads(line.split(" ", 1)[1])
        page = row["page"]
        if page in seen or page.startswith("retry-") or Path(page).name != page:
            continue
        why = reason(row)
        if not why:
            continue
        seen.add(page)
        with Image.open(args.images / f"{page}.png") as image:
            for i, part in enumerate(zoom(image), 1):
                name = f"{prefix}{page}-{i}"
                part.save(args.output / f"{name}.png")
                pending[name] = {"page": page, "retry": name, "reason": why}
    if args.device and pending:
        run(args.device, args.output, prefix, pending)
    else:
        for record in pending.values():
            print(json.dumps(record))


if __name__ == "__main__":
    main()
