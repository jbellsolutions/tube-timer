#!/usr/bin/env python3
"""Draws the 1024x1024 iPhone app icon (pixel chicken over lava, same art as app/icon.swift). No dependencies."""
import struct, sys, zlib

S = 1024
rows = ["......WWWW....", "......WWKW....", "......WWWWOO..", "......WWWWRR..", ".WW...WWWW....", "WWWWWWWWWW....",
        "WWwwwWWWWW....", "WWwwwWWWWW....", "WWWwwWWWWW....", ".WWWWWWWWW....", "..WWWWWWW.....", "....Y..Y......",
        "...YY.YY......"]
col = {"W": (255, 255, 255), "w": (204, 204, 204), "K": (0, 0, 0), "O": (255, 158, 0), "R": (224, 26, 26), "Y": (245, 196, 0)}
px = 56
ox, oy = (S - 12 * px) // 2 - px // 2, 150

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

img = []
for y in range(S):
    row = []
    lava = y >= S - 230
    for x in range(S):
        if lava:
            t = (y - (S - 230)) / 230
            c = lerp((255, 192, 0), (255, 69, 0), t)
            if ((x + (y // 40) * 20) // 70) % 4 == 3: c = lerp(c, (224, 40, 0), 0.6)
        else:
            c = lerp((115, 26, 140), (41, 13, 77), y / (S - 230))
        row.append(c)
    img.append(row)
for gy, r in enumerate(rows):
    for gx, ch in enumerate(r):
        if ch in col:
            for y in range(oy + gy * px, oy + (gy + 1) * px):
                for x in range(ox + gx * px, ox + (gx + 1) * px):
                    img[y][x] = col[ch]

raw = b"".join(b"\x00" + bytes(v for p in row for v in p) for row in img)
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
open(sys.argv[1], "wb").write(png)
