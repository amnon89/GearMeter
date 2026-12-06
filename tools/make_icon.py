#!/usr/bin/env python3
"""Draws the minimap button icon (#178): one bold glyph, a gauge dial with a needle, built to read at the
20px the minimap button uses. The addon icon (Media/GearMeter-icon.tga) is separate art and is not touched
here. Pure Python, no dependencies. Writes:
  Media/GearMeter-minimap.tga         128x128 uncompressed 32-bit TGA, top-left origin (the WoW client
                                      loads only BLP/TGA)
  art/GearMeter-minimap-1024.png  1024x1024 master
Run from anywhere: python tools/make_icon.py"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BG = (14, 18, 30)
GOLD = (255, 200, 40)
SS = 4  # supersampling per axis


def shade(u, v):
    """Colour at unit-square point (u, v), y down. Dark field, gold dial arc, gold needle, hub."""
    x, y = (u - 0.5) * 2, (v - 0.5) * 2          # -1..1
    r = math.hypot(x, y)
    ang = math.degrees(math.atan2(-y, x)) % 360  # 0 = east, counter-clockwise
    # dial arc: ring 0.58..0.86, open at the bottom (225 deg -> -45 deg sweep, gap 225..315)
    if 0.58 <= r <= 0.86 and not (225 < ang < 315):
        return GOLD
    # needle: from the hub toward the upper right (about 50 degrees), tapering
    t = x * math.cos(math.radians(50)) - y * math.sin(math.radians(50))   # along the needle
    s = x * math.sin(math.radians(50)) + y * math.cos(math.radians(50))   # across it
    if 0 <= t <= 0.72 and abs(s) <= 0.17 * (1 - t / 0.72) + 0.04:
        return GOLD
    if r <= 0.22:
        return GOLD
    return BG


def render(n):
    rows = []
    for j in range(n):
        row = []
        for i in range(n):
            acc = [0, 0, 0]
            for a in range(SS):
                for b in range(SS):
                    c = shade((i + (a + .5) / SS) / n, (j + (b + .5) / SS) / n)
                    for k in range(3):
                        acc[k] += c[k]
            row.append(tuple(round(v / (SS * SS)) for v in acc))
        rows.append(row)
    return rows


def write_tga(path, rows):
    n = len(rows)
    out = bytearray(18)
    out[2] = 2
    struct.pack_into("<HH", out, 12, n, n)
    out[16] = 32
    out[17] = 0x28  # 8 alpha bits, top-left origin
    for row in rows:
        for r, g, b in row:
            out += bytes((b, g, r, 255))
    with open(path, "wb") as f:
        f.write(out)


def write_png(path, rows):
    n = len(rows)
    raw = b"".join(b"\x00" + bytes(c for px in row for c in px) for row in rows)
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


if __name__ == "__main__":
    write_tga(os.path.join(ROOT, "Media", "GearMeter-minimap.tga"), render(128))
    SS = 2
    write_png(os.path.join(ROOT, "art", "GearMeter-minimap-1024.png"), render(1024))
    print("wrote Media/GearMeter-minimap.tga and art/GearMeter-minimap-1024.png")
