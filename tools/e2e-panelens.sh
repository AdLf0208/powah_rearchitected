#!/usr/bin/env bash
# Bounded in-game leg for slice 33 (the photoelectric pane -> Lens of Ender).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed reply) right
#     after launch and this leg fails there;
#   * a photoelectric pane used on a summoned cow in survival keeps the
#     pane and the cow's life, and gives no lens (the differential);
#   * a photoelectric pane used on a summoned enderman in survival spends
#     exactly one of two held panes (parsed inventory), gives exactly one
#     Lens of Ender (parsed inventory), and that enderman is gone (by id);
#   * an endermite likewise: the last pane is spent, a second lens arrives,
#     and the endermite is gone;
#   * SELFTEST=pane-lens inverts the lens gain -> EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-panelens.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-panelens.sh   # negative leg
#   SELFTEST=pane-lens ... tools/e2e-panelens.sh          # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-panelens.sock}
WORLD=PowahPaneLensE2E
SEED=20261212
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-panelens-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { ctl logs --lines 40 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cleanup() {
    rc=$?
    timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
}
trap cleanup EXIT

inv_count() { ctl inventory | jq -r --arg id "$1" '.counts[$id] // 0'; }
entity_id() { ctl entities 32 "$1" | jq -r '.entities[0].id // empty'; }
entity_gone() { # TYPE ID: parsed 0 when that id no longer stands
    ctl entities 32 "$1" | jq -r --argjson id "$2" '[.entities[] | select(.id == $id)] | length'
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: a Powah id must be unknown without the package, and known
# (placeable, then cleared) with it. Runs before every other section so the
# control leg states this refusal first.
probe=$(ctl command "setblock 44 100 62 powah:solar_panel_starter")
echo "  setblock powah:solar_panel_starter probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:solar_panel_starter (parsed reply above)" ;;
        *) fail "the control game knew powah:solar_panel_starter, so the block did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:solar_panel_starter is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 62 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 33: arena (roofed, so a summoned enderman does not burn off) =="
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 110 56 50 110 70 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl wait 4

# Survival, as upstream's shrink is creative-exempt and this leg must spend.
ctl command "clear @s" >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl command "difficulty easy" >/dev/null
ctl command "tp @s 44.5 100 60.5" >/dev/null
ctl wait 4

echo "== slice 33: a pane on a cow keeps the pane, the cow and gives no lens (differential) =="
ctl command "summon minecraft:cow 44.5 100 62.5" >/dev/null
ctl wait 4
cow_id=$(entity_id minecraft:cow)
echo "  cow: $cow_id"
[ -n "$cow_id" ] || fail "cannot find the cow the pane-lens leg summons"
ctl command "item replace entity @s hotbar.0 with powah:photoelectric_pane 2" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
panes_before=$(inv_count powah:photoelectric_pane)
lenses_before=$(inv_count powah:lens_of_ender)
echo "  before the cow: panes $panes_before, lenses $lenses_before"
[ "$panes_before" = 2 ] || fail "the leg must hold exactly 2 panes before the cow use, got $panes_before"
[ "$lenses_before" = 0 ] || fail "the leg must hold no lens before the cow use, got $lenses_before"
ctl look-at-entity "$cow_id" >/dev/null || true
interact_reply=$(ctl interact-entity "$cow_id" 2>&1) ||
    fail "the pane could not be used on the cow $cow_id: $interact_reply"
echo "  interact cow: $interact_reply"
ctl wait 6
panes_after=$(inv_count powah:photoelectric_pane)
lenses_after=$(inv_count powah:lens_of_ender)
cow_left=$(entity_gone minecraft:cow "$cow_id")
echo "  after the cow: panes $panes_after, lenses $lenses_after, cow $cow_id standing x$cow_left"
[ "$panes_after" = 2 ] ||
    fail "a pane used on a cow must be kept, $panes_after of 2 left"
[ "$lenses_after" = 0 ] ||
    fail "a pane used on a cow must give no lens, got $lenses_after"
[ "$cow_left" = 1 ] ||
    fail "the cow the pane was used on must keep its life, entity $cow_id left x$cow_left"

echo "== slice 33: a pane on a summoned enderman gives one lens, spends one, enderman gone =="
# `PhotoelectricPaneItem.interactLivingEntity`: target class exactly EnderMan or
# Endermite, server-side, shrink one unless creative, give one lens, remove KILLED.
ctl command "kill @e[type=minecraft:cow]" >/dev/null
ctl command "summon minecraft:enderman 44.5 100 62.5" >/dev/null
ctl wait 4
enderman_id=$(entity_id minecraft:enderman)
echo "  enderman: $enderman_id"
[ -n "$enderman_id" ] || fail "cannot find the enderman the pane-lens leg summons"
ctl look-at-entity "$enderman_id" >/dev/null || true
interact_reply=$(ctl interact-entity "$enderman_id" 2>&1) ||
    fail "the pane could not be used on the enderman $enderman_id: $interact_reply"
echo "  interact enderman: $interact_reply"
ctl wait 6
panes_after=$(inv_count powah:photoelectric_pane)
lenses_after=$(inv_count powah:lens_of_ender)
enderman_left=$(entity_gone minecraft:enderman "$enderman_id")
echo "  after the enderman: panes $panes_after, lenses $lenses_after, enderman $enderman_id standing x$enderman_left"
if [ "$SELFTEST" = pane-lens ]; then
    echo "  SELFTEST: expecting no lens from the enderman (this must fail)"
    [ "$lenses_after" = 0 ] ||
        fail "SELFTEST flipped: the pane on the enderman gave $lenses_after lens(es), as it should"
fi
[ "$panes_after" = 1 ] ||
    fail "using a pane on an enderman must spend exactly one of the two held, $panes_after left"
[ "$lenses_after" = 1 ] ||
    fail "using a pane on an enderman must give exactly one Lens of Ender, got $lenses_after"
[ "$enderman_left" = 0 ] ||
    fail "the enderman the pane was used on must be gone, entity $enderman_id still stands x$enderman_left"

echo "== slice 33: a pane on a summoned endermite spends the last pane, second lens arrives =="
ctl command "summon minecraft:endermite 44.5 100 62.5" >/dev/null
ctl wait 4
mite_id=$(entity_id minecraft:endermite)
echo "  endermite: $mite_id"
[ -n "$mite_id" ] || fail "cannot find the endermite the pane-lens leg summons"
ctl look-at-entity "$mite_id" >/dev/null || true
interact_reply=$(ctl interact-entity "$mite_id" 2>&1) ||
    fail "the pane could not be used on the endermite $mite_id: $interact_reply"
echo "  interact endermite: $interact_reply"
ctl wait 6
panes_after=$(inv_count powah:photoelectric_pane)
lenses_after=$(inv_count powah:lens_of_ender)
mite_left=$(entity_gone minecraft:endermite "$mite_id")
echo "  after the endermite: panes $panes_after, lenses $lenses_after, endermite $mite_id standing x$mite_left"
[ "$panes_after" = 0 ] ||
    fail "using the last pane on an endermite must spend it, $panes_after left"
[ "$lenses_after" = 2 ] ||
    fail "using a pane on an endermite must give a second Lens of Ender, got $lenses_after total"
[ "$mite_left" = 0 ] ||
    fail "the endermite the pane was used on must be gone, entity $mite_id still stands x$mite_left"

echo "PASS: a photoelectric pane on a cow kept the pane, the cow and gave no lens; on a summoned enderman in survival it spent exactly one pane, gave exactly one Lens of Ender and the enderman was gone; on an endermite it spent the last pane, gave a second lens and the endermite was gone"
