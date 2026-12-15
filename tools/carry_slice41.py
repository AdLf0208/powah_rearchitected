#!/usr/bin/env python3
"""Carry slice 41's remaining c: compatibility tags out of Powah 6.2.10.

    python3 tools/carry_slice41.py           # write the files
    python3 tools/carry_slice41.py --check   # verify the tree already matches

Sixteen files, carried byte-for-byte from the jar (the raw carry tree is
byte-identical to the jar for every data/c/tags file - gate census in
ports/_shared/evidence/powah-slice41/census.log): the parent tags
c:ices, c:ores, c:storage_blocks, c:raw_materials (item), the
vanilla-member children c:ices/ice|packed|blue (item+block),
c:storage_blocks/quartz (item; the jar ships no block form),
c:ingots (powah:steel_energized) and c:gems (the four crystals), plus
the block parents c:ices, c:ores, c:storage_blocks. Same c: tag shape
as c:ices/dry (slice 29) and c:tools/wrench (slice 40). No new hook.
"""
from __future__ import annotations

import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "data/c/tags/block/ices.json",
    "data/c/tags/block/ices/blue.json",
    "data/c/tags/block/ices/ice.json",
    "data/c/tags/block/ices/packed.json",
    "data/c/tags/block/ores.json",
    "data/c/tags/block/storage_blocks.json",
    "data/c/tags/item/gems.json",
    "data/c/tags/item/ices.json",
    "data/c/tags/item/ices/blue.json",
    "data/c/tags/item/ices/ice.json",
    "data/c/tags/item/ices/packed.json",
    "data/c/tags/item/ingots.json",
    "data/c/tags/item/ores.json",
    "data/c/tags/item/raw_materials.json",
    "data/c/tags/item/storage_blocks.json",
    "data/c/tags/item/storage_blocks/quartz.json",
]


def main() -> None:
    check = "--check" in sys.argv
    bad = []
    for path in CARRIED:
        want = (CARRY / path).read_bytes()
        got = (PORT / path).read_bytes() if (PORT / path).exists() else b""
        if got != want:
            bad.append(path)
            if not check:
                (PORT / path).parent.mkdir(parents=True, exist_ok=True)
                (PORT / path).write_bytes(want)
    if check:
        if bad:
            raise SystemExit(f"slice 41 tree does not match: {', '.join(bad)}")
        print(f"slice 41: {len(CARRIED)} carried/written files match")
    else:
        print(f"slice 41: wrote {len(CARRIED)} files")


if __name__ == "__main__":
    main()
