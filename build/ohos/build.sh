#!/usr/bin/env bash
# Build the unsigned PC HAP. Keep generated resources, native libraries
# and the Hvigor project cache outside the checkout.
set -euo pipefail
out=${1:-"${TMPDIR:-/tmp}/magpie-unsigned.hap"}
if [[ "$out" != /* ]]; then out="$PWD/$out"; fi
cd "$(dirname "$0")/../.."
: "${DEVECO_SDK_HOME:?Set DEVECO_SDK_HOME to the HarmonyOS SDK directory containing default}"
: "${OHOS_GO_ROOT:?Set OHOS_GO_ROOT to the Go distribution with the openharmony target}"
work=$(mktemp -d "${TMPDIR:-/tmp}/magpie-hap.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
stage="$work/project"
mkdir "$stage"
cp -R build/ohos/{AppScope,entry,hvigor,build-profile.json5,hvigorfile.ts,oh-package.json5} "$stage/"
libs="$stage/entry/libs/arm64-v8a"
mkdir -p "$libs" "$stage/AppScope/resources/base/media" "$stage/entry/src/main/resources/base/media"
cp internal/gui/icon-1024.png "$stage/AppScope/resources/base/media/magpie.png"
cp internal/gui/tray.png "$stage/entry/src/main/resources/base/media/tray.png"

export OHOS_NDK_HOME="$DEVECO_SDK_HOME/default/openharmony/native"
llvm="$OHOS_NDK_HOME/llvm/bin"
tools="$DEVECO_SDK_HOME/default/openharmony/toolchains"
node build/ohos/assets.cjs "$work"
node --check "$work/app.js"
node --check "$work/plugins.js"
node --check "$work/plugininstalled.js"
python3 build/ohos/bun.py "$work"
# The HNP version also determines its installation path in the app sandbox.
version=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).app.versionName' "$stage/AppScope/app.json5")
[[ "$version" =~ ^[0-9]+(\.[0-9]+){2,3}$ ]] || { echo "Invalid app versionName" >&2; exit 1; }
GOOS=openharmony GOARCH=arm64 CGO_ENABLED=1 GOTOOLCHAIN=local \
  CC="$OHOS_GO_ROOT/ohos-scripts/cc-arm64" CXX="$OHOS_GO_ROOT/ohos-scripts/cxx-arm64" AR="$llvm/llvm-ar" \
  "$OHOS_GO_ROOT/bin/go" build -mod=readonly -overlay="$work/overlay.json" -tags nogui,magpie_hap -trimpath -buildvcs=false \
    -buildmode=pie -ldflags="-s -w -X main.version=$version -X github.com/yetone/magpie/internal/update.bundleManager=HarmonyOS" \
    -o "$work/magpie/bin/magpie" .
hnp="$work/hnp/arm64-v8a"
mkdir -p "$hnp"
"$tools/hnpcli" pack -i "$work/magpie" -o "$hnp" -n magpie -v "$version"
"$llvm/clang" --target=aarch64-linux-ohos --sysroot="$OHOS_NDK_HOME/sysroot" \
  -O2 -fPIC -Wall -Werror -shared -Wl,-z,defs -Wl,-soname,liblauncher.so \
  -DMAGPIE_GATEWAY="\"/data/app/magpie.org/magpie_${version}/bin/magpie\"" \
  build/ohos/entry/src/main/cpp/launcher.c -lace_napi.z -lhilog_ndk.z -o "$libs/liblauncher.so"

cd "$stage"
ohpm install --all
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
# Hvigor emits the HNP declaration but omits the package. Supply it to
# the SDK packer alongside the compiled ArkTS, resources and launcher.
raw="$work/compiled"
unzip -q entry/build/default/outputs/default/entry-default-unsigned.hap -d "$raw"
hap="$work/magpie-unsigned.hap"
java -jar "$tools/lib/app_packing_tool.jar" --mode hap --json-path "$raw/module.json" \
  --resources-path "$raw/resources" --lib-path "$raw/libs" --index-path "$raw/resources.index" \
  --ets-path "$raw/ets" --pack-info-path "$raw/pack.info" --pkg-context-path "$raw/pkgContextInfo.json" \
  --hnp-path "$work/hnp" --out-path "$hap"
unzip -p "$hap" libs/arm64-v8a/liblauncher.so | cmp - "$libs/liblauncher.so"
unzip -p "$hap" hnp/arm64-v8a/magpie.hnp | cmp - "$hnp/magpie.hnp"
for file in magpie bun muslbin libstdc++.so.6; do
  unzip -p "$hnp/magpie.hnp" "magpie/bin/$file" | cmp - "$work/magpie/bin/$file"
done
cp "$hap" "$out"
echo "$out"
