#!/usr/bin/env python3
"""Contact sheets of enlarged seam crops for the multi-window layout screenshots.

usage: test/seamsheet.py <dir with <tag>-split-<case>.png> <tag> <workW> <workH> <outdir>
For every layout case, every shared edge between places and every work-area edge: a 16 x 16 px crop centred
on the edge (at 1/4, 1/2 and 3/4 of its length), enlarged 10x, labelled. Pure desktop pixels (magenta shade
with green <= 4) are outlined in yellow so a one-pixel line cannot hide.
"""
import sys, os
from PIL import Image, ImageDraw

src, tag, W, H, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
os.makedirs(out, exist_ok=True)

PLACES = {
    "TopBottom": [(1, 2, 1, 1, 1, 1), (1, 2, 1, 2, 1, 1)],
    "LeftRight": [(2, 1, 1, 1, 1, 1), (2, 1, 2, 1, 1, 1)],
    "ThreeColumns": [(3, 1, 1, 1, 1, 1), (3, 1, 2, 1, 1, 1), (3, 1, 3, 1, 1, 1)],
    "FourWay": [(2, 2, 1, 1, 1, 1), (2, 2, 2, 1, 1, 1), (2, 2, 1, 2, 1, 1), (2, 2, 2, 2, 1, 1)],
    "WideCenter": [(4, 1, 2, 1, 2, 1), (4, 1, 1, 1, 1, 1), (4, 1, 4, 1, 1, 1)],
    "SixWay": [(3, 2, c, r, 1, 1) for r in (1, 2) for c in (1, 2, 3)],
}


def cell(p):
    cols, rows, c, r, cs, rs = p
    X = lambda i: (i * W) // cols
    Y = lambda i: (i * H) // rows
    return X(c - 1), Y(r - 1), X(c - 1 + cs), Y(r - 1 + rs)


def edges(name):
    cells = [cell(p) for p in PLACES[name]]
    seen, out_ = set(), []
    for (l, t, r, b) in cells:
        for (l2, t2, r2, b2) in cells:
            if r == l2 and min(b, b2) > max(t, t2):
                out_.append(("v", r, max(t, t2), min(b, b2), "seam"))
            if b == t2 and min(r, r2) > max(l, l2):
                out_.append(("h", b, max(l, l2), min(r, r2), "seam"))
        if l == 0: out_.append(("v", 0, t, b, "left edge"))
        if r == W: out_.append(("v", W, t, b, "right edge"))
        if t == 0: out_.append(("h", 0, l, r, "top edge"))
        if b == H: out_.append(("h", H, l, r, "bottom edge"))
    res = []
    for e in out_:
        if e[:4] not in seen:
            seen.add(e[:4]); res.append(e)
    return res


def desktop(px):
    r, g, b = px[:3]
    return g <= 4 and abs(r - b) <= 12 and r >= 40


Z, S = 10, 16
for case in sorted(os.listdir(src)):
    if not case.startswith(tag + "-split-") or not case.endswith(".png") or case.endswith("-green.png"):
        continue
    stem = case[len(tag + "-split-"):-4]
    name = stem.split("-")[0]
    if name not in PLACES:
        continue
    im = Image.open(os.path.join(src, case)).convert("RGB")
    crops = []
    for (axis, pos, lo, hi, kind) in edges(name):
        for frac in (0.25, 0.5, 0.75):
            m = int(lo + (hi - lo) * frac)
            cx, cy = (pos, m) if axis == "v" else (m, pos)
            box = (cx - S // 2, cy - S // 2, cx + S // 2, cy + S // 2)
            c = im.crop(box).resize((S * Z, S * Z), Image.NEAREST)
            d = ImageDraw.Draw(c)
            nd = 0
            for y in range(S):
                for x in range(S):
                    X, Y = box[0] + x, box[1] + y
                    if 0 <= X < im.width and 0 <= Y < im.height and desktop(im.getpixel((X, Y))):
                        nd += 1
                        d.rectangle([x * Z, y * Z, x * Z + Z - 1, y * Z + Z - 1], outline=(255, 255, 0))
            label = f"{kind} {axis}={pos} at {m}: {nd} desktop px"
            crops.append((c, label))
    cols = 6
    rows = (len(crops) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (S * Z + 10) + 10, rows * (S * Z + 30) + 40), (255, 255, 255))
    d = ImageDraw.Draw(sheet)
    d.text((10, 10), f"{tag} {stem}: 16x16 px around each seam and work-area edge, 10x (yellow = pure desktop)", fill=(0, 0, 0))
    for i, (c, label) in enumerate(crops):
        x, y = 10 + (i % cols) * (S * Z + 10), 40 + (i // cols) * (S * Z + 30)
        sheet.paste(c, (x, y))
        d.text((x, y + S * Z + 4), label, fill=(0, 0, 0))
    sheet.save(os.path.join(out, f"{tag}-{stem}-seams.png"))
    print(f"{tag}-{stem}-seams.png", len(crops), "crops")
