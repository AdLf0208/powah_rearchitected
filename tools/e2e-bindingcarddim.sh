#!/usr/bin/env bash
# Bounded in-game leg for slice 34 (the dimensional binding card).
# The headline assertions, stated before playing:
#
#   * the unmodded control game refuses a Powah id (parsed reply) right
#     after launch and this leg fails there;
#   * a bound plain binding card used on a summoned cow in survival keeps
#     the card, its binding and the cow's life, and gives no dim card (the
#     differential);
#   * the bound plain card used on a summoned enderman in survival is
#     spent, a dimensional card is held in its place (parsed inventory)
#     with the bound player preserved, and that enderman is gone (by id);
#   * an unbound plain card on an endermite likewise becomes an unbound
#     dimensional card, which then binds by use like the plain card;
#   * with a dim card in one transmitter and a plain card in another (both
#     banks preset in the overworld), the bound player in the Nether gains
#     charge at the starter tier's 500 FE/t from the dim card alone, and
#     once that bank is drained the item's FE is exactly unchanged over
#     40 ticks — the plain card charges nothing across dimensions;
#   * SELFTEST=binding-card-dim inverts the cross-dimension gain -> EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-bindingcarddim.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-bindingcarddim.sh   # negative leg
#   SELFTEST=binding-card-dim ... tools/e2e-bindingcarddim.sh   # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-bindingcarddim.sock}
WORLD=PowahBindingCardDimE2E
SEED=20261213
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-bindingcarddim-home.XXXXXX")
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

inv_count() { ctl inventory | jq -r --arg id "$1" '.counts[$id] // 0'; }
entity_id() { ctl entities 32 "$1" | jq -r '.entities[0].id // empty'; }
entity_gone() { # TYPE ID: parsed 0 when that id no longer stands
    ctl entities 32 "$1" | jq -r --argjson id "$2" '[.entities[] | select(.id == $id)] | length'
}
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
                echo "$line"; return
            fi
        done
        before=$line
        before_t=$line_t
    done
    echo "NO-INFO $(jq -c '{chat,action_bar}' <<<"$out")"
}
set_energy() { # X Y Z AMOUNT — polled until the readout reads it back
    local want=$4 line
    for _ in $(seq 1 10); do
        say "powah set $want $1 $2 $3"
        line=$(info "$1" "$2" "$3")
        [ "$(energy_of "$line")" = "$want" ] && { echo "  set($1,$2,$3) = $line"; return; }
    done
    fail "could not set $1,$2,$3 to $want FE: $line"
}
inv_energy() { # inv_energy SLOT: FE payload of the item in the player's slot (@p, any dimension)
    local reply text
    reply=$(ctl command "data get entity @p Inventory[{Slot:${1}b}].components.\"minecraft:block_entity_data\".energy")
    text=$(jq -r 'try ([.chat[]?] | join(" ")) catch ""' <<<"$reply" 2>/dev/null)
    [ -n "$text" ] || text=$reply
    sed -nE 's/.*: *(-?[0-9]+).*/\1/p' <<<"$text"
}
card_bound() { # card_bound SLOT: the name on the card in the player's slot, empty when unbound
    local reply text
    reply=$(ctl command "data get entity @p Inventory[{Slot:${1}b}].components.\"powah:bound_player\".name")
    text=$(jq -r 'try ([.chat[]?] | join(" ")) catch ""' <<<"$reply" 2>/dev/null)
    [ -n "$text" ] || text=$reply
    sed -nE 's/.*: *"([^"]*)".*/\1/p' <<<"$text"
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
probe=$(ctl command "setblock 44 100 56 powah:player_transmitter_starter")
echo "  setblock powah:player_transmitter_starter probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:player_transmitter_starter (parsed reply above)" ;;
        *) fail "the control game knew powah:player_transmitter_starter, so the block did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:player_transmitter_starter is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 56 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 34: arena (roofed, so a summoned enderman does not burn off) =="
ctl command "fill 40 99 54 50 99 66 minecraft:stone" >/dev/null
ctl command "fill 40 110 54 50 110 66 minecraft:stone" >/dev/null
ctl command "time set noon" >/dev/null
ctl command "gamerule keep_inventory true" 2>&1 | head -1
ctl command "gamerule fall_damage false" 2>&1 | head -1
ctl wait 4

# Survival, as upstream's conversion replaces the hand stack unconditionally and
# this leg must spend the plain card.
ctl command "clear @s" >/dev/null
ctl command "gamemode survival @s" >/dev/null
ctl command "difficulty easy" >/dev/null
ctl command "tp @s 44.5 100 60.5" >/dev/null
ctl wait 4

echo "== slice 34: bind a plain card to the operator =="
ctl command "item replace entity @s hotbar.0 with powah:binding_card 1" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
ctl look-at 44 250 60 >/dev/null || true
ctl use-item >/dev/null
ctl wait 6
bound_name=$(card_bound 0)
echo "  bound name after use-item: '${bound_name}'"
[ -n "$bound_name" ] ||
    fail "using an unbound binding card did not write powah:bound_player on it"
[ "$(inv_count powah:binding_card)" = 1 ] ||
    fail "the leg must hold exactly 1 plain card after binding, got $(inv_count powah:binding_card)"
[ "$(inv_count powah:binding_card_dim)" = 0 ] ||
    fail "no dim card may exist before the conversion, got $(inv_count powah:binding_card_dim)"

echo "== slice 34: a bound plain card on a cow converts nothing (differential) =="
ctl command "summon minecraft:cow 44.5 100 62.5" >/dev/null
ctl wait 4
cow_id=$(entity_id minecraft:cow)
echo "  cow: $cow_id"
[ -n "$cow_id" ] || fail "cannot find the cow the binding-card-dim leg summons"
ctl look-at-entity "$cow_id" >/dev/null || true
interact_reply=$(ctl interact-entity "$cow_id" 2>&1) ||
    fail "the bound card could not be used on the cow $cow_id: $interact_reply"
echo "  interact cow: $interact_reply"
ctl wait 6
echo "  after the cow: plain $(inv_count powah:binding_card), dim $(inv_count powah:binding_card_dim), cow $cow_id standing x$(entity_gone minecraft:cow "$cow_id")"
[ "$(inv_count powah:binding_card)" = 1 ] ||
    fail "a bound card used on a cow must stay plain, plain=$(inv_count powah:binding_card)"
[ "$(inv_count powah:binding_card_dim)" = 0 ] ||
    fail "a bound card used on a cow must give no dim card, dim=$(inv_count powah:binding_card_dim)"
[ "$(entity_gone minecraft:cow "$cow_id")" = 1 ] ||
    fail "the cow the card was used on must keep its life, entity $cow_id left x$(entity_gone minecraft:cow "$cow_id")"
[ "$(card_bound 0)" = "$bound_name" ] ||
    fail "the cow use must not change the card's binding, got '$(card_bound 0)'"

echo "== slice 34: the bound plain card on a summoned enderman becomes the dim card =="
# `BindingCardItem.interactLivingEntity`: plain card only, exact EnderMan class,
# server-side: fresh dim stack with BOUND_PLAYER copied, hand replaced, target KILLED.
ctl command "kill @e[type=minecraft:cow]" >/dev/null
ctl command "summon minecraft:enderman 44.5 100 62.5" >/dev/null
ctl wait 4
enderman_id=$(entity_id minecraft:enderman)
echo "  enderman: $enderman_id"
[ -n "$enderman_id" ] || fail "cannot find the enderman the binding-card-dim leg summons"
ctl look-at-entity "$enderman_id" >/dev/null || true
interact_reply=$(ctl interact-entity "$enderman_id" 2>&1) ||
    fail "the bound card could not be used on the enderman $enderman_id: $interact_reply"
echo "  interact enderman: $interact_reply"
ctl wait 6
echo "  after the enderman: plain $(inv_count powah:binding_card), dim $(inv_count powah:binding_card_dim), enderman $enderman_id standing x$(entity_gone minecraft:enderman "$enderman_id")"
[ "$(inv_count powah:binding_card)" = 0 ] ||
    fail "using the bound plain card on an enderman must spend it, plain=$(inv_count powah:binding_card) left"
[ "$(inv_count powah:binding_card_dim)" = 1 ] ||
    fail "using the bound plain card on an enderman must leave exactly one dim card, dim=$(inv_count powah:binding_card_dim)"
[ "$(entity_gone minecraft:enderman "$enderman_id")" = 0 ] ||
    fail "the enderman the card was used on must be gone, entity $enderman_id still stands x$(entity_gone minecraft:enderman "$enderman_id")"
[ "$(card_bound 0)" = "$bound_name" ] ||
    fail "the dim card must carry the bound player over, got '$(card_bound 0)' want '${bound_name}'"

echo "== slice 34: an unbound plain card on an endermite becomes an unbound dim card, which binds by use =="
ctl command "item replace entity @s hotbar.1 with powah:binding_card 1" >/dev/null
ctl wait 4
echo "  before the endermite: slot0 bound '$(card_bound 0)', slot1 bound '$(card_bound 1)', slot1 stack: $(ctl command "data get entity @p Inventory[{Slot:1b}]")"
ctl command "summon minecraft:endermite 44.5 100 62.5" >/dev/null
ctl wait 4
mite_id=$(entity_id minecraft:endermite)
if [ -z "$mite_id" ]; then
    echo "  endermite not found on first summon (it teleported off); summoning again"
    ctl command "summon minecraft:endermite 44.5 100 62.5" >/dev/null
    ctl wait 4
    mite_id=$(entity_id minecraft:endermite)
fi
echo "  endermite: $mite_id"
[ -n "$mite_id" ] || fail "cannot find the endermite the binding-card-dim leg summons"
ctl select 2 >/dev/null
ctl look-at-entity "$mite_id" >/dev/null || true
interact_reply=$(ctl interact-entity "$mite_id" 2>&1) ||
    fail "the unbound card could not be used on the endermite $mite_id: $interact_reply"
echo "  interact endermite: $interact_reply"
ctl wait 6
echo "  after the endermite: plain $(inv_count powah:binding_card), dim $(inv_count powah:binding_card_dim), endermite $mite_id standing x$(entity_gone minecraft:endermite "$mite_id")"
[ "$(inv_count powah:binding_card)" = 0 ] ||
    fail "using the unbound plain card on an endermite must spend it, plain=$(inv_count powah:binding_card) left"
[ "$(inv_count powah:binding_card_dim)" = 2 ] ||
    fail "the endermite use must leave a second dim card, dim=$(inv_count powah:binding_card_dim)"
[ "$(entity_gone minecraft:endermite "$mite_id")" = 0 ] ||
    fail "the endermite the card was used on must be gone, entity $mite_id still stands x$(entity_gone minecraft:endermite "$mite_id")"
echo "  after the endermite: slot0 bound '$(card_bound 0)', slot1 bound '$(card_bound 1)', slot0 stack: $(ctl command "data get entity @p Inventory[{Slot:0b}]"), slot1 stack: $(ctl command "data get entity @p Inventory[{Slot:1b}]")"
[ -z "$(card_bound 1)" ] ||
    fail "copyFrom copies nothing for an unbound card, but slot 1 reads bound to '$(card_bound 1)'"
ctl look-at 44 250 60 >/dev/null || true
ctl use-item >/dev/null
ctl wait 6
[ "$(card_bound 1)" = "$bound_name" ] ||
    fail "using the dim card must bind it like the plain card, got '$(card_bound 1)' want '${bound_name}'"
echo "  the dim card in slot 1 now binds the operator (parsed)"

echo "== slice 34: two transmitters, dim card in one, plain card in the other =="
ctl command "setblock 44 100 56 powah:player_transmitter_starter" >/dev/null
ctl command "setblock 46 100 56 powah:player_transmitter_starter" >/dev/null
ctl wait 4
echo "  dim transmitter fresh: $(info 44 100 56)"
echo "  plain transmitter fresh: $(info 46 100 56)"
# Both banks preset while no card is in either slot, so neither drains yet.
set_energy 44 100 56 400000
set_energy 46 100 56 400000
# The bound dim card (slot 0) into the first transmitter.
ctl select 1 >/dev/null
ctl command "item replace block 44 100 56 container.0 from entity @s weapon.mainhand" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:air" >/dev/null
ctl wait 4
dim_line=$(info 44 100 56)
echo "  dim transmitter with its card: $dim_line"
case "$dim_line" in
    *"bound ${bound_name},"*) ;;
    *) fail "the dim transmitter's readout must name the bound player '$bound_name', got '$dim_line'" ;;
esac
# A fresh bound plain card (slot 2) into the second transmitter.
ctl command "item replace entity @s hotbar.2 with powah:binding_card 1" >/dev/null
ctl select 3 >/dev/null
ctl wait 4
ctl look-at 44 250 60 >/dev/null || true
ctl use-item >/dev/null
ctl wait 6
[ "$(card_bound 2)" = "$bound_name" ] ||
    fail "the second plain card did not bind, got '$(card_bound 2)'"
ctl command "item replace block 46 100 56 container.0 from entity @s weapon.mainhand" >/dev/null
ctl command "item replace entity @s hotbar.2 with minecraft:air" >/dev/null
ctl wait 4
plain_line=$(info 46 100 56)
echo "  plain transmitter with its card: $plain_line"
case "$plain_line" in
    *"bound ${bound_name},"*) ;;
    *) fail "the plain transmitter's readout must name the bound player '$bound_name', got '$plain_line'" ;;
esac
# The item to charge, in slot 2.
ctl command "item replace entity @s hotbar.2 with powah:energy_cell_starter 1" >/dev/null
ctl wait 4

echo "== slice 34: across dimensions, the dim card charges and the plain card does not =="
ctl command "execute in minecraft:the_nether run fill -2 99 -2 4 99 4 minecraft:netherrack" >/dev/null
ctl command "execute in minecraft:the_nether run fill -2 100 -2 4 105 4 minecraft:air" >/dev/null
ctl command "difficulty peaceful" >/dev/null
ctl command "execute in minecraft:the_nether run tp @s 0.5 100 0.5" >/dev/null
ctl wait 10
dim_now=$(ctl state | jq -r '.dimension // empty')
echo "  dimension after travel: $dim_now"
[ "$dim_now" = "minecraft:the_nether" ] ||
    fail "the player did not reach the nether: $dim_now"
fe1=$(inv_energy 2)
ctl wait 20
fe2=$(inv_energy 2)
echo "  cross-dimension charge window: item ${fe1:-none} -> ${fe2:-none} FE"
[ -n "${fe1:-}" ] && [ -n "${fe2:-}" ] ||
    fail "the chargeable item carries no energy payload in the nether: ${fe1:-none} -> ${fe2:-none}"
delta=$((fe2 - fe1))
if [ "$SELFTEST" = binding-card-dim ]; then
    echo "  SELFTEST: expecting no cross-dimension charge (this must fail)"
    [ "$delta" = 0 ] ||
        fail "SELFTEST flipped: the dimensional transmitter charged the item by $delta FE across dimensions, as it should"
fi
[ "$delta" -gt 0 ] ||
    fail "the dim transmitter must charge the bound player in the nether, item gained $delta FE over the window"
[ $((delta % 500)) = 0 ] ||
    fail "the cross-dimension gain $delta FE is not a whole number of 500 FE steps (the starter tier's rate)"
[ "$delta" -ge 10000 ] && [ "$delta" -le 50000 ] ||
    fail "the cross-dimension gain $delta FE over a 20-tick wait is outside 500 x [20,100] ticks (the read latencies)"
echo "  dim card charged across dimensions: +$delta FE (whole 500 FE steps)"

echo "== slice 34: once the dim bank is drained, the plain card charges nothing =="
# Poll until the item stops rising: the dim bank (<=400,000 FE at 500/t) is the only
# cross-dimension source, so a stable reading means it is empty.
prev=$fe2
stable=0
for _ in $(seq 1 25); do
    ctl wait 100
    cur=$(inv_energy 2)
    echo "  item FE: $cur"
    [ -n "${cur:-}" ] || fail "the chargeable item lost its energy payload in the nether"
    if [ "$cur" = "$prev" ]; then stable=1; break; fi
    prev=$cur
done
[ "$stable" = 1 ] ||
    fail "the item never stopped rising in the nether (the plain card is charging across dimensions): last $prev FE"
ctl wait 40
fe_final=$(inv_energy 2)
echo "  plain-card window: item $prev -> ${fe_final:-none} FE over 40 ticks"
[ "$fe_final" = "$prev" ] ||
    fail "the plain-card transmitter charged the bound player across dimensions: item $prev -> ${fe_final:-none} FE"

echo "== slice 34: home again — the dim bank is empty, the plain bank kept its FE =="
ctl command "execute in minecraft:overworld run tp @s 44.5 100 63.5" >/dev/null
ctl wait 10
dim_now=$(ctl state | jq -r '.dimension // empty')
echo "  dimension after return: $dim_now"
[ "$dim_now" = "minecraft:overworld" ] ||
    fail "the player did not return to the overworld: $dim_now"
ctl command "item replace entity @s hotbar.2 with minecraft:air" >/dev/null
dim_after=$(info 44 100 56)
plain_after=$(info 46 100 56)
echo "  dim transmitter after: $dim_after"
echo "  plain transmitter after: $plain_after"
[ "$(energy_of "$dim_after")" = 0 ] ||
    fail "the dim transmitter's bank must be drained to exactly 0, got '$dim_after'"
plain_left=$(energy_of "$plain_after")
[ -n "$plain_left" ] && [ "$plain_left" -gt 200000 ] ||
    fail "the plain transmitter must keep its bank across dimensions (400000 preset, only same-dimension ticks spent), got '$plain_after'"

echo "PASS: a bound plain card on a cow converted nothing; on a summoned enderman in survival it became the dim card with its binding preserved and the enderman gone; an unbound plain card on an endermite became an unbound dim card that binds by use; across dimensions the dim transmitter charged the bound player's item at 500 FE steps while the plain transmitter charged nothing (item exactly unchanged once the dim bank drained, plain bank kept)"
