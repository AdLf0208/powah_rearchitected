#!/usr/bin/env python3
"""Carry slice 31's four crystal storage blocks out of Powah 6.2.10.

    python3 tools/carry_slice31.py           # write the files
    python3 tools/carry_slice31.py --check   # verify the tree already matches

The jar ships four more plain storage blocks on the same row as slice 5's
`blazing_crystal_block` and slice 28's `uraninite_block`
(`block/Blcks.java:58-62`: `Properties.metal(2.0f, 20.0f)` — metal map
colour, metal sound, strength 2.0/20.0, `requiresCorrectToolForDrops`;
`lib/block/Properties.java:36-42`): `powah:energized_steel_block` (nine
`powah:steel_energized`), `powah:niotic_crystal_block` (nine
`powah:crystal_niotic`), `powah:spirited_crystal_block` (nine
`powah:crystal_spirited`) and `powah:nitro_crystal_block` (nine
`powah:crystal_nitro`). Each carries a one-variant blockstate, a `cube_all`
block model, an item model, the raw carry's 26.3 item definition, a texture
(nitro's is animated, with its `.png.mcmeta`), a drop-itself loot table, two
shapeless crafting recipes (nine to one, and one back to nine:
`RecipeProvider.java:1356-1366,1370-1379,1383-1392,1408-1422`) and their two
recipe advancements. Every one of those files is carried byte-for-byte from
the raw carry, as in slice 28. What is authored, and why:

* `data/powah/horizon/block/<block>.json` — the carry guesses the bare
  `minecraft:stone` template with no properties. The declarations are
  written on the slice-28 row (template `minecraft:stone`, hardness 2.0,
  explosion resistance 20.0, `minecraft:iron_block` sounds,
  `requires_tool`) — the numbers `Properties.metal(2.0, 20.0)` carries.
* The four blocks join `data/minecraft/tags/block/mineable/pickaxe.json`
  (the jar's own membership: `TagsProvider.java:73-75` puts every Powah
  block there) and `data/powah/horizon/creative_tab/machines.json` (the
  slice-5 `blazing_crystal_block` precedent; upstream's tab loop accepts
  every block item whose creative tab is MAIN, `CreativeTabs.java:58-65`).
  `needs_iron_tool` is untouched: the jar's tag is `#c:ores/uraninite`,
  which does not name these blocks. There are no `c:storage_blocks/<tier>`
  tags for the crystal blocks in the jar (only `uraninite`), so none is
  carried.

Not carried: `energizing/uraninite_from_uranium` — **blocked(c:ingots/
uranium)**: the jar recipe (one `#c:ingots/uranium` -> 1 uraninite at
30,000 FE, load-gated on the tag being non-empty,
`RecipeProvider.java:1935-1937`) has no member at 26.3: the prepared bundle
has no `c:` namespace and no uranium item anywhere, and this package
registers no uranium ingot (grep evidence in
`evidence/powah/crystalblocks-slice31/gate.log`). An energizing row with an
empty ingredient list cannot be written faithfully, so no row is added and
no craft is claimed for it.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

# (block, inverse-recipe material id): nine material -> one block, and one
# block -> nine material, both shapeless in the jar.
BLOCKS = [
    ("energized_steel_block", "energized_steel"),
    ("niotic_crystal_block", "niotic_crystal"),
    ("spirited_crystal_block", "spirited_crystal"),
    ("nitro_crystal_block", "nitro_crystal"),
]

CARRIED = []
for block, material in BLOCKS:
    CARRIED += [
        f"assets/powah/blockstates/{block}.json",
        f"assets/powah/models/block/{block}.json",
        f"assets/powah/models/item/{block}.json",
        f"assets/powah/items/{block}.json",
        f"assets/powah/textures/block/{block}.png",
        f"data/powah/loot_table/blocks/{block}.json",
        f"data/powah/recipe/crafting/{block}.json",
        f"data/powah/recipe/crafting/{material}.json",
        f"data/powah/advancement/recipes/misc/crafting/{block}.json",
        f"data/powah/advancement/recipes/misc/crafting/{material}.json",
    ]
# Only nitro's block texture is animated in the jar.
CARRIED.append("assets/powah/textures/block/nitro_crystal_block.png.mcmeta")

BLOCK_DEFS = [f"data/powah/horizon/block/{block}.json" for block, _ in BLOCKS]
LISTS = {
    "data/minecraft/tags/block/mineable/pickaxe.json":
        [f'"powah:{block}"' for block, _ in BLOCKS],
    "data/powah/horizon/creative_tab/machines.json":
        [f'"powah:{block}"' for block, _ in BLOCKS],
}


def block_def() -> bytes:
    """A storage block's declaration: the jar's metal 2.0/20.0 numbers."""
    body = {
        "template": "minecraft:stone",
        "properties": {
            "hardness": 2.0,
            "explosion_resistance": 20.0,
            "sounds": "minecraft:iron_block",
            "requires_tool": True,
        },
        "item": True,
    }
    return (json.dumps(body, indent=2) + "\n").encode()


def expected(path: str) -> bytes:
    if path in BLOCK_DEFS:
        return block_def()
    return (CARRY / path).read_bytes()


def with_entries(path: str, entries: list[str]) -> bytes:
    """The list file with the block ids appended once, formatting untouched."""
    lines = (PORT / path).read_text().splitlines(keepends=True)
    for entry in entries:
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
    for path in CARRIED + BLOCK_DEFS:
        want = expected(path)
        got = (PORT / path).read_bytes() if (PORT / path).exists() else b""
        if got != want:
            bad.append(path)
            if not check:
                (PORT / path).parent.mkdir(parents=True, exist_ok=True)
                (PORT / path).write_bytes(want)
    for path, entries in LISTS.items():
        text = (PORT / path).read_text()
        if check:
            if any(text.count(entry) != 1 for entry in entries):
                bad.append(path)
            continue
        want = with_entries(path, entries)
        if text.encode() != want:
            bad.append(path)
            (PORT / path).write_bytes(want)
    total = len(CARRIED) + len(BLOCK_DEFS)
    if check:
        if bad:
            raise SystemExit(f"slice 31 tree does not match: {', '.join(bad)}")
        print(f"slice 31: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 31: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
