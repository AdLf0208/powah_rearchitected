#!/usr/bin/env python3
"""Carry slice 23's Thermo Generator ladder out of Powah 6.2.10 into this package.

    python3 tools/carry_slice23.py           # write the files
    python3 tools/carry_slice23.py --check   # verify the tree already matches

The seven tiers (starter..nitro) carry their block/item models, item
definitions, loot tables, recipes and recipe advancements from the raw carry,
plus the shared `thermo_generator` parent model, the shared heater texture,
each tier's core/top textures, and the `thermoelectric_plate` item its recipes
are built from. What is patched, and why:

* `data/powah/horizon/block/thermo_generator_*.json` — the carry guesses
  `minecraft:stone` (the jar's blockstate is a single `""` variant, so the
  oracle could not read the states). Upstream's block is an
  `AbstractGeneratorBlock` with a horizontal `facing` (its `FACING` read at
  `AbstractEnergyBlock:65`), so the definition is written with the furnator
  starter's numbers on the `minecraft:furnace` template (2.0/20.0 metal,
  `requires_tool`, `occludes: false`, stack 1), copied from the package's own
  `furnator_starter.json`, as slice 22 did for the magmators.
* `assets/powah/blockstates/thermo_generator_*.json` — written against that
  template: the four horizontal facings at both `lit` values, every variant
  the tier's one model (there is no `_on` model; `lit` is never set, as for
  every machine here). The carry's single `""` variant cannot bind a furnace
  template's states.
* the seven ids (and the plate) join the two vanilla tool tags and the
  creative tab, and the `powah:thermo_generators` block/item tags are copied
  from the carry.

No asset or model is invented: every copied file is byte-for-byte the carry's.
The jar's data maps (`fluid_coolant.json` water 0, `heat_source.json` lava
1000 / magma block 800 / blazing crystal block 2800) are not carried as data —
the pin's content loader has no data-map the tick could read, so the values
the maps carry are the pure rule's tables in `runtime.rs`, recorded in
notes.md (the slice-22 precedent).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

TIERS = ["starter", "basic", "hardened", "blazing", "niotic", "spirited", "nitro"]
BLOCKS = [f"thermo_generator_{tier}" for tier in TIERS]

CARRIED: list[str] = []
for block in BLOCKS:
    CARRIED += [
        f"assets/powah/models/block/{block}.json",
        f"assets/powah/models/item/{block}.json",
        f"assets/powah/items/{block}.json",
        f"data/powah/loot_table/blocks/{block}.json",
        f"data/powah/recipe/crafting/{block}.json",
        f"data/powah/advancement/recipes/misc/crafting/{block}.json",
    ]
for tier in TIERS:
    CARRIED += [
        f"assets/powah/textures/block/thermo_generator_{tier}_core.png",
        f"assets/powah/textures/block/thermo_generator_{tier}_top.png",
    ]
CARRIED += [
    "assets/powah/models/block/thermo_generator.json",
    "assets/powah/models/item/thermoelectric_plate.json",
    "assets/powah/items/thermoelectric_plate.json",
    "assets/powah/textures/block/thermo_generator_heater.png",
    "assets/powah/textures/item/thermoelectric_plate.png",
    "data/powah/horizon/item/thermoelectric_plate.json",
    "data/powah/recipe/crafting/thermoelectric_plate.json",
    "data/powah/advancement/recipes/misc/crafting/thermoelectric_plate.json",
    "data/powah/tags/block/thermo_generators.json",
    "data/powah/tags/item/thermo_generators.json",
]
BLOCKSTATES = [f"assets/powah/blockstates/{block}.json" for block in BLOCKS]
BLOCK_DEFS = [f"data/powah/horizon/block/{block}.json" for block in BLOCKS]
BLOCK_TEXT = (PORT / "data/powah/horizon/block/furnator_starter.json").read_text()
LISTS = [
    "data/minecraft/tags/block/mineable/pickaxe.json",
    "data/minecraft/tags/block/needs_iron_tool.json",
    "data/powah/horizon/creative_tab/machines.json",
]
ENTRIES = [f'"powah:{block}"' for block in BLOCKS] + ['"powah:thermoelectric_plate"']


def blockstate(block: str) -> bytes:
    """The furnace template's eight states, every one the tier's one model."""
    variants = {}
    for facing, y in (("north", None), ("south", 180), ("west", 270), ("east", 90)):
        for lit in ("false", "true"):
            variant = {"model": f"powah:block/{block}"}
            if y is not None:
                variant["y"] = y
            variants[f"facing={facing},lit={lit}"] = variant
    return (json.dumps({"variants": variants}, indent=2) + "\n").encode()


def expected(path: str) -> bytes:
    if path in BLOCK_DEFS:
        return BLOCK_TEXT.encode()
    if path in BLOCKSTATES:
        return blockstate(Path(path).stem)
    return (CARRY / path).read_bytes()


def with_entries(path: str) -> bytes:
    """The list file with every thermo id appended once, formatting untouched."""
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
    for path in CARRIED + BLOCKSTATES + BLOCK_DEFS:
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
    total = len(CARRIED) + len(BLOCKSTATES) + len(BLOCK_DEFS)
    if check:
        if bad:
            raise SystemExit(f"slice 23 tree does not match: {', '.join(bad)}")
        print(f"slice 23: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 23: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
