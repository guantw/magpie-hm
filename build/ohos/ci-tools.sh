#!/usr/bin/env bash
# Bootstrap an ephemeral macOS ARM64 runner, independent of signing.
set -euo pipefail
: "${RUNNER_TEMP:?}" "${GITHUB_ENV:?}" "${GITHUB_PATH:?}"
[[ $(uname -sm) == 'Darwin arm64' ]]
cd "$RUNNER_TEMP"
mkdir -p ohos-archives
sdk=26.0.0.865
sha=6fd8293cccd2c9b430e019fc7388d4bdd1569c2afae303acc3f0972f640e3383
# The public index supplies a rotating Huawei URL only. Pin both the
# distribution host and the digest independently of the index.
if [[ ! -f ohos-archives/sdk.zip ]]; then
  if [[ -z "${OHOS_CLT_URL:-}" ]]; then
    OHOS_CLT_URL=$(curl -fsSL --retry 3 \
      "https://raw.githubusercontent.com/hhtczengjing/ohos_command_line_tools/master/versions/$sdk.json" |
      jq -er '.platforms["macos-arm64"].downloadUrl')
  fi
  [[ "$OHOS_CLT_URL" == https://contentcenter-vali-drcn.dbankcdn.cn/*/commandline-tools-mac-arm64-"$sdk".zip\?* ]]
  curl -fsS --retry 3 -o ohos-archives/sdk.zip "$OHOS_CLT_URL"
fi
echo "$sha  ohos-archives/sdk.zip" | shasum -a 256 --check -
# Leave room for Go's host and cross-build caches on the hosted runner.
unzip -q ohos-archives/sdk.zip 'command-line-tools/bin/*' 'command-line-tools/hvigor/*' \
  'command-line-tools/ohpm/*' 'command-line-tools/tool/*' 'command-line-tools/sdk/*' \
  -x 'command-line-tools/sdk/default/hms/native/BiSheng/*'
if [[ ! -f ohos-archives/go.tar.gz ]]; then
  curl -fsSL --proto '=https' --retry 3 -o ohos-archives/go.tar.gz \
    https://github.com/openharmony-command-package/go-patch/releases/download/v1.27.3/go1.27.3.darwin-arm64.tar.gz
fi
echo '54d2993af8facd6000db8c39f656bbc7d53098427be233ef260cb5e6f8ca20b0  ohos-archives/go.tar.gz' | shasum -a 256 --check -
tar -xzf ohos-archives/go.tar.gz
test -x command-line-tools/sdk/default/openharmony/toolchains/hnpcli
test -x go/ohos-scripts/cc-arm64
echo "DEVECO_SDK_HOME=$RUNNER_TEMP/command-line-tools/sdk" >> "$GITHUB_ENV"
echo "OHOS_GO_ROOT=$RUNNER_TEMP/go" >> "$GITHUB_ENV"
echo "$RUNNER_TEMP/command-line-tools/bin" >> "$GITHUB_PATH"
echo "$RUNNER_TEMP/go/bin" >> "$GITHUB_PATH"
