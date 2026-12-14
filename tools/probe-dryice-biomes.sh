#!/usr/bin/env bash
# Probe (slice 39): on the 0.2.38 launcher game, seed 20261214 —
# (a) what biome does /execute if biome report at the red-leg find-block
#     position (-716,2,-1588) and at its surface, and
# (b) does natural dry ice generate in minecraft:plains (in NEITHER the
#     8-biome slice-29 tag nor the 20-biome jar union) over a 5x5 scan?
# Answers whether the pin's biome modifier discriminates by tag at all.
set -uo pipefail
CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
SOCK=${SOCK:-$E2E_TMP/powah-dryiceprobe.sock}
SEED=20261214
SCRATCH=$(mktemp -d "$E2E_TMP/powah-dryiceprobe-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
count_dry() {
    local bx=$1 bz=$2 total=0 cx cz x0 z0 reply n band
    for cx in -2 -1 0 1 2; do for cz in -2 -1 0 1 2; do
        x0=$((bx - 32 + cx * 16)); z0=$((bz - 32 + cz * 16))
        for band in "-64 0" "1 64"; do set -- $band
            reply=$(ctl command "fill $x0 $1 $z0 $((x0 + 15)) $2 $((z0 + 15)) minecraft:air replace powah:dry_ice" 2>/dev/null || true)
            n=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p')
            total=$((total + ${n:-0}))
        done
    done; done
    echo "$total"
}
cd "$SCRATCH"
ctl launch --game "$GAME" --world PowahDryIceProbeE2E --seed $SEED --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
echo "== biome at the red-leg found block (-716,2,-1588), y=2 and surface =="
for y in 2 70; do
  for b in grove snowy_slopes jagged_peaks frozen_peaks snowy_taiga ice_spikes; do
    r=$(ctl command "execute if biome -716 $y -1588 minecraft:$b" 2>/dev/null || true)
    echo "  biome@$y $b -> $r"
  done
done
echo "ctl block(-716,2,-1588) = $(ctl block -716 2 -1588)"
echo "== plains hunt + 5x5 scan (in neither tag) =="
reply=$(ctl command "locate biome minecraft:plains" 2>/dev/null || true)
echo "  locate biome minecraft:plains -> $reply"
coords=$(jq -r '.chat[0] // empty' <<<"$reply" | sed -n 's/.*at \[\([-0-9]*\), \([0-9]*\), \([0-9-]*\)\].*/\1 \2 \3/p')
set -- $coords; lx=$1 ly=$2 lz=$3
ctl command "tp @s $((lx + 8)).5 $((ly + 5)) $((lz + 8)).5" >/dev/null; ctl wait 40
echo "  verify plains at $((lx+8)),$((ly+5)),$((lz+8)) -> $(ctl command "execute if biome $((lx + 8)) $((ly + 5)) $((lz + 8)) minecraft:plains")"
BX=$((lx - lx % 16)); BZ=$((lz - lz % 16))
ctl command "forceload add $((BX - 32)) $((BZ - 32)) $((BX + 47)) $((BZ + 47))" >/dev/null
for cx in -2 -1 0 1 2; do for cz in -2 -1 0 1 2; do
    ctl command "tp @s $((BX + cx * 16 + 8)).5 30 $((BZ + cz * 16 + 8)).5" >/dev/null; ctl wait 15
done; done
ctl wait 60
echo "  find-block powah:dry_ice 96 -> $(ctl find-block powah:dry_ice 96 2>/dev/null | head -c 400)"
echo "  plains scan count: $(count_dry "$BX" "$BZ")"
echo "PROBE-DONE"
