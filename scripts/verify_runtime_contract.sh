#!/usr/bin/env bash
set -Eeuo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$script_dir/course-env.sh"
set -a
source "$APP_ROOT/release.env"
set +a

export BASE_URL="http://${COURSE_PROXY_BIND}:${COURSE_PROXY_PORT}"
export EXPECTED_GIT_SHA=07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955
export EXPECTED_APP_VERSION=2.0.0

case "$#" in
  0) ;;
  4)
    [[ "$1" == --release && "$3" =~ ^[a-f0-9]{40}$ && -n "$4" ]] || exit 64
    export DELIVERY_API_IMAGE="$2" EXPECTED_GIT_SHA="$3" EXPECTED_APP_VERSION="$4"
    ;;
  *) echo "Usage: $0 [--release IMAGE GIT_SHA VERSION]" >&2; exit 64 ;;
esac

python3 - "$APP_ROOT" "$#" <<'PY'
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.request import urlopen


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def require(condition, message):
    if not condition:
        raise SystemExit(f"FAIL: {message}")


def inspect(*args):
    value, = json.loads(output("docker", *args))
    return value


project = os.environ["COURSE_COMPOSE_PROJECT"]
compose = ("docker", "compose", "-p", project)
services = {"api", "proxy", "db"}
require(set(output(*compose, "config", "--services").splitlines()) == services, "unexpected Compose services")
require(set(output(*compose, "ps", "--all", "--services").splitlines()) == services, "unexpected deployed services")

reference = os.environ["DELIVERY_API_IMAGE"]
require(re.fullmatch(r"ghcr\.io/[a-z0-9]+(?:[._-][a-z0-9]+)*(?:/[a-z0-9]+(?:[._-][a-z0-9]+)*)+@sha256:[0-9a-f]{64}", reference),
        "release reference is not a lowercase immutable GHCR digest")
if sys.argv[2] == "0":
    scanned = Path(sys.argv[1], "evidence/TD05/scanned-digest.txt").read_text().strip()
    require(reference == scanned, "release reference differs from the TD05 scan")
image = inspect("image", "inspect", reference)
require(reference in image["RepoDigests"], "registry digest absent from local image metadata")
require(inspect("network", "inspect", f"{project}_data")["Internal"], "database network is not internal")

for service, networks, limits in (
    ("api", {"edge", "data"}, (268435456, 1000000000, 128)),
    ("proxy", {"edge"}, (134217728, 500000000, 64)),
    ("db", {"data"}, (268435456, 1000000000, 128)),
):
    cid = output(*compose, "ps", "-q", service)
    require(bool(re.fullmatch(r"[a-f0-9]{64}", cid)), f"{service}: expected exactly one running container")
    container = inspect("container", "inspect", cid)
    config, host, state = (container[key] for key in ("Config", "HostConfig", "State"))
    require(state["Status"] == "running" and state.get("Health", {}).get("Status") == "healthy", f"{service}: unhealthy")
    require(set(container["NetworkSettings"]["Networks"]) == {f"{project}_{n}" for n in networks}, f"{service}: unexpected networks")
    expected_ports = {"8080/tcp": [{"HostIp": "127.0.0.1", "HostPort": "8080"}]} if service == "proxy" else {}
    require((host.get("PortBindings") or {}) == expected_ports, f"{service}: unexpected host ports")
    require(tuple(host[key] for key in ("Memory", "NanoCpus", "PidsLimit")) == limits, f"{service}: unexpected resource limits")
    require(not host["Privileged"] and not host.get("Devices") and not host.get("DeviceRequests"), f"{service}: privileged host access")
    require(all(host.get(key) != "host" for key in ("PidMode", "IpcMode", "UTSMode", "NetworkMode", "UsernsMode", "CgroupnsMode")), f"{service}: host namespace sharing")
    mounts = {item["Destination"]: item for item in container["Mounts"]}
    require(all(item.get("Source") != "/" and "docker.sock" not in item.get("Source", "") and "docker.sock" not in path
                for path, item in mounts.items()), f"{service}: prohibited mount")
    if service in {"api", "db"}:
        secret = mounts.get("/run/secrets", {})
        require(secret.get("Name") == "td03-pgsecret" and secret.get("RW") is False, f"{service}: unexpected secret mount")
        identity = "10001:10001" if service == "api" else "70:70"
        mode = output("docker", "exec", "--user", identity, cid, "sh", "-ec",
                      'test -r /run/secrets/postgres_password.txt; stat -c "%a %u:%g" /run/secrets/postgres_password.txt')
        require(mode == "440 70:10001", f"{service}: unexpected secret metadata")
        print(f"{service}: authorized secret read access; mode/ownership {mode}")
    if service == "api":
        labels = config["Labels"]
        require(config["Image"] == reference and container["Image"] == image["Id"], "running API image differs")
        require(labels["org.opencontainers.image.version"] == os.environ["EXPECTED_APP_VERSION"] and
                labels["org.opencontainers.image.revision"] == os.environ["EXPECTED_GIT_SHA"], "unexpected API OCI labels")
        print(f"API: {reference}; version={labels['org.opencontainers.image.version']} revision={labels['org.opencontainers.image.revision']}")
    if service == "db":
        data = mounts.get("/var/lib/postgresql/data", {})
        require(data.get("Name") == "td03-pgdata" and data.get("RW") is True, "db: persistent data mount is not writable")
        output("docker", "exec", "--user", "70:70", cid, "test", "-w", "/var/lib/postgresql/data")
        processes = [line.split() for line in output("docker", "top", cid, "-eo", "pid,uid,gid,comm").splitlines()][1:]
        postgres = [row for row in processes if row[3] == "postgres"]
        require(postgres and all(row[1:3] == ["70", "70"] for row in postgres), "db: unexpected PostgreSQL process identity")
        print(f"db: {cid} healthy; PostgreSQL 70:70; td03-pgdata RW; ports={expected_ports}; limits={limits}")
        continue

    uid = "10001" if service == "api" else "101"
    identity = f"{uid}:{uid}"
    sizes = {"/tmp": "16384k"} if service == "api" else {"/tmp": "1024k", "/var/cache/nginx": "16384k"}
    require(config["User"] == identity and host["ReadonlyRootfs"], f"{service}: unexpected configured identity or writable root")
    require(host.get("CapDrop") == ["ALL"] and not host.get("CapAdd")
            and "no-new-privileges:true" in (host.get("SecurityOpt") or []), f"{service}: privilege controls differ")
    status = dict(line.split(":", 1) for line in output("docker", "exec", cid, "cat", "/proc/1/status").splitlines() if ":" in line)
    require(status["Uid"].split() == [uid] * 4 and status["Gid"].split() == [uid] * 4, f"{service}: PID 1 identity differs")
    require(int(status["CapEff"], 16) == 0 and int(status["CapBnd"], 16) == 0 and status["NoNewPrivs"].strip() == "1",
            f"{service}: PID 1 privilege controls differ")
    table = {parts[1]: (parts[2], set(parts[3].split(","))) for parts in
             (line.split() for line in output("docker", "exec", cid, "cat", "/proc/mounts").splitlines())}
    require("ro" in table["/"][1], f"{service}: actual root is not read-only")
    require(set(host.get("Tmpfs") or {}) == sizes.keys(), f"{service}: unexpected tmpfs paths")
    print(f"{service}: {cid} healthy; PID 1 {identity}; root ro; CapDrop=ALL CapEff=0 CapBnd=0 NoNewPrivs=1; ports={expected_ports}; limits={limits}")
    for path, size in sizes.items():
        fs, options = table[path]
        require(fs == "tmpfs" and {"rw", "noexec", "nosuid", "nodev", f"size={size}"} <= options,
                f"{service}: incorrect tmpfs options at {path}")
        require(output("docker", "exec", cid, "stat", "-c", "%a %u:%g", path) == f"700 {identity}",
                f"{service}: incorrect tmpfs permissions at {path}")
        print(f"{service}: {path} tmpfs {size}, rw/noexec/nosuid/nodev, mode 0700 owner {identity}")

base = os.environ["BASE_URL"]
for endpoint, fields in (
    ("/healthz", {"application": "delivery-api", "status": "ok"}),
    ("/readyz", {"status": "ready", "dependency": "postgres"}),
    ("/version", {"version": os.environ["EXPECTED_APP_VERSION"], "git_sha": os.environ["EXPECTED_GIT_SHA"]}),
):
    with urlopen(base + endpoint, timeout=5) as response:
        body = json.load(response)
        require(response.status == 200 and fields.items() <= body.items(), f"{endpoint}: unexpected response")
        print(f"GET {endpoint} HTTP {response.status} {json.dumps(body, sort_keys=True)}")
PY
