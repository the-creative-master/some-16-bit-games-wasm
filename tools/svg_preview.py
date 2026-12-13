#!/usr/bin/env python3
"""Rasterize rect-only pixel-art SVGs to PNG for quick visual QA.

Supports exactly what the game's hand-authored sprite SVGs use: <svg> with a
viewBox, nested <g fill="..."> and <rect x y width height fill="#hex">.
No third-party dependencies (stdlib zlib only).

Usage:
    python3 tools/svg_preview.py flappy/assets/bird.svg --out /tmp/bird.png --scale 8
"""

from __future__ import annotations

import argparse
import struct
import sys
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path

SVG_NS = "{http://www.w3.org/2000/svg}"


def hex_color(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    if len(value) == 3:
        value = "".join(ch * 2 for ch in value)
    if len(value) != 6:
        raise ValueError(f"unsupported color: {value}")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def collect_rects(node: ET.Element, inherited_fill: str, out: list) -> None:
    fill = node.get("fill", inherited_fill)
    if node.tag == f"{SVG_NS}rect":
        out.append(
            (
                float(node.get("x", 0)),
                float(node.get("y", 0)),
                float(node.get("width", 0)),
                float(node.get("height", 0)),
                fill,
            )
        )
    for child in node:
        collect_rects(child, fill, out)


def write_png(path: Path, width: int, height: int, pixels: bytearray) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = b"".join(b"\x00" + bytes(pixels[y * width * 4 : (y + 1) * width * 4]) for y in range(height))
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("svg", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--scale", type=float, default=1.0)
    parser.add_argument("--bg", default=None, help="background hex color, e.g. 62b9eb")
    args = parser.parse_args()

    root = ET.fromstring(args.svg.read_text(encoding="utf-8"))
    if root.tag != f"{SVG_NS}svg":
        print("error: not an SVG file", file=sys.stderr)
        return 1
    view_box = [float(v) for v in root.get("viewBox", "").split()]
    if len(view_box) != 4:
        print("error: SVG needs a viewBox", file=sys.stderr)
        return 1
    _, _, vb_w, vb_h = view_box

    rects = []
    collect_rects(root, "#000000", rects)

    scale = args.scale
    width, height = max(1, round(vb_w * scale)), max(1, round(vb_h * scale))
    bg = hex_color(args.bg) if args.bg else None
    pixels = bytearray()
    for _ in range(width * height):
        pixels += bytes(bg) + b"\xff" if bg else b"\x00\x00\x00\x00"

    def put(px: int, py: int, rgb) -> None:
        if 0 <= px < width and 0 <= py < height:
            i = (py * width + px) * 4
            pixels[i : i + 4] = bytes(rgb) + b"\xff"

    for rx, ry, rw, rh, fill in rects:
        if fill in ("none", None):
            continue
        rgb = hex_color(fill)
        x0, y0 = round((rx - view_box[0]) * scale), round((ry - view_box[1]) * scale)
        x1, y1 = round((rx + rw - view_box[0]) * scale), round((ry + rh - view_box[1]) * scale)
        for py in range(y0, y1):
            for px in range(x0, x1):
                put(px, py, rgb)

    write_png(args.out, width, height, pixels)
    print(f"wrote {args.out} ({width}x{height}, {len(rects)} rects)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
