#!/usr/bin/env bash
# Probe 4: which health-read selector forms work at this pin?
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe4.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe4-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe4 --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "difficulty easy" >/dev/null
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
ctl command "fill 38 100 54 66 106 68 minecraft:air" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null; ctl wait 6
ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
echo "  V1 plain nearest: $(ctl command "data get entity @e[type=minecraft:blaze,sort=nearest,limit=1,distance=..20] Health")"
echo "  V2 anchored:      $(ctl command "execute positioned 44.5 100 60.5 run data get entity @e[type=minecraft:blaze,distance=..3] Health")"
echo "  V3 anchored+lim:  $(ctl command "execute positioned 44.5 100 60.5 run data get entity @e[type=minecraft:blaze,sort=nearest,limit=1,distance=..3] Health")"
echo "  V4 execute at:    $(ctl command "execute at @e[type=minecraft:blaze,sort=nearest,limit=1] run data get entity @s Health")"
echo "  V5 anchored if:   $(ctl command "execute positioned 44.5 100 60.5 if entity @e[type=minecraft:blaze,distance=..3]")"
ctl command "kill @e[type=minecraft:blaze]" >/dev/null; ctl wait 4
echo "== cow baseline in cleared arena =="
ctl command "summon minecraft:cow 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
for i in 1 2 3 4 5 6; do
    echo "  cow$i plain: $(ctl command "data get entity @e[type=minecraft:cow,sort=nearest,limit=1,distance=..20] Health" | jq -r '[.chat[]?] | join(" ")') | pos: $(ctl entities 16 minecraft:cow | jq -c '[.entities[] | select(.pos[1] > 99)]')"
    ctl wait 10
done
echo "PROBE4 DONE"
