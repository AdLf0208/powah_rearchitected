#!/usr/bin/env python3
"""Carry slice 35's bound look out of Powah 6.2.10.

    python3 tools/carry_slice35.py           # write the files
    python3 tools/carry_slice35.py --check   # verify the tree already matches

The bound look is upstream's `powah:bound` item model property
(`client/ItemModelProperties.java`: 1.0 exactly when the stack carries
`powah:bound_player`, registered for both card items). The jar carries the
bound variant models and their textures; all four are carried byte-for-byte.

What is authored, and why:

* `assets/powah/items/binding_card.json` and `binding_card_dim.json` — the
  26.3 condition nodes the jar's 1.21.1 model overrides (`powah:bound: 1.00`
  -> bound variant) upgrade to: `minecraft:condition` on `powah:bound`, the
  bound model on_true, the plain model on_false. Horizon's pin resolves a
  non-vanilla condition property through the `item_model_property` hook
  (`ConditionProperty::Custom`), which `src/lib.rs` answers from the
  `powah:bound_player` component, upstream's own rule. These two files
  supersede slice 1's / slice 34's plain-model definitions.
"""
from __future__ import annotations

import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "assets/powah/models/item/binding_card_bound.json",
    "assets/powah/models/item/binding_card_dim_bound.json",
    "assets/powah/textures/item/binding_card_bound.png",
    "assets/powah/textures/item/binding_card_dim_bound.png",
]

ITEM_PLAIN = "assets/powah/items/binding_card.json"
ITEM_DIM = "assets/powah/items/binding_card_dim.json"


def item_def(bound_model: str, plain_model: str) -> bytes:
    """The 26.3 condition node for one card: bound variant on `powah:bound`."""
    return (
        "{\n"
        '  "model": {\n'
        '    "type": "minecraft:condition",\n'
        '    "property": "powah:bound",\n'
        '    "on_true": {\n'
        '      "type": "minecraft:model",\n'
        f'      "model": "{bound_model}"\n'
        "    },\n"
        '    "on_false": {\n'
        '      "type": "minecraft:model",\n'
        f'      "model": "{plain_model}"\n'
        "    }\n"
        "  }\n"
        "}\n"
    ).encode()


def expected(path: str) -> bytes:
    if path == ITEM_PLAIN:
        return item_def("powah:item/binding_card_bound", "powah:item/binding_card")
    if path == ITEM_DIM:
        return item_def(
            "powah:item/binding_card_dim_bound", "powah:item/binding_card_dim"
        )
    return (CARRY / path).read_bytes()


def main() -> None:
    check = "--check" in sys.argv
    bad = []
    authored = [ITEM_PLAIN, ITEM_DIM]
    for path in CARRIED + authored:
        want = expected(path)
        got = (PORT / path).read_bytes() if (PORT / path).exists() else b""
        if got != want:
            bad.append(path)
            if not check:
                (PORT / path).parent.mkdir(parents=True, exist_ok=True)
                (PORT / path).write_bytes(want)
    total = len(CARRIED) + len(authored)
    if check:
        if bad:
            raise SystemExit(f"slice 35 tree does not match: {', '.join(bad)}")
        print(f"slice 35: {total} carried/written files match")
    else:
        print(f"slice 35: wrote {total} files")


if __name__ == "__main__":
    main()
