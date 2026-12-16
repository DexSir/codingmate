"""Builds the Steam Workshop thumbnail from workshop/thumbnail.html, a frame with a see-through
hole, and workshop/thumbnail-code.png, finished lines of E2 code cut out of a screen recording.
The lines are typed again behind the hole, forever: after the last one comes the first.

  workshop/thumbnail.gif  the moving one (scripts/set-workshop-preview.py puts it on Steam)
  workshop/thumbnail.jpg  one picture of it, a baseline 4:2:0 JPEG: all that gmpublish takes

Needs ffmpeg, Microsoft Edge, Pillow, numpy and a web connection (Google Fonts).

  python scripts/build-thumbnail.py
"""
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

from page_gifs import dither, render, root, save_gif

HOLE = (44, 168, 424, 204)  # thumbnail.html's hole: x, y, w, h
ZOOM = 1.5                  # the code's size in the thumbnail
ROW, CHAR = 16, 8           # a line and a letter of the E2 editor, in pixels
GREY, LIT = 25, 37          # the editor's background, and the line being typed
PAD = 5                     # left of the code
STEP, KEYS = 60, 4          # milliseconds per picture, and letters typed in each
STILL = 0.55                # the moment of the loop the JPEG shows
MAX_KB = 1000               # Steam takes previews under 1 MB


def typing():
    """The editor for every picture of the loop, at its own size."""
    code = np.asarray(Image.open(root / "workshop/thumbnail-code.png").convert("RGB"))
    lines = code.reshape(-1, ROW, code.shape[1], 3)
    w, h = round(HOLE[2] / ZOOM), round(HOLE[3] / ZOOM)
    for n, line in enumerate(lines):
        ink = np.where((line.max((0, 2)) > GREY + 20))[0]
        first, last = (ink[0] // CHAR, min(ink[-1] // CHAR + 1, (w - PAD) // CHAR)) if len(ink) else (0, 0)
        for typed in [*range(first, last, KEYS), last]:
            view = np.full((h, w, 3), GREY, np.uint8)
            y, up = h - 4 - ROW, 0  # the typed line at the bottom, the ones before it above
            while y > -ROW:
                row = np.full((ROW, w, 3), GREY, np.uint8)
                row[:, PAD:] = lines[(n - up) % len(lines)][:, :w - PAD]
                if up == 0:
                    row[:, PAD + typed * CHAR:] = GREY
                    row = np.maximum(row, LIT)
                    row[1:-1, PAD + typed * CHAR:PAD + typed * CHAR + 1] = 255
                view[max(y, 0):y + ROW] = row[max(-y, 0):]
                y, up = y - ROW, up + 1
            yield view


def build():
    x, y, w, h = HOLE
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        work = Path(tmp)
        frames = [render(root / "workshop/thumbnail.html", dict(state=s), (512, 512), work) for s in "ab"]
        if any(f.getpixel((x + 40, y + h // 2))[3] for f in frames):
            raise SystemExit("thumbnail.html has no see-through hole for the code.")
        pictures, sharp = [], []
        for n, view in enumerate(typing()):
            frame = frames[n // 2 % 2]
            for out, top in ((pictures, dither(frame.convert("RGB"))), (sharp, frame.convert("RGB"))):
                canvas = Image.new("RGB", (512, 512))
                canvas.paste(Image.fromarray(view).resize((w, h), Image.LANCZOS), (x, y))
                canvas.paste(top, (0, 0), frame.getchannel("A"))
                out.append(canvas)
        save_gif(pictures, root / "workshop/thumbnail.gif", work, STEP, STEP, 250, MAX_KB)
    jpg = root / "workshop/thumbnail.jpg"
    sharp[int(len(sharp) * STILL)].save(jpg, "JPEG", quality=92, subsampling=2, progressive=False, optimize=True)
    print(f"Built {jpg}")


if __name__ == "__main__":
    build()
