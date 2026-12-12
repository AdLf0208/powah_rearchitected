#!/usr/bin/env python3
"""Carry slice 30's charged snowball out of Powah 6.2.10 into this package.

    python3 tools/carry_slice30.py           # write the files
    python3 tools/carry_slice30.py --check   # verify the tree already matches

The jar ships `powah:charged_snowball` as a throwable item
(`item/Itms.java:72-73`: `ChargedSnowballItem`, stacks to 16; in the creative
tab, `item/CreativeTabs.java:55`) plus a thrown entity type
(`entity/Entities.java:13-15`: MISC, sized 0.25, update interval 10, tracking
range 64) whose hit damages a blaze for 3 and always summons lightning
(`entity/ChargedSnowballEntity.java:34-48`), and an energizing recipe
(`RecipeProvider.java:1908`: one `minecraft:snowball` -> 1 charged snowball at
500,000 FE). The item model, its 26.3 item definition, the texture and its
animated `.png.mcmeta` are carried byte-for-byte from the raw carry. What is
authored, and why:

* `data/powah/horizon/item/charged_snowball.json` — the carry guesses the
  bare `minecraft:stick` template (64-stack). The declaration is written on
  the snowball template with the jar's `stacksTo(16)` as an explicit
  `max_stack_size` (the override shape `battery_basic.json` already uses).
* `data/powah/horizon/entity_type/charged_snowball.json` — **authored**:
  the pin's thrown-type declaration (snowball template, thrown from
  `powah:charged_snowball`). Its `damage` is 0: the jar's hit deals 3 to a
  blaze and **0 to everything else** (`ChargedSnowballEntity.java:37`), so
  the blaze-only 3 is dealt by this port's `projectile_impact` hook and the
  engine's own thrown damage must add nothing.
* The item joins `data/powah/horizon/creative_tab/machines.json` (the jar's
  own tab entry).

Not carried: a data-side energizing recipe file — this package's energizing
recipes live in the runtime table (`src/runtime.rs`), where slice 30 adds
the thirteenth row (one `minecraft:snowball` to one charged snowball at
500,000 FE).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "assets/powah/models/item/charged_snowball.json",
    "assets/powah/items/charged_snowball.json",
    "assets/powah/textures/item/charged_snowball.png",
    "assets/powah/textures/item/charged_snowball.png.mcmeta",
]
ITEM_DEF = "data/powah/horizon/item/charged_snowball.json"
ENTITY_DEF = "data/powah/horizon/entity_type/charged_snowball.json"
LISTS = ["data/powah/horizon/creative_tab/machines.json"]
ENTRIES = ['"powah:charged_snowball"']


def item_def() -> bytes:
    """The item's declaration: the snowball template at the jar's stack of 16."""
    body = {
        "template": "minecraft:snowball",
        "max_stack_size": 16,
    }
    return (json.dumps(body, indent=2) + "\n").encode()


def entity_def() -> bytes:
    """The thrown type's declaration: a snowball copy thrown from the item.

    `damage` stays 0 (the jar hurts a non-blaze for 0); the blaze's 3 is the
    impact hook's, keyed on the struck entity's kind.
    """
    body = {
        "template": "minecraft:snowball",
        "item": "powah:charged_snowball",
        "damage": 0,
    }
    return (json.dumps(body, indent=2) + "\n").encode()


def expected(path: str) -> bytes:
    if path == ITEM_DEF:
        return item_def()
    if path == ENTITY_DEF:
        return entity_def()
    return (CARRY / path).read_bytes()


def with_entries(path: str) -> bytes:
    """The list file with the item id appended once, formatting untouched."""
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
    for path in CARRIED + [ITEM_DEF, ENTITY_DEF]:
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
    total = len(CARRIED) + 2
    if check:
        if bad:
            raise SystemExit(f"slice 30 tree does not match: {', '.join(bad)}")
        print(f"slice 30: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 30: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
