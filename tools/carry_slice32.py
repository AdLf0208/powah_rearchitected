#!/usr/bin/env python3
"""Carry slice 32's Lens of Ender item out of Powah 6.2.10.

    python3 tools/carry_slice32.py           # write the files
    python3 tools/carry_slice32.py --check   # verify the tree already matches

The lens is a plain item (`item/Itms.java:46-47`: `new Item.Properties()`,
no `stacksTo`, so the 64-stack default). The jar carries its model, its
texture and (in the raw carry's upgraded shape) its 26.3 item definition;
all three are carried byte-for-byte. What is authored, and why:

* `data/powah/horizon/item/lens_of_ender.json` — the plain-item declaration
  on the `photoelectric_pane` row (`{"template": "minecraft:stick"}`).
* The item joins `data/powah/horizon/creative_tab/machines.json` (upstream
  has one Powah tab; the pane precedent).

Not carried, deliberately:

* No recipe: the jar has none for the lens (0 recipe files name it; the JEI
  lang entry and the guide say it comes from using a photoelectric pane on
  an enderman/endermite). That acquisition interaction is gated expressible
  (`ItemPart::item_interact_mob`, the PearlPart surface) but is outside this
  slice's three parts (install / generation / removal) — recorded in
  `notes.md` -> Slice 32 coverage as not ported.
* The lang entries (`item.powah.lens_of_ender`, `jei.powah.lens_of_ender`)
  are already in this package's `en_us.json`, unchanged.
"""
from __future__ import annotations

import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "assets/powah/models/item/lens_of_ender.json",
    "assets/powah/items/lens_of_ender.json",
    "assets/powah/textures/item/lens_of_ender.png",
]

ITEM_DEF = "data/powah/horizon/item/lens_of_ender.json"
LISTS = {
    "data/powah/horizon/creative_tab/machines.json": ['"powah:lens_of_ender"'],
}


def item_def() -> bytes:
    """The plain-item declaration on the photoelectric-pane row: no trailing newline."""
    return b'{\n  "template": "minecraft:stick"\n}'


def expected(path: str) -> bytes:
    if path == ITEM_DEF:
        return item_def()
    return (CARRY / path).read_bytes()


def with_entries(path: str, entries: list[str]) -> bytes:
    """The list file with the entry appended once, formatting untouched."""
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
    for path in CARRIED + [ITEM_DEF]:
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
    total = len(CARRIED) + 1
    if check:
        if bad:
            raise SystemExit(f"slice 32 tree does not match: {', '.join(bad)}")
        print(f"slice 32: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 32: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
