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

| Operation | Source and result |
| --- | --- |
| `check` | Preview the rebase in the runner without pushing, building, opening issues or publishing. |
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
2. Run `candidate` with that branch name. The [build](../../.github/workflows/ohos-build.yml)
   runs [compatibility checks](verify.sh), stages the release version,
   and checks the launcher and private HNP. Find the draft and numeric
   ID in the Actions summary. Sign a copy for device use.
3. If fixes are needed, update the branch and make another candidate.
   Once satisfied, edit the draft on GitHub. Replace the placeholder
   with HarmonyOS change bullets. Keep the hidden build metadata and
   the original unsigned asset. Save as draft.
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

- Start with the upstream entry point and its callers. Keep one gateway,
  routing engine, plugin protocol and UI. Put ArkTS, C, packaging and
  toolchain changes here. Keep Go platform implementations in tagged
  `*_hap.go` files next to their package, with desktop defaults intact.
- Use a narrow capability check or call in shared code. Keep the diff
  local to the behavior it changes. Avoid formatting neighboring code,
  duplicating upstream functions or scattering platform name checks.
  The native window alone receives folder and app controls. A browser
  on a loopback URL does not qualify by address alone.
- For the large desktop update block, [assets.cjs](assets.cjs) wraps
  the existing rows in a temporary Go embed overlay. Preserve the
  upstream body. Require unique, ordered boundaries and check the
  generated JavaScript. Never rewrite tracked files during a build.
  Keep vendor patches next to the pinned dependency recipe and apply
  them in staging. Stop on a mismatch.
- Review the diff against the integrated upstream commit for every port
  change. Explain any new shared hook, check its desktop fallback and
  remove it when upstream supplies an equivalent. Never resolve future
  conflicts by automatically selecting one side or dropping a test.
- Run the compatibility checks and unsigned build. If upstream renames
  a check, confirm the replacement covers the same behavior. Keep device
  checks for the status bar, background operation and HNP execution
  separate from host results. Preserve the bundle ID, private data paths
  and ordinary sandbox. Assess new permissions separately.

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

## Share two models that have the same upstream ID

1. In Providers, add each base URL and its API key. Fetch the models and
   select the ones to serve.
2. In Routing groups, create a group for each public ID. For example, put
   `east/vendor-same` in `public-fast` and `west/vendor-same` in
   `public-deep`. Turn off automatic groups if the extra `auto/` entries
   are unwanted.
3. For plain IDs, choose Settings → Network and sharing → Model ids without
   the provider → Only. This changes the **whole gateway**. Keep Model name
   in replies at The model asked for. Per-key Model names are a different
   option. They rename list entries and incoming requests but can leave
   the resolved ID in replies.
4. In Gateway, enable local network sharing when needed. Issue a separate
   gateway key for each client and restrict its models to the two groups.
   Keep the provider keys and the management page private.
5. On a second machine, set `BASE` to the shared gateway's URL including
   `/v1` and `KEY` to the client key. Use a trusted network or configure
   TLS before sending credentials across an untrusted link.

```sh
curl --fail "$BASE/models" -H "Authorization: Bearer $KEY"
curl --fail "$BASE/chat/completions" -H "Authorization: Bearer $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"model":"public-fast","messages":[{"role":"user","content":"Hello"}],"stream":true}'
```

Check that the two public IDs are listed, each reaches its own upstream,
and disabling the client key blocks further calls. Repeat with the PC
window hidden, after reopening it from the status bar and after a full
restart. Check that quitting from the status bar releases the gateway
port. A build alone cannot verify these device behaviors.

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
