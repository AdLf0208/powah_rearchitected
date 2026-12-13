#!/usr/bin/env bash
# Diagnostic probe for slice 35: does the bound look switch anywhere?
# held-immediate / held-reselect (slot away+back, long wait) / GUI inventory icon.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
SOCK=$E2E_TMP/powah-probe35.sock
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe35-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$GAME" --world PowahProbe35 --seed 20261213 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "fill 40 99 54 50 99 66 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl command "tp @s 44.5 100 60.5" >/dev/null
ctl look-at 44 100 40 >/dev/null || true
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with powah:binding_card_dim 1" >/dev/null
ctl select 1 >/dev/null; ctl wait 20
ctl screenshot "$E2E_TMP/probe35-unbound.png" >/dev/null; echo "shot unbound"
ctl use-item >/dev/null; ctl wait 20
ctl screenshot "$E2E_TMP/probe35-bound-immediate.png" >/dev/null; echo "shot bound-immediate"
ctl select 2 >/dev/null; ctl wait 40
ctl select 1 >/dev/null; ctl wait 100
ctl screenshot "$E2E_TMP/probe35-bound-reselect.png" >/dev/null; echo "shot bound-reselect"
ctl open-inventory >/dev/null; ctl wait 40
ctl screenshot "$E2E_TMP/probe35-bound-gui.png" >/dev/null; echo "shot bound-gui"
ctl inventory | head -c 600; echo
echo "PROBE_DONE"
