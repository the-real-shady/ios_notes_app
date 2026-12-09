"""Score a fixed handwriting benchmark log; whitespace is normalized."""
from collections import defaultdict
import json
from pathlib import Path
from statistics import median
import sys
import unicodedata


def normalize(text):
    return " ".join(unicodedata.normalize("NFC", text).split())


def distance(reference, actual):
    # Myers bit-vector Levenshtein, using Python's arbitrary-width integers.
    masks = {}
    for i, token in enumerate(reference):
        masks[token] = masks.get(token, 0) | 1 << i
    if not reference:
        return len(actual)
    positive, negative = ~0, 0
    score = len(reference)
    last = 1 << (score - 1)
    for token in actual:
        matches = masks.get(token, 0)
        union = matches | negative
        horizontal = (((matches & positive) + positive) ^ positive) | matches
        plus = negative | ~(horizontal | positive)
        minus = positive & horizontal
        score += bool(plus & last) - bool(minus & last)
        plus = (plus << 1) | 1
        minus <<= 1
        positive = minus | ~(union | plus)
        negative = plus & union
    return score


def main():
    groups = defaultdict(list)
    records = []
    for line in Path(sys.argv[1]).read_text().splitlines():
        if not line.startswith("OCR_HAND "):
            continue
        row = json.loads(line.removeprefix("OCR_HAND "))
        reference, text = normalize(row["reference"]), normalize(row["text"])
        row.update(chars=len(reference), words=len(reference.split()),
                   char_edits=distance(reference, text),
                   word_edits=distance(reference.split(), text.split()),
                   recognized_chars=len(text), recognized_lines=len(row["text"].splitlines()))
        records.append(row)
        groups[row["group"], row["variant"]].append(row)
    expected = 20 if records and records[0]["group"] == "ru-verified" else 99
    if len({(r["id"], r["variant"]) for r in records}) != len(records) or len(records) != expected:
        raise SystemExit(f"Expected {expected} distinct runs; got {len(records)}")
    if len(sys.argv) > 2:
        public = ({k: v for k, v in r.items() if k not in ("reference", "text")} for r in records)
        Path(sys.argv[2]).write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in public))
    for group, rows in sorted(groups.items()):
        cer = sum(r["char_edits"] for r in rows) / sum(r["chars"] for r in rows)
        wer = sum(r["word_edits"] for r in rows) / sum(r["words"] for r in rows)
        empty = sum(not r["text"].strip() for r in rows)
        exact = sum(r["char_edits"] == 0 for r in rows)
        print(*group, f"n={len(rows)} CER={cer:.2%} WER={wer:.2%} exact={exact} empty={empty} median={median(r['ms'] for r in rows):.1f} ms")


if __name__ == "__main__":
    main()
