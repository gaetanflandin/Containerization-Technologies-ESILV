#!/usr/bin/env bash
set -Eeuo pipefail

raceops_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export RACEOPS_CI_IMAGE="${1:?Usage: bash raceops/ci/smoke.sh LOCAL_IMAGE}"
image_id=$(docker image inspect --format '{{.Id}}' "$RACEOPS_CI_IMAGE")
stage=$(mktemp -d)
project="raceops-ci-$(openssl rand -hex 8)"
compose=(docker compose --project-name "$project" -f "$stage/compose.yaml" -f "$stage/compose.ci.yaml")

cleanup() {
  local result=$?
  if (( result != 0 )); then
    "${compose[@]}" ps -a >&2 || true
  fi
  if "${compose[@]}" down; then
    rm -rf -- "$stage"
  else
    printf 'Failed to remove CI project %s\n' "$project" >&2
    exit 1
  fi
}
trap cleanup EXIT

cp "$raceops_dir/"{compose.yaml,nginx.conf,schema.sql} "$stage/"
cp "$raceops_dir/ci/compose.yaml" "$stage/compose.ci.yaml"
mkdir -m 700 "$stage/secrets"
(umask 077; openssl rand -hex 32 > "$stage/secrets/db_password")
chmod 0440 "$stage/secrets/db_password"
export RACEOPS_SECRET_GID="$(stat -c '%g' "$stage/secrets/db_password")"

"${compose[@]}" config --quiet
"${compose[@]}" up -d --no-build --wait --wait-timeout 120
api_id=$("${compose[@]}" ps -q api)
test "$(docker inspect --format '{{.Image}}' "$api_id")" = "$image_id"
"${compose[@]}" ps
base_url="http://$("${compose[@]}" port proxy 8080)"
python3 - "$base_url" <<'PY'
import json
import sys
from urllib.error import HTTPError
from urllib.request import build_opener, ProxyHandler, Request

base = sys.argv[1]
opener = build_opener(ProxyHandler({}))

def request(method, path, status, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = Request(base + path, data=data, method=method, headers={"Content-Type": "application/json"})
    try:
        response = opener.open(req, timeout=5)
    except HTTPError as error:
        response = error
    with response:
        if response.status != status:
            raise RuntimeError(f"{method} {path}: expected HTTP {status}, got {response.status}")
        print(f"{method} {path} HTTP {response.status}")
        return json.load(response) if status != 204 else None

assert request("GET", "/healthz", 200) == {"status": "ok"}
assert request("GET", "/readyz", 200) == {"status": "ready"}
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
request("DELETE", item, 204)
request("GET", item, 404)
assert request("GET", collection, 200) == {"equipment": []}
PY
