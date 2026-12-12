#!/usr/bin/env bash
# Probe for slice 30: why does a summoned NoAI blaze lose health on its own?
# Phases: A blaze alone, B cow alone, C vanilla snowball at a fresh blaze,
# D charged snowball at a fresh blaze (dense samples + fire ticks + struck).
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
nbt_of() { # nbt_of TYPE PATH
    local reply text
    reply=$(ctl command "data get entity @e[type=$1,sort=nearest,limit=1,distance=..20] $2")
    text=$(jq -r 'try ([.chat[]?] | join(" ")) catch ""' <<<"$reply" 2>/dev/null)
    echo "${text:-$reply}"
}
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "fill 40 99 56 64 99 66 minecraft:stone" >/dev/null
ctl command "difficulty easy" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null; ctl wait 6

echo "== A: blaze alone, no throw =="
ctl command "kill @e[type=minecraft:blaze]" >/dev/null
echo "  summon -> $(ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
echo "  blaze id $bid pos $(ctl entities 32 minecraft:blaze | jq -c '.entities[0]')"
for i in $(seq 1 10); do
    echo "  A$i: $(nbt_of minecraft:blaze Health) | fire: $(nbt_of minecraft:blaze FireTicks)"
    ctl wait 10
done

echo "== B: cow alone, no throw =="
ctl command "kill @e[type=minecraft:blaze]" >/dev/null
echo "  summon -> $(ctl command "summon minecraft:cow 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
for i in $(seq 1 6); do
    echo "  B$i: $(nbt_of minecraft:cow Health) | fire: $(nbt_of minecraft:cow FireTicks)"
    ctl wait 10
done
ctl command "kill @e[type=minecraft:cow,distance=..32]" >/dev/null

echo "== C: vanilla snowball at a fresh blaze =="
echo "  summon -> $(ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
ctl command "item replace entity @s hotbar.0 with minecraft:snowball 1" >/dev/null; ctl wait 4
ctl look-at-entity "$bid" >/dev/null || true
ctl use-item >/dev/null
for i in $(seq 1 12); do
    echo "  C$i: $(nbt_of minecraft:blaze Health) | fire: $(nbt_of minecraft:blaze FireTicks) | struck $(ctl state | jq -r '.lightning.struck')"
    ctl wait 4
done
ctl command "kill @e[type=minecraft:blaze]" >/dev/null; ctl wait 4

echo "== D: charged snowball at a fresh blaze =="
ctl give powah:charged_snowball 4 >/dev/null; ctl wait 4
echo "  summon -> $(ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
echo "  D0 before: $(nbt_of minecraft:blaze Health) | fire: $(nbt_of minecraft:blaze FireTicks)"
ctl select powah:charged_snowball >/dev/null; ctl wait 4
ctl look-at-entity "$bid" >/dev/null || true
echo "  state before: $(ctl state | jq -c '.lightning')"
ctl use-item >/dev/null
for i in $(seq 1 20); do
    echo "  D$i: $(nbt_of minecraft:blaze Health) | fire: $(nbt_of minecraft:blaze FireTicks) | lightning $(ctl state | jq -c '.lightning')"
    ctl wait 2
done
echo "PROBE DONE"
