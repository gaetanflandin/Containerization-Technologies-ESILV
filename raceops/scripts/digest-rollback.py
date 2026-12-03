"""Rehearse a manual P → D → P release transition in an isolated Compose project."""

import argparse
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import re
import secrets
import shlex
import shutil
import stat
import subprocess
import time
from urllib.error import HTTPError, URLError
from urllib.request import build_opener, ProxyHandler, Request


ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:"
P = PACKAGE + "fe7c09cffe0ea1ddad30062cfa52a498c1d546b9a1a539c28766ca556c2823d2"
D = PACKAGE + "dcef538ed96e477d5dad7c15fce5f859347b3d298398370666d27b80911b5992"
REVISIONS = {
    P: "a47e1dc46754086363960a97ed1abf786d2b3424",
    D: "f4e5e040f1d7c2a6236b26c33bc606402ca7578e",
}
SERVICES = ("api", "db", "proxy")


def log(message):
    print(f"{datetime.now(timezone.utc).isoformat()} {message}", flush=True)


def run(*args, capture=False, env=None):
    command = [str(arg) for arg in args]
    log(f"command={shlex.join(command)}")
    result = subprocess.run(command, capture_output=capture, text=True, env=env)
    log(f"command_exit={result.returncode}")
    result.check_returncode()
    return result.stdout.strip() if capture else None


class Rehearsal:
    def __init__(self, workspace):
        self.workspace = workspace
        self.state_file = workspace / "state.json"
        if self.state_file.is_file():
            self.state = json.loads(self.state_file.read_text())
        else:
            self.state = None
        self.http = build_opener(ProxyHandler({}))

    def store(self):
        temporary = self.workspace / "state.next"
        temporary.write_text(json.dumps(self.state, sort_keys=True) + "\n")
        temporary.replace(self.state_file)

    def compose(self, ref, *args, capture=False):
        env = {
            **os.environ,
            "RACEOPS_CI_IMAGE": ref,
            "RACEOPS_SECRET_GID": str((self.workspace / "secrets/db_password").stat().st_gid),
        }
        return run(
            "docker", "compose", "--project-name", self.state["project"],
            "-f", self.workspace / "compose.yaml", "-f", self.workspace / "compose.ci.yaml",
            *args, capture=capture, env=env,
        )

    def verify_registry(self, ref):
        run("bash", ROOT / "scripts/verify-registry.sh", ref, REVISIONS[ref], "--identity-only")
        return run("docker", "image", "inspect", "--format", "{{.Id}}", ref, capture=True)

    def container(self, cid, service):
        container = json.loads(run("docker", "inspect", cid, capture=True))[0]
        labels = container["Config"]["Labels"]
        if (labels.get("com.docker.compose.project"), labels.get("com.docker.compose.service"),
            labels.get("com.docker.compose.project.working_dir")) != (
                self.state["project"], service, str(self.workspace)
            ) or any(mount["Type"] == "volume" for mount in container["Mounts"]):
            raise RuntimeError(f"Unexpected Compose resource {cid}; refusing mutation")
        return container

    def snapshot(self, ref, image_id):
        result = {}
        for service in SERVICES:
            cid = self.compose(ref, "ps", "-aq", service, capture=True)
            if not re.fullmatch(r"[a-f0-9]{64}", cid):
                raise RuntimeError(f"Expected exactly one {service} container")
            container = self.container(cid, service)
            status = container["State"]
            health = status.get("Health", {}).get("Status")
            if not status["Running"] or health != "healthy":
                raise RuntimeError(f"{service} {cid} state={status['Status']} health={health}")
            result[service] = {"id": cid, "started_at": status["StartedAt"]}
            log(f"service={service} id={cid} started_at={status['StartedAt']} health={health}")
            if service == "api":
                if (container["Config"]["Image"], container["Image"]) != (ref, image_id):
                    raise RuntimeError("Running image differs from the verified release")
                revision = container["Config"]["Labels"]["org.opencontainers.image.revision"]
                if revision != REVISIONS[ref]:
                    raise RuntimeError("Running OCI revision differs from the verified release")
                log(f"running_ref={ref} docker_image_id={image_id} oci_revision={revision}")
        return result

    def request(self, method, path, status, payload=None):
        data = json.dumps(payload).encode() if payload is not None else None
        request = Request(self.state["url"] + path, data=data, method=method,
                          headers={"Content-Type": "application/json"})
        log(f"http_request={method} {path}")
        try:
            response = self.http.open(request, timeout=5)
        except HTTPError as error:
            response = error
        with response:
            body = response.read().decode().strip()
            log(f"{method} {path} HTTP {response.status} {body}")
            if response.status != status:
                raise RuntimeError(f"Expected HTTP {status}, got {response.status}")
            return body

    def verify_api(self, ref):
        # NGINX may briefly retain the previous API IP after recreation.
        for attempt in range(6):
            try:
                assert json.loads(self.request("GET", "/healthz", 200)) == {"status": "ok"}
                assert json.loads(self.request("GET", "/readyz", 200)) == {"status": "ready"}
            except (RuntimeError, URLError):
                if attempt == 5:
                    raise
                time.sleep(2)
            else:
                break
        if ref == D:
            expected = {"application": "raceops", "version": "0.1.0", "git_sha": REVISIONS[D]}
            assert json.loads(self.request("GET", "/version", 200)) == expected
        else:
            log("historical_contract=P /version not required; OCI revision checked separately")

    def initialize(self):
        if self.state is not None:
            raise RuntimeError("Initialize only an empty rehearsal workspace")
        image_id = self.verify_registry(P)
        project = "raceops-digest-rollback-" + secrets.token_hex(8)
        if run("docker", "ps", "-aq", "--filter", f"label=com.docker.compose.project={project}", capture=True):
            raise RuntimeError("Project collision")
        for filename in ("compose.yaml", "nginx.conf", "schema.sql"):
            shutil.copyfile(ROOT / filename, self.workspace / filename)
        shutil.copyfile(ROOT / "ci/compose.yaml", self.workspace / "compose.ci.yaml")
        directory = self.workspace / "secrets"
        directory.mkdir(mode=0o700)
        password = directory / "db_password"
        password.write_text(secrets.token_hex(32) + "\n")
        password.chmod(0o440)
        self.state = {"project": project, "phase": "initializing", "current": P}
        self.store()
        model = json.loads(self.compose(P, "config", "--format", "json", capture=True))
        assert not model.get("volumes") and model["networks"]["data"]["internal"]
        storage = [m for m in model["services"]["db"]["volumes"] if m["target"] == "/var/lib/postgresql/data"]
        assert len(storage) == 1 and storage[0]["type"] == "tmpfs"
        assert model["services"]["api"]["image"] == P and "build" not in model["services"]["api"]
        self.compose(P, "up", "-d", "--no-build", "--wait", "--wait-timeout", "120")
        endpoint = self.compose(P, "port", "proxy", "8080", capture=True)
        if not re.fullmatch(r"127\.0\.0\.1:[0-9]+", endpoint) or endpoint in {"127.0.0.1:8080", "127.0.0.1:8081"}:
            raise RuntimeError("Unexpected proxy binding")
        self.state["url"] = "http://" + endpoint
        log(f"project={project} proxy_url={self.state['url']}")
        self.state["containers"] = self.snapshot(P, image_id)
        self.verify_api(P)
        created = self.request("POST", "/api/equipment", 201, {
            "name": "Casque phase 6D", "category": "Protection", "status": "available",
        })
        self.state["item_url"] = f"/api/equipment/{json.loads(created)['id']}"
        assert self.request("GET", self.state["item_url"], 200) == created
        self.state.update(phase="p-baseline", record=created, image_id=image_id)
        self.store()
        log("result=baseline_verified")

    def transition(self, command, ref):
        expected_phase, next_phase = ("p-baseline", "d-active") if command == "deploy" else ("d-active", "p-restored")
        if self.state is None or self.state["phase"] != expected_phase:
            raise RuntimeError(f"{command} requires phase={expected_phase}; no changes made")
        before = self.snapshot(self.state["current"], self.state["image_id"])
        assert before == self.state["containers"]
        target_id = self.verify_registry(ref)
        self.state["phase"] = f"{command}-pending"
        self.store()
        self.compose(ref, "up", "-d", "--no-build", "--no-deps", "--pull", "never",
                     "--wait", "--wait-timeout", "60", "api")
        after = self.snapshot(ref, target_id)
        assert before["api"] != after["api"]
        assert all(before[service] == after[service] for service in ("db", "proxy"))
        self.verify_api(ref)
        observed = self.request("GET", self.state["item_url"], 200)
        if observed != self.state["record"]:
            raise RuntimeError("Equipment JSON differs from baseline")
        self.state.update(phase=next_phase, current=ref, image_id=target_id, containers=after)
        self.store()
        log(f"result={next_phase} original_equipment_json_unchanged=true db_and_proxy_ids_and_start_times_unchanged=true")

    def cleanup(self):
        if self.state is not None:
            ref = self.state["current"]
            for service in SERVICES:
                cid = self.compose(ref, "ps", "-aq", service, capture=True)
                if cid:
                    self.container(cid, service)
            self.compose(ref, "down")
        for filename in ("compose.yaml", "compose.ci.yaml", "nginx.conf", "schema.sql",
                         "state.json", "state.next", "secrets/db_password"):
            (self.workspace / filename).unlink(missing_ok=True)
        directory = self.workspace / "secrets"
        if directory.exists():
            directory.rmdir()
        log("result=isolated_containers_and_networks_removed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("init", "deploy", "rollback", "cleanup"))
    parser.add_argument("workspace", type=Path)
    parser.add_argument("ref", nargs="?")
    args = parser.parse_args()
    expected = {"init": P, "deploy": D, "rollback": P, "cleanup": None}
    if args.ref != expected[args.command]:
        parser.error("Provide the original immutable GHCR reference for this operation")
    workspace = args.workspace
    if not re.fullmatch(r"/tmp/raceops-digest-rollback\.[a-zA-Z0-9]{8}", str(workspace)) or workspace.is_symlink():
        parser.error("Use a private workspace created with mktemp -d /tmp/raceops-digest-rollback.XXXXXXXX")
    info = workspace.stat()
    if not stat.S_ISDIR(info.st_mode) or stat.S_IMODE(info.st_mode) != 0o700 or info.st_uid != os.getuid():
        parser.error("Incorrect workspace permissions or owner")
    with (workspace / "rehearsal.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        rehearsal = Rehearsal(workspace)
        if args.command == "init":
            run("docker", "version", "--format", "Docker client={{.Client.Version}} server={{.Server.Version}}")
            run("docker", "compose", "version")
            rehearsal.initialize()
        elif args.command == "cleanup":
            rehearsal.cleanup()
            (workspace / "rehearsal.lock").unlink()
            workspace.rmdir()
        else:
            rehearsal.transition(args.command, args.ref)
    log(f"operation={args.command} exit=0")


if __name__ == "__main__":
    main()
