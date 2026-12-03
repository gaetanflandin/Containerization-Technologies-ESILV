#!/usr/bin/env bash
set -Eeuo pipefail

archive=$(realpath "${1:?Usage: bash raceops/ci/scan.sh IMAGE_ARCHIVE OUTPUT_DIRECTORY}")
mkdir -p "${2:?Set a report directory}"
output=$(realpath "$2")
trivy_image='aquasec/trivy:0.73.0@sha256:4bbf3824d974b70f27631005e2e6194d4d8fbd6e72c4a9e04cf521e25c5cb07f'
cache=$(realpath -m "${RACEOPS_TRIVY_CACHE:-${RUNNER_TEMP:-/tmp}/raceops-ci-trivy-cache}")
mkdir -p "$cache"
trivy=(docker run --rm
  --mount "type=bind,source=$archive,target=/scan/image.tar,readonly"
  --mount "type=bind,source=$cache,target=/cache"
  "$trivy_image" --cache-dir /cache)

"${trivy[@]}" --version > "$output/trivy-version.txt"
vuln_exit=0
sbom_exit=0
"${trivy[@]}" image --input /scan/image.tar --no-progress --scanners vuln --format json \
  > "$output/vulnerabilities.json" 2> "$output/trivy.log" || vuln_exit=$?
"${trivy[@]}" image --input /scan/image.tar --no-progress --format cyclonedx \
  > "$output/sbom.cdx.json" 2> "$output/sbom.log" || sbom_exit=$?

if (( vuln_exit != 0 || sbom_exit != 0 )); then
  message="Trivy failed (vulnerability scan: $vuln_exit, SBOM: $sbom_exit). See retained logs."
  printf '%s\n' "$message" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}" >&2
  exit 1
fi

python3 - "$output" <<'PY'
import json
import os
import sys
from collections import Counter
from pathlib import Path

output = Path(sys.argv[1])
report = json.loads((output / "vulnerabilities.json").read_text())
sbom = json.loads((output / "sbom.cdx.json").read_text())
if report.get("ArtifactType") != "container_image" or not report.get("Results"):
    raise SystemExit("Trivy report lacks container scan results.")
if sbom.get("bomFormat") != "CycloneDX" or not sbom.get("components"):
    raise SystemExit("CycloneDX report lacks a component inventory.")

counts = Counter(
    (finding["Severity"], bool(finding.get("FixedVersion")))
    for result in report["Results"]
    for finding in result.get("Vulnerabilities") or []
)
lines = [
    "### Trivy — RaceOps API",
    "",
    "| Severity | Fix listed | No fix listed |",
    "| --- | ---: | ---: |",
]
for level in ("CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"):
    lines.append(f"| {level} | {counts[level, True]} | {counts[level, False]} |")
blocked = counts["CRITICAL", True] + counts["CRITICAL", False]
lines += [
    "",
    f"CycloneDX components: {len(sbom['components'])}.",
    "Policy: any CRITICAL finding blocks validation; HIGH and other findings are reported.",
    "A successful gate does not imply a vulnerability-free image.",
    f"Policy result: {'blocked (CRITICAL findings)' if blocked else 'accepted under this policy'}.",
]
summary = "\n".join(lines) + "\n"
(output / "summary.md").write_text(summary)
print(summary)
if os.environ.get("GITHUB_STEP_SUMMARY"):
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as stream:
        stream.write(summary)
sys.exit(bool(blocked))
PY
