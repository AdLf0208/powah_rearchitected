#!/usr/bin/env bash
# Build and export the TWO-package game the slice-38 uranium-energizing leg
# needs: `powah` (this port, delivered 0.2.38 package) + `mekanism` (the
# sibling, delivered package), so the energizing orb can be proven against
# the sibling's `mekanism:ingot_uranium` in `c:ingots/uranium` in one game.
#
# Why not `--dev-mod`? Measured at this pin (2026-12-14, slice 38 probe):
# `content_packages_read` selects a dev package only when
# `!package.is_native()` (crates/horizon-mod-package/src/selection.rs:46),
# so a native `.hmod` handed to `--dev-mod` contributes neither content nor
# code — `ctl give mekanism:ingot_uranium` answered "unknown item" in the
# powah game with mekanism as --dev-mod (kept probe log in evidence). The
# launcher's answer for two native packages is one build carrying both:
# `native-build FOLDER` accepts "a mod folder, or a folder of them"
# (docs/launcher-commands.md, native-build). Pattern:
# `ports/mekanismtools/tools/build-two-mod.sh`.
#
# The bundle is assembled from the two DELIVERED `.hmod` files (unzip), not
# from either port's source tree: `ports/mekanism` is read-only for this
# slice, and its delivered bytes are exactly what gets loaded. Both zip
# sha256s are printed before the build; the mekanism sha is also recorded
# in `$BUNDLE/MEK-SHA256.txt` so the e2e leg can fail loudly if the sibling
# package moved after the bundle was built (rebuild then).
#
#   build-two-mod.sh            # build + export, then print the e2e environment
#   build-two-mod.sh env        # print the environment of the last export
#   build-two-mod.sh rebuild    # force a fresh launcher build
#
# Nothing is written outside `$BUNDLE` (under the e2e cache root, never /tmp)
# and `~/.cache/horizon-e2e/`; both ports are only read. Local launcher
# build, the slices 25-37 form.
#
# Hosted note (dryiceaudit, 2026-12-15): the PRIMARY co-install route is
# the hosted bundle step in the Tier G workflow (reverify43 pattern:
# released sibling asset sha-verified, template launcher native-builds
# the unzipped folder). This local form is kept refreshed (pin
# 7ec3f5b, launcher 0.2.110) for direct use only; it is not called by
# any hosted workflow.
set -euo pipefail

CAMPAIGN=${CAMPAIGN:-/home/adlf/Desktop/all_the_mods_10_rust_rewrite}
PIN=7ec3f5b46c2cd06bff377e8080bffef3e7edff19
MIXINS=e59da9094f0c2fdda6c627fe9eff22dec6a906f0
PIN8=${PIN:0:7}
NAME=powah-two-mod
E2E_ROOT=${HORIZON_E2E_ROOT:-$HOME/.cache/horizon-e2e}
BUNDLE=${BUNDLE:-$E2E_ROOT/scratch/$NAME-bundle}
OUT=$E2E_ROOT/$PIN8/$NAME
CONTROL=$E2E_ROOT/$PIN8/control
POWAH_ONLY=$E2E_ROOT/$PIN8/powah
LAUNCHER=$CAMPAIGN/ports/_shared/bin/launcher-0.2.110/horizon-launcher
VERSIONS=$E2E_ROOT/root/data/horizon-launcher/versions
TAG_NIGHTLY=nightly-2026-12-13-$PIN8
RES=$VERSIONS/$TAG_NIGHTLY/.local/horizon-client/26.3

# mod-id -> delivered package (mekanism is sibling read-only: zip only)
declare -A PKG=(
    [powah]="$CAMPAIGN/ports/powah/powah.hmod"
    [mekanism]="$CAMPAIGN/ports/mekanism/mekanism.hmod"
)
MODS="powah mekanism"

launcher() {
    env XDG_DATA_HOME=$E2E_ROOT/root/data XDG_CONFIG_HOME=$E2E_ROOT/root/config \
        HORIZON_SDK_BASE=$CAMPAIGN/ports/_shared/sdk/7ec3f5b/channel \
        HOME=$E2E_ROOT/root/home "$LAUNCHER" "$@"
}

env_block() {
    printf 'export GAME_BOTH=%q\n' "$OUT/horizon-client"
    printf 'export GAME=%q\n' "$POWAH_ONLY/horizon-client"
    printf 'export CTL=%q\n' "$OUT/horizon-ctl"
    printf 'export CONTROL_GAME=%q\n' "$CONTROL/horizon-client"
    printf 'export MEK_HMOD=%q\n' "${PKG[mekanism]}"
    printf 'export BUNDLE_DIR=%q\n' "$BUNDLE"
    printf 'export RES=%q\n' "$RES"
    printf 'export HORIZON_RES=%q\n' "$RES"
    printf 'export E2E_TMP=%q\n' "$E2E_ROOT/scratch"
    printf 'export SOCK=%q\n' "$E2E_ROOT/scratch/powah-e2e.sock"
}

if [ "${1:-build}" = env ]; then
    env_block
    exit 0
fi

[ -x "$LAUNCHER" ] || { echo "missing launcher: $LAUNCHER (run ports/tools/launcher-game.sh ensure)" >&2; exit 1; }
[ -d "$RES" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

for mod in $MODS; do
    pkg=${PKG[$mod]}
    [ -f "$pkg" ] || { echo "missing delivered package: $pkg" >&2; exit 1; }
    echo "$mod delivered: $pkg size=$(stat -c %s "$pkg") sha256=$(sha256sum "$pkg" | cut -d' ' -f1)" >&2
    python3 - "$pkg" "$PIN" "$MIXINS" "$mod" <<'PY' || exit 3
import sys, tomllib, zipfile
pkg, pin, mixins, want_id = sys.argv[1:]
with zipfile.ZipFile(pkg) as z:
    m = tomllib.loads(z.read("horizon-mod.toml").decode())
native = m.get("native") or {}
if m.get("id") != want_id or native.get("horizon") != pin or native.get("mixins") != mixins:
    print(f"{pkg}: id={m.get('id')} horizon={native.get('horizon')} mixins={native.get('mixins')}, "
          f"expected {want_id} {pin} / {mixins}", file=sys.stderr)
    raise SystemExit(1)
print(f"{m.get('id')} {m.get('version')}: {native['horizon'][:7]} / {native['mixins'][:7]} (delivered zip)")
PY
done

if [ "${1:-build}" = rebuild ] || [ ! -x "$OUT/horizon-client" ]; then
    rm -rf "$BUNDLE"
    mkdir -p "$BUNDLE" "$E2E_ROOT/scratch"
    for mod in $MODS; do
        mkdir -p "$BUNDLE/$mod"
        python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "${PKG[$mod]}" "$BUNDLE/$mod"
        echo "extracted delivered ${PKG[$mod]} -> $BUNDLE/$mod ($(find "$BUNDLE/$mod" -type f | wc -l) files)" >&2
    done
    sha256sum "${PKG[mekanism]}" | cut -d' ' -f1 > "$BUNDLE/MEK-SHA256.txt"
    echo "recorded mekanism sha256 $(cat "$BUNDLE/MEK-SHA256.txt") in $BUNDLE/MEK-SHA256.txt" >&2

    before=$(launcher versions --installed --json | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin).get("installed",[])))')
    launcher native-build "$BUNDLE" --instance e2e --trust-native-code --json >&2
    after=$(launcher versions --installed --json | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin).get("installed",[])))')

    tag=""
    for t in $after; do
        case " $before " in *" $t "*) continue ;; esac
        ok=1
        for mod in $MODS; do [ -d "$VERSIONS/$t/horizon-native-mods/$mod" ] || ok=0; done
        [ "$ok" = 1 ] && tag=$t
    done
    if [ -z "$tag" ]; then
        tag=$(ls -1dt "$VERSIONS"/native-$PIN8-* 2>/dev/null | while read -r d; do
            ok=1
            for mod in $MODS; do [ -d "$d/horizon-native-mods/$mod" ] || ok=0; done
            [ "$ok" = 1 ] && { echo "${d##*/}"; break; }
        done)
    fi
    [ -n "$tag" ] || { echo "native-build produced no version carrying both packages" >&2; exit 4; }

    export_one() { # tag outdir
        local t=$1 o=$2 f
        rm -rf "$o"
        mkdir -p "$o"
        for f in "$VERSIONS/$t"/horizon-client "$VERSIONS/$t"/horizon-ctl \
                 "$VERSIONS/$t"/lib*.so "$VERSIONS/$t"/horizon-wasm-std.wasm \
                 "$VERSIONS/$t"/research-lock.json "$VERSIONS/$t"/PLAY.txt; do
            [ -e "$f" ] && { ln -f "$f" "$o/" 2>/dev/null || cp -a "$f" "$o/"; }
        done
        cp -a "$VERSIONS/$t/horizon-native-mods" "$o/"
        [ -f "$VERSIONS/$t/native-mods.json" ] && cp -a "$VERSIONS/$t/native-mods.json" "$o/"
    }

    export_one "$tag" "$OUT"
    [ -x "$CONTROL/horizon-client" ] || export_one "$TAG_NIGHTLY" "$CONTROL"
    echo "exported $tag to $OUT" >&2
    ls -1 "$OUT/horizon-native-mods" >&2
    cat "$OUT/native-mods.json" >&2 2>/dev/null || true
fi
env_block
