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
