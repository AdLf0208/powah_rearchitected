#!/usr/bin/env bash
# Bounded in-game leg for slice 39 (dry-ice worldgen tag completion).
# The headline assertions, stated before playing:
#
#   * a fresh world at seed 20261214 (same seed, same world name, both games);
#   * natural generation in a NEWLY-added biome: slice 39 completes the
#     authored #powah:has_dry_ice expansion from slice 29's eight freezing
#     biomes to the jar union (#c:icy U #forge:is_cold/overworld =
#     c:is_cold/overworld, 20 biomes). The leg hunts one of the twelve
#     added biomes and accepts only a PURE chunk — all sixteen biome
#     quarts of the chunk verified as that biome at y=2 — because a 5x5
#     scan around a located point is not discriminating: the first
#     slice-39 run on the 0.2.38 game read 378 dry ice around a grove
#     locate point, and the probes (kept in evidence) traced every found
#     block to interleaved snowy_plains quarts, a slice-29 biome (the same
#     probes read a pure plains scan at 0, so the pin's modifier does
#     discriminate by tag). In the pure chunk the leg reads one natural
#     dry-ice block by find-block + ctl block, then counts server-side
#     over y -64..64 (fill reports the count directly). The count must
#     lie in the jar band for one chunk, 1..=153 (9 veins/chunk x size 17,
#     Features.java:34,54,65; the 5x5 form of the same band is 1..=3825).
#     On 0.2.38 — whose tag omits every biome hunted here — the pure-chunk
#     count is 0 and this leg fails there (the in-game red run);
#   * /place feature powah:dry_ice decode differential: in solid stone it
#     writes dry ice (parsed fill count >= 1), in air nothing (parsed 0) —
#     the ore targets only stone/deepslate replaceables;
#   * the block places by id and #c:ices/dry and #minecraft:mineable/
#     pickaxe match it in game;
#   * the unmodded control game on the SAME seed refuses the block id
#     (parsed setblock reply; find-block probe echoed) and this leg fails
#     there;
#   * SELFTEST=dry-ice-worldgen inverts the natural-count assertion ->
#     EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-dryiceworldgen.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-dryiceworldgen.sh   # negative leg
#   SELFTEST=dry-ice-worldgen ... tools/e2e-dryiceworldgen.sh   # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-dryiceworldgen.sock}
WORLD=PowahDryIceWorldgenE2E
SEED=20261214
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-dryiceworldgen-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { ctl logs --lines 40 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cleanup() {
    rc=$?
    timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
}
trap cleanup EXIT

biome_is() { # X Y Z BIOME — true iff /execute if biome passes there
    local r
    r=$(ctl command "execute if biome $1 $2 $3 $4" 2>/dev/null || true)
    case "$r" in *'"Test passed"'*) return 0 ;; *) return 1 ;; esac
}

chunk_pure() { # CX CZ BIOME — every quart centre of the chunk is BIOME (y=2)
    local cx=$1 cz=$2 b=$3 qx qz
    for qx in 2 6 10 14; do
        for qz in 2 6 10 14; do
            biome_is $((cx + qx)) 2 $((cz + qz)) "$b" || return 1
        done
    done
    return 0
}

# count_dry_chunk CX CZ — server-side count of powah:dry_ice over the one
# chunk at CX,CZ, y -64..64 split at 0 (16x16x65 = 16640 < the 32768 fill
# limit). Destructive: run find-block first.
count_dry_chunk() {
    local cx=$1 cz=$2 total=0 reply n band
    for band in "-64 0" "1 64"; do
        set -- $band
        reply=$(ctl command "fill $cx $1 $cz $((cx + 15)) $2 $((cz + 15)) minecraft:air replace powah:dry_ice" 2>/dev/null || true)
        n=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
        total=$((total + ${n:-0}))
    done
    echo "$total"
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: the dry-ice id must be unknown without the package, and
# known (placeable, then cleared) with it. Runs before every other section
# so the control leg states this refusal first.
probe=$(ctl command "setblock 44 100 64 powah:dry_ice")
echo "  setblock powah:dry_ice probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    fb=$(ctl find-block powah:dry_ice 16 2>/dev/null || true)
    echo "  find-block powah:dry_ice probe (control) -> $fb"
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:dry_ice (parsed reply above); find-block reads no natural dry ice" ;;
        *) fail "the control game knew powah:dry_ice, so the block did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:dry_ice is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 64 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 39: natural generation in a pure newly-added chunk — hunt, find-block, count in the jar band =="
# Only biomes slice 29's tag omitted (the twelve slice 39 adds).
NEW_BIOMES="minecraft:grove minecraft:cold_ocean minecraft:taiga \
minecraft:jagged_peaks minecraft:windswept_hills \
minecraft:old_growth_pine_taiga minecraft:old_growth_spruce_taiga \
minecraft:stony_shore minecraft:windswept_forest \
minecraft:windswept_gravelly_hills minecraft:deep_cold_ocean \
minecraft:deep_frozen_ocean"
OFFS="0"
for d in 16 32 48 64 80 96 112 128 160 192 224 256 320; do OFFS="$OFFS -$d $d"; done
PX="" PZ="" BBIOME=""
for biome in $NEW_BIOMES; do
    [ -n "$PX" ] && break
    reply=$(ctl command "locate biome $biome" 2>/dev/null || true)
    echo "  locate biome $biome -> $reply"
    coords=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*at \[\([-0-9]*\), \([0-9]*\), \([0-9-]*\)\].*/\1 \2 \3/p')
    [ -n "$coords" ] || continue
    set -- $coords
    lx=$1 ly=$2 lz=$3
    BX=$((lx - lx % 16)); BZ=$((lz - lz % 16))
    for off in $OFFS; do
        for cand in "$((BX + off)),$BZ" "$BX,$((BZ + off))"; do
            cx=${cand%%,*}; cz=${cand##*,}
            ctl command "tp @s $((cx + 8)).5 30 $((cz + 8)).5" >/dev/null
            ctl wait 5
            if chunk_pure "$cx" "$cz" "$biome"; then
                PX=$cx PZ=$cz BBIOME=$biome
                echo "  pure chunk: $biome at chunk $PX,$PZ (all 16 quarts verified at y=2)"
                break
            fi
        done
        [ -n "$PX" ] && break
    done
done
[ -n "$PX" ] || fail "no pure newly-added chunk found (16-quart sweep around the locate points of the twelve slice-39 biomes, seed $SEED)"
ctl command "forceload add $PX $PZ $((PX + 15)) $((PZ + 15))" >/dev/null
ctl command "tp @s $((PX + 8)).5 30 $((PZ + 8)).5" >/dev/null
ctl wait 60
ctl command "tp @s $((PX + 8)).5 0 $((PZ + 8)).5" >/dev/null
ctl wait 10
found=$(ctl find-block powah:dry_ice 96 2>/dev/null || true)
echo "  find-block powah:dry_ice 96 -> $found"
ore_pos=$(jq -r '.nearest[0].pos // empty | @csv' <<<"$found" 2>/dev/null)
# Prefer the first listed block inside the pure chunk (the nearest overall
# may sit in a bordering chunk); fall back to nearest[0].
for cand_pos in $(jq -r '.nearest[]?.pos | @csv' <<<"$found" 2>/dev/null); do
    IFS=, read -r CX CY CZ <<<"$cand_pos"
    if [ "$CX" -ge "$PX" ] && [ "$CX" -le $((PX + 15)) ] && [ "$CZ" -ge "$PZ" ] && [ "$CZ" -le $((PZ + 15)) ]; then
        ore_pos=$cand_pos
        echo "  readback target: first in-chunk find-block entry $ore_pos"
        break
    fi
done
echo "  first natural dry ice at: $ore_pos"
readback="" found_biome=""
if [ -n "$ore_pos" ]; then
    IFS=, read -r OX OY OZ <<<"$ore_pos"
    readback=$(ctl block "$OX" "$OY" "$OZ" | jq -r '.block // empty')
    echo "  ctl block($OX,$OY,$OZ) = $readback"
    ctl command "tp @s $OX.5 $((OY + 40)) $OZ.5" >/dev/null
    ctl wait 20
    if biome_is "$OX" "$OY" "$OZ" "$BBIOME"; then found_biome=$BBIOME; fi
    echo "  biome at the found block: ${found_biome:-not-$BBIOME}"
fi

total_dry=$(count_dry_chunk "$PX" "$PZ")
echo "  natural dry-ice count in the pure $BBIOME chunk $PX,$PZ, y -64..64: $total_dry (jar band 1..=153 = 9 veins/chunk x size 17 x 1 chunk)"

if [ "$SELFTEST" = dry-ice-worldgen ]; then
    [ "$total_dry" = 0 ] ||
        fail "SELFTEST flipped: natural generation wrote $total_dry dry ice into the pure $BBIOME chunk, as it should"
else
    [ "$total_dry" -ge 1 ] || fail "natural generation wrote no dry ice in the pure $BBIOME chunk $PX,$PZ (count 0 is the 0.2.38 tag's answer)"
    [ "$total_dry" -le 153 ] || fail "natural dry-ice count $total_dry exceeds the jar band maximum 153 (9 veins x size 17 x 1 chunk)"
    [ -n "$ore_pos" ] ||
        fail "no natural powah:dry_ice found by find-block around the pure $BBIOME chunk (count $total_dry)"
    [ "$readback" = "powah:dry_ice" ] ||
        fail "ctl block at the found dry ice reads '$readback', not powah:dry_ice"
    in_chunk=0
    if [ "$OX" -ge "$PX" ] && [ "$OX" -le $((PX + 15)) ] && [ "$OZ" -ge "$PZ" ] && [ "$OZ" -le $((PZ + 15)) ]; then in_chunk=1; fi
    if [ "$in_chunk" != 1 ] && [ "$found_biome" != "$BBIOME" ]; then
        fail "the nearest natural dry ice at $ore_pos is neither inside the pure $BBIOME chunk nor in $BBIOME"
    fi
fi

echo "== slice 39: /place feature decode — stone writes dry ice, air writes none =="
ctl command "tp @s 44.5 105 62.5" >/dev/null
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 100 56 47 105 63 minecraft:stone" >/dev/null
ctl wait 6
ctl command "place feature powah:dry_ice 42 102 58" >/dev/null
ctl command "place feature powah:dry_ice 43 102 59" >/dev/null
ctl command "place feature powah:dry_ice 42 103 60" >/dev/null
ctl wait 6
vein=$(ctl command "fill 40 100 56 47 105 63 minecraft:air replace powah:dry_ice" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
echo "  stone cube vein: dry-ice=${vein:-0} (parsed)"
ctl command "fill 40 100 64 47 105 69 minecraft:air" >/dev/null
ctl command "place feature powah:dry_ice 42 102 66" >/dev/null
ctl wait 6
vein_air=$(ctl command "fill 40 100 64 47 105 69 minecraft:air replace powah:dry_ice" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
echo "  air cube vein: ${vein_air:-0} (parsed, exact)"
if [ "$SELFTEST" != dry-ice-worldgen ]; then
    [ "${vein:-0}" -ge 1 ] || fail "place feature in stone wrote no dry ice"
    [ "${vein_air:-0}" = 0 ] || fail "place feature in air wrote ${vein_air} dry ice"
fi

echo "== slice 39: the block reads back by id and its tags match =="
ctl command "setblock 0 100 60 powah:dry_ice" >/dev/null
ctl wait 4
here=$(ctl block 0 100 60 | jq -r '.block // empty')
echo "  ctl block(0,100,60) = $here"
[ "$here" = "powah:dry_ice" ] || fail "powah:dry_ice did not read back at 0,100,60 (got '$here')"
for tag in "c:ices/dry" "minecraft:mineable/pickaxe"; do
    tag_reply=$(ctl command "execute if block 0 100 60 #$tag")
    echo "  tag #$tag on the placed block -> $tag_reply"
    case "$tag_reply" in
        *'"Test passed"'*) ;;
        *) fail "the placed dry ice is not in #$tag: $tag_reply" ;;
    esac
done

echo "PASS: fresh-seed natural generation wrote dry ice into a pure slice-39 chunk ($BBIOME at $PX,$PZ, count $total_dry in the jar band 1..=153, find-block + ctl block readback exact, found block inside the chunk or in $BBIOME), /place feature writes dry ice into stone (parsed ${vein:-0}) and none into air (parsed 0 exact), the block reads back in #c:ices/dry and #minecraft:mineable/pickaxe"
