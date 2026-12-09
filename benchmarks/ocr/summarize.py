"""Extract and score OCRBenchmark output from an xcodebuild log."""
import collections
import json
import re
import statistics
import sys
import unicodedata
from pathlib import Path


def normalize(text):
    return " ".join(unicodedata.normalize("NFC", text).split())


def distance(reference, actual):
    row = list(range(len(actual) + 1))
    for index, expected in enumerate(reference, 1):
        next_row = [index]
        for column, observed in enumerate(actual, 1):
            next_row.append(min(row[column] + 1, next_row[-1] + 1,
                                row[column - 1] + (expected != observed)))
        row = next_row
    return row[-1]


data = [
    json.loads(match.group(1))
    for line in Path(sys.argv[1]).read_text().splitlines()
    if (match := re.search(r"OCR_BENCH (\{.*\})", line))
]
groups = collections.defaultdict(list)
for row in data:
    reference = normalize(row["reference"])
    actual = normalize(row["text"])
    row.update(chars=len(reference), edits=distance(reference, actual),
               word_count=len(reference.split()), word_edits=distance(reference.split(), actual.split()))
    row.setdefault("variant", "baseline")
    groups[row["variant"], row["condition"]].append(row)

repetitions = max((r["run"] for r in data), default=0)
expected = 12 * repetitions * len({r["variant"] for r in data})
if not expected or len({(r["page"], r["condition"], r["run"], r["variant"]) for r in data}) != len(data) or len(data) != expected:
    raise SystemExit(f"Expected {expected} unique measurements; got {len(data)}")

if len(sys.argv) > 2:
    Path(sys.argv[2]).write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in data))

for (variant, label), rows in sorted(groups.items()):
    edits, chars, word_edits, words = (sum(r[key] for r in rows) for key in ("edits", "chars", "word_edits", "word_count"))
    warm = [r["ms"] for r in rows if r["run"] > 1]
    exact_pages = sum(all(r["edits"] == 0 for r in rows if r["page"] == page) for page in {r["page"] for r in rows})
    print(f"{variant} / {label}: CER {edits / chars:.2%} ({edits}/{chars}), WER {word_edits / words:.2%}, "
          f"exact {exact_pages}/4, warm median {statistics.median(warm):.1f} ms "
          f"({min(warm):.1f}–{max(warm):.1f})")
print(f"First request: {data[0]['ms']:.1f} ms")
for row in data:
    if row["run"] == 1 and row["edits"]:
        print(row["variant"], row["page"], row["condition"], row["edits"], repr(row["text"]))
