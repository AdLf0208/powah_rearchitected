#!/usr/bin/env python3
"""Carry slice 25's Reactor ladder out of Powah 6.2.10 into this package.

    python3 tools/carry_slice25.py           # write the files
    python3 tools/carry_slice25.py --check   # verify the tree already matches

The seven tiers (starter..nitro) carry their block/item models, item
definitions, loot tables, recipes and recipe advancements from the raw carry,
plus the jar's `powah:reactors` block/item tags. What is patched, and why:

* `data/powah/horizon/block/reactor_*.json` — the carry guesses
  `minecraft:stone` (the jar's blockstate is a single `""` variant, so the
  oracle could not read the states). Upstream's block is `ReactorBlock`
  (metalNoSolid 2.0/20.0, `Blcks.java:50-52`) with a `core` boolean; the
  definition is written with the furnator starter's numbers on the
  `minecraft:furnace` template (2.0/20.0 metal, `requires_tool`,
  `occludes: false`, stack 1), copied from the package's own
  `furnator_starter.json`, as slices 22/23 did. The template's `lit`
  boolean carries upstream's `core` in this port (deviation D1): the
  player-placed core promotes itself to `lit=true`, builder parts are
  placed `lit=false`.
* `assets/powah/blockstates/reactor_*.json` — written against that
  template: the four horizontal facings at both `lit` values, every variant
  the tier's one model. The carry's single `""` variant cannot bind a
  furnace template's states.
* the seven ids join the two vanilla tool tags and the creative tab, and
  the `powah:reactors` block/item tags are copied from the carry.

The carried block model is upstream's own particle-only model (the jar's
`models/block/reactor_*.json` names only the `furnator_face` particle; the
visible reactor is a client block-entity renderer upstream, not ported
here — client tier, as every machine before it). MEASURED in game (probe,
2026-12-11): the pin's loader refuses a block whose model has neither
parent nor elements — `powah:reactor_starter` reads Unknown block/item and
its recipe never crafts. The block and item models are therefore authored
here (the one invented file pair of this slice): a `cube_all` on the jar's
own part texture (`reactor_block_<tier>.png`, carried byte-for-byte from
the jar), and the item model parented on the block model as every other
machine's is. Everything else is byte-for-byte the carry's or the jar's.

`powah:uraninite_block` (9<->1 with uraninite) is deliberately NOT carried:
no reactor recipe names it (they name the `powah:uraninite` item), and the
brief conditioned the carry on a recipe naming it — the jar's verdict is
no. The jar's data maps (`reactor_fuel.json`, `solid_coolant.json`,
`fluid_coolant.json`) are not carried as data — the pin's content loader
has no data-map the tick could read, so the values the maps carry are the
pure rule's tables in `runtime.rs`, recorded in notes.md (the slice-22/23
precedent).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"
JAR = PORT.parent / "_shared" / "carry-work" / "powah" / "Powah-6.2.10.jar"

TIERS = ["starter", "basic", "hardened", "blazing", "niotic", "spirited", "nitro"]
BLOCKS = [f"reactor_{tier}" for tier in TIERS]

CARRIED: list[str] = []
for block in BLOCKS:
    CARRIED += [
        f"assets/powah/items/{block}.json",
        f"data/powah/loot_table/blocks/{block}.json",
        f"data/powah/recipe/crafting/{block}.json",
        f"data/powah/advancement/recipes/misc/crafting/{block}.json",
        # The jar's part textures, byte-for-byte from the jar itself (the
        # raw carry never extracted them: no carried model referenced them).
        f"assets/powah/textures/block/reactor_block_{block.split('_', 1)[1]}.png",
    ]
CARRIED += [
    "data/powah/tags/block/reactors.json",
    "data/powah/tags/item/reactors.json",
]
BLOCKSTATES = [f"assets/powah/blockstates/{block}.json" for block in BLOCKS]
BLOCK_DEFS = [f"data/powah/horizon/block/{block}.json" for block in BLOCKS]
# Authored (see the docstring): a cube_all on the jar's part texture for the
# block, the block model as the item model — the shape every other machine's
# item model in this package has.
BLOCK_MODELS = [f"assets/powah/models/block/{block}.json" for block in BLOCKS]
ITEM_MODELS = [f"assets/powah/models/item/{block}.json" for block in BLOCKS]
JAR_TEXTURES = {
    f"assets/powah/textures/block/reactor_block_{tier}.png"
    for tier in TIERS
}
BLOCK_TEXT = (PORT / "data/powah/horizon/block/furnator_starter.json").read_text()
LISTS = [
    "data/minecraft/tags/block/mineable/pickaxe.json",
    "data/minecraft/tags/block/needs_iron_tool.json",
    "data/powah/horizon/creative_tab/machines.json",
]
ENTRIES = [f'"powah:{block}"' for block in BLOCKS]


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


def block_model(block: str) -> bytes:
    """A cube on the jar's own part texture (measured loader refusal above)."""
    tier = block.split("_", 1)[1]
    return (
        '{\n  "parent": "minecraft:block/cube_all",\n  "textures": {\n'
        f'\t"all": "powah:block/reactor_block_{tier}"\n  }}\n}}\n'
    ).encode()


def item_model(block: str) -> bytes:
    return (
        '{\n  "parent": "powah:block/' + block + '"\n}\n'
    ).encode()


def jar_bytes(path: str) -> bytes:
    import zipfile

    # In the jar the part textures live under textures/model/tile/ (the
    # block-entity renderer's folder); in this package they sit with the
    # other block textures.
    jar_path = path.replace(
        "assets/powah/textures/block/", "assets/powah/textures/model/tile/"
    )
    with zipfile.ZipFile(JAR) as jar:
        return jar.read(jar_path)


def expected(path: str) -> bytes:
    if path in BLOCK_DEFS:
        return BLOCK_TEXT.encode()
    if path in BLOCKSTATES:
        return blockstate(Path(path).stem)
    if path in BLOCK_MODELS:
        return block_model(Path(path).stem)
    if path in ITEM_MODELS:
        return item_model(Path(path).stem)
    if path in JAR_TEXTURES:
        return jar_bytes(path)
    return (CARRY / path).read_bytes()


def with_entries(path: str) -> bytes:
    """The list file with every reactor id appended once, formatting untouched."""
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
    for path in CARRIED + BLOCKSTATES + BLOCK_DEFS + BLOCK_MODELS + ITEM_MODELS:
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
    total = (
        len(CARRIED) + len(BLOCKSTATES) + len(BLOCK_DEFS)
        + len(BLOCK_MODELS) + len(ITEM_MODELS)
    )
    if check:
        if bad:
            raise SystemExit(f"slice 25 tree does not match: {', '.join(bad)}")
        print(f"slice 25: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 25: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
