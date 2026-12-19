# HarmonyOS maintenance

These rules cover the whole HarmonyOS port, including changes outside
`build/ohos/`. Follow the [project rules](../../AGENTS.md) for shared code,
design references and review. Where upstream assumes its own platforms,
repository or publishing process, use the port-specific rules below.

## Scope and ownership

- Match an existing upstream feature at the same user entry point. Trace
  its callers, restrictions and other consumers before editing. Preserve
  its UI and behavior wherever the PC supports them. Keep new product
  features out of the port. Raise an unavoidable loss of functionality
  with the maintainer before removing or changing the affected behavior.
- Keep the fork's remote `main` a pure upstream mirror. The port lives on
  `nightly`. For a release fix use the selected `weekly-YYYYMMDD` branch.
  Follow [HarmonyOS channels](README.md#harmonyos-channels) for tags,
  artifacts and publication. Only an approved candidate becomes Latest.
  Upstream instructions to merge into main, publish desktop assets, edit
  other repositories or release plugins do not apply to this port.
- Write an English commit subject and a short body describing the change
  and any relevant evidence. Omit issue numbers, reporter credits and
  delivery history from port commits.

## Keep the patch small

Review the diff against the integrated upstream commit. Use the merge
base of the port and the upstream mirror, since a local branch name alone
does not identify that commit. Choose the first suitable option below.

1. Reuse the upstream gateway, routing engine, plugin protocol and UI.
   Keep a single implementation of each.
2. Keep ArkTS, native launch code, packaging and toolchain work here.
   Use ArkTS string resources for native text. Follow the
   [translation rules](../../docs/translating.md) for shared UI text.
3. Put Go platform implementations in build-tagged `*_hap.go` files
   beside the package they implement.
4. If shared code needs a hook, expose one narrow capability or call.
   Explain why it is needed and check the desktop and browser defaults.
   Only the native window gets app and folder controls. A browser on a
   loopback address is still a browser.
5. For a large inseparable block use a staged overlay like [assets.cjs](assets.cjs).
   Preserve the upstream body, require unique ordered boundaries and check
   the generated code. Keep dependency patches with the pinned recipe.
   Apply them in staging and stop on mismatch. Builds must leave tracked
   files unchanged.
6. Get separate maintainer review before changing shared business logic
   for the port. Avoid unrelated formatting, copied functions and scattered
   platform checks.

When syncing, read both sides of a conflict. Preserve upstream behavior,
release fixes and pending port changes. Retire hooks and overlays once
upstream supplies their behavior. Never select a side wholesale or drop
a failing check to make a sync pass. Follow the [recovery steps](README.md#resume-a-paused-nightly).

## Permissions and data

- Keep the ordinary sandbox, the private HNP for the gateway and Bun,
  the bundle identity and existing private data paths. See the
  [window lifecycle](../../docs/subsystems/gui-shell.md#harmonyos-pc)
  and [plugin host](../../docs/subsystems/provider-plugins.md#harmonyos-pc).
  Keep signing material, device identifiers, credentials and management
  links out of commits and logs.
- Prefer system-granted capabilities. For each new permission document
  its purpose, scope, grant mechanism, persistence across restarts and
  behavior on denial or revocation. Distinguish system grants, signing
  entitlements and user prompts. Do not rely on permissions or entitlements
  that must be requested through a website.
- Obtain maintainer approval before implementing a new permission prompt
  or expanding an existing one. Describe when it appears, whether it is
  one-time or per use, and when the user must grant access again. Keep
  one-off exports temporary. Restore existing persistent folder grants
  without prompting on every launch.

## Checks and documentation

Use the [regression guide](TESTING.md) for the affected paths. During
development and after resolving upstream changes, compare the user-visible
result with the [HarmonyOS README](../../.github/README.md). Update it in
the same change when support, limitations, permissions, installation or
channel behavior changes. For partial support name both the usable path
and the limitation. Keep test reports out of the homepage and release
notes. Leave upstream README files intact.

Update the [owning design reference](../../docs/subsystems/README.md) for
changed contracts and the [build guide](README.md) alongside any workflow
changes. Keep each procedure in one place and link to it.
