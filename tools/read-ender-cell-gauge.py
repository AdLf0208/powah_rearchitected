#!/usr/bin/env python3
"""Read the Powah ender cell panel out of an e2e screenshot.

The ender cell screen draws: the 139 x 37 FE gauge (u=0 v=164 of
`assets/powah/textures/gui/container/ender_cell.png`,
`Textures.ENDER_CELL_GAUGE`) at panel (31, 6), `drawScalableW` (cropped from
the left to the channel's fraction); and two text lines at (38, 13) and
(38, 27) in the jar's 45 %-alpha cyan. `ctl screenshot` writes the physical
frame while `ctl ui` reports the GUI size in GUI units, so every panel
coordinate is scaled by frame/gui:

    panel_gui=176x164 scale=<s> gauge_gui=<n> text_px=<n> backdrop_px=<n>

`gauge_gui` counts the gauge columns along panel y=40 (inside the gauge, below
both text lines): the gauge texture is teal (r=0, g 125..155, b 102..127) while
the plain panel backdrop is (198,198,198), so the two cannot be confused.
`text_px` counts pixels in the two text rows that are neither the backdrop nor
the gauge under it, so a missing text line reads 0.

Exit 1 when --expect-panel is given and the frame carries no panel backdrop
(the offscreen renderer captured the world instead of the open container).
"""

import argparse
import sys

from PIL import Image

PANEL_W, PANEL_H = 176, 164
BACKDROP = (198, 198, 198)
MIN_BACKDROP = 5_000
# The gauge and the text geometry, in panel GUI pixels (runtime.rs's constants).
GAUGE_X, GAUGE_Y, GAUGE_W = 31, 6, 139
GAUGE_ROW = 40  # inside the gauge, below the second text line
TEXT_X, TEXT_W = 38, 120
TEXT_TOPS = (13, 27)
TEXT_H = 9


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
    # Pillow 13 deprecates getdata; older runners only have it.
    pixels = (
        image.get_flattened_data()
        if hasattr(image, "get_flattened_data")
        else image.getdata()
    )
    backdrop = sum(1 for pixel in pixels if pixel == BACKDROP)

    def at(gx, gy):
        x = min(image.width - 1, round(gx * scale))
        y = min(image.height - 1, round(gy * scale))
        return image.getpixel((x, y))

    def is_gauge(pixel):
        r, g, b = pixel
        return r < 16 and g >= 110 and b >= 90

    gauge = 0
    for gx in range(GAUGE_X, GAUGE_X + GAUGE_W):
        if is_gauge(at(ox + gx, oy + GAUGE_ROW)):
            gauge += 1
    text = 0
    for top in TEXT_TOPS:
        for gy in range(top, top + TEXT_H):
            for gx in range(TEXT_X, TEXT_X + TEXT_W):
                pixel = at(ox + gx, oy + gy)
                if pixel == BACKDROP:
                    continue
                if is_gauge(pixel):
                    continue  # the gauge under the text
                text += 1
    print(
        f"panel_gui={PANEL_W}x{PANEL_H} scale={scale} gauge_gui={gauge} "
        f"text_px={text} backdrop_px={backdrop}"
    )
    if args.expect_panel and backdrop < MIN_BACKDROP:
        print("no ender cell panel backdrop in the frame", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
