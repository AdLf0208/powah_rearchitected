#!/usr/bin/env python3
"""Carry slice 24's uraninite ores out of Powah 6.2.10 into this package.

    python3 tools/carry_slice24.py           # write the files
    python3 tools/carry_slice24.py --check   # verify the tree already matches

The jar ships three ore grades (poor, regular, dense), each in a stone and a
deepslate host — six ore blocks, three configured features, three placed
features and three `neoforge:add_features` biome modifiers — plus the two
plain items its loot and recipes turn through (`powah:uraninite_raw`,
`powah:uraninite`). Every blockstate, model, texture, item definition,
placed feature, biome modifier, `c:` ore tag, smelting/blasting recipe
and advancement is carried byte-for-byte from the raw carry. What is patched,
and why:

* `data/powah/horizon/block/<ore>.json` — the carry guesses the plain
  `minecraft:stone` template, which would give every ore the template's
  numbers. Upstream's blocks are `DropExperienceBlock`s over
  `Properties.rock(hardness, 8.0)` (poor 3.0, regular 3.2, dense 4.0, stone
  sound) and `Properties.deepslate()` (4.5/3.0, deepslate sound), all
  `requiresCorrectToolForDrops` (`Blcks.java:64-75`, `lib/block/Properties.java`
  at tag v6.2.10), so the definitions are written on the stone/deepslate
  templates with those numbers — the oritech 0.2.22 ore-declaration shape.
* `data/powah/loot_table/blocks/<ore>.json` — **authored in the 26.3 shape**.
  The carry's tables still spell the silk-touch condition as a bare string,
  carry `bonus_rolls`, and write `rolls: 1.0` — the dialect checker refuses
  all three (measured on this slice's first package). The authored form is
  the one this package already ships for its own loot (typed condition
  object, no `bonus_rolls`, integral rolls) with the jar's alternatives,
  counts (1/2/4) and modifiers.
* `data/powah/worldgen/feature/<grade>.json` — **authored in the 26.3 shape**.
  The pin loads configured features from `worldgen/feature/` (the 1.21.1
  `worldgen/configured_feature/` folder is not loaded — pin test
  `configured_features_load_from_the_26_3_path`), with no `config` wrapper and
  a plain-string `state` (the prepared bundle's vanilla ore form). Every value
  (discard 0.0, size 5/4/3, the two tag_match targets) is the jar's.
* the six ore ids join the two vanilla tool tags (the jar's own
  `mineable/pickaxe` members; `needs_iron_tool` is `#c:ores/uraninite`
  upstream, written out here, as slice 6 did for the furnator tiers).
  No creative-tab membership: the jar's Powah tab is code and no ore's
  membership is readable from the artefact (oritech 0.2.22's deviation).

Not carried: `powah:uraninite_block` and its two crafting recipes (a storage
block, outside this slice's ore scope), the dry-ice worldgen files, and the
`uraninite_from_uranium` energizing row (its `c:ingots/uranium` tag is empty
in this world; the jar conditions the recipe on exactly that).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

# (grade, stone block, deepslate block, size, stone hardness, stone sounds)
GRADES = [
    ("uraninite_ore_poor", "uraninite_ore_poor", "deepslate_uraninite_ore_poor", 5, 3.0, "minecraft:stone"),
    ("uraninite_ore", "uraninite_ore", "deepslate_uraninite_ore", 4, 3.2, "minecraft:stone"),
    ("uraninite_ore_dense", "uraninite_ore_dense", "deepslate_uraninite_ore_dense", 3, 4.0, "minecraft:stone"),
]
ORES = [block for _, stone, deep, _, _, _ in GRADES for block in (stone, deep)]
ITEMS = ["uraninite", "uraninite_raw"]

CARRIED: list[str] = []
for block in ORES:
    CARRIED += [
        f"assets/powah/blockstates/{block}.json",
        f"assets/powah/models/block/{block}.json",
        f"assets/powah/models/item/{block}.json",
        f"assets/powah/items/{block}.json",
        f"assets/powah/textures/block/{block}.png",
    ]
for item in ITEMS:
    CARRIED += [
        f"data/powah/horizon/item/{item}.json",
        f"assets/powah/models/item/{item}.json",
        f"assets/powah/items/{item}.json",
    ]
CARRIED += [
    "assets/powah/textures/item/uraninite_crystal.png",
    "assets/powah/textures/item/uraninite_raw.png",
    "data/powah/recipe/smelting/uraninite_from_raw.json",
    "data/powah/recipe/smelting/uraninite_from_raw_blasting.json",
    "data/powah/advancement/recipes/misc/smelting/uraninite_from_raw.json",
    "data/powah/advancement/recipes/misc/smelting/uraninite_from_raw_blasting.json",
    "data/c/tags/block/ores/uraninite.json",
    "data/c/tags/block/ores/uraninite_regular.json",
    "data/c/tags/block/ores/uraninite_poor.json",
    "data/c/tags/block/ores/uraninite_dense.json",
    "data/c/tags/block/ores_in_ground/stone.json",
    "data/c/tags/block/ores_in_ground/deepslate.json",
    "data/c/tags/item/ores/uraninite.json",
    "data/c/tags/item/ores/uraninite_regular.json",
    "data/c/tags/item/ores/uraninite_poor.json",
    "data/c/tags/item/ores/uraninite_dense.json",
    "data/c/tags/item/ores_in_ground/stone.json",
    "data/c/tags/item/ores_in_ground/deepslate.json",
    "data/c/tags/item/raw_materials/uraninite.json",
]
for grade, _, _, _, _, _ in GRADES:
    CARRIED += [
        f"data/powah/worldgen/placed_feature/{grade}.json",
        f"data/powah/neoforge/biome_modifier/{grade}.json",
    ]

BLOCK_DEFS = [f"data/powah/horizon/block/{block}.json" for block in ORES]
LOOT = [f"data/powah/loot_table/blocks/{block}.json" for block in ORES]
# The jar's set_count per grade (poor 1, regular 2, dense 4 raw uraninite).
RAW_COUNT = {"poor": 1, "uraninite_ore": 2, "dense": 4}
FEATURES = [f"data/powah/worldgen/feature/{grade}.json" for grade, _, _, _, _, _ in GRADES]
LISTS = [
    "data/minecraft/tags/block/mineable/pickaxe.json",
    "data/minecraft/tags/block/needs_iron_tool.json",
]
ENTRIES = [f'"powah:{block}"' for block in ORES]


def block_def(block: str) -> bytes:
    """One ore block's declaration: the jar's hardness/resistance/sounds."""
    for _, stone, deep, _, hardness, _ in GRADES:
        if block == stone:
            template, resist, sounds, hard = "minecraft:stone", 8.0, "minecraft:stone", hardness
            break
        if block == deep:
            template, resist, sounds, hard = "minecraft:deepslate", 3.0, "minecraft:deepslate", 4.5
            break
    else:
        raise SystemExit(f"unknown ore block {block}")
    body = {
        "template": template,
        "properties": {
            "hardness": hard,
            "explosion_resistance": resist,
            "sounds": sounds,
            "requires_tool": True,
        },
        "item": True,
    }
    return (json.dumps(body, indent=2) + "\n").encode()


def feature(grade: str) -> bytes:
    """One configured feature in the 26.3 shape the pin decodes."""
    for name, stone, deep, size, _, _ in GRADES:
        if name == grade:
            break
    else:
        raise SystemExit(f"unknown grade {grade}")
    body = {
        "type": "minecraft:ore",
        "discard_chance_on_air_exposure": 0.0,
        "size": size,
        "targets": [
            {
                "state": f"powah:{stone}",
                "target": {
                    "predicate_type": "minecraft:tag_match",
                    "tag": "minecraft:stone_ore_replaceables",
                },
            },
            {
                "state": f"powah:{deep}",
                "target": {
                    "predicate_type": "minecraft:tag_match",
                    "tag": "minecraft:deepslate_ore_replaceables",
                },
            },
        ],
    }
    return (json.dumps(body, indent=2, sort_keys=True) + "\n").encode()


def loot(block: str) -> bytes:
    """One ore loot table in the 26.3 shape: silk touch keeps the block,
    otherwise the grade's count of raw uraninite (fortune ore_drops)."""
    grade = "poor" if block.endswith("_poor") else "dense" if block.endswith("_dense") else "uraninite_ore"
    body = {
        "type": "minecraft:block",
        "pools": [
            {
                "rolls": 1,
                "entries": [
                    {
                        "type": "minecraft:alternatives",
                        "children": [
                            {
                                "type": "minecraft:item",
                                "condition": {"type": "minecraft:tool/can_silk_touch"},
                                "name": f"powah:{block}",
                            },
                            {
                                "type": "minecraft:item",
                                "modifier": [
                                    {
                                        "type": "minecraft:set_count",
                                        "count": RAW_COUNT[grade],
                                        "add": False,
                                    },
                                    {
                                        "type": "minecraft:apply_bonus",
                                        "enchantment": "minecraft:fortune",
                                        "formula": "minecraft:ore_drops",
                                    },
                                    {"type": "minecraft:explosion_decay"},
                                ],
                                "name": "powah:uraninite_raw",
                            },
                        ],
                    }
                ],
            }
        ],
        "random_sequence": f"powah:blocks/{block}",
    }
    return (json.dumps(body, indent=2) + "\n").encode()


def expected(path: str) -> bytes:
    if path in LOOT:
        return loot(Path(path).stem)
    if path in BLOCK_DEFS:
        return block_def(Path(path).stem)
    if path in FEATURES:
        return feature(Path(path).stem)
    return (CARRY / path).read_bytes()


def with_entries(path: str) -> bytes:
    """The list file with every ore id appended once, formatting untouched."""
    lines = (PORT / path).read_text().splitlines(keepends=True)
    for entry in ENTRIES:
        if any(entry in line for line in lines):
            continue
        for i in range(len(lines) - 1, -1, -1):
            if lines[i].lstrip().startswith('"'):
                comma = "" if lines[i].rstrip().endswith(",") else ","
                indent = lines[i][: len(lines[i]) - len(lines[i].lstrip())]
                lines.insert(i + 1, f"{indent}{entry}\n")
                lines[i] = lines[i].rstrip("\n") + comma + "\n"
                break
        else:
            raise SystemExit(f"no array entries in {path}")
    return "".join(lines).encode()


def main() -> None:
    check = "--check" in sys.argv
    bad = []
    for path in CARRIED + BLOCK_DEFS + FEATURES + LOOT:
        want = expected(path)
        got = (PORT / path).read_bytes() if (PORT / path).exists() else b""
        if got != want:
            bad.append(path)
            if not check:
                (PORT / path).parent.mkdir(parents=True, exist_ok=True)
                (PORT / path).write_bytes(want)
    for path in LISTS:
        text = (PORT / path).read_text()
        if check:
            if any(text.count(entry) != 1 for entry in ENTRIES):
                bad.append(path)
            continue
        want = with_entries(path)
        if text.encode() != want:
            bad.append(path)
            (PORT / path).write_bytes(want)
    total = len(CARRIED) + len(BLOCK_DEFS) + len(FEATURES) + len(LOOT)
    if check:
        if bad:
            raise SystemExit(f"slice 24 tree does not match: {', '.join(bad)}")
        print(f"slice 24: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 24: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
