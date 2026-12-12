#!/usr/bin/env bash
# Bounded in-game leg for slice 29 (the dry-ice worldgen pair).
# The headline assertions, stated before playing:
#
#   * a fresh world at seed 20261211 (same seed, same world name, both games);
#   * natural generation: dry ice generates only in icy biomes (the jar's
#     `#powah:has_dry_ice`), so the leg hunts one — `/locate biome` for each
#     of the seven snowy/frozen land biomes, tp to the nearest hit and
#     verify it with `/execute if biome` — forceloads and visits the 5x5
#     chunks around the hit, reads one natural dry-ice block back by `find-block` +
#     `ctl block`, then counts server-side over y -64..64 (fill reports the
#     count directly); the count must be >= 1 (9 veins/chunk x size 17 in an
#     icy biome expects >>);
#   * the unmodded control game on the SAME seed refuses the block id
#     (parsed reply) right after launch and this leg fails there;
#   * `/place feature` decode differential: in solid stone it writes dry
#     ice (parsed fill count >= 1), in air nothing;
#   * the block places by id, `#c:ices/dry` and `#minecraft:mineable/pickaxe`
#     match it in game, and survival + iron pickaxe mines it for itself x1
#     (parsed drops — the jar's drop-itself loot);
#   * the Energizing Orb turns TWO blue ice into 1 dry ice at exactly
#     10,000 FE (the nitro rod falls by exactly that — the jar's
#     `energizing/dry_ice` file takes two `c:ices/blue` slots);
#   * SELFTEST=dry-ice inverts the natural-count assertion -> EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-dryice.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-dryice.sh   # negative leg
#   SELFTEST=dry-ice ... tools/e2e-dryice.sh             # must end FAIL + EXIT:1
#   D_SKIP=1 ... tools/e2e-dryice.sh                     # skip the natural scan (probe guard)
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-dryice.sock}
WORLD=PowahDryIceE2E
SEED=20261211
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-dryice-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() { ctl logs --lines 40 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cleanup() {
    rc=$?
    timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
}
trap cleanup EXIT

time_of() { sed -nE 's/.* t=([0-9]+)\)$/\1/p' <<<"$1"; }
energy_of() { sed -nE 's/.* at [-0-9]+,[-0-9]+,[-0-9]+: ([0-9]+)\/[0-9]+ FE.*/\1/p' <<<"$1"; }

info() { # info X Y Z — a fresh reply, never a stale chat line
    local out line before before_t line_t tries
    before=$(ctl messages 20 | jq -r '.chat[]' | grep -E " at $1,$2,$3:" | head -1)
    before_t=$(time_of "$before")
    for tries in 1 2 3 4 5; do
        say "powah info $1 $2 $3"
        for _ in $(seq 1 12); do
            ctl wait 4 >/dev/null
            out=$(ctl messages 20)
            line=$(jq -r '.chat[]' <<<"$out" | grep -E " at $1,$2,$3:|No Powah block" | head -1)
            [ -n "$line" ] || continue
            line_t=$(time_of "$line")
            if [ -n "$line_t" ] && [ -n "$before_t" ]; then
                [ "$line_t" -gt "$before_t" ] && { echo "$line"; return; }
            elif [ "$line" != "$before" ]; then
                echo "$line"
                return
            fi
        done
        before=$line
        before_t=$line_t
    done
    echo "NO-INFO $(jq -c '{chat,action_bar}' <<<"$out")"
}

orb_slot() { ctl container "$1" "$2" "$3" | jq -c --argjson n "$4" '.slots[$n]'; }

# count_dry BX BZ — server-side count of powah:dry_ice over the 5x5-chunk
# volume centred on BX,BZ, y -64..64 split at 0 (16x16x65 = 16640 < the
# 32768 fill limit). Destructive: run find-block first.
count_dry() {
    local bx=$1 bz=$2 total=0 cx cz x0 z0 reply n band
    for cx in -2 -1 0 1 2; do
        for cz in -2 -1 0 1 2; do
            x0=$((bx - 32 + cx * 16)); z0=$((bz - 32 + cz * 16))
            for band in "-64 0" "1 64"; do
                set -- $band
                reply=$(ctl command "fill $x0 $1 $z0 $((x0 + 15)) $2 $((z0 + 15)) minecraft:air replace powah:dry_ice" 2>/dev/null || true)
                n=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
                total=$((total + ${n:-0}))
            done
        done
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
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:dry_ice (parsed reply above)" ;;
        *) fail "the control game knew powah:dry_ice, so the block did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:dry_ice is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 64 minecraft:air" >/dev/null
ctl wait 4

if [ "${D_SKIP:-0}" = 1 ]; then
    echo "  (natural scan skipped by D_SKIP probe guard)"
else
echo "== slice 29: natural generation — hunt an icy biome, then count dry ice =="
ICY_BIOMES="minecraft:frozen_peaks minecraft:frozen_river minecraft:ice_spikes \
minecraft:snowy_beach minecraft:snowy_plains minecraft:snowy_slopes minecraft:snowy_taiga"
BX="" BZ="" BBIOME=""
for biome in $ICY_BIOMES; do
    reply=$(ctl command "locate biome $biome" 2>/dev/null || true)
    echo "  locate biome $biome -> $reply"
    coords=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*at \[\([-0-9]*\), \([0-9]*\), \([0-9-]*\)\].*/\1 \2 \3/p')
    [ -n "$coords" ] || continue
    set -- $coords
    lx=$1 ly=$2 lz=$3
    ctl command "tp @s $((lx + 8)).5 $((ly + 5)) $((lz + 8)).5" >/dev/null
    ctl wait 40
    verify=$(ctl command "execute if biome $((lx + 8)) $((ly + 5)) $((lz + 8)) $biome" 2>/dev/null || true)
    echo "  verify $biome at $((lx + 8)),$((ly + 5)),$((lz + 8)) -> $verify"
    case "$verify" in
        *'"Test passed"'*)
            BX=$((lx - lx % 16)) BZ=$((lz - lz % 16)) BBIOME=$biome
            break ;;
    esac
done
[ -n "$BX" ] || fail "no icy biome located and verified (locate biome over the seven icy land biomes, seed $SEED)"
echo "  natural scan volume: 5x5 chunks around $BX,$BZ ($BBIOME)"
ctl command "forceload add $((BX - 32)) $((BZ - 32)) $((BX + 47)) $((BZ + 47))" >/dev/null
for cx in -2 -1 0 1 2; do
    for cz in -2 -1 0 1 2; do
        ctl command "tp @s $((BX + cx * 16 + 8)).5 30 $((BZ + cz * 16 + 8)).5" >/dev/null
        ctl wait 15
    done
done
ctl wait 60
ctl command "tp @s $((BX + 8)).5 0 $((BZ + 8)).5" >/dev/null
ctl wait 10
found=$(ctl find-block powah:dry_ice 96 2>/dev/null || true)
echo "  find-block powah:dry_ice 96 -> $found"
ore_pos=$(jq -r '.nearest[0].pos // empty | @csv' <<<"$found" 2>/dev/null)
echo "  first natural dry ice at: $ore_pos"
readback=""
if [ -n "$ore_pos" ]; then
    IFS=, read -r OX OY OZ <<<"$ore_pos"
    readback=$(ctl block "$OX" "$OY" "$OZ" | jq -r '.block // empty')
    echo "  ctl block($OX,$OY,$OZ) = $readback"
fi

total_dry=$(count_dry "$BX" "$BZ")
echo "  natural dry-ice count over x/z $((BX - 32))..$((BX + 47)), y -64..64: $total_dry (9 veins/chunk x size 17 in an icy biome)"

if [ "$SELFTEST" = dry-ice ]; then
    [ "$total_dry" = 0 ] ||
        fail "SELFTEST flipped: natural generation wrote $total_dry dry ice into the icy scan volume, as it should"
else
    [ -n "$ore_pos" ] ||
        fail "no natural powah:dry_ice found by find-block in the generated icy scan volume (count $total_dry)"
    [ "$readback" = "powah:dry_ice" ] ||
        fail "ctl block at the found dry ice reads '$readback', not powah:dry_ice"
    [ "$total_dry" -ge 1 ] || fail "natural generation wrote no dry ice in the icy scan volume"
fi

fi
echo "== slice 29: /place feature decode — stone writes dry ice, air writes none =="
ctl command "tp @s 44.5 105 62.5" >/dev/null
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 100 56 47 105 63 minecraft:stone" >/dev/null
ctl wait 6
ctl command "place feature powah:dry_ice 42 102 58" >/dev/null
ctl command "place feature powah:dry_ice 43 102 59" >/dev/null
ctl command "place feature powah:dry_ice 42 103 60" >/dev/null
ctl wait 6
vein=$(ctl command "fill 40 100 56 47 105 63 minecraft:air replace powah:dry_ice" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
echo "  stone cube vein: dry-ice=${vein:-0}"
ctl command "fill 40 100 64 47 105 69 minecraft:air" >/dev/null
ctl command "place feature powah:dry_ice 42 102 66" >/dev/null
ctl wait 6
vein_air=$(ctl command "fill 40 100 64 47 105 69 minecraft:air replace powah:dry_ice" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
echo "  air cube vein: ${vein_air:-0}"
if [ "$SELFTEST" != dry-ice ]; then
    [ "${vein:-0}" -ge 1 ] || fail "place feature in stone wrote no dry ice"
    [ "${vein_air:-0}" = 0 ] || fail "place feature in air wrote ${vein_air} dry ice"
fi

echo "== slice 29: the block reads back, its tags match, survival mining drops itself =="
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
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
ctl command "fill 0 100 55 0 102 59 minecraft:air" >/dev/null
ctl command "tp @s 0.5 100 57.5" >/dev/null
ctl wait 6
echo "  look-at-block: $(ctl look-at-block 0 100 60)"
broken=$(ctl break 0 100 60 2>&1) || true
echo "  break: $broken"
echo "$broken" | jq -c '{scenario:"dry-ice-mine", drops}'
[ "$(jq -r '.block' <<<"$broken")" = "minecraft:air" ] ||
    fail "the dry ice at 0,100,60 did not break: $broken"
mined=$(jq -r '.drops["powah:dry_ice"] // 0' <<<"$broken")
[ "$mined" = 1 ] ||
    fail "mining the dry ice with an iron pickaxe dropped $mined, want itself x1"
ctl command "gamemode creative @s" >/dev/null

echo "== slice 29: the orb energizes two blue ice into 1 dry ice at exactly 10,000 FE =="
ctl command "setblock 48 100 60 powah:energizing_orb" >/dev/null
ctl command "setblock 48 101 60 powah:energizing_rod_nitro" >/dev/null
ctl wait 6
ctl command "item replace block 48 100 60 container.1 with minecraft:blue_ice 1" >/dev/null
ctl command "item replace block 48 100 60 container.2 with minecraft:blue_ice 1" >/dev/null
ctl wait 10
orb_line=$(info 48 100 60)
echo "  orb: $orb_line"
case "$orb_line" in
    *"0/10000 FE (recipe powah:dry_ice x1, inputs 2"*) ;;
    *) fail "the orb did not match the dry ice recipe at 10,000 FE: $orb_line" ;;
esac
say "powah set 200000 48 101 60"
ctl wait 10
out=""
for _ in $(seq 1 30); do
    out=$(orb_slot 48 100 60 0)
    case "$out" in *'"item":"powah:dry_ice"'*) break ;; esac
    ctl wait 10
done
echo "  orb output slot: $out"
case "$out" in
    *'"item":"powah:dry_ice"'*) ;;
    *) fail "the orb output is not dry ice: $out" ;;
esac
[ "$(jq -r '.count // 0' <<<"$out")" = 1 ] || fail "the orb output is not 1 dry ice: $out"
rod_line=$(info 48 101 60)
echo "  rod after: $rod_line"
[ "$(energy_of "$rod_line")" = 190000 ] ||
    fail "the nitro rod did not fall by exactly the recipe's 10,000 FE: $rod_line"

echo "PASS: fresh-seed natural generation wrote dry ice into an icy biome (biome hunt + find-block + ctl block readback + server fill count), the same seed unmodded refuses the id, /place feature writes dry ice only into stone, the block reads back in #c:ices/dry and #minecraft:mineable/pickaxe and survival mining with an iron pickaxe drops itself x1, and the orb energizes two blue ice into 1 dry ice at exactly 10,000 FE"
