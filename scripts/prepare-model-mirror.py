#!/usr/bin/env python3
"""Download the pinned model files into a directory served over HTTPS."""

import hashlib
import json
import os
import sys
import urllib.request
from pathlib import Path

MANIFEST = Path(__file__).resolve().parents[1] / "Konspekt/Resources/Models.json"
SOURCE = "https://huggingface.co"


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Использование: prepare-model-mirror.py КАТАЛОГ")
    root = Path(sys.argv[1]).expanduser().resolve()
    models = json.loads(MANIFEST.read_text(encoding="utf-8"))
    for model in models:
        for item in model["files"]:
            relative = Path(model["id"]) / "resolve" / model["revision"] / item["name"]
            destination = root / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            if (destination.is_file() and destination.stat().st_size == item["size"]
                    and sha256(destination) == item["sha256"]):
                print(f"Уже готово: {relative}", flush=True)
                continue
            temporary = destination.with_name(destination.name + ".part")
            print(f"Скачиваю: {relative}", flush=True)
            try:
                with urllib.request.urlopen(f"{SOURCE}/{relative.as_posix()}", timeout=60) as response, temporary.open("wb") as stream:
                    for chunk in iter(lambda: response.read(1024 * 1024), b""):
                        stream.write(chunk)
                if temporary.stat().st_size != item["size"] or sha256(temporary) != item["sha256"]:
                    raise ValueError(f"Не прошла проверка SHA-256: {relative}")
                os.replace(temporary, destination)
            finally:
                temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
