#!/usr/bin/env bash
# Probe 2 (slice 39, on the 0.2.38 game, seed 20261214): why did the grove
# scan generate dry ice with the 8-biome tag? Load the found chunk, query
# biomes at the found block and at 5x5 chunk centres around the grove
# locate point; then the same chunk-centre grid for taiga.
set -uo pipefail
CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
SOCK=${SOCK:-$E2E_TMP/powah-dryiceprobe2.sock}
SEED=20261214
SCRATCH=$(mktemp -d "$E2E_TMP/powah-dryiceprobe2-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
biome_at() { # X Y Z — prints chat reply
    ctl command "execute if biome $1 $2 $3 minecraft:$4" 2>/dev/null | jq -r '.chat[0] // empty'
}
which_biome() { # X Y Z, candidates...
    local x=$1 y=$2 z=$3 b r
    shift 3
    for b in "$@"; do
        r=$(biome_at "$x" "$y" "$z" "$b")
        case "$r" in *"Test passed"*) echo "$b"; return ;; esac
    done
    echo "none-of-listed"
}
cd "$SCRATCH"
ctl launch --game "$GAME" --world PowahDryIceProbe2E2E --seed $SEED --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
echo "== found block chunk loaded: biome at (-716,2,-1588) =="
ctl command "tp @s -716.5 90 -1588.5" >/dev/null
ctl command "forceload add -720 -1600 -705 -1585" >/dev/null
ctl wait 60
echo "  ctl block(-716,2,-1588) = $(ctl block -716 2 -1588 | jq -c '{block,loaded}')"
echo "  biome there (y=2): $(which_biome -716 2 -1588 grove snowy_slopes jagged_peaks frozen_peaks snowy_taiga ice_spikes taiga)"
echo "  biome there (y=70): $(which_biome -716 70 -1588 grove snowy_slopes jagged_peaks frozen_peaks snowy_taiga ice_spikes taiga)"
echo "== 5x5 chunk-centre grid around grove locate chunk (-720,-1600), y=30 =="
for cx in -2 -1 0 1 2; do for cz in -2 -1 0 1 2; do
    x=$((-720 + cx * 16 + 8)); z=$((-1600 + cz * 16 + 8))
    ctl command "tp @s $x.5 30 $z.5" >/dev/null; ctl wait 6
    echo "  chunk centre ($x,30,$z): $(which_biome $x 30 $z grove snowy_slopes jagged_peaks frozen_peaks snowy_taiga ice_spikes taiga forest plains meadow)"
done; done
echo "== taiga: locate + chunk-centre grid =="
reply=$(ctl command "locate biome minecraft:taiga" 2>/dev/null || true)
echo "  locate biome minecraft:taiga -> $reply"
coords=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*at \[\([-0-9]*\), \([0-9]*\), \([0-9-]*\)\].*/\1 \2 \3/p')
set -- $coords; lx=$1 ly=$2 lz=$3
BX=$((lx - lx % 16)); BZ=$((lz - lz % 16))
echo "  taiga chunk origin $BX,$BZ; grid:"
for cx in -2 -1 0 1 2; do for cz in -2 -1 0 1 2; do
    x=$((BX + cx * 16 + 8)); z=$((BZ + cz * 16 + 8))
    ctl command "tp @s $x.5 30 $z.5" >/dev/null; ctl wait 6
    echo "  chunk centre ($x,30,$z): $(which_biome $x 30 $z taiga snowy_taiga grove forest plains old_growth_pine_taiga)"
done; done
echo "PROBE2-DONE"
