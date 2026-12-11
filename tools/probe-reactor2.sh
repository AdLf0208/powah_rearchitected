#!/usr/bin/env bash
# Temporary probe 2 (slice 25): why does the core tick stop after tick 1?
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}; LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?}
SOCK=${SOCK:-$E2E_TMP/powah-probe2.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe2-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe2E2E --seed 20261105 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "fill -6 100 56 10 104 70 minecraft:air" >/dev/null
ctl command "fill -6 99 56 10 99 70 minecraft:stone" >/dev/null
ctl command "setblock 0 100 60 powah:reactor_starter" >/dev/null
for i in 1 2 3 4 5 6; do
    ctl wait 20
    echo "--- after $((i*20)) ticks"
    echo "state: $(ctl block 0 100 60 | jq -rc .state)"
    echo "part(-1,100,59): $(ctl block -1 100 59 | jq -r '.block // empty')"
    echo "part(1,103,61): $(ctl block 1 103 61 | jq -r '.block // empty')"
    say "powah info 0 100 60"; ctl wait 6
    ctl messages 5 | jq -r '.chat[]' | grep -E "Reactor at" | tail -1
done
echo "=== logs (powah/panic/error lines)"
ctl logs --lines 300 | grep -iE "powah|panic|error|exception" | grep -v "Vertex shader" | tail -40
echo "PROBE2_DONE"
