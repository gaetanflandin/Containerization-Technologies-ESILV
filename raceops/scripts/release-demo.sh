#!/usr/bin/env bash
set -Eeuo pipefail

scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$scripts")
workspace=$(mktemp -d /tmp/raceops-release.XXXXXXXX)
key=$(openssl rand -hex 8)
project="raceops-release-$key"
tag_a="raceops-release-a:$key"
tag_b="raceops-release-defective-fixture:$key"
tag_c="raceops-release-c:$key"
compose=(docker compose --project-name "$project" -f "$workspace/compose.yaml" \
  -f "$workspace/compose.demo.yaml" -f "$workspace/compose.release.yaml")
may_have_containers=false
failure_pid=

check_project_storage() {
  local ids id details
  ids=$(docker ps -aq --filter "label=com.docker.compose.project=$project") || return
  for id in $ids; do
    details=$(docker inspect --format '{{.Name}} {{index .Config.Labels "com.docker.compose.project.working_dir"}} {{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{end}}{{end}}' "$id") || return
    case "$details" in
      "/$project-db-1 $workspace "|"/$project-api-1 $workspace "|"/$project-proxy-1 $workspace ") ;;
      *) printf 'Unexpected recovery resource; refusing cleanup.\n' >&2; return 1 ;;
    esac
  done
}

cleanup() {
  if [[ -n "$failure_pid" ]]; then wait "$failure_pid" || true; fi
  if [[ "$may_have_containers" == true ]]; then
    if ! check_project_storage || ! "${compose[@]}" down; then
      printf 'Cleanup stopped for project %s and workspace %s.\n' "$project" "$workspace" >&2
      exit 1
    fi
  fi
  rm -f -- "$workspace/compose.yaml" "$workspace/compose.demo.yaml" "$workspace/compose.release.yaml" \
    "$workspace/schema.sql" "$workspace/nginx.conf" "$workspace/secrets/db_password" \
    "$workspace/deploy.lock" "$workspace/pending-release"
  if [[ -d "$workspace/secrets" ]]; then rmdir -- "$workspace/secrets"; fi
  rmdir -- "$workspace"
}
trap cleanup EXIT

printf 'started_utc=%s\nproject=%s\n' "$(date -u +%FT%TZ)" "$project"
docker version --format 'Docker client={{.Client.Version}} server={{.Server.Version}}'
docker compose version
test -z "$(docker ps -aq --filter "label=com.docker.compose.project=$project")"
test -z "$(docker volume ls -q --filter "label=com.docker.compose.project=$project")"
cp "$root/"{compose.yaml,nginx.conf,schema.sql} "$workspace/"
cp "$root/ci/compose.yaml" "$workspace/compose.demo.yaml"
cp "$scripts/compose.release.yaml" "$workspace/"
mkdir -m 700 "$workspace/secrets"
(umask 077; openssl rand -hex 32 > "$workspace/secrets/db_password")
chmod 0440 "$workspace/secrets/db_password"
export RACEOPS_SECRET_GID="$(stat -c '%g' "$workspace/secrets/db_password")"

docker build --label "org.opencontainers.image.version=phase5b-demo-a-$key" --tag "$tag_a" "$root"
docker build --label "org.opencontainers.image.version=phase5b-demo-c-$key" --tag "$tag_c" "$root"
docker build --build-arg "HEALTHY_BASE=$tag_a" --tag "$tag_b" "$scripts/fixtures/defective-release"
a=$(docker image inspect --format '{{.Id}}' "$tag_a")
b=$(docker image inspect --format '{{.Id}}' "$tag_b")
c=$(docker image inspect --format '{{.Id}}' "$tag_c")
[[ "$a" != "$b" && "$a" != "$c" && "$b" != "$c" ]]
printf 'healthy_A_local_id=%s\ndefective_B_local_id=%s\nhealthy_C_local_id=%s\n' "$a" "$b" "$c"

export RACEOPS_CI_IMAGE="$a"
"${compose[@]}" config --quiet
"${compose[@]}" config --format json | python3 -c '
import json, sys
model = json.load(sys.stdin)
assert not model.get("volumes")
storage = [m for m in model["services"]["db"]["volumes"] if m["target"] == "/var/lib/postgresql/data"]
assert len(storage) == 1 and storage[0]["type"] == "tmpfs"
'
may_have_containers=true
"${compose[@]}" up -d --no-build --wait --wait-timeout 120
check_project_storage
"${compose[@]}" ps
db=$("${compose[@]}" ps -q db)
proxy=$("${compose[@]}" ps -q proxy)
api_a=$("${compose[@]}" ps -q api)
test "$(docker inspect --format '{{.Image}}' "$api_a")" = "$a"
endpoint=$("${compose[@]}" port proxy 8080)
[[ "$endpoint" =~ ^127\.0\.0\.1:[0-9]+$ && "$endpoint" != 127.0.0.1:8081 ]]
base="http://$endpoint"
get() { curl --noproxy '*' -fsS --max-time 4 "$base$1"; }
printf 'baseline_api=%s db=%s proxy=%s\n' "$api_a" "$db" "$proxy"
get /healthz
get /readyz
original=$(curl --noproxy '*' -fsS --max-time 4 -H 'Content-Type: application/json' \
  --data '{"name":"Casque Phase 5B","category":"Protection","status":"available"}' "$base/api/equipment")
id=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])' <<< "$original")
item="/api/equipment/$id"
test "$(get "$item")" = "$original"
printf 'equipment_before=%s\n' "$original"

status=0
bash "$scripts/deploy.sh" "$project" "$workspace" "$b" || status=$?
printf 'failure_and_recovery_exit=%s\n' "$status"
test "$status" = 20
restored_api=$("${compose[@]}" ps -q api)
test "$restored_api" != "$api_a"
test "$(docker inspect --format '{{.Image}}' "$restored_api")" = "$a"
test "$("${compose[@]}" ps -q db)" = "$db"
test "$("${compose[@]}" ps -q proxy)" = "$proxy"
restored=$(get "$item")
test "$restored" = "$original"
printf 'equipment_after_rollback=%s\napi_restored=%s db_unchanged=%s proxy_unchanged=%s\n' "$restored" "$restored_api" "$db" "$proxy"

status=0
bash "$scripts/deploy.sh" "$project" "$workspace" "$c" || status=$?
printf 'normal_deployment_exit=%s\n' "$status"
test "$status" = 0
test "$(docker inspect --format '{{.Image}}' "$("${compose[@]}" ps -q api)")" = "$c"
test "$(get "$item")" = "$original"

# Fault in the recovery path: stop only the isolated proxy after B is running.
bash "$scripts/deploy.sh" "$project" "$workspace" "$b" &
failure_pid=$!
observed=false
for attempt in $(seq 1 50); do
  active=$("${compose[@]}" ps -q api)
  if [[ -n "$active" && "$(docker inspect --format '{{.Image}}' "$active" 2>/dev/null || true)" == "$b" ]]; then
    observed=true
    break
  fi
  sleep 0.2
done
test "$observed" = true
status=0
bash "$scripts/deploy.sh" "$project" "$workspace" "$a" || status=$?
printf 'concurrent_attempt_exit=%s\n' "$status"
test "$status" = 75
docker stop "$proxy" >/dev/null
printf 'isolated_proxy_stopped=%s utc=%s\n' "$proxy" "$(date -u +%FT%TZ)"
status=0
wait "$failure_pid" || status=$?
failure_pid=
printf 'unverified_rollback_exit=%s\n' "$status"
test "$status" = 21
test "$(docker inspect --format '{{.Image}}' "$("${compose[@]}" ps -q api)")" = "$c"
test "$("${compose[@]}" ps -q db)" = "$db"
test "$("${compose[@]}" ps -a -q proxy)" = "$proxy"
cat "$workspace/pending-release"
status=0
bash "$scripts/deploy.sh" "$project" "$workspace" "$a" || status=$?
printf 'pending_operation_refusal_exit=%s\n' "$status"
test "$status" = 75
printf 'result=all_release_scenarios_verified utc=%s\n' "$(date -u +%FT%TZ)"
