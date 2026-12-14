#!/usr/bin/env bash
# Bounded in-game leg for slice 38 (the blocked(c:ingots/uranium) energizing
# row recheck: the jar's uraninite_from_uranium row - one c:ingots/uranium
# ingot at 30,000 FE -> one powah:uraninite).
# The headline assertions, stated before playing:
#
#   * two-package co-install (the main leg): ONE launcher game carrying this
#     package and the sibling Mekanism package compiled together
#     (tools/build-two-mod.sh; a native .hmod as --dev-mod loads neither
#     content nor code at this pin - selection.rs:46 admits dev packages
#     only when !is_native(), measured in the slice-38 probe leg). The
#     mekanism sha256 is logged below and drift-checked against the bundle
#     record; a wrong ingot (plain iron) in the orb matches
#     no recipe (parsed info line, input unconsumed); one
#     mekanism:ingot_uranium then matches the 30,000 FE row (parsed info
#     line: recipe powah:uraninite x1 at 0/30000 FE), and with the nitro rod
#     set to 200,000 FE the orb produces exactly one powah:uraninite, the
#     ingot is consumed, and the rod falls by exactly 30,000 FE (parsed);
#   * SELFTEST=uranium-energizing inverts the output expectation -> EXIT:1;
#   * sole-package control (SOLE=1): powah alone - giving
#     mekanism:ingot_uranium is refused (parsed count stays 0), an iron
#     ingot in the orb matches no recipe, a charged rod fills nothing, and
#     the game stays alive (parsed readbacks);
#   * unmodded control (LAUNCH_GAME=$CONTROL_GAME): powah:energizing_orb is
#     an unknown block (parsed refusal) and this leg fails there.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   eval "$(tools/build-two-mod.sh env)"   # GAME_BOTH=pows+mik game, GAME=powah-only
#   GAME_BOTH=<two-mod game> GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-uraniumenergizing.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-uraniumenergizing.sh   # negative leg
#   SOLE=1 ... tools/e2e-uraniumenergizing.sh                       # powah-only leg (launches $GAME)
#   SELFTEST=uranium-energizing ... tools/e2e-uraniumenergizing.sh  # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
SOLE=${SOLE:-0}
GAME_BOTH=${GAME_BOTH:-}
# The main leg launches the two-package game; the sole-package leg launches
# the powah-only game; an explicit LAUNCH_GAME wins (the control leg).
if [ -z "${LAUNCH_GAME:-}" ]; then
    if [ "$SOLE" = 1 ]; then LAUNCH_GAME=$GAME; else LAUNCH_GAME=${GAME_BOTH:-$GAME}; fi
fi
IS_CONTROL=0
if [ -n "${CONTROL_GAME:-}" ] && [ "$LAUNCH_GAME" = "$CONTROL_GAME" ]; then IS_CONTROL=1; fi
SOCK=${SOCK:-$E2E_TMP/powah-uraniumenergizing.sock}
WORLD=PowahUraniumEnergizingE2E
SEED=20261214
PORT=$(cd "$(dirname "$0")/.." && pwd)
# The sibling package (read-only; never modified by this leg). Its sha is
# logged on every leg so the co-install proof names the exact bytes.
MEK_HMOD=${MEK_HMOD:-$PORT/../mekanism/mekanism.hmod}
ORB_X=48; ORB_Y=100; ORB_Z=60

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
[ -f "$MEK_HMOD" ] || { echo "missing mekanism package: $MEK_HMOD" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-uranium-home.XXXXXX")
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

cd "$SCRATCH"
MEK_SHA=$(sha256sum "$MEK_HMOD" | cut -d' ' -f1)
MEK_SIZE=$(stat -c%s "$MEK_HMOD")
echo "  mekanism package (read-only sibling): $MEK_HMOD $MEK_SIZE B sha256 $MEK_SHA"
if [ "$SOLE" != 1 ] && [ "$IS_CONTROL" = 0 ]; then
    BUNDLE_DIR=${BUNDLE_DIR:-$HOME/.cache/horizon-e2e/scratch/powah-two-mod-bundle}
    RECORDED=$(cat "$BUNDLE_DIR/MEK-SHA256.txt" 2>/dev/null || echo none)
    echo "  bundle-recorded mekanism sha256: $RECORDED (bundle $BUNDLE_DIR)"
    [ "$RECORDED" = "$MEK_SHA" ] || fail "the sibling mekanism package moved since the two-mod bundle was built (recorded $RECORDED, now $MEK_SHA) - rebuild with tools/build-two-mod.sh rebuild"
fi
LAUNCH_ARGS=(--game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED
    --creative --offscreen --wait --resources "$RES")
if [ "$SOLE" = 1 ]; then
    echo "  sole-package leg: powah-only game, no mekanism"
else
    echo "  co-install leg: two-package game (powah + mekanism compiled together)"
fi
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch "${LAUNCH_ARGS[@]}" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: the orb block must be unknown without this package.
probe=$(ctl command "setblock $ORB_X $ORB_Y $ORB_Z powah:energizing_orb")
echo "  setblock powah:energizing_orb probe -> $probe"
if [ "$IS_CONTROL" = 1 ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:energizing_orb (parsed reply above)" ;;
        *) fail "the control game knew powah:energizing_orb, so the orb did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:energizing_orb is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock $ORB_X $ORB_Y $ORB_Z minecraft:air" >/dev/null
ctl wait 4

echo "== slice 38: arena, orb and nitro rod =="
ctl command "fill 40 99 54 50 99 66 minecraft:stone" >/dev/null
ctl command "fill 40 100 54 50 102 66 minecraft:air" >/dev/null
ctl command "setblock $ORB_X $ORB_Y $ORB_Z powah:energizing_orb" >/dev/null
ctl command "setblock $ORB_X $((ORB_Y + 1)) $ORB_Z powah:energizing_rod_nitro" >/dev/null
ctl wait 10
ctl command "tp @s 44.5 105 60.5" >/dev/null
ctl wait 6

if [ "$SOLE" = 1 ]; then
    echo "== slice 38 sole-package: the mekanism ingot does not exist here =="
    give_reply=$(ctl give mekanism:ingot_uranium 1 2>&1 || true)
    echo "  ctl give mekanism:ingot_uranium 1 -> $give_reply"
    ctl wait 6
    have=$(inv_count mekanism:ingot_uranium)
    echo "  parsed inventory count of mekanism:ingot_uranium = $have"
    [ "$have" = 0 ] || fail "powah-only world holds a mekanism ingot it should refuse: $give_reply"
    echo "== slice 38 sole-package: iron in the orb matches nothing, a charged rod fills nothing =="
    ctl command "item replace block $ORB_X $ORB_Y $ORB_Z container.1 with minecraft:iron_ingot 1" >/dev/null
    ctl wait 10
    orb_line=$(info $ORB_X $ORB_Y $ORB_Z)
    echo "  orb: $orb_line"
    case "$orb_line" in
        *"(no recipe"*) ;;
        *) fail "the sole-package orb matched a recipe it must not: $orb_line" ;;
    esac
    say "powah set 200000 $ORB_X $((ORB_Y + 1)) $ORB_Z"
    ctl wait 20
    in_slot=$(orb_slot $ORB_X $ORB_Y $ORB_Z 1)
    echo "  orb input slot after the charged rod ticked: $in_slot"
    [ "$(jq -r '.item // "none"' <<<"$in_slot")" = "minecraft:iron_ingot" ] \
        || fail "the sole-package orb consumed the iron ingot: $in_slot"
    rod_line=$(info $ORB_X $((ORB_Y + 1)) $ORB_Z)
    echo "  rod after: $rod_line"
    [ "$(energy_of "$rod_line")" = 200000 ] \
        || fail "the rod gave FE to a recipe-less orb in the sole-package world: $rod_line"
    block_now=$(ctl block $ORB_X $ORB_Y $ORB_Z | jq -r '.block // empty')
    echo "  game alive, orb readback: $block_now"
    [ "$block_now" = "powah:energizing_orb" ] || fail "the orb did not read back alive: '$block_now'"
    echo "PASS: powah-only sole package - mekanism:ingot_uranium refused (parsed count 0, give reply '$give_reply'), the orb matches no recipe for iron, a 200000 FE rod fills nothing, and the orb reads back alive"
    exit 0
fi

echo "== slice 38: the sibling ingot exists and gives =="
ctl command "clear @s" >/dev/null
give_reply=$(ctl give mekanism:ingot_uranium 1 2>&1 || true)
echo "  ctl give mekanism:ingot_uranium 1 -> $give_reply"
ctl wait 6
have=$(inv_count mekanism:ingot_uranium)
echo "  parsed inventory count of mekanism:ingot_uranium = $have"
[ "$have" = 1 ] || fail "mekanism:ingot_uranium did not land x1 in the co-install: $give_reply"

echo "== slice 38: wrong-ingot control - plain iron energizes nothing =="
ctl command "item replace block $ORB_X $ORB_Y $ORB_Z container.1 with minecraft:iron_ingot 1" >/dev/null
ctl wait 10
orb_line=$(info $ORB_X $ORB_Y $ORB_Z)
echo "  orb with iron: $orb_line"
case "$orb_line" in
    *"(no recipe"*) ;;
    *) fail "the orb matched a recipe for a plain iron ingot: $orb_line" ;;
esac
in_slot=$(orb_slot $ORB_X $ORB_Y $ORB_Z 1)
out_slot=$(orb_slot $ORB_X $ORB_Y $ORB_Z 0)
echo "  iron input slot: $in_slot ; output slot: $out_slot"
[ "$(jq -r '.item // "none"' <<<"$in_slot")" = "minecraft:iron_ingot" ] \
    || fail "the wrong-ingot control consumed the iron: $in_slot"
case "$out_slot" in
    null) ;;
    *) fail "the wrong-ingot control produced output: $out_slot" ;;
esac

echo "== slice 38: one mekanism uranium ingot at exactly 30,000 FE =="
ctl command "item replace block $ORB_X $ORB_Y $ORB_Z container.1 with mekanism:ingot_uranium 1" >/dev/null
ctl wait 10
in_slot=$(orb_slot $ORB_X $ORB_Y $ORB_Z 1)
echo "  uranium input slot before energizing: $in_slot"
[ "$(jq -r '.item // "none"' <<<"$in_slot")" = "mekanism:ingot_uranium" ] \
    || fail "the uranium ingot did not take the orb input slot: $in_slot"
orb_line=$(info $ORB_X $ORB_Y $ORB_Z)
echo "  orb: $orb_line"
case "$orb_line" in
    *"0/30000 FE (recipe powah:uraninite x1, inputs 1"*) ;;
    *) fail "the orb did not match the 30,000 FE uraninite tag row for mekanism:ingot_uranium: $orb_line" ;;
esac
say "powah set 200000 $ORB_X $((ORB_Y + 1)) $ORB_Z"
ctl wait 10
out=""
for _ in $(seq 1 30); do
    out=$(orb_slot $ORB_X $ORB_Y $ORB_Z 0)
    case "$out" in *'"item":"powah:uraninite"'*) break ;; esac
    ctl wait 10
done
echo "  orb output slot: $out"
in_slot=$(orb_slot $ORB_X $ORB_Y $ORB_Z 1)
echo "  orb input slot after: $in_slot"
rod_line=$(info $ORB_X $((ORB_Y + 1)) $ORB_Z)
echo "  rod after: $rod_line"
out_count=$(jq -r '.count // 0' <<<"$out")
out_item=$(jq -r '.item // "none"' <<<"$out")
rod_energy=$(energy_of "$rod_line")
echo "  parsed: output item=$out_item count=$out_count rod=$rod_energy (want powah:uraninite x1, rod 170000)"

if [ "$SELFTEST" = "uranium-energizing" ]; then
    # Inverted expectation: the output must be anything but exactly 1 - it is
    # exactly 1, so the flipped assertion fails as it must.
    [ "$out_count" = 1 ] || fail "SELFTEST flipped but one mekanism:ingot_uranium made $out_count powah:uraninite, not 1, so the flipped expectation did not fail as it must"
    fail "SELFTEST flipped: one mekanism:ingot_uranium energized into exactly 1 powah:uraninite at exactly 30000 FE, as it should"
fi
[ "$out_item" = "powah:uraninite" ] || fail "the orb output is not powah:uraninite: $out"
[ "$out_count" = 1 ] || fail "the orb output is not exactly 1 uraninite: $out"
case "$in_slot" in
    null) ;;
    *) fail "the uranium ingot was not consumed: $in_slot" ;;
esac
[ "$rod_energy" = 170000 ] \
    || fail "the nitro rod did not fall by exactly the row's 30,000 FE (200000 -> $rod_energy): $rod_line"

echo "PASS: two-package co-install (mekanism sha256 $MEK_SHA) - iron energizes nothing (parsed no-recipe line, input kept), one mekanism:ingot_uranium energizes into exactly 1 powah:uraninite at exactly 30000 FE (parsed 0/30000 recipe line, output x1, ingot consumed, rod 200000 -> 170000)"
