#!/usr/bin/env python3
"""Stamp the practice pages with their real position in their own set.

The sample pages are what a person sees when they open a guide's example set,
and they are also the fixture the device walk photographs. Their footers used
to carry per-image ids that repeated: a three page set read 02, 01, 01, which
looks broken to anyone scanning the pages and makes a frame useless as proof of
which page is on screen.

The label is not authored anywhere: it is the page's position in its guide, in
the order guides.json lists them. This script reads that order and stamps it, so
the images and test/sample_labels_test.dart read the same source and cannot
disagree. Run it after changing assets/guides.json or the sample set.
"""

import json
import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
GUIDES = ROOT / "assets" / "guides.json"
LATIN_FONT = ROOT / "assets" / "fonts" / "NotoSans-Regular.ttf"


def pages_by_guide():
    """Every page, grouped by guide, in the order the app shows them."""
    guides = json.loads(GUIDES.read_text(encoding="utf-8"))
    for guide in guides:
        yield guide["id"], [page["path"] for page in guide["pages"]]


def label_for(position: int) -> str:
    return f"ROIDNET / PRACTICE / {position:02d}"


def stamp(path: pathlib.Path, position: int) -> str:
    image = Image.open(path).convert("RGB")
    width, height = image.size
    draw = ImageDraw.Draw(image)
    top, bottom = int(height * 0.862), int(height * 0.912)
    # The page's own border, found on the row just above the band: the label has
    # to sit inside it and the blanking must not touch it, or the card gets a
    # break in its corner exactly where the old label used to be.
    probe_y = top - 6
    border_x, border_colour = min(
        ((x, image.getpixel((x, probe_y))) for x in range(0, int(width * 0.12))),
        key=lambda pair: sum(pair[1]),
    )
    left = border_x + int(width * 0.008)
    right = int(width * 0.62)
    paper = image.getpixel((int(width * 0.5), top - 4))
    draw.rectangle([left, top, right, bottom], fill=paper)
    size = max(10, int(height * 0.0165))
    font = ImageFont.truetype(str(LATIN_FONT), size)
    text = label_for(position)
    draw.text((left + 6, top + int(height * 0.012)), text, font=font, fill=(40, 40, 40))
    image.save(path, quality=92)
    return text


def main() -> None:
    stamped = 0
    manifest = {}
    for guide_id, paths in pages_by_guide():
        for position, raw in enumerate(paths, start=1):
            path = ROOT / raw
            if not path.exists():
                raise SystemExit(f"missing sample for {guide_id}: {raw}")
            text = stamp(path, position)
            manifest[raw] = text.rsplit(" ", 1)[-1]
            stamped += 1
            print(f"{guide_id:9s} {path.name:16s} {text}")
    labels = ROOT / "assets" / "samples" / "labels.json"
    labels.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print(f"stamped {stamped} pages across {len(list(pages_by_guide()))} guides")
    print(f"wrote {labels.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
