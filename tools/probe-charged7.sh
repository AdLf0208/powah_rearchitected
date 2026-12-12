#!/usr/bin/env bash
# Probe 7: wall leg only — pig health/pos after a wide-wall charged throw.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe7.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe7-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe7 --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "difficulty easy" >/dev/null
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
ctl command "fill 38 100 54 66 120 68 minecraft:air" >/dev/null
ctl command "fill 60 100 56 60 104 66 minecraft:stone" >/dev/null
echo "  summon pig -> $(ctl command "summon minecraft:pig 61.5 100 60.5 {NoAI:1b}")"
ctl wait 8
echo "  pig entities: $(ctl entities 32 minecraft:pig | jq -c '[.entities[] | select(.pos[0] > 59)]')"
ctl give powah:charged_snowball 4 >/dev/null; ctl wait 4
ctl command "tp @s 56.5 100 60.5" >/dev/null; ctl wait 6
ctl select powah:charged_snowball >/dev/null; ctl wait 4
echo "  look-at-block: $(ctl look-at-block 60 101 60)"
ctl use-item >/dev/null
for i in $(seq 1 16); do
    echo "  W$i pigs: $(ctl entities 32 minecraft:pig | jq -c '[.entities[] | select(.pos[0] > 59) | {id, health, pos}]') piglins: $(ctl entities 32 minecraft:zombified_piglin | jq -c '[.entities[] | select(.pos[0] > 59) | {id, health, pos}]') fire60: $(ctl block 60 100 60 | jq -r .block) fire61: $(ctl block 61 100 60 | jq -r .block)"
    ctl wait 4
done
echo "  game log tail: $(ctl logs --lines 40 | tail -c 3000)"
echo "PROBE7 DONE"
