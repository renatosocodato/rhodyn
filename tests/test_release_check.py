import json
import subprocess
import sys
from unittest import TestCase


class ReleaseCheckTests(TestCase):
    def test_release_check_script_passes(self):
        subprocess.run(
            [sys.executable, "scripts/run_stage10_20_eic_manuscript_strengthening.py"],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=True,
        )
        subprocess.run(
            [sys.executable, "scripts/run_stage10_21_figure_recipe_diversification.py"],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=True,
        )
        result = subprocess.run(
            [sys.executable, "scripts/check_release.py"],
            text=True,
            capture_output=True,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        payload = json.loads(result.stdout)
        self.assertEqual(payload["status"], "pass")
