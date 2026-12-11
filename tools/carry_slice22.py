#!/usr/bin/env python3
"""Carry slice 22's Magmator ladder out of Powah 6.2.10 into this package.

    python3 tools/carry_slice22.py           # write the files
    python3 tools/carry_slice22.py --check   # verify the tree already matches

The seven tiers (starter..nitro) carry their blockstates, block/item models,
item definitions, loot tables, recipes and recipe advancements from the raw
carry, plus the shared `magmator` parent model and the five shared magmator
textures. What is patched, and why:

* `data/powah/horizon/block/magmator_*.json` — the carry guesses
  `minecraft:furnace`, which is right (horizontal `facing` plus `lit`, as
  upstream's `AbstractGeneratorBlock` with `hasLitProp`); the definition is
  written with the furnator starter's numbers (2.0/20.0 metal,
  `requires_tool`, `occludes: false`, stack 1), copied from the package's own
  `furnator_starter.json`.
* `assets/powah/blockstates/magmator_*.json` — the carry names
  `lollipop:block/empty` for `facing=up/down`, a model 26.3 does not have and
  a value the horizontal furnace template cannot hold; those two variants are
  dropped, as slice 6 did for the furnators.
* the ids join the two vanilla tool tags, the creative tab, and the
  `powah:magmators` block/item tags (copied from the carry).

No asset or model is invented: every copied file is byte-for-byte the carry's,
except the blockstates above. The jar's `data_maps/fluid/magmator_fuel.json`
(lava: 10,000 energy per 100 mB) is not carried as data — the pin's content
loader has no fluid data-map the tick could read, so the value the map carries
is the pure rule's constant in `runtime.rs`, recorded in notes.md.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

TIERS = ["starter", "basic", "hardened", "blazing", "niotic", "spirited", "nitro"]
BLOCKS = [f"magmator_{tier}" for tier in TIERS]

CARRIED: list[str] = []
for block in BLOCKS:
    CARRIED += [
        f"assets/powah/models/block/{block}.json",
        f"assets/powah/models/block/{block}_on.json",
        f"assets/powah/models/item/{block}.json",
        f"assets/powah/items/{block}.json",
        f"data/powah/loot_table/blocks/{block}.json",
        f"data/powah/recipe/crafting/{block}.json",
        f"data/powah/advancement/recipes/misc/crafting/{block}.json",
    ]
CARRIED += [
    "assets/powah/models/block/magmator.json",
    "assets/powah/textures/block/magmator_face_lit.png",
    "assets/powah/textures/block/magmator_face_unlit.png",
    "assets/powah/textures/block/magmator_inside.png",
    "assets/powah/textures/block/magmator_side.png",
    "assets/powah/textures/block/magmator_top.png",
    "data/powah/tags/block/magmators.json",
    "data/powah/tags/item/magmators.json",
]
BLOCKSTATES = [f"assets/powah/blockstates/{block}.json" for block in BLOCKS]
BLOCK_DEFS = [f"data/powah/horizon/block/{block}.json" for block in BLOCKS]
BLOCK_TEXT = (PORT / "data/powah/horizon/block/furnator_starter.json").read_text()
LISTS = [
    "data/minecraft/tags/block/mineable/pickaxe.json",
    "data/minecraft/tags/block/needs_iron_tool.json",
    "data/powah/horizon/creative_tab/machines.json",
]
ENTRIES = [f'"powah:{block}"' for block in BLOCKS]


def blockstate(raw: bytes) -> bytes:
    """The carry's blockstate without the unholdable `facing=up/down` variants."""
    doc = json.loads(raw)
    variants = doc.get("variants", {})
    for axis in ("up", "down"):
        variants.pop(f"facing={axis}", None)
    return (json.dumps(doc, indent=2) + "\n").encode()


def expected(path: str) -> bytes:
    if path in BLOCK_DEFS:
        return BLOCK_TEXT.encode()
    if path in BLOCKSTATES:
        return blockstate((CARRY / path).read_bytes())
    return (CARRY / path).read_bytes()


def with_entries(path: str) -> bytes:
    """The list file with every magmator id appended once, formatting untouched."""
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
            raise SystemExit(f"slice 22 tree does not match: {', '.join(bad)}")
        print(f"slice 22: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 22: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
