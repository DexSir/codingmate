"""Turns a screen recording into a GIF for the Workshop page.

Each GIF is one or more shots inside the comic frame from workshop/page/gif/frame.html. A
"code" shot crops to the E2 editor's code and scrolls with the line being typed, like a small
editor window; a "game" shot crops to a part of the game. Everything plays at its real speed,
and the last picture stays for a moment before the GIF loops. Needs ffmpeg, Microsoft Edge,
Pillow, numpy and a web connection (Google Fonts).

  python scripts/build-page-gif.py type-hologram "path/to/recording.mp4"
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlencode

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

YELLOW, CYAN, PURPLE = "#ffe135", "#2cbde0", "#7d55e6"

# The recordings, all 30 frames a second. Positions are in the video's own pixels.
# Code shots: left: first column shown (the line numbers); gutter: their width; empty: a strip
#   right of the code, where only the typed line's highlight shows; tabs: the tab row; top: the
#   first code line; rows: whole lines the editor shows; pitch: one line's height; show: lines
#   in the GIF. Game shots: box: left, top, width (the height follows).
# Both: frames: first and last one used. For the whole GIF: step: milliseconds per picture.
CLIPS = {
    "type-hologram": dict(colors=96, step=70, shots=[dict(
        kind="code", frames=(7, None), caption="A HOLOGRAM CHIP, TYPED LIVE", bg=YELLOW, end="427 LINES!",
        left=110, gutter=22, empty=(1060, 1140), tabs=(55, 75), top=75.7, rows=58, pitch=16.56, show=18)]),
    "type-xylophone": dict(colors=96, step=70, shots=[dict(
        kind="code", frames=(8, None), caption="A XYLOPHONE CHIP, TYPED LIVE", bg=CYAN, end="159 LINES!",
        left=97, gutter=19, empty=(930, 985), tabs=(58, 75), top=75.2, rows=71, pitch=13.55, show=18)]),
    "engine": dict(colors=128, step=80, shots=[
        dict(kind="code", frames=(134, 197), num=1, caption="IT TYPES", bg=YELLOW,
             left=100, gutter=15, empty=(1500, 1700), tabs=(190, 200), top=201.1, rows=77, pitch=8.93, show=24),
        dict(kind="game", frames=(199, 226), num=2, caption="YOU PLACE THE CHIP", bg=CYAN, pose="none",
             box=(500, 230, 1120)),
        dict(kind="game", frames=(226, 288), num=3, caption="IT BUILDS AN ENGINE!", bg=PURPLE, pose="look",
             box=(500, 230, 1120)),
        dict(kind="game", frames=(288, None), num=3, caption="IT BUILDS AN ENGINE!", bg=PURPLE, pose="run", end="VROOM!",
             box=(500, 230, 1120)),
    ]),
}
SIZE = (630, 380)
HOLE = (18, 46, 612, 366)  # frame.html's hole, at half size
TABS_H = 22
HOLD_MS = 2200
EDITOR = 25                # the E2 editor's background grey
MAX_MB = 4

root = Path(__file__).resolve().parent.parent
hole_w, hole_h = HOLE[2] - HOLE[0], HOLE[3] - HOLE[1]


def comic_frame(shot, state, work):
    edge = next((p for p in (Path(os.environ.get(v, "")) / "Microsoft/Edge/Application/msedge.exe"
                             for v in ("ProgramFiles(x86)", "ProgramFiles")) if p.exists()), None)
    if not edge:
        sys.exit("Microsoft Edge wasn't found.")
    png = work / "frame.png"
    query = dict(state=state, bg=shot["bg"], caption=shot["caption"], end=shot.get("end", ""))
    if "num" in shot:
        query["num"] = shot["num"]
    subprocess.run([edge, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
                    "--force-device-scale-factor=1", "--window-size=1260,760", "--virtual-time-budget=15000",
                    "--default-background-color=00000000", f"--user-data-dir={work / 'edge'}", f"--screenshot={png}",
                    (root / "workshop/page/gif/frame.html").as_uri() + "?" + urlencode(query)],
                   check=True, timeout=90, capture_output=True)
    im = Image.open(png).convert("RGBA")
    png.unlink()
    if im.size != (1260, 760) or im.getpixel((630, 300))[3] != 0:
        sys.exit(f"frame.html ({state}) didn't render: wrong size, no see-through hole, or a web font didn't load.")
    return im.resize(SIZE, Image.LANCZOS)


def typed_line(gray, shot, before):
    """The typed line's row in the editor, found by its lighter background."""
    top, bottom = round(shot["top"]), round(shot["top"] + shot["rows"] * shot["pitch"])
    rows = gray[top:bottom, shot["empty"][0]:shot["empty"][1]].mean(1)
    light = np.where(rows > np.median(rows) + 5)[0]
    return int(light.max() / shot["pitch"]) if len(light) else before


def code_view(im, shot, line):
    gray = np.asarray(im.convert("L")).astype(int)
    line = typed_line(gray, shot, line)
    scale = (hole_h - TABS_H) / shot["show"] / shot["pitch"]
    src_w, src_h = hole_w / scale, (hole_h - TABS_H) / scale
    # Whole lines only, with one empty line under the typed one.
    first = min(max(line + 2 - shot["show"], 0), shot["rows"] - shot["show"])
    y = shot["top"] + first * shot["pitch"]
    sharp = abs(scale - 1) < 0.01
    if sharp:
        y = round(y)
    code = im.resize((hole_w, hole_h - TABS_H), Image.LANCZOS, box=(shot["left"], y, shot["left"] + src_w, y + src_h))
    if scale > 1.3:
        code = code.filter(ImageFilter.UnsharpMask(1.2, 110, 2))

    # Video noise on the editor's flat areas becomes exactly flat: cleaner, and a smaller GIF.
    a = np.asarray(code).astype(int)
    ground = np.full(a.shape[:2], EDITOR)
    row_h = shot["pitch"] * scale
    mid = round(shot["top"] + (line + 0.5) * shot["pitch"])
    ground[max(round((line - first) * row_h), 0):round((line - first + 1) * row_h)] = \
        round(np.median(gray[mid - 2:mid + 2, shot["empty"][0]:shot["empty"][1]]))
    ground[:, :round(shot["gutter"] * scale) - 2] = 0
    flat = np.abs(a - ground[..., None]).max(2) < 13
    a[flat] = ground[flat][:, None]
    code = ImageEnhance.Color(Image.fromarray(a.astype(np.uint8))).enhance(1.7)  # video washes out the colours of thin letters

    view = Image.new("RGB", (hole_w, hole_h))
    view.paste(im.resize((hole_w, TABS_H), Image.LANCZOS,
                         box=(shot["left"], shot["tabs"][0], shot["left"] + src_w, shot["tabs"][1])), (0, 0))
    view.paste(code, (0, TABS_H))
    return view, line


def game_view(im, shot):
    x, y, w = shot["box"]
    return im.resize((hole_w, hole_h), Image.LANCZOS, box=(x, y, x + w, y + w * hole_h / hole_w))


def make_palette(frames, colors):
    """A palette that keeps the rare bright colours (syntax colours, the comic frame), which
    ffmpeg's palettegen drops because the picture is mostly dark grey."""
    sample = np.concatenate([np.asarray(f).reshape(-1, 3) for f in frames])
    bins, counts = np.unique(sample >> 3, axis=0, return_counts=True)
    keep = counts >= 12
    points, weights = (bins[keep] * 8 + 4).astype(float), counts[keep] ** 0.4
    weights *= 1 + (points.max(1) - points.min(1)) / 64
    exact, counts = np.unique(sample, axis=0, return_counts=True)
    fixed = []                                   # the big flat areas, exactly
    for i in np.argsort(-counts):
        c = exact[i].astype(float)
        if all(np.abs(c - f).max() > 5 for f in fixed):
            fixed.append(c)
        if len(fixed) == 16:
            break
    centers = np.array(fixed)
    while len(centers) < colors:                 # add the colour that is worst off, then settle
        d = ((points[:, None] - centers[None]) ** 2).sum(2).min(1)
        centers = np.vstack([centers, points[np.argmax(d * weights)]])
    for _ in range(12):
        near = ((points[:, None] - centers[None]) ** 2).sum(2).argmin(1)
        for k in range(len(fixed), colors):
            m = near == k
            if m.any():
                centers[k] = np.average(points[m], axis=0, weights=weights[m])
    return np.clip(np.round(centers), 0, 255).astype(np.uint8)


def build(name, video):
    clip = CLIPS[name]
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        work = Path(tmp)
        (work / "in").mkdir()
        (work / "out").mkdir()
        subprocess.run(["ffmpeg", "-v", "error", "-i", video, work / "in/%04d.png"], check=True)
        files = sorted((work / "in").glob("*.png"))
        pictures, step = [], clip["step"]
        for shot in clip["shots"]:
            first, last = shot["frames"]
            last = len(files) - 1 if last is None else last
            final = shot is clip["shots"][-1]
            states = [shot["pose"]] if "pose" in shot else ["a", "b"] + (["done"] if final else [])
            overlays = {s: comic_frame(shot, s, work) for s in states}
            count = int((last - first) / 30 * 1000 / step)
            picks = [first + int(i * step / 1000 * 30) for i in range(count)] + ([last] if final else [])
            line = 0
            for n, pick in enumerate(picks):
                im = Image.open(files[pick]).convert("RGB")
                if shot["kind"] == "code":
                    view, line = code_view(im, shot, line)
                else:
                    view = game_view(im, shot)
                state = shot.get("pose") or ("done" if final and n == len(picks) - 1 else "ab"[n // 3 % 2])
                canvas = Image.new("RGB", SIZE)
                canvas.paste(view, HOLE[:2])
                canvas.paste(overlays[state], (0, 0), overlays[state])
                pictures.append(canvas)

        # ffmpeg wants 256 colours; the last one is its see-through colour for unchanged pixels.
        palette = np.zeros((256, 4), np.uint8)
        palette[:, 3] = 255
        palette[:clip["colors"], :3] = make_palette(pictures[::6] + pictures[-1:], clip["colors"])
        palette[255] = 0
        Image.fromarray(palette.reshape(16, 16, 4)).save(work / "palette.png")
        for n, picture in enumerate(pictures):
            picture.save(work / f"out/{n:04}.png")
        gif = work / "out.gif"
        subprocess.run(["ffmpeg", "-v", "error", "-framerate", f"{1000 / step:.4f}", "-i", work / "out/%04d.png", "-i", work / "palette.png",
                        "-lavfi", "paletteuse=dither=none:diff_mode=rectangle",
                        "-loop", "0", "-final_delay", str(HOLD_MS // 10), gif], check=True)
        size = gif.stat().st_size
        if size > MAX_MB * 1024 * 1024:
            print(f"Careful: over {MAX_MB} MB.")
        out = root / "workshop/page" / f"{name}.gif"
        out.write_bytes(gif.read_bytes())
        print(f"Built {out}  {SIZE[0]}x{SIZE[1]}  {len(pictures)} pictures  {((len(pictures) - 1) * step + HOLD_MS) / 1000:.1f} s  {size / 1024:.0f} KB")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in CLIPS:
        sys.exit(f"{__doc__}\nClips: {', '.join(CLIPS)}")
    build(sys.argv[1], sys.argv[2])
