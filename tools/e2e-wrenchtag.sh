#!/usr/bin/env bash
# Bounded in-game leg for slice 40 (the c:tools/wrench compat tag).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed ctl block read
#     after the setblock probe) and this leg fails there;
#   * hold powah:wrench in the main hand: `execute if items entity @s
#     weapon.mainhand #c:tools/wrench` parses exactly Test passed. Count: 1;
#   * a plain stick in the same hand fails the same test, parsed exactly
#     Test failed (the differential);
#   * SELFTEST=wrench-tag inverts the wrench answer -> EXIT:1.
# Pin surface (gate.log): items.rs condition_items counts stack_matches over
# the slot; execute.rs run_conditional_terminal answers pass_count for a
# numeric `if items` pass and the plain fail translation otherwise.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-wrenchtag.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-wrenchtag.sh   # negative leg
#   SELFTEST=wrench-tag ... tools/e2e-wrenchtag.sh          # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-wrenchtag.sock}
WORLD=PowahWrenchTagE2E
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-wrenchtag-home.XXXXXX")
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

echo "== slice 40: the modded game knows powah ids (the control refuses them) =="
ctl command "setblock 6 100 60 powah:energy_cell_starter" >/dev/null
ctl wait 6
block=$(ctl block 6 100 60 | jq -r '.block // empty')
echo "  block(6,100,60) = $block"
case "$block" in
    powah:energy_cell_starter) ;;
    *) fail "expected powah:energy_cell_starter at 6,100,60, got '$block'" ;;
esac

echo "== slice 40: hold powah:wrench, execute if items #c:tools/wrench =="
ctl give powah:wrench 1 >/dev/null
ctl wait 3
ctl select powah:wrench >/dev/null
ctl wait 2
held=$(ctl inventory | jq -r '.counts["powah:wrench"] // 0')
echo "  wrench in inventory: $held"
[ "$held" -ge 1 ] || fail "the wrench was not given into the hotbar: inventory counts $held"

wrench_reply=$(ctl command "execute if items entity @s weapon.mainhand #c:tools/wrench")
echo "  execute if items (wrench held) -> $wrench_reply"
wrench_chat=$(jq -r '.chat[0] // empty' <<<"$wrench_reply")
if [ "$SELFTEST" = wrench-tag ]; then
    [ "$wrench_chat" = "Test passed. Count: 1" ] ||
        fail "SELFTEST flipped: the wrench did not answer Test passed. Count: 1 (got '$wrench_chat'), as it should"
    fail "SELFTEST flipped: holding powah:wrench answered '$wrench_chat' in #c:tools/wrench, as it should"
fi
[ "$wrench_chat" = "Test passed. Count: 1" ] ||
    fail "holding powah:wrench did not answer 'Test passed. Count: 1' in #c:tools/wrench (got '$wrench_chat'): $wrench_reply"

echo "== slice 40: a plain stick in the same hand fails the same test =="
ctl give minecraft:stick 1 >/dev/null
ctl wait 3
ctl select minecraft:stick >/dev/null
ctl wait 2
held_stick=$(ctl inventory | jq -r '.counts["minecraft:stick"] // 0')
echo "  stick in inventory: $held_stick"
[ "$held_stick" -ge 1 ] || fail "the stick was not given into the hotbar: inventory counts $held_stick"

stick_reply=$(ctl command "execute if items entity @s weapon.mainhand #c:tools/wrench")
echo "  execute if items (stick held) -> $stick_reply"
stick_chat=$(jq -r '.chat[0] // empty' <<<"$stick_reply")
[ "$stick_chat" = "Test failed" ] ||
    fail "a plain stick in the main hand did not answer exactly 'Test failed' (got '$stick_chat'): $stick_reply"

echo "PASS: holding powah:wrench answered 'Test passed. Count: 1' for execute if items entity @s weapon.mainhand #c:tools/wrench (parsed), and a plain stick in the same hand answered exactly 'Test failed' (parsed differential)"
