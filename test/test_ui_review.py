"""Exercise the same screens as the Android tutorial through Flutter."""
from pathlib import Path
import shutil
import subprocess
import unittest


class TableLayoutTests(unittest.TestCase):
    def require_screens(self, output):
        self.assertIn("Six seats keep large text", output)
        self.assertIn("Handover removes either hand", output)
        self.assertIn("Handover keeps long names", output)
        self.assertIn("wrong suit cannot advance", output)
        self.assertRegex(output, r"\+[1-9]\d*: All tests passed!")

    def test_incomplete_run_is_rejected(self):
        with self.assertRaises(AssertionError):
            self.require_screens("Six seats keep large text\n+1: All tests passed!")

    def test_mobile_screens(self):
        flutter = shutil.which("flutter")
        self.assertIsNotNone(flutter)
        run = subprocess.run(
            [flutter, "--no-version-check", "test", "--no-pub", "--reporter",
             "expanded", "--concurrency=1", "test/game_score_test.dart",
             "test/live_table_test.dart", "test/review_ui_test.dart",
             "test/lesson_test.dart", "test/secretary_test.dart"],
            cwd=Path(__file__).resolve().parents[1],
            capture_output=True, encoding="utf-8", errors="replace", timeout=150)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertNotIn("Some tests failed", run.stdout)
        self.require_screens(run.stdout)
