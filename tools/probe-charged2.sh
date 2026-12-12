#!/usr/bin/env bash
# Probe 2 for slice 30: is the summoned mob suffocating in natural terrain?
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe2.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe2-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
hp() { ctl command "data get entity @e[type=$1,sort=nearest,limit=1,distance=..20] Health" | jq -r '[.chat[]?] | join(" ")'; }
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe2 --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "difficulty easy" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null; ctl wait 6
echo "  block(44,100,60) before fill: $(ctl block 44 100 60)"
echo "  block(44,101,60) before fill: $(ctl block 44 101 60)"
echo "  block(40,100,60) before fill: $(ctl block 40 100 60)"
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
echo "== summon blaze in the natural terrain (uncleared) =="
ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
for i in 1 2 3 4 5; do echo "  natural$i: $(hp minecraft:blaze)"; ctl wait 10; done
ctl command "kill @e[type=minecraft:blaze]" >/dev/null
echo "== clear y100..106, summon again =="
ctl command "fill 38 100 54 66 106 68 minecraft:air" >/dev/null; ctl wait 4
echo "  block(44,100,60) after clear: $(ctl block 44 100 60)"
ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
for i in 1 2 3 4 5 6; do echo "  cleared$i: $(hp minecraft:blaze)"; ctl wait 10; done
echo "== charged throw at the cleared blaze =="
ctl give powah:charged_snowball 2 >/dev/null; ctl wait 4
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
echo "  blaze id $bid, before: $(hp minecraft:blaze)"
ctl select powah:charged_snowball >/dev/null; ctl wait 4
ctl look-at-entity "$bid" >/dev/null || true
ctl use-item >/dev/null
for i in $(seq 1 16); do
    bolt=$(ctl command "execute if entity @e[type=minecraft:lightning_bolt,distance=..12]")
    echo "  T$i: $(hp minecraft:blaze) | bolt: $(jq -r '[.chat[]?] | join(" ")' <<<"$bolt")"
    ctl wait 2
done
echo "PROBE2 DONE"
