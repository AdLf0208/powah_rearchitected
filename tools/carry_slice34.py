#!/usr/bin/env python3
"""Carry slice 34's dimensional binding card out of Powah 6.2.10.

    python3 tools/carry_slice34.py           # write the files
    python3 tools/carry_slice34.py --check   # verify the tree already matches

The dim card is `BindingCardItem(..., true)` (`item/Itms.java:44-45`:
`Item.Properties().stacksTo(1)`). The jar carries its 26.3 item definition and
its texture; both are carried byte-for-byte. What is authored, and why:

* `data/powah/horizon/item/binding_card_dim.json` — the plain-item declaration
  on the `binding_card` row (`minecraft:stick` template, `max_stack_size: 1`).
* `assets/powah/models/item/binding_card_dim.json` — the jar model without its
  `powah:bound` override, exactly as slice 12 carried the plain card: the bound
  model property is a client-side registration this pin does not carry, so a
  bound dim card keeps the unbound model (`binding_card_dim_bound` is not
  carried; slice 12 deviation 5).
* The item joins `data/powah/horizon/creative_tab/machines.json` beside the
  plain card (upstream has one Powah tab).

Not carried, deliberately:

* No recipe: the jar has none for `binding_card_dim` (0 recipe files name it;
  the JEI lang entry and the guide say it comes from using a binding card on
  an enderman/endermite — that conversion is this slice's behaviour).
* The lang entries (`item.powah.binding_card_dim`,
  `jei.powah.binding_card_dim`) are already in this package's `en_us.json`.
"""
from __future__ import annotations

import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    # assets/powah/items/binding_card_dim.json was slice 34's plain-model
    # definition; slice 35 superseded it with the powah:bound condition node
    # (tools/carry_slice35.py owns it now).
    "assets/powah/textures/item/binding_card_dim.png",
]

ITEM_DEF = "data/powah/horizon/item/binding_card_dim.json"
MODEL = "assets/powah/models/item/binding_card_dim.json"
# (list file, the entry line to insert after, the entry to add)
LISTS = [
    (
        "data/powah/horizon/creative_tab/machines.json",
        '"powah:binding_card",',
        '"powah:binding_card_dim",',
    ),
]


def item_def() -> bytes:
    """The plain-card row: stick template, one to a stack."""
    return b'{\n  "template": "minecraft:stick",\n  "max_stack_size": 1\n}\n'


def model() -> bytes:
    """The jar model minus its `powah:bound` override (the slice-12 plain-card shape)."""
    return (
        b'{\n  "parent": "item/generated",\n  "textures": {\n'
        b'    "layer0": "powah:item/binding_card_dim"\n  }\n}\n'
    )


def expected(path: str) -> bytes:
    if path == ITEM_DEF:
        return item_def()
    if path == MODEL:
        return model()
    return (CARRY / path).read_bytes()


def with_entry(path: str, anchor: str, entry: str) -> bytes:
    """The list file with `entry` inserted after the `anchor` line, formatting untouched."""
    lines = (PORT / path).read_text().splitlines(keepends=True)
    if any(entry in line for line in lines):
        return "".join(lines).encode()
    for i, line in enumerate(lines):
        if anchor in line:
            indent = line[: len(line) - len(line.lstrip())]
            lines.insert(i + 1, f"{indent}{entry}\n")
            break
    else:
        raise SystemExit(f"anchor {anchor!r} not in {path}")
    return "".join(lines).encode()


def main() -> None:
    check = "--check" in sys.argv
    bad = []
    authored = [ITEM_DEF, MODEL]
    for path in CARRIED + authored:
        want = expected(path)
        got = (PORT / path).read_bytes() if (PORT / path).exists() else b""
        if got != want:
            bad.append(path)
            if not check:
                (PORT / path).parent.mkdir(parents=True, exist_ok=True)
                (PORT / path).write_bytes(want)
    for path, anchor, entry in LISTS:
        text = (PORT / path).read_text()
        if check:
            if text.count(entry) != 1:
                bad.append(path)
            continue
        want = with_entry(path, anchor, entry)
        if text.encode() != want:
            bad.append(path)
            (PORT / path).write_bytes(want)
    total = len(CARRIED) + len(authored)
    if check:
        if bad:
            raise SystemExit(f"slice 34 tree does not match: {', '.join(bad)}")
        print(f"slice 34: {total} carried/written files and {len(LISTS)} lists match")
    else:
        print(f"slice 34: wrote {total} files, updated {len(LISTS)} lists")


if __name__ == "__main__":
    main()
