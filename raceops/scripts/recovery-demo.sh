#!/usr/bin/env bash
set -Eeuo pipefail

raceops_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export RACEOPS_CI_IMAGE="${1:?Usage: bash raceops/scripts/recovery-demo.sh LOCAL_IMAGE}"
image_id=$(docker image inspect --format '{{.Id}}' "$RACEOPS_CI_IMAGE")
stage=$(mktemp -d /tmp/raceops-recovery.XXXXXXXX)
project="raceops-recovery-$(openssl rand -hex 8)"
backup_name="phase5a-${project#raceops-recovery-}"
compose=(docker compose --project-name "$project" -f "$stage/compose.yaml" -f "$stage/compose.recovery.yaml")
may_have_containers=false

check_project_storage() {
  local ids id details
  ids=$(docker ps -aq --filter "label=com.docker.compose.project=$project")
  for id in $ids; do
    details=$(docker inspect --format '{{.Name}} {{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{end}}{{end}}' "$id")
    case "$details" in
      "/$project-db-1 "|"/$project-api-1 "|"/$project-proxy-1 ") ;;
      *) printf 'Unexpected container or named volume in recovery project.\n' >&2; return 1 ;;
    esac
  done
}

cleanup() {
  if [[ "$may_have_containers" == true ]]; then
    if ! check_project_storage || ! "${compose[@]}" down; then
      printf 'Recovery cleanup stopped. Inspect project %s and directory %s.\n' "$project" "$stage" >&2
      exit 1
    fi
  fi
  rm -f -- "$stage/compose.yaml" "$stage/compose.recovery.yaml" "$stage/nginx.conf" \
    "$stage/schema.sql" "$stage/secrets/db_password"
  if [[ -d "$stage/secrets" ]]; then rmdir -- "$stage/secrets"; fi
  rmdir -- "$stage"
}
trap cleanup EXIT

test -z "$(docker ps -aq --filter "label=com.docker.compose.project=$project")"
test -z "$(docker volume ls -q --filter "label=com.docker.compose.project=$project")"
cp "$raceops_dir/"{compose.yaml,nginx.conf,schema.sql} "$stage/"
cp "$raceops_dir/ci/compose.yaml" "$stage/compose.recovery.yaml"
mkdir -m 700 "$stage/secrets"
(umask 077; openssl rand -hex 32 > "$stage/secrets/db_password")
chmod 0440 "$stage/secrets/db_password"
export RACEOPS_SECRET_GID="$(stat -c '%g' "$stage/secrets/db_password")"

"${compose[@]}" config --format json | python3 -c '
import json, sys
config = json.load(sys.stdin)
assert not config.get("volumes")
storage = [mount for mount in config["services"]["db"]["volumes"]
           if mount["target"] == "/var/lib/postgresql/data"]
assert len(storage) == 1 and storage[0]["type"] == "tmpfs"
'
may_have_containers=true
printf 'started_utc=%s\nrecovery_project=%s\ndb_storage=isolated_tmpfs\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$project"
"${compose[@]}" up -d --no-build --wait --wait-timeout 120
check_project_storage
api_id=$("${compose[@]}" ps -q api)
test "$(docker inspect --format '{{.Image}}' "$api_id")" = "$image_id"
"${compose[@]}" ps

python3 -u - "http://$("${compose[@]}" port proxy 8080)" "$raceops_dir" "$project" "$backup_name" <<'PY'
import json
import subprocess
import sys
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import build_opener, ProxyHandler, Request

base, root, project, name = sys.argv[1:]
root = Path(root)
assert base.startswith("http://127.0.0.1:") and base != "http://127.0.0.1:8081"
opener = build_opener(ProxyHandler({}))

def request(method, path, expected, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = Request(base + path, data=data, method=method, headers={"Content-Type": "application/json"})
    try:
        response = opener.open(req, timeout=5)
    except HTTPError as error:
        response = error
    with response:
        body = response.read()
        if response.status != expected:
            raise RuntimeError(f"{method} {path}: expected HTTP {expected}, got {response.status}")
        print(f"{method} {path} HTTP {response.status} {body.decode().strip()}")
        return json.loads(body) if body else None

print(f"isolated_api={base}")
collection = "/api/equipment"
assert request("GET", collection, 200) == {"equipment": []}
payload = {"name": "Casque phase 5A", "category": "Protection", "status": "maintenance"}
original = request("POST", collection, 201, payload)
assert all(original[key] == value for key, value in payload.items())
assert original.get("id") and original.get("created_at")
item = f"{collection}/{original['id']}"
assert request("GET", item, 200) == original

subprocess.run(["bash", root / "scripts/backup.sh", project, name], check=True)
subprocess.run(["sha256sum", "--check", "--strict", "SHA256SUMS"], cwd=root / "backups" / name, check=True)

request("DELETE", item, 204)
request("GET", item, 404)
assert request("GET", collection, 200) == {"equipment": []}

subprocess.run(["bash", root / "scripts/restore.sh", project, name], check=True)
assert request("GET", "/healthz", 200) == {"status": "ok"}
assert request("GET", "/readyz", 200) == {"status": "ready"}
assert request("GET", item, 200) == original
assert request("GET", collection, 200) == {"equipment": [original]}
print("result=restored_record_matches_original_all_fields")
PY
