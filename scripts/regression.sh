#!/usr/bin/env bash
set -Eeuo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
requested_image="${DELIVERY_API_IMAGE:-}"
requested_sha="${EXPECTED_GIT_SHA:-}"
case "${1:-}" in
  "") test "$#" -eq 0; readonly_only=false ;;
  --read-only) test "$#" -eq 1; readonly_only=true ;;
  *) printf 'Usage: %s [--read-only]\n' "$0" >&2; exit 64 ;;
esac
source "$script_dir/release-runbook.sh"
source "$script_dir/course-env.sh"
source "$APP_ROOT/release.env"
baseline_image=$DELIVERY_API_IMAGE
DELIVERY_API_IMAGE="${requested_image:-${REGRESSION_IMAGE_REF:-$baseline_image}}"
valid_release_ref "$DELIVERY_API_IMAGE" || { release_error 'Regression requires an immutable GHCR digest.'; exit 64; }
export DELIVERY_API_IMAGE
cd -- "$APP_ROOT"

export BASE_URL="${BASE_URL:-http://127.0.0.1:${COURSE_HTTP_PORT:-8080}}"
baseline_sha=07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955
export EXPECTED_GIT_SHA="${requested_sha:-$baseline_sha}"
compose=(docker compose -p "$COURSE_COMPOSE_PROJECT")
td03="$APP_ROOT/evidence/TD03"

write_test=false
if ! "$readonly_only" && [[ -n "$requested_image" && "$requested_image" != "$baseline_image" ]]; then
  state_dir="$APP_ROOT/deploy/state"
  [[ ! -L "$APP_ROOT/deploy" && ! -L "$state_dir" &&
     "$(stat -c '%a %u' "$state_dir" 2>/dev/null)" == "700 $(id -u)" &&
     -f "$state_dir/lock" && ! -L "$state_dir/lock" ]] ||
    { release_error 'No verified deployment state for write regression.'; exit 1; }
  exec {regression_lock}<"$state_dir/lock"
  flock -n -x "$regression_lock" || { release_error 'Release operation in progress.'; exit 1; }
  [[ ! -e "$state_dir/pending-operation" && ! -L "$state_dir/pending-operation" &&
     ! -e "$state_dir/pending" && ! -L "$state_dir/pending" &&
     ! -e "$state_dir/releases" && ! -L "$state_dir/releases" &&
     ! -L "$state_dir/current-image" && ! -L "$state_dir/previous-image" &&
     "$(cat "$state_dir/current-image")" == "$requested_image" &&
     "$(cat "$state_dir/previous-image")" == "$baseline_image" ]] ||
    { release_error 'Regression target differs from verified deployment state.'; exit 1; }
  approval=$(python3 "$script_dir/verify-release-approval.py" evidence/TD06 "$requested_image" "$baseline_image" \
    "${TD06_DEPLOYER:-}" "${TD06_AUTHORIZED_REVIEWER:-}")
  labels=$(release_oci "$DELIVERY_API_IMAGE")
  read -r revision version <<< "$labels"
  [[ "$revision" == "${approval%% *}" ]] ||
    { release_error 'Image OCI revision differs from the approved SHA.'; exit 1; }
  validate_release_model "$DELIVERY_API_IMAGE"
  write_test=true
elif ! "$readonly_only" && [[ "$requested_image" == "$baseline_image" ]]; then
  # P is the historical release. Its regression only reads the existing records.
  [[ "$baseline_image" == "$(sed -n 's/^image=//p' evidence/TD06/previous-release.txt)" &&
     "$baseline_image" == "$(cat evidence/TD05/scanned-digest.txt)" ]] ||
    { release_error 'Regression baseline differs from the recorded known-good image.'; exit 1; }
  labels=$(release_oci "$DELIVERY_API_IMAGE")
  read -r revision version <<< "$labels"
  [[ "$revision" == "$baseline_sha" ]] ||
    { release_error 'Baseline OCI revision differs from the known-good SHA.'; exit 1; }
fi

for service in db api proxy; do
  id=$("${compose[@]}" ps -q "$service")
  if [[ -z "$id" ]]; then
    printf 'Missing running service: %s\n' "$service" >&2
    exit 1
  fi
  bindings=$(docker inspect "$id" --format '{{json .HostConfig.PortBindings}}')
  expected='{}'
  if [[ "$service" == proxy ]]; then
    expected='{"8080/tcp":[{"HostIp":"127.0.0.1","HostPort":"8080"}]}'
  fi
  if [[ "$bindings" != "$expected" ]]; then
    printf 'Unexpected host port bindings for %s: %s\n' "$service" "$bindings" >&2
    exit 1
  fi
  if [[ "$service" == api && "$(docker inspect "$id" --format '{{.Config.Image}}')" != "$DELIVERY_API_IMAGE" ]]; then
    printf 'API image differs from the immutable release reference.\n' >&2
    exit 1
  fi
  printf 'PASS: %s host port bindings %s\n' "$service" "$bindings"
done
printf 'PASS: API container uses the release image %s\n' "$DELIVERY_API_IMAGE"

# The caller's SHA is an HTTP assertion. The approved OCI SHA separately guards mutation.
bash "$script_dir/smoke.sh"
if "$write_test" && [[ "$revision" != "$EXPECTED_GIT_SHA" ]]; then
  release_error 'HTTP assertion matched a SHA different from the approved OCI revision.'
  exit 1
fi

sql_rows=$("${compose[@]}" exec -T --user postgres db psql -X -w -qAt -v ON_ERROR_STOP=1 \
  -U delivery -d delivery -c 'BEGIN READ ONLY;
  SELECT row_to_json(item)::text
  FROM (SELECT id, name, created_at FROM public.items WHERE id IN (1, 2) ORDER BY id) AS item;
  COMMIT;')
api_item=$(curl --fail --silent --show-error --max-time 5 "$BASE_URL/api/items/2")

python3 - "$td03" "$sql_rows" "$api_item" <<'PY'
import json
import sys
from pathlib import Path

evidence = Path(sys.argv[1])
expected_rows = [
    json.loads(line) for line in (evidence / "step4-original-records.jsonl").read_text().splitlines()
]
actual_rows = [json.loads(line) for line in sys.argv[2].splitlines()]

prefix = "API_RECORD="
expected_api, = [
    json.loads(line.removeprefix(prefix))
    for line in (evidence / "step3-after.txt").read_text().splitlines()
    if line.startswith(prefix)
]
actual_api = json.loads(sys.argv[3])

if [row["id"] for row in expected_rows] != [1, 2] or actual_rows != expected_rows:
    raise SystemExit(f"SQL regression: expected {expected_rows!r}, observed {actual_rows!r}")
if expected_api["id"] != 2 or actual_api != expected_api:
    raise SystemExit(f"API regression: expected {expected_api!r}, observed {actual_api!r}")

for row in actual_rows:
    print("PASS: SQL row matches TD03 " + json.dumps(row, sort_keys=True))
print("PASS: GET /api/items/2 matches TD03 " + json.dumps(actual_api, sort_keys=True))
PY

if "$write_test"; then
  bash "$script_dir/verify_runtime_contract.sh" --release "$DELIVERY_API_IMAGE" "$revision" "$version"
  snapshot_infrastructure() {
    local service id
    for service in db proxy; do
      id=$("${compose[@]}" ps -q "$service") || return
      docker inspect "$id" --format '{{.Id}} {{.State.StartedAt}}' || return
    done
    docker volume inspect td03-pgdata td03-pgsecret --format '{{.Name}} {{.CreatedAt}} {{json .Labels}}'
  }
  infrastructure=$(snapshot_infrastructure)
  before=$("${compose[@]}" ps -q api)
  marker=$(python3 -c 'from uuid import uuid4; print("td06-regression-" + uuid4().hex)')
  printf 'Regression marker: %s\n' "$marker"
  created=$(curl --fail --silent --show-error --max-time 10 --write-out '\n%{http_code}' \
    -H 'Content-Type: application/json' --data "{\"name\":\"$marker\"}" "$BASE_URL/api/items")
  [[ "${created##*$'\n'}" == 201 ]]
  created=${created%$'\n'*}
  item_id=$(python3 - "$marker" "$created" <<'PY'
import json
import sys
item = json.loads(sys.argv[2])
if not (type(item.get("id")) is int and item["id"] > 0 and
        item.get("name") == sys.argv[1] and item.get("created_at")):
    raise SystemExit("Unexpected API creation response")
print(item["id"])
PY
)
  read_created_item() {
    local observed
    observed=$(curl --fail --silent --show-error --max-time 5 "$BASE_URL/api/items/$item_id") || return
    python3 - "$created" "$observed" <<'PY'
import json
import sys
if json.loads(sys.argv[1]) != json.loads(sys.argv[2]):
    raise SystemExit("Regression item differs from creation response")
print("PASS: regression item matches", sys.argv[2])
PY
  }
  read_created_item
  "${compose[@]}" up --detach --force-recreate --no-deps --no-build --pull never --wait --wait-timeout 120 api
  after=$("${compose[@]}" ps -q api)
  [[ "$after" != "$before" && "$after" =~ ^[a-f0-9]{64}$ ]]
  [[ "$(snapshot_infrastructure)" == "$infrastructure" ]]
  bash "$script_dir/verify_runtime_contract.sh" --release "$DELIVERY_API_IMAGE" "$revision" "$version"
  read_created_item
  bash "$script_dir/regression.sh" --read-only
  printf 'PASS: item %s persisted, only API changed (%s -> %s), candidate remains active.\n' "$item_id" "$before" "$after"
fi
