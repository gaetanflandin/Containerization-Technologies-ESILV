#!/usr/bin/env python3
"""Check the public TD06 workflow and runtime constraints."""
import argparse
import json
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/container-delivery.yml"
REPOSITORY = "gaetanflandin/Containerization-Technologies-ESILV"
IMAGE = f"ghcr.io/{REPOSITORY.lower()}/delivery-api"
PUBLISH_GUARD = (
    "github.event_name == 'push' && github.ref == 'refs/heads/coursework' && "
    f"github.repository == '{REPOSITORY}'"
)
DOWNLOAD_ARTIFACT = "actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333"


class PolicyError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise PolicyError(message)


class UniqueLoader(yaml.SafeLoader):
    def construct_mapping(self, node, deep=False):
        mapping = super().construct_mapping(node, deep=deep)
        require(len(mapping) == len(node.value), "duplicate or merged YAML keys")
        return mapping


def course_pins():
    env = dict(re.findall(r"^export (\w+)='([^']+)'$", (ROOT / "versions.env").read_text(), re.M))
    keys = ("CHECKOUT", "SETUP_PYTHON", "SETUP_BUILDX", "LOGIN", "BUILD_PUSH", "UPLOAD_ARTIFACT")
    actions = {f"{env[f'ACTION_{key}_REPOSITORY']}@{env[f'ACTION_{key}_SHA']}" for key in keys}
    return env, actions | {DOWNLOAD_ARTIFACT}


def body(job):
    return "\n".join(step.get("run", "") for step in job["steps"])


def validate_workflow(path, actions):
    workflow = yaml.load(path.read_text(), Loader=UniqueLoader)
    require(workflow["permissions"] == {"contents": "read"}, "workflow permissions must be read-only")
    events = workflow["on"]
    require(set(events) == {"pull_request", "push", "workflow_dispatch"}, "unexpected triggers")
    require(events["push"]["branches"] == ["coursework"], "publication branch must be coursework")
    require("evidence/**" not in events["push"]["paths"] and "versions.env" in events["push"]["paths"],
            "incorrect release path boundary")
    require(workflow["env"]["IMAGE"] == IMAGE, "unexpected GHCR namespace")
    jobs = workflow["jobs"]
    require(set(jobs) == {"validate", "publish", "supply-chain", "release-candidate"}, "unexpected CI job graph")
    validate, publish, scan, release = (jobs[key] for key in ("validate", "publish", "supply-chain", "release-candidate"))
    require("needs" not in validate and "if" not in validate, "source validation must run on pull requests")
    require(publish.get("if") == PUBLISH_GUARD and publish.get("needs") == "validate",
            "publication requires successful validation and a coursework push in the authorized repository")
    require(publish.get("permissions") == {"contents": "read", "packages": "write"},
            "only the publishing job may write packages")
    require(scan.get("needs") == "publish" and scan.get("permissions") == {"contents": "read", "packages": "read"},
            "scan must consume published candidate with read-only registry access")
    require(set(release.get("needs", ())) == {"publish", "supply-chain"}, "missing release validation dependency")
    for name in ("validate", "release-candidate"):
        require("permissions" not in jobs[name], f"{name} must inherit read-only permissions")
    for name, job in jobs.items():
        require(job.get("runs-on") == "ubuntu-latest" and "uses" not in job, f"{name}: unexpected runner or reusable job")
        require(not job.get("continue-on-error"), f"{name}: fail-open job")
        require("secrets." not in json.dumps({key: value for key, value in job.items() if key != "steps"}).lower(),
                f"{name}: unexpected job-level secret")
        if name in {"supply-chain", "release-candidate"}:
            require("if" not in job, f"{name}: unexpected job condition")
        for step in job["steps"]:
            require(not step.get("continue-on-error"), f"{name}: fail-open step")
            action = step.get("uses", "")
            require("if" not in step or
                    (action.startswith("actions/upload-artifact@") and step["if"] == "${{ !cancelled() }}"),
                    f"{name}: unexpected conditional step")
            if action:
                require(re.fullmatch(r"[\w.-]+/[\w.-]+@[0-9a-f]{40}", action) and action in actions,
                        f"{name}: unpinned or unapproved action {action}")
            settings = step.get("with", {})
            if action.startswith("actions/checkout@"):
                expected_ref = "${{ github.sha }}" if name in {"validate", "publish"} else "${{ needs.publish.outputs.source_sha }}"
                require(settings.get("persist-credentials") is False and settings.get("ref") == expected_ref,
                        f"{name}: checkout must use the selected commit with no persisted credentials")
            if action.startswith("docker/login-action@"):
                require(name in {"publish", "supply-chain"} and settings.get("registry") == "ghcr.io"
                        and settings.get("password") == "${{ secrets.GITHUB_TOKEN }}", f"{name}: unauthorized registry login")
                without_password = {**step, "with": {key: value for key, value in settings.items() if key != "password"}}
                require("secrets." not in json.dumps(without_password).lower(), f"{name}: unexpected registry secret")
            else:
                require("secrets." not in json.dumps(step).lower(), f"{name}: unexpected secret reference")
            if action.startswith("docker/build-push-action@"):
                require(name == "publish", f"{name}: unauthorized build or publication")
            if action.startswith("actions/upload-artifact@"):
                require(1 <= settings.get("retention-days", 0) <= 14 and settings.get("if-no-files-found") == "error",
                        f"{name}: unbounded or optional evidence")
                expected = {"supply-chain": ("candidate-inspection", "ci-evidence/"),
                            "release-candidate": ("release", "ci-release/")}
                require((settings.get("name"), settings.get("path")) == expected.get(name),
                        f"{name}: unexpected artifact name or path")
            if action.startswith("actions/download-artifact@"):
                require(name == "release-candidate" and settings == {
                    "artifact-ids": "${{ needs.supply-chain.outputs.artifact_id }}", "path": "ci-evidence",
                    "digest-mismatch": "error", "merge-multiple": True,
                }, f"{name}: inspection must be downloaded by verified same-run artifact ID")
            run = step.get("run", "")
            require(not re.search(r"\b(?:ssh|sshpass|scp|sftp|rsync|ssh-keyscan|ssh-add)\b|\.ssh\b|SSH_(?:KEY|HOST|PRIVATE)|deploy/state|scripts/(?:deploy|rollback)\.sh", run, re.I),
                    f"{name}: deployment-host access in CI")
            require(not re.search(r"docker\.sock|--devices?\b|--privileged\b|--(?:network|pid|ipc|uts|userns)[= ]+host\b|source=/[, ]|(?:-v|--volume)[= ]+/:", run, re.I),
                    f"{name}: unsafe scanner access")
            require(not re.search(r"\bdocker\s+(?:push|build)\b|\bdocker\s+buildx\s+build\b|\bdocker\s+compose\b[^\n]*\bup\b", run),
                    f"{name}: direct build, publish or deployment command")
    require("secrets." not in json.dumps({k:v for k,v in workflow.items() if k != "jobs"}).lower(),
            "unexpected workflow-level secret")
    for fragment in ("test \"$(git rev-parse HEAD)\" = \"$GITHUB_SHA\"", "pip install --require-hashes",
                     "compileall -q app tests", "pytest -q", "config --quiet", "validate-ci-policy.py --compose-json"):
        require(fragment in body(validate), f"missing source verification: {fragment}")
    builds = [step for step in publish["steps"] if step.get("uses", "").startswith("docker/build-push-action@")]
    require(len(builds) == 1, "candidate must be built once")
    build = builds[0]["with"]
    require(build.get("push") is True and build.get("context") == "." and
            build.get("tags") == "${{ env.IMAGE }}:${{ steps.source.outputs.sha }}" and
            {"GIT_SHA=${{ steps.source.outputs.sha }}", "PYTHON_IMAGE=${{ steps.source.outputs.python_image }}",
             "SOURCE_URL=${{ github.server_url }}/${{ github.repository }}"} <= set(build.get("build-args", "").splitlines()),
            "candidate build is not bound to the full source SHA and base pin")
    require("test -z \"$(git status --porcelain)\"" in body(publish)
            and "${{ steps.build.outputs.digest }}" in json.dumps(publish)
            and "test \"$resolved\" = \"$BUILD_DIGEST\"" in body(publish)
            and '\"$IMAGE@$resolved\"' in body(publish)
            and publish["outputs"].get("image") == "${{ steps.record.outputs.image }}",
            "missing verified registry digest output")
    scan_steps = [step for step in scan["steps"] if step.get("id") == "scan"]
    require(len(scan_steps) == 1 and scan_steps[0].get("env", {}).get("CANDIDATE_IMAGE") == "${{ needs.publish.outputs.image }}",
            "scan input is not the published digest")
    for fragment in ('test "$CANDIDATE_IMAGE" = "$IMAGE@$CANDIDATE_DIGEST"', 'docker pull --platform "$COURSE_IMAGE_PLATFORM" "$CANDIDATE_IMAGE"',
                     'docker image save --output "$scan_dir/api.tar" "$CANDIDATE_IMAGE"', 'target=/scan,readonly',
                     '"$TRIVY_IMAGE" image --input /scan/api.tar --format cyclonedx',
                     '"$TRIVY_IMAGE" image --input /scan/api.tar --scanners vuln --format json > ci-evidence/vulnerabilities-unfiltered.json',
                     "ci-release-evidence.py inventory"):
        require(fragment in body(scan), f"missing exact-digest scan step: {fragment}")
    require(not re.search(r"--severity\b|--ignore-unfixed\b", body(scan)), "scan must retain all vulnerabilities")
    require(scan["outputs"].get("artifact_id") == "${{ steps.inspection.outputs.artifact-id }}"
            and any(step.get("id") == "inspection" and step.get("uses", "").startswith("actions/upload-artifact@")
                    for step in scan["steps"]), "missing inspection artifact output")
    downloads = [index for index, step in enumerate(release["steps"]) if step.get("uses") == DOWNLOAD_ARTIFACT]
    checks = [index for index, step in enumerate(release["steps"])
              if "python3 scripts/ci-release-evidence.py package" in step.get("run", "")
              and "sha256sum --check --strict artifact-checksums.sha256" in step.get("run", "")
              and step.get("env", {}).get("SCAN_EVIDENCE") == "${{ needs.supply-chain.outputs.evidence }}"]
    uploads = [index for index, step in enumerate(release["steps"])
               if step.get("uses", "").startswith("actions/upload-artifact@") and "if" not in step]
    require(len(downloads) == len(checks) == len(uploads) == 1 and downloads[0] < checks[0] < uploads[0],
            "release must download, validate and checksum the inspection evidence before upload")


def validate_dockerfile(env):
    text = (ROOT / "Dockerfile").read_text()
    require(f"ARG PYTHON_IMAGE={env['PYTHON_IMAGE']}" in text.splitlines(), "Dockerfile base pin differs")
    require(re.findall(r"^FROM (.+)$", text, re.M) == ["${PYTHON_IMAGE} AS builder", "${PYTHON_IMAGE} AS runtime"],
            "unexpected Dockerfile stages")
    require("pip install --require-hashes" in text and "USER 10001:10001" in text.splitlines(),
            "Dockerfile must preserve dependency hashes and a non-root runtime")


def validate_compose(model):
    services = model["services"]
    require(set(services) == {"proxy", "api", "db"} and model["networks"]["data"]["internal"],
            "unexpected Compose services or public database network")
    for name, networks in (("proxy", {"edge"}), ("api", {"edge", "data"}), ("db", {"data"})):
        service = services[name]
        require(set(service["networks"]) == networks, f"{name}: unexpected Compose networks")
        require(not service.get("privileged") and not service.get("devices") and not service.get("volumes_from")
                and all(service.get(key) != "host" for key in ("network_mode", "pid", "ipc", "uts", "userns_mode", "cgroup")),
                f"{name}: privileged host access")
        for mount in service.get("volumes", []):
            require(mount.get("source") != "/" and "docker.sock" not in str(mount), f"{name}: unsafe host mount")
        ports = service.get("ports", [])
        if name == "proxy":
            require(len(ports) == 1 and (ports[0].get("host_ip"), str(ports[0]["published"]), ports[0]["target"], ports[0]["protocol"]) ==
                    ("127.0.0.1", "8080", 8080, "tcp"), "proxy must publish only loopback TCP 8080")
        else:
            require(not ports, f"{name}: unexpected host port")
    for name, user in (("api", "10001:10001"), ("proxy", "101:101")):
        service = services[name]
        require(service.get("user") == user and service.get("read_only") and service.get("cap_drop") == ["ALL"]
                and not service.get("cap_add") and "no-new-privileges:true" in service.get("security_opt", []),
                f"{name}: missing TD05 hardening")
    require({key: (value["name"], value["external"]) for key, value in model["volumes"].items()} ==
            {"db-data": ("td03-pgdata", True), "db-secret": ("td03-pgsecret", True)}, "TD03 volumes must remain external")
    for name in ("api", "db"):
        service = services[name]
        require(any(v["source"] == "db-secret" and v["target"] == "/run/secrets" and v.get("read_only")
                    for v in service["volumes"]), f"{name}: missing read-only secret")
        require(service["environment"].get("POSTGRES_PASSWORD_FILE") == "/run/secrets/postgres_password.txt"
                and "POSTGRES_PASSWORD" not in service["environment"], f"{name}: use only the password file path")
    require(any(v["source"] == "db-data" and v["target"] == "/var/lib/postgresql/data" and not v.get("read_only")
                for v in services["db"]["volumes"]), "PostgreSQL must retain writable data")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workflow", type=Path, nargs="?", default=WORKFLOW)
    parser.add_argument("--compose-json", action="store_true", help="also inspect resolved Compose JSON from stdin")
    args = parser.parse_args()
    try:
        env, actions = course_pins()
        validate_workflow(args.workflow, actions)
        validate_dockerfile(env)
        if args.compose_json:
            validate_compose(json.load(sys.stdin))
    except (OSError, ValueError, KeyError, TypeError, PolicyError, yaml.YAMLError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1
    print("PASS: workflow and Dockerfile policy checks" + ("; resolved Compose policy checks" if args.compose_json else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
