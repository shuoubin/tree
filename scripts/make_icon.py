#!/usr/bin/env python3
"""Generate the original 「树枝」 app icon (1024 master + .icns)."""
from __future__ import annotations

import math
import shutil
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
ICONSET = RESOURCES / "AppIcon.iconset"

SS = 2
SIZE = 1024
CANVAS = SIZE * SS


def bezier(p0, p1, p2, p3, steps=48):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        x = (1 - t) ** 3 * p0[0] + 3 * (1 - t) ** 2 * t * p1[0] + 3 * (1 - t) * t ** 2 * p2[0] + t ** 3 * p3[0]
        y = (1 - t) ** 3 * p0[1] + 3 * (1 - t) ** 2 * t * p1[1] + 3 * (1 - t) * t ** 2 * p2[1] + t ** 3 * p3[1]
        pts.append((x * SS, y * SS))
    return pts


def quadratic(p0, p1, p2, steps=28):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1]
        pts.append((x * SS, y * SS))
    return pts


def draw_tapered(draw, pts, w0, w1, fill):
    n = len(pts)
    for i in range(n - 1):
        t = (i + 0.5) / (n - 1)
        w = (w0 + (w1 - w0) * t) * SS
        p, q = pts[i], pts[i + 1]
        draw.line([p, q], fill=fill, width=max(1, int(round(w))))
        for x, y in (p, q):
            r = w / 2
            draw.ellipse((x - r, y - r, x + r, y + r), fill=fill)


def leaf_points(base, length, width, angle_deg, steps=20):
    angle = math.radians(angle_deg)
    ca, sa = math.cos(angle), math.sin(angle)
    top, bottom = [], []
    for i in range(steps + 1):
        s = i / steps
        # Leaf silhouette: wide near the base third, pointed tip.
        w = width * math.sin(math.pi * (s ** 0.82)) ** 0.85
        x = length * s
        top.append((x, -w))
        bottom.append((x, w))
    outline = top + list(reversed(bottom))
    out = []
    for x, y in outline:
        rx = x * ca - y * sa
        ry = x * sa + y * ca
        out.append(((base[0] + rx) * SS, (base[1] + ry) * SS))
    return out


def draw_leaf(draw, base, length, width, angle, fill, vein_color=None):
    pts = leaf_points(base, length, width, angle)
    draw.polygon(pts, fill=fill)
    if vein_color is not None:
        a = math.radians(angle)
        tip = (
            (base[0] + math.cos(a) * length * 0.82) * SS,
            (base[1] + math.sin(a) * length * 0.82) * SS,
        )
        start = (base[0] * SS, base[1] * SS)
        draw.line([start, tip], fill=vein_color, width=int(4 * SS))


def rounded_mask(size, box, radius):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle(box, radius=radius, fill=255)
    return mask


def make_master():
    # 1. Soft drop shadow on the transparent canvas.
    shadow_mask = Image.new("L", (CANVAS, CANVAS), 0)
    sd = ImageDraw.Draw(shadow_mask)
    box = (100 * SS, 100 * SS, 924 * SS, 924 * SS)
    sd.rounded_rectangle((box[0], box[1] + 30 * SS, box[2], box[3] + 30 * SS), radius=224 * SS, fill=255)
    shadow_mask = shadow_mask.filter(ImageFilter.GaussianBlur(38 * SS))
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (CANVAS, CANVAS), (8, 22, 15, 0))
    shadow.putalpha(shadow_mask.point(lambda v: int(v * 0.38)))
    canvas.alpha_composite(shadow)

    # 2. Green gradient squircle background.
    width = (924 - 100) * SS
    grad = Image.new("RGBA", (width, width), (0, 0, 0, 255))
    gp = grad.load()
    c_top = (63, 128, 96)
    c_bottom = (20, 57, 42)
    for y in range(width):
        ty = y / (width - 1)
        for x in range(width):
            tx = x / (width - 1)
            # Diagonal blend plus a soft warm glow in the upper-left.
            t = max(0.0, min(1.0, ty * 0.82 + tx * 0.18))
            r = int(c_top[0] + (c_bottom[0] - c_top[0]) * t)
            g = int(c_top[1] + (c_bottom[1] - c_top[1]) * t)
            b = int(c_top[2] + (c_bottom[2] - c_top[2]) * t)
            gx = (tx - 0.28) / 0.72
            gy = (ty - 0.18) / 0.72
            glow = max(0.0, 1.0 - math.sqrt(gx * gx + gy * gy)) ** 2 * 0.20
            r = min(255, int(r + (236 - r) * glow))
            g = min(255, int(g + (245 - g) * glow))
            b = min(255, int(b + (218 - b) * glow))
            gp[x, y] = (r, g, b, 255)

    mask = rounded_mask(CANVAS, box, 224 * SS)
    bg = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    bg.paste(grad, (100 * SS, 100 * SS), mask.crop(box))
    bg.putalpha(mask)
    canvas.alpha_composite(bg)

    # 3. Subtle inner border and a faint halo ring.
    d = ImageDraw.Draw(canvas, "RGBA")
    d.rounded_rectangle(
        (112 * SS, 112 * SS, 912 * SS, 912 * SS),
        radius=214 * SS,
        outline=(255, 255, 255, 28),
        width=3 * SS,
    )
    cream = (248, 243, 229, 255)
    sage = (186, 220, 188, 255)
    light_sage = (214, 235, 210, 255)
    gold = (240, 207, 142, 255)
    vein = (43, 91, 66, 110)

    # 4. Tree: trunk and branches.
    stem = bezier((512, 802), (428, 650), (622, 430), (530, 268))
    draw_tapered(d, stem, 38, 20, cream)

    branch_specs = [
        # start t, control, end, leaf angle, leaf length, leaf width, leaf colour
        (0.22, (392, 630), (312, 556), -154, 150, 74, sage),
        (0.42, (646, 548), (742, 466), -28, 164, 80, light_sage),
        (0.62, (458, 425), (360, 346), -150, 142, 70, gold),
        (0.79, (635, 342), (704, 274), -34, 144, 70, sage),
    ]

    def stem_at(t):
        idx = int(round(t * (len(stem) - 1)))
        return (stem[idx][0] / SS, stem[idx][1] / SS)

    for t, ctrl, end, angle, leaf_len, leaf_w, colour in branch_specs:
        start = stem_at(t)
        branch = quadratic(start, ctrl, end)
        draw_tapered(d, branch, 22, 9, cream)
        draw_leaf(d, end, leaf_len, leaf_w, angle, colour, vein)
        # A smaller companion leaf gives each branch a fuller silhouette.
        companion_angle = angle + (44 if angle < -90 else -44)
        inner = (start[0] + (end[0] - start[0]) * 0.48, start[1] + (end[1] - start[1]) * 0.48)
        draw_leaf(d, inner, leaf_len * 0.56, leaf_w * 0.52, companion_angle, colour if colour != gold else light_sage, vein)

    # 5. Crown leaf at the growing tip.
    draw_leaf(d, (536, 284), 148, 74, -80, gold, vein)
    draw_leaf(d, (520, 310), 108, 54, -142, light_sage, vein)

    # 6. Seed mound at the base.
    d.ellipse((474 * SS, 804 * SS, 548 * SS, 832 * SS), fill=cream)
    d.ellipse((488 * SS, 792 * SS, 526 * SS, 812 * SS), fill=(248, 243, 229, 220))

    # 7. A couple of quiet gold seeds in the air.
    d.ellipse((742 * SS, 212 * SS, 766 * SS, 236 * SS), fill=(240, 207, 142, 150))
    d.ellipse((686 * SS, 160 * SS, 700 * SS, 174 * SS), fill=(240, 207, 142, 100))

    master = canvas.resize((SIZE, SIZE), Image.LANCZOS)
    return master


def main():
    RESOURCES.mkdir(parents=True, exist_ok=True)
    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    ICONSET.mkdir(parents=True)

    master = make_master()
    master.save(RESOURCES / "AppIcon-1024.png")

    sizes = {
        "icon_16x16.png": 16,
        "icon_16x16@2x.png": 32,
        "icon_32x32.png": 32,
        "icon_32x32@2x.png": 64,
        "icon_128x128.png": 128,
        "icon_128x128@2x.png": 256,
        "icon_256x256.png": 256,
        "icon_256x256@2x.png": 512,
        "icon_512x512.png": 512,
        "icon_512x512@2x.png": 1024,
    }
    for name, px in sizes.items():
        master.resize((px, px), Image.LANCZOS).save(ICONSET / name)

    subprocess.run(
        ["iconutil", "-c", "icns", str(ICONSET), "-o", str(RESOURCES / "AppIcon.icns")],
        check=True,
    )
    shutil.rmtree(ICONSET)
    print("Wrote", RESOURCES / "AppIcon.icns")
    print("Wrote", RESOURCES / "AppIcon-1024.png")


if __name__ == "__main__":
    main()
