#!/usr/bin/env bash
# Bounded in-game leg for slice 25 (the Reactor ladder). The asserted state
# is the jar's own tick arithmetic, replayed from readbacks:
#   * placing a starter reactor builds the 3x4x3 volume around its core
#     (~35 parts, one per five ticks) and an empty reactor beside it reads
#     0 FE throughout;
#   * the fuel chain is proved in-leg: a regular uraninite ore mined in
#     survival drops its raw count, raw smelts in a furnace into uraninite,
#     and one such uraninite in the fuel slot makes FE at exactly the
#     mirrored jar rate over a 100-tick window read on the replies' own
#     t= clocks (fuel spend, temperature ramp and truncation all replayed
#     by tools/reactor_mirror.py from the snapshot's printed tickers);
#   * the coolant differential: water in the one-bucket tank plus packed
#     ice in the solid slot divides the target temperature by 9, and the
#     rate rises to the mirrored figure over a second exact window;
#   * slice 27: coal in slot 2 loads the carbon ticker (temp contribution
#     180, draining 1 a generating tick) and removes the 1.2 production
#     divisor — the window FE is exactly the mirror replayed with carbon
#     aboard; then a redstone block in slot 3 loads 162 mains (rtemp 120),
#     removing the 1.4 divisor while fuel spends at the x1.4 calc factor —
#     again the exact mirror, fuel milli included;
#   * FE leaves through the extractor faces: an energy cell two blocks
#     east fills, and a cable two blocks west seeds a network into a
#     second cell;
#   * every tier reads back its exact capacity and per-side transfer, and
#     the seven reactor recipes craft x4 in a real table;
#   * an obstructed build demolishes itself and refunds 36 blocks, and
#     breaking one part demolishes the built reactor (35 refunded);
#   * SELFTEST=reactor inverts the made-FE window and must end EXIT:1;
#     SELFTEST=reactor-carbon inverts the carbon window likewise;
#     SELFTEST=1 is slice 1's still-live flip; LAUNCH_GAME=$CONTROL_GAME
#     is the unmodded control, which fails at the first reactor block.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).

set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-reactor.sock}
WORLD=PowahReactorE2E
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-reactor-home.XXXXXX")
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
field_num() { sed -nE "s/.*$1 (-?[0-9]+).*/\1/p" <<<"$2"; }
temp_of() { sed -nE 's/.* temp ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$1"; }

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

wait_built() { # wait_built X Y Z — poll /powah info until built true
    local line
    for _ in $(seq 1 40); do
        line=$(info "$1" "$2" "$3")
        case "$line" in *"built true"*) echo "$line"; return 0 ;; esac
        ctl wait 20 >/dev/null
    done
    echo "$line"
    return 1
}

mirror_window() { # mirror_window SNAP1 DT TANK COOLANT — expected end energy + fuel milli
    python3 "$PORT/tools/reactor_mirror.py" "$1" "$2" "$3" "$4"
}

click_north() { # click_north ITEM X Y Z — hold ITEM, stand north, hit its north face
    ctl give "$1" 1 >/dev/null
    ctl wait 3
    ctl select "$1" >/dev/null
    ctl wait 2
    ctl command "tp @s $(( $2 )).5 $(( $3 )) $(( $4 - 4 )).5" >/dev/null
    ctl wait 2
    echo "  interact($1): $(ctl interact "$2" "$3" "$4" north)"
    ctl wait 6
}

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed 20261105 \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40
ctl command "fill -6 100 56 34 104 70 minecraft:air" >/dev/null
ctl command "fill -6 99 56 34 99 70 minecraft:stone" >/dev/null

if [ "$SELFTEST" = 1 ]; then
    echo "== slice 1: an unfuelled furnator makes no FE =="
    ctl command "setblock 24 100 64 powah:furnator_starter" >/dev/null
    ctl wait 6
    before=$(info 24 100 64)
    ctl wait 20
    after=$(info 24 100 64)
    echo "  unfuelled furnator: $(energy_of "$before") -> $(energy_of "$after") FE"
    [ "$(energy_of "$after")" -gt 0 ] ||
        fail "SELFTEST flipped: the unfuelled furnator made no FE, as it should"
fi

echo "== slice 25: two starter reactor cores build their volumes =="
ctl command "setblock 0 100 60 powah:reactor_starter" >/dev/null
ctl command "setblock 8 100 60 powah:reactor_starter" >/dev/null
ctl wait 6
block=$(ctl block 0 100 60 | jq -r '.block // empty')
case "$block" in
    powah:reactor_starter) ;;
    *) fail "expected powah:reactor_starter at 0,100,60, got '$block'" ;;
esac
main_line=$(wait_built 0 100 60) || fail "the main reactor never built: $main_line"
echo "  main built: $main_line"
side_line=$(wait_built 8 100 60) || fail "the empty reactor never built: $side_line"
echo "  side built: $side_line"
[ "$(energy_of "$side_line")" = 0 ] || fail "the fresh empty reactor holds FE: $side_line"

echo "== slice 25: the built volume is 36 reactor blocks =="
volume_ok=1
for dy in 0 1 2 3; do
    for dx in -1 0 1; do
        for dz in -1 0 1; do
            got=$(ctl block $((0 + dx)) $((100 + dy)) $((60 + dz)) | jq -r '.block // empty')
            if [ "$got" != "powah:reactor_starter" ]; then
                echo "  volume ($dx,$dy,$dz) = $got"
                volume_ok=0
            fi
        done
    done
done
[ "$volume_ok" = 1 ] || fail "the built volume is not 36 powah:reactor_starter blocks"
top_state=$(ctl block 0 103 60 | jq -r '.state // empty')
echo "  top part state: $top_state"
case "$top_state" in *lit=false*) ;; *) fail "the top part is not a lit=false part: $top_state" ;; esac
core_state=$(ctl block 0 100 60 | jq -r '.state // empty')
case "$core_state" in *lit=true*) ;; *) fail "the core is not lit=true: $core_state" ;; esac

echo "== slice 25: the fuel chain — mine an ore, smelt its raw into uraninite =="
ctl command "gamemode survival @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
ctl select 1 >/dev/null
ctl wait 4
ctl command "setblock 20 100 60 powah:uraninite_ore" >/dev/null
ctl wait 4
ctl command "tp @s 20.5 100 57.5" >/dev/null
ctl wait 6
ctl look-at-block 20 100 60 >/dev/null || true
broken=$(ctl break 20 100 60 2>&1) || true
echo "  ore break: $(jq -c '{block, drops}' <<<"$broken" 2>/dev/null || echo "$broken")"
[ "$(jq -r '.block' <<<"$broken")" = "minecraft:air" ] || fail "the ore did not break: $broken"
got_raw=$(jq -r '.drops["powah:uraninite_raw"] // 0' <<<"$broken")
[ "$got_raw" = 2 ] || fail "the regular ore dropped $got_raw raw, want 2"
ctl command "gamemode creative @s" >/dev/null
ctl command "setblock 22 100 60 minecraft:furnace" >/dev/null
ctl wait 4
ctl command "item replace block 22 100 60 container.0 with powah:uraninite_raw 1" >/dev/null
ctl command "item replace block 22 100 60 container.1 with minecraft:coal 1" >/dev/null
ctl wait 20
smelted=$(ctl command "data get block 22 100 60 Items" | jq -r '[.chat[]?] | join(" ")')
for _ in $(seq 1 40); do
    case "$smelted" in *'id: "powah:uraninite"'*) break ;; esac
    ctl wait 10
    smelted=$(ctl command "data get block 22 100 60 Items" | jq -r '[.chat[]?] | join(" ")')
done
echo "  furnace output: $smelted"
case "$smelted" in
    *powah:uraninite*) ;;
    *) fail "raw uraninite did not smelt into powah:uraninite: $smelted" ;;
esac

echo "== slice 25: one uraninite aboard, FE at the mirrored jar rate =="
ctl command "item replace block 0 100 60 container.1 with powah:uraninite 1" >/dev/null
ctl wait 10
loaded=$(info 0 100 60)
for _ in $(seq 1 10); do
    case "$loaded" in *"fuelitem empty"*) break ;; esac
    ctl wait 10
    loaded=$(info 0 100 60)
done
echo "  fuel loaded: $loaded"
case "$loaded" in *"fuelitem empty"*) ;; *) fail "the uraninite never left the fuel slot: $loaded" ;; esac
ctl wait 300
snap1=$(info 0 100 60)
ctl wait 100
snap2=$(info 0 100 60)
echo "  snap1: $snap1"
echo "  snap2: $snap2"
dt=$(( $(time_of "$snap2") - $(time_of "$snap1") ))
e1=$(energy_of "$snap1"); e2=$(energy_of "$snap2")
et1=$(field_num eticks "$snap1"); et2=$(field_num eticks "$snap2")
read exp_e exp_fuel <<<"$(mirror_window "$snap1" "$dt" 0 0)"
f2=$(sed -nE 's/.*fuel ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$snap2")
echo "  window: energy $e1 -> $e2 over dt=$dt (mirror $exp_e), fuel milli -> $f2 (mirror $exp_fuel), eticks $et1->$et2"
[ $((et2 - et1)) -eq "$dt" ] || fail "entity ticks and game clocks disagree: $et1->$et2 over dt=$dt"
if [ "$SELFTEST" = reactor ]; then
    [ "$e2" = 0 ] ||
        fail "SELFTEST flipped: the fuelled reactor made $e2 FE, as it should"
else
    [ "$e2" = "$exp_e" ] ||
        fail "the reactor did not make the mirrored jar FE: $e1 -> $e2 over $dt ticks (mirror $exp_e)"
    [ $(( f2 > exp_fuel ? f2 - exp_fuel : exp_fuel - f2 )) -le 2 ] ||
        fail "the reactor fuel spend disagrees with the mirror: milli $f2 vs $exp_fuel"
    empty_now=$(info 8 100 60)
    [ "$(energy_of "$empty_now")" = 0 ] ||
        fail "the empty reactor beside it made FE: $empty_now"
fi

echo "== slice 25: coolant differential — water and packed ice divide the temperature by 9 =="
ctl command "item replace block 0 100 60 container.1 with powah:uraninite 1" >/dev/null
ctl command "item replace block 0 100 60 container.4 with minecraft:packed_ice 1" >/dev/null
ctl wait 10
click_north minecraft:water_bucket 0 100 59
for _ in $(seq 1 20); do
    line=$(info 0 100 60)
    case "$line" in *"fluid minecraft:water"*fuelitem\ empty*"soliditem empty"*) break ;; esac
    ctl wait 15
done
echo "  coolant aboard: $line"
case "$line" in *"fuelitem empty"*) ;; *) fail "the second uraninite never loaded: $line" ;; esac
case "$line" in *"soliditem empty"*) ;; *) fail "the packed ice never loaded: $line" ;; esac
case "$line" in *"fluid minecraft:water 1000 mB"*) ;; *) fail "the core tank does not hold its bucket of water: $line" ;; esac
for _ in $(seq 1 40); do
    line=$(info 0 100 60)
    temp_now=$(temp_of "$line")
    [ "$temp_now" -ge 77000 ] && [ "$temp_now" -le 80000 ] && break
    ctl wait 25
done
echo "  cooled: $line"
[ "$temp_now" -ge 77000 ] && [ "$temp_now" -le 80000 ] ||
    fail "the cooled reactor temperature did not settle at 700/9: $line"
ctl wait 60
csnap1=$(info 0 100 60)
ctl wait 100
csnap2=$(info 0 100 60)
echo "  csnap1: $csnap1"
echo "  csnap2: $csnap2"
cdt=$(( $(time_of "$csnap2") - $(time_of "$csnap1") ))
ce1=$(energy_of "$csnap1"); ce2=$(energy_of "$csnap2")
read cexp_e cexp_fuel <<<"$(mirror_window "$csnap1" "$cdt" 1 0)"
cf2=$(sed -nE 's/.*fuel ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$csnap2")
echo "  coolant window: energy $ce1 -> $ce2 over dt=$cdt (mirror $cexp_e), fuel milli -> $cf2 (mirror $cexp_fuel)"
if [ "$SELFTEST" != reactor ]; then
    [ "$ce2" = "$cexp_e" ] ||
        fail "the cooled reactor did not make the mirrored FE: $ce1 -> $ce2 over $cdt ticks (mirror $cexp_e)"
    [ $(( cf2 > cexp_fuel ? cf2 - cexp_fuel : cexp_fuel - cf2 )) -le 2 ] ||
        fail "the cooled fuel spend disagrees with the mirror: milli $cf2 vs $cexp_fuel"
fi

echo "== slice 27: coal in slot 2 removes the 1.2 divisor, draining 1/tick =="
# One more uraninite aboard first (the coolant phase's own precedent): the
# carbon/redstone polls below burn hundreds of ticks on a loaded box, and
# the leg's extractor tail needs the reactor still producing at its end.
# The windows derive from their snapshots either way, so the aboard fuel
# count changes nothing asserted here.
ctl command "item replace block 0 100 60 container.1 with powah:uraninite 1" >/dev/null
ctl command "item replace block 0 100 60 container.2 with minecraft:coal 1" >/dev/null
ctl wait 10
ksnap1=$(info 0 100 60)
echo "  carbon aboard: $ksnap1"
case "$ksnap1" in *"carbonitem empty"*) ;; *) fail "the coal never left the carbon slot: $ksnap1" ;; esac
case "$ksnap1" in *"ctemp 180,"*) ;; *) fail "the carbon temperature contribution is not 180: $ksnap1" ;; esac
case "$ksnap1" in *"fuelitem empty"*) ;; *) fail "the added uraninite never loaded: $ksnap1" ;; esac
ctl wait 80
ksnap2=$(info 0 100 60)
echo "  ksnap1: $ksnap1"
echo "  ksnap2: $ksnap2"
kdt=$(( $(time_of "$ksnap2") - $(time_of "$ksnap1") ))
ke1=$(energy_of "$ksnap1"); ke2=$(energy_of "$ksnap2")
ket1=$(field_num eticks "$ksnap1"); ket2=$(field_num eticks "$ksnap2")
read kexp_e kexp_fuel <<<"$(mirror_window "$ksnap1" "$kdt" 1 0)"
kf2=$(sed -nE 's/.*fuel ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$ksnap2")
kc1=$(sed -nE 's/.*carbon ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$ksnap1")
kc2=$(sed -nE 's/.*carbon ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$ksnap2")
echo "  carbon window: energy $ke1 -> $ke2 over dt=$kdt (mirror $kexp_e), fuel milli -> $kf2 (mirror $kexp_fuel), carbon milli $kc1 -> $kc2, eticks $ket1->$ket2"
[ $((ket2 - ket1)) -eq "$kdt" ] || fail "entity ticks and game clocks disagree: $ket1->$ket2 over dt=$kdt"
[ $(( kc1 - kc2 )) -eq $(( kdt * 1000 )) ] ||
    fail "the carbon ticker did not drain 1 a generating tick: $kc1 -> $kc2 milli over dt=$kdt"
if [ "$SELFTEST" = reactor-carbon ]; then
    [ "$ke2" = 0 ] ||
        fail "SELFTEST flipped: the carbon-fed reactor made $ke2 FE over the window, as it should (mirror $kexp_e)"
else
    [ "$ke2" = "$kexp_e" ] ||
        fail "the carbon-fed reactor did not make the mirrored FE (1.2 divisor removed): $ke1 -> $ke2 over $kdt ticks (mirror $kexp_e)"
    [ $(( kf2 > kexp_fuel ? kf2 - kexp_fuel : kexp_fuel - kf2 )) -le 2 ] ||
        fail "the carbon-fed fuel spend disagrees with the mirror: milli $kf2 vs $kexp_fuel"
fi

echo "== slice 27: a redstone block in slot 3 removes the 1.4 divisor (rtemp 120, fuel at x1.4) =="
ctl command "item replace block 0 100 60 container.3 with minecraft:redstone_block 1" >/dev/null
ctl wait 10
rsnap1=$(info 0 100 60)
echo "  redstone aboard: $rsnap1"
case "$rsnap1" in *"redstoneitem empty"*) ;; *) fail "the redstone block never left slot 3: $rsnap1" ;; esac
case "$rsnap1" in *"rtemp 120,"*) ;; *) fail "the redstone temperature contribution is not 120: $rsnap1" ;; esac
case "$rsnap1" in *"/162000,"*) ;; *) fail "the redstone ticker is not the block's 162 mains: $rsnap1" ;; esac
case "$rsnap1" in *"ctemp 180,"*) ;; *) fail "the carbon contribution left before the redstone window: $rsnap1" ;; esac
ctl wait 80
rsnap2=$(info 0 100 60)
echo "  rsnap1: $rsnap1"
echo "  rsnap2: $rsnap2"
rdt=$(( $(time_of "$rsnap2") - $(time_of "$rsnap1") ))
re1=$(energy_of "$rsnap1"); re2=$(energy_of "$rsnap2")
ret1=$(field_num eticks "$rsnap1"); ret2=$(field_num eticks "$rsnap2")
read rexp_e rexp_fuel <<<"$(mirror_window "$rsnap1" "$rdt" 1 0)"
rf2=$(sed -nE 's/.*fuel ([0-9]+)\/[0-9]+,.*/\1/p' <<<"$rsnap2")
rrtemp=$(field_num rtemp "$rsnap1")
echo "  redstone window: energy $re1 -> $re2 over dt=$rdt (mirror $rexp_e), fuel milli -> $rf2 (mirror $rexp_fuel), rtemp $rrtemp, eticks $ret1->$ret2"
[ $((ret2 - ret1)) -eq "$rdt" ] || fail "entity ticks and game clocks disagree: $ret1->$ret2 over dt=$rdt"
[ "$rrtemp" = 120 ] || fail "the redstone temperature left 120 inside the window: $rsnap1"
if [ "$SELFTEST" != reactor-carbon ]; then
    [ "$re2" = "$rexp_e" ] ||
        fail "the redstone-fed reactor did not make the mirrored FE (1.4 divisor removed): $re1 -> $re2 over $rdt ticks (mirror $rexp_e)"
    [ $(( rf2 > rexp_fuel ? rf2 - rexp_fuel : rexp_fuel - rf2 )) -le 2 ] ||
        fail "the redstone fuel spend disagrees with the mirror (x1.4 consumption): milli $rf2 vs $rexp_fuel"
fi

echo "== slice 25: FE leaves through the extractor faces =="
ctl command "setblock 2 100 60 powah:energy_cell_starter" >/dev/null
ctl wait 120
cell_line=$(info 2 100 60)
echo "  east cell: $cell_line"
[ "$(energy_of "$cell_line")" -gt 0 ] ||
    fail "the cell two blocks east received nothing from the reactor: $cell_line"
ctl command "setblock -2 100 60 powah:energy_cable_starter" >/dev/null
ctl command "setblock -3 100 60 powah:energy_cell_starter" >/dev/null
ctl wait 120
cell2_line=$(info -3 100 60)
echo "  west cell through the cable: $cell2_line"
[ "$(energy_of "$cell2_line")" -gt 0 ] ||
    fail "the cell past the west cable received nothing: $cell2_line"

echo "== slice 25: every tier reads its own capacity and transfer =="
tier_x=0
for spec in starter:250000:1000 basic:1000000:4000 hardened:2500000:10000 blazing:10000000:40000 \
    niotic:25000000:100000 spirited:100000000:400000 nitro:500000000:2000000; do
    tier=${spec%%:*}
    rest=${spec#*:}
    cap=${rest%%:*}
    rate=${rest##*:}
    ctl command "setblock $tier_x 100 66 powah:reactor_$tier" >/dev/null
    ctl wait 6
    line=$(info "$tier_x" 100 66)
    echo "  $tier: $line"
    case "$line" in
        *": 0/$cap FE"*) ;;
        *) fail "reactor_$tier did not read 0/$cap FE: $line" ;;
    esac
    case "$line" in
        *", $rate FE/t a side"*) ;;
        *) fail "reactor_$tier did not read $rate FE/t a side: $line" ;;
    esac
    tier_x=$((tier_x + 5))
done

echo "== slice 25: every carried reactor recipe crafts in a real table =="
ctl command "setblock 5 100 70 minecraft:crafting_table" >/dev/null
ctl wait 4
CRAFT_ONLY=reactor SELFTEST=0 python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 5 100 70 \
    || fail "the reactor recipe check failed: each must craft its id and count and consume its ingredients"

echo "== slice 25: an obstructed build demolishes itself and refunds 36 =="
ctl command "tp @s 16.5 100 52.5" >/dev/null
ctl command "setblock 16 102 60 minecraft:stone" >/dev/null
ctl command "setblock 16 100 60 powah:reactor_starter" >/dev/null
ctl wait 6
demolished=""
for _ in $(seq 1 40); do
    now=$(ctl block 16 100 60 | jq -r '.block // empty')
    [ "$now" != "powah:reactor_starter" ] && { demolished=1; break; }
    ctl wait 20
done
echo "  obstructed core now: $now"
[ -n "$demolished" ] || fail "the obstructed reactor did not demolish itself"
for spot in "15 100 59" "17 103 61" "16 101 60"; do
    got=$(ctl block $spot | jq -r '.block // empty')
    [ "$got" = "minecraft:air" ] || fail "demolish left $got at $spot"
done
ctl wait 20
dropped=$(ctl entities 40 item |
    jq '[.entities[] | select(.item.item == "powah:reactor_starter" and ((.pos[0]-16.5)*(.pos[0]-16.5)+(.pos[2]-60.5)*(.pos[2]-60.5)) <= 16) | .item.count] | add // 0')
echo "  demolish drop count near the core: $dropped"
[ "$dropped" = 36 ] || fail "the obstructed demolish refunded $dropped blocks, want 36"

echo "== slice 25: breaking one part demolishes the built reactor =="
ctl command "setblock 1 103 61 minecraft:air" >/dev/null
ctl wait 80
now=$(ctl block 0 100 60 | jq -r '.block // empty')
echo "  main core after the part break: $now"
[ "$now" = "minecraft:air" ] || fail "the core still stands after its part broke: $now"
for spot in "-1 100 59" "0 102 60" "1 100 61"; do
    got=$(ctl block $spot | jq -r '.block // empty')
    [ "$got" = "minecraft:air" ] || fail "the demolished volume left $got at $spot"
done
ctl wait 20
dropped=$(ctl entities 40 item |
    jq '[.entities[] | select(.item.item == "powah:reactor_starter" and ((.pos[0]-0.5)*(.pos[0]-0.5)+(.pos[2]-60.5)*(.pos[2]-60.5)) <= 16) | .item.count] | add // 0')
echo "  part-break drop count near the core: $dropped"
[ "$dropped" = 35 ] || fail "the part-break demolish refunded $dropped blocks, want 35"

echo "PASS: the starter reactor built its 3x4x3 volume, one ore-derived uraninite made FE at exactly the mirrored jar rate with the empty reactor beside it at 0, water and packed ice raised the rate to the mirrored cooled figure, coal in slot 2 drained 1/tick and removed the 1.2 divisor (mirrored window exact), a redstone block in slot 3 stood at rtemp 120, removed the 1.4 divisor and spent fuel at x1.4 (mirrored window exact), FE left east into a cell and west through a cable into a second cell, all seven tiers read their capacity and transfer, all seven recipes crafted x4, an obstructed build refunded 36 and a broken part demolished the reactor refunding 35"
