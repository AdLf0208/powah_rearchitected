#!/usr/bin/env python3
"""Carry slice 28's uraninite storage block out of Powah 6.2.10.

    python3 tools/carry_slice28.py           # write the files
    python3 tools/carry_slice28.py --check   # verify the tree already matches

The jar ships `powah:uraninite_block` as a plain storage block
(`block/Blcks.java:63`: `Properties.metal(2.0f, 20.0f)` — metal map colour,
metal sound, strength 2.0/20.0, `requiresCorrectToolForDrops`; the same row
as the four crystal blocks at `Blcks.java:59-62`): one blockstate, cube_all
block model, item model, item definition, texture, a drop-itself loot
table, two shapeless crafting recipes (`crafting/uraninite_block.json`:
nine `powah:uraninite` -> one block; `crafting/uraninite.json`: one block
-> nine uraninite), their two recipe advancements, and the `c:` storage
block tags (block and item). Every one of those files is carried
byte-for-byte from the raw carry. What is authored, and why:

* `data/powah/horizon/block/uraninite_block.json` — the carry guesses the
  bare `minecraft:stone` template with no properties. The declaration is
  written on the crystal blocks' own row (template `minecraft:stone`,
  hardness 2.0, explosion resistance 20.0, `minecraft:iron_block` sounds,
  `requires_tool`) — the numbers `Properties.metal(2.0, 20.0)` carries.
* The block joins `data/minecraft/tags/block/mineable/pickaxe.json` (the
  jar's own member list). `needs_iron_tool` is deliberately untouched: the
  jar's tag is `#c:ores/uraninite`, which resolves to the six ore blocks
  (slice 24's written-out list) and does not name the storage block — the
  crystal blocks shipped the same way (mineable only), so the block keeps
  the artefact's own membership.

Not carried: `powah:raw_uraninite_block` textures/models (the jar ships
the texture; no blockstate, model, recipe or registration names a raw
storage block in 6.2.10 — checked against the jar census), and the guide
book pages.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "assets/powah/blockstates/uraninite_block.json",
    "assets/powah/models/block/uraninite_block.json",
    "assets/powah/models/item/uraninite_block.json",
    "assets/powah/items/uraninite_block.json",
    "assets/powah/textures/block/uraninite_block.png",
    "data/powah/loot_table/blocks/uraninite_block.json",
    "data/powah/recipe/crafting/uraninite_block.json",
    "data/powah/recipe/crafting/uraninite.json",
    "data/powah/advancement/recipes/misc/crafting/uraninite_block.json",
    "data/powah/advancement/recipes/misc/crafting/uraninite.json",
    "data/c/tags/block/storage_blocks/uraninite.json",
    "data/c/tags/item/storage_blocks/uraninite.json",
]
BLOCK_DEF = "data/powah/horizon/block/uraninite_block.json"
LISTS = ["data/minecraft/tags/block/mineable/pickaxe.json"]
ENTRIES = ['"powah:uraninite_block"']


def block_def() -> bytes:
    """The storage block's declaration: the jar's metal 2.0/20.0 numbers."""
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
    if path == BLOCK_DEF:
        return block_def()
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
    for path in CARRIED + [BLOCK_DEF]:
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
    total = len(CARRIED) + 1
    if check:
        if bad:
            raise SystemExit(f"slice 28 tree does not match: {', '.join(bad)}")
        print(f"slice 28: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 28: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
