#!/usr/bin/env python3
"""Draws the Orca Needs You app icon: a white ringing bell on an orange rounded tile.

Writes the PNGs of App/AppIcon.xcassets/AppIcon.appiconset (the source art) and a temporary
App/AppIcon.iconset folder, from which the bundle's App/AppIcon.icns is made. Standard library
only: every shape is a signed distance, so edges are anti-aliased at each size.

Usage, from the repository root:
  python3 scripts/make-app-icon.py
  iconutil -c icns App/AppIcon.iconset -o App/AppIcon.icns
  rm -r App/AppIcon.iconset
"""

import json
import math
import os
import struct
import zlib

ORANGE = (0xFF, 0x9F, 0x0A)
WHITE = (0xFF, 0xFF, 0xFF)
CANVAS = 1024.0


def rounded_rect(px, py, x0, y0, x1, y1, r):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hx, hy = (x1 - x0) / 2 - r, (y1 - y0) / 2 - r
    qx, qy = abs(px - cx) - hx, abs(py - cy) - hy
    outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
    return outside + min(max(qx, qy), 0.0) - r


def circle(px, py, cx, cy, r):
    return math.hypot(px - cx, py - cy) - r


def arc(px, py, cx, cy, radius, width, half_angle, left):
    """A stroked arc with round caps, opening to the left or the right."""
    dx, dy = px - cx, py - cy
    angle = math.atan2(dy, -dx if left else dx)
    if abs(angle) <= half_angle:
        return abs(math.hypot(dx, dy) - radius) - width / 2
    ends = []
    for a in (half_angle, -half_angle):
        ex = cx + (-1 if left else 1) * radius * math.cos(a)
        ey = cy + radius * math.sin(a)
        ends.append(math.hypot(px - ex, py - ey))
    return min(ends) - width / 2


WAVE = math.radians(25)
SHOULDER_Y, MOUTH_Y, RADIUS, FLARE = 470.0, 650.0, 140.0, 70.0


def skirt(px, py):
    """The bell below its dome: as wide as the dome at the shoulder, flaring to the mouth."""
    t = (py - SHOULDER_Y) / (MOUTH_Y - SHOULDER_Y)
    t = max(0.0, min(1.0, t))
    half_width = RADIUS + FLARE * t * t
    slope = 2 * FLARE * t / (MOUTH_Y - SHOULDER_Y)
    side = (abs(px - 512) - half_width) / math.sqrt(1 + slope * slope)
    return max(side, py - MOUTH_Y, SHOULDER_Y - py)


def bell(px, py):
    """The ringing bell (white), in 1024-point canvas coordinates, y down."""
    shapes = [
        circle(px, py, 512, SHOULDER_Y, RADIUS),       # dome
        skirt(px, py),                                 # flared body
        rounded_rect(px, py, 276, 632, 748, 680, 24),  # lip
        circle(px, py, 512, 318, 26),                  # knob
        circle(px, py, 512, 724, 46),                  # clapper
    ]
    for left in (True, False):
        shapes.append(arc(px, py, 512, 480, 272, 40, WAVE, left))
        shapes.append(arc(px, py, 512, 480, 352, 40, WAVE, left))
    return min(shapes)


def coverage(distance, pixel):
    """Distance in canvas points to pixel coverage at this size."""
    return max(0.0, min(1.0, 0.5 - distance / pixel))


def render(size):
    pixel = CANVAS / size
    rows = []
    for y in range(size):
        row = bytearray([0])  # PNG filter: none
        py = (y + 0.5) * pixel
        for x in range(size):
            px = (x + 0.5) * pixel
            tile = coverage(rounded_rect(px, py, 100, 100, 924, 924, 185), pixel)
            if tile == 0.0:
                row += b"\x00\x00\x00\x00"
                continue
            white = coverage(bell(px, py), pixel)
            rgb = [round(o + (w - o) * white) for o, w in zip(ORANGE, WHITE)]
            row += bytes(rgb + [round(tile * 255)])
        rows.append(bytes(row))
    return png(size, b"".join(rows))


def png(size, raw):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


# macOS app icon slots: (points, scale).
SLOTS = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]


def main():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App")
    appiconset = os.path.join(root, "AppIcon.xcassets", "AppIcon.appiconset")
    iconset = os.path.join(root, "AppIcon.iconset")
    os.makedirs(appiconset, exist_ok=True)
    os.makedirs(iconset, exist_ok=True)

    rendered = {}
    images = []
    for points, scale in SLOTS:
        pixels = points * scale
        if pixels not in rendered:
            rendered[pixels] = render(pixels)
        suffix = "" if scale == 1 else "@2x"
        name = f"icon_{points}x{points}{suffix}.png"
        for folder in (appiconset, iconset):
            with open(os.path.join(folder, name), "wb") as out:
                out.write(rendered[pixels])
        images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{points}x{points}"})

    with open(os.path.join(appiconset, "Contents.json"), "w") as out:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, out, indent=2)
        out.write("\n")
    with open(os.path.join(root, "AppIcon.xcassets", "Contents.json"), "w") as out:
        json.dump({"info": {"author": "xcode", "version": 1}}, out, indent=2)
        out.write("\n")


if __name__ == "__main__":
    main()
