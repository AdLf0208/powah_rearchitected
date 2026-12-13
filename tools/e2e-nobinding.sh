#!/usr/bin/env bash
# Bounded in-game leg for slice 36 (the no-binding chat line, chat.powah.no.binding).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed reply) right after
#     launch and this leg fails there;
#   * self-bound control: an unbound card used by the operator binds to the
#     operator (powah:bound_player name AND [I;4] UUID ints parsed, the ints
#     equal to the operator's own UUID read back); using that self-bound card
#     again answers the PASS side - the component is exactly unchanged and no
#     "already bound" line appears in the messages poll;
#   * other-player: a card written with powah:bound_player naming a made-up
#     other player (name + [I;4] ints parsed BEFORE use), used via use-item,
#     keeps that component exactly (parsed after, unchanged), answers the FAIL
#     side, and ctl messages carries the exact action-bar line
#     "This Card is already bound to NoBindingOther!" naming them;
#   * the held other-player card screenshots with the bound (green) gem -
#     pixel counts only in the localized held-card box (boundlook trap 2),
#     and the frame is read by eye after the run;
#   * SELFTEST=no-binding inverts the exact-line expectation -> EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-nobinding.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-nobinding.sh   # negative leg
#   SELFTEST=no-binding ... tools/e2e-nobinding.sh         # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-nobinding.sock}
WORLD=PowahNoBindingE2E
SEED=20261213
PORT=$(cd "$(dirname "$0")/.." && pwd)
OTHER_NAME=NoBindingOther
OTHER_INTS="1, 2, 3, 4"
WANT_LINE="This Card is already bound to $OTHER_NAME!"

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v python3 >/dev/null || { echo "missing python3 (the gem pixel count)" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-nobinding-home.XXXXXX")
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

actionbar_now() { ctl messages 20 | jq -r '.actionbar // ""'; }

wait_exact_line() { # wait_exact_line WANT — poll messages while the overlay lives
    local want=$1 line json tries
    for tries in $(seq 1 15); do
        ctl wait 2 >/dev/null
        json=$(ctl messages 20)
        line=$(jq -r '.actionbar // ""' <<<"$json")
        echo "  messages try$tries actionbar='$line' chat=$(jq -c '.chat' <<<"$json")" >&2
        [ "$line" = "$want" ] && { echo "$line"; return 0; }
    done
    echo ""
}

no_binding_line_poll() { # no_binding_line_poll — PASS side: no already-bound line
    local json bar try
    for try in $(seq 1 6); do
        ctl wait 3 >/dev/null
        json=$(ctl messages 20)
        bar=$(jq -r '.actionbar // ""' <<<"$json")
        echo "  self-control messages try$try actionbar='$bar'" >&2
        case "$bar" in
            *"already bound"*) return 1 ;;
        esac
        if jq -r '.chat[]?' <<<"$json" | grep -q "already bound"; then
            return 1
        fi
    done
    return 0
}

# gem_counts PNG — saturated-red/green counts in the held-card box ONLY
# (x>950, y>330 on the 1280x720 frame, as in e2e-boundlook.sh boundlook trap 2:
# the action-bar/chat text at the bottom must never be counted as the gem).
gem_counts() {
    python3 - "$1" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
w, h = im.size
def count(box):
    red = green = 0
    px = im.load()
    x0, y0, x1, y1 = box
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = px[x, y]
            if r >= 40 and r > g + 30 and r > b + 30:
                red += 1
            elif g >= 40 and g > r + 30 and g > b + 30:
                green += 1
    return red, green
qr, qg = count((950, 330, w, h))
print(f"heldbox_red={qr} heldbox_green={qg} size={w}x{h}")
PY
}

shot() { # shot TAG — screenshot the held card, persist it, count the held-box gem
    local tag=$1 out counts best="" best_total=-1 out_try qr qg best_counts=""
    out="$E2E_TMP/nobinding-$tag.png"
    ctl wait 30 >/dev/null
    for try in 1 2 3; do
        out_try="$E2E_TMP/nobinding-$tag.try$try.png"
        ctl screenshot "$out_try" >/dev/null || fail "screenshot $tag failed"
        counts=$(gem_counts "$out_try")
        qr=$(sed -nE 's/.*heldbox_red=([0-9]+).*/\1/p' <<<"$counts")
        qg=$(sed -nE 's/.*heldbox_green=([0-9]+).*/\1/p' <<<"$counts")
        echo "  screenshot $tag try$try -> $out_try $counts" >&2
        if [ $((qr + qg)) -gt "$best_total" ]; then
            best_total=$((qr + qg)); best="$out_try"; best_counts="$counts"
        fi
        [ "$best_total" -ge 100 ] && break
        ctl wait 25 >/dev/null
    done
    cp "$best" "$out"
    echo "  screenshot $tag settled -> $out $best_counts" >&2
    echo "$best_counts"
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

echo "== slice 36: arena (stone floor, noon, gaze up so use-item fires in air) =="
ctl command "fill 40 99 54 50 99 66 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl command "gamerule keep_inventory true" 2>&1 | head -1
ctl command "tp @s 44.5 100 60.5" >/dev/null
ctl look-at 44 250 60 >/dev/null || true
ctl wait 10

echo "== slice 36: self-bound control (bind, then PASS with no line) =="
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
self_name=$(name_of "$self_comp")
self_ints=$(ints_of "$self_comp")
echo "  self-bound after first use: name='$self_name' ints='$self_ints' raw='$self_comp'"
[ -n "$self_name" ] || fail "use-item on an unbound card wrote no bound player"
[ "$self_ints" = "$op_ints" ] || fail "the self-bound ints must equal the operator UUID ints exactly, got '$self_ints' want '$op_ints'"
ctl look-at 44 250 60 >/dev/null || true
ctl use-item >/dev/null
ctl wait 4
no_binding_line_poll || fail "the self-bound card showed an already-bound line, so it did not answer the PASS side"
after_self=$(card_component 0)
echo "  self-bound after second use: raw='$after_self'"
[ "$(name_of "$after_self")" = "$self_name" ] || fail "the self-bound PASS use changed the bound name, got '$after_self'"
[ "$(ints_of "$after_self")" = "$self_ints" ] || fail "the self-bound PASS use changed the bound UUID ints, got '$after_self'"
echo "  self control PASS side exact: component unchanged, no already-bound line in the poll"

echo "== slice 36: the written other-player card (component parsed before use) =="
ctl command "clear @s" >/dev/null
give_reply=$(ctl command "item replace entity @s hotbar.0 with powah:binding_card[powah:bound_player={gameProfileId:[I;1,2,3,4],name:'$OTHER_NAME'}] 1" 2>&1) || true
echo "  written-card give reply -> $give_reply"
ctl select 1 >/dev/null
ctl wait 10
before_comp=$(card_component 0)
before_name=$(name_of "$before_comp")
before_ints=$(ints_of "$before_comp")
echo "  other-player component BEFORE use: name='$before_name' ints='$before_ints' raw='$before_comp'"
[ "$before_name" = "$OTHER_NAME" ] || fail "the written card does not parse bound to $OTHER_NAME before use, got '$before_comp' (give reply: $give_reply)"
[ "$before_ints" = "$OTHER_INTS" ] || fail "the written card's UUID ints before use must be exactly [$OTHER_INTS], got '$before_ints' from '$before_comp'"
ctl look-at 44 250 60 >/dev/null || true
ctl use-item >/dev/null
line=$(wait_exact_line "$WANT_LINE")
echo "  actionbar line after other-player use: '$line'"
after_comp=$(card_component 0)
after_name=$(name_of "$after_comp")
after_ints=$(ints_of "$after_comp")
echo "  other-player component AFTER use: name='$after_name' ints='$after_ints' raw='$after_comp'"
[ "$after_name" = "$before_name" ] && [ "$after_ints" = "$before_ints" ] || fail "the FAIL use must keep the written component exactly, before '$before_comp' after '$after_comp'"

if [ "$SELFTEST" = "no-binding" ]; then
    [ "$line" = "$WANT_LINE" ] && fail "SELFTEST flipped: the other-player card showed the exact no-binding line, as it should"
    fail "SELFTEST flipped but the exact line did not show either (got '$line')"
fi
[ "$line" = "$WANT_LINE" ] || fail "ctl messages actionbar must be exactly '$WANT_LINE', got '$line'"

echo "== slice 36: the held other-player card (bound look, held-box only) =="
shot_counts=$(shot other-bound)
sred=$(sed -nE 's/.*heldbox_red=([0-9]+).*/\1/p' <<<"$shot_counts")
sgreen=$(sed -nE 's/.*heldbox_green=([0-9]+).*/\1/p' <<<"$shot_counts")
echo "  other-bound held box: red=$sred green=$sgreen ($shot_counts)"
[ "$sgreen" -ge 3 ] || fail "the other-player card shows no green bound gem in the held box (red=$sred green=$sgreen $shot_counts)"
[ "$sgreen" -gt "$sred" ] || fail "the other-player card still draws red over green in the held box (red=$sred green=$sgreen), so the bound look did not hold"

echo "PASS: the no-binding line - self-bound card ($self_name) answered PASS with no line and its component unchanged; the written other-player card ($OTHER_NAME) kept its exact component through the FAIL use and ctl messages actionbar read '$line' verbatim; held-box gem red=$sred green=$sgreen"
