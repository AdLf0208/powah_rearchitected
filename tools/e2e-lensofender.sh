#!/usr/bin/env bash
# Bounded in-game leg for slice 32 (the Lens of Ender).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses the solar panel id (parsed reply)
#     right after launch and this leg fails there;
#   * a starter solar panel under a stone roof at noon holds its buffer
#     (parsed /powah info: "sky covered, day true", FE unchanged), while an
#     unroofed panel in the same rig rises at exactly the starter's
#     20 FE/t against the readout's own t= clock (the slice-10 method);
#   * a Lens of Ender used on the roofed panel (survival, north face)
#     fits it: the readout gains "lens fitted" with the sky still covered,
#     exactly one of two held lenses is spent (parsed inventory), and a
#     second use spends nothing more;
#   * the fitted roofed panel then generates at exactly 20 FE/t (parsed
#     FE delta against the t= delta);
#   * breaking the fitted panel in survival with an iron pickaxe drops
#     the panel x1 and the lens x1 (parsed drops), while the unfitted
#     open panel drops its panel x1 and no lens (differential);
#   * SELFTEST=lens-of-ender inverts the under-roof generation -> EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-lensofender.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-lensofender.sh   # negative leg
#   SELFTEST=lens-of-ender ... tools/e2e-lensofender.sh      # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-lensofender.sock}
WORLD=PowahLensE2E
SEED=20261211
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-lensofender-home.XXXXXX")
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

# Helpers carried from tools/e2e.sh (say/info/set_energy and the readout parsers):
# a chat round trip can take ~100 ticks, so info() re-asks until the reply's t=
# field is newer than the one read before the command was sent.
say() { ctl chat "/$1" >/dev/null; }
inv_count() { ctl inventory | jq -r --arg id "$1" '.counts[$id] // 0'; }
time_of() { sed -nE 's/.* t=([0-9]+)\)$/\1/p' <<<"$1"; }
energy_of() { sed -nE 's/.* at [-0-9]+,[-0-9]+,[-0-9]+: ([0-9]+)\/[0-9]+ FE.*/\1/p' <<<"$1"; }

info() { # info X Y Z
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
        before_t=$(time_of "$before")
    done
    echo "NO-INFO $(jq -c '{chat,action_bar}' <<<"$out")"
}

set_energy() { # X Y Z AMOUNT: /powah set retried until the readout reads it back
    local want=$4 line
    say "powah set $want $1 $2 $3"
    for _ in $(seq 1 10); do
        line=$(info "$1" "$2" "$3")
        if [ "$(energy_of "$line")" = "$want" ]; then
            echo "  set($1,$2,$3) = $line"
            return
        fi
        say "powah set $want $1 $2 $3"
    done
    fail "could not set $1,$2,$3 to $want FE: $line"
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: a solar panel id must be unknown without the package, and
# known (placeable, then cleared) with it. Runs before every other section
# so the control leg states this refusal first.
probe=$(ctl command "setblock 44 100 62 powah:solar_panel_starter")
echo "  setblock powah:solar_panel_starter probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:solar_panel_starter (parsed reply above)" ;;
        *) fail "the control game knew powah:solar_panel_starter, so the block did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:solar_panel_starter is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 62 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 32: a roofed panel generates nothing; an open one does (the differential) =="
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 100 56 50 103 70 minecraft:air" >/dev/null
ctl wait 4
ctl command "setblock 44 100 62 powah:solar_panel_starter" >/dev/null
ctl command "setblock 48 100 62 powah:solar_panel_starter" >/dev/null
# The roof over the first panel: the sky is read at the block above it (44,101,62).
ctl command "setblock 44 101 62 minecraft:stone" >/dev/null
ctl command "fill 48 101 62 48 250 62 minecraft:air" >/dev/null
ctl command "time set noon" >/dev/null
ctl wait 40
block_a=$(ctl block 44 100 62 | jq -r '.name // .block // empty')
block_b=$(ctl block 48 100 62 | jq -r '.name // .block // empty')
echo "  block(44,100,62) = $block_a; block(48,100,62) = $block_b"
[ "$block_a" = "powah:solar_panel_starter" ] && [ "$block_b" = "powah:solar_panel_starter" ] ||
    fail "both rig panels must read back powah:solar_panel_starter, got '$block_a' / '$block_b'"

# Roofed panel: set 5000 FE (it settles only if it generates nothing) and hold.
set_energy 44 100 62 5000
covered_first=$(info 44 100 62)
echo "  covered: $covered_first"
case "$covered_first" in
    *"sky covered, day true"*) ;;
    *) fail "a roofed noon panel must read 'sky covered, day true', got '$covered_first'" ;;
esac
case "$covered_first" in
    *"lens fitted"*) fail "an unfitted panel must not read 'lens fitted': $covered_first" ;;
    *) ;;
esac
ctl wait 40
covered_second=$(info 44 100 62)
echo "  covered: $covered_second"
[ "$(energy_of "$covered_first")" = 5000 ] && [ "$(energy_of "$covered_second")" = 5000 ] ||
    fail "the roofed panel generated FE before any lens: $(energy_of "$covered_first") then $(energy_of "$covered_second") of 5000"

# Open control panel, same rig: set once (it generates at once, so no equality
# poll), then two readouts against the game's own clock at 20 FE/t.
say "powah set 5000 48 100 62"
ctl wait 10
open_first=$(info 48 100 62)
open_second=$(info 48 100 62)
echo "  open: $open_first"
echo "  open: $open_second"
case "$open_first" in
    *"sky open, day true"*) ;;
    *) fail "the unroofed noon panel must read 'sky open, day true', got '$open_first'" ;;
esac
ot1=$(time_of "$open_first"); ot2=$(time_of "$open_second")
ob1=$(energy_of "$open_first"); ob2=$(energy_of "$open_second")
odt=$((ot2 - ot1)); odb=$((ob2 - ob1))
echo "  open control: dt=$odt ticks, +$odb FE"
[ "$odt" -ge 2 ] && [ "$odb" -gt 0 ] && [ $((odb % 20)) = 0 ] ||
    fail "the open control generated $odb FE over $odt ticks, not whole 20 FE ticks"
osteps=$((odb / 20))
[ "$osteps" -ge $((odt - 1)) ] && [ "$osteps" -le $((odt + 1)) ] ||
    fail "the open control generated $odb FE over $odt ticks; at 20 FE a tick that is not one tick a tick"

echo "== slice 32: a lens fits into the roofed panel and is spent exactly once =="
# `LensOfEnderItem.onItemUseFirst`: server-side, fitted only into a solar panel
# with no lens yet, shrinking one unless creative — a survival leg (the pearl
# leg's shape). Stand north of the panel so the ray hits its north face.
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "tp @s 44.5 100 58.5" >/dev/null
ctl wait 4
ctl command "item replace entity @s hotbar.0 with powah:lens_of_ender 2" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
held=$(inv_count powah:lens_of_ender)
echo "  held lenses before install: $held"
[ "$held" = 2 ] || fail "the leg must hold exactly 2 lenses before the install click, got $held"
# The panel's shape is a 1/16 slab (`SolarBlock`'s box(0,0,0,16,1,16)), so a
# face-aimed interact refuses it ("no face ... is visible": probe-lens-aim*.log);
# aiming the crosshair at the slab's north-face point first reaches it.
echo "  look-at slab face point: $(ctl look-at 44.5 100.03 62)"
echo "  interact: $(ctl interact 44 100 62)"
ctl wait 10
fitted=$(info 44 100 62)
echo "  fitted: $fitted"
case "$fitted" in
    *"sky covered, day true"*) ;;
    *) fail "the panel is still roofed after the install, got '$fitted'" ;;
esac
case "$fitted" in
    *"lens fitted"*) ;;
    *) fail "a lens used on a roofed panel must read 'lens fitted', got '$fitted'" ;;
esac
left=$(inv_count powah:lens_of_ender)
echo "  held lenses after install: $left"
[ "$left" = 1 ] ||
    fail "installing the lens must spend exactly one of the two held, $left left"
# A second use on the fitted panel spends nothing (upstream falls through).
echo "  look-at slab face point: $(ctl look-at 44.5 100.03 62)"
echo "  interact again: $(ctl interact 44 100 62)"
ctl wait 10
left2=$(inv_count powah:lens_of_ender)
echo "  held lenses after the second use: $left2"
[ "$left2" = 1 ] ||
    fail "a second lens use on a fitted panel must spend nothing, $left2 left"

echo "== slice 32: the fitted roofed panel generates without the sky =="
say "powah set 5000 44 100 62"
ctl wait 10
lens_first=$(info 44 100 62)
lens_second=$(info 44 100 62)
echo "  lensed: $lens_first"
echo "  lensed: $lens_second"
case "$lens_first" in
    *"sky covered, day true"*"lens fitted"*) ;;
    *) fail "the generating panel must read 'sky covered, day true' with 'lens fitted', got '$lens_first'" ;;
esac
lt1=$(time_of "$lens_first"); lt2=$(time_of "$lens_second")
lb1=$(energy_of "$lens_first"); lb2=$(energy_of "$lens_second")
ldt=$((lt2 - lt1)); ldb=$((lb2 - lb1))
echo "  lensed roofed panel: dt=$ldt ticks, +$ldb FE (open control did +$odb over $odt)"
if [ "$SELFTEST" = lens-of-ender ]; then
    echo "  SELFTEST: expecting the lensed roofed panel to have generated nothing (this must fail)"
    [ "$ldb" = 0 ] ||
        fail "SELFTEST flipped: the lensed roofed panel generated $ldb FE over $ldt ticks, as it should"
fi
[ "$ldt" -ge 2 ] || fail "the two readouts were $ldt ticks apart, too close to measure a rate"
[ "$ldb" -gt 0 ] || fail "the lensed roofed panel generated nothing over $ldt ticks: $lens_second"
[ $((ldb % 20)) = 0 ] ||
    fail "the lensed roofed panel generated $ldb FE over $ldt ticks, not a whole number of 20 FE ticks"
lsteps=$((ldb / 20))
[ "$lsteps" -ge $((ldt - 1)) ] && [ "$lsteps" -le $((ldt + 1)) ] ||
    fail "the lensed roofed panel generated $ldb FE over $ldt ticks; at 20 FE a tick that is not one tick a tick (expected $((ldt * 20)) +- 20)"

echo "== slice 32: breaking the fitted panel drops the lens back out =="
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
ctl command "fill 44 100 59 44 102 61 minecraft:air" >/dev/null
ctl command "tp @s 44.5 100 59.5" >/dev/null
ctl wait 6
echo "  look-at slab face point: $(ctl look-at 44.5 100.03 62)"
broken=$(ctl break 44 100 62 2>&1) || true
echo "  break: $broken"
echo "$broken" | jq -c '{scenario:"lens-removal", drops}'
[ "$(jq -r '.block' <<<"$broken")" = "minecraft:air" ] ||
    fail "the fitted panel at 44,100,62 did not break: $broken"
panel_drop=$(jq -r '.drops["powah:solar_panel_starter"] // 0' <<<"$broken")
lens_drop=$(jq -r '.drops["powah:lens_of_ender"] // 0' <<<"$broken")
echo "  drops: panel x$panel_drop, lens x$lens_drop"
[ "$panel_drop" = 1 ] ||
    fail "breaking the fitted panel dropped $panel_drop panel items, want itself x1: $broken"
[ "$lens_drop" = 1 ] ||
    fail "breaking a fitted panel must drop the lens back out x1, got x$lens_drop: $broken"

# The differential: the unfitted open panel drops no lens.
ctl command "fill 48 100 59 48 102 61 minecraft:air" >/dev/null
ctl command "tp @s 48.5 100 59.5" >/dev/null
ctl wait 6
echo "  look-at slab face point: $(ctl look-at 48.5 100.03 62)"
broken_open=$(ctl break 48 100 62 2>&1) || true
echo "  break open: $broken_open"
[ "$(jq -r '.block' <<<"$broken_open")" = "minecraft:air" ] ||
    fail "the unfitted panel at 48,100,62 did not break: $broken_open"
open_panel_drop=$(jq -r '.drops["powah:solar_panel_starter"] // 0' <<<"$broken_open")
open_lens_drop=$(jq -r '.drops["powah:lens_of_ender"] // 0' <<<"$broken_open")
echo "  drops (unfitted): panel x$open_panel_drop, lens x$open_lens_drop"
[ "$open_panel_drop" = 1 ] ||
    fail "breaking the unfitted panel dropped $open_panel_drop panel items, want x1: $broken_open"
[ "$open_lens_drop" = 0 ] ||
    fail "an unfitted panel must drop no lens, got x$open_lens_drop: $broken_open"

echo "PASS: a roofed starter panel at noon held 5000 FE while an unroofed panel in the same rig rose at 20 FE/t; fitting a Lens of Ender (one of two held spent, a second use free) made the roofed panel read 'lens fitted' under a covered sky and generate at exactly 20 FE/t; breaking it dropped the panel and the lens x1 each, and the unfitted panel dropped no lens"
