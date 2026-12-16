"""Shared by the scripts that build the Workshop page's GIFs: renders pages with Edge, and turns
pictures into a small GIF with its own palette. Needs ffmpeg, Microsoft Edge, Pillow and numpy."""
import os
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlencode

import numpy as np
from PIL import Image

root = Path(__file__).resolve().parent.parent


MAGENTA = (255, 0, 255, 255)  # the theme covers a page in this until every web font is there


def shoot(url, size, work):
    """A web page as a see-through picture, or None if this try failed."""
    edge = next((p for p in (Path(os.environ.get(v, "")) / "Microsoft/Edge/Application/msedge.exe"
                             for v in ("ProgramFiles(x86)", "ProgramFiles")) if p.exists()), None)
    if not edge:
        sys.exit("Microsoft Edge wasn't found.")
    png = work / "page.png"
    png.unlink(missing_ok=True)
    try:
        subprocess.run([edge, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
                        "--force-device-scale-factor=1", f"--window-size={size[0]},{size[1]}", "--virtual-time-budget=15000",
                        "--default-background-color=00000000", f"--user-data-dir={work / 'edge'}", f"--screenshot={png}", url],
                       timeout=60, capture_output=True)
    except subprocess.TimeoutExpired:
        pass  # headless Edge now and then hangs, often after writing its picture
    if not png.exists():
        return None
    im = Image.open(png).convert("RGBA")
    im.load()
    return im if im.size == size else None


def render(page, query, size, work):
    for _ in range(3):
        im = shoot(page.as_uri() + "?" + urlencode(query), size, work)
        if im and im.getpixel((2, size[1] // 2)) != MAGENTA:
            return im
    sys.exit(f"{page.name} didn't render: no picture, a wrong size, or a web font didn't load (3 tries).")


def render_loop(page, count, size, work):
    """The pictures of a page's loop (?t=0..1), several per Edge start."""
    w, h = size
    per = max(1, 8000 // h)
    pictures = []
    for first in range(0, count, per):
        part = range(first, min(first + per, count))
        sheet = work / "sheet.html"
        sheet.write_text("<!DOCTYPE html><body style='margin:0'>" + "".join(
            f"<iframe src='{page.as_uri()}?t={n / count:.5f}' style='display:block;border:0;width:{w}px;height:{h}px'></iframe>"
            for n in part), encoding="utf-8")
        for _ in range(3):
            im = shoot(sheet.as_uri(), (w, h * len(part)), work)
            if im and all(im.getpixel((2, k * h + h // 2))[3] == 255 and im.getpixel((2, k * h + h // 2)) != MAGENTA
                          for k in range(len(part))):
                break
        else:
            sys.exit(f"{page.name} didn't render: no picture, a wrong size, or a web font didn't load (3 tries).")
        pictures += [im.crop((0, k * h, w, (k + 1) * h)).convert("RGB") for k in range(len(part))]
    return pictures


def dither(picture, strength=7):
    """Breaks up the colour steps a GIF makes of a soft sky. The pattern depends only on the
    pixel's place, so what stands still stays the same in every picture and costs nothing."""
    a = np.asarray(picture).astype(float)
    y, x = np.mgrid[:a.shape[0], :a.shape[1]]
    noise = (52.9829189 * ((0.06711056 * x + 0.00583715 * y) % 1)) % 1 - 0.5
    return Image.fromarray(np.clip(a + noise[..., None] * strength + 0.5, 0, 255).astype(np.uint8))


def make_palette(frames, colors):
    """A palette that keeps the rare bright colours (syntax colours, the robot's light), which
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


def save_gif(pictures, out, work, step, hold, colors, max_kb):
    """Writes pictures as a looping GIF: step ms each, the last one hold ms."""
    # ffmpeg wants 256 colours; the last one is its see-through colour for unchanged pixels.
    palette = np.zeros((256, 4), np.uint8)
    palette[:, 3] = 255
    palette[:colors, :3] = make_palette(pictures[::max(1, len(pictures) // 14)] + pictures[-1:], colors)
    palette[255] = 0
    Image.fromarray(palette.reshape(16, 16, 4)).save(work / "palette.png")
    folder = work / "out"
    folder.mkdir()
    for n, picture in enumerate(pictures):
        picture.save(folder / f"{n:04}.png")
    gif = work / "out.gif"
    subprocess.run(["ffmpeg", "-v", "error", "-framerate", f"{1000 / step:.4f}", "-i", folder / "%04d.png", "-i", work / "palette.png",
                    "-lavfi", "paletteuse=dither=none:diff_mode=rectangle",
                    "-loop", "0", "-final_delay", str(hold // 10), gif], check=True)
    size = gif.stat().st_size
    if size > max_kb * 1024:
        sys.exit(f"{out.name} would be {size // 1024} KB, over its limit of {max_kb} KB. Nothing was replaced.")
    out.write_bytes(gif.read_bytes())
    w, h = pictures[0].size
    print(f"Built {out}  {w}x{h}  {len(pictures)} pictures  {((len(pictures) - 1) * step + hold) / 1000:.1f} s  {size / 1024:.0f} KB")
