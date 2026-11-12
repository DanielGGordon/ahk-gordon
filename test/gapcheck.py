#!/usr/bin/env python3
"""gapcheck.py -- find desktop showing through in a screenshot taken over the loud magenta backdrop.

  test/gapcheck.py magenta.png [green.png] [--work L,T,W,H] [--grid COLSxROWS] [--frames tile-output.jsonl] [--mark out.png]

Every pixel that is magenta, or magenta darkened by a drop shadow (red == blue, green near zero), is
desktop. Apps do contain such pixels (icons, text), so pass a second screenshot of the same layout over
the green backdrop: then a pixel counts only when it is also a green shade there. With --grid the pixels are split into "corner" (within 10 px of a cell corner: Windows 11
rounded corners) and "gap" (anywhere else: a real gap). With --frames (the JSON lines printed by
tile.ahk or any line holding "frame": "l,t wxh") each DWM frame is checked against the pixels at the
midpoint of each side (0 = window starts exactly at the frame edge; see edge_offsets). --mark writes a copy with gap pixels painted green.

Exit code 0 when no gap pixel was found, 1 otherwise. Needs Pillow. Works on `winvm screenshot` PNGs
and on the PNGs written by SaveScreenPng() in lib/winprobe.ahk (same pixels).
"""
import argparse, json, re, sys
from PIL import Image


def is_backdrop(p):
    r, g, b = p[0], p[1], p[2]
    return g <= 20 and abs(r - b) <= 12 and r >= 40


def is_green(p):
    return p[0] <= 20 and p[2] <= 20 and p[1] >= 40


def parse_rect(s):
    m = re.match(r"(-?\d+),(-?\d+) (\d+)x(\d+)", s)
    l, t, w, h = map(int, m.groups())
    return l, t, l + w, t + h


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("png")
    ap.add_argument("green", nargs="?", help="same layout over the green backdrop")
    ap.add_argument("--work", help="work area L,T,W,H (default: whole image minus nothing)")
    ap.add_argument("--grid", help="COLSxROWS: cell corners are round(i*W/cols), round(j*H/rows)")
    ap.add_argument("--frames", help="JSON-lines file with frame rectangles")
    ap.add_argument("--mark", help="write an annotated copy here")
    a = ap.parse_args()

    im = Image.open(a.png).convert("RGB")
    px = im.load()
    W, H = im.size
    px2 = Image.open(a.green).convert("RGB").load() if a.green else None
    if a.work:
        l, t, w, h = map(int, a.work.split(","))
    else:
        l, t, w, h = 0, 0, W, H
    r, b = l + w, t + h

    junctions = []
    if a.grid:
        c, rws = map(int, a.grid.lower().split("x"))
        xs = [l + round(i * w / c) for i in range(c + 1)]
        ys = [t + round(j * h / rws) for j in range(rws + 1)]
        junctions = [(x, y) for x in xs for y in ys]

    def near_junction(x, y):
        return any(jx - 10 <= x < jx + 10 and jy - 10 <= y < jy + 10 for jx, jy in junctions)

    gap, corner = [], 0
    for y in range(t, b):
        for x in range(l, r):
            if is_backdrop(px[x, y]) and (px2 is None or is_green(px2[x, y])):
                if near_junction(x, y):
                    corner += 1
                else:
                    gap.append((x, y))
    print(f"image {W}x{H}  work area {l},{t} {w}x{h}")
    print(f"corner pixels (rounded corners at cell corners): {corner}")
    print(f"gap pixels: {len(gap)}")
    if gap:
        cols = sorted({x for x, _ in gap})
        rows_ = sorted({y for _, y in gap})
        print(f"  bounding box x {cols[0]}..{cols[-1]}  y {rows_[0]}..{rows_[-1]}")
        # vertical gap lines: columns where many rows are desktop; horizontal likewise
        from collections import Counter
        cx, cy = Counter(x for x, _ in gap), Counter(y for _, y in gap)
        vcols = [x for x in cols if cx[x] >= 20]
        hrows = [y for y in rows_ if cy[y] >= 20]
        print(f"  columns with >=20 gap pixels: {ranges(vcols)}")
        print(f"  rows with >=20 gap pixels:    {ranges(hrows)}")

    if a.frames:
        for line in open(a.frames):
            line = line.strip()
            if not line.startswith("{"):
                continue
            d = json.loads(line)
            if "frame" not in d or "kind" not in d:
                continue
            fl, ft, fr, fb = parse_rect(d["frame"])
            print(f"  {d['kind']:22s} frame {d['frame']:18s} first window pixel vs frame edge l/t/r/b: "
                  + "/".join(str(v) for v in edge_offsets(px, W, H, fl, ft, fr, fb)))

    if a.mark:
        for x, y in gap:
            px[x, y] = (0, 255, 0)
        im.save(a.mark)
    return 1 if gap else 0


def ranges(v):
    if not v:
        return "none"
    out, s, p = [], v[0], v[0]
    for x in v[1:]:
        if x != p + 1:
            out.append(f"{s}" if s == p else f"{s}-{p}")
            s = x
        p = x
    out.append(f"{s}" if s == p else f"{s}-{p}")
    return " ".join(out)


def edge_offsets(px, W, H, l, t, r, b, pad=12):
    """At each side's midpoint: 0 = the pixel just outside the frame is desktop and the frame's own
    edge pixel is window. -n = the frame's outermost n pixels are desktop (frame edge is empty).
    'touch' = the pixel just outside is not desktop (a neighbour touches, or the window paints outside
    its frame). 'screen' = the frame edge is the image edge."""
    ym, xm = (t + b) // 2, (l + r) // 2
    res = []
    for side in "ltrb":
        ox, oy, dx, dy = {"l": (l - 1, ym, 1, 0), "r": (r, ym, -1, 0), "t": (xm, t - 1, 0, 1), "b": (xm, b, 0, -1)}[side]
        if not (0 <= ox < W and 0 <= oy < H):
            res.append("screen")
            continue
        if not is_backdrop(px[ox, oy]):
            res.append("touch")
            continue
        n = 0
        x, y = ox + dx, oy + dy
        while n < pad and 0 <= x < W and 0 <= y < H and is_backdrop(px[x, y]):
            n += 1
            x, y = x + dx, y + dy
        res.append(-n)
    return res


if __name__ == "__main__":
    sys.exit(main())
