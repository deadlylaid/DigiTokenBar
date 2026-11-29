import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class EnsureCITests(unittest.TestCase):
    """A push to main did not always start CI (2026-11-23..29): the release script checks for the run after
    pushing, and ensure-ci.sh starts one by hand when none shows up."""

    def test_the_release_script_checks_for_the_run_right_after_pushing_main(self):
        text = (ROOT / "scripts/release.sh").read_text()
        push = text.index("git push -q origin main")
        self.assertIn("./scripts/ensure-ci.sh", text[push:push + 300])

    def run_with_fake_gh(self, runs_before):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "calls"
            state = Path(tmp) / "runs"
            state.write_text(str(runs_before))
            gh = Path(tmp) / "gh"
            # `gh run list ... --jq length` prints the run count; `gh workflow run` adds a run.
            gh.write_text(f"""#!/bin/sh
echo "$*" >> {log}
case "$1 $2" in
  "run list") cat {state} ;;
  "workflow run") echo 1 > {state} ;;
esac
""")
            gh.chmod(gh.stat().st_mode | stat.S_IEXEC)
            env = dict(os.environ, PATH=f"{tmp}:{os.environ['PATH']}", PTB_CI_WAIT="10")
            out = subprocess.run([str(ROOT / "scripts/ensure-ci.sh"), "HEAD"], cwd=ROOT, env=env, capture_output=True, text=True)
            self.assertEqual(out.returncode, 0, out.stderr)
            return log.read_text(), out.stdout

    def test_a_commit_without_a_run_gets_one_started_by_hand(self):
        calls, out = self.run_with_fake_gh(0)
        self.assertIn("workflow run CI", calls)
        self.assertIn("손으로 시작", out)

    def test_a_commit_with_its_run_is_left_alone(self):
        calls, out = self.run_with_fake_gh(1)
        self.assertNotIn("workflow run", calls)
        self.assertIn("돌고 있어요", out)


if __name__ == "__main__":
    unittest.main()
