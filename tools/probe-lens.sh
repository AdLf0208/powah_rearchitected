#!/usr/bin/env bash
# Probe (slice 32 respawn): which aim reaches the slab solar panel's face?
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}; RES=${RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}; SOCK=${SOCK:-$E2E_TMP/powah-probe-lens.sock}; WORLD=PowahLensProbe; SEED=20261211
SCRATCH=$(mktemp -d "$E2E_TMP/powah-probe-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$GAME" --world "$WORLD" --seed $SEED --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 100 56 50 103 70 minecraft:air" >/dev/null
ctl command "setblock 44 100 62 powah:solar_panel_starter" >/dev/null
ctl command "setblock 44 101 62 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl wait 10
info() { ctl chat "/powah info 44 100 62" >/dev/null; for _ in 1 2 3 4 5 6; do ctl wait 4 >/dev/null; ctl messages 20 | jq -r '.chat[]' | grep " at 44,100,62:" | head -1; done | tail -1; }
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with powah:lens_of_ender 8" >/dev/null
ctl select 1 >/dev/null; ctl wait 4
echo "state: $(ctl state | jq -c '{position:.player.position,yaw,pitch,selected:.player.selected}')"

try() { # label tpz face
  echo "-- $1 tpz=$2 face=$3"
  ctl command "tp @s 44.5 100 $2" >/dev/null; ctl wait 4
  echo "  state: $(ctl state | jq -c '{position:.player.position,yaw,pitch}')"
  echo "  look-at-block $3: $(ctl look-at-block 44 100 62 $3)"
  ctl wait 2
  echo "  interact $3: $(ctl interact 44 100 62 $3)"
  ctl wait 6
  echo "  info: $(info)"
  echo "  lenses held: $(ctl inventory | jq -r '.counts["powah:lens_of_ender"] // 0')"
}
try A 58.5 north
try B 58.5 up
try C 60.5 north
try D 60.5 up

# E: pit north of the panel so the eye is near slab height.
ctl command "fill 44 99 57 44 99 61 minecraft:air" >/dev/null
ctl command "fill 44 98 57 44 98 61 minecraft:stone" >/dev/null
ctl command "fill 44 99 62 44 99 62 minecraft:air" >/dev/null
ctl wait 4
echo "-- E pit tp y99 z58.5 north"
ctl command "tp @s 44.5 99 58.5" >/dev/null; ctl wait 6
echo "  state: $(ctl state | jq -c '{position:.player.position}')"
echo "  look-at-block north: $(ctl look-at-block 44 100 62 north)"
echo "  interact north: $(ctl interact 44 100 62 north)"
ctl wait 6; echo "  info: $(info)"; echo "  lenses held: $(ctl inventory | jq -r '.counts["powah:lens_of_ender"] // 0')"

# F: level tp, aim at the exact slab-face point, interact with no face.
echo "-- F look-at point + interact (no face)"
ctl command "tp @s 44.5 100 58.5" >/dev/null; ctl wait 4
echo "  look-at point: $(ctl look-at 44.5 100.03 62)"
echo "  interact: $(ctl interact 44 100 62)"
ctl wait 6; echo "  info: $(info)"; echo "  lenses held: $(ctl inventory | jq -r '.counts["powah:lens_of_ender"] // 0')"

# G: pitch from the pit via look-at point, interact no face.
echo "-- G pit + look-at point + interact (no face)"
ctl command "tp @s 44.5 99 58.5" >/dev/null; ctl wait 6
echo "  look-at point: $(ctl look-at 44.5 100.03 62)"
echo "  interact: $(ctl interact 44 100 62)"
ctl wait 6; echo "  info: $(info)"; echo "  lenses held: $(ctl inventory | jq -r '.counts["powah:lens_of_ender"] // 0')"
echo "PROBE-DONE"
