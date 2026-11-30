#!/usr/bin/env python3
"""Bind candidate reports to a source commit and report the release decision."""
import hashlib
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

EVIDENCE = Path("ci-evidence")
SEVERITIES = ("CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN")


def require(condition, message):
    if not condition:
        raise SystemExit(f"BLOCKED: {message}")


def candidate():
    sha = os.environ["SOURCE_SHA"]
    digest = os.environ["CANDIDATE_DIGEST"]
    image = os.environ["CANDIDATE_IMAGE"]
    require(re.fullmatch(r"[0-9a-f]{40}", sha) and sha == os.environ["GITHUB_SHA"], "source SHA mismatch")
    require(re.fullmatch(r"sha256:[a-f0-9]{64}", digest) and image == f"{os.environ['IMAGE']}@{digest}",
            "immutable candidate reference mismatch")
    return {"source_sha": sha, "image": image, "digest": digest}


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def inventory(identity):
    reports = {name: (EVIDENCE / name).read_bytes() for name in ("sbom.cdx.json", "vulnerabilities.json")}
    sbom, scan = (json.loads(value) for value in reports.values())
    require(sbom.get("bomFormat") == "CycloneDX" and isinstance(sbom.get("components"), list)
            and sbom["components"], "incomplete CycloneDX report")
    require(isinstance(scan.get("Results"), list) and scan["Results"], "missing vulnerability scan targets")

    counts = {severity: {"fixed": 0, "unfixed": 0} for severity in SEVERITIES}
    for result in scan["Results"]:
        for finding in result.get("Vulnerabilities") or []:
            severity = finding.get("Severity", "UNKNOWN")
            fix = "fixed" if (finding.get("FixedVersion") or "").strip() else "unfixed"
            counts[severity if severity in counts else "UNKNOWN"][fix] += 1

    version = (EVIDENCE / "trivy-version.txt").read_text().splitlines()
    require("Version: 0.73.0" in version, "unexpected Trivy version")
    log = (EVIDENCE / "vulnerabilities.stderr.txt").read_text()
    downloaded = re.findall(r"[0-9T:Z-]+\tINFO\t\[vulndb\] Artifact successfully downloaded[^\r\n]*", log)
    require(downloaded, "no successful vulnerability database download recorded")

    checksums = {name: hashlib.sha256(data).hexdigest() for name, data in reports.items()}
    (EVIDENCE / "scanner-artifacts.sha256").write_text(
        "".join(f"{checksum}  {name}\n" for name, checksum in checksums.items())
    )
    (EVIDENCE / "scanned-digest.txt").write_text(identity["image"] + "\n")
    summary = {
        **identity,
        "source_url": f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}/commit/{identity['source_sha']}",
        "scanner_image": os.environ["TRIVY_IMAGE"],
        "scanner_version": "0.73.0",
        "platform": os.environ["COURSE_IMAGE_PLATFORM"],
        "recorded_at_utc": datetime.now(timezone.utc).isoformat(),
        "database_log": downloaded[-1],
        "components": len(sbom["components"]),
        "findings": counts,
        "report_sha256": checksums,
    }
    write_json(EVIDENCE / "scanner-provenance.json", summary)
    with open(os.environ["GITHUB_OUTPUT"], "a") as outputs:
        outputs.write("evidence=" + json.dumps(summary, separators=(",", ":")) + "\n")


def gate(identity):
    summary = json.loads(os.environ["SCAN_EVIDENCE"])
    require(all(summary.get(k) == v for k, v in identity.items()), "security evidence belongs to a different candidate")
    hashes = summary.get("report_sha256", {})
    require(set(hashes) == {"sbom.cdx.json", "vulnerabilities.json"} and
            all(re.fullmatch(r"[a-f0-9]{64}", value) for value in hashes.values()), "missing scanner checksums")
    EVIDENCE.mkdir(exist_ok=True)
    reason = ("Official TD06 release criteria for HIGH/CRITICAL, fixability and reviewer approval "
              "were not established from the supplied public requirements.")
    write_json(EVIDENCE / "release-policy.json", {
        **summary, "policy_status": "BLOCKED", "reason": reason,
    })
    raise SystemExit(f"BLOCKED: {reason}")


if __name__ == "__main__":
    require(len(sys.argv) == 2 and sys.argv[1] in {"inventory", "gate"}, "use inventory or gate")
    if sys.argv[1] == "inventory":
        inventory(candidate())
    else:
        gate(candidate())
