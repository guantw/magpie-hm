# HarmonyOS release notes

Use [HarmonyOS channels](README.md#harmonyos-channels) on `nightly`.
The **notes** operation previews the public text and a separate Git
review in the Actions summary. It does not build, reserve a version,
create a draft or change any ref. Leave the source blank for the first
release. After that, choose the same `weekly-YYYYMMDD` branch you plan
to use for **candidate**.

## Record a change

For each user-visible HarmonyOS change, add one UTF-8 Markdown file in
`build/ohos/changes/` with the implementation. Pick a unique descriptive
name such as `panel-reopen.md`. Keep the same name through rebases.
Use the two fields in this order, a blank line and one line of Chinese
text. The generator adds the bullet.

```markdown
---
type: fix
area: desktop
---

修复关闭主窗口后无法从状态栏重新打开窗口的问题。
```

| Type | Public heading | Use for |
| --- | --- | --- |
| `breaking` | 不兼容变更 | A user must take action or an existing capability changes incompatibly. |
| `support` | 新增适配 | An existing upstream feature becomes available on HarmonyOS. |
| `fix` | 问题修复 | Restore the intended behavior and name the affected scenario. |
| `improve` | 体验优化 | Improve a supported interaction. |

Use a short area such as `desktop`, `gateway` or `plugins` in lowercase
letters, digits and hyphens. The area and filename appear in the review
only. Keep upstream changes, test results and implementation details out
of the bullet. Pure refactoring, CI and documentation need no entry.
Keep the [support table](../../.github/README.md) current when capabilities
or limitations change.

Edit or remove an unpublished entry if the change evolves or is reverted.
Once published, retain its file unchanged. Use a new entry for a later
fix or reversal. When choosing an older Weekly, check that it includes
the previous release's fixes and records before publishing.

## Review the candidate

1. Compare the source SHA in the summary with the intended branch head.
   Both **notes** and **candidate** read that branch at the time they run.
   Rerun the preview if the branch or the latest formal release changes.
2. Check the record list. [The planner](release.py) compares the selected
   commit directly with the last published formal release's commit, or
   with its own upstream base for the first release. Only newly added
   records become bullets, grouped by type and ordered by path. Changed
   or missing published files and malformed new entries are flagged in
   the summary. Fix any omissions before publication.
3. Inspect the patch report. Each version is compared with its own upstream
   revision. The report lists added, changed and retired patches outside
   the records directory. For common paths, Git patch IDs with zero context
   ignore shifted line numbers. Check shared files that upstream touched,
   including those whose port patch stayed the same.
4. Review files without a matching record. For later releases the report
   flags changed patch paths absent from commits adding a new entry.
   It skips Markdown and workflow files for this hint. Squashes, merges
   and separate documentation commits can hide or trigger a warning.
   Check the upstream comparison for new desktop features outside the
   existing patch set. Git cannot establish device support.
5. Review the generated draft and follow [the publication steps](README.md#release-a-fixed-weekly).
   If there are no usable entries, replace the placeholder with an accurate
   bullet before publishing. For a release with only upstream updates,
   confirm the port is unchanged before saying so. Preserve the hidden
   build metadata and the candidate's unsigned HAP.

The public notes show the upstream commit or comparison link, the
HarmonyOS changes and the installation instructions. Nightly and Weekly
link to the latest formal release for HarmonyOS changes. The sync preview
and daily sync also show the patch review in Actions. Review warnings
stay out of the public notes.
