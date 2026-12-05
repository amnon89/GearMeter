#!/usr/bin/env python3
"""Converts the three tooltip gauge PNGs (red/gold/green on white) into Media/GearMeter-{upgrade,keep,keep-green}.tga:
32x32 uncompressed (tooltip text-icon size; the client has no mipmaps, so a 128px source aliases at 14-16px) 32-bit TGA, top-left origin, glyph colour kept, alpha recovered from distance to white.
Usage: python tools/make_gauge_icons.py upgrade.png keep.png keep-green.png   (needs Pillow)"""
import os, struct, sys
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
N, PAD = 32, 0.02
DILATE = 11  # odd kernel size at source resolution


def convert(src, dst):
    im = Image.open(src).convert("RGBA")
    bg = Image.new("RGBA", im.size, (255, 255, 255, 255))
    im = Image.alpha_composite(bg, im).convert("RGB")
    px = im.load(); w, h = im.size
    # glyph colour = the darkest-channel-sum pixel mode: take the most saturated solid pixel
    cnt = {}
    for y in range(0, h, 3):
        for x in range(0, w, 3):
            p = px[x, y]
            if sum(p) < 600:
                cnt[p] = cnt.get(p, 0) + 1
    col = max(cnt, key=cnt.get)
    ch = max(range(3), key=lambda k: 255 - col[k])
    alpha = Image.new("L", im.size)
    ap = alpha.load()
    for y in range(h):
        for x in range(w):
            a = (255 - px[x, y][ch]) / (255 - col[ch])
            ap[x, y] = max(0, min(255, round(a * 255)))
    alpha = alpha.filter(ImageFilter.MaxFilter(DILATE))  # thicken strokes so they survive 16px
    box = alpha.point(lambda v: 255 if v > 40 else 0).getbbox()
    alpha = alpha.crop(box)
    cw, chh = alpha.size
    side = max(cw, chh); inner = round(N * (1 - 2 * PAD)); s = inner / side
    alpha = alpha.resize((max(1, round(cw * s)), max(1, round(chh * s))), Image.LANCZOS)
    canvas = Image.new("L", (N, N), 0)
    canvas.paste(alpha, ((N - alpha.size[0]) // 2, (N - alpha.size[1]) // 2))
    out = bytearray(18); out[2] = 2
    struct.pack_into("<HH", out, 12, N, N); out[16] = 32; out[17] = 0x28
    cp = canvas.load()
    for y in range(N):
        for x in range(N):
            out += bytes((col[2], col[1], col[0], cp[x, y]))
    open(dst, "wb").write(out)
    print(os.path.basename(dst), "#%02X%02X%02X" % col)


if __name__ == "__main__":
    names = ("GearMeter-upgrade", "GearMeter-keep", "GearMeter-keep-green")
    for src, n in zip(sys.argv[1:4], names):
        convert(src, os.path.join(ROOT, "Media", n + ".tga"))
