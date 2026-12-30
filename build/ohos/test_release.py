"""Exercise release planning with detached commits in a disposable repository."""
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from release import changesets, git, nightly_source, notes, patch_changes, sync_main


@patch.dict(os.environ, GIT_AUTHOR_NAME="Test", GIT_COMMITTER_NAME="Test",
            GIT_AUTHOR_EMAIL="test@example.org", GIT_COMMITTER_EMAIL="test@example.org")
class ReleasePlanning(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(directory.name)
        git("init", "--quiet", "--template=")

    def snapshot(self, *parents):
        git("add", ".")
        args = [arg for parent in parents for arg in ("-p", parent)]
        return git("commit-tree", git("write-tree"), *args, "-m", "snapshot")

    def test_only_a_live_workflow_change_requests_the_sync_token(self):
        base = self.snapshot()
        git("update-ref", "refs/remotes/origin/main", base)
        Path(".github/workflows").mkdir(parents=True)
        Path(".github/README.md").write_text("new docs")
        docs = self.snapshot(base)
        Path(".github/workflows/test.yml").write_text("on: push")
        workflow = self.snapshot(docs)
        output = Path("outputs")

        def local_git(*args):
            if args[0] == "fetch":
                return git("fetch", "--quiet", ".", upstream)
            return git(*args)

        with patch.dict(os.environ, GITHUB_OUTPUT=str(output)), \
                patch("release.git", local_git), patch("release.api") as api:
            upstream = docs
            self.assertEqual(sync_main(preview=False), docs)
            api.assert_called_once_with("merge-upstream", "POST", branch="main")
            api.reset_mock()
            upstream = workflow
            self.assertEqual(sync_main(preview=True), workflow)
            self.assertFalse(output.exists())
            self.assertEqual(sync_main(preview=False), workflow)
            self.assertEqual(output.read_text(), f"workflow_sha={workflow}\n")
            api.assert_not_called()

    def test_first_nightly_keeps_the_resolved_release_merge(self):
        def snapshot(text, *parents):
            Path("gateway").write_text(text + "\n")
            return self.snapshot(*parents)

        base = snapshot("original")
        weekly = snapshot("weekly", base)
        fixed = snapshot("release fix", weekly)
        main = snapshot("upstream", base)
        pending = snapshot("pending change", weekly)
        combined = snapshot("release fix + pending change", pending, fixed)
        resolved = snapshot("upstream + release fix + pending change", combined, main)
        git("checkout", "--quiet", "--detach", resolved)
        stable = {"channel": "Release", "version": "0.1.1.0", "start": weekly, "commit": fixed}
        result = nightly_source(stable, {"base": "hm-0.1.0.0"}, resolved, main, preview=True)
        self.assertEqual(git("show", f"{result}:gateway"), "upstream + release fix + pending change")

    def test_release_uses_only_new_entries_in_the_selected_snapshot(self):
        changes = Path("build/ohos/changes")
        changes.mkdir(parents=True)

        Path("shared").write_text("base\n")
        base = self.snapshot()
        Path("shared").write_text("base\nport\n")
        Path("removed").write_text("old hook")
        Path("launcher").write_text("start")
        old = changes / "panel.md"
        old.write_text("---\ntype: support\narea: desktop\n---\n\n支持快捷面板。\n")
        first = dict(channel="Release", version="0.1.0.0", upstream=base, commit=self.snapshot(base))
        self.assertIn("支持快捷面板。", notes(first, None))

        # A rebase moved the same patch down a line. The Weekly is on
        # the new base and the runner's checkout can be newer still.
        old.unlink()
        Path("removed").unlink()
        Path("launcher").unlink()
        Path("shared").write_text("new upstream line\nbase\n")
        newer = self.snapshot(base)
        Path("shared").write_text("new upstream line\nbase\nport\n")
        git("restore", "--source", first["commit"], "--", str(old))
        fix = changes / "restart.md"
        fix.write_text("---\ntype: fix\narea: desktop\n---\n\n修复网关重启。\n")
        Path("launcher").write_text("restart")
        weekly = self.snapshot(newer)
        Path("extra").write_text("no entry")
        candidate = dict(channel="Release", version="0.1.1.0", upstream=newer, commit=self.snapshot(weekly))
        fix.write_text("unrelated checkout")
        body = notes(candidate, first)
        self.assertIn("修复网关重启。", body)
        self.assertNotIn("支持快捷面板。", body)
        _, _, added = changesets(candidate, first)
        changes = patch_changes(candidate, first, added)
        self.assertEqual(changes["新增补丁"], {"extra"})
        self.assertEqual(changes["移除补丁"], {"removed"})
        self.assertEqual(changes["调整补丁"], {"launcher"})
        self.assertEqual(changes["需核对 · 未与新条目一同提交的文件"], {"extra", "removed"})


if __name__ == "__main__":
    unittest.main()
