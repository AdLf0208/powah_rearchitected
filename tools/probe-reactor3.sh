#!/usr/bin/env bash
# Temporary probe 3 (slice 25): obstructed-build demolish item readback.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}; LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?}
SOCK=${SOCK:-$E2E_TMP/powah-probe3.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe3-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe3E2E --seed 20261105 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "fill 10 100 54 24 104 70 minecraft:air" >/dev/null
ctl command "fill 10 99 54 24 99 70 minecraft:stone" >/dev/null
ctl command "tp @s 16.5 100 52.5" >/dev/null
ctl command "setblock 16 102 60 minecraft:stone" >/dev/null
ctl command "setblock 16 100 60 powah:reactor_starter" >/dev/null
for i in $(seq 1 40); do
    now=$(ctl block 16 100 60 | jq -r '.block // empty')
    [ "$now" != "powah:reactor_starter" ] && { echo "demolished after ~$((i*20)) ticks, core=$now"; break; }
    ctl wait 20
done
echo "core now: $(ctl block 16 100 60 | jq -rc '{block,state}')"
echo "stone spot: $(ctl block 16 102 60 | jq -rc '{block,state}')"
for w in 20 60 120; do
    ctl wait $w >/dev/null
    echo "--- entities item after +$w (raw near core)"
    ctl entities 40 item | jq -c '[.entities[]? | select(.item.id? or .item?)] | .[0:5]'
    ctl entities 40 item | jq -c '{n:(.entities|length), sample:(.entities[0:3] // [])}'
    echo "box sum (script shape): $(ctl entities 12 item | jq '[.entities[] | select(.pos[0] >= 14.5 and .pos[0] <= 17.5 and .pos[2] >= 58.5 and .pos[2] <= 61.5) | .item.count] | add // 0')"
done
echo "=== logs"
ctl logs --lines 200 | grep -iE "powah|panic|error|exception" | grep -v "Vertex shader" | tail -30
echo "PROBE3_DONE"
