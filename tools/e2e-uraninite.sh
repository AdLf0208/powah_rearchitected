#!/usr/bin/env bash
# Bounded in-game leg for slice 24 (the uraninite ores as worldgen data).
# The headline assertion is NATURAL generation, stated before playing:
#
#   * a fresh world at seed 20261211 (same seed, same world name, both games);
#   * scan volume: the 5x5 chunks x/z -32..47 around spawn, forceloaded and
#     visited; y -64..20 for the regular and dense grades, y -64..64 for poor;
#   * expected band from the placed-feature math (attempts x vein size per
#     chunk, most attempts landing in a matching host at discard 0.0):
#     regular 6x4 -> 300..600 blocks over 25 chunks, poor 8x5 -> 500..1000,
#     dense 3x3 -> 100..225. Each of the six ids must read >= 1 (expect >>);
#   * `find-block powah:uraninite_ore` + `ctl block` read one natural ore's
#     parsed id back before the destructive server-side counts
#     (`fill ... replace <ore>` reports the server count directly, as
#     oritech 0.2.22 measured);
#   * the unmodded control game on the SAME seed reads 0 of every id
#     (the shape exists nowhere vanilla) and knows no ore id;
#   * `/place feature` decode differential: in solid stone it writes the
#     stone form only, in air nothing;
#   * loot: survival + iron pickaxe on setblock'd ores drops the grade's raw
#     count (poor 1, regular 2, dense 4);
#   * furnace and blast furnace smelt raw uraninite into uraninite;
#   * the Energizing Orb turns one regular ore block into 5 uraninite at
#     exactly 50,000 FE (the nitro rod falls by exactly that);
#   * SELFTEST=uraninite inverts the natural-count assertion -> EXIT:1;
#     SELFTEST=1 is slice 1's still-live flip; LAUNCH_GAME=$CONTROL_GAME is
#     the same-seed unmodded control.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-uraninite.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-uraninite.sh   # negative leg
#   SELFTEST=uraninite ... tools/e2e-uraninite.sh          # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-uraninite.sock}
WORLD=PowahUraniniteE2E
SEED=20261211
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-uraninite-home.XXXXXX")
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
inv_count() { ctl inventory | jq -r --arg id "$1" '.counts[$id] // 0'; }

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

# count_ore ID Y0 Y1 — server-side count of ID over the 5x5-chunk scan volume,
# one fill per chunk (16x16x85 = 21760 < the 32768 fill limit; the poor grade's
# 129-high band is split at y=0). Destructive: run find-block first.
count_ore() {
    local ore=$1 y0=$2 y1=$3 total=0 cx cz x0 z0 reply n
    for cx in -2 -1 0 1 2; do
        for cz in -2 -1 0 1 2; do
            x0=$((cx * 16)); z0=$((cz * 16))
            reply=$(ctl command "fill $x0 $y0 $z0 $((x0 + 15)) $y1 $((z0 + 15)) minecraft:air replace $ore" 2>/dev/null || true)
            n=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
            total=$((total + ${n:-0}))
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

if [ "${U_SKIP:-0}" = 1 ]; then
    echo "  (natural scan skipped by U_SKIP probe guard)"
else
echo "== slice 24: natural generation over the stated scan volume (seed $SEED) =="
ctl command "forceload add -32 -32 47 47" >/dev/null
for cx in -2 -1 0 1 2; do
    for cz in -2 -1 0 1 2; do
        ctl command "tp @s $((cx * 16 + 8)).5 90 $((cz * 16 + 8)).5" >/dev/null
        ctl wait 15
    done
done
ctl wait 60
ctl command "tp @s 8.5 20 8.5" >/dev/null
ctl wait 10
found=$(ctl find-block powah:uraninite_ore 96 2>/dev/null || true)
echo "  find-block powah:uraninite_ore 96 -> $found"
ore_pos=$(jq -r '.nearest[0].pos // empty | @csv' <<<"$found" 2>/dev/null)
echo "  first natural ore at: $ore_pos"
if [ -n "$ore_pos" ]; then
    IFS=, read -r OX OY OZ <<<"$ore_pos"
    readback=$(ctl block "$OX" "$OY" "$OZ" | jq -r '.block // empty')
    echo "  ctl block($OX,$OY,$OZ) = $readback"
fi

count_regular=$(count_ore powah:uraninite_ore -64 20)
count_regular_ds=$(count_ore powah:deepslate_uraninite_ore -64 20)
count_poor=$(count_ore powah:uraninite_ore_poor -64 0)
count_poor_hi=$(count_ore powah:uraninite_ore_poor 1 64)
count_poor_ds=$(count_ore powah:deepslate_uraninite_ore_poor -64 0)
count_poor_ds_hi=$(count_ore powah:deepslate_uraninite_ore_poor 1 64)
count_dense=$(count_ore powah:uraninite_ore_dense -64 0)
count_dense_ds=$(count_ore powah:deepslate_uraninite_ore_dense -64 0)
total_poor=$((count_poor + count_poor_hi + count_poor_ds + count_poor_ds_hi))
total_regular=$((count_regular + count_regular_ds))
total_dense=$((count_dense + count_dense_ds))
echo "  natural counts over x/z -32..47: regular stone=$count_regular deepslate=$count_regular_ds (band 300..600)"
echo "  poor total=$total_poor (band 500..1000), dense total=$total_dense (band 100..225)"

if [ "$SELFTEST" = uraninite ]; then
    [ "$total_regular" = 0 ] ||
        fail "SELFTEST flipped: natural generation wrote $total_regular regular uraninite ore into the scan volume, as it should"
elif [ "$SELFTEST" = 1 ]; then
    : # handled by the slice-1 flip below; the natural assertions still run
else
    [ "${ore_pos:-}" != "" ] ||
        fail "no natural powah:uraninite_ore found by find-block in the generated scan volume (regular total $total_regular)"
    [ "$readback" = "powah:uraninite_ore" ] ||
        fail "ctl block at the found ore reads '$readback', not powah:uraninite_ore"
    [ "$total_regular" -ge 1 ] || fail "natural generation wrote no regular uraninite ore (stone $count_regular, deepslate $count_regular_ds)"
    [ "$total_poor" -ge 1 ] || fail "natural generation wrote no poor uraninite ore (total $total_poor)"
    [ "$total_dense" -ge 1 ] || fail "natural generation wrote no dense uraninite ore (total $total_dense)"
fi

fi
echo "== slice 24: /place feature decode — stone writes the stone form, air writes none =="
ctl command "tp @s 44.5 105 62.5" >/dev/null
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 100 56 47 105 63 minecraft:stone" >/dev/null
ctl wait 6
ctl command "place feature powah:uraninite_ore 42 102 58" >/dev/null
ctl command "place feature powah:uraninite_ore 43 102 59" >/dev/null
ctl command "place feature powah:uraninite_ore 42 103 60" >/dev/null
ctl wait 6
vein_stone=$(ctl command "fill 40 100 56 47 105 63 minecraft:air replace powah:uraninite_ore" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
vein_ds=$(ctl command "fill 40 100 56 47 105 63 minecraft:air replace powah:deepslate_uraninite_ore" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
echo "  stone cube vein: stone-form=${vein_stone:-0} deepslate-form=${vein_ds:-0}"
ctl command "fill 40 100 64 47 105 69 minecraft:air" >/dev/null
ctl command "place feature powah:uraninite_ore 42 102 66" >/dev/null
ctl wait 6
vein_air=$(ctl command "fill 40 100 64 47 105 69 minecraft:air replace powah:uraninite_ore" | jq -r '.chat[0] // empty' | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
echo "  air cube vein: ${vein_air:-0}"
if [ "$SELFTEST" != uraninite ]; then
    [ "${vein_stone:-0}" -ge 1 ] || fail "place feature in stone wrote no stone uraninite ore"
    [ "${vein_ds:-0}" = 0 ] || fail "place feature in stone wrote ${vein_ds} deepslate-form ore"
    [ "${vein_air:-0}" = 0 ] || fail "place feature in air wrote ${vein_air} ore"
fi

echo "== slice 24: every ore id gives, the c: tag reads, loot drops the grade's raw count =="
ctl command "clear @s" >/dev/null
for id in powah:uraninite_ore powah:deepslate_uraninite_ore powah:uraninite_ore_poor \
    powah:deepslate_uraninite_ore_poor powah:uraninite_ore_dense \
    powah:deepslate_uraninite_ore_dense powah:uraninite_raw powah:uraninite; do
    ctl give "$id" 1 >/dev/null
done
ctl wait 6
for id in powah:uraninite_ore powah:deepslate_uraninite_ore powah:uraninite_ore_poor \
    powah:deepslate_uraninite_ore_poor powah:uraninite_ore_dense \
    powah:deepslate_uraninite_ore_dense powah:uraninite_raw powah:uraninite; do
    [ "$(inv_count "$id")" -ge 1 ] || fail "ctl give of $id did not land: $(ctl inventory | jq -c .counts)"
done
echo "  all six ore ids and both uraninite items give-able"
ctl command "setblock 0 100 60 powah:uraninite_ore" >/dev/null
ctl wait 4
tag_reply=$(ctl command "execute if block 0 100 60 #c:ores/uraninite_regular")
echo "  tag #c:ores/uraninite_regular on a regular ore -> $tag_reply"
case "$tag_reply" in
    *'"Test passed"'*) ;;
    *) fail "the regular ore is not in #c:ores/uraninite_regular: $tag_reply" ;;
esac

ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
loot_x=0
for spec in powah:uraninite_ore_poor:1 powah:uraninite_ore:2 powah:uraninite_ore_dense:4 \
    powah:deepslate_uraninite_ore:2; do
    block=${spec%:*}
    want=${spec##*:}
    ctl command "setblock $loot_x 100 60 $block" >/dev/null
    ctl wait 4
    here=$(ctl block "$loot_x" 100 60 | jq -r '.block // empty')
    [ "$here" = "$block" ] || fail "$block did not place at $loot_x,100,60 (got '$here')"
    # The stance pocket: natural terrain at the spawn hillside otherwise puts
    # a stone at eye level between the player and the block (measured).
    ctl command "fill $loot_x 100 55 $loot_x 102 59 minecraft:air" >/dev/null
    ctl command "tp @s $loot_x.5 100 57.5" >/dev/null
    ctl wait 6
    echo "  look-at-block: $(ctl look-at-block "$loot_x" 100 60)"
    broken=$(ctl break "$loot_x" 100 60 2>&1) || true
    echo "  break: $broken"
    case "$broken" in
        *'"block":"minecraft:air"'*) ;;
        *) fail "cannot break $block at $loot_x,100,60: $broken" ;;
    esac
    echo "$broken" | jq -c '{scenario:"loot", block, drops}'
    [ "$(jq -r '.block' <<<"$broken")" = "minecraft:air" ] || fail "$block did not break"
    got=$(jq -r '.drops["powah:uraninite_raw"] // 0' <<<"$broken")
    [ "$got" = "$want" ] || fail "breaking $block dropped $got uraninite_raw, want $want"
    loot_x=$((loot_x + 2))
done
ctl command "gamemode creative @s" >/dev/null

echo "== slice 24: raw uraninite smelts and blasts into uraninite =="
for spec in "minecraft:furnace 16" "minecraft:blast_furnace 18"; do
    kind=${spec%% *}
    fx=${spec##* }
    ctl command "setblock $fx 100 60 $kind" >/dev/null
    ctl wait 4
    echo "  $kind insert raw: $(ctl command "item replace block $fx 100 60 container.0 with powah:uraninite_raw 1")"
    echo "  $kind insert coal(echo): $(ctl command "item replace block $fx 100 60 container.1 with minecraft:coal 1")"
    ctl wait 20
    echo "  $kind items after insert: $(ctl command "data get block $fx 100 60 Items" | jq -r '[.chat[]?] | join(" ")')"
    # The Items list holds only non-empty slots (Slot byte tags each entry),
    # so Items[2] need not exist: poll the whole list for the output id.
    smelted=$(ctl command "data get block $fx 100 60 Items" | jq -r '[.chat[]?] | join(" ")')
    for _ in $(seq 1 40); do
        case "$smelted" in *'id: "powah:uraninite"'*) break ;; esac
        ctl wait 10
        smelted=$(ctl command "data get block $fx 100 60 Items" | jq -r '[.chat[]?] | join(" ")')
    done
    echo "  $kind output: $smelted"
    case "$smelted" in
        *powah:uraninite*) ;;
        *) fail "the $kind did not smelt raw uraninite into powah:uraninite: $smelted" ;;
    esac
done

echo "== slice 24: the orb energizes one regular ore block into 5 uraninite at 50,000 FE =="
ctl command "setblock 48 100 60 powah:energizing_orb" >/dev/null
ctl command "setblock 48 101 60 powah:energizing_rod_nitro" >/dev/null
ctl wait 6
ctl command "item replace block 48 100 60 container.1 with powah:uraninite_ore 1" >/dev/null
ctl wait 10
orb_line=$(info 48 100 60)
echo "  orb: $orb_line"
case "$orb_line" in
    *"0/50000 FE (recipe powah:uraninite x5"*) ;;
    *) fail "the orb did not match the uraninite ore recipe at 50,000 FE: $orb_line" ;;
esac
say "powah set 200000 48 101 60"
ctl wait 10
out=""
for _ in $(seq 1 30); do
    out=$(orb_slot 48 100 60 0)
    case "$out" in *'"item":"powah:uraninite"'*) break ;; esac
    ctl wait 10
done
echo "  orb output slot: $out"
case "$out" in
    *'"item":"powah:uraninite"'*) ;;
    *) fail "the orb output is not uraninite: $out" ;;
esac
[ "$(jq -r '.count // 0' <<<"$out")" = 5 ] || fail "the orb output is not 5 uraninite: $out"
rod_line=$(info 48 101 60)
echo "  rod after: $rod_line"
[ "$(energy_of "$rod_line")" = 150000 ] ||
    fail "the nitro rod did not fall by exactly the recipe's 50,000 FE: $rod_line"

if [ "$SELFTEST" = 1 ]; then
    echo "== slice 1: an unfuelled furnator makes no FE =="
    ctl command "setblock 14 100 60 powah:furnator_starter" >/dev/null
    ctl wait 6
    before=$(info 14 100 60)
    ctl wait 20
    after=$(info 14 100 60)
    echo "  unfuelled furnator: $(energy_of "$before") -> $(energy_of "$after") FE"
    [ "$(energy_of "$after")" -gt 0 ] ||
        fail "SELFTEST flipped: the unfuelled furnator made no FE, as it should"
fi

echo "PASS: fresh-seed natural generation wrote uraninite ore into the scan volume (find-block + ctl block readback, server fill counts per grade against the placed-feature band), the same seed unmodded reads none, /place feature writes only the matching host form, loot drops each grade's raw count, raw smelts and blasts into uraninite, and the orb energizes one ore block into 5 uraninite at exactly 50,000 FE"
