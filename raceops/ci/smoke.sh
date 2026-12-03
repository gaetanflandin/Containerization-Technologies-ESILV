#!/usr/bin/env bash
set -Eeuo pipefail

raceops_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export RACEOPS_CI_IMAGE="${1:?Usage: bash raceops/ci/smoke.sh LOCAL_IMAGE}"
port=${RACEOPS_CI_PROXY_PORT:-}
printf 'started_utc=%s\n' "$(date -u +%FT%TZ)"
if [[ -n "$port" ]]; then
  [[ "$port" == 8080 && "${RACEOPS_EXPECTED_GIT_SHA:-}" =~ ^[0-9a-f]{40}$ ]]
  docker version --format 'Docker client={{.Client.Version}} server={{.Server.Version}}'
  docker compose version
  python3 - <<'PYTHON'
import socket
with socket.socket() as probe:
    probe.bind(("127.0.0.1", 8080))
print("Host port 127.0.0.1:8080 is available.")
PYTHON
fi
image_id=$(docker image inspect --format '{{.Id}}' "$RACEOPS_CI_IMAGE")
image_revision=$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$RACEOPS_CI_IMAGE")
image_version=$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' "$RACEOPS_CI_IMAGE")
if [[ -n "${RACEOPS_EXPECTED_GIT_SHA:-}" ]]; then
  [[ "$image_revision" == "$RACEOPS_EXPECTED_GIT_SHA" && -n "$image_version" ]]
fi
printf 'image_reference=%s\nimage_id=%s\noci_revision=%s\noci_version=%s\n' \
  "$RACEOPS_CI_IMAGE" "$image_id" "$image_revision" "$image_version"
project="raceops-ci-$(openssl rand -hex 8)"
printf 'compose_project=%s\n' "$project"
test -z "$(docker ps -aq --filter "label=com.docker.compose.project=$project")"
test -z "$(docker network ls -q --filter "label=com.docker.compose.project=$project")"
test -z "$(docker volume ls -q --filter "label=com.docker.compose.project=$project")"
stage=$(mktemp -d)
compose=(docker compose --project-name "$project" -f "$stage/compose.yaml" -f "$stage/compose.ci.yaml")

project_started=false
cleanup() {
  local result=$? cleanup_result=0 resource remaining
  local -a filters
  if [[ "$project_started" == true ]]; then
    if (( result != 0 )); then
      "${compose[@]}" ps -a >&2 || true
    fi
    "${compose[@]}" down || cleanup_result=$?
    if (( cleanup_result == 0 )); then
      for resource in container network volume; do
        filters=(-q --filter "label=com.docker.compose.project=$project")
        if [[ "$resource" == container ]]; then filters+=(-a); fi
        remaining=$(docker "$resource" ls "${filters[@]}") || cleanup_result=$?
        if [[ -n "$remaining" ]]; then
          printf 'Unexpected remaining resource type=%s project=%s\n' "$resource" "$project" >&2
          cleanup_result=1
        fi
      done
    fi
  fi
  if (( cleanup_result == 0 )); then
    rm -f -- "$stage/compose.yaml" "$stage/compose.ci.yaml" "$stage/nginx.conf" \
      "$stage/schema.sql" "$stage/secrets/db_password" || cleanup_result=$?
    if [[ -d "$stage/secrets" ]]; then rmdir -- "$stage/secrets" || cleanup_result=$?; fi
    rmdir -- "$stage" || cleanup_result=$?
  fi
  printf 'finished_utc=%s\nsmoke_exit_code=%s\ncleanup_exit_code=%s\n' "$(date -u +%FT%TZ)" "$result" "$cleanup_result"
  if (( cleanup_result != 0 )); then exit "$cleanup_result"; fi
}
trap cleanup EXIT

cp "$raceops_dir/"{compose.yaml,nginx.conf,schema.sql} "$stage/"
cp "$raceops_dir/ci/compose.yaml" "$stage/compose.ci.yaml"
mkdir -m 700 "$stage/secrets"
(umask 077; openssl rand -hex 32 > "$stage/secrets/db_password")
chmod 0440 "$stage/secrets/db_password"
export RACEOPS_SECRET_GID="$(stat -c '%g' "$stage/secrets/db_password")"

"${compose[@]}" config --quiet
project_started=true
"${compose[@]}" up -d --no-build --wait --wait-timeout 120
api_id=$("${compose[@]}" ps -q api)
test "$(docker inspect --format '{{.Image}}' "$api_id")" = "$image_id"
if [[ "${RACEOPS_VERIFY_API_RECREATE:-0}" == 1 ]]; then
  test "$(docker inspect --format '{{.Config.User}}' "$api_id")" = 10001:10001
  docker exec "$api_id" python -c '
from pathlib import Path
status = dict(line.split(":", 1) for line in Path("/proc/1/status").read_text().splitlines() if ":" in line)
for field in ("Uid", "Gid"):
    assert status[field].split() == ["10001"] * 4
assert b"gunicorn" in Path("/proc/1/cmdline").read_bytes()
print("Gunicorn PID 1 runs as UID/GID 10001.")
'
  db_id=$("${compose[@]}" ps -q db)
  proxy_id=$("${compose[@]}" ps -q proxy)
  test "$(docker inspect --format '{{len .HostConfig.PortBindings}}' "$api_id")" = 0
  test "$(docker inspect --format '{{len .HostConfig.PortBindings}}' "$db_id")" = 0
  test "$(docker inspect --format '{{len .HostConfig.PortBindings}}' "$proxy_id")" = 1
  test "$(docker inspect --format '{{len (index .HostConfig.PortBindings "8080/tcp")}}' "$proxy_id")" = 1
  docker exec "$db_id" awk '$2 == "/var/lib/postgresql/data" && $3 == "tmpfs" {found=1} END {exit !found}' /proc/mounts
  printf 'Only proxy publishes a port; PostgreSQL uses isolated tmpfs.\n'
fi
"${compose[@]}" ps
binding=$("${compose[@]}" port proxy 8080)
[[ "$binding" =~ ^127\.0\.0\.1:[0-9]+$ && "$binding" != 127.0.0.1:8081 ]]
if [[ -n "$port" ]]; then
  [[ "$binding" == "127.0.0.1:$port" ]]
  proxy_id=$("${compose[@]}" ps -q proxy)
  db_id=$("${compose[@]}" ps -q db)
  docker inspect --format '{{json .NetworkSettings.Ports}}' "$proxy_id" "$api_id" "$db_id" |
    python3 -c '
import json
import sys
ports = [{k: v for k, v in (json.loads(line) or {}).items() if v} for line in sys.stdin]
for service, bindings in zip(("proxy", "api", "db"), ports):
    print(f"docker_runtime_ports_{service}={json.dumps(bindings, sort_keys=True)}")
expected = {"8080/tcp": [{"HostIp": "127.0.0.1", "HostPort": "8080"}]}
if ports != [expected, {}, {}]:
    raise SystemExit("Unexpected live Docker port bindings")
'
fi
base_url="http://$binding"
printf 'http_base_url=%s\n' "$base_url"
python3 -u - "$base_url" "$image_id" "$image_revision" "$image_version" "${compose[@]}" <<'PYTHON'
import json
import os
import subprocess
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import build_opener, ProxyHandler, Request

base = sys.argv[1]
image_id = sys.argv[2]
revision = sys.argv[3] or None
version = sys.argv[4]
compose = sys.argv[5:]
opener = build_opener(ProxyHandler({}))

def request(method, path, status, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = Request(base + path, data=data, method=method, headers={"Content-Type": "application/json"})
    try:
        response = opener.open(req, timeout=5)
    except HTTPError as error:
        response = error
    with response:
        print(f"{method} {path} HTTP {response.status}")
        if response.status != status:
            raise RuntimeError(f"{method} {path}: expected HTTP {status}, got {response.status}")
        return json.load(response) if status != 204 else None

assert request("GET", "/healthz", 200) == {"status": "ok"}
assert request("GET", "/readyz", 200) == {"status": "ready"}
if version:
    expected_version = {"application": "raceops", "version": version, "git_sha": revision}
    reported = request("GET", "/version", 200)
    assert reported == expected_version
    print(f"/version matches OCI labels: {json.dumps(reported, sort_keys=True)}")
collection = "/api/equipment"
assert request("GET", collection, 200) == {"equipment": []}
payload = {"name": "Casque CI", "category": "Protection", "status": "available"}
created = request("POST", collection, 201, payload)
assert all(created[field] == value for field, value in payload.items())
item = f"{collection}/{created['id']}"
assert request("GET", item, 200) == created
changed = {"status": "maintenance"}
assert request("PATCH", item, 200, changed) == {**created, **changed}
request("PATCH", item, 400, {"status": "invalid"})
if os.environ.get("RACEOPS_VERIFY_API_RECREATE") == "1":
    def container_id(service):
        return subprocess.check_output([*compose, "ps", "-q", service], text=True).strip()

    before = {service: container_id(service) for service in ("api", "db", "proxy")}
    subprocess.run(
        [*compose, "up", "-d", "--no-build", "--no-deps", "--pull", "never",
         "--force-recreate", "--wait", "--wait-timeout", "120", "api"],
        check=True,
    )
    after = {service: container_id(service) for service in before}
    assert before["api"] != after["api"]
    assert before["db"] == after["db"] and before["proxy"] == after["proxy"]
    running = subprocess.check_output(
        ["docker", "inspect", "--format", "{{.Image}}", after["api"]], text=True
    ).strip()
    assert running == image_id
    for attempt in range(6):
        try:
            assert request("GET", "/healthz", 200) == {"status": "ok"}
            assert request("GET", "/readyz", 200) == {"status": "ready"}
            if version:
                assert request("GET", "/version", 200) == expected_version
            assert request("GET", item, 200) == {**created, **changed}
        except (RuntimeError, URLError):
            if attempt == 5:
                raise
            time.sleep(2)
        else:
            break
    print("API recreated with the same image ID; equipment, PostgreSQL and NGINX unchanged.")
request("DELETE", item, 204)
request("GET", item, 404)
assert request("GET", collection, 200) == {"equipment": []}
PYTHON
