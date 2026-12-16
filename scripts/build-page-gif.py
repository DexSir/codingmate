"""Turns a screen recording into a GIF for the Workshop page.

Each GIF is one or more shots inside the frame from workshop/page/gif/frame.html. A "code" shot
shows the E2 editor's own pixels, 1:1, and scrolls with the line being typed, like a small editor
window; a "game" shot shows a part of the game. Everything plays at its real speed, and the last
picture stays for a moment before the GIF loops. Needs ffmpeg, Microsoft Edge, Pillow, numpy and
a web connection (Google Fonts).

  python scripts/build-page-gif.py type-firework "path/to/recording.mp4"
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

from page_gifs import dither, render, root, save_gif

# The recordings: 3440x1440, with the E2 editor at its normal text size in the top left corner.
#   step: milliseconds per picture; colors: how many the GIF uses
# Shots: kind; time: from and to, in seconds; caption; end: the robot's last words
#   code: rows: lines of code the editor shows
#   game: box: left, top, width (the height follows); pose: the robot's
CLIPS = {
    "type-firework": dict(colors=112, step=70, shots=[dict(
        kind="code", time=(19.71, 25.9), rows=83, caption="A FIREWORK SHOW, TYPED LIVE", end="112 LINES!")]),
    "type-snake": dict(colors=112, step=70, shots=[dict(
        kind="code", time=(17.28, 23.45), rows=83, caption="A SNAKE GAME, TYPED LIVE", end="92 LINES!")]),
    "engine": dict(colors=120, step=100, shots=[
        dict(kind="game", time=(11.95, 13.05), num=1, caption="YOU OPEN E2", pose="none", box=(0, 0, 2672)),
        dict(kind="code", time=(126.59, 128.6), rows=74, num=2, caption="YOUR AI TYPES"),
        dict(kind="code", time=(131.5, 132.85), rows=74, num=2, caption="YOUR AI TYPES"),
        dict(kind="game", time=(133.65, 135.05), num=3, caption="YOU PLACE THE CHIP", pose="none", box=(0, 0, 2672)),
        dict(kind="game", time=(135.05, 138.2), num=4, caption="IT BUILDS AN ENGINE!", pose="look", box=(630, 200, 2302)),
        dict(kind="game", time=(144.6, 149.2), num=5, caption="WITH ITS OWN CONTROLS!", pose="done", end="VROOM!",
             box=(340, 30, 2560)),
    ]),
}
SIZE = (630, 380)
HOLE = (18, 46, 612, 366)  # frame.html's hole, at half size
HOLD_MS = 2200
MAX_KB = 5100

# The E2 editor, in the recordings' pixels.
LEFT, TABS, TOP, PITCH = 9, 52, 74, 16   # the line numbers' left edge, the tab row, line 1, a line
GUTTER, GREY = 30, 25                    # the line numbers end here; the empty editor's grey
EMPTY = 2700                             # right of all code: only the typed line's highlight shows

hole_w, hole_h = HOLE[2] - HOLE[0], HOLE[3] - HOLE[1]
ROWS = (hole_h - (TOP - TABS)) // PITCH  # whole lines of code in the GIF


def frame(shot, state, work):
    """The frame for one robot pose: what to paste, where, and its see-through mask."""
    query = dict(state=state, caption=shot["caption"], end=shot.get("end", ""))
    if "num" in shot:
        query["num"] = shot["num"]
    im = render(root / "workshop/page/gif/frame.html", query, (1260, 760), work)
    if im.getpixel((630, 300))[3] != 0:
        sys.exit("frame.html has no see-through hole for the recording.")
    im = im.resize(SIZE, Image.LANCZOS)
    return dither(im.convert("RGB")), (0, 0), im.getchannel("A")


def read(video, time, step, box, size=None):
    """The video's pictures between two times, one per step, cropped to box (x, y, w, h)."""
    x, y, w, h = box
    out_w, out_h = size or (w, h)
    # Full chroma and the right colour matrix: the code's thin coloured letters need it.
    calm = "hqdn3d=5:4:7:6," if size else ""  # grainy floors and water make a game shot heavy
    chain = (f"fps={1000 / step:.4f},crop={w}:{h}:{x}:{y},{calm}scale={out_w}:{out_h}:flags=lanczos+accurate_rnd+full_chroma_int"
             ":in_color_matrix=bt709:in_range=tv:out_range=pc,format=rgb24")
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{time[0]}", "-to", f"{time[1]}", "-i", video,
                          "-vf", chain, "-f", "rawvideo", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, out_h, out_w, 3)


def code_views(video, shot, step):
    """The tabs and the last lines of code up to the one being typed, for each picture."""
    height = TOP - TABS + shot["rows"] * PITCH
    code = read(video, shot["time"], step, (LEFT, TABS, hole_w, height))
    empty = read(video, shot["time"], step, (EMPTY, TABS, 60, height)).mean((2, 3))
    line, views = 0, []
    for im, light in zip(code, empty):
        rows = light[TOP - TABS:].reshape(shot["rows"], PITCH).mean(1)
        lit = np.where(rows > GREY + 6)[0]   # the typed line has a lighter background
        line = int(lit.max()) if len(lit) else line
        first = min(max(line + 2 - ROWS, 0), shot["rows"] - ROWS)
        view = np.full((hole_h, hole_w, 3), GREY, np.uint8)
        view[:, :GUTTER - LEFT] = 0
        view[:, GUTTER - LEFT] = im[TOP - TABS + 4, GUTTER - LEFT]
        view[:TOP - TABS] = im[:TOP - TABS]
        y = TOP - TABS + first * PITCH
        view[TOP - TABS:TOP - TABS + ROWS * PITCH] = im[y:y + ROWS * PITCH]
        views.append(view)
    return views


def game_views(video, shot, step):
    x, y, w = shot["box"]
    views = list(read(video, shot["time"], step, (x, y, w, round(w * hole_h / hole_w / 2) * 2), (hole_w, hole_h)).copy())
    for before, now in zip(views, views[1:]):  # no flicker where nothing really changes: a smaller GIF
        same = np.abs(now.astype(int) - before).max(2) < 14
        if same.mean() > 0.2:  # below that the view changed as a whole, like a window opening
            now[same] = before[same]
    return views


def build(name, video):
    clip, step, pictures, overlays = CLIPS[name], CLIPS[name]["step"], [], {}
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        work = Path(tmp)
        for shot in clip["shots"]:
            final = shot is clip["shots"][-1]
            views = (code_views if shot["kind"] == "code" else game_views)(video, shot, step)
            for n, view in enumerate(views):
                state = shot.get("pose") or ("done" if final and n == len(views) - 1 else "ab"[len(pictures) // 3 % 2])
                key = (shot["caption"], state)
                if key not in overlays:
                    overlays[key] = frame(shot, state, work)
                canvas = Image.new("RGB", SIZE)
                canvas.paste(Image.fromarray(view), HOLE[:2])
                canvas.paste(*overlays[key])
                pictures.append(canvas)
        save_gif(pictures, root / "workshop/page" / f"{name}.gif", work, step, HOLD_MS, clip["colors"], MAX_KB)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in CLIPS:
        sys.exit(f"{__doc__}\nClips: {', '.join(CLIPS)}")
    build(sys.argv[1], sys.argv[2])
