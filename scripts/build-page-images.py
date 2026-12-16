"""Builds the Workshop page's drawn pictures: every workshop/page/*.html becomes a picture next to
it. A page that declares a loop (<meta name="loop" content="3000ms 30">: how long, and how many
pictures) becomes a GIF at half the page's size, any other a PNG at its full size
(<meta name="size" content="1260x420">). Needs ffmpeg, Microsoft Edge, Pillow, numpy and a web
connection (Google Fonts).

  python scripts/build-page-images.py [banner]
"""
import re
import sys
import tempfile
from pathlib import Path

from PIL import Image

from page_gifs import dither, render, render_loop, root, save_gif

MAX_KB = 1500
COLORS = 240


def build(page, work):
    html = page.read_text(encoding="utf-8")
    size = re.search(r'<meta name="size" content="(\d+)x(\d+)">', html)
    if not size:
        sys.exit(f"{page.name} doesn't declare its size.")
    w, h = int(size[1]), int(size[2])
    loop = re.search(r'<meta name="loop" content="(\d+)ms (\d+)">', html)
    if not loop:
        out = page.with_suffix(".png")
        render(page, {}, (w, h), work).convert("RGB").save(out, optimize=True)
        print(f"Built {out}  {w}x{h}  {out.stat().st_size / 1024:.0f} KB")
        return
    count = int(loop[2])
    step = round(int(loop[1]) / count / 10) * 10  # GIFs count in hundredths of a second
    pictures = [dither(p.resize((w // 2, h // 2), Image.LANCZOS)) for p in render_loop(page, count, (w, h), work)]
    save_gif(pictures, page.with_suffix(".gif"), work, step, step, COLORS, MAX_KB)


if __name__ == "__main__":
    only = sys.argv[1] if len(sys.argv) > 1 else "*"
    pages = sorted((root / "workshop/page").glob(f"{only}.html"))
    if not pages:
        sys.exit(f"No page: {only}")
    for page in pages:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            build(page, Path(tmp))
