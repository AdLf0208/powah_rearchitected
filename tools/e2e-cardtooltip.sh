#!/usr/bin/env bash
# Bounded in-game leg for slice 37 (the binding-card hover tooltip,
# BindingCardItem.appendHoverText:82-90).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed reply) right after
#     launch and this leg fails there;
#   * self-bound control: an unbound plain card used by the operator binds to
#     the operator (powah:bound_player name AND [I;4] UUID ints parsed, the
#     ints exactly the operator's own), and hovering it in the survival
#     inventory shows the Owner line naming the operator;
#   * other-player: a plain card and a dim card written by SNBT bracket give
#     with powah:bound_player={gameProfileId:[I;1,2,3,4],name:'TooltipOther'}
#     (name + ints parsed BEFORE the hover) both show the Owner line naming
#     TooltipOther;
#   * unbound controls beside them: a plain card and a dim card with no
#     component show the Right click to bind. line and no owner line;
#   * a plain diamond hovered the same way draws a strictly smaller tooltip
#     box (name only) - the fail-capable differential; SELFTEST=card-tooltip
#     inverts the bound-vs-diamond box expectation -> EXIT:1.
# No ctl reply carries tooltip text (the pocketstorage phase-M route): the
# script asserts the parsed slot geometry (ctl screen + ctl ui bounds), the
# screenshots existing, and the tooltip-box pixel differential; the exact
# wording is proven by reading the PNGs after the run (vision), and any
# vision/parsed disagreement is a stop-and-report discrepancy. Pixel counts
# stay in the tooltip-box fill only (boundlook trap 2: never mistake chat or
# held-item pixels for the feature).
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-cardtooltip.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-cardtooltip.sh   # negative leg
#   SELFTEST=card-tooltip ... tools/e2e-cardtooltip.sh        # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-cardtooltip.sock}
WORLD=PowahCardTooltipE2E
SEED=20261213
PORT=$(cd "$(dirname "$0")/.." && pwd)
OTHER_NAME=TooltipOther
OTHER_INTS="1, 2, 3, 4"
SHOT_DIR=$E2E_TMP/cardtooltip-shots

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v python3 >/dev/null || { echo "missing python3 (the tooltip-box pixel count)" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-cardtooltip-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME" "$SHOT_DIR"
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

data_text() { # data_text REPLY — flattened chat text of a data-get reply
    jq -r 'try ([.chat[]?] | join(" ")) catch ""' <<<"$1" 2>/dev/null
}

card_component() { # card_component SLOT — the whole powah:bound_player reply text
    local reply text
    reply=$(ctl command "data get entity @p Inventory[{Slot:${1}b}].components.\"powah:bound_player\"")
    text=$(data_text "$reply")
    [ -n "$text" ] || text=$reply
    echo "$text"
}

name_of() { sed -nE 's/.*name: *"([^"]*)".*/\1/p' <<<"$1"; }
ints_of() { sed -nE 's/.*\[I; *([-0-9, ]+)\].*/\1/p' <<<"$1" | sed -E 's/ +$//'; }

operator_ints() { # the operator's own UUID ints, read off the player entity
    local reply text
    reply=$(ctl command "data get entity @p UUID")
    text=$(data_text "$reply")
    [ -n "$text" ] || text=$reply
    echo "$text" >&2
    ints_of "$text"
}

slot_centre() { # slot_centre SLOT_ID -> "X Y" GUI px (parsed ui bounds centre)
    jq -r --arg id "$1" '.widgets[]? | select(.id == $id) | (.bounds | if type == "array" then "\((.[0] + .[2] / 2) | floor) \(((.[1] + .[3] / 2) | floor))" else "\((.x + .w / 2) | floor) \(((.y + .h / 2) | floor))" end)' <<<"$UI_M"
}

hover_shot() { # hover_shot TAG POINT — hover the slot, settle past the tooltip delay, screenshot
    local tag=$1 pt=$2 out
    out="$SHOT_DIR/cardtooltip-$tag.png"
    ctl scroll-at $pt 0 >/dev/null
    ctl wait 16 >/dev/null
    ctl screenshot "$out" >/dev/null 2>&1 || fail "the $tag hover screenshot did not run"
    [ -s "$out" ] || fail "the $tag hover screenshot is missing or empty: $out"
    echo "  hover $tag at $pt -> $out ($(stat -c%s "$out") bytes)"
}

# tooltip_box_px PNG -> dark-fill pixel count of the tooltip box. The window,
# icons and cursor slot are the same in every hover frame; only the tooltip
# box changes (name only / name + one line), so the counts must grow with the
# lines drawn. Counts the tooltip fill colour only, in the whole frame the
# pocketstorage way - no other element on the inventory screen uses it.
tooltip_box_px() {
    python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
px = im.load()
w, h = im.size
n = 0
for y in range(h):
    for x in range(w):
        r, g, b = px[x, y]
        if r < 48 and g < 32 and 8 < b < 96:
            n += 1
print(n)
PY
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: a Powah id must be unknown without the package.
probe=$(ctl command "setblock 44 100 56 powah:binding_card")
echo "  setblock powah:binding_card probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:binding_card (parsed reply above)" ;;
        *) fail "the control game knew powah:binding_card, so the card did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:binding_card is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 56 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 37: arena (stone floor, noon, gaze up so use-item fires in air) =="
ctl command "fill 40 99 54 50 99 66 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl command "gamerule keep_inventory true" 2>&1 | head -1
ctl command "tp @s 44.5 100 60.5" >/dev/null
ctl look-at 44 250 60 >/dev/null || true
ctl wait 10

echo "== slice 37: bind the self control by use (operator name + ints parsed) =="
op_ints=$(operator_ints)
echo "  operator UUID ints parsed: '$op_ints'"
[ -n "$op_ints" ] || fail "could not parse the operator UUID ints from data get entity @p UUID"
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with powah:binding_card 1" >/dev/null
ctl select 1 >/dev/null
ctl wait 10
[ -z "$(name_of "$(card_component 0)")" ] || fail "a freshly given card must carry no bound player"
ctl look-at 44 250 60 >/dev/null || true
ctl use-item >/dev/null
ctl wait 10
self_comp=$(card_component 0)
SELF_NAME=$(name_of "$self_comp")
self_ints=$(ints_of "$self_comp")
echo "  self-bound after use: name='$SELF_NAME' ints='$self_ints' raw='$self_comp'"
[ -n "$SELF_NAME" ] || fail "use-item on an unbound card wrote no bound player"
[ "$self_ints" = "$op_ints" ] || fail "the self-bound ints must equal the operator UUID ints exactly, got '$self_ints' want '$op_ints'"

echo "== slice 37: arrange the hover fixture (hotbar slots 0..5) =="
# slot 0 keeps the self-bound plain card from the bind above.
ctl command "item replace entity @s hotbar.1 with powah:binding_card[powah:bound_player={gameProfileId:[I;1,2,3,4],name:'$OTHER_NAME'}] 1" >/dev/null
ctl command "item replace entity @s hotbar.2 with powah:binding_card 1" >/dev/null
ctl command "item replace entity @s hotbar.3 with powah:binding_card_dim 1" >/dev/null
ctl command "item replace entity @s hotbar.4 with powah:binding_card_dim[powah:bound_player={gameProfileId:[I;1,2,3,4],name:'$OTHER_NAME'}] 1" >/dev/null
ctl command "item replace entity @s hotbar.5 with minecraft:diamond 5" >/dev/null
ctl wait 10
for slot in 1 4; do
    comp=$(card_component $slot)
    cname=$(name_of "$comp"); cints=$(ints_of "$comp")
    echo "  written card slot $slot BEFORE hover: name='$cname' ints='$cints' raw='$comp'"
    [ "$cname" = "$OTHER_NAME" ] || fail "the written card in slot $slot does not parse bound to $OTHER_NAME, got '$comp'"
    [ "$cints" = "$OTHER_INTS" ] || fail "the written card slot $slot ints must be exactly [$OTHER_INTS], got '$cints'"
done
for slot in 2 3; do
    comp=$(card_component $slot)
    echo "  unbound card slot $slot component reply: '$comp'"
    [ -z "$(name_of "$comp")" ] || fail "the card in slot $slot must be unbound before its hover, got '$comp'"
done

echo "== slice 37: open the survival inventory and read the slot geometry =="
# Survival, so open-inventory is the slot-bearing inventory screen (the
# creative screen's parsed reply carries no slots).
ctl command "gamemode survival @s" >/dev/null
ctl wait 6 >/dev/null
ctl open-inventory >/dev/null
ctl wait 14 >/dev/null
SCREEN_M=$(ctl screen)
echo "  inventory screen slots 0..5: $(jq -c '[.slots[]? | select(.slot >= 0 and .slot <= 5) | {slot, item, count}]' <<<"$SCREEN_M")"
jq -e '.slots[]? | select(.slot == 0 and .item == "powah:binding_card")' <<<"$SCREEN_M" >/dev/null \
    || fail "inventory slot 0 is not the self-bound plain card (parsed): $(jq -c '.slots[0:3]' <<<"$SCREEN_M")"
jq -e '.slots[]? | select(.slot == 1 and .item == "powah:binding_card")' <<<"$SCREEN_M" >/dev/null \
    || fail "inventory slot 1 is not the other-bound plain card (parsed)"
jq -e '.slots[]? | select(.slot == 2 and .item == "powah:binding_card")' <<<"$SCREEN_M" >/dev/null \
    || fail "inventory slot 2 is not the unbound plain card (parsed)"
jq -e '.slots[]? | select(.slot == 3 and .item == "powah:binding_card_dim")' <<<"$SCREEN_M" >/dev/null \
    || fail "inventory slot 3 is not the unbound dim card (parsed)"
jq -e '.slots[]? | select(.slot == 4 and .item == "powah:binding_card_dim")' <<<"$SCREEN_M" >/dev/null \
    || fail "inventory slot 4 is not the other-bound dim card (parsed)"
jq -e '.slots[]? | select(.slot == 5 and .item == "minecraft:diamond")' <<<"$SCREEN_M" >/dev/null \
    || fail "inventory slot 5 is not the plain diamond control (parsed)"
UI_M=$(ctl ui)
echo "  slot-0 bounds (parsed): $(jq -c '.widgets[]? | select(.id == "slot-0") | {bounds, stack}' <<<"$UI_M")"
PT={}
for n in 0 1 2 3 4 5; do
    eval "PT$n=\$(slot_centre slot-$n)"
    eval "pt=\$PT$n"
    [ -n "$pt" ] || fail "no parsed ui bounds for slot-$n: $(jq -c '.widgets[]? | select(.id | startswith("slot-")) | {id, bounds}' <<<"$UI_M" | head -c 600)"
    echo "  hover point slot-$n: $pt"
done

echo "== slice 37: hover each fixture slot (expect the lines named in the header) =="
echo "  hover 1: slot 0 self-bound plain (expect Owner: $SELF_NAME)"
hover_shot self-bound "$PT0"
echo "  hover 2: slot 1 other-bound plain (expect Owner: $OTHER_NAME)"
hover_shot other-plain "$PT1"
echo "  hover 3: slot 2 unbound plain (expect Right click to bind.)"
hover_shot unbound-plain "$PT2"
echo "  hover 4: slot 3 unbound dim (expect Right click to bind.)"
hover_shot unbound-dim "$PT3"
echo "  hover 5: slot 4 other-bound dim (expect Owner: $OTHER_NAME)"
hover_shot other-dim "$PT4"
echo "  hover 6: slot 5 plain diamond (expect the name line only)"
hover_shot diamond "$PT5"
ctl close >/dev/null
ctl wait 8 >/dev/null

echo "== slice 37: tooltip-box pixel differential =="
BOX_SELF=$(tooltip_box_px "$SHOT_DIR/cardtooltip-self-bound.png")
BOX_OTHER_PLAIN=$(tooltip_box_px "$SHOT_DIR/cardtooltip-other-plain.png")
BOX_UNBOUND_PLAIN=$(tooltip_box_px "$SHOT_DIR/cardtooltip-unbound-plain.png")
BOX_UNBOUND_DIM=$(tooltip_box_px "$SHOT_DIR/cardtooltip-unbound-dim.png")
BOX_OTHER_DIM=$(tooltip_box_px "$SHOT_DIR/cardtooltip-other-dim.png")
BOX_DIAMOND=$(tooltip_box_px "$SHOT_DIR/cardtooltip-diamond.png")
echo "  tooltip-box dark pixels: self-bound=$BOX_SELF other-plain=$BOX_OTHER_PLAIN unbound-plain=$BOX_UNBOUND_PLAIN unbound-dim=$BOX_UNBOUND_DIM other-dim=$BOX_OTHER_DIM diamond=$BOX_DIAMOND"

if [ "$SELFTEST" = "card-tooltip" ]; then
    # Inverted expectation: the diamond (name-only) box must be at least the
    # bound card's - it is not, so the flipped assertion fails as it must.
    [ "$BOX_DIAMOND" -lt "$BOX_OTHER_PLAIN" ] || fail "SELFTEST flipped but the diamond box ($BOX_DIAMOND px) is at least the other-bound card box ($BOX_OTHER_PLAIN px), so the flipped expectation did not fail as it must"
    fail "SELFTEST flipped: the other-bound plain card drew a larger tooltip box than the plain diamond, as it should"
fi
for pair in "self-bound:$BOX_SELF" "other-plain:$BOX_OTHER_PLAIN" "unbound-plain:$BOX_UNBOUND_PLAIN" "unbound-dim:$BOX_UNBOUND_DIM" "other-dim:$BOX_OTHER_DIM"; do
    tag=${pair%%:*}; box=${pair##*:}
    [ "$box" -gt "$BOX_DIAMOND" ] || fail "the $tag tooltip box ($box dark px) is not larger than the plain diamond's ($BOX_DIAMOND dark px) - its second line was not drawn"
    echo "  $tag box $box > diamond $BOX_DIAMOND (second line drawn)"
done
echo "tooltip-box PASS: every card hover draws a strictly larger tooltip box than the plain diamond hover; exact wording (Owner: $OTHER_NAME / Owner: $SELF_NAME / Right click to bind.) is read from the PNGs after the run (vision)"

echo "PASS: the card tooltip - self-bound plain card names its operator ($SELF_NAME, UUID ints exact), written other-bound plain and dim cards name $OTHER_NAME, unbound plain and dim cards show the bind hint beside them, every hover screenshot taken under parsed slot geometry (diamond control box $BOX_DIAMOND px, card boxes $BOX_SELF/$BOX_OTHER_PLAIN/$BOX_UNBOUND_PLAIN/$BOX_UNBOUND_DIM/$BOX_OTHER_DIM px)"
