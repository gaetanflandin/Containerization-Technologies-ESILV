"""Exercise the regression script without a Docker daemon or database."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
P_SHA = "07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955"
D_SHA = "a" * 40


class RegressionReleaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.p = "ghcr.io/course/api@sha256:" + "1" * 64
        self.d = "ghcr.io/course/api@sha256:" + "2" * 64
        for directory in ("scripts", "bin", "deploy/state", "evidence/TD05", "evidence/TD06"):
            (self.root / directory).mkdir(parents=True)
        for script in ("regression.sh", "smoke.sh", "course-env.sh", "release-runbook.sh"):
            shutil.copyfile(ROOT / "scripts" / script, self.root / "scripts" / script)
        (self.root / "evidence/TD03").mkdir()
        for name in ("step4-original-records.jsonl", "step3-after.txt"):
            shutil.copyfile(ROOT / "evidence/TD03" / name, self.root / "evidence/TD03" / name)
        self.write("versions.env", "COURSE_COMPOSE_PROJECT=docker-delivery\n")
        self.write("release.env", f"DELIVERY_API_IMAGE={self.p}\n")
        self.write("evidence/TD06/previous-release.txt", f"image={self.p}\n")
        self.write("evidence/TD05/scanned-digest.txt", self.p + "\n")
        (self.root / "deploy/state").chmod(0o700)
        self.write("deploy/state/lock", "")
        self.write("scripts/verify-release-approval.py", f"print('{D_SHA} 123')\n")
        with (self.root / "scripts/release-runbook.sh").open("a") as script:
            script.write('\nvalidate_release_model() { return 0; }\n')
        self.write("bin/docker", """#!/usr/bin/env bash
case "$*" in
  'image inspect '*) printf '%s 2.0.0\n' "$OCI_SHA" ;;
  'compose -p docker-delivery ps -q '*) echo "${@: -1}" ;;
  'inspect api --format {{.Config.Image}}') echo "$ACTIVE_IMAGE" ;;
  'inspect proxy --format '*) echo '{"8080/tcp":[{"HostIp":"127.0.0.1","HostPort":"8080"}]}' ;;
  'inspect '*) echo '{}' ;;
  'compose -p docker-delivery exec '*)
    echo sql >> calls
    cat evidence/TD03/step4-original-records.jsonl ;;
  *) echo unexpected-docker >> calls; exit 97 ;;
esac
""")
        self.write("bin/curl", """#!/usr/bin/env bash
case "${@: -1}" in
  */healthz) echo '{"status":"ok"}' ;;
  */readyz) echo '{"status":"ready"}' ;;
  */version) printf '{"application":"delivery-api","git_sha":"%s"}\n' "$HTTP_SHA" ;;
  */api/items/2) sed -n 's/^API_RECORD=//p' evidence/TD03/step3-after.txt ;;
  *) echo unexpected-http >> calls; exit 97 ;;
esac
""")
        for fake in (self.root / "bin").iterdir():
            fake.chmod(0o700)

    def write(self, name, content):
        (self.root / name).write_text(content)

    def run_regression(self, active, oci_sha, http_sha):
        self.write("deploy/state/current-image", active + "\n")
        self.write("deploy/state/previous-image", (self.p if active == self.d else self.d) + "\n")
        return subprocess.run(
            ["bash", "scripts/regression.sh"], cwd=self.root, capture_output=True, text=True,
            env={**os.environ, "PATH": f"{self.root}/bin:{os.environ['PATH']}",
                 "DELIVERY_API_IMAGE": active, "ACTIVE_IMAGE": active, "OCI_SHA": oci_sha,
                 "HTTP_SHA": http_sha, "EXPECTED_GIT_SHA": P_SHA},
        )

    def test_candidate_fails_at_http_mismatch_without_sql_or_mutations(self):
        result = self.run_regression(self.d, D_SHA, D_SHA)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"git_sha: expected '{P_SHA}', observed '{D_SHA}'", result.stderr)
        self.assertFalse((self.root / "calls").exists())
        self.assertEqual((self.root / "deploy/state/current-image").read_text(), self.d + "\n")

    def test_http_claiming_wrong_revision_does_not_authorize_mutations(self):
        result = self.run_regression(self.d, D_SHA, P_SHA)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("different from the approved OCI revision", result.stderr)
        self.assertFalse((self.root / "calls").exists())

    def test_historical_release_passes_read_only_regression(self):
        result = self.run_regression(self.p, P_SHA, P_SHA)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("PASS: GET /api/items/2 matches TD03", result.stdout)
        self.assertEqual((self.root / "calls").read_text(), "sql\n")
