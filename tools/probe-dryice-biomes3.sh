#!/usr/bin/env bash
# Probe 3 (slice 39, 0.2.38 game, seed 20261214): identify the exact biome
# at the red-leg found block (-716,2,-1588) over the full vanilla list.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?}
SOCK=${SOCK:-$E2E_TMP/powah-dryiceprobe3.sock}
SEED=20261214
SCRATCH=$(mktemp -d "$E2E_TMP/powah-dryiceprobe3-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
ALL_BIOMES="badlands bamboo_jungle basalt_deltas beach birch_forest cherry_grove cold_ocean crimson_forest dappled_forest dark_forest deep_cold_ocean deep_dark deep_frozen_ocean deep_lukewarm_ocean deep_ocean desert dripstone_caves end_barrens end_highlands end_midlands eroded_badlands flower_forest forest frozen_ocean frozen_peaks frozen_river grove ice_spikes jagged_peaks jungle lukewarm_ocean lush_caves mangrove_swamp meadow mushroom_fields nether_wastes ocean old_growth_birch_forest old_growth_pine_taiga old_growth_spruce_taiga pale_garden plains river savanna savanna_plateau small_end_islands snowy_beach snowy_plains snowy_slopes snowy_taiga soul_sand_valley sparse_jungle stony_peaks stony_shore sulfur_caves sunflower_plains swamp taiga the_end the_void warm_ocean warped_forest windswept_forest windswept_gravelly_hills windswept_hills windswept_savanna wooded_badlands"
identify() { # X Y Z
    local b r
    for b in $ALL_BIOMES; do
        r=$(ctl command "execute if biome $1 $2 $3 minecraft:$b" 2>/dev/null | jq -r '.chat[0] // empty')
        case "$r" in *"Test passed"*) echo "$b"; return ;; esac
    done
    echo "UNKNOWN"
}
cd "$SCRATCH"
ctl launch --game "$GAME" --world PowahDryIceProbe3E2E --seed $SEED --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
ctl command "tp @s -716.5 90 -1588.5" >/dev/null
ctl command "forceload add -720 -1600 -705 -1585" >/dev/null
ctl wait 60
echo "  block(-716,2,-1588) = $(ctl block -716 2 -1588 | jq -c '{block,loaded}')"
echo "  biome(-716,2,-1588) = $(identify -716 2 -1588)"
echo "  biome(-716,70,-1588) = $(identify -716 70 -1588)"
echo "  biome(-712,30,-1592) chunk centre = $(identify -712 30 -1592)"
echo "  biome(-744,30,-1576) grid none = $(identify -744 30 -1576)"
echo "PROBE3-DONE"
