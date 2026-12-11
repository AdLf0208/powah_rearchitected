#!/usr/bin/env bash
# Temporary probe (slice 25): is powah:reactor_starter a known item/block in
# the delivered game, and does the starter recipe's result appear?
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}; LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?}
SOCK=${SOCK:-$E2E_TMP/powah-probe.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbeE2E --seed 20261105 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "fill -6 99 56 26 99 70 minecraft:stone" >/dev/null
echo "give reactor_starter: $(ctl give powah:reactor_starter 2)"
ctl wait 4
echo "inventory reactor count: $(ctl inventory | jq -c .counts)"
echo "setblock reactor_starter:"
ctl command "setblock 0 100 60 powah:reactor_starter"
ctl wait 6
echo "block(0,100,60): $(ctl block 0 100 60)"
echo "logs:"
ctl logs --lines 60
echo "PROBE_DONE"
