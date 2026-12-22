#!/usr/bin/env python3
"""Pixel-render the official NixOS snowflake logo geometry on a coarse square grid.

Source geometry: NixOS/nixos-artwork master
  logo/nix-snowflake-white.svg   (6 arm polygons, shape)
  logo/nix-snowflake-colours.svg (light/dark alternating arm assignment)
Both files are CC-BY 4.0, logo originally by Simon Frankau, revised by
Tim Cuthbertson. See NOTES.md.

No arm shape is invented: each grid cell is filled when its centre falls inside
one of the six arm polygons from the official SVG. The two tones map the
official light/dark arm alternation onto the fastfetch sage/teal pair.

Usage:
  python3 gen_flake.py --cols 47 --cell 6 --out flake.svg
  python3 gen_flake.py --cols 47 --cell 6 --metrics metrics.json
"""
import argparse
import json
import math
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE / "flake-source"
WHITE_SVG = SRC / "nix-snowflake-white.svg"
COLOURS_SVG = SRC / "nix-snowflake-colours.svg"

TEAL = "#7daea3"  # gruvbox-material-dark-hard base0D, fastfetch teal
SAGE = "#89b482"  # gruvbox-material-dark-hard base0C, fastfetch sage


# --- minimal SVG affine + path parsing -------------------------------------
def mat_mul(A, B):
    a1, b1, c1, d1, e1, f1 = A
    a2, b2, c2, d2, e2, f2 = B
    return (
        a1 * a2 + c1 * b2,
        b1 * a2 + d1 * b2,
        a1 * c2 + c1 * d2,
        b1 * c2 + d1 * d2,
        a1 * e2 + c1 * f2 + e1,
        b1 * e2 + d1 * f2 + f1,
    )


def parse_transform(s):
    M = (1, 0, 0, 1, 0, 0)
    if not s:
        return M
    for fn, args in re.findall(r"(\w+)\s*\(([^)]*)\)", s):
        vals = [float(x) for x in re.split(r"[,\s]+", args.strip()) if x]
        if fn == "translate":
            m = (1, 0, 0, 1, vals[0], vals[1] if len(vals) > 1 else 0)
        elif fn == "matrix":
            m = tuple(vals)
        elif fn == "rotate":
            a = math.radians(vals[0])
            c, sn = math.cos(a), math.sin(a)
            if len(vals) == 3:
                cx, cy = vals[1], vals[2]
                m = (c, sn, -sn, c, cx - c * cx + sn * cy, cy - sn * cx - c * cy)
            else:
                m = (c, sn, -sn, c, 0, 0)
        else:
            raise ValueError(f"unsupported transform {fn}")
        M = mat_mul(M, m)
    return M


def apply(M, p):
    a, b, c, d, e, f = M
    x, y = p
    return (a * x + c * y + e, b * x + d * y + f)


def parse_path(d):
    toks = re.findall(r"[a-zA-Z]|-?\d*\.?\d+(?:e-?\d+)?", d)
    i = 0
    cmd = None
    pts = []
    cur = (0.0, 0.0)
    while i < len(toks):
        t = toks[i]
        if t.isalpha():
            cmd = t
            i += 1
            if cmd in "zZ":
                break
            continue
        x = float(toks[i])
        y = float(toks[i + 1])
        i += 2
        if cmd in "mM":
            cur = (cur[0] + x, cur[1] + y) if cmd == "m" else (x, y)
            pts.append(cur)
            cmd = "l" if cmd == "m" else "L"
        elif cmd in "lL":
            cur = (cur[0] + x, cur[1] + y) if cmd == "l" else (x, y)
            pts.append(cur)
        else:
            raise ValueError(f"unsupported path cmd {cmd}")
    return pts


def extract_arms(svg_file):
    """Return [(polygon, tone_key)] where tone_key is gradient id or None."""
    tree = ET.parse(svg_file)
    root = tree.getroot()
    polys = []
    defs = {}
    fills = {}

    def walk(el, M, fill=None):
        tag = el.tag.split("}")[-1]
        M2 = mat_mul(M, parse_transform(el.get("transform")))
        style = el.get("style", "")
        m = re.search(r"fill:url\(#([^)]+)\)", style)
        fill2 = m.group(1) if m else fill
        if tag == "path" and el.get("id"):
            defs[el.get("id")] = parse_path(el.get("d"))
            fills[el.get("id")] = fill2
            polys.append(([apply(M2, p) for p in defs[el.get("id")]], fill2))
        if tag == "use":
            href = el.get("{http://www.w3.org/1999/xlink}href").lstrip("#")
            polys.append(([apply(M2, p) for p in defs[href]], fill2 or fills.get(href)))
        for ch in el:
            walk(ch, M2, fill2)

    walk(root, (1, 0, 0, 1, 0, 0))
    return polys


def bbox_of(polys):
    xs = [x for pl, _ in polys for x, y in pl]
    ys = [y for pl, _ in polys for x, y in pl]
    return min(xs), max(xs), min(ys), max(ys)


def poly_centroid(pl):
    xs = [x for x, y in pl]
    ys = [y for x, y in pl]
    return ((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2)


def point_in_poly(x, y, pl):
    inside = False
    n = len(pl)
    j = n - 1
    for i in range(n):
        xi, yi = pl[i]
        xj, yj = pl[j]
        if (yi > y) != (yj > y):
            xint = (xj - xi) * (y - yi) / (yj - yi) + xi
            if x < xint:
                inside = not inside
        j = i
    return inside


def load_geometry():
    white = extract_arms(WHITE_SVG)
    if len(white) != 6:
        raise SystemExit(f"expected 6 arm polygons in {WHITE_SVG}, got {len(white)}")
    wx0, wx1, wy0, wy1 = bbox_of(white)
    wcx, wcy = (wx0 + wx1) / 2, (wy0 + wy1) / 2
    white_cent = []
    for pl, _ in white:
        mx, my = poly_centroid(pl)
        white_cent.append((math.degrees(math.atan2(my - wcy, mx - wcx)) % 360, pl))

    colours = extract_arms(COLOURS_SVG)
    cx0, cx1, cy0, cy1 = bbox_of(colours)
    ccx, ccy = (cx0 + cx1) / 2, (cy0 + cy1) / 2
    tone_by_angle = {}
    for pl, fill in colours:
        mx, my = poly_centroid(pl)
        ang = math.degrees(math.atan2(my - ccy, mx - ccx)) % 360
        # light gradient 4328 (#7ebae4 family), dark gradient 4330 (#5277c3 family)
        tone = "light" if fill == "linearGradient4328" else "dark"
        # The colours file draws one light arm underneath a dark arm at the same
        # angle (draw order); the later polygon is the visible tone, so overwrite.
        tone_by_angle[round(ang, 1)] = tone

    arms = []
    for ang, pl in white_cent:
        match = None
        for a, tone in tone_by_angle.items():
            diff = abs((ang - a + 180) % 360 - 180)
            if diff < 1.0:
                match = tone
        if match is None:
            raise SystemExit(f"no tone match for white arm angle {ang}")
        arms.append((pl, match, ang))
    arms.sort(key=lambda t: t[2])
    return arms, (wx0, wx1, wy0, wy1)


def build_grid(cols, cell):
    arms, (x0, x1, y0, y1) = load_geometry()
    step = (x1 - x0) / cols
    rows = round((y1 - y0) / step)
    yoff = y0 - (rows * step - (y1 - y0)) / 2
    grid = [[None] * cols for _ in range(rows)]  # None | 'light' | 'dark'
    overlap_cells = 0
    for j in range(rows):
        cy = yoff + (j + 0.5) * step
        for i in range(cols):
            cx = x0 + (i + 0.5) * step
            hits = [tone for pl, tone, _ in arms if point_in_poly(cx, cy, pl)]
            if len(hits) > 1:
                overlap_cells += 1
            if hits:
                # deterministic on the rare seam: first in sorted angular order
                grid[j][i] = hits[0]
    meta = dict(cols=cols, rows=rows, cell=cell, step=step, bbox=[x0, x1, y0, y1], overlap_cells=overlap_cells)
    return grid, arms, meta


def coverage_metrics(grid, arm_polys, meta, samples=24):
    """Compare filled cell squares with exact vector coverage (subsampled)."""
    arms, (x0, x1, y0, y1) = arm_polys, meta["bbox"]
    step = meta["step"]
    rows, cols = meta["rows"], meta["cols"]
    yoff = y0 - (rows * step - (y1 - y0)) / 2
    inter = union = filled_area = vec_area = 0.0
    tone_inter = {"light": 0.0, "dark": 0.0}
    tone_union = {"light": 0.0, "dark": 0.0}
    for j in range(rows):
        for i in range(cols):
            fill = grid[j][i]
            c = {t: 0 for t in ("light", "dark")}
            for sy in range(samples):
                py = yoff + (j + (sy + 0.5) / samples) * step
                for sx in range(samples):
                    px = x0 + (i + (sx + 0.5) / samples) * step
                    for pl, tone, _ in arms:
                        if point_in_poly(px, py, pl):
                            c[tone] += 1
                            break
            tot = samples * samples
            cov = (c["light"] + c["dark"]) / tot
            if fill:
                inter += cov
                union += 1.0
                filled_area += 1.0
                tone_inter[fill] += c[fill] / tot
                tone_union[fill] += 1.0
                other = "dark" if fill == "light" else "light"
                tone_union[other] += c[other] / tot
            else:
                union += cov
                for t in ("light", "dark"):
                    tone_union[t] += c[t] / tot
            vec_area += cov
    return dict(
        iou=round(inter / union, 4),
        pixel_coverage_of_vector=round(filled_area / vec_area, 4),
        filled_cells=int(filled_area),
        vector_area_cells=round(vec_area, 1),
        tone_iou={t: round(tone_inter[t] / tone_union[t], 4) for t in ("light", "dark")},
    )


def grid_to_svg(grid, cell, tone_a=TEAL, tone_b=SAGE, aria=True):
    rows = len(grid)
    cols = len(grid[0])
    w, h = cols * cell, rows * cell
    # merge horizontal runs per row into one path per tone
    paths = {"light": [], "dark": []}
    for j in range(rows):
        i = 0
        while i < cols:
            t = grid[j][i]
            if t is None:
                i += 1
                continue
            k = i
            while k < cols and grid[j][k] == t:
                k += 1
            x, y, rw = i * cell, j * cell, (k - i) * cell
            paths[t].append(f"M{x} {y}h{rw}v{cell}h-{rw}z")
            i = k
    fills = {"light": tone_a, "dark": tone_b}
    fillname = {"light": "teal", "dark": "sage"}
    out = []
    label = ' role="img" aria-label="Pixelated NixOS snowflake"' if aria else ' aria-hidden="true"'
    out.append(f'<svg class="flake" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" shape-rendering="crispEdges"{label}>')
    for t in ("dark", "light"):
        if paths[t]:
            out.append(f'  <path class="flake-{fillname[t]}" fill="{fills[t]}" d="{"".join(paths[t])}"/>')
    out.append("</svg>")
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cols", type=int, default=47)
    ap.add_argument("--cell", type=int, default=6)
    ap.add_argument("--out", help="write SVG here (or - for stdout)")
    ap.add_argument("--metrics", help="write metrics JSON here")
    args = ap.parse_args()
    grid, arms, meta = build_grid(args.cols, args.cell)
    metrics = coverage_metrics(grid, arms, meta)
    metrics["grid"] = dict(cols=meta["cols"], rows=meta["rows"], cell=meta["cell"], overlap_cells=meta["overlap_cells"])
    metrics["arms"] = [(round(ang, 1), tone) for _, tone, ang in arms]
    svg = grid_to_svg(grid, args.cell)
    if args.metrics == "-":
        print(json.dumps(metrics))
    elif args.metrics:
        Path(args.metrics).write_text(json.dumps(metrics, indent=2) + "\n")
    if args.out == "-":
        print(svg)
    elif args.out:
        Path(args.out).write_text(svg + "\n")
    if args.metrics != "-":
        print(json.dumps(metrics), file=sys.stderr)


if __name__ == "__main__":
    main()
