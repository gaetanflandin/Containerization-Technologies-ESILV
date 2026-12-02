#!/usr/bin/env python3
"""Check the recorded TD06 approval and bind it to the downloaded CI evidence."""
import hashlib
import json
import re
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

SELF_REVIEW_RUN = "46461849733"
SELF_REVIEW_SHA = "c4fcdddbb972c5350724fd280a6adb23db32fae3"
SELF_REVIEW_TARGET = (
    "ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api"
    "@sha256:77b06ba2b711285cf994065be4995580263e4d13ff275fd950e021758e4c76db"
)
SELF_REVIEW_PREVIOUS = (
    "ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api"
    "@sha256:c2c67d067dce4fc17e93a31265f6cb88eef3ebb2332c3f3fa14d17c6df389e9e"
)
SELF_REVIEW_SOURCE = "oral authorization reported by the student on December 2, 2026"

def require(condition, message):
    if not condition:
        raise SystemExit("BLOCKED: " + message)


def fields(path):
    result = {}
    for key, value in re.findall(r"^([a-z_]+)=(.*)$", path.read_text(), re.M):
        require(key not in result, f"duplicate field {key} in {path.name}")
        result[key] = value.strip()
    return result


def main():
    directory, target, previous, deployer, authorized = sys.argv[1:]
    evidence = Path(directory)
    decision_path = evidence / "APPROVAL.md"
    require(decision_path.is_file() and not decision_path.is_symlink(), "APPROVAL.md absent or unsafe")
    decision = fields(decision_path)
    require(decision.get("decision") == "APPROVED", "no APPROVED decision")
    require(decision.get("candidate") == target and decision.get("previous") == previous and target != previous,
            "approval does not cover the exact release pair")
    deployer, authorized = deployer.casefold(), authorized.casefold()
    require(bool(re.fullmatch(r"[a-z0-9][a-z0-9-]*", deployer)) and
            bool(re.fullmatch(r"[a-z0-9][a-z0-9-]*", authorized)) and
            decision.get("reviewer", "").casefold() == authorized,
            "confirm the authorized reviewer and active deployer")
    timestamp = decision.get("decided_at_utc", "")
    require(timestamp.endswith("Z"), "approval timestamp must be UTC")
    decided = datetime.fromisoformat(timestamp)
    require(decided.utcoffset() == timedelta(0) and decided <= datetime.now(timezone.utc), "invalid decision time")
    for key in ("scan_disposition", "rollback_trigger", "reason"):
        require(decision.get(key, "").casefold() not in {"", "pending", "tbd", "unknown", "n/a"}, f"missing {key}")
    run = re.fullmatch(r"https://github\.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/([0-9]+)",
                       decision.get("run_url", ""))
    sha = decision.get("source_sha", "")
    require(run and re.fullmatch(r"[a-f0-9]{40}", sha), "invalid run URL or source SHA")
    self_review = authorized == deployer
    if self_review:
        require(deployer == "gaetanflandin" and
                (target, sha, run[1]) == (SELF_REVIEW_TARGET, SELF_REVIEW_SHA, SELF_REVIEW_RUN) and
                previous == SELF_REVIEW_PREVIOUS and
                decision.get("deployer", "").casefold() == deployer and
                decision.get("approval_method") == "instructor-authorized self-review" and
                decision.get("authorization_source") == SELF_REVIEW_SOURCE and
                decision.get("separation_of_duties") == "WAIVED" and
                decision.get("risk_acceptance") == "ACCEPTED" and
                decided >= datetime(2026, 12, 1, 23, tzinfo=timezone.utc),
                "distinct reviewer required unless the exact instructor exception is recorded")
    else:
        require(decision.get("separation_of_duties", "") != "WAIVED" and
                decision.get("approval_method", "") != "instructor-authorized self-review",
                "independent review cannot claim the self-review waiver")

    ci = evidence / f"ci-run-{run[1]}"
    expected_files = {"release.env", "sbom.cdx.json", "vulnerabilities.json", "scanner-provenance.json", "release-policy.json"}
    seen = set()
    for line in (ci / "artifact-checksums.sha256").read_text().splitlines():
        match = re.fullmatch(r"([a-f0-9]{64})  ([a-z0-9.-]+)", line)
        require(match and match[2] in expected_files and match[2] not in seen, "unexpected artifact checksum entry")
        name = match[2]
        require(not (ci / name).is_symlink() and hashlib.sha256((ci / name).read_bytes()).hexdigest() == match[1],
                f"artifact checksum mismatch: {name}")
        seen.add(name)
    require(seen == expected_files, "incomplete artifact checksums")
    env = fields(ci / "release.env")
    require(env.get("image") == target and env.get("git_sha") == sha, "artifact identity differs from approval")
    for name in ("scanner-provenance.json", "release-policy.json"):
        data = json.loads((ci / name).read_text())
        require((data.get("image"), data.get("source_sha"), str(data.get("run_id"))) == (target, sha, run[1]),
                f"identity mismatch: {name}")
    report = json.loads((ci / "vulnerabilities.json").read_text())
    rows = [v for result in report["Results"] for v in (result.get("Vulnerabilities") or [])]
    require(len(rows) == 8 and all(v["Severity"] == "HIGH" and v.get("FixedVersion") for v in rows),
            "filtered report differs from the eight fixable HIGH findings for D")
    ids = {v["VulnerabilityID"] for v in rows}
    require(len(ids) == 5 and all(cve in decision["scan_disposition"] for cve in ids)
            and re.search(r"\b(?:8|huit|eight)\b", decision["scan_disposition"], re.I),
            "scan disposition must explicitly cover all eight occurrences and five CVEs")
    if self_review:
        print("NOTICE: separation of duties waived for this digest and CI run under the reported instructor exception.",
              file=sys.stderr)
    print(sha, run[1])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise SystemExit(f"BLOCKED: malformed or unavailable approval evidence ({type(error).__name__})")
