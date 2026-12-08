import csv
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent


class EvidenceTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.data = Path(directory.name) / "data"
        shutil.copytree(HERE / "data", self.data)

    def run_verifier(self, status):
        run = subprocess.run([sys.executable, "-B", str(HERE / "verify_evidence.py"),
                              "--data", str(self.data)], capture_output=True, text=True, check=False)
        self.assertEqual(run.returncode, 0 if status == "PASS" else 1, run.stderr)
        result = json.loads(run.stdout)
        self.assertEqual(result["status"], status, result)
        return result

    def rehash(self, file):
        target = self.data / "manifest.json"
        manifest = json.loads(target.read_bytes())
        manifest["files"][file] = hashlib.sha256((self.data / file).read_bytes()).hexdigest()
        target.write_text(json.dumps(manifest), encoding="utf-8")

    def change_json(self, change):
        file = self.data / "observations.json"
        data = json.loads(file.read_bytes())
        change(data)
        file.write_text(json.dumps(data), encoding="utf-8")
        self.rehash(file.name)

    def test_pinned_release(self):
        checks = self.run_verifier("PASS")["checks"]
        self.assertEqual(len(checks), 8)
        self.assertEqual(checks["admission"]["metrics"], {"flip": 84, "attempts": 336})
        self.assertEqual(checks["outage"]["metrics"]["adaptive"]["mean_wait_queued_clean_paid"], "21.92")

    def test_missing_file(self):
        (self.data / "admission.csv").unlink()
        self.run_verifier("NOT OBSERVED")

    def test_missing_observation_with_valid_digest(self):
        self.change_json(lambda d: d["ordering"].pop())
        result = self.run_verifier("NOT OBSERVED")
        self.assertEqual(result["checks"]["ordering"]["status"], "NOT OBSERVED")

    def test_duplicate_id(self):
        self.change_json(lambda d: d["ordering"].append(d["ordering"][0]))
        self.assertIn("duplicate observation", self.run_verifier("FAIL")["checks"]["ordering"]["error"])

    def test_wrong_unit(self):
        self.change_json(lambda d: d["outage"][0].update(unit="USD"))
        self.assertEqual(self.run_verifier("FAIL")["checks"]["outage"]["status"], "FAIL")

    def test_wrong_accounting_with_valid_digest(self):
        self.change_json(lambda d: d["bridge"]["OP"][0].update(escrow_delta=99))
        self.assertEqual(self.run_verifier("FAIL")["checks"]["bridge"]["status"], "FAIL")

    def test_digest_mismatch(self):
        path = self.data / "admission.csv"
        path.write_bytes(path.read_bytes() + b"\n")
        self.assertIn("SHA-256 mismatch", self.run_verifier("FAIL")["error"])

    def test_result_drift_with_valid_digest(self):
        path = self.data / "admission.csv"
        with path.open(newline="", encoding="utf-8") as stream:
            rows = list(csv.reader(stream))
        rows[1][-1] = "rejected"
        with path.open("w", newline="", encoding="utf-8") as stream:
            csv.writer(stream).writerows(rows)
        self.rehash(path.name)
        self.assertIn("pinned report checkpoint", self.run_verifier("FAIL")["checks"]["admission"]["error"])


if __name__ == "__main__":
    unittest.main()
