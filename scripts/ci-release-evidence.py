#!/usr/bin/env python3
"""Verify and package CI evidence for an independent, digest-specific review."""
import hashlib
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

EVIDENCE = Path("ci-evidence")
RELEASE = Path("ci-release")
UNFILTERED = "vulnerabilities-unfiltered.json"
INPUTS = (
    "sbom.cdx.json", UNFILTERED, "trivy-version.txt", "trivy-version.stderr.txt",
    "sbom.stderr.txt", "vulnerabilities.stderr.txt",
)
SEVERITIES = ("CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN")
REVIEW_SEVERITIES = {"HIGH", "CRITICAL"}


def require(condition, message):
    if not condition:
        raise SystemExit(f"ERROR: {message}")


def candidate():
    sha = os.environ["SOURCE_SHA"]
    digest = os.environ["CANDIDATE_DIGEST"]
    image = os.environ["CANDIDATE_IMAGE"]
    require(re.fullmatch(r"[0-9a-f]{40}", sha) and sha == os.environ["GITHUB_SHA"], "source SHA mismatch")
    require(re.fullmatch(r"sha256:[a-f0-9]{64}", digest)
            and re.fullmatch(r"ghcr\.io/[a-z0-9._/-]+", os.environ["IMAGE"])
            and image == f"{os.environ['IMAGE']}@{digest}", "immutable candidate reference mismatch")
    return {"source_sha": sha, "image": image, "digest": digest}


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def checksums(files):
    return {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}


def manifest(hashes):
    return "".join(f"{digest}  {name}\n" for name, digest in sorted(hashes.items()))


def scan_facts(files):
    sbom = json.loads(files["sbom.cdx.json"])
    scan = json.loads(files[UNFILTERED])
    require(isinstance(sbom, dict) and sbom.get("bomFormat") == "CycloneDX"
            and isinstance(sbom.get("components"), list) and sbom["components"], "incomplete CycloneDX report")
    require(isinstance(scan, dict) and isinstance(scan.get("Results"), list) and scan["Results"],
            "missing vulnerability scan targets")

    counts = {severity: {"fixed": 0, "unfixed": 0} for severity in SEVERITIES}
    filtered = []
    for result in scan["Results"]:
        require(isinstance(result, dict) and isinstance(result.get("Target"), str), "invalid scan target")
        rows = result.get("Vulnerabilities")
        require(rows is None or isinstance(rows, list), "invalid vulnerability rows")
        selected = []
        for finding in rows or []:
            require(isinstance(finding, dict) and
                    all(isinstance(finding.get(key), str) and finding[key] for key in ("VulnerabilityID", "PkgName", "InstalledVersion", "Severity")),
                    "incomplete vulnerability identity")
            severity = finding["Severity"]
            fixed_version = finding.get("FixedVersion")
            require(fixed_version is None or isinstance(fixed_version, str), "invalid fixed-version field")
            fixed = bool(fixed_version and fixed_version.strip())
            counts[severity if severity in counts else "UNKNOWN"]["fixed" if fixed else "unfixed"] += 1
            if fixed and severity in REVIEW_SEVERITIES:
                selected.append(finding)
        filtered.append({**result, "Vulnerabilities": selected})

    version = files["trivy-version.txt"].decode().splitlines()
    require("Version: 0.73.0" in version, "unexpected Trivy version")
    log = files["vulnerabilities.stderr.txt"].decode()
    downloaded = re.findall(r"[0-9T:Z-]+\tINFO\t\[vulndb\] Artifact successfully downloaded[^\r\n]*", log)
    require(downloaded, "no successful vulnerability database download recorded")
    facts = {"scanner_version": "0.73.0", "database_log": downloaded[-1],
             "components": len(sbom["components"]), "findings": counts}
    return facts, {**scan, "Results": filtered}


def inventory(identity):
    files = {name: (EVIDENCE / name).read_bytes() for name in INPUTS}
    facts, _ = scan_facts(files)
    hashes = checksums(files)
    (EVIDENCE / "scanner-artifacts.sha256").write_text(manifest(hashes))
    summary = {
        **identity,
        **facts,
        "source_url": f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}/commit/{identity['source_sha']}",
        "run_id": os.environ["GITHUB_RUN_ID"],
        "scan_attempt": os.environ["GITHUB_RUN_ATTEMPT"],
        "scanner_image": os.environ["TRIVY_IMAGE"],
        "platform": os.environ["COURSE_IMAGE_PLATFORM"],
        "recorded_at_utc": datetime.now(timezone.utc).isoformat(),
        "report_sha256": hashes,
    }
    write_json(EVIDENCE / "scanner-provenance.json", summary)
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as outputs:
        outputs.write("evidence=" + json.dumps(summary, separators=(",", ":")) + "\n")


def package(identity):
    summary = json.loads(os.environ["SCAN_EVIDENCE"])
    require(isinstance(summary, dict) and all(summary.get(key) == value for key, value in identity.items()),
            "security evidence belongs to a different candidate")
    require(summary.get("run_id") == os.environ["GITHUB_RUN_ID"], "inspection came from a different run")
    require(summary.get("source_url") == f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}/commit/{identity['source_sha']}",
            "source URL mismatch")
    require(summary.get("scanner_image") == os.environ["TRIVY_IMAGE"]
            and summary.get("platform") == os.environ["COURSE_IMAGE_PLATFORM"], "scanner pin or platform mismatch")
    downloaded = json.loads((EVIDENCE / "scanner-provenance.json").read_text())
    require(downloaded == summary, "downloaded provenance differs from the scan job output")
    files = {name: (EVIDENCE / name).read_bytes() for name in INPUTS}
    hashes = checksums(files)
    require(hashes == summary.get("report_sha256") and
            (EVIDENCE / "scanner-artifacts.sha256").read_text() == manifest(hashes), "inspection checksum mismatch")
    facts, filtered = scan_facts(files)
    require(all(summary.get(key) == value for key, value in facts.items()), "scan evidence facts differ")

    RELEASE.mkdir()
    (RELEASE / "release.env").write_text(f"image={identity['image']}\ngit_sha={identity['source_sha']}\n")
    (RELEASE / "sbom.cdx.json").write_bytes(files["sbom.cdx.json"])
    write_json(RELEASE / "vulnerabilities.json", filtered)
    write_json(RELEASE / "scanner-provenance.json", summary)
    write_json(RELEASE / "release-policy.json", {
        **identity,
        "run_id": summary["run_id"],
        "evidence_validation": "PASS",
        "filter": {"severities": sorted(REVIEW_SEVERITIES), "requires_reported_fixed_version": True},
        "filtered_findings": sum(len(result["Vulnerabilities"]) for result in filtered["Results"]),
        "unfiltered_artifact": "candidate-inspection",
        "unfiltered_report_sha256": hashes[UNFILTERED],
        "risk_acceptance": "UNDECIDED",
        "approval_status": "NOT_APPROVED",
        "deployment_authorized": False,
        "review_required": "Authorized reviewer distinct from the deployer, after successful CI for this digest.",
    })
    packaged = {path.name: path.read_bytes() for path in RELEASE.iterdir()}
    (RELEASE / "artifact-checksums.sha256").write_text(manifest(checksums(packaged)))
    print("PASS: release evidence validated for independent review; no release approval or deployment authorization.")


if __name__ == "__main__":
    require(len(sys.argv) == 2 and sys.argv[1] in {"inventory", "package"}, "use inventory or package")
    {"inventory": inventory, "package": package}[sys.argv[1]](candidate())
