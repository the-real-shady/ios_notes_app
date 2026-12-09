"""Fetch the fixed benchmark sample locally; do not commit source images."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import sys
from urllib.parse import urlencode
from urllib.request import urlopen


def fetch(url):
    with urlopen(url, timeout=30) as response:
        return response.read()


def prepare(output):
    output.mkdir(parents=True, exist_ok=True)
    records = []
    for group, dataset, split, indices in [
        ("ru-page", "rustensai/russian-handwriting-ocr", "validation", range(0, 26, 2)),
        ("en-line", "anris05/IAM-line", "test", range(0, 96, 5)),
    ]:
        query = urlencode(dict(dataset=dataset, config="default", split=split))
        base = "https://datasets-server.huggingface.co/"
        rows = {r["row_idx"]: r for r in json.loads(fetch(base + "first-rows?" + query))["rows"]}
        with ThreadPoolExecutor(max_workers=8) as pool:
            selected = []
            for index in indices:
                sample = rows[index]["row"]
                if "image" not in sample or "image" in rows[index].get("truncated_cells", []):
                    raise ValueError(f"Incomplete row {index} in {dataset}")
                if "messages" in sample:
                    if "messages" in rows[index].get("truncated_cells", []):
                        raise ValueError(f"Truncated transcription {index} in {dataset}")
                    reference = next(c["text"] for m in sample["messages"] if m["role"] == "assistant" for c in m["content"] if c.get("text"))
                else:
                    reference = sample["text"]
                image = sample["image"]
                name = f"{group}-{index:03d}.jpg"
                selected.append((pool.submit(fetch, image["src"]), name, dict(id=name, group=group, reference=reference, dataset=dataset, split=split, row=index)))
            for future, name, record in selected:
                (output / name).write_bytes(future.result())
                records.append(record)
    (output / "handwriting-manifest.json").write_text(json.dumps(records, ensure_ascii=False))


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
