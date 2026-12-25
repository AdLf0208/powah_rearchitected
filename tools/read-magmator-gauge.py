#!/usr/bin/env python3
"""Read the Powah magmator panel out of an e2e screenshot.

The magmator screen draws: the 14 x 39 FE gauge (the furnator sheet's region
at u=176 v=0, `Textures.FURNATOR_GAUGE`) at panel (5, 5), `drawScalableH`
(bottom-aligned, cropped to the buffer's fraction); the 11 x 18 burning buffer
(u=176 v=39 of the magmator sheet) at (83, 29) while the lava buffer holds FE;
and the 14 x 65 tank area at (157, 5) over the sheet's tank backdrop, filled
from the bottom to the tank's fraction in lava's colour. `ctl screenshot`
writes the physical frame while `ctl ui` reports the GUI size in GUI units, so
every panel coordinate is scaled by frame/gui:

    panel_gui=176x166 scale=<s> fe_rows=<n> tank_rows=<n> buffer_px=<n> backdrop_px=<n> text_px=<n>

`fe_rows` counts the FE gauge rows filled from the bottom (the gauge texture is
dark red: g=b=0, r>=100). `tank_rows` counts the lava fill's rows from the
bottom, orange-dominant pixels over the sheet's gray tank backdrop.
`buffer_px` counts the flame pixels of the burning buffer (red-dominant over
the engine's panel). `backdrop_px` counts the engine panel's 198-gray fill.
`text_px` counts the white tooltip text pixels in the fixed window right of and
below the gauges, so a hover frame can be compared against a plain-point frame.

Exit 1 when --expect-panel is given and the frame carries no panel backdrop
(the offscreen renderer captured the world instead of the open container).
"""

import argparse
import sys

from PIL import Image

PANEL_W, PANEL_H = 176, 166
# The engine's own container background (198 gray): the jar's sheet backdrop is
# never drawn, the gauge, the tank fill, the buffer and the panel are what the
# mod draws over it.
BACKDROP = (198, 198, 198)
MIN_BACKDROP = 5_000
# The FE gauge, the lava area and the burning buffer, in panel GUI pixels
# (runtime.rs's constants).
FE_X, FE_Y, FE_W, FE_H = 5, 5, 14, 39
TANK_X, TANK_Y, TANK_W, TANK_H = 157, 5, 14, 65
BUFFER_X, BUFFER_Y, BUFFER_W, BUFFER_H = 83, 29, 11, 18
# The fixed window a hover tooltip renders in, in panel GUI pixels.
TIP_X, TIP_Y, TIP_W, TIP_H = 20, 0, 340, 120


def is_fe(pixel):
    r, g, b = pixel
    return r >= 100 and g < 16 and b < 16


def is_lava(pixel):
    r, g, b = pixel
    return r >= 150 and 40 <= g <= 140 and b <= 80


def is_flame(pixel):
    r, g, b = pixel
    return r >= 80 and r > g + 50 and r > b + 50


def is_white(pixel):
    r, g, b = pixel
    return r >= 230 and g >= 230 and b >= 230


def filled_rows(at, x, y, w, h, test):
    """Rows filled from the bottom of the (x, y, w, h) box, contiguous."""
    rows = 0
    for row in range(h - 1, -1, -1):
        if any(test(at(x + dx, y + row)) for dx in range(w)):
            rows += 1
        else:
            break
    return rows


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("png")
    parser.add_argument("--gui", required=True, help="ctl ui gui_size, WxH")
    parser.add_argument("--expect-panel", action="store_true")
    args = parser.parse_args(argv)
    gui_w, gui_h = (int(value) for value in args.gui.lower().split("x"))
    image = Image.open(args.png).convert("RGB")
    # Minecraft's GUI scale is an integer: the gui size is the frame divided by
    # it and rounded up, so the frame/gui ratio is that integer (within a pixel).
    scale = round(image.width / gui_w)
    # The engine centres the declared screen rect with integer division.
    ox = (gui_w - PANEL_W) // 2
    oy = (gui_h - PANEL_H) // 2
    pixels = (
        image.get_flattened_data()
        if hasattr(image, "get_flattened_data")
        else image.getdata()
    )
    backdrop = sum(1 for pixel in pixels if pixel == BACKDROP)

    def at(gx, gy):
        x = min(image.width - 1, max(0, round(gx * scale)))
        y = min(image.height - 1, max(0, round(gy * scale)))
        return image.getpixel((x, y))

    fe_rows = filled_rows(at, ox + FE_X, oy + FE_Y, FE_W, FE_H, is_fe)
    tank_rows = filled_rows(at, ox + TANK_X, oy + TANK_Y, TANK_W, TANK_H, is_lava)
    buffer_px = sum(
        1
        for gy in range(oy + BUFFER_Y, oy + BUFFER_Y + BUFFER_H)
        for gx in range(ox + BUFFER_X, ox + BUFFER_X + BUFFER_W)
        if is_flame(at(gx, gy))
    )
    text_px = sum(
        1
        for gy in range(oy + TIP_Y, min(gui_h, oy + TIP_Y + TIP_H))
        for gx in range(ox + TIP_X, min(gui_w, ox + TIP_X + TIP_W))
        if is_white(at(gx, gy))
    )
    print(
        f"panel_gui={PANEL_W}x{PANEL_H} scale={scale} fe_rows={fe_rows} "
        f"tank_rows={tank_rows} buffer_px={buffer_px} backdrop_px={backdrop} text_px={text_px}"
    )
    if args.expect_panel and backdrop < MIN_BACKDROP:
        print("no magmator panel backdrop in the frame", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
