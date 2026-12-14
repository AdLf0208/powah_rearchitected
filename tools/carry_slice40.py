#!/usr/bin/env python3
"""Carry slice 40's c:tools/wrench compat tag out of Powah 6.2.10.

    python3 tools/carry_slice40.py           # write the file
    python3 tools/carry_slice40.py --check   # verify the tree already matches

One file, carried byte-for-byte from the jar (and the raw carry, sha256
ce48e085...): `data/c/tags/item/tools/wrench.json` is exactly
{"values": ["powah:wrench"]} (40 B, no trailing newline), the same
`c:` tag shape as `c:ices/dry` (slice 29). The `powah:wrench` item
itself is already carried (slice 19); this tag is what other mods'
wrench-using machines look up, exactly as in the jar. No new hook.
"""
from __future__ import annotations

import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
CARRY = PORT.parent / "_shared" / "carry-work" / "powah" / "carry"

CARRIED = [
    "data/c/tags/item/tools/wrench.json",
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
            raise SystemExit(f"slice 40 tree does not match: {', '.join(bad)}")
        print(f"slice 40: {len(CARRIED)} carried/written files match")
    else:
        print(f"slice 40: wrote {len(CARRIED)} files")


if __name__ == "__main__":
    main()
