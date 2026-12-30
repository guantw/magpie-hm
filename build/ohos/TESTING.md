# HarmonyOS regression checks

Choose checks by the behavior a change can affect. Run commands from the
repository root. Use disposable settings, synthetic keys, test upstreams
and separate ports. Leave the user's existing configuration intact.
Record what ran, what failed and what remains untested in the review or
handoff. Distinguish host results, package inspection and device behavior.

## Automated checks

| Change | Check | What it covers |
| --- | --- | --- |
| Documentation only | Check the changed links, anchors and tables against the current UI and scripts. | No HAP build needed. |
| Release planner or workflow | Run `python3 -B build/ohos/test_release.py` and lint changed workflows with `actionlint`. | Disposable Git histories cover Nightly conflict recovery, pinned changesets and patch differences after a rebase. No SDK, token or network is required. |
| Gateway, plugins or shared UI | Run `OHOS_GO_ROOT=/path/to/go bash build/ohos/verify.sh`. | Selected host Go tests and GUI checks. [verify.sh](verify.sh) also rejects missing and skipped Go tests. Confirm equivalent coverage before replacing a renamed upstream test. |
| Runtime, packaging, toolchain or staged UI | Run the [unsigned build](README.md#build-an-unsigned-hap) when packaging is in scope. | [build.sh](build.sh) checks generated JavaScript, compiles the HAP paths and compares the packaged launcher, HNP, gateway, Bun, loader and C++ runtime with the build outputs. |

For shared changes follow the applicable [upstream checks](../../docs/code-standards.md#acceptance-criteria)
as well. Exercise the same entry point with the desktop or browser fallback.
The host selection does not run the `magpie_hap` implementation. When an
existing check leaves a concrete regression uncovered, add the smallest
case that fails on the original behavior and passes with the fix.

The [sync workflow](../../.github/workflows/ohos-sync.yml) runs the Git
regression before planning. Its `check` operation previews the rebase
without changing remote branches, opening issues or building. It prints
a diff summary. Review the resolved files for both the published fixes
and pending adaptations before following the final steps in the
[recovery guide](README.md#resume-a-paused-nightly).
Use [`notes`](CHANGESETS.md) to inspect the selected release source and
generated bullets without starting the build.
The [build workflow](../../.github/workflows/ohos-build.yml) runs the host
checks and unsigned build against the selected source revision.

## Device checks

Use a HarmonyOS PC and a separate test app with disposable data for
state-changing checks. Run the rows affected by the change. A command
run through the device shell has a different execution context from
the packaged application.

| Area | Exercise and expected result |
| --- | --- |
| Gateway and routing | Run the [client check](#gateway-client-check). Confirm model visibility, target selection, streaming and access restrictions. |
| Window and process lifetime | Open the quick panel and main window from the status bar. Close the window with the icon available and repeat a request. Pause, resume and restart. Confirm only one gateway serves the port and Quit releases it. If the icon is unavailable, check the close warning. |
| Power | Check the affected Keep awake setting in the foreground and with the window hidden. Check forced sleep and wake separately. Record the observation period for background behavior. |
| ArkWeb and browser access | Exercise the changed control in the local window. A browser on loopback, a LAN browser and a remote window must have no access to the local app's folder picker or process controls. |
| Bun and plugins | Start the packaged gateway. Check the Bun version in Plugins and send a request through a controlled plugin. Exercise npm installation or local folder selection when changed. A version probe alone cannot show that plugin requests work. |
| Files and permissions | Cancel a picker and check for unintended writes. Select a backup or plugin folder, restart and use it again without another prompt. A one-time export must not persist access. For a revoked grant, check the gateway still starts. |
| Backup and restore | Export a test setup with keys. Import it into another test setup and confirm that both the imported and existing gateway keys still work. Exercise automatic backups or the affected sync backend when changed. |
| Upgrades | Install an older test build, save a provider, a routing group and a gateway key, then update in place using the same test identity. Check that the settings survive and the original key still routes requests. |
| Version and packaging | For a channel build, compare About with the selected version, channel, date, upstream revision and build number. Check gateway startup and Bun execution after installation. |

## Gateway client check

1. Configure two test providers with distinct responses. Fetch their
   models, give each a public routing group and limit a client key to
   those groups. Include a model outside the allowed set.
2. For a per-key rename, set Model names on the key. Check the alias in
   the list and in incoming requests. The reply may identify the resolved
   model. For a plain group ID, the provider prefix setting applies to the
   whole gateway. Change it only in the disposable setup.
3. Enable LAN sharing for a second client. On a trusted test network set
   `BASE` to the gateway URL ending in `/v1`, `KEY` to the client key and
   `MODEL` to a public ID. Keep provider keys and management links private.

```sh
curl --fail "$BASE/models" -H "Authorization: Bearer $KEY"
curl --fail --no-buffer "$BASE/chat/completions" -H "Authorization: Bearer $KEY" \
  -H 'Content-Type: application/json' \
  -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"Hello\"}],\"stream\":true}"
```

Check both public IDs reach their intended providers and stream complete
responses. The excluded model must be absent from the list and rejected
on a direct request. Disable the client key and confirm further calls fail.
