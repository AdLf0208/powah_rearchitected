#!/usr/bin/env bash
# Bounded in-game leg for slice 30 (the charged snowball).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses `powah:charged_snowball` (parsed
#     reply) right after launch and this leg fails there;
#   * the Energizing Orb turns ONE snowball into 1 charged snowball at
#     exactly 500,000 FE (the nitro rod falls by exactly that — the jar's
#     `energizing/charged_snowball` file);
#   * the item stacks to 16 (32 given land as stacks of at most 16);
#   * thrown at a blaze, the projectile's hit strikes lightning and the
#     blaze's health settles at exactly 15.0 (one bolt series: the jar's
#     thrown 3 plus the bolt's 5 less the hurt-cooldown excess 3) or 10.0
#     (a second bolt flash series lands another 5) — the samples are
#     printed, and the 17.0 step (the thrown 3 before the bolt) appears
#     when a sample lands inside that window;
#   * thrown at a wither skeleton (fire-immune, non-blaze), the same bolt
#     deals its 5 alone per series (the jar hurts a non-blaze for 0):
#   * thrown at a stone wall beside a pig, the hit still strikes lightning
#     (the pig converts to a zombified piglin under the bolt) and a far
#     blaze is untouched;
#   * a VANILLA snowball at a blaze deals only vanilla's own snowball-blaze
#     3 (settled 17.0, never below) and strikes no lightning;
#   * SELFTEST=charged-snowball inverts the FE fall -> EXIT:1.
# Arena note: the platform volume y100..120 is cleared to air first — at
# this seed natural dripstone fills (44,100,60), and a mob summoned inside
# it suffocates (measured: -1 per ~10 ticks, cow and blaze alike; the
# cleared blaze holds 20.0 indefinitely). Health reads are anchored at
# the summon point so natural mobs below the platform never answer.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-chargedsnowball.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-chargedsnowball.sh   # negative leg
#   SELFTEST=charged-snowball ... tools/e2e-chargedsnowball.sh   # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/versions/nightly-2026-12-13-7ec3f5b/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-chargedsnowball.sock}
WORLD=PowahChargedSnowballE2E
SEED=20261211
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-chargedsnowball-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() { ctl logs --lines 40 >&2 || true; echo "FAIL: $*" >&2; exit 1; }
cleanup() {
    rc=$?
    timeout 60 "$CTL" --socket "$SOCK" quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
}
trap cleanup EXIT

time_of() { sed -nE 's/.* t=([0-9]+)\)$/\1/p' <<<"$1"; }
energy_of() { sed -nE 's/.* at [-0-9]+,[-0-9]+,[-0-9]+: ([0-9]+)\/[0-9]+ FE.*/\1/p' <<<"$1"; }

info() { # info X Y Z — a fresh reply, never a stale chat line
    local out line before before_t line_t tries
    before=$(ctl messages 20 | jq -r '.chat[]' | grep -E " at $1,$2,$3:" | head -1)
    before_t=$(time_of "$before")
    for tries in 1 2 3 4 5; do
        say "powah info $1 $2 $3"
        for _ in $(seq 1 12); do
            ctl wait 4 >/dev/null
            out=$(ctl messages 20)
            line=$(jq -r '.chat[]' <<<"$out" | grep -E " at $1,$2,$3:|No Powah block" | head -1)
            [ -n "$line" ] || continue
            line_t=$(time_of "$line")
            if [ -n "$line_t" ] && [ -n "$before_t" ]; then
                [ "$line_t" -gt "$before_t" ] && { echo "$line"; return; }
            elif [ "$line" != "$before" ]; then
                echo "$line"
                return
            fi
        done
        before=$line
        before_t=$line_t
    done
    echo "NO-INFO $(jq -c '{chat,action_bar}' <<<"$out")"
}

orb_slot() { ctl container "$1" "$2" "$3" | jq -c --argjson n "$4" '.slots[$n]'; }
inv_count() { ctl inventory | jq -r --arg id "$1" '.counts[$id] // 0'; }

# health_at TYPE — the Health of the TYPE mob at the summon point (44.5,100,60.5),
# anchored there so natural mobs below the platform never answer; empty when dead.
health_at() {
    local reply text
    reply=$(ctl command "execute positioned 44.5 100 60.5 run data get entity @e[type=$1,sort=nearest,limit=1,distance=..3] Health")
    text=$(jq -r 'try ([.chat[]?] | join(" ")) catch ""' <<<"$reply" 2>/dev/null)
    [ -n "$text" ] || text=$reply
    sed -nE 's/.*: *(-?[0-9]+(\.[0-9]+)?)f?.*/\1/p' <<<"$text" | head -1
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: the charged-snowball id must be unknown without the package,
# and known (giveable, then cleared) with it.
probe=$(ctl give powah:charged_snowball 1 2>&1)
echo "  give powah:charged_snowball probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown item"*|*"unknown item"*|*"error"*)
            echo "  control: the unmodded game refuses powah:charged_snowball (parsed reply above)" ;;
        *) fail "the control game knew powah:charged_snowball, so the item did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:charged_snowball is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== slice 30: the orb energizes one snowball into 1 charged snowball at exactly 500,000 FE =="
ctl command "fill 38 99 54 66 99 68 minecraft:stone" >/dev/null
ctl command "fill 38 100 54 66 120 68 minecraft:air" >/dev/null
ctl command "setblock 48 100 60 powah:energizing_orb" >/dev/null
ctl command "setblock 48 101 60 powah:energizing_rod_nitro" >/dev/null
ctl wait 6
ctl command "item replace block 48 100 60 container.1 with minecraft:snowball 1" >/dev/null
ctl wait 10
orb_line=$(info 48 100 60)
echo "  orb: $orb_line"
case "$orb_line" in
    *"0/500000 FE (recipe powah:charged_snowball x1, inputs 1"*) ;;
    *) fail "the orb did not match the charged snowball recipe at 500,000 FE: $orb_line" ;;
esac
say "powah set 600000 48 101 60"
ctl wait 10
out=""
for _ in $(seq 1 30); do
    out=$(orb_slot 48 100 60 0)
    case "$out" in *'"item":"powah:charged_snowball"'*) break ;; esac
    ctl wait 10
done
echo "  orb output slot: $out"
case "$out" in
    *'"item":"powah:charged_snowball"'*) ;;
    *) fail "the orb output is not a charged snowball: $out" ;;
esac
[ "$(jq -r '.count // 0' <<<"$out")" = 1 ] || fail "the orb output is not 1 charged snowball: $out"
rod_line=$(info 48 101 60)
echo "  rod after: $rod_line"
if [ "$SELFTEST" = charged-snowball ]; then
    [ "$(energy_of "$rod_line")" = 600000 ] ||
        fail "SELFTEST flipped: the nitro rod fell by exactly the recipe's 500,000 FE, as it should: $rod_line"
else
    [ "$(energy_of "$rod_line")" = 100000 ] ||
        fail "the nitro rod did not fall by exactly the recipe's 500,000 FE (600000 -> 100000): $rod_line"
fi

echo "== slice 30: the item stacks to 16 =="
ctl command "clear @s" >/dev/null
ctl give powah:charged_snowball 32 >/dev/null
ctl wait 6
stacks=$(ctl inventory | jq -c '[.hotbar[], .main[]] | map(select(.item == "powah:charged_snowball")) | map({slot, count})')
total=$(inv_count powah:charged_snowball)
max_one=$(jq -r 'map(.count) | max // 0' <<<"$stacks")
echo "  charged snowball stacks: $stacks (total $total, largest stack $max_one)"
[ "$total" = 32 ] || fail "giving 32 charged snowballs landed $total in the inventory"
[ "$max_one" -le 16 ] || fail "a charged snowball stack holds $max_one, over the jar's stacksTo(16)"

echo "== slice 30: thrown at a blaze, the hit strikes lightning and deals the jar's 3 (plus the bolt) =="
ctl command "difficulty easy" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null
ctl wait 6
ctl command "kill @e[type=minecraft:blaze]" >/dev/null
echo "  summon blaze -> $(ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
blaze_id=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
echo "  blaze: $blaze_id"
[ -n "$blaze_id" ] || fail "cannot find the blaze this leg summons"
blaze_before=$(health_at minecraft:blaze)
echo "  blaze health before: $blaze_before"
[ "$blaze_before" = 20.0 ] || fail "the summoned blaze did not start at 20 health ('$blaze_before')"
ctl select powah:charged_snowball >/dev/null
ctl wait 4
ctl look-at-entity "$blaze_id" >/dev/null || true
ctl use-item >/dev/null
blaze_seq=""
blaze_after=""
for _ in $(seq 1 18); do
    ctl wait 2
    h=$(health_at minecraft:blaze)
    blaze_seq="$blaze_seq ${h:-dead}"
    [ -n "$h" ] && blaze_after=$h
done
echo "  blaze health samples after the throw:$blaze_seq (settled $blaze_after)"
case "$blaze_after" in
    15.0) echo "  one bolt series landed (3 thrown + 2 excess)" ;;
    10.0) echo "  two bolt series landed (3 thrown + 2 excess + 5)" ;;
    *) fail "the blaze settled at '$blaze_after', not 15.0 (one series) or 10.0 (two):$blaze_seq" ;;
esac

echo "== slice 30: the same throw at a wither skeleton deals the bolt's 5 alone per series (non-blaze hurt is 0) =="
ctl command "kill @e[type=minecraft:blaze]" >/dev/null
ctl wait 4
ctl command "tp @s 40.5 100 60.5" >/dev/null
ctl wait 6
ctl command "fill 43 100 59 46 102 62 minecraft:air" >/dev/null
echo "  block(44,100,60) before wither skeleton (fire cleared): $(ctl block 44 100 60)"
echo "  summon wither skeleton -> $(ctl command "summon minecraft:wither_skeleton 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
ws_id=$(ctl entities 32 minecraft:wither_skeleton | jq -r '[.entities[] | select(.pos[0] > 43 and .pos[0] < 46 and .pos[1] > 99 and .pos[1] < 102)] | .[0].id // empty')
echo "  wither skeleton: $ws_id"
[ -n "$ws_id" ] || fail "cannot find the wither skeleton this leg summons"
ws_before=$(health_at minecraft:wither_skeleton)
echo "  wither skeleton health before: $ws_before"
[ "$ws_before" = 20.0 ] || fail "the summoned wither skeleton did not start at 20 health ('$ws_before')"
ctl select powah:charged_snowball >/dev/null
ctl wait 4
ctl look-at-entity "$ws_id" >/dev/null || true
ctl use-item >/dev/null
ws_seq=""
ws_after=""
for _ in $(seq 1 18); do
    ctl wait 2
    h=$(health_at minecraft:wither_skeleton)
    ws_seq="$ws_seq ${h:-dead}"
    [ -n "$h" ] && ws_after=$h
done
echo "  wither skeleton health samples after the throw:$ws_seq (settled $ws_after)"
case "$ws_after" in
    15.0) echo "  one bolt series landed on the wither skeleton (5, bolt alone)" ;;
    10.0) echo "  two bolt series landed on the wither skeleton (5 + 5, bolt alone)" ;;
    *) fail "the wither skeleton settled at '$ws_after', not 15.0 (one series) or 10.0 (two):$ws_seq" ;;
esac

echo "== slice 30: a vanilla snowball at a blaze deals only vanilla's own 3, no lightning =="
ctl command "kill @e[type=minecraft:wither_skeleton]" >/dev/null
ctl command "tp @s 40.5 100 60.5" >/dev/null
ctl wait 6
ctl command "fill 43 100 59 46 102 62 minecraft:air" >/dev/null
echo "  block(44,100,60) before vanilla blaze (fire cleared): $(ctl block 44 100 60)"
echo "  summon blaze (vanilla leg) -> $(ctl command "summon minecraft:blaze 44.5 100 60.5 {NoAI:1b}")"
ctl wait 8
blaze_id=$(ctl entities 32 minecraft:blaze | jq -r '.entities[0].id // empty')
[ -n "$blaze_id" ] || fail "cannot find the second blaze this leg summons"
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:snowball 1" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
echo "  blaze health before vanilla throw: $(health_at minecraft:blaze) (inventory: $(ctl inventory | jq -c '{selected, counts}'))"
ctl look-at-entity "$blaze_id" >/dev/null || true
ctl use-item >/dev/null
vanilla_seq=""
vanilla_min="999"
for _ in $(seq 1 12); do
    ctl wait 2
    h=$(health_at minecraft:blaze)
    vanilla_seq="$vanilla_seq ${h:-dead}"
    case "$h" in
        ""|*[!0-9.]*) ;;
        *) awk -v a="$h" -v b="$vanilla_min" 'BEGIN{exit !(a<b)}' && vanilla_min=$h ;;
    esac
    vanilla_last=$h
done
echo "  blaze health samples after a vanilla snowball:$vanilla_seq (settled $vanilla_last, minimum $vanilla_min)"
# Vanilla's own Snowball.onHitEntity deals 3 to a blaze (nothing else does);
# the charged snowball adds the bolt on top of the same 3. Settled 17.0 with
# no sample below it is exactly the vanilla hit and no lightning.
[ "$vanilla_last" = 17.0 ] ||
    fail "a vanilla snowball did not settle the blaze at its vanilla 17.0 (settled '$vanilla_last'):$vanilla_seq"
[ "$vanilla_min" = 17.0 ] ||
    fail "a vanilla snowball dropped the blaze below 17.0 (minimum $vanilla_min), so lightning struck:$vanilla_seq"

echo "== slice 30: thrown at a wall it still strikes lightning (a pig behind it converts) =="
ctl command "fill 60 100 56 60 104 66 minecraft:stone" >/dev/null
for pz in 58.5 60.5 62.5; do
    ctl command "summon minecraft:pig 61.5 100 $pz {NoAI:1b}" >/dev/null
done
ctl wait 8
pig_count=$(ctl command "tp @s 56.5 100 60.5" >/dev/null; ctl entities 32 minecraft:pig | jq '[.entities[] | select(.pos[0] > 60 and .pos[0] < 63)] | length')
echo "  pigs behind the wall: $pig_count"
[ "$pig_count" = 3 ] || fail "cannot find the three pigs this leg summons (got $pig_count)"
ctl wait 6
ctl give powah:charged_snowball 4 >/dev/null
ctl wait 4
ctl select powah:charged_snowball >/dev/null
ctl wait 4
ctl look-at-block 60 101 60 >/dev/null || true
ctl use-item >/dev/null
converted=0
for _ in $(seq 1 30); do
    ctl wait 4
    n=$(ctl entities 32 minecraft:zombified_piglin | jq '[.entities[] | select(.pos[0] > 59)] | length')
    if [ "$n" -ge 1 ]; then converted=1; break; fi
done
echo "  zombified piglin (bolt conversion) seen: $converted"
[ "$converted" = 1 ] ||
    fail "the wall hit struck no lightning (no pig conversion under the bolt)"
blaze_far=$(health_at minecraft:blaze)
echo "  the far blaze after the wall hit: $blaze_far (17.0 from the vanilla leg)"
[ "$blaze_far" = 17.0 ] || fail "the wall hit's bolt hurt the far blaze ('$blaze_far', want its vanilla-leg 17.0)"

echo "PASS: the orb energizes one snowball into 1 charged snowball at exactly 500,000 FE, the item stacks to 16, a thrown charged snowball strikes lightning on blaze, wither skeleton and wall hits (blaze settles at 15.0 or 10.0 = the jar's thrown 3 plus the bolt series, wither skeleton falls by the bolt's 5 per series = the bolt alone), and a vanilla snowball settles the blaze at 17.0 with no lightning"
