"""Make manually transcribed crops. Requires Pillow and the downloaded fixture."""
import json
from pathlib import Path
import sys
from PIL import Image

source, output = map(Path, sys.argv[1:3])
output.mkdir(parents=True, exist_ok=True)
samples = [
    ("002", (787, 1050), (77, 31, 731, 130), "Безусловно, я согласна с этим высказыванием, ведь мне множество раз на личном опыте доводилось проверять справедливость этих слов, однако избежать лишних"),
    ("014", (787, 1050), (177, 200, 711, 319), "Пока живы наши чувства, не быть погибшим миру. Правда говоря, моя политика всегда опиралась на разум. Я, всегда, старался ве-"),
    ("020", (787, 1050), (64, 582, 301, 609), "Как же тогда быть?"),
    ("024", (746, 1050), (39, 125, 729, 181), "А ведь есть и случаи, когда это и просто невозможно. Не ред- ко мы можем встретить такие случаи не только в жизни,"),
]
records = []
for index, size, box, reference in samples:
    name = f"ru-crop-{index}.png"
    with Image.open(source / f"ru-page-{index}.jpg") as image:
        scale = (image.width / size[0], image.height / size[1])
        image.crop(tuple(round(value * scale[i % 2]) for i, value in enumerate(box))).save(output / name)
    records.append(dict(id=name, group="ru-verified", reference=reference, row=int(index), crop=box, display_size=size))
(output / "handwriting-manifest.json").write_text(json.dumps(records, ensure_ascii=False))
