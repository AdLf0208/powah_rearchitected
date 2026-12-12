#!/usr/bin/env python3
"""Craft Powah's slice-2 recipes in a real crafting table, and the machine recipes.

Called by `tools/e2e.sh` with the open game's control socket and a crafting
table's position. The harness numbers a crafting table's grid 100-108
row-major and its result slot 200 (the `additional_lights` pattern), so each
case below places the recipe's declared ingredients in the slots the pattern
names, in survival so the grid is really consumed, and asserts:

1. the result slot holds exactly the recipe's output id and count;
2. taking it puts that count in the inventory;
3. every ingredient's inventory count fell by exactly what the recipe used
   (`dielectric_paste` also asserts the lava bucket leaves a bucket in the
   grid, i.e. the crafting remainder);
4. an off-pattern grid (a stick where the casing belongs) leaves the result
   empty.

The cases are the eight material recipes slice 2 adds, the three machine recipes
slice 1 carried but could not craft, slice 4's basic energy cell, slice 5's
twenty-one (the energizing orb, the seven rods, the large capacitor and its five
tiers, the five cell recipes that needed the orb's materials, and the blazing
crystal block both ways), slice 6's eighteen (the six furnator tiers and both
of the jar's cable recipes for the six cable tiers), slice 8's seven dischargers,
slice 9's seven hoppers, slice 10's photoelectric pane and seven solar panels, slice 11's
fourteen ender cells and gates, and slice 12's seven player transmitters, the binding card, the blank
card and the aerial pearl.
A wrong id or count exits 1 with the observed slot, and four off-pattern grids (a
stick where the casing goes on the furnator's, the orb's and the solar panel's
shapes, and where the capacitor goes on the cable's) must leave the result empty.
`SELFTEST=1` expects the first output one item too high, so the run MUST fail —
that is what proves the assertions can fail.
"""
import json
import os
import subprocess
import sys

# A crafting table's grid, row-major (the harness's numbering).
TOP_LEFT = 100
RESULT = 200
GRID = range(100, 109)

# The two machine recipes' patterns, as slot lists (see the module docstring).
FURNATOR = {"powah:dielectric_paste": [100, 101, 102, 106, 108],
            "powah:capacitor_basic_tiny": [103, 105],
            "powah:dielectric_casing": [104],
            "minecraft:furnace": [107]}
CELL = {"minecraft:iron_ingot": [100, 102, 106, 108],
        "powah:capacitor_basic_tiny": [101, 103, 105, 107],
        "powah:dielectric_casing": [104]}
CABLE = {"powah:dielectric_rod_horizontal": [100, 101, 102, 106, 107, 108],
         "minecraft:iron_nugget": [103, 105],
         "powah:capacitor_basic_tiny": [104]}
ROD = {"powah:dielectric_paste": [100, 102, 103, 105, 106, 108],
       "minecraft:iron_bars": [101, 104, 107]}
ROD_H = {"powah:dielectric_paste": [100, 101, 102, 106, 107, 108],
         "minecraft:iron_bars": [103, 104, 105]}
CAPACITOR = {"minecraft:iron_ingot": [101, 103, 105, 107],
             "powah:dielectric_paste": [102, 106],
             "minecraft:redstone_block": [104]}
# `ici/cdc/ici`: 4 iron, 4 basic capacitors, one casing (slice 4's basic cell).
CELL_BASIC = {"minecraft:iron_ingot": [100, 102, 106, 108],
              "powah:capacitor_basic": [101, 103, 105, 107],
              "powah:dielectric_casing": [104]}

# --- slice 5: the energizing orb, the rod ladder and the materials ------------

# `ggg/gcg/rrr`: 5 glass blocks, a casing, 3 horizontal dielectric rods.
ENERGIZING_ORB = {"minecraft:glass": [100, 101, 102, 103, 105],
                  "powah:dielectric_casing": [104],
                  "powah:dielectric_rod_horizontal": [106, 107, 108]}


def rod(capacitor, below, quartz="minecraft:quartz_block"):
    """`" q "/"bcb"/" h "`: a quartz block, two capacitors, a casing and the
    rod the tier is built on. The starter is the jar's exception: its `q` is a
    piece of quartz, not a quartz block."""
    return {quartz: [101],
            capacitor: [103, 105],
            "powah:dielectric_casing": [104],
            below: [107]}


# `" q "/"hch"/" e "`: two capacitors of the tier in the middle row (the casing
# sits between them), a quartz block and the previous rod in the bottom row.
ROD_HARDENED = {"minecraft:quartz_block": [101],
                "powah:capacitor_hardened": [103, 105],
                "powah:dielectric_casing": [104],
                "powah:energizing_rod_basic": [107]}


def capacitor(material):
    """`pbp/bcb/pbp`: four dielectric paste, four of the material and a large
    capacitor in the centre (the jar's `c` is `capacitor_basic_large`)."""
    return {"powah:dielectric_paste": [100, 102, 106, 108],
            material: [101, 103, 105, 107],
            "powah:capacitor_basic_large": [104]}


def cell(material, capacitor_id, below):
    """`m?m/cdc/m?m`: four of the tier's material, its capacitor in the middle
    column, the previous tier's cell beside the casing."""
    return {material: [100, 102, 106, 108],
            capacitor_id: [101, 107],
            below: [103, 105],
            "powah:dielectric_casing": [104]}


CELL_HARDENED = cell("powah:steel_energized", "powah:capacitor_hardened",
                     "powah:energy_cell_basic")


def battery(kind, capacitor_id, below):
    """`"oko"/"iri"/"oco"`: the tier's material on the corners, its capacitor
    beside the redstone block in the middle row, and the previous battery at
    the bottom. The starter is the jar's exception — `"oio"/"ici"/"oio"`."""
    return {"powah:dielectric_paste": [100, 102, 106, 108],
            kind: [101],
            capacitor_id: [103, 105],
            "minecraft:redstone_block": [104],
            below: [107]}


BATTERY_STARTER = {"powah:dielectric_paste": [100, 102, 106, 108],
                   "powah:capacitor_basic": [101, 103, 105, 107],
                   "minecraft:redstone_block": [104]}


def furnator(material, capacitor_id, below):
    """`ggg/cdc/gfg`: the tier's material round the ring, its capacitor beside
    the casing, and the previous tier's furnator in the bottom middle."""
    return {material: [100, 101, 102, 106, 108],
            capacitor_id: [103, 105],
            "powah:dielectric_casing": [104],
            below: [107]}


FURNATOR_BASIC = {"minecraft:iron_ingot": [100, 101, 102, 106, 108],
                  "powah:capacitor_basic": [103, 105],
                  "powah:dielectric_casing": [104],
                  "powah:furnator_starter": [107]}


def cable(capacitor_id, middle):
    """`ddd/tct/ddd`: six horizontal dielectric rods, the tier's capacitor in
    the centre and either the previous cable or the tier's material beside it."""
    return {"powah:dielectric_rod_horizontal": [100, 101, 102, 106, 107, 108],
            middle: [103, 105],
            capacitor_id: [104]}


def discharger(capacitor_id):
    """`pcp/pdp/pcp`: six dielectric paste, the tier's capacitor above and below
    the casing (the jar's `energy_discharger_<tier>` shape)."""
    return {"powah:dielectric_paste": [100, 102, 103, 105, 106, 108],
            capacitor_id: [101, 107],
            "powah:dielectric_casing": [104]}


def hopper(capacitor_id, below):
    """`ppp/cdc/php`: five dielectric paste, the tier's capacitor beside the
    casing, and either a vanilla hopper (the starter) or the previous tier's
    hopper in the bottom middle (the jar's `energy_hopper_<tier>` shape)."""
    return {"powah:dielectric_paste": [100, 101, 102, 106, 108],
            capacitor_id: [103, 105],
            "powah:dielectric_casing": [104],
            below: [107]}


def panel(capacitor_id, top, bottom):
    """`ppp/cdc/xxx`: three of the previous tier's panels (the starter's are
    photoelectric panes) over the tier's capacitor and casing, with the tier's
    material below (the jar's `solar_panel_<tier>` shape)."""
    return {top: [100, 101, 102],
            capacitor_id: [103, 105],
            "powah:dielectric_casing": [104],
            bottom: [106, 107, 108]}


# The starter panel's recipe, reused by the off-pattern control below.
PANEL_STARTER = panel("powah:capacitor_basic_tiny", "powah:photoelectric_pane",
                      "powah:dielectric_paste")


def shaped(label, pattern, out, out_count):
    """One shaped case: the pattern's slots, one item each, and the output."""
    return {"label": label, "place": pattern, "want": (out, out_count),
            "remainder": None}


def shapeless(label, cells, out, out_count, remainder=None):
    """One shapeless case: `cells` is [(id, slot)] — one item per grid cell.

    The grid holds one stack per cell and this pin matches a shapeless recipe's
    ingredients against the cells, not against the item count (measured: three
    coals in one cell never match three coal ingredients; three cells of one
    coal do), so every ingredient gets a cell of its own.
    """
    place = {}
    for item, slot in cells:
        place.setdefault(item, []).append(slot)
    return {"label": label, "place": place, "want": (out, out_count),
            "remainder": remainder}


# --- slice 23: the thermoelectric plate and the seven thermo generators -------
# The starter is `iii/cdc/ppp` (three paste, two tiny capacitors, a casing, three
# plates); the tiers above it are `igi/cdc/ptp` (the tier's material on top, its
# capacitor beside the casing, two plates and the previous thermo below) — the
# basic tier's `g` is an iron ingot and its top corners are paste (`eie`).

def thermo(material, capacitor_id, below):
    return {"powah:dielectric_paste": [100, 102],
            material: [101],
            capacitor_id: [103, 105],
            "powah:dielectric_casing": [104],
            "powah:thermoelectric_plate": [106, 108],
            below: [107]}


THERMO_STARTER = {"powah:dielectric_paste": [100, 101, 102],
                  "powah:capacitor_basic_tiny": [103, 105],
                  "powah:dielectric_casing": [104],
                  "powah:thermoelectric_plate": [106, 107, 108]}

# --- slice 11: the ender cells and gates --------------------------------------

def ender_cell(material):
    """`oio/ici/oio`: four obsidian, four of the tier's material and an ender core
    (the jar's `ender_cell_<tier>` shape; the starter's material is an iron nugget)."""
    return {"minecraft:obsidian": [100, 102, 106, 108],
            material: [101, 103, 105, 107],
            "powah:ender_core": [104]}


def ender_gate(tier):
    """`oio/ici/oio`: four obsidian, four of the tier's cables and an ender core,
    four gates a craft (the jar's `ender_gate_<tier>` shape)."""
    return {"minecraft:obsidian": [100, 102, 106, 108],
            f"powah:energy_cable_{tier}": [101, 103, 105, 107],
            "powah:ender_core": [104]}

# --- slice 12: the player transmitters and the card family --------------------

def transmitter(below, capacitor):
    """`" p "/"ici"/" r "`: the transmitter the tier is built on, two capacitors, a
    casing and a dielectric rod (the jar's `player_tranmitter_<tier>` shape)."""
    return {below: [101],
            capacitor: [103, 105],
            "powah:dielectric_casing": [104],
            "powah:dielectric_rod": [107]}



CASES = [
    # --- the eight material recipes this slice adds -------------------------
    shapeless("3 coal + 2 clay + lava bucket -> 24 dielectric paste",
              [("minecraft:coal", 100), ("minecraft:coal", 101),
               ("minecraft:coal", 102), ("minecraft:clay_ball", 103),
               ("minecraft:clay_ball", 104), ("minecraft:lava_bucket", 105)],
              "powah:dielectric_paste", 24, remainder=("minecraft:bucket", 1)),
    shapeless("2 coal + clay + blaze powder -> 16 dielectric paste",
              [("minecraft:coal", 100), ("minecraft:coal", 101),
               ("minecraft:clay_ball", 102), ("minecraft:blaze_powder", 103)],
              "powah:dielectric_paste", 16),
    shaped("paste + iron bars -> 8 dielectric rods", ROD, "powah:dielectric_rod", 8),
    shaped("paste + iron bars -> 8 horizontal dielectric rods", ROD_H,
           "powah:dielectric_rod_horizontal", 8),
    shapeless("one horizontal rod -> one vertical rod",
              [("powah:dielectric_rod_horizontal", 100)],
              "powah:dielectric_rod", 1),
    shapeless("one vertical rod -> one horizontal rod",
              [("powah:dielectric_rod", 100)],
              "powah:dielectric_rod_horizontal", 1),
    shaped("iron + paste + redstone block -> 4 basic capacitors", CAPACITOR,
           "powah:capacitor_basic", 4),
    shapeless("one basic capacitor -> two tiny capacitors",
              [("powah:capacitor_basic", 100)],
              "powah:capacitor_basic_tiny", 2),
    # --- the three machine recipes slice 1 carried but could not craft ------
    shaped("3 paste + 2 tiny capacitors + casing + furnace -> a furnator",
           FURNATOR, "powah:furnator_starter", 1),
    shaped("4 iron + 4 tiny capacitors + casing -> an energy cell", CELL,
           "powah:energy_cell_starter", 1),
    shaped("6 horizontal rods + 2 nuggets + tiny capacitor -> 12 cables", CABLE,
           "powah:energy_cable_starter", 12),
    # --- slice 4: the basic cell, the one tier whose recipe this slice carries --
    shaped("4 iron + 4 basic capacitors + casing -> a basic energy cell",
           CELL_BASIC, "powah:energy_cell_basic", 1),
    # --- slice 5: the orb, the rod ladder and the materials it makes -----------
    shaped("5 glass + casing + 3 horizontal rods -> an energizing orb",
           ENERGIZING_ORB, "powah:energizing_orb", 1),
    shaped("quartz + 2 tiny capacitors + casing + rod -> a starter rod",
           rod("powah:capacitor_basic_tiny", "powah:dielectric_rod",
               quartz="minecraft:quartz"),
           "powah:energizing_rod_starter", 1),
    shaped("quartz + 2 capacitors + casing + starter rod -> a basic rod",
           rod("powah:capacitor_basic", "powah:energizing_rod_starter"),
           "powah:energizing_rod_basic", 1),
    shaped("quartz + 2 hardened capacitors + casing + basic rod -> a hardened rod",
           ROD_HARDENED, "powah:energizing_rod_hardened", 1),
    shaped("quartz + 2 blazing capacitors + casing + hardened rod -> a blazing rod",
           rod("powah:capacitor_blazing", "powah:energizing_rod_hardened"),
           "powah:energizing_rod_blazing", 1),
    shaped("quartz + 2 niotic capacitors + casing + blazing rod -> a niotic rod",
           rod("powah:capacitor_niotic", "powah:energizing_rod_blazing"),
           "powah:energizing_rod_niotic", 1),
    shaped("quartz + 2 spirited capacitors + casing + niotic rod -> a spirited rod",
           rod("powah:capacitor_spirited", "powah:energizing_rod_niotic"),
           "powah:energizing_rod_spirited", 1),
    shaped("quartz + 2 nitro capacitors + casing + spirited rod -> a nitro rod",
           rod("powah:capacitor_nitro", "powah:energizing_rod_spirited"),
           "powah:energizing_rod_nitro", 1),
    shapeless("two basic capacitors -> one large capacitor",
              [("powah:capacitor_basic", 100), ("powah:capacitor_basic", 101)],
              "powah:capacitor_basic_large", 1),
    shaped("paste + energized steel + large capacitor -> 2 hardened capacitors",
           capacitor("powah:steel_energized"), "powah:capacitor_hardened", 2),
    shaped("paste + blazing crystal + large capacitor -> 2 blazing capacitors",
           capacitor("powah:crystal_blazing"), "powah:capacitor_blazing", 2),
    shaped("paste + niotic crystal + large capacitor -> a niotic capacitor",
           capacitor("powah:crystal_niotic"), "powah:capacitor_niotic", 1),
    shaped("paste + spirited crystal + large capacitor -> a spirited capacitor",
           capacitor("powah:crystal_spirited"), "powah:capacitor_spirited", 1),
    shaped("paste + nitro crystal + large capacitor -> a nitro capacitor",
           capacitor("powah:crystal_nitro"), "powah:capacitor_nitro", 1),
    shaped("4 energized steel + 2 hardened capacitors + basic cell + casing -> a hardened cell",
           CELL_HARDENED, "powah:energy_cell_hardened", 1),
    shaped("4 blazing crystals + 2 blazing capacitors + hardened cell + casing -> a blazing cell",
           cell("powah:crystal_blazing", "powah:capacitor_blazing",
                "powah:energy_cell_hardened"), "powah:energy_cell_blazing", 1),
    shaped("4 niotic crystals + 2 niotic capacitors + blazing cell + casing -> a niotic cell",
           cell("powah:crystal_niotic", "powah:capacitor_niotic",
                "powah:energy_cell_blazing"), "powah:energy_cell_niotic", 1),
    shaped("4 spirited crystals + 2 spirited capacitors + niotic cell + casing -> a spirited cell",
           cell("powah:crystal_spirited", "powah:capacitor_spirited",
                "powah:energy_cell_niotic"), "powah:energy_cell_spirited", 1),
    shaped("4 nitro crystals + 2 nitro capacitors + spirited cell + casing -> a nitro cell",
           cell("powah:crystal_nitro", "powah:capacitor_nitro",
                "powah:energy_cell_spirited"), "powah:energy_cell_nitro", 1),
    shapeless("nine blazing crystals -> one blazing crystal block",
              [("powah:crystal_blazing", slot) for slot in range(100, 109)],
              "powah:blazing_crystal_block", 1),
    shapeless("one blazing crystal block -> nine blazing crystals",
              [("powah:blazing_crystal_block", 100)],
              "powah:crystal_blazing", 9),
    # --- slice 6: the furnator ladder ---------------------------------------
    shaped("iron + basic capacitor + casing + starter furnator -> a basic furnator",
           FURNATOR_BASIC, "powah:furnator_basic", 1),
    shaped("steel + hardened capacitor + casing + basic furnator -> a hardened furnator",
           furnator("powah:steel_energized", "powah:capacitor_hardened",
                    "powah:furnator_basic"),
           "powah:furnator_hardened", 1),
    shaped("blazing crystal + blazing capacitor + casing + hardened furnator -> a blazing furnator",
           furnator("powah:crystal_blazing", "powah:capacitor_blazing",
                    "powah:furnator_hardened"),
           "powah:furnator_blazing", 1),
    shaped("niotic crystal + niotic capacitor + casing + blazing furnator -> a niotic furnator",
           furnator("powah:crystal_niotic", "powah:capacitor_niotic",
                    "powah:furnator_blazing"),
           "powah:furnator_niotic", 1),
    shaped("spirited crystal + spirited capacitor + casing + niotic furnator -> a spirited furnator",
           furnator("powah:crystal_spirited", "powah:capacitor_spirited",
                    "powah:furnator_niotic"),
           "powah:furnator_spirited", 1),
    shaped("nitro crystal + nitro capacitor + casing + spirited furnator -> a nitro furnator",
           furnator("powah:crystal_nitro", "powah:capacitor_nitro",
                    "powah:furnator_spirited"),
           "powah:furnator_nitro", 1),
    # --- slice 6: the cable ladder, both of the jar's recipes per tier ------
    shaped("6 rods + starter cable + basic capacitor -> 6 basic cables",
           cable("powah:capacitor_basic", "powah:energy_cable_starter"),
           "powah:energy_cable_basic", 6),
    shaped("6 rods + iron + basic capacitor -> 12 basic cables",
           cable("powah:capacitor_basic", "minecraft:iron_ingot"),
           "powah:energy_cable_basic", 12),
    shaped("6 rods + basic cable + hardened capacitor -> 6 hardened cables",
           cable("powah:capacitor_hardened", "powah:energy_cable_basic"),
           "powah:energy_cable_hardened", 6),
    shaped("6 rods + energized steel + hardened capacitor -> 12 hardened cables",
           cable("powah:capacitor_hardened", "powah:steel_energized"),
           "powah:energy_cable_hardened", 12),
    shaped("6 rods + hardened cable + blazing capacitor -> 6 blazing cables",
           cable("powah:capacitor_blazing", "powah:energy_cable_hardened"),
           "powah:energy_cable_blazing", 6),
    shaped("6 rods + blazing crystal + blazing capacitor -> 12 blazing cables",
           cable("powah:capacitor_blazing", "powah:crystal_blazing"),
           "powah:energy_cable_blazing", 12),
    shaped("6 rods + blazing cable + niotic capacitor -> 6 niotic cables",
           cable("powah:capacitor_niotic", "powah:energy_cable_blazing"),
           "powah:energy_cable_niotic", 6),
    shaped("6 rods + niotic crystal + niotic capacitor -> 12 niotic cables",
           cable("powah:capacitor_niotic", "powah:crystal_niotic"),
           "powah:energy_cable_niotic", 12),
    shaped("6 rods + niotic cable + spirited capacitor -> 6 spirited cables",
           cable("powah:capacitor_spirited", "powah:energy_cable_niotic"),
           "powah:energy_cable_spirited", 6),
    shaped("6 rods + spirited crystal + spirited capacitor -> 12 spirited cables",
           cable("powah:capacitor_spirited", "powah:crystal_spirited"),
           "powah:energy_cable_spirited", 12),
    shaped("6 rods + spirited cable + nitro capacitor -> 6 nitro cables",
           cable("powah:capacitor_nitro", "powah:energy_cable_spirited"),
           "powah:energy_cable_nitro", 6),
    shaped("6 rods + nitro crystal + nitro capacitor -> 12 nitro cables",
           cable("powah:capacitor_nitro", "powah:crystal_nitro"),
           "powah:energy_cable_nitro", 12),
    # --- slice 8: the discharger ladder --------------------------------------
    shaped("6 paste + 2 tiny capacitors + casing -> a starter discharger",
           discharger("powah:capacitor_basic_tiny"),
           "powah:energy_discharger_starter", 1),
    shaped("6 paste + 2 basic capacitors + casing -> a basic discharger",
           discharger("powah:capacitor_basic"),
           "powah:energy_discharger_basic", 1),
    shaped("6 paste + 2 hardened capacitors + casing -> a hardened discharger",
           discharger("powah:capacitor_hardened"),
           "powah:energy_discharger_hardened", 1),
    shaped("6 paste + 2 blazing capacitors + casing -> a blazing discharger",
           discharger("powah:capacitor_blazing"),
           "powah:energy_discharger_blazing", 1),
    shaped("6 paste + 2 niotic capacitors + casing -> a niotic discharger",
           discharger("powah:capacitor_niotic"),
           "powah:energy_discharger_niotic", 1),
    shaped("6 paste + 2 spirited capacitors + casing -> a spirited discharger",
           discharger("powah:capacitor_spirited"),
           "powah:energy_discharger_spirited", 1),
    shaped("6 paste + 2 nitro capacitors + casing -> a nitro discharger",
           discharger("powah:capacitor_nitro"),
           "powah:energy_discharger_nitro", 1),
    # --- slice 9: the hopper ladder -----------------------------------------
    shaped("5 paste + 2 tiny capacitors + casing + 2 hoppers -> a starter hopper",
           hopper("powah:capacitor_basic_tiny", "minecraft:hopper"),
           "powah:energy_hopper_starter", 1),
    shaped("5 paste + 2 basic capacitors + casing + starter hopper -> a basic hopper",
           hopper("powah:capacitor_basic", "powah:energy_hopper_starter"),
           "powah:energy_hopper_basic", 1),
    shaped("5 paste + 2 hardened capacitors + casing + basic hopper -> a hardened hopper",
           hopper("powah:capacitor_hardened", "powah:energy_hopper_basic"),
           "powah:energy_hopper_hardened", 1),
    shaped("5 paste + 2 blazing capacitors + casing + hardened hopper -> a blazing hopper",
           hopper("powah:capacitor_blazing", "powah:energy_hopper_hardened"),
           "powah:energy_hopper_blazing", 1),
    shaped("5 paste + 2 niotic capacitors + casing + blazing hopper -> a niotic hopper",
           hopper("powah:capacitor_niotic", "powah:energy_hopper_blazing"),
           "powah:energy_hopper_niotic", 1),
    shaped("5 paste + 2 spirited capacitors + casing + niotic hopper -> a spirited hopper",
           hopper("powah:capacitor_spirited", "powah:energy_hopper_niotic"),
           "powah:energy_hopper_spirited", 1),
    shaped("5 paste + 2 nitro capacitors + casing + spirited hopper -> a nitro hopper",
           hopper("powah:capacitor_nitro", "powah:energy_hopper_spirited"),
           "powah:energy_hopper_nitro", 1),
    # --- slice 10: the solar panel ladder, and the pane the starter needs ----
    shaped("4 paste + 4 lapis + a glass pane -> a photoelectric pane",
           {"powah:dielectric_paste": [100, 102, 106, 108],
            "minecraft:lapis_lazuli": [101, 103, 105, 107],
            "minecraft:glass_pane": [104]},
           "powah:photoelectric_pane", 1),
    shaped("3 panes + 2 tiny capacitors + casing + 3 paste -> a starter solar panel",
           PANEL_STARTER, "powah:solar_panel_starter", 1),
    shaped("3 starter panels + 2 basic capacitors + casing + 3 iron -> a basic solar panel",
           panel("powah:capacitor_basic", "powah:solar_panel_starter", "minecraft:iron_ingot"),
           "powah:solar_panel_basic", 1),
    shaped("3 basic panels + 2 hardened capacitors + casing + 3 steel -> a hardened solar panel",
           panel("powah:capacitor_hardened", "powah:solar_panel_basic", "powah:steel_energized"),
           "powah:solar_panel_hardened", 1),
    shaped("3 hardened panels + 2 blazing capacitors + casing + 3 blazing crystals -> a blazing solar panel",
           panel("powah:capacitor_blazing", "powah:solar_panel_hardened", "powah:crystal_blazing"),
           "powah:solar_panel_blazing", 1),
    shaped("3 blazing panels + 2 niotic capacitors + casing + 3 niotic crystals -> a niotic solar panel",
           panel("powah:capacitor_niotic", "powah:solar_panel_blazing", "powah:crystal_niotic"),
           "powah:solar_panel_niotic", 1),
    shaped("3 niotic panels + 2 spirited capacitors + casing + 3 spirited crystals -> a spirited solar panel",
           panel("powah:capacitor_spirited", "powah:solar_panel_niotic", "powah:crystal_spirited"),
           "powah:solar_panel_spirited", 1),
    shaped("3 spirited panels + 2 nitro capacitors + casing + 3 nitro crystals -> a nitro solar panel",
           panel("powah:capacitor_nitro", "powah:solar_panel_spirited", "powah:crystal_nitro"),
           "powah:solar_panel_nitro", 1),
    # --- slice 11: the ender cell and ender gate ladders -----------------------
    shaped("4 obsidian + 4 iron nuggets + an ender core -> a starter ender cell",
           ender_cell("minecraft:iron_nugget"), "powah:ender_cell_starter", 1),
    shaped("4 obsidian + 4 iron ingots + an ender core -> a basic ender cell",
           ender_cell("minecraft:iron_ingot"), "powah:ender_cell_basic", 1),
    shaped("4 obsidian + 4 energized steel + an ender core -> a hardened ender cell",
           ender_cell("powah:steel_energized"), "powah:ender_cell_hardened", 1),
    shaped("4 obsidian + 4 blazing crystals + an ender core -> a blazing ender cell",
           ender_cell("powah:crystal_blazing"), "powah:ender_cell_blazing", 1),
    shaped("4 obsidian + 4 niotic crystals + an ender core -> a niotic ender cell",
           ender_cell("powah:crystal_niotic"), "powah:ender_cell_niotic", 1),
    shaped("4 obsidian + 4 spirited crystals + an ender core -> a spirited ender cell",
           ender_cell("powah:crystal_spirited"), "powah:ender_cell_spirited", 1),
    shaped("4 obsidian + 4 nitro crystals + an ender core -> a nitro ender cell",
           ender_cell("powah:crystal_nitro"), "powah:ender_cell_nitro", 1),
    shaped("4 obsidian + 4 starter cables + an ender core -> 4 starter ender gates",
           ender_gate("starter"), "powah:ender_gate_starter", 4),
    shaped("4 obsidian + 4 basic cables + an ender core -> 4 basic ender gates",
           ender_gate("basic"), "powah:ender_gate_basic", 4),
    shaped("4 obsidian + 4 hardened cables + an ender core -> 4 hardened ender gates",
           ender_gate("hardened"), "powah:ender_gate_hardened", 4),
    shaped("4 obsidian + 4 blazing cables + an ender core -> 4 blazing ender gates",
           ender_gate("blazing"), "powah:ender_gate_blazing", 4),
    shaped("4 obsidian + 4 niotic cables + an ender core -> 4 niotic ender gates",
           ender_gate("niotic"), "powah:ender_gate_niotic", 4),
    shaped("4 obsidian + 4 spirited cables + an ender core -> 4 spirited ender gates",
           ender_gate("spirited"), "powah:ender_gate_spirited", 4),
    shaped("4 obsidian + 4 nitro cables + an ender core -> 4 nitro ender gates",
           ender_gate("nitro"), "powah:ender_gate_nitro", 4),
    # --- slice 12: the player transmitters, the card and its ingredients -----
    shaped("aerial pearl + 2 tiny capacitors + casing + rod -> a starter player transmitter",
           transmitter("powah:player_aerial_pearl", "powah:capacitor_basic_tiny"),
           "powah:player_transmitter_starter", 1),
    shaped("starter transmitter + 2 basic capacitors + casing + rod -> a basic transmitter",
           transmitter("powah:player_transmitter_starter", "powah:capacitor_basic"),
           "powah:player_transmitter_basic", 1),
    shaped("basic transmitter + 2 hardened capacitors + casing + rod -> a hardened transmitter",
           transmitter("powah:player_transmitter_basic", "powah:capacitor_hardened"),
           "powah:player_transmitter_hardened", 1),
    shaped("hardened transmitter + 2 blazing capacitors + casing + rod -> a blazing transmitter",
           transmitter("powah:player_transmitter_hardened", "powah:capacitor_blazing"),
           "powah:player_transmitter_blazing", 1),
    shaped("blazing transmitter + 2 niotic capacitors + casing + rod -> a niotic transmitter",
           transmitter("powah:player_transmitter_blazing", "powah:capacitor_niotic"),
           "powah:player_transmitter_niotic", 1),
    shaped("niotic transmitter + 2 spirited capacitors + casing + rod -> a spirited transmitter",
           transmitter("powah:player_transmitter_niotic", "powah:capacitor_spirited"),
           "powah:player_transmitter_spirited", 1),
    shaped("spirited transmitter + 2 nitro capacitors + casing + rod -> a nitro transmitter",
           transmitter("powah:player_transmitter_spirited", "powah:capacitor_nitro"),
           "powah:player_transmitter_nitro", 1),
    shaped("2 horizontal dielectric rods -> a blank card",
           {"powah:dielectric_rod_horizontal": [100, 103]},
           "powah:blank_card", 1),
    # `"br"/"rf"`: a two-by-two pattern sits at the grid's top left (100,101 / 103,104).
    shaped("blank card + 2 redstone + rotten flesh -> a binding card",
           {"powah:blank_card": [100],
            "minecraft:redstone": [101, 103],
            "minecraft:rotten_flesh": [104]},
           "powah:binding_card", 1),
    shaped("4 paste + 4 iron bars + an ender pearl -> an aerial pearl",
           {"powah:dielectric_paste": [100, 102, 106, 108],
            "minecraft:iron_bars": [101, 103, 105, 107],
            "minecraft:ender_pearl": [104]},
           "powah:aerial_pearl", 1),
    # --- slice 18: the seven battery items (the jar's own shaped recipes) ----
    shaped("paste + capacitor + redstone -> a starter battery",
           BATTERY_STARTER, "powah:battery_starter", 1),
    shaped("iron + large capacitor + starter battery -> a basic battery",
           battery("minecraft:iron_ingot", "powah:capacitor_basic_large",
                   "powah:battery_starter"), "powah:battery_basic", 1),
    shaped("steel + hardened capacitor + basic battery -> a hardened battery",
           battery("powah:steel_energized", "powah:capacitor_hardened",
                   "powah:battery_basic"), "powah:battery_hardened", 1),
    shaped("blazing crystal + blazing capacitor + hardened battery -> a blazing battery",
           battery("powah:crystal_blazing", "powah:capacitor_blazing",
                   "powah:battery_hardened"), "powah:battery_blazing", 1),
    shaped("niotic crystal + niotic capacitor + blazing battery -> a niotic battery",
           battery("powah:crystal_niotic", "powah:capacitor_niotic",
                   "powah:battery_blazing"), "powah:battery_niotic", 1),
    shaped("spirited crystal + spirited capacitor + niotic battery -> a spirited battery",
           battery("powah:crystal_spirited", "powah:capacitor_spirited",
                   "powah:battery_niotic"), "powah:battery_spirited", 1),
    shaped("nitro crystal + nitro capacitor + spirited battery -> a nitro battery",
           battery("powah:crystal_nitro", "powah:capacitor_nitro",
                   "powah:battery_spirited"), "powah:battery_nitro", 1),

    # --- slice 19: the wrench (the jar's `wrench.json` shaped pattern) ----------
    # `" ip"/" pi"/"p  "`: two iron ingots and three dielectric paste. The item is
    # `stacksTo(1)` upstream, so the craft yields one wrench. The middle row is
    # `" pi"` (space, paste, iron), so its two cells are 104 and 105 — not 103.
    shaped("iron + dielectric paste -> a wrench",
           {"minecraft:iron_ingot": [101, 105],
            "powah:dielectric_paste": [102, 104, 106]},
           "powah:wrench", 1),

    # --- slice 22: the seven magmators (the jar's ring shape, as the furnators) --
    # `ggg/cdc/gfg`: the tier's material round the ring, its capacitor beside the
    # casing, and the bucket (starter) or the previous tier's magmator below.
    shaped("paste + tiny capacitor + bucket -> a starter magmator",
           furnator("powah:dielectric_paste", "powah:capacitor_basic_tiny",
                    "minecraft:bucket"), "powah:magmator_starter", 1),
    shaped("iron + basic capacitor + starter magmator -> a basic magmator",
           furnator("minecraft:iron_ingot", "powah:capacitor_basic",
                    "powah:magmator_starter"), "powah:magmator_basic", 1),
    shaped("steel + hardened capacitor + basic magmator -> a hardened magmator",
           furnator("powah:steel_energized", "powah:capacitor_hardened",
                    "powah:magmator_basic"), "powah:magmator_hardened", 1),
    shaped("blazing crystal + blazing capacitor + hardened magmator -> a blazing magmator",
           furnator("powah:crystal_blazing", "powah:capacitor_blazing",
                    "powah:magmator_hardened"), "powah:magmator_blazing", 1),
    shaped("niotic crystal + niotic capacitor + blazing magmator -> a niotic magmator",
           furnator("powah:crystal_niotic", "powah:capacitor_niotic",
                    "powah:magmator_blazing"), "powah:magmator_niotic", 1),
    shaped("spirited crystal + spirited capacitor + niotic magmator -> a spirited magmator",
           furnator("powah:crystal_spirited", "powah:capacitor_spirited",
                    "powah:magmator_niotic"), "powah:magmator_spirited", 1),
    shaped("nitro crystal + nitro capacitor + spirited magmator -> a nitro magmator",
           furnator("powah:crystal_nitro", "powah:capacitor_nitro",
                    "powah:magmator_spirited"), "powah:magmator_nitro", 1),
    # --- slice 23: the plate and the thermo generator ladder -------------------
    shaped("blaze powder + redstone + tiny capacitor -> a thermoelectric plate",
           {"minecraft:blaze_powder": [100, 102, 106, 108],
            "minecraft:redstone": [101, 103, 105, 107],
            "powah:capacitor_basic_tiny": [104]},
           "powah:thermoelectric_plate", 1),
    shaped("3 paste + 2 tiny capacitors + casing + 3 plates -> a starter thermo",
           THERMO_STARTER, "powah:thermo_generator_starter", 1),
    shaped("paste + iron + basic capacitor + casing + plates + starter -> a basic thermo",
           thermo("minecraft:iron_ingot", "powah:capacitor_basic",
                  "powah:thermo_generator_starter"), "powah:thermo_generator_basic", 1),
    shaped("paste + steel + hardened capacitor + casing + plates + basic -> a hardened thermo",
           thermo("powah:steel_energized", "powah:capacitor_hardened",
                  "powah:thermo_generator_basic"), "powah:thermo_generator_hardened", 1),
    shaped("paste + blazing crystal + blazing capacitor + plates + hardened -> a blazing thermo",
           thermo("powah:crystal_blazing", "powah:capacitor_blazing",
                  "powah:thermo_generator_hardened"), "powah:thermo_generator_blazing", 1),
    shaped("paste + niotic crystal + niotic capacitor + plates + blazing -> a niotic thermo",
           thermo("powah:crystal_niotic", "powah:capacitor_niotic",
                  "powah:thermo_generator_blazing"), "powah:thermo_generator_niotic", 1),
    shaped("paste + spirited crystal + spirited capacitor + plates + niotic -> a spirited thermo",
           thermo("powah:crystal_spirited", "powah:capacitor_spirited",
                  "powah:thermo_generator_niotic"), "powah:thermo_generator_spirited", 1),
    shaped("paste + nitro crystal + nitro capacitor + plates + spirited -> a nitro thermo",
           thermo("powah:crystal_nitro", "powah:capacitor_nitro",
                  "powah:thermo_generator_spirited"), "powah:thermo_generator_nitro", 1),
    # --- slice 25: the seven reactors (four a craft each, the jar's count) -------
    # Starter `ulu/lcl/ulu`: four uraninite, four tiny capacitors, a casing.
    # Tiers `rlr/lul/rlr`: four of the reactor below, four of the tier's
    # capacitor, one uraninite in the centre.
    shaped("4 uraninite + 4 tiny capacitors + casing -> 4 starter reactors",
           {"powah:uraninite": [100, 102, 106, 108],
            "powah:capacitor_basic_tiny": [101, 103, 105, 107],
            "powah:dielectric_casing": [104]},
           "powah:reactor_starter", 4),
    shaped("4 starter reactors + 4 large capacitors + uraninite -> 4 basic reactors",
           {"powah:reactor_starter": [100, 102, 106, 108],
            "powah:capacitor_basic_large": [101, 103, 105, 107],
            "powah:uraninite": [104]},
           "powah:reactor_basic", 4),
    shaped("4 basic reactors + 4 hardened capacitors + uraninite -> 4 hardened reactors",
           {"powah:reactor_basic": [100, 102, 106, 108],
            "powah:capacitor_hardened": [101, 103, 105, 107],
            "powah:uraninite": [104]},
           "powah:reactor_hardened", 4),
    shaped("4 hardened reactors + 4 blazing capacitors + uraninite -> 4 blazing reactors",
           {"powah:reactor_hardened": [100, 102, 106, 108],
            "powah:capacitor_blazing": [101, 103, 105, 107],
            "powah:uraninite": [104]},
           "powah:reactor_blazing", 4),
    shaped("4 blazing reactors + 4 niotic capacitors + uraninite -> 4 niotic reactors",
           {"powah:reactor_blazing": [100, 102, 106, 108],
            "powah:capacitor_niotic": [101, 103, 105, 107],
            "powah:uraninite": [104]},
           "powah:reactor_niotic", 4),
    shaped("4 niotic reactors + 4 spirited capacitors + uraninite -> 4 spirited reactors",
           {"powah:reactor_niotic": [100, 102, 106, 108],
            "powah:capacitor_spirited": [101, 103, 105, 107],
            "powah:uraninite": [104]},
           "powah:reactor_spirited", 4),
    shaped("4 spirited reactors + 4 nitro capacitors + uraninite -> 4 nitro reactors",
           {"powah:reactor_spirited": [100, 102, 106, 108],
            "powah:capacitor_nitro": [101, 103, 105, 107],
            "powah:uraninite": [104]},
           "powah:reactor_nitro", 4),
    # --- slice 28: the uraninite storage block, both jar recipes --------------
    # Both are shapeless in the jar (`recipe/crafting/uraninite_block.json`,
    # `recipe/crafting/uraninite.json`): nine uraninite cells craft one block,
    # one block crafts back to nine uraninite.
    shapeless("9 uraninite cells -> 1 uraninite block",
              [("powah:uraninite", slot) for slot in range(100, 109)],
              "powah:uraninite_block", 1),
    shapeless("1 uraninite block -> 9 uraninite",
              [("powah:uraninite_block", 100)],
              "powah:uraninite", 9),
    # --- slice 31: the four crystal storage blocks, both jar recipes each ----
    # All shapeless in the jar (`RecipeProvider.java:1356-1422`): nine cells of
    # the material craft one block, one block crafts back to nine cells.
    shapeless("9 energized steel cells -> 1 energized steel block",
              [("powah:steel_energized", slot) for slot in range(100, 109)],
              "powah:energized_steel_block", 1),
    shapeless("1 energized steel block -> 9 energized steel",
              [("powah:energized_steel_block", 100)],
              "powah:steel_energized", 9),
    shapeless("9 niotic crystals -> 1 niotic crystal block",
              [("powah:crystal_niotic", slot) for slot in range(100, 109)],
              "powah:niotic_crystal_block", 1),
    shapeless("1 niotic crystal block -> 9 niotic crystals",
              [("powah:niotic_crystal_block", 100)],
              "powah:crystal_niotic", 9),
    shapeless("9 spirited crystals -> 1 spirited crystal block",
              [("powah:crystal_spirited", slot) for slot in range(100, 109)],
              "powah:spirited_crystal_block", 1),
    shapeless("1 spirited crystal block -> 9 spirited crystals",
              [("powah:spirited_crystal_block", 100)],
              "powah:crystal_spirited", 9),
    shapeless("9 nitro crystals -> 1 nitro crystal block",
              [("powah:crystal_nitro", slot) for slot in range(100, 109)],
              "powah:nitro_crystal_block", 1),
    shapeless("1 nitro crystal block -> 9 nitro crystals",
              [("powah:nitro_crystal_block", 100)],
              "powah:crystal_nitro", 9),
]


def main():
    sock, ctl, x, y, z = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
    selftest = os.environ.get("SELFTEST") == "1"

    def run(*args):
        out = subprocess.run([ctl, "--socket", sock, "--timeout", "30", *args],
                             text=True, capture_output=True)
        try:
            return json.loads(out.stdout)
        except json.JSONDecodeError:
            raise SystemExit(f"ctl {' '.join(args)}: {out.stdout}{out.stderr}")

    def wait(ticks=2):
        run("wait", str(ticks))

    def counts():
        return run("inventory").get("counts", {})

    def slots():
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"no menu is open: {screen}")
        return screen["slots"]

    def slot_of(number):
        return next((s for s in slots() if s["slot"] == number), None)

    def find(item):
        for slot in slots():
            if slot.get("item") == item and slot["slot"] < 100:
                return slot["slot"]
        raise SystemExit(f"missing ingredient {item} in the inventory")

    def empty_slot():
        for slot in slots():
            if not slot.get("item") and slot["slot"] < 100:
                return slot["slot"]
        raise SystemExit("no empty inventory slot to take the result into")

    def setup(given):
        """Open a fresh crafting table with exactly `given` in the inventory.

        The interact is retried: it answers "no face of block ... is visible" or
        "out of reach" when the player drifted or fell, and every click after it
        would then land in the inventory instead of the grid — the failure this
        cost the slice-5 run (12 cases read "got None xNone" from a screen that
        was not the table).
        """
        try:
            run("close")
        except SystemExit:
            pass
        wait(3)
        run("setblock", x, y, z, "minecraft:air")
        run("setblock", x, y, z, "minecraft:crafting_table")
        run("command", "gamemode survival @s")
        run("command", "clear @s")
        wait(2)
        for item, count in given:
            run("give", item, str(count))
        wait(3)
        # Stand two and a half blocks away and face the table: `interact` refuses
        # a face the player's eye cannot see, and standing right beside it puts
        # the eye above the block (measured: "no face of block ... is visible").
        for _ in range(4):
            run("command", f"tp @s {float(x) - 2.5} {y} {float(z) + 0.5}")
            run("look-at-block", x, y, z)
            wait(2)
            run("interact", x, y, z)
            wait(4)
            screen = run("screen")
            if any(slot["slot"] == RESULT for slot in screen.get("slots", [])):
                return
        raise SystemExit(f"could not open the crafting table at {x},{y},{z}: {screen}")

    def place(item, targets):
        """Place one ITEM into each target slot.

        A pickup puts as many into the grid as the stack holds: a right click with
        an empty cursor places nothing, and the cells, the rods and the orb stack
        to one, so one pickup per slot is what those recipes need.
        """
        remaining = list(targets)
        while remaining:
            source = find(item)
            stack = slot_of(source) or {}
            per_pickup = max(1, int(stack.get("count") or 1))
            run("click-slot", str(source))
            wait(1)
            for target in remaining[:per_pickup]:
                run("click-slot", str(target), "right")
                wait(1)
            del remaining[:per_pickup]
            run("click-slot", str(source))
            wait(2)

    failures = []

    def fail(message):
        failures.append(message)
        print(f"FAIL: {message}", file=sys.stderr)

    # `CRAFT_ONLY=battery` limits a bounded verdict leg to the family it adds;
    # with no filter the full replay proves every carried recipe as before.
    only = os.environ.get("CRAFT_ONLY", "")
    cases = [case for case in CASES
             if not only or only in case["want"][0] or only in case["label"]]
    if not cases:
        raise SystemExit(f"CRAFT_ONLY={only!r} matched no recipe")
    for index, case in enumerate(cases):
        want_item, want_count = case["want"]
        # One item per grid slot, plus the count the pattern repeats a slot by.
        given = {}
        for item, targets in case["place"].items():
            given[item] = given.get(item, 0) + len(targets)
        given_list = sorted(given.items())

        setup(given_list)
        before = counts()
        for item, targets in case["place"].items():
            place(item, targets)

        result = slot_of(RESULT)
        got = result.get("item") if result else None
        got_count = result.get("count") if result else None
        expected = want_count + 1 if selftest and index == 0 else want_count
        print(f"{case['label']} -> {json.dumps(result)}")
        if got != want_item or got_count != expected:
            grid = [{"slot": s["slot"], "item": s.get("item")}
                    for s in slots() if 100 <= s["slot"] < 200]
            fail(f"{case['label']}: expected {expected} {want_item}, got {got} x{got_count}; "
                 f"grid {json.dumps(grid)}")
            if selftest and index == 0:
                # The selftest's whole point: the wrong count must be caught here.
                break
            run("close")
            continue
        if selftest and index == 0:
            fail(f"SELFTEST: the paste crafted {got_count}, the count this run "
                 f"expected — the assertion is not alive")
            break

        # Take the result, then assert the inventory moved by exactly the recipe.
        run("click-slot", str(RESULT))
        wait(2)
        run("click-slot", str(empty_slot()))
        wait(3)
        after = counts()
        made = after.get(want_item, 0) - before.get(want_item, 0)
        if made != want_count:
            fail(f"{case['label']}: the inventory gained {made} {want_item}, not {want_count}")
        for item, used in given.items():
            left = before.get(item, 0) - after.get(item, 0)
            if left != used:
                fail(f"{case['label']}: {item} fell by {left}, not the {used} it used")
        if case["remainder"]:
            item, count = case["remainder"]
            held = [s for s in slots() if s["slot"] in GRID and s.get("item") == item]
            if len(held) != count or held[0].get("count") != count:
                fail(f"{case['label']}: the grid does not hold {count} {item} as the "
                     f"crafting remainder (slots: {held})")
        run("close")
        wait(2)

    # The off-pattern controls: the furnator's shape with a stick where the
    # dielectric casing belongs must leave the result empty, and so must the orb's
    # shape with a stick where its casing belongs. The casing is in the inventory
    # but not in the grid, so only the stick is out of place. A bounded leg
    # (`CRAFT_SKIP_CONTROLS=1`) skips them: each control's setup clears the
    # inventory, which would discard the crafted result the leg goes on to
    # place and mine. The full battery always runs them.
    controls = () if os.environ.get("CRAFT_SKIP_CONTROLS") else (
        ("furnator", FURNATOR, (104, "powah:dielectric_casing")),
        ("energizing orb", ENERGIZING_ORB, (104, "powah:dielectric_casing")),
        ("nitro cable", cable("powah:capacitor_nitro", "powah:crystal_nitro"),
         (104, "powah:capacitor_nitro")),
        ("solar panel", PANEL_STARTER, (104, "powah:dielectric_casing")),
    )
    for label, pattern, stand_in in controls:
        given = {}
        for item, targets in pattern.items():
            if targets == [stand_in[0]]:
                continue
            given[item] = len(targets)
        given["minecraft:stick"] = 1
        setup(sorted(given.items()))
        for item, targets in pattern.items():
            if targets == [stand_in[0]]:
                continue
            place(item, targets)
        place("minecraft:stick", [stand_in[0]])
        result = slot_of(RESULT)
        print(f"{label} shape with a stick -> {json.dumps(result)}")
        if result and result.get("item"):
            fail(f"the {label} stick control crafted {result['item']} "
                 f"x{result.get('count')}")
        run("close")
        wait(2)
    run("command", "gamemode creative @s")

    if failures:
        raise SystemExit(1)
    if only:
        print(f"recipe PASS: all {len(cases)} {only} recipes craft their declared output id and "
              "count, and every ingredient is consumed")
        return
    print("recipe PASS: every carried recipe — the eight material recipes, the three machines, "
          "the basic cell, slice 5's orb, seven rods, six capacitors, five cells and the blazing "
          "crystal block both ways, slice 6's six furnator tiers and twelve cable recipes, "
          "slice 8's seven dischargers, slice 9's seven hoppers, slice 10's photoelectric pane "
          "and seven solar panels, slice 11's fourteen ender cells and gates and slice 12's seven "
          "player transmitters, binding card, blank card and aerial pearl — crafts its declared "
          "output id and count, every ingredient is "
          "consumed, the lava bucket leaves its bucket, and all four off-pattern grids leave the "
          "result empty")


if __name__ == "__main__":
    main()
