#!/usr/bin/env python3
"""Read the Powah reactor panel out of an e2e screenshot.

The reactor screen draws six `drawScalableH` gauges - bottom-aligned and
cropped to `(int)(subSized * extent)` - from
`assets/powah/textures/gui/container/reactor.png`:

    gauge     region u,v,w,h   panel x,y
    fe        176, 0, 14, 39   5, 5
    fuel      190, 16, 5, 48   103, 13
    carbon    190, 0, 5, 16    51, 6
    redstone  195, 0, 5, 16    51, 52
    solid     200, 0, 5, 16    140, 52
    temp      205, 0, 4, 18    114, 28

and the coolant tank, `Draw.gaugeV`'s 14 x 65 area at (157, 5), filled from
the bottom in the coolant's flat colour, and the gen-mode widget outside the
panel: its 15 x 16 background at (-15, 6) and its 8 x 8 icon at (-11, 10),
whose sheet rows are v=0 (off) and v=8 (on) of u=224.

`ctl screenshot` writes the physical frame while `ctl ui` reports the GUI
size in GUI units, so every panel coordinate is scaled by frame/gui:

    panel_gui=176x166 scale=<s> fe_rows=<n> ... temp_rows=<n> tank_rows=<n>
    tooltip_dark=<n> text_px=<n> genmode_bg=<n> genmode_grey=<n>
    genmode_black=<n> genmode_red=<n> backdrop_px=<n>
    want_fe=<n> want_fuel=<n> ...        (only with --expect)
    want_genmode_<field>=<n> ...         (only with --expect-genmode)

Each `_rows` counts the gauge's filled rows from the bottom: every row of a
gauge's texture differs from the engine's (198,198,198) panel backdrop in a
family-specific way (the FE gauge and the temperature gauge are red, the fuel
window green, the carbon gauge near-black gray, the redstone gauge dark red,
the solid coolant gauge light blue, the tank water blue), and
`drawScalableH`/`Draw.gaugeV` draw exactly the region's bottom rows, so a
cropped gauge reads exactly the rows it drew.

`tooltip_dark` counts dark pixels (r,g,b all < 90) in a fixed window right of
and below the gauges, where a hover tooltip renders, and `text_px` the white
ones (r,g,b all >= 230): a tooltip's dark interior over the dark world is no
contrast, its text is. Compare two frames (a hover against a plain point).

--expect takes the /powah info readout's figures as
`fe=<stored>/<capacity>,fuel=<value>/<max>,...` and each want_<gauge> is
`(int)((value / max) * extent)` computed in f32 exactly as the port's
`gauge_rows` does; `tank=<amount>/<capacity>` reads the same for the tank.
--expect-genmode=off|on prints the icon's census for that state (the 24 black
texels turn into 24 red ones while on, 40 grey stay, the background ring is 170
opaque texels).

The reactor's five machine slots (charge 4,54; fuel 73,29; carbon 31,6;
redstone 31,52; solid 120,52 in panel GUI pixels) hold real menu items, and the
engine draws each item over the slot's 16 x 16 box. `slot_<name>_px` counts the
pixels of that box that are not the empty slot's flat (139,139,139) fill, so an
empty slot reads 0 and a filled one its icon's own family. `--hover-vs
<plain.png>` compares the frame with a second frame taken with the cursor
elsewhere and prints, per slot, how many positions of the 16 x 16 box changed:
the hovered-slot highlight (the 16 x 16 white overlay `slot_highlight_back`
draws under the item and `_front` over it) changes exactly its own slot's box.

Exit 1 when --expect-panel is given and the panel rect carries no backdrop
(the offscreen renderer captured the world instead of the open container).
"""

import argparse
import struct
import sys

from PIL import Image

PANEL_W, PANEL_H = 176, 166
BACKDROP = (198, 198, 198)
MIN_BACKDROP = 5_000
# name -> (u, v, w, h, x, y), in panel GUI pixels (runtime.rs's constants).
GAUGES = {
    "fe": (176, 0, 14, 39, 5, 5),
    "fuel": (190, 16, 5, 48, 103, 13),
    "carbon": (190, 0, 5, 16, 51, 6),
    "redstone": (195, 0, 5, 16, 51, 52),
    "solid": (200, 0, 5, 16, 140, 52),
    "temp": (205, 0, 4, 18, 114, 28),
}
# The coolant tank area, in panel GUI pixels (runtime.rs's constants).
TANK_X, TANK_Y, TANK_W, TANK_H = 157, 5, 14, 65
# The gen-mode widget, in panel GUI pixels (runtime.rs's constants): its 15 x 16
# background at (-15, 6) and the 8 x 8 icon at (-11, 10), whose sheet row is
# v=0 while the mode is off and v=8 while it is on (u=224).
GEN_MODE_BG = (209, 0, 15, 16, -15, 6)
GEN_MODE_OFF = (224, 0, 8, 8, -11, 10)
GEN_MODE_ON = (224, 8, 8, 8, -11, 10)
# The background's opaque texel colours (its six transparent texels show the
# world): 128 gray, black, 118, 171 and 52.
BG_TEXELS = {
    (128, 128, 128),
    (0, 0, 0),
    (118, 118, 118),
    (171, 171, 171),
    (52, 52, 52),
}
# The fixed window a hover tooltip renders in: right of and below the gauges.
TIP_X, TIP_Y, TIP_W, TIP_H = 20, 0, 340, 120
# The reactor's five machine slots, in panel GUI pixels (powah.rs's
# reactor_screen(): charge, fuel, carbon, redstone, solid coolant).
SLOTS = {
    "charge": (4, 54),
    "fuel": (73, 29),
    "carbon": (31, 6),
    "redstone": (31, 52),
    "solid": (120, 52),
}
# The engine's empty-slot fill (rgba(139,139,139,255)).
SLOT_EMPTY = (139, 139, 139)
# How far a pixel must be from the empty fill to count as an icon pixel.
ICON_DELTA = 24


def is_fe(pixel):
    r, g, b = pixel
    return r >= 100 and g < 8 and b < 8


def is_fuel(pixel):
    r, g, b = pixel
    return r < 8 and g >= 140 and b < 30


def is_carbon(pixel):
    r, g, b = pixel
    return 0 < r <= 60 and max(r, g, b) - min(r, g, b) <= 2


def is_redstone(pixel):
    r, g, b = pixel
    return r >= 60 and g < 8 and b < 8


def is_solid(pixel):
    r, g, b = pixel
    return b >= 240 and g >= 180


def is_temp(pixel):
    r, g, b = pixel
    return r >= 100 and g < 8 and b < 8


def is_water(pixel):
    r, g, b = pixel
    return b >= 180 and g >= 80 and r < 120


def is_dark(pixel):
    r, g, b = pixel
    return r < 90 and g < 90 and b < 90


def is_white(pixel):
    r, g, b = pixel
    return r >= 230 and g >= 230 and b >= 230


def is_icon_grey(pixel):
    """The icon's frame texels, shared by its off and on rows: 35 and 54 gray."""
    r, g, b = pixel
    return r == g == b and 30 <= r <= 60


def is_icon_black(pixel):
    """The off row's 24 black texels (the on row replaces exactly these)."""
    return max(pixel) <= 8


def is_icon_red(pixel):
    """The on row's 24 red texels: 13 at (196,0,0) and 11 at (170,0,0)."""
    r, g, b = pixel
    return r >= 150 and g <= 8 and b <= 8


TESTS = {
    "fe": is_fe,
    "fuel": is_fuel,
    "carbon": is_carbon,
    "redstone": is_redstone,
    "solid": is_solid,
    "temp": is_temp,
}


def f32(value):
    """The nearest f32 to `value`, as the port's gauge_rows computes it."""
    return struct.unpack("f", struct.pack("f", float(value)))[0]


def want_rows(value, maximum, extent):
    """`gauge_rows`: `(int) ((value / maximum) * extent)` in f32, clamped."""
    if maximum <= 0 or value <= 0 or extent <= 0:
        return 0
    if value >= maximum:
        return extent
    fraction = f32(f32(value) / f32(maximum))
    return max(0, min(extent, int(f32(fraction * f32(extent)))))


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("png")
    parser.add_argument("--gui", required=True, help="ctl ui gui_size, WxH")
    parser.add_argument("--expect-panel", action="store_true")
    parser.add_argument(
        "--expect",
        default="",
        help="comma-separated gauge=value/max pairs from /powah info",
    )
    parser.add_argument(
        "--expect-genmode",
        choices=("off", "on"),
        help="the gen-mode icon state the frame should show: prints want_genmode_*",
    )
    parser.add_argument(
        "--hover-vs",
        default="",
        help="a second frame with the cursor elsewhere: prints hl_<slot>=<changed positions>",
    )
    args = parser.parse_args(argv)
    gui_w, gui_h = (int(value) for value in args.gui.lower().split("x"))
    image = Image.open(args.png).convert("RGB")
    # Minecraft's GUI scale is an integer: the gui size is the frame divided by
    # it and rounded up, so the frame/gui ratio is that integer (within a pixel).
    scale = round(image.width / gui_w)
    # The engine centres the declared screen rect with integer division.
    ox = (gui_w - PANEL_W) // 2
    oy = (gui_h - PANEL_H) // 2

    def at(gx, gy):
        x = min(image.width - 1, max(0, round(gx * scale)))
        y = min(image.height - 1, max(0, round(gy * scale)))
        return image.getpixel((x, y))

    def at_panel(gx, gy):
        """A panel-relative GUI pixel: the widget may sit left of the panel."""
        return at(ox + gx, oy + gy)

    # The engine paints the panel rect with its own 198 gray; the jar's sheet
    # backdrop is never drawn. Counting inside the panel rect keeps a world
    # frame with a few gray pixels from passing as an open container.
    backdrop = 0
    for gy in range(oy, oy + PANEL_H):
        for gx in range(ox, ox + PANEL_W):
            if at(gx, gy) == BACKDROP:
                backdrop += 1

    rows = {}
    for name, (_u, _v, width, height, x, y) in GAUGES.items():
        test = TESTS[name]
        count = 0
        for row in range(height - 1, -1, -1):
            if any(test(at(ox + x + dx, oy + y + row)) for dx in range(width)):
                count += 1
            else:
                break
        rows[name] = count

    tank_rows = 0
    for row in range(TANK_H - 1, -1, -1):
        if any(is_water(at(ox + TANK_X + dx, oy + TANK_Y + row)) for dx in range(TANK_W)):
            tank_rows += 1
        else:
            break

    # The gen-mode widget: its background's opaque palette in the ring the
    # 8 x 8 icon leaves, then the icon's own texel families.
    icon_x, icon_y = GEN_MODE_OFF[4:]
    icon_w, icon_h = GEN_MODE_OFF[2:4]
    bg = 0
    _u, _v, bg_w, bg_h, bg_x, bg_y = GEN_MODE_BG
    for gy in range(bg_y, bg_y + bg_h):
        for gx in range(bg_x, bg_x + bg_w):
            if icon_x <= gx < icon_x + icon_w and icon_y <= gy < icon_y + icon_h:
                continue
            if at_panel(gx, gy) in BG_TEXELS:
                bg += 1
    grey = black = red = 0
    for gy in range(icon_y, icon_y + icon_h):
        for gx in range(icon_x, icon_x + icon_w):
            pixel = at_panel(gx, gy)
            if is_icon_black(pixel):
                black += 1
            elif is_icon_red(pixel):
                red += 1
            elif is_icon_grey(pixel):
                grey += 1

    tooltip_dark = sum(
        1
        for gy in range(oy + TIP_Y, min(gui_h, oy + TIP_Y + TIP_H))
        for gx in range(ox + TIP_X, min(gui_w, ox + TIP_X + TIP_W))
        if is_dark(at(gx, gy))
    )
    # The tooltip's white text: a dark tooltip interior over the dark world is
    # no contrast, but its text is the tooltip's own signal.
    text_px = sum(
        1
        for gy in range(oy + TIP_Y, min(gui_h, oy + TIP_Y + TIP_H))
        for gx in range(ox + TIP_X, min(gui_w, ox + TIP_X + TIP_W))
        if is_white(at(gx, gy))
    )

    # Each machine slot's 16 x 16 item box: the pixels away from the empty
    # slot's flat fill are the engine-drawn item's (model, count, durability).
    def slot_px(slot_x, slot_y):
        count = 0
        for dy in range(16):
            for dx in range(16):
                pixel = at_panel(slot_x + dx, slot_y + dy)
                if max(abs(p - e) for p, e in zip(pixel, SLOT_EMPTY)) > ICON_DELTA:
                    count += 1
        return count

    slot_counts = {name: slot_px(x, y) for name, (x, y) in SLOTS.items()}

    fields = [f"panel_gui={PANEL_W}x{PANEL_H}", f"scale={scale}"]
    fields += [f"{name}_rows={rows[name]}" for name in GAUGES]
    fields += [f"tank_rows={tank_rows}", f"tooltip_dark={tooltip_dark}", f"text_px={text_px}"]
    fields += [
        f"genmode_bg={bg}",
        f"genmode_grey={grey}",
        f"genmode_black={black}",
        f"genmode_red={red}",
    ]
    fields += [f"slot_{name}_px={count}" for name, count in slot_counts.items()]
    fields.append(f"backdrop_px={backdrop}")
    if args.hover_vs:
        # The hovered-slot highlight: slot_highlight_back under the item and
        # _front over it, each a filled 16 x 16 white overlay. Two frames of one
        # frozen screen differ only where the packed cursor drew them, so a
        # per-position compare of each slot's box needs no palette.
        other = Image.open(args.hover_vs).convert("RGB")

        def at_other(gx, gy):
            x = min(other.width - 1, max(0, round(gx * scale)))
            y = min(other.height - 1, max(0, round(gy * scale)))
            return other.getpixel((x, y))

        for name, (slot_x, slot_y) in SLOTS.items():
            changed = 0
            for gy in range(slot_y, slot_y + 16):
                for gx in range(slot_x, slot_x + 16):
                    if at_panel(gx, gy) != at_other(ox + gx, oy + gy):
                        changed += 1
            fields.append(f"hl_{name}={changed}")
    if args.expect:
        wants = {}
        for pair in args.expect.split(","):
            name, _, fraction = pair.partition("=")
            value, _, maximum = fraction.partition("/")
            if name == "tank":
                wants[name] = want_rows(int(value), int(maximum), TANK_H)
                continue
            _u, _v, _w, extent, _x, _y = GAUGES[name]
            wants[name] = want_rows(int(value), int(maximum), extent)
        fields += [
            f"want_{name}={wants[name]}" for name in list(GAUGES) + ["tank"] if name in wants
        ]
    if args.expect_genmode:
        on = args.expect_genmode == "on"
        # The carried sheet's census: 24 black texels in the off row, the same
        # 24 red in the on row, 40 grey shared, and 170 opaque background
        # texels in the ring (the world behind can only add to that count).
        wants = {"bg": 170, "grey": 40, "black": 0 if on else 24, "red": 24 if on else 0}
        fields += [f"want_genmode_{name}={value}" for name, value in wants.items()]
    print(" ".join(fields))
    if args.expect_panel and backdrop < MIN_BACKDROP:
        print("no reactor panel backdrop in the frame", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
