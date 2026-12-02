"""Exercise the approval gate with synthetic decisions outside the TD06 evidence."""
import hashlib
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "verify-release-approval.py"
spec = importlib.util.spec_from_file_location("approval", SCRIPT)
approval = importlib.util.module_from_spec(spec)
spec.loader.exec_module(approval)


class ReleaseApprovalTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.evidence = Path(temporary.name)
        self.run_id = approval.SELF_REVIEW_RUN
        self.sha = approval.SELF_REVIEW_SHA
        self.target = approval.SELF_REVIEW_TARGET
        self.previous = approval.SELF_REVIEW_PREVIOUS
        ci = self.evidence / f"ci-run-{self.run_id}"
        ci.mkdir()
        cves = [f"CVE-2026-{10000 + index}" for index in range(5)]
        rows = [{"Severity": "HIGH", "FixedVersion": "2", "VulnerabilityID": cve}
                for cve in cves + cves[:3]]
        identity = {"image": self.target, "source_sha": self.sha, "run_id": self.run_id}
        files = {
            "release.env": f"image={self.target}\ngit_sha={self.sha}\n",
            "sbom.cdx.json": "{}",
            "vulnerabilities.json": json.dumps({"Results": [{"Vulnerabilities": rows}]}),
            "scanner-provenance.json": json.dumps(identity),
            "release-policy.json": json.dumps(identity),
        }
        for name, content in files.items():
            (ci / name).write_text(content)
        (ci / "artifact-checksums.sha256").write_text(
            "".join(f"{hashlib.sha256(content.encode()).hexdigest()}  {name}\n"
                    for name, content in files.items()))
        self.fields = {
            "candidate": self.target,
            "previous": self.previous,
            "source_sha": self.sha,
            "run_url": f"https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/{self.run_id}",
            "reviewer": "gaetanflandin",
            "deployer": "gaetanflandin",
            "approval_method": "instructor-authorized self-review",
            "authorization_source": approval.SELF_REVIEW_SOURCE,
            "separation_of_duties": "WAIVED",
            "risk_acceptance": "ACCEPTED",
            "decision": "APPROVED",
            "decided_at_utc": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
            "scan_disposition": "Synthetic acceptance of 8 occurrences: " + ", ".join(cves),
            "rollback_trigger": "Failed smoke test",
            "reason": "Synthetic test fixture",
        }

    def invoke(self, deployer="gaetanflandin", authorized="gaetanflandin", **changes):
        decision = {**self.fields, **changes}
        (self.evidence / "APPROVAL.md").write_text(
            "".join(f"{name}={value}\n" for name, value in decision.items()))
        return subprocess.run(
            [sys.executable, str(SCRIPT), str(self.evidence), self.target, self.previous, deployer, authorized],
            capture_output=True, text=True, check=False)

    def test_scoped_self_review(self):
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), f"{self.sha} {self.run_id}")
        self.assertIn("separation of duties waived", result.stderr)

    def test_independent_review_stays_valid(self):
        result = self.invoke(authorized="independent", reviewer="independent", approval_method="independent",
                             separation_of_duties="")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("waived", result.stderr)

    def test_self_review_rejections(self):
        for changes in (
            {"authorization_source": "PENDING"},
            {"risk_acceptance": "PENDING"},
            {"decision": "PENDING"},
            {"decision": "REJECTED"},
            {"scan_disposition": "8 findings"},
            {"separation_of_duties": ""},
            {"decided_at_utc": "2026-11-30T12:00:00Z"},
            {"run_url": self.fields["run_url"].replace(self.run_id, "123")},
            {"source_sha": "a" * 40},
        ):
            with self.subTest(changes=changes):
                self.assertEqual(self.invoke(**changes).returncode, 1)
        self.target = self.target[:-1] + "a"
        self.assertEqual(self.invoke(candidate=self.target).returncode, 1)


if __name__ == "__main__":
    unittest.main()
