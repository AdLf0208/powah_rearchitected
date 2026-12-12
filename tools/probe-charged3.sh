#!/usr/bin/env bash
# Probe 3: survival throw count + cleared-arena charged/blaze/cow trajectories.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe3.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe3-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
hp() { ctl command "data get entity @e[type=$1,sort=nearest,limit=1,distance=..20] Health" | jq -r '[.chat[]?] | join(" ")'; }
inv_count() { ctl inventory | jq -r --arg id "$1" '.counts[$id] // 0'; }
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe3 --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "difficulty easy" >/dev/null
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
ctl command "fill 38 100 54 66 106 68 minecraft:air" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null; ctl wait 6

echo "== survival: one use-item, how many snowballs spent? =="
ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
echo "  blaze before: $(hp minecraft:blaze)"
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
ctl give powah:charged_snowball 4 >/dev/null; ctl wait 4
ctl command "gamemode survival @s" >/dev/null; ctl wait 4
ctl select powah:charged_snowball >/dev/null; ctl wait 4
echo "  charged before use: $(inv_count powah:charged_snowball)"
ctl look-at-entity "$bid" >/dev/null || true
ctl use-item >/dev/null
for i in $(seq 1 14); do
    echo "  S$i: blaze $(hp minecraft:blaze) | charged left $(inv_count powah:charged_snowball)"
    ctl wait 4
done
ctl command "gamemode creative @s" >/dev/null

echo "== cow, cleared arena, creative charged throw =="
ctl command "kill @e[type=minecraft:blaze]" >/dev/null; ctl wait 4
ctl command "summon minecraft:cow 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
echo "  cow before: $(hp minecraft:cow)"
cid=$(ctl entities 32 minecraft:cow | jq -r '[.entities[] | select(.pos[1] > 99 and .pos[1] < 102)] | .[0].id // empty')
echo "  cow id $cid"
ctl select powah:charged_snowball >/dev/null; ctl wait 4
ctl look-at-entity "$cid" >/dev/null || true
ctl use-item >/dev/null
for i in $(seq 1 14); do
    echo "  W$i: cow $(hp minecraft:cow)"
    ctl wait 4
done
echo "PROBE3 DONE"
