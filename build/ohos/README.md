# Magpie for HarmonyOS PC

The ARM64 HAP targets 2-in-1 devices from API 24. The window displays
Magpie's embedded web UI in ArkWeb. It starts the Go gateway from a
private HarmonyOS Native Package (HNP) in the app's ordinary sandbox.
The app requests `ohos.permission.INTERNET`,
`ohos.permission.FILE_ACCESS_PERSIST` and `ohos.permission.RUNNING_LOCK`.
The system grants the idle sleep lock permission without a prompt.
The lock follows the gateway's existing Keep awake setting and releases
for forced sleep. Keeping the screen on applies only while the main
window is in the foreground.
Settings, providers and keys stay in the app's private files directory.
The file permission lets the app remember a backup or plugin folder
selected in the system picker. A one-time export uses a temporary grant.

## Build an unsigned HAP

Use the HarmonyOS 26.0.0 SDK with its matching Hvigor and ohpm on `PATH`,
and the OpenHarmony Go 1.27.3 toolchain with `ohos-scripts/cc-arm64`. The
SDK directory contains `default/openharmony/native`. The Go root contains
`bin/go`. Building the plugin runtime also needs Python 3.9 or later,
curl, tar, patch, GNU make, unzip, the SDK's `hnpcli` and Java for
`app_packing_tool.jar`. From the repository root run

```sh
DEVECO_SDK_HOME=/path/to/sdk OHOS_GO_ROOT=/path/to/go \
  bash build/ohos/build.sh /path/to/magpie-unsigned.hap
```

The script reads `versionName` from `AppScope/app.json5` for the gateway
and the About page, the HNP version and the launcher's path. HarmonyOS
manages updates to the package. The script stages the app outside the
checkout, adds the private HNP to the compiled app with the SDK packer
and checks the launcher and all four HNP binaries against the build
outputs. The HAP needs signing before installation. The bundle name in
AppScope is for development. A local debug Profile must cover the target
device and the requested ACLs.
Do not distribute a device-bound debug HAP as a public installer.

## HarmonyOS channels

Use [HarmonyOS channels](../../.github/workflows/ohos-sync.yml) from
the default branch, `nightly`. The public fork keeps `main` as an upstream
mirror. All builds run on GitHub-hosted macOS ARM64 runners and publish
unsigned HAPs. The [CI setup](ci-tools.sh) pins both download digests.
The optional `OHOS_CLT_URL` variable supplies a Huawei CDN link to the
same SDK if the public index is unavailable.

### Sync upstream workflows

Ordinary updates to `main` use the built-in GitHub token. When the
upstream diff touches `.github/workflows/`, the planner checks that
`main` can fast-forward and passes the upstream commit ID to a separate
job. That job updates only `main` without checking out code. A push with
a personal token can trigger other workflows that watch `main`.

In repository settings, restrict the `ohos-sync` environment to the
`nightly` branch. Add `OHOS_SYNC_TOKEN` as an **environment secret**.
Use a fine-grained personal access token for `guantw/magpie-hm` alone
with **Contents** and **Workflows** set to **Read and write**. Keep the
default read-only Metadata permission. The token itself can write other
branches of this repository. The environment rule limits which runs can
access it.

If the token is missing or expired, renew the environment secret or
fast-forward the mirror manually, then run `nightly` again. The `check`
operation previews the rebase without using the token.

### Channel operations

| Operation | Source and result |
| --- | --- |
| `check` | Preview the rebase in the runner without pushing, building, opening issues or publishing. |
| `notes` | Preview [release notes and the Git review](CHANGESETS.md) from the candidate source without building or creating a draft. |
| `candidate` | Prepare a draft from the selected `weekly-YYYYMMDD` branch head, including fixes. For the first release only, leave the source blank to build `nightly`. |
| `publish` | Publish the approved draft by numeric ID, set Latest and start the new cycle's Nightly in the same run. |
| `nightly` | At 04:17 UTC+8 daily, sync the mirror and rebase the port. Replace the previous pre-release after checking the new download. |
| `weekly` | At 10:17 UTC+8 Saturday, rebuild the latest successful Nightly of this cycle from the past seven days. Retain the dated branch, tag and ordinary release. |

Scheduled builds wait for the first manual publication. Retry a missed
Weekly manually with `weekly` before the next Saturday. If the week has
no eligible Nightly, fix the build and rerun `nightly` first.

### Resume a paused Nightly

Keep Issues enabled. A rebase conflict leaves the published Nightly in
place. While the bot's issue is open, the mirror can advance and `check`
can preview the resolution without publishing.

1. Review the conflicting changes on the fork's `nightly` branch. For
   the **first Nightly after a release**, merge the latest formal release
   tag (`hm-0.1.X.0`) into `nightly` if it is absent from its history.
   Keep the release fixes and pending Nightly changes. A squash or
   cherry-pick loses the ancestry the planner uses to recognize this fix.
2. Integrate the current mirror `main` into `nightly`. For that first
   Nightly use a merge so the release commit stays reachable. For a
   regular daily conflict, rebase the port on the mirror as usual.
   Review the combined diff and run the checks for the affected areas.
3. Push the resolved `nightly` and run `check` on it. After a clean
   preview, close the tracking issue to resume the next scheduled run.
   Leave the mirror, published tags and original Weekly snapshots intact.

### Release a fixed Weekly

1. Pick any retained weekly branch. Add the fixes there, retaining its
   original snapshot as an ancestor. Merge newer upstream changes or
   pick individual fixes as needed. The original Weekly tag stays put.
2. Use `notes` to review the [changesets](CHANGESETS.md) and patch differences.
   Run `candidate` with the same source. The [build](../../.github/workflows/ohos-build.yml)
   runs [compatibility checks](verify.sh), stages the release version,
   and checks the launcher and private HNP. Find the draft and numeric
   ID in the Actions summary. Sign a copy for device use.
3. If fixes are needed, update the branch and make another candidate.
   Review the generated HarmonyOS bullets on GitHub. Edit the draft
   as needed, keeping its hidden metadata and the original unsigned
   asset. Save any edits as a draft.
4. Run `publish` with the approved draft ID. The [release job](release.py)
   checks the commit and asset digest, then publishes that same file.
   The next Nightly starts with the released fixes and reconciles any
   pending adaptations against the retained Weekly snapshot.

### Versions

For cycle X, `0.1.X.0` is the manual release, `0.1.X.1` is the rolling
Nightly and `0.1.X.2` onwards are the successive Weeklies. Each cycle
reserves 10,000 version codes. The first release is `0.1.0.0`, starting
above the existing development code 2. Candidate retries use fresh codes.
The release title and About include build information separately from
the version. Local unsigned builds without channel metadata use AppScope
unchanged.

## Porting rules

Follow the [HarmonyOS maintenance rules](AGENTS.md) for platform changes,
including shared code and workflows. Use the [regression guide](TESTING.md)
to select host checks, package inspections and device scenarios.

## Plugin runtime

The build [packages Bun](bun.py) at the version pinned in
[`internal/plugin/bun.go`](../../internal/plugin/bun.go). It also builds
a private musl loader and links the C++ runtime with separate code and
data segments. The first build downloads the Bun archive, musl source
and two Alpine packages. Set `OHOS_RUNTIME_CACHE` to choose an external
cache directory (default `~/.cache/magpie/ohos`). The build verifies
SHA-256 on both new and cached inputs.

The Plugins page uses the packaged runtime for npm and local plugins.
The folder picker selects a directory. Embedded JS middleware still
runs without Bun. External tools and plugins that require native add-ons
may need additional platform support.

The window starts `magpie` with `posix_spawn`. On the tested API 26 PC,
the app could access its private HNP, while a process started with
`OH_Ability_StartNativeChildProcess` could not see that directory.
The gateway resolves Bun and its libraries beside its own executable.
HarmonyOS installs them with the application. Startup does not extract
or sign files and does not require the dynamic sandbox permission.

Only install plugins you trust. Plugins can access the gateway's private
data. The local signing setup has been tested with a debug Profile.
Distribution signing remains unverified.

If the launcher cannot report a version, Installed shows Bun as
unavailable. Reloading the list retries the version check. Look under
`MagpieGateway` in HiLog. `Bun muslbin exec errno=13 X_OK errno=13`
means the system denied both the launch and the subsequent execute
access check. A probe exit code or signal means the process started.
If the gateway itself fails to start, check for `start HNP gateway` and
confirm that the HAP contains `hnp/arm64-v8a/magpie.hnp`.

## Scope

The window starts in Gateway mode. Settings → General lets you change
this and choose whether clicking the status bar icon opens the quick
panel or the main window. Right-click the icon to open the main window,
pause or resume the gateway, restart Magpie or quit.

Browser access starts off. Settings → Network and sharing lets you enable
it locally or on the LAN, or open another Magpie in its own window.
Keep the browser link private. It contains a management key.

Use the folder picker for manual backups, exported sign-ins, the gateway
CA and client certificates. In Sync and backup, Show opens a selected
folder in Files. For the private default folder, Show lists the automatic
backups and lets you save a copy. Treat exported files as sensitive.
Opening the private configuration, data or sync conflict folder shows
names and sizes in a read-only window. Moving the data or local model
directory is not supported.

Launching external tools and editing other apps' files still need
separate integration.
