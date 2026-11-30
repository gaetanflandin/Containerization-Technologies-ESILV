#!/usr/bin/env bash
set -Eeuo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$script_dir/course-env.sh"
source "$APP_ROOT/release.env"
DELIVERY_API_IMAGE="${REGRESSION_IMAGE_REF:-$DELIVERY_API_IMAGE}"
export DELIVERY_API_IMAGE

export BASE_URL="${BASE_URL:-http://127.0.0.1:${COURSE_HTTP_PORT:-8080}}"
export EXPECTED_GIT_SHA="${EXPECTED_GIT_SHA:-07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955}"
compose=(docker compose -p "$COURSE_COMPOSE_PROJECT")
td03="$APP_ROOT/evidence/TD03"

bash "$script_dir/smoke.sh"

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
