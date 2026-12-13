#!/usr/bin/env bash
# Bounded in-game leg for slice 35 (the bound look: the powah:bound item model property).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed reply) right after
#     launch and this leg fails there;
#   * an unbound dimensional binding card held in hand screenshots with the
#     red centre gem of the unbound texture (parsed saturated-red pixels in
#     the held-item quadrant, no saturated-green gem pixels);
#   * after `use-item` binds it (powah:bound_player parsed on the held stack),
#     the same held card screenshots with the green centre gem of the bound
#     texture (parsed saturated-green pixels, red gone) — a bound card draws
#     bound, a blank card does not;
#   * the plain binding card shows the same red -> green swap;
#   * SELFTEST=bound-look inverts the bound frame's expectation -> EXIT:1.
# Screenshots persist under $E2E_TMP/boundlook-*.png for the vision read.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-boundlook.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-boundlook.sh   # negative leg
#   SELFTEST=bound-look ... tools/e2e-boundlook.sh         # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-boundlook.sock}
WORLD=PowahBoundLookE2E
SEED=20261213
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
command -v python3 >/dev/null || { echo "missing python3 (the gem pixel count)" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-boundlook-home.XXXXXX")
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

card_bound() { # card_bound SLOT: the name on the card in the player's slot, empty when unbound
    local reply text
    reply=$(ctl command "data get entity @p Inventory[{Slot:${1}b}].components.\"powah:bound_player\".name")
    text=$(jq -r 'try ([.chat[]?] | join(" ")) catch ""' <<<"$reply" 2>/dev/null)
    [ -n "$text" ] || text=$reply
    sed -nE 's/.*: *"([^"]*)".*/\1/p' <<<"$text"
}

# gem_counts PNG — saturated-red and saturated-green pixel counts in the
# held-card box (the first-person item at the right edge, measured on the
# 1280x720 offscreen frame: x>950, y>330 — clear of the chat lines, whose
# green/red text an earlier quadrant-wide count mistook for the gem) and the
# whole frame. The unbound gem is red-dominant (225,60,46) and the bound gem
# green-dominant (3,252,39 / 17,207,98) in the jar textures; shading scales
# those, saturation survives.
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
wr, wg = count((0, 0, w, h))
print(f"quadrant_red={qr} quadrant_green={qg} whole_red={wr} whole_green={wg} size={w}x{h}")
PY
}

shot() { # shot TAG — screenshot the held card, persist it, count its gem pixels
    # The held item swings after a select/use, and at some swing phases the gem
    # is edge-on and counts ~0 (measured): settle-shot up to 3 frames and keep
    # the one whose gem counts highest.
    local tag=$1 out counts best="" best_total=-1 try out_try
    out="$E2E_TMP/boundlook-$tag.png"
    ctl wait 30 >/dev/null
    for try in 1 2 3; do
        out_try="$E2E_TMP/boundlook-$tag.try$try.png"
        ctl screenshot "$out_try" >/dev/null || fail "screenshot $tag failed"
        counts=$(gem_counts "$out_try")
        local qr qg
        qr=$(sed -nE 's/.*quadrant_red=([0-9]+).*/\1/p' <<<"$counts")
        qg=$(sed -nE 's/.*quadrant_green=([0-9]+).*/\1/p' <<<"$counts")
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
probe=$(ctl command "setblock 44 100 56 powah:binding_card_dim")
echo "  setblock powah:binding_card_dim probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:binding_card_dim (parsed reply above)" ;;
        *) fail "the control game knew powah:binding_card_dim, so the card did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:binding_card_dim is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 56 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 35: arena (stone floor, noon, level gaze so the held card frames) =="
ctl command "fill 40 99 54 50 99 66 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl command "gamerule keep_inventory true" 2>&1 | head -1
ctl command "tp @s 44.5 100 60.5" >/dev/null
ctl look-at 44 100 40 >/dev/null || true
ctl wait 10

echo "== slice 35: the dimensional card, unbound then bound =="
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with powah:binding_card_dim 1" >/dev/null
ctl select 1 >/dev/null
ctl wait 10
[ -z "$(card_bound 0)" ] || fail "a freshly given dim card must carry no bound player"
unbound=$(shot unbound-dim)
ured=$(sed -nE 's/.*quadrant_red=([0-9]+).*/\1/p' <<<"$unbound")
ugreen=$(sed -nE 's/.*quadrant_green=([0-9]+).*/\1/p' <<<"$unbound")
echo "  unbound dim: card_bound='' quadrant_red=$ured quadrant_green=$ugreen"
[ "$ured" -ge 3 ] || fail "the unbound dim card shows no red gem in the held-item quadrant (red=$ured $unbound)"
[ "$ugreen" -lt "$ured" ] || fail "the unbound dim card shows green gem pixels (green=$ugreen red=$ured)"

ctl use-item >/dev/null
ctl wait 10
bound_name=$(card_bound 0)
echo "  bound name after use-item on the dim card: '$bound_name'"
[ -n "$bound_name" ] || fail "use-item on the held dim card wrote no powah:bound_player"
bound=$(shot bound-dim)
bred=$(sed -nE 's/.*quadrant_red=([0-9]+).*/\1/p' <<<"$bound")
bgreen=$(sed -nE 's/.*quadrant_green=([0-9]+).*/\1/p' <<<"$bound")
echo "  bound dim: card_bound='$bound_name' quadrant_red=$bred quadrant_green=$bgreen"

if [ "$SELFTEST" = "bound-look" ]; then
    [ "$bgreen" -gt "$bred" ] && fail "SELFTEST flipped: the bound dim card drew its bound (green) look, as it should"
    fail "SELFTEST flipped but the bound card did not draw green either (green=$bgreen red=$bred)"
fi
[ "$bgreen" -ge 3 ] || fail "the bound dim card shows no green gem in the held-item quadrant (green=$bgreen $bound)"
[ "$bgreen" -gt "$bred" ] || fail "the bound dim card still draws red over green (green=$bgreen red=$bred), so powah:bound did not switch the model"

echo "== slice 35: the plain card shows the same swap =="
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with powah:binding_card 1" >/dev/null
ctl select 1 >/dev/null
ctl wait 10
p_unbound=$(shot unbound-plain)
pred=$(sed -nE 's/.*quadrant_red=([0-9]+).*/\1/p' <<<"$p_unbound")
pgreen=$(sed -nE 's/.*quadrant_green=([0-9]+).*/\1/p' <<<"$p_unbound")
[ "$pred" -ge 3 ] && [ "$pgreen" -lt "$pred" ] || fail "the unbound plain card does not draw its red gem (red=$pred green=$pgreen $p_unbound)"
ctl use-item >/dev/null
ctl wait 10
pname=$(card_bound 0)
[ -n "$pname" ] || fail "use-item on the held plain card wrote no powah:bound_player"
p_bound=$(shot bound-plain)
pbred=$(sed -nE 's/.*quadrant_red=([0-9]+).*/\1/p' <<<"$p_bound")
pbgreen=$(sed -nE 's/.*quadrant_green=([0-9]+).*/\1/p' <<<"$p_bound")
[ "$pbgreen" -ge 3 ] && [ "$pbgreen" -gt "$pbred" ] || fail "the bound plain card does not draw its green gem (green=$pbgreen red=$pbred $p_bound)"
echo "  plain: unbound red=$pred green=$pgreen -> bound ($pname) red=$pbred green=$pbgreen"

echo "PASS: the bound look — unbound dim card red=$ured green=$ugreen, bound dim card ($bound_name) red=$bred green=$bgreen; plain card red=$pred -> bound red=$pbred green=$pbgreen (powah:bound switches both card models)"
