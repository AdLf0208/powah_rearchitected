#!/usr/bin/env bash
# Bounded in-game leg for slice 31 (the four crystal storage blocks).
# The headline assertions, stated before playing, per block
# (`powah:energized_steel_block`, `powah:niotic_crystal_block`,
# `powah:spirited_crystal_block`, `powah:nitro_crystal_block`):
#
#   * the unmodded control game refuses a block id (parsed reply) right
#     after launch and this leg fails there;
#   * nine of the block's material craft one block in a real table
#     (`craft_check.py` parses the result slot x1 and asserts all nine
#     ingredients were consumed; the shell re-reads the inventory counts);
#   * the crafted block places from the hand and `ctl block` reads its id
#     back parsed, and `#minecraft:mineable/pickaxe` matches it in game;
#   * survival + iron pickaxe mines it for itself x1 (parsed drops);
#   * one block crafts back to nine of the material in a real table
#     (parsed output, block consumed).
#   * SELFTEST=crystal-blocks inverts the first block's readback -> EXIT:1.
# Every leg prints EXIT:<status> from its cleanup trap (check-e2e-logs --strict).
#
#   GAME=<powah game> CTL=<ctl> RES=<prepared 26.3> E2E_TMP=<scratch root> tools/e2e-crystalblocks.sh
#   LAUNCH_GAME=$CONTROL_GAME ... tools/e2e-crystalblocks.sh   # negative leg
#   SELFTEST=crystal-blocks ... tools/e2e-crystalblocks.sh     # must end FAIL + EXIT:1
set -uo pipefail

CTL=${CTL:?horizon-ctl is required}
GAME=${GAME:?a launcher-built game carrying powah is required}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
E2E_TMP=${E2E_TMP:?E2E_TMP must be set (never /tmp)}
case "$E2E_TMP" in /tmp) echo "E2E_TMP must not be /tmp" >&2; exit 1 ;; esac
SELFTEST=${SELFTEST:-0}
LAUNCH_GAME=${LAUNCH_GAME:-$GAME}
SOCK=${SOCK:-$E2E_TMP/powah-crystalblocks.sock}
WORLD=PowahCrystalBlocksE2E
SEED=20261211
PORT=$(cd "$(dirname "$0")/.." && pwd)

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing game: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "$E2E_TMP/powah-crystalblocks-home.XXXXXX")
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

cd "$SCRATCH"
echo "  launch: $(basename "$LAUNCH_GAME") seed=$SEED (E2E_TMP=$E2E_TMP)"
ctl launch --game "$LAUNCH_GAME" --world "$WORLD" --seed $SEED \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40

# Control probe: a crystal block id must be unknown without the package, and
# known (placeable, then cleared) with it. Runs before every other section
# so the control leg states this refusal first.
probe=$(ctl command "setblock 44 100 64 powah:energized_steel_block")
echo "  setblock powah:energized_steel_block probe -> $probe"
if [ "$LAUNCH_GAME" != "$GAME" ]; then
    case "$probe" in
        *"Unknown block"*|*"unknown block"*|*"error"*)
            echo "  control: the unmodded game refuses powah:energized_steel_block (parsed reply above)" ;;
        *) fail "the control game knew powah:energized_steel_block, so the block did not come from this package: $probe" ;;
    esac
    fail "control leg: powah:energized_steel_block is unknown without the package, as it should be (parsed refusal above)"
fi
ctl command "setblock 44 100 64 minecraft:air" >/dev/null
ctl wait 4

echo "== slice 31: the four crystal storage blocks (9 material -> 1 block -> 9 material) =="
ctl command "fill 40 99 56 50 99 70 minecraft:stone" >/dev/null
ctl command "fill 40 100 56 50 102 70 minecraft:air" >/dev/null
ctl wait 4

first=1
for spec in \
    "powah:energized_steel_block powah:steel_energized -> 9 energized steel" \
    "powah:niotic_crystal_block powah:crystal_niotic -> 9 niotic crystals" \
    "powah:spirited_crystal_block powah:crystal_spirited -> 9 spirited crystals" \
    "powah:nitro_crystal_block powah:crystal_nitro -> 9 nitro crystals"; do
    block=${spec%% *}
    rest=${spec#* }
    material=${rest%% *}
    back_filter=${rest#* }
    echo "-- $block (material $material) --"

    # 9-to-1 craft in a real table: craft_check parses the result slot
    # (<block> x1) and asserts all nine ingredients were consumed.
    SELFTEST=0 CRAFT_ONLY="$block" CRAFT_SKIP_CONTROLS=1 \
        python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 44 100 60 ||
        fail "the 9-to-1 crafting leg for $block failed (output x1, nine consumed)"
    ctl command "setblock 44 100 60 minecraft:air" >/dev/null
    ctl wait 6
    have=$(inv_count "$block")
    echo "  inventory $block after the craft: $have ($material: $(inv_count "$material"))"
    [ "$have" = 1 ] || fail "nine $material left $have $block in the inventory, want 1"
    [ "$(inv_count "$material")" = 0 ] ||
        fail "the craft left $(inv_count "$material") $material, want 0 (nine consumed)"

    # Place the crafted block from the hand and read it back by id.
    ctl command "fill 44 100 62 44 100 62 minecraft:air" >/dev/null
    placed=0
    for _ in 1 2 3; do
        ctl command "gamemode creative @s" >/dev/null
        ctl tp 44.5 100 64.5 >/dev/null
        ctl wait 6
        ctl place 44 100 62 --item "$block" >/dev/null 2>&1 || true
        ctl wait 8
        here=$(ctl block 44 100 62 | jq -r '.block // empty')
        echo "  hand-place attempt: block(44,100,62) = $here"
        [ "$here" = "$block" ] && { placed=1; break; }
        ctl wait 10
    done
    [ "$placed" = 1 ] || fail "the crafted $block did not place at 44,100,62"
    here=$(ctl block 44 100 62 | jq -r '.block // empty')
    echo "  ctl block(44,100,62) readback: $here"
    if [ "$SELFTEST" = crystal-blocks ] && [ "$first" = 1 ]; then
        [ "$here" != "$block" ] ||
            fail "SELFTEST flipped: $block read back as '$here' at 44,100,62, as it should (want not $block)"
    fi
    first=0
    [ "$here" = "$block" ] || fail "placed $block read back as '$here', want $block"
    tag_reply=$(ctl command "execute if block 44 100 62 #minecraft:mineable/pickaxe")
    echo "  tag #minecraft:mineable/pickaxe on the placed block -> $tag_reply"
    case "$tag_reply" in
        *'"Test passed"'*) ;;
        *) fail "the placed $block is not in #minecraft:mineable/pickaxe: $tag_reply" ;;
    esac

    # Mine it in survival with an iron pickaxe: it drops itself, exactly one.
    ctl command "gamemode survival @s" >/dev/null
    ctl command "clear @s" >/dev/null
    ctl command "item replace entity @s hotbar.0 with minecraft:iron_pickaxe" >/dev/null
    ctl select 1 >/dev/null
    ctl wait 4
    ctl command "fill 44 100 59 44 102 61 minecraft:air" >/dev/null
    ctl command "tp @s 44.5 100 59.5" >/dev/null
    ctl wait 6
    echo "  look-at-block: $(ctl look-at-block 44 100 62)"
    broken=$(ctl break 44 100 62 2>&1) || true
    echo "  break: $broken"
    echo "$broken" | jq -c --arg b "$block" '{scenario:"crystal-block-mine", block:$b, drops}'
    [ "$(jq -r '.block' <<<"$broken")" = "minecraft:air" ] ||
        fail "the $block at 44,100,62 did not break: $broken"
    mined=$(jq -r --arg b "$block" '.drops[$b] // 0' <<<"$broken")
    [ "$mined" = 1 ] ||
        fail "mining the $block with an iron pickaxe dropped $mined, want itself x1"

    # Craft the block back: one block returns nine of its material, parsed.
    SELFTEST=0 CRAFT_ONLY="$back_filter" CRAFT_SKIP_CONTROLS=1 \
        python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" 44 100 60 ||
        fail "the 1-to-9 crafting leg for $block failed"
    ctl command "setblock 44 100 60 minecraft:air" >/dev/null
    ctl wait 6
    back=$(inv_count "$material")
    echo "  inventory $material after crafting back: $back ($block: $(inv_count "$block"))"
    [ "$back" = 9 ] || fail "one $block crafted back to $back $material, want 9"
    [ "$(inv_count "$block")" = 0 ] ||
        fail "the craft-back left $(inv_count "$block") $block, want 0"
done

echo "PASS: each crystal storage block (energized_steel_block, niotic_crystal_block, spirited_crystal_block, nitro_crystal_block) crafted 9-to-1 in a real table (output x1 parsed, nine consumed), placed from the hand and read back by id in #minecraft:mineable/pickaxe, was mined in survival with an iron pickaxe for itself x1 parsed, and crafted back 1-to-9 (nine parsed); the unmodded control refuses the block id"
