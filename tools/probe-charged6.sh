#!/usr/bin/env bash
# Probe 6: which item does (replace hotbar.0 vanilla + select 1) actually throw?
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe6.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe6-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
hp() { ctl command "execute positioned 44.5 100 60.5 run data get entity @e[type=minecraft:blaze,sort=nearest,limit=1,distance=..3] Health" | jq -r '[.chat[]?] | join(" ")'; }
inv() { ctl inventory | jq -c '{selected, counts}'; }
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe6 --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "difficulty easy" >/dev/null
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
ctl command "fill 38 100 54 66 120 68 minecraft:air" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null; ctl wait 6
ctl give powah:charged_snowball 16 >/dev/null; ctl wait 4
echo "  after give: $(inv)"

echo "== A: replace hotbar.0 vanilla + select 1 (the final-script setup), survival =="
ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
ctl command "item replace entity @s hotbar.0 with minecraft:snowball 1" >/dev/null
ctl select 1 >/dev/null; ctl wait 4
echo "  held resolution: $(inv) blaze before: $(hp)"
ctl command "gamemode survival @s" >/dev/null; ctl wait 4
ctl look-at-entity "$bid" >/dev/null || true
ctl use-item >/dev/null
for i in 1 2 3 4 5 6; do echo "  A sample$i: $(hp) inv $(inv)"; ctl wait 2; done
echo "  game log tail: $(ctl logs --lines 30 | head -c 2000)"

echo "== B: select charged by name, survival, fresh blaze =="
ctl command "kill @e[type=minecraft:blaze]" >/dev/null; ctl wait 4
ctl command "fill 43 100 59 46 102 62 minecraft:air" >/dev/null
ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
ctl select powah:charged_snowball >/dev/null; ctl wait 4
echo "  held resolution: $(inv) blaze before: $(hp)"
ctl look-at-entity "$bid" >/dev/null || true
ctl use-item >/dev/null
for i in 1 2 3 4 5 6; do echo "  B sample$i: $(hp) inv $(inv)"; ctl wait 2; done
echo "PROBE6 DONE"
