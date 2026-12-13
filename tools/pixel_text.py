#!/usr/bin/env python3
"""Render uppercase text as a chunky 5x7 pixel-art SVG (with a block shadow).

Usage:
    python3 tools/pixel_text.py "16-BIT WASM GAMES" --out assets/menu-title.svg
    python3 tools/pixel_text.py "HELLO" --out /tmp/hello.svg --color 83f0b2 --scale 8
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

# Classic 5x7 bitmap font, top row first. "X" marks a filled pixel.
FONT: dict[str, list[str]] = {
    "A": [".XXX.", "X...X", "X...X", "XXXXX", "X...X", "X...X", "X...X"],
    "B": ["XXXX.", "X...X", "X...X", "XXXX.", "X...X", "X...X", "XXXX."],
    "C": [".XXX.", "X...X", "X....", "X....", "X....", "X...X", ".XXX."],
    "D": ["XXXX.", "X...X", "X...X", "X...X", "X...X", "X...X", "XXXX."],
    "E": ["XXXXX", "X....", "X....", "XXXX.", "X....", "X....", "XXXXX"],
    "F": ["XXXXX", "X....", "X....", "XXXX.", "X....", "X....", "X...."],
    "G": [".XXX.", "X...X", "X....", "X.XXX", "X...X", "X...X", ".XXX."],
    "H": ["X...X", "X...X", "X...X", "XXXXX", "X...X", "X...X", "X...X"],
    "I": ["XXXXX", "..X..", "..X..", "..X..", "..X..", "..X..", "XXXXX"],
    "J": ["..XXX", "...X.", "...X.", "...X.", "...X.", "X..X.", ".XX.."],
    "K": ["X...X", "X..X.", "X.X..", "XX...", "X.X..", "X..X.", "X...X"],
    "L": ["X....", "X....", "X....", "X....", "X....", "X....", "XXXXX"],
    "M": ["X...X", "XX.XX", "X.X.X", "X.X.X", "X...X", "X...X", "X...X"],
    "N": ["X...X", "XX..X", "X.X.X", "X..XX", "X...X", "X...X", "X...X"],
    "O": [".XXX.", "X...X", "X...X", "X...X", "X...X", "X...X", ".XXX."],
    "P": ["XXXX.", "X...X", "X...X", "XXXX.", "X....", "X....", "X...."],
    "Q": [".XXX.", "X...X", "X...X", "X...X", "X.X.X", "X..X.", ".XX.X"],
    "R": ["XXXX.", "X...X", "X...X", "XXXX.", "X.X..", "X..X.", "X...X"],
    "S": [".XXXX", "X....", "X....", ".XXX.", "....X", "....X", "XXXX."],
    "T": ["XXXXX", "..X..", "..X..", "..X..", "..X..", "..X..", "..X.."],
    "U": ["X...X", "X...X", "X...X", "X...X", "X...X", "X...X", ".XXX."],
    "V": ["X...X", "X...X", "X...X", "X...X", "X...X", ".X.X.", "..X.."],
    "W": ["X...X", "X...X", "X...X", "X.X.X", "X.X.X", "XX.XX", "X...X"],
    "X": ["X...X", "X...X", ".X.X.", "..X..", ".X.X.", "X...X", "X...X"],
    "Y": ["X...X", "X...X", ".X.X.", "..X..", "..X..", "..X..", "..X.."],
    "Z": ["XXXXX", "....X", "...X.", "..X..", ".X...", "X....", "XXXXX"],
    "0": [".XXX.", "X...X", "X..XX", "X.X.X", "XX..X", "X...X", ".XXX."],
    "1": ["..X..", ".XX..", "..X..", "..X..", "..X..", "..X..", ".XXX."],
    "2": [".XXX.", "X...X", "....X", "...X.", "..X..", ".X...", "XXXXX"],
    "3": ["XXXX.", "....X", "....X", ".XXX.", "....X", "....X", "XXXX."],
    "4": ["...X.", "..XX.", ".X.X.", "X..X.", "XXXXX", "...X.", "...X."],
    "5": ["XXXXX", "X....", "XXXX.", "....X", "....X", "X...X", ".XXX."],
    "6": [".XXX.", "X....", "X....", "XXXX.", "X...X", "X...X", ".XXX."],
    "7": ["XXXXX", "....X", "...X.", "..X..", ".X...", ".X...", ".X..."],
    "8": [".XXX.", "X...X", "X...X", ".XXX.", "X...X", "X...X", ".XXX."],
    "9": [".XXX.", "X...X", "X...X", ".XXXX", "....X", "....X", ".XXX."],
    "-": [".....", ".....", ".....", "XXXXX", ".....", ".....", "....."],
    ".": [".....", ".....", ".....", ".....", ".....", ".X...", ".X..."],
    ":": [".....", ".X...", ".X...", ".....", ".X...", ".X...", "....."],
    ">": ["X....", ".X...", "..X..", "...X.", "..X..", ".X...", "X...."],
    "!": ["..X..", "..X..", "..X..", "..X..", "..X..", ".....", "..X.."],
    "?": [".XXX.", "X...X", "....X", "...X.", "..X..", ".....", "..X.."],
    " ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
}

GLYPH_W, GLYPH_H, STEP = 5, 7, 6  # 1-unit letter spacing


def render(text: str) -> tuple[int, int, str]:
    """Return (width, height, rects_svg) in font units for uppercase text."""
    text = text.upper()
    unknown = sorted({ch for ch in text if ch not in FONT})
    if unknown:
        raise SystemExit(f"error: no glyph for: {' '.join(unknown)}")
    width = len(text) * STEP - 1 + 1  # +1 unit for the block shadow
    height = GLYPH_H + 1
    rects: list[tuple[int, int, str]] = []
    for index, ch in enumerate(text):
        if ch == " ":
            continue
        ox = index * STEP
        for row, line in enumerate(FONT[ch]):
            run_start = None
            for col in range(GLYPH_W + 1):
                filled = col < GLYPH_W and line[col] == "X"
                if filled and run_start is None:
                    run_start = col
                elif not filled and run_start is not None:
                    rects.append((ox + run_start, row, col - run_start, "main"))
                    rects.append((ox + run_start + 1, row + 1, col - run_start, "shadow"))
                    run_start = None
    body = "".join(
        f'<rect x="{x}" y="{y}" width="{w}" height="1" fill="{fill}"/>'
        for x, y, w, fill in rects
    )
    return width, height, body


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("text")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--color", default="83f0b2", help="main fill hex, no #")
    parser.add_argument("--shadow", default="05080f", help="block-shadow fill hex, no #")
    parser.add_argument("--scale", type=int, default=6, help="px per font unit")
    args = parser.parse_args()

    width, height, body = render(args.text)
    body = body.replace('fill="main"', f'fill="#{args.color}"')
    body = body.replace('fill="shadow"', f'fill="#{args.shadow}"')
    svg = (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width * args.scale}" '
        f'height="{height * args.scale}" viewBox="0 0 {width} {height}" '
        f'shape-rendering="crispEdges">\n'
        f"  <!-- generated by tools/pixel_text.py -->\n  {body}\n</svg>\n"
    )
    args.out.write_text(svg, encoding="utf-8")
    print(f"wrote {args.out} ({width * args.scale}x{height * args.scale})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
