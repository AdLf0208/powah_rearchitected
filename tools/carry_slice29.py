#!/usr/bin/env python3
"""Carry slice 29's dry ice out of Powah 6.2.10 into this package.

    python3 tools/carry_slice29.py           # write the files
    python3 tools/carry_slice29.py --check   # verify the tree already matches

The jar ships `powah:dry_ice` as a plain stone-kind block
(`block/Blcks.java:76`: `Properties.rock(2.0f, 8.0f)` — stone map colour and
sound, strength 2.0/8.0, `requiresCorrectToolForDrops`;
`lib/block/Properties.java:11-17`) plus an ore-shaped worldgen pair: a
configured feature (`world/gen/Features.java:54`, size 17, both the stone and
deepslate `tag_match` targets write dry ice), a placed feature (9 veins,
height uniform above_bottom 0..absolute 64, `Features.java:65`), and a
`neoforge:add_features` biome modifier onto `#powah:has_dry_ice`
(`Features.java:107-108`). Every blockstate, model, item definition, texture,
placed feature, biome modifier, loot table and `c:ices/dry` tag is carried
byte-for-byte from the raw carry. What is authored, and why (the slice-24
route):

* `data/powah/horizon/block/dry_ice.json` — the carry guesses the bare
  `minecraft:stone` template with no properties. The declaration is written
  on the ore blocks' own row (template `minecraft:stone`, hardness 2.0,
  explosion resistance 8.0, `minecraft:stone` sounds, `requires_tool`) — the
  numbers `Properties.rock(2.0, 8.0)` carries.
* `data/powah/worldgen/feature/dry_ice.json` — **authored in the 26.3
  shape**, as slice 24's three features: the pin loads configured features
  from `worldgen/feature/` (the 1.21.1 `worldgen/configured_feature/` folder
  is not loaded), with no `config` wrapper and a plain-string `state`. Every
  value (discard 0.0, size 17, both targets writing `powah:dry_ice`) is the
  jar's.
* `data/powah/tags/worldgen/biome/has_dry_ice.json` — **authored
  expansion**. The jar's tag is `[#c:icy, #forge:is_cold/overworld]`, both
  `required: false`, and neither tag exists in the prepared 26.3 bundle, so
  the carried file would resolve to no biome anywhere. The authored file
  lists the vanilla biomes those two tags name in NeoForge 1.21.1
  (`#c:icy` U `#forge:is_cold/overworld` = the 20 `c:is_cold/overworld`
  biomes; completed by slice 39 — slice 29 shipped only the eight at
  freezing temperature), the same widening slice 24's uraninite modifier
  needed in reverse (its jar tag already named `#minecraft:is_overworld`).
* The block joins `data/minecraft/tags/block/mineable/pickaxe.json` (the
  jar's own member list). `needs_iron_tool` is deliberately untouched: the
  jar does not name dry ice there either (its memberships are the ores).

Not carried: the jar's `worldgen/configured_feature/dry_ice.json` in its
1.21.1 shape (superseded by the authored 26.3 feature above), the guide
book pages, and a data-side energizing recipe file — this package's
energizing recipes live in the runtime table (`src/runtime.rs`), where
slice 29 adds the twelfth row (two `c:ices/blue` slots, which resolve to
`minecraft:blue_ice`, to one dry ice at 10,000 FE).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "assets/powah/blockstates/dry_ice.json",
    "assets/powah/models/block/dry_ice.json",
    "assets/powah/models/item/dry_ice.json",
    "assets/powah/items/dry_ice.json",
    "assets/powah/textures/block/dry_ice.png",
    "data/powah/loot_table/blocks/dry_ice.json",
    "data/powah/worldgen/placed_feature/dry_ice.json",
    "data/powah/neoforge/biome_modifier/dry_ice.json",
    "data/c/tags/block/ices/dry.json",
    "data/c/tags/item/ices/dry.json",
]
BLOCK_DEF = "data/powah/horizon/block/dry_ice.json"
FEATURE = "data/powah/worldgen/feature/dry_ice.json"
BIOME_TAG = "data/powah/tags/worldgen/biome/has_dry_ice.json"
LISTS = ["data/minecraft/tags/block/mineable/pickaxe.json"]
ENTRIES = ['"powah:dry_ice"']

# The vanilla biomes at freezing temperature that the jar's `#c:icy` and
# `#forge:is_cold/overworld` entries name, present at 26.3.
# Slice 39 completes the expansion: the jar union is #c:icy (frozen_peaks,
# ice_spikes) U #forge:is_cold/overworld (= c:is_cold/overworld in NeoForge
# 21.1.x, 20 biomes incl. neoforged/NeoForge#1372's five additions) = 20.
# Slice 29's eight omitted grove, jagged_peaks, both old-growth taigas,
# taiga, the windswept hills/forest, stony shore and the three cold oceans.
ICY_BIOMES = [
    "minecraft:cold_ocean",
    "minecraft:deep_cold_ocean",
    "minecraft:deep_frozen_ocean",
    "minecraft:frozen_ocean",
    "minecraft:frozen_peaks",
    "minecraft:frozen_river",
    "minecraft:grove",
    "minecraft:ice_spikes",
    "minecraft:jagged_peaks",
    "minecraft:old_growth_pine_taiga",
    "minecraft:old_growth_spruce_taiga",
    "minecraft:snowy_beach",
    "minecraft:snowy_plains",
    "minecraft:snowy_slopes",
    "minecraft:snowy_taiga",
    "minecraft:stony_shore",
    "minecraft:taiga",
    "minecraft:windswept_forest",
    "minecraft:windswept_gravelly_hills",
    "minecraft:windswept_hills",
]


def block_def() -> bytes:
    """The dry-ice block's declaration: the jar's rock 2.0/8.0 numbers."""
    body = {
        "template": "minecraft:stone",
        "properties": {
            "hardness": 2.0,
            "explosion_resistance": 8.0,
            "sounds": "minecraft:stone",
            "requires_tool": True,
        },
        "item": True,
    }
    return (json.dumps(body, indent=2) + "\n").encode()


def feature() -> bytes:
    """The configured feature in the 26.3 shape the pin decodes (slice 24)."""
    body = {
        "type": "minecraft:ore",
        "discard_chance_on_air_exposure": 0.0,
        "size": 17,
        "targets": [
            {
                "state": "powah:dry_ice",
                "target": {
                    "predicate_type": "minecraft:tag_match",
                    "tag": "minecraft:stone_ore_replaceables",
                },
            },
            {
                "state": "powah:dry_ice",
                "target": {
                    "predicate_type": "minecraft:tag_match",
                    "tag": "minecraft:deepslate_ore_replaceables",
                },
            },
        ],
    }
    return (json.dumps(body, indent=2, sort_keys=True) + "\n").encode()


def biome_tag() -> bytes:
    """`has_dry_ice`: the jar's two required-false tags, expanded (above)."""
    body = {"replace": False, "values": ICY_BIOMES}
    return (json.dumps(body, indent=2) + "\n").encode()


def expected(path: str) -> bytes:
    if path == BLOCK_DEF:
        return block_def()
    if path == FEATURE:
        return feature()
    if path == BIOME_TAG:
        return biome_tag()
    return (CARRY / path).read_bytes()


def with_entries(path: str) -> bytes:
    """The list file with the block id appended once, formatting untouched."""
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
    for path in CARRIED + [BLOCK_DEF, FEATURE, BIOME_TAG]:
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
    total = len(CARRIED) + 3
    if check:
        if bad:
            raise SystemExit(f"slice 29 tree does not match: {', '.join(bad)}")
        print(f"slice 29: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 29: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
