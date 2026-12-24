#!/usr/bin/env python3
"""Read the Powah furnator panel out of an e2e screenshot.

The furnator screen draws the jar's gauges from
`assets/powah/textures/gui/container/furnator.png`: the 14 x 39 FE gauge at
panel (5, 5) and the 4 x 16 carbon gauge at (110, 18), both `drawScalableH`
(bottom-aligned, cropped to the buffer's fraction), and the 11 x 18 burning
buffer at (94, 43). `ctl screenshot` writes the physical frame while `ctl ui`
reports the GUI size in GUI units, so every panel coordinate is scaled by
frame/gui:

    panel_gui=176x166 scale=<s> fe_rows=<n> carbon_rows=<n> buffer_px=<n> tooltip_dark=<n> backdrop_px=<n>

`fe_rows` counts the gauge rows filled from the bottom: the FE gauge texture
is pure red (g=b=0, r>=100) on every row. `carbon_rows` counts the carbon
gauge's dark-gray rows from the bottom (r<80, gray), against its lighter
118/131 backdrop. `buffer_px` counts the burning buffer's orange flame pixels
(r>=100, g<70, b<60). `tooltip_dark` counts dark pixels (r,g,b all < 90) in a
fixed window right of and below the gauges, where a hover tooltip renders:
compare two frames (a gauge hover against a plain hover) to tell a tooltip box
from the panel's own dark slot frames. `backdrop_px` counts the engine panel's
198-gray fill.

Exit 1 when --expect-panel is given and the frame carries no panel backdrop
(the offscreen renderer captured the world instead of the open container).
"""

import argparse
import sys

from PIL import Image

PANEL_W, PANEL_H = 176, 166
# The engine's own container background (198 gray): the jar's sheet backdrop is
# never drawn, the gauges and the buffer are what the mod draws over this panel.
BACKDROP = (198, 198, 198)
MIN_BACKDROP = 5_000
# The gauges and the buffer, in panel GUI pixels (runtime.rs's constants).
FE_X, FE_Y, FE_W, FE_H = 5, 5, 14, 39
CARBON_X, CARBON_Y, CARBON_W, CARBON_H = 110, 18, 4, 16
BUFFER_X, BUFFER_Y, BUFFER_W, BUFFER_H = 94, 43, 11, 18
# The fixed window a hover tooltip renders in: right of and below the gauges.
TIP_X, TIP_Y, TIP_W, TIP_H = 20, 5, 296, 90


def is_fe(pixel):
    r, g, b = pixel
    return r >= 100 and g < 16 and b < 16


def is_carbon(pixel):
    r, g, b = pixel
    return r < 80 and abs(r - g) < 10 and abs(g - b) < 10


def is_flame(pixel):
    r, g, b = pixel
    return r >= 100 and g < 70 and b < 60


def is_dark(pixel):
    r, g, b = pixel
    return r < 90 and g < 90 and b < 90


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
    carbon_rows = filled_rows(at, ox + CARBON_X, oy + CARBON_Y, CARBON_W, CARBON_H, is_carbon)
    buffer_px = sum(
        1
        for dy in range(BUFFER_H)
        for dx in range(BUFFER_W)
        if is_flame(at(ox + BUFFER_X + dx, oy + BUFFER_Y + dy))
    )
    tooltip_dark = sum(
        1
        for gy in range(oy + TIP_Y, min(gui_h, oy + TIP_Y + TIP_H))
        for gx in range(ox + TIP_X, min(gui_w, ox + TIP_X + TIP_W))
        if is_dark(at(gx, gy))
    )
    print(
        f"panel_gui={PANEL_W}x{PANEL_H} scale={scale} fe_rows={fe_rows} "
        f"carbon_rows={carbon_rows} buffer_px={buffer_px} "
        f"tooltip_dark={tooltip_dark} backdrop_px={backdrop}"
    )
    if args.expect_panel and backdrop < MIN_BACKDROP:
        print("no furnator panel backdrop in the frame", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
