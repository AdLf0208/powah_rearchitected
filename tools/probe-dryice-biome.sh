#!/usr/bin/env bash
# Probe (slice 29 debugging): why did the icy-biome hunt find nothing?
# Tries, in order: /locate biome for three icy biomes; /execute if biome at
# the spawn probe point for every hunt biome (raw replies echoed); then a tp
# to a far grid point, a long wait, and the same predicate again.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}; LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
RES=${RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-06-11cd443/.local/horizon-client/26.3}
E2E_TMP=${E2E_TMP:?}
SOCK=${SOCK:-$E2E_TMP/powah-dryice-probe.sock}
SCRATCH=$(mktemp -d "$E2E_TMP/powah-dryice-probe-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"; rm -f "$SOCK"
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { rc=$?; timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH" 2>/dev/null || true; echo "EXIT:$rc"; }
trap cleanup EXIT
cd "$SCRATCH"
ctl launch --game "$LAUNCH_GAME" --world PowahDryIceProbe --seed 20261211 --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120; ctl wait 40
echo "state: $(ctl state | jq -c .player.position)"
for b in minecraft:snowy_plains minecraft:frozen_peaks minecraft:ice_spikes minecraft:snowy_taiga minecraft:plains; do
    echo "locate biome $b -> $(ctl command "locate biome $b")"
done
for b in minecraft:snowy_plains minecraft:frozen_peaks minecraft:ice_spikes minecraft:snowy_beach minecraft:snowy_slopes minecraft:snowy_taiga minecraft:frozen_river minecraft:plains; do
    echo "execute if biome 8 100 8 $b -> $(ctl command "execute if biome 8 100 8 $b")"
done
ctl command "tp @s 520.5 100 520.5" >/dev/null
ctl wait 60
echo "after tp+wait60:"
for b in minecraft:snowy_plains minecraft:plains minecraft:frozen_peaks; do
    echo "execute if biome 520 100 520 $b -> $(ctl command "execute if biome 520 100 520 $b")"
done
echo "PROBE_DONE"
