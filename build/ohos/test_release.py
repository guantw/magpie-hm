"""Exercise Nightly recovery with detached commits in a disposable repository."""
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from release import git, nightly_source


class NightlyRecovery(unittest.TestCase):
    @patch.dict(os.environ, GIT_AUTHOR_NAME="Test", GIT_COMMITTER_NAME="Test",
                GIT_AUTHOR_EMAIL="test@example.org", GIT_COMMITTER_EMAIL="test@example.org")
    def test_first_nightly_keeps_the_resolved_release_merge(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(directory.name)
        git("init", "--quiet", "--template=")

        def snapshot(text, *parents):
            Path("gateway").write_text(text + "\n")
            git("add", "gateway")
            args = [arg for parent in parents for arg in ("-p", parent)]
            return git("commit-tree", git("write-tree"), *args, "-m", text)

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


if __name__ == "__main__":
    unittest.main()
