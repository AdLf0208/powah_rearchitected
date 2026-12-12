#!/usr/bin/env bash
# Probe 5: vanilla-leg -3 mystery. Print held item before each throw.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-probe5.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe5-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$rc"; }
trap cleanup EXIT
hp() { ctl command "execute positioned 44.5 100 60.5 run data get entity @e[type=minecraft:blaze,sort=nearest,limit=1,distance=..3] Health" | jq -r '[.chat[]?] | join(" ")'; }
held() { ctl inventory | jq -c '{selected, hotbar: [.hotbar[] | select(.item != null)]}'; }
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahProbe5 --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "difficulty easy" >/dev/null
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
ctl command "fill 38 100 54 66 120 68 minecraft:air" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null; ctl wait 6
ctl give powah:charged_snowball 32 >/dev/null; ctl wait 4
echo "  inventory after give: $(held)"

leg() { # leg NAME HELDSETUP...
    local name=$1; shift
    ctl command "kill @e[type=minecraft:blaze]" >/dev/null
    ctl command "fill 43 100 59 46 102 62 minecraft:air" >/dev/null
    ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}" >/dev/null; ctl wait 8
    local bid=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
    echo "== $name: blaze $bid before $(hp)"
    "$@" >/dev/null 2>&1 || true
    ctl wait 2
    echo "  held before throw: $(held)"
    ctl look-at-entity "$bid" >/dev/null || true
    ctl use-item >/dev/null
    for i in 1 2 3 4 5 6; do echo "  $name sample$i: $(hp)"; ctl wait 2; done
}

setup_vanilla_select1() {
    ctl command "item replace entity @s hotbar.0 with minecraft:snowball 1" >/dev/null
    ctl select 1 >/dev/null
    ctl wait 4
}
setup_vanilla_byname() {
    ctl command "item replace entity @s hotbar.0 with minecraft:snowball 1" >/dev/null
    ctl select minecraft:snowball >/dev/null
    ctl wait 4
}
setup_charged_byname() {
    ctl select powah:charged_snowball >/dev/null
    ctl wait 4
}

leg "A vanilla-select1" setup_vanilla_select1
leg "B vanilla-byname" setup_vanilla_byname
leg "C charged-byname" setup_charged_byname
echo "PROBE5 DONE"
