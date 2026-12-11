#!/usr/bin/env bash
# Bounded in-game leg for slice 23 (the Thermo Generator ladder). Same game,
# control and fail-capability discipline as tools/e2e-magmator.sh, but the
# asserted state is the thermo's coolant tank, the heat below it and its
# generating figure:
#   * a water bucket empties into the tank through the block's own use hook
#     (`FluidUtil.interactWithFluidHandler`, as upstream's `ThermoBlock.useItemOn`),
#     and a starter thermo over a lava source then makes exactly 20 FE/t — the
#     starter passive generation at ratio 1 (water 0C, lava 1000) — measured on
#     the replies' own clocks, while the tank loses exactly 1 mB per 40 ticks
#     and the readout's `generating` reads 20;
#   * the same water-filled thermo over stone (the differential) reads
#     `generating 0`, gains nothing and drains nothing — heat 0 ends generation;
#   * a lava bucket on the thermo is refused by its coolant validator (only
#     water is a coolant): the tank stays as it was;
#   * all seven tiers read back their exact capacity and per-side transfer
#     (the passive generation row is pinned by the unit tests and the starter's
#     in-game rate; the other tiers' rates are not asserted here);
#   * the plate and seven carried recipes craft in a real table
#     (`craft_check.py`, `CRAFT_ONLY=thermo`);
#   * a filled thermo broken in survival drops an item carrying its buffer and
#     its tank (`keepEnergy`/`keepFluid`), and placing it restores both;
#   * SELFTEST=thermo inverts the made-FE half and must end EXIT:1;
#   * SELFTEST=1 is slice 1's still-live flip; LAUNCH_GAME=$CONTROL_GAME is the
#     unmodded control, which fails at the first powah block.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
# The delivered package bytes are not touched by this script.
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-thermo.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-thermo.sh     # negative leg
#   SELFTEST=thermo ... tools/e2e-thermo.sh               # must end FAIL + EXIT:1
#   SELFTEST=1 ...      tools/e2e-thermo.sh               # slice-1 flip, EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-thermo.sock}
WORLD=PowahThermoE2E
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-thermo-home.XXXXXX")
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
fluid_amount() { sed -nE 's/.*fluid [a-z_:]+ ([0-9]+) mB.*/\1/p' <<<"$1"; }
fluid_id() { sed -nE 's/.*fluid ([a-z_:]+) [0-9]+ mB.*/\1/p' <<<"$1"; }
generating_of() { sed -nE 's/.*generating ([0-9]+),.*/\1/p' <<<"$1"; }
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

click_north() { # click_north ITEM X Y Z — hold ITEM, stand north, hit its north face
    ctl give "$1" 1 >/dev/null
    ctl wait 3
    ctl select "$1" >/dev/null
    ctl wait 2
    ctl command "tp @s $(( $2 )).5 $(( $3 )) $(( $4 - 4 )).5" >/dev/null
    ctl wait 2
    echo "  interact($1): $(ctl interact "$2" "$3" "$4" north)"
    ctl wait 6
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed 20261105 \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40
ctl command "fill -6 99 56 26 99 70 minecraft:stone" >/dev/null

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

echo "== slice 23: a starter thermo over lava, filled with water =="
ctl command "setblock 0 99 60 minecraft:lava" >/dev/null
ctl command "setblock 0 100 60 powah:thermo_generator_starter" >/dev/null
ctl wait 6
# The whole-case control: an unmodded game knows none of the ids, so the block is air.
block=$(ctl block 0 100 60 | jq -r '.block // empty')
case "$block" in
    powah:thermo_generator_starter) ;;
    *) fail "expected powah:thermo_generator_starter at 0,100,60, got '$block'" ;;
esac
below=$(ctl block 0 99 60 | jq -r '.block // empty')
[ "$below" = "minecraft:lava" ] || fail "the heat source below is not lava: '$below'"

before=$(info 0 100 60)
echo "  before: $before"
[ "$(fluid_amount "$before")" = 0 ] || fail "a fresh thermo's tank is not empty: $before"
[ "$(energy_of "$before")" = 0 ] || fail "a fresh thermo holds FE: $before"
[ "$(generating_of "$before")" = 0 ] || fail "a fresh thermo reads generating: $before"

click_north minecraft:water_bucket 0 100 60
filled=""
for _ in 1 2 3 4 5; do
    filled=$(info 0 100 60)
    [ "$(fluid_id "$filled")" = "minecraft:water" ] && break
    ctl wait 10
done
echo "  after the water bucket: $filled"
[ "$(fluid_id "$filled")" = "minecraft:water" ] ||
    fail "the tank does not hold water after the bucket: $filled"
[ "$(generating_of "$filled")" = 20 ] ||
    fail "the thermo over lava does not read generating 20: $filled"
[ "$(inv_count minecraft:bucket)" -ge 1 ] ||
    fail "the emptied bucket did not come back to the hand: $(ctl inventory | jq -c .counts)"

echo "== slice 23: exactly 20 FE/t and exactly 1 mB per 40 ticks, on the replies' own clocks =="
ctl wait 40
rate1=$(info 0 100 60)
# The drain assertion counts the multiples of 40 strictly between the two
# replies' clocks, so both endpoints must sit off a drain tick: a reply read
# at t%40==0 can precede that tick's drain and shift the count by one
# (measured: 999 -> 997 mB over t=196..280 is two drains, not three).
while [ $(( $(time_of "$rate1") % 40 )) -eq 0 ]; do
    ctl wait 1
    rate1=$(info 0 100 60)
done
ctl wait 80
rate2=$(info 0 100 60)
while [ $(( $(time_of "$rate2") % 40 )) -eq 0 ]; do
    ctl wait 1
    rate2=$(info 0 100 60)
done
echo "  rate1: $rate1"
echo "  rate2: $rate2"
e1=$(energy_of "$rate1"); e2=$(energy_of "$rate2")
t1=$(time_of "$rate1"); t2=$(time_of "$rate2")
a1=$(fluid_amount "$rate1"); a2=$(fluid_amount "$rate2")
echo "  energy $e1 -> $e2 over dt=$((t2 - t1)) (want $((20 * (t2 - t1)))); tank $a1 -> $a2 mB"
if [ "$SELFTEST" = thermo ]; then
    [ "$e2" = 0 ] ||
        fail "SELFTEST flipped: the filled thermo made $e2 FE, as it should"
else
    [ $((e2 - e1)) -eq $((20 * (t2 - t1))) ] ||
        fail "the thermo did not make exactly 20 FE/t: $e1 -> $e2 over $((t2 - t1)) ticks"
    want_drain=$(( t2 / 40 - t1 / 40 ))
    [ $((a1 - a2)) -eq "$want_drain" ] ||
        fail "the thermo did not drain exactly 1 mB per 40 ticks: $a1 -> $a2 mB over $((t2 - t1)) ticks (want $want_drain)"
    [ "$(generating_of "$rate2")" = 20 ] ||
        fail "the thermo stopped reading generating 20: $rate2"
fi

echo "== slice 23: the stone-below differential makes nothing =="
ctl command "setblock 6 100 60 powah:thermo_generator_starter" >/dev/null
ctl wait 6
click_north minecraft:water_bucket 6 100 60
ctl wait 60
stone=$(info 6 100 60)
echo "  stone thermo: $stone"
[ "$(fluid_id "$stone")" = "minecraft:water" ] ||
    fail "the stone thermo's tank did not fill with water: $stone"
[ "$(generating_of "$stone")" = 0 ] ||
    fail "the stone thermo does not read generating 0: $stone"
[ "$(energy_of "$stone")" = 0 ] ||
    fail "the stone thermo made FE: $stone"
[ "$(fluid_amount "$stone")" = 1000 ] ||
    fail "the stone thermo drained coolant: $stone"

echo "== slice 23: a lava bucket is no coolant =="
lava_before=$(info 6 100 60)
click_north minecraft:lava_bucket 6 100 60
ctl wait 20
lava_after=$(info 6 100 60)
echo "  lava bucket on the stone thermo: $lava_after"
[ "$(fluid_id "$lava_after")" = "minecraft:water" ] ||
    fail "the lava bucket reached the thermo's coolant tank: $lava_after"
[ "$(fluid_amount "$lava_after")" = "$(fluid_amount "$lava_before")" ] ||
    fail "the lava bucket changed the thermo's tank amount: $lava_before -> $lava_after"
[ "$(energy_of "$lava_after")" = 0 ] ||
    fail "the thermo made FE after a lava bucket: $lava_after"

echo "== slice 23: every tier reads its own capacity and transfer =="
tier_x=0
for spec in starter:20000:80 basic:80000:320 hardened:200000:800 blazing:800000:3200 \
    niotic:2000000:8000 spirited:8000000:32000 nitro:40000000:160000; do
    tier=${spec%%:*}
    rest=${spec#*:}
    cap=${rest%%:*}
    rate=${rest##*:}
    ctl command "setblock $tier_x 100 66 powah:thermo_generator_$tier" >/dev/null
    ctl wait 4
    line=$(info "$tier_x" 100 66)
    echo "  $tier: $line"
    case "$line" in
        *": 0/$cap FE"*) ;;
        *) fail "thermo_generator_$tier did not read 0/$cap FE: $line" ;;
    esac
    case "$line" in
        *", $rate FE/t a side"*) ;;
        *) fail "thermo_generator_$tier did not read $rate FE/t a side: $line" ;;
    esac
    tier_x=$((tier_x + 2))
done

echo "== slice 23: the plate and every carried thermo recipe craft in a real table =="
ctl command "setblock 5 100 70 minecraft:crafting_table" >/dev/null
ctl wait 4
CRAFT_ONLY=thermo SELFTEST=0 python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 5 100 70 \
    || fail "the thermo recipe check failed: each must craft its id and count and consume its ingredients"

echo "== slice 23: a filled thermo keeps its buffer and its tank on its item =="
ctl command "gamemode creative @s" >/dev/null
ctl command "setblock 20 99 60 minecraft:lava" >/dev/null
ctl command "setblock 20 100 60 powah:thermo_generator_starter" >/dev/null
ctl wait 6
click_north minecraft:water_bucket 20 100 60
ctl wait 40
keep_before=$(info 20 100 60)
echo "  before the break: $keep_before"
[ "$(energy_of "$keep_before")" -gt 0 ] ||
    fail "the keep leg's thermo made no FE: $keep_before"
[ "$(fluid_id "$keep_before")" = "minecraft:water" ] ||
    fail "the keep leg's tank does not hold water: $keep_before"
# The drop must not fall into the lava the thermo stood over (it burns there,
# measured): stone goes under it after the read, before the break.
ctl command "setblock 20 99 60 minecraft:stone" >/dev/null
ctl wait 4
ctl command "tp @s 20.5 100 56.5" >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
ctl look-at-block 20 100 60 >/dev/null || true
keep_broken=$(ctl break 20 100 60) || fail "cannot break the thermo at 20,100,60"
echo "$keep_broken" | jq -c '{scenario:"keep-energy-fluid", block, drops, picked_up}'
[ "$(jq -r '.block' <<<"$keep_broken")" = "minecraft:air" ] || fail "the thermo did not break"
ctl wait 10
for _ in 1 2 3 4; do
    [ "$(inv_count powah:thermo_generator_starter)" -ge 1 ] && break
    drop=$(ctl entities 32 item |
        jq -r '[.entities[] | select(.item.item == "powah:thermo_generator_starter") | .pos] | first // empty | @csv')
    [ -n "$drop" ] || break
    IFS=, read -r dx dy dz <<<"$drop"
    echo "  the drop lies at $drop"
    ctl tp "$dx" "$dy" "$dz" >/dev/null
    ctl wait 10
done
[ "$(inv_count powah:thermo_generator_starter)" -ge 1 ] ||
    fail "the broken thermo's item never reached the inventory: $(ctl inventory | jq -c .counts)"
slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "powah:thermo_generator_starter") | .slot] | .[0] // ""')
if [ -z "$slot" ]; then
    main=$(ctl inventory | jq -r '[.main[] | select(.item == "powah:thermo_generator_starter") | .slot] | .[0] // ""')
    [ -n "$main" ] ||
        fail "the thermo item is in neither hotbar nor main: $(ctl inventory | jq -c '{counts, hotbar, main}' | head -c 500)"
    for k in "$((main - 9))" "$main"; do
        ctl command "item replace entity @s hotbar.1 from entity @s inventory.$k" >/dev/null
        ctl wait 6
        slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "powah:thermo_generator_starter") | .slot] | .[0] // ""')
        [ -n "$slot" ] && break
    done
fi
[ -n "$slot" ] || fail "could not move the thermo item into the hotbar: $(ctl inventory | jq -c '{counts, hotbar}' | head -c 400)"
for _ in 1 2 3; do
    ctl select $((slot + 1)) >/dev/null
    ctl wait 6
    [ "$(ctl inventory | jq -r '.held.item // ""')" = "powah:thermo_generator_starter" ] && break
done
[ "$(ctl inventory | jq -r '.held.item // ""')" = "powah:thermo_generator_starter" ] ||
    fail "the thermo item is not in hand: $(ctl inventory | jq -c '{counts, hotbar, held}' | head -c 500)"
held=$(ctl command "data get entity @s SelectedItem")
echo "  SelectedItem: $held"
case "$held" in
    *block_entity_data*) ;;
    *) fail "the dropped thermo item carries no block entity data: $held" ;;
esac
case "$held" in
    *"${fluid_amount "$keep_before"}"*) ;;
    *) fail "the dropped thermo item does not carry its tank amount: $held" ;;
esac
ctl command "gamemode creative @s" >/dev/null
ctl tp 20.5 100 62.5 >/dev/null
ctl wait 6
ctl place 20 100 60 --item powah:thermo_generator_starter >/dev/null 2>&1 || true
ctl wait 8
placed=$(info 20 100 60)
echo "  placed again: $placed"
[ "$(energy_of "$placed")" -gt 0 ] ||
    fail "the placed thermo lost its buffer: $placed"
[ "$(fluid_id "$placed")" = "minecraft:water" ] ||
    fail "the placed thermo lost its tank: $placed"

echo "PASS: a water bucket filled the starter thermo over lava (exactly 20 FE/t and 1 mB per 40 ticks on the replies' clocks, generating 20), the stone-below differential read generating 0 and gained nothing, a lava bucket was refused, all seven tiers read their exact capacity and transfer, the plate and all seven thermo recipes crafted, and a filled thermo kept its buffer and tank on its item"
