#!/usr/bin/env python3
"""Regenerate the Beholder app icons from assets/wallpaper.jpg (needs Pillow).

The generated PNGs are committed, so this only needs to run when the artwork
changes. Large sizes show the whole creature; small sizes zoom in on the
central eye so it stays readable in panels and tray icons.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets" / "wallpaper.jpg"
OUT = ROOT / "assets" / "icons"

CENTER = (905, 504)  # main eye in the wallpaper
SIZES = [16, 32, 48, 64, 128, 256, 512]


def crop(img: Image.Image, side: int) -> Image.Image:
    cx, cy = CENTER
    h = side // 2
    return img.crop((cx - h, cy - h, cx + h, cy + h))


def rounded(tile: Image.Image, size: int) -> Image.Image:
    ss = size * 4  # supersample the mask for smooth corners
    tile = tile.resize((ss, ss), Image.LANCZOS)
    margin = round(ss * 0.04)
    radius = round(ss * 0.22)
    mask = Image.new("L", (ss, ss), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (margin, margin, ss - margin - 1, ss - margin - 1), radius, fill=255
    )
    out = Image.new("RGBA", (ss, ss), (0, 0, 0, 0))
    out.paste(tile, (0, 0), mask)
    # thin teal rim so the dark tile doesn't vanish on dark panels
    rim = Image.new("L", (ss, ss), 0)
    w = max(4, ss // 96)
    ImageDraw.Draw(rim).rounded_rectangle(
        (margin, margin, ss - margin - 1, ss - margin - 1), radius, outline=255, width=w
    )
    rim = rim.filter(ImageFilter.GaussianBlur(w / 2))
    out = Image.alpha_composite(
        out, Image.merge("RGBA", (*Image.new("RGB", (ss, ss), (64, 224, 230)).split(), rim.point(lambda v: int(v * 0.55))))
    )
    return out.resize((size, size), Image.LANCZOS)


def main() -> None:
    img = Image.open(SRC).convert("RGB")
    for size in SIZES:
        side = 1000 if size >= 128 else 760 if size >= 48 else 420
        icon = rounded(crop(img, side), size)
        dest = OUT / f"beholder-{size}.png"
        dest.parent.mkdir(parents=True, exist_ok=True)
        icon.save(dest, optimize=True)
        print(dest.relative_to(ROOT))


if __name__ == "__main__":
    main()
