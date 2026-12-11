#!/usr/bin/env bash
# Bounded in-game leg for slice 22 (the Magmator ladder). Same game, control and
# fail-capability discipline as tools/e2e-rotate.sh, but the asserted state is
# the magmator's lava tank and buffer:
#   * a lava bucket empties into the tank through the block's own use hook
#     (`FluidUtil.interactWithFluidHandler`, as upstream's `MagmatorBlock.useItemOn`),
#     the tank reads 900 mB after the first 100 mB drain and the machine then
#     makes exactly 20 FE/t (the starter generation) measured on the replies'
#     own clocks;
#   * a water bucket is refused by the tank's validator (only magmatic fuels
#     burn): a second magmator's tank stays empty and its buffer stays at 0 FE;
#   * an empty bucket drains the tank back out (the tank is a real
#     `Capabilities.Fluid.BLOCK` handler, inputs and outputs both tank 0);
#   * all seven tiers read back their exact capacity and per-side transfer;
#   * the seven carried recipes craft in a real table (`craft_check.py`);
#   * a filled magmator broken in survival drops an item carrying its buffer
#     and its tank (`keepEnergy`/`keepFluid`), and placing it restores both;
#   * SELFTEST=magmator inverts the made-FE half and must end EXIT:1;
#   * SELFTEST=1 is slice 1's still-live flip; LAUNCH_GAME=$CONTROL_GAME is the
#     unmodded control, which fails at the first powah block.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
# The delivered package bytes are not touched by this script.
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-magmator.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-magmator.sh     # negative leg
#   SELFTEST=magmator ... tools/e2e-magmator.sh             # must end FAIL + EXIT:1
#   SELFTEST=1 ...      tools/e2e-magmator.sh               # slice-1 flip, EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-magmator.sock}
WORLD=PowahMagmatorE2E
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-magmator-home.XXXXXX")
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
buffer_of() { sed -nE 's/.*buffer ([0-9]+),.*/\1/p' <<<"$1"; }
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

echo "== slice 22: a starter magmator and a lava bucket =="
ctl command "setblock 0 100 60 powah:magmator_starter" >/dev/null
ctl wait 6
# The whole-case control: an unmodded game knows none of the ids, so the block is air.
block=$(ctl block 0 100 60 | jq -r '.block // empty')
case "$block" in
    powah:magmator_starter) ;;
    *) fail "expected powah:magmator_starter at 0,100,60, got '$block'" ;;
esac

before=$(info 0 100 60)
echo "  before: $before"
[ "$(fluid_amount "$before")" = 0 ] || fail "a fresh magmator's tank is not empty: $before"
[ "$(energy_of "$before")" = 0 ] || fail "a fresh magmator holds FE: $before"

click_north minecraft:lava_bucket 0 100 60
# The first tick that sees lava drains 100 mB into the buffer (10,000 FE at
# the data map's 10,000-per-100 mB); the tank then holds 900 mB for 500 ticks.
filled=""
for _ in 1 2 3 4 5; do
    filled=$(info 0 100 60)
    [ "$(fluid_amount "$filled")" -lt 1000 ] && break
    ctl wait 10
done
echo "  after the lava bucket: $filled"
[ "$(fluid_id "$filled")" = "minecraft:lava" ] ||
    fail "the tank does not hold lava after the bucket: $filled"
[ "$(fluid_amount "$filled")" = 900 ] ||
    fail "the tank did not drain exactly its first 100 mB: $filled"
[ "$(buffer_of "$filled")" -gt 0 ] ||
    fail "the lava drain left no buffer to burn: $filled"
[ "$(inv_count minecraft:bucket)" -ge 1 ] ||
    fail "the emptied bucket did not come back to the hand: $(ctl inventory | jq -c .counts)"

echo "== slice 22: exactly the starter generation, on the replies' own clocks =="
ctl wait 40
rate1=$(info 0 100 60)
ctl wait 40
rate2=$(info 0 100 60)
echo "  rate1: $rate1"
echo "  rate2: $rate2"
e1=$(energy_of "$rate1"); e2=$(energy_of "$rate2")
t1=$(time_of "$rate1"); t2=$(time_of "$rate2")
echo "  energy $e1 -> $e2 over dt=$((t2 - t1)) (want $((20 * (t2 - t1))))"
if [ "$SELFTEST" = magmator ]; then
    [ "$e2" = 0 ] ||
        fail "SELFTEST flipped: the filled magmator made $e2 FE, as it should"
else
    [ $((e2 - e1)) -eq $((20 * (t2 - t1))) ] ||
        fail "the magmator did not make exactly 20 FE/t: $e1 -> $e2 over $((t2 - t1)) ticks"
fi

echo "== slice 22: a water bucket is not a magmatic fuel =="
ctl command "setblock 6 100 60 powah:magmator_starter" >/dev/null
ctl wait 6
click_north minecraft:water_bucket 6 100 60
ctl wait 40
water=$(info 6 100 60)
echo "  water magmator: $water"
[ "$(fluid_amount "$water")" = 0 ] ||
    fail "the water bucket filled the magmator's tank: $water"
[ "$(energy_of "$water")" = 0 ] ||
    fail "the water magmator made FE: $water"

echo "== slice 22: an empty bucket drains a whole bucket back out =="
# A bucket handler is all-or-nothing (the pin's GameBucket insert requires
# >= 1,000 mB, as NeoForge's BucketResourceHandler does), so the tank is
# first filled past one bucket: 900 + 1,000 = 1,900 mB, and one empty bucket
# then takes exactly 1,000 back out.
click_north minecraft:lava_bucket 0 100 60
rest1=$(info 0 100 60)
echo "  after the second bucket: $rest1"
[ "$(fluid_amount "$rest1")" = 1900 ] ||
    fail "the second bucket did not fill the tank to 1900 mB: $rest1"
click_north minecraft:bucket 0 100 60
drained=$(info 0 100 60)
echo "  after the empty bucket: $drained"
[ "$(fluid_amount "$drained")" = 900 ] ||
    fail "the empty bucket did not drain exactly one bucket: $drained"
[ "$(inv_count minecraft:lava_bucket)" -ge 1 ] ||
    fail "the drained lava did not come back as a lava bucket: $(ctl inventory | jq -c .counts)"

echo "== slice 22: every tier reads its own capacity and transfer =="
tier_x=0
for spec in starter:20000:80 basic:80000:320 hardened:200000:800 blazing:800000:3200 \
    niotic:2000000:8000 spirited:8000000:32000 nitro:40000000:160000; do
    tier=${spec%%:*}
    rest=${spec#*:}
    cap=${rest%%:*}
    rate=${rest##*:}
    ctl command "setblock $tier_x 100 66 powah:magmator_$tier" >/dev/null
    ctl wait 4
    line=$(info "$tier_x" 100 66)
    echo "  $tier: $line"
    case "$line" in
        *": 0/$cap FE"*) ;;
        *) fail "magmator_$tier did not read 0/$cap FE: $line" ;;
    esac
    case "$line" in
        *", $rate FE/t a side"*) ;;
        *) fail "magmator_$tier did not read $rate FE/t a side: $line" ;;
    esac
    tier_x=$((tier_x + 2))
done

echo "== slice 22: every carried magmator recipe crafts in a real table =="
ctl command "setblock 5 100 70 minecraft:crafting_table" >/dev/null
ctl wait 4
CRAFT_ONLY=magmator SELFTEST=0 python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 5 100 70 \
    || fail "the magmator recipe check failed: each must craft its id and count and consume its ingredients"

echo "== slice 22: a filled magmator keeps its buffer and its tank on its item =="
ctl command "gamemode creative @s" >/dev/null
ctl command "setblock 20 100 60 powah:magmator_starter" >/dev/null
ctl wait 6
click_north minecraft:lava_bucket 20 100 60
ctl wait 40
keep_before=$(info 20 100 60)
echo "  before the break: $keep_before"
[ "$(energy_of "$keep_before")" -gt 0 ] ||
    fail "the keep leg's magmator made no FE: $keep_before"
[ "$(fluid_amount "$keep_before")" = 900 ] ||
    fail "the keep leg's tank is not at 900 mB: $keep_before"
ctl command "tp @s 20.5 100 56.5" >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
ctl look-at-block 20 100 60 >/dev/null || true
keep_broken=$(ctl break 20 100 60) || fail "cannot break the magmator at 20,100,60"
echo "$keep_broken" | jq -c '{scenario:"keep-energy-fluid", block, drops, picked_up}'
[ "$(jq -r '.block' <<<"$keep_broken")" = "minecraft:air" ] || fail "the magmator did not break"
ctl wait 10
for _ in 1 2 3 4; do
    [ "$(inv_count powah:magmator_starter)" -ge 1 ] && break
    drop=$(ctl entities 32 item |
        jq -r '[.entities[] | select(.item.item == "powah:magmator_starter") | .pos] | first // empty | @csv')
    [ -n "$drop" ] || break
    IFS=, read -r dx dy dz <<<"$drop"
    echo "  the drop lies at $drop"
    ctl tp "$dx" "$dy" "$dz" >/dev/null
    ctl wait 10
done
[ "$(inv_count powah:magmator_starter)" -ge 1 ] ||
    fail "the broken magmator's item never reached the inventory: $(ctl inventory | jq -c .counts)"
# Move the dropped item into the hand (e2e.sh's pickup pattern): it may land
# in a main slot, and SelectedItem below must name it, not the pickaxe.
slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "powah:magmator_starter") | .slot] | .[0] // ""')
if [ -z "$slot" ]; then
    main=$(ctl inventory | jq -r '[.main[] | select(.item == "powah:magmator_starter") | .slot] | .[0] // ""')
    [ -n "$main" ] ||
        fail "the magmator item is in neither hotbar nor main: $(ctl inventory | jq -c '{counts, hotbar, main}' | head -c 500)"
    for k in "$((main - 9))" "$main"; do
        ctl command "item replace entity @s hotbar.1 from entity @s inventory.$k" >/dev/null
        ctl wait 6
        slot=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "powah:magmator_starter") | .slot] | .[0] // ""')
        [ -n "$slot" ] && break
    done
fi
[ -n "$slot" ] || fail "could not move the magmator item into the hotbar: $(ctl inventory | jq -c '{counts, hotbar}' | head -c 400)"
for _ in 1 2 3; do
    ctl select $((slot + 1)) >/dev/null
    ctl wait 6
    [ "$(ctl inventory | jq -r '.held.item // ""')" = "powah:magmator_starter" ] && break
done
[ "$(ctl inventory | jq -r '.held.item // ""')" = "powah:magmator_starter" ] ||
    fail "the magmator item is not in hand: $(ctl inventory | jq -c '{counts, hotbar, held}' | head -c 500)"
held=$(ctl command "data get entity @s SelectedItem")
echo "  SelectedItem: $held"
case "$held" in
    *block_entity_data*) ;;
    *) fail "the dropped magmator item carries no block entity data: $held" ;;
esac
case "$held" in
    *"${fluid_amount "$keep_before"}"*) ;;
    *) fail "the dropped magmator item does not carry its tank amount: $held" ;;
esac
ctl command "gamemode creative @s" >/dev/null
ctl tp 20.5 100 62.5 >/dev/null
ctl wait 6
ctl place 20 100 60 --item powah:magmator_starter >/dev/null 2>&1 || true
ctl wait 8
placed=$(info 20 100 60)
echo "  placed again: $placed"
[ "$(energy_of "$placed")" -gt 0 ] ||
    fail "the placed magmator lost its buffer: $placed"

echo "PASS: a lava bucket filled the starter magmator (900 mB after the first drain, buffer burning at exactly 20 FE/t), a water bucket was refused, an empty bucket drained the tank back out, all seven tiers read their exact capacity and transfer, all seven recipes crafted, and a filled magmator kept its buffer and tank on its item"
