#!/usr/bin/env bash
# Bounded in-game leg for slice 41 (the remaining jar c: compatibility tags).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed ctl block read
#     after the setblock probe) and this leg fails there;
#   * hold powah:crystal_nitro in the main hand: `execute if items entity @s
#     weapon.mainhand #c:gems` parses exactly Test passed. Count: 1;
#   * a plain stick in the same hand fails the same test, parsed exactly
#     Test failed (the differential);
#   * place minecraft:ice: `execute if block <pos> #c:ices` answers exactly
#     Test passed through the parent tag (parsed chat[0]);
#   * SELFTEST=c-tags inverts the gems answer -> EXIT:1.
# Pin surface (gate.log): items.rs condition_items counts stack_matches over
# the slot; execute.rs run_conditional_terminal answers pass_count for a
# numeric `if items` pass and the plain fail translation otherwise;
# functions/pack_tag_tests.rs proves a pack's own item/block tags match
# if items/if block at the pin.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-ctags.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-ctags.sh   # negative leg
#   SELFTEST=c-tags ... tools/e2e-ctags.sh             # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-ctags.sock}
WORLD=PowahCTagsE2E
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-ctags-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; ctl logs --lines 40 >&2 || true; exit 1; }
cleanup() {
    rc=$?
    timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
}
trap cleanup EXIT

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed 20261105 \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

echo "== slice 41: the modded game knows powah ids (the control refuses them) =="
ctl command "setblock 6 100 60 powah:energy_cell_starter" >/dev/null
ctl wait 6
block=$(ctl block 6 100 60 | jq -r '.block // empty')
echo "  block(6,100,60) = $block"
case "$block" in
    powah:energy_cell_starter) ;;
    *) fail "expected powah:energy_cell_starter at 6,100,60, got '$block'" ;;
esac

echo "== slice 41: hold powah:crystal_nitro, execute if items #c:gems =="
ctl give powah:crystal_nitro 1 >/dev/null
ctl wait 3
ctl select powah:crystal_nitro >/dev/null
ctl wait 2
held=$(ctl inventory | jq -r '.counts["powah:crystal_nitro"] // 0')
echo "  crystal_nitro in inventory: $held"
[ "$held" -ge 1 ] || fail "the crystal was not given into the hotbar: inventory counts $held"

gems_reply=$(ctl command "execute if items entity @s weapon.mainhand #c:gems")
echo "  execute if items (crystal_nitro held) -> $gems_reply"
gems_chat=$(jq -r '.chat[0] // empty' <<<"$gems_reply")
if [ "$SELFTEST" = c-tags ]; then
    [ "$gems_chat" = "Test passed. Count: 1" ] ||
        fail "SELFTEST flipped: the crystal did not answer Test passed. Count: 1 (got '$gems_chat'), as it should"
    fail "SELFTEST flipped: holding powah:crystal_nitro answered '$gems_chat' in #c:gems, as it should"
fi
[ "$gems_chat" = "Test passed. Count: 1" ] ||
    fail "holding powah:crystal_nitro did not answer 'Test passed. Count: 1' in #c:gems (got '$gems_chat'): $gems_reply"

echo "== slice 41: a plain stick in the same hand fails the same test =="
ctl give minecraft:stick 1 >/dev/null
ctl wait 3
ctl select minecraft:stick >/dev/null
ctl wait 2
held_stick=$(ctl inventory | jq -r '.counts["minecraft:stick"] // 0')
echo "  stick in inventory: $held_stick"
[ "$held_stick" -ge 1 ] || fail "the stick was not given into the hotbar: inventory counts $held_stick"

stick_reply=$(ctl command "execute if items entity @s weapon.mainhand #c:gems")
echo "  execute if items (stick held) -> $stick_reply"
stick_chat=$(jq -r '.chat[0] // empty' <<<"$stick_reply")
[ "$stick_chat" = "Test failed" ] ||
    fail "a plain stick in the main hand did not answer exactly 'Test failed' (got '$stick_chat'): $stick_reply"

echo "== slice 41: place minecraft:ice, execute if block #c:ices (parent tag) =="
ctl command "setblock 8 100 60 minecraft:ice" >/dev/null
ctl wait 6
ice_block=$(ctl block 8 100 60 | jq -r '.block // empty')
echo "  block(8,100,60) = $ice_block"
[ "$ice_block" = "minecraft:ice" ] ||
    fail "minecraft:ice did not read back at 8,100,60 (got '$ice_block')"
ice_reply=$(ctl command "execute if block 8 100 60 #c:ices")
echo "  execute if block (minecraft:ice) #c:ices -> $ice_reply"
ice_chat=$(jq -r '.chat[0] // empty' <<<"$ice_reply")
[ "$ice_chat" = "Test passed" ] ||
    fail "minecraft:ice did not answer exactly 'Test passed' for #c:ices (got '$ice_chat'): $ice_reply"

echo "PASS: holding powah:crystal_nitro answered 'Test passed. Count: 1' for execute if items entity @s weapon.mainhand #c:gems (parsed), a plain stick in the same hand answered exactly 'Test failed' (parsed differential), and minecraft:ice placed answered exactly 'Test passed' for execute if block #c:ices through the parent tag (parsed)"
