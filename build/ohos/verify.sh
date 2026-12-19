#!/usr/bin/env bash
# Run the upstream contracts that a HarmonyOS release depends on.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${OHOS_GO_ROOT:?Set OHOS_GO_ROOT to the OpenHarmony Go distribution}"
work=$(mktemp -d "${TMPDIR:-/tmp}/magpie-check.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
tests=(
  TestFetchUnionsProtocolLists TestSaveGroupWeights TestGatewayKeyNamesAFoundGroupLikeItsVendor
  TestGatewayKeyModelPatternHoldsEveryRoute TestGatewayKeyAliasRenamesAModel
  TestUpstreamNameReachesTheVendorOnly TestMemberStreamNamedInPieces TestGroupFailsOverAModelWithNoProvider
  TestRoundTrip TestBackupImportKeepsGatewayKeysHere TestBackupLibraryRoundTrip TestAutoBackupRoutes
  TestHostStreamHeadChunksFinal TestFetchStreamsHeadChunksFinal TestBunTargetForMusl TestBunDefaultSums
  TestMinBunIsBunVersion TestBunTarget TestFailSaysBunUnstartable TestBunSaidIsTranslated
  TestPluginsPickerWhereItCan TestUpdatePackagedLeavesItToTheManager TestTrayMenuLabels
  TestWebGuard TestRemoteNotOnBrowserPages TestCoreScriptBudget TestKeep TestKeepDisplay TestWant
)
pattern=$(IFS='|'; echo "${tests[*]}")
GOTOOLCHAIN=local "$OHOS_GO_ROOT/bin/go" test -mod=readonly -count=1 -v -run "^($pattern)$" \
  ./internal/{settings,provider,gateway,plugin,gui,awake} | tee "$work/results"
# go test returns success for skipped and renamed tests too.
for test in "${tests[@]}"; do
  grep -q "^--- PASS: $test " "$work/results" || { echo "Missing or skipped: $test" >&2; exit 1; }
done
node --test internal/gui/tests/{nav-timeout,i18n-keys,i18n-en-no-cjk}.test.cjs
