#!/usr/bin/env python3
"""Read the Powah energy discharger panel out of an e2e screenshot.

The discharger screen draws the jar's FE gauge (the 164 x 37 region at v=166
of `assets/powah/textures/gui/container/discharger.png`) at panel (6, 6),
cropped from the left to the buffer fraction, and two text lines at (12, 13)
and (12, 27). `ctl screenshot` writes the physical frame while `ctl ui` reports
the GUI size in GUI units, so every panel coordinate here is scaled by
frame/gui:

    panel_gui=176x166 scale=<s> gauge_gui=<n> text_px=<n> backdrop_px=<n>

`gauge_gui` counts the gauge columns along panel y=40 (below both text lines):
the gauge texture is pure red (g=b=0, r>=100) while the plain panel backdrop
is (198,198,198), so the two cannot be confused. `text_px` counts pixels in
the two text rows that are neither the backdrop nor the gauge under it, so a
missing text line reads 0.

Exit 1 when --expect-panel is given and the frame carries no panel backdrop
(the offscreen renderer captured the world instead of the open container).
"""

import argparse
import sys

from PIL import Image

PANEL_W, PANEL_H = 176, 166
BACKDROP = (198, 198, 198)
# The gauge and text geometry, in panel GUI pixels (runtime.rs's constants).
GAUGE_X, GAUGE_Y, GAUGE_W = 6, 6, 164
GAUGE_ROW = 40  # inside the gauge, below the second text line
TEXT_X, TEXT_W = 12, 150
TEXT_TOPS = (13, 27)
TEXT_H = 9
MIN_BACKDROP = 20_000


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

    gauge = 0
    for gx in range(GAUGE_X, GAUGE_X + GAUGE_W):
        r, g, b = at(ox + gx, oy + GAUGE_ROW)
        if r >= 100 and g < 16 and b < 16:
            gauge += 1
    text = 0
    for top in TEXT_TOPS:
        for gy in range(top, top + TEXT_H):
            for gx in range(TEXT_X, TEXT_X + TEXT_W):
                r, g, b = at(ox + gx, oy + gy)
                if (r, g, b) == BACKDROP:
                    continue
                if r >= 100 and g < 16 and b < 16:
                    continue  # the gauge under the text
                text += 1
    print(
        f"panel_gui={PANEL_W}x{PANEL_H} scale={scale} gauge_gui={gauge} "
        f"text_px={text} backdrop_px={backdrop}"
    )
    if args.expect_panel and backdrop < MIN_BACKDROP:
        print("no discharger panel backdrop in the frame", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
