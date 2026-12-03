#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

project=${1:?Usage: bash raceops/scripts/deploy.sh PROJECT WORKSPACE IMMUTABLE_IMAGE}
workspace=${2:?Specify the private demonstration workspace}
candidate=${3:?Specify a local sha256 image ID or a RaceOps GHCR digest reference}
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }
die() { log "$2" >&2; exit "$1"; }
valid_ref() {
  [[ "$1" =~ ^(ghcr\.io/gaetanflandin/containerization-technologies-esilv/raceops-api@)?sha256:[a-f0-9]{64}$ ]]
}

[[ "$project" =~ ^raceops-release-[a-f0-9]{16}$ ]] || die 64 'Refusing project outside the RaceOps release demo.'
[[ "$workspace" =~ ^/tmp/raceops-release\.[[:alnum:]]{8}$ && -d "$workspace" && ! -L "$workspace" ]] ||
  die 64 'Unexpected release workspace.'
[[ "$(stat -c '%a %u' "$workspace")" == "700 $(id -u)" ]] || die 64 'Workspace must be private and owned by the operator.'
valid_ref "$candidate" || die 64 'Mutable image references are refused.'
export RACEOPS_SECRET_GID="$(stat -c '%g' "$workspace/secrets/db_password")"
export RACEOPS_CI_IMAGE="$candidate"
compose=(docker compose --project-name "$project" -f "$workspace/compose.yaml" \
  -f "$workspace/compose.demo.yaml" -f "$workspace/compose.release.yaml")
exec {lock_fd}>"$workspace/deploy.lock"
flock -n "$lock_fd" || die 75 'Another deployment holds the project lock.'
pending="$workspace/pending-release"
[[ ! -e "$pending" && ! -L "$pending" ]] || die 75 'Previous deployment requires reconciliation; pending record retained.'

service_id() {
  local service=$1 id identity
  id=$("${compose[@]}" ps --all -q "$service") || return
  [[ "$id" =~ ^[a-f0-9]{64}$ ]] || return 1
  identity=$(docker inspect --format '{{.Name}} {{index .Config.Labels "com.docker.compose.project.working_dir"}} {{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.service"}} {{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{end}}{{end}}' "$id") || return
  [[ "$identity" == "/$project-$service-1 $workspace $project $service " ]] || return 1
  printf '%s\n' "$id"
}

api=$(service_id api) || die 64 'Unexpected API container.'
db=$(service_id db) || die 64 'Unexpected PostgreSQL container.'
proxy=$(service_id proxy) || die 64 'Unexpected proxy container.'
docker exec "$db" awk '$2 == "/var/lib/postgresql/data" && $3 == "tmpfs" {found=1} END {exit !found}' /proc/mounts ||
  die 64 'Refusing database storage other than tmpfs.'

endpoint=$("${compose[@]}" port proxy 8080)
[[ "$endpoint" =~ ^127\.0\.0\.1:[0-9]+$ && "$endpoint" != 127.0.0.1:8081 ]] || die 64 'Unexpected proxy endpoint.'
previous=$(docker inspect --format '{{.Config.Image}}' "$api")
previous_id=$(docker inspect --format '{{.Image}}' "$api")
valid_ref "$previous" || die 64 'Running API has no supported immutable reference.'
[[ "$(docker image inspect --format '{{.Id}}' "$previous")" == "$previous_id" ]] ||
  die 64 'Running reference does not identify a locally available rollback image.'
target_id=$(docker image inspect --format '{{.Id}}' "$candidate") || die 64 'Candidate image must be available locally.'
log "project=$project previous_ref=$previous previous_id=$previous_id previous_api=$api candidate_ref=$candidate candidate_id=$target_id db=$db proxy=$proxy"

verify_release() {
  local ref=$1 expected=$2 active status endpoint_path
  active=$(service_id api) || return
  [[ "$(docker inspect --format '{{.Config.Image}} {{.Image}} {{.State.Running}} {{.State.Health.Status}}' "$active")" == "$ref $expected true healthy" ]] || return 1
  [[ "$(service_id db)" == "$db" && "$(service_id proxy)" == "$proxy" ]] || return 1
  for status in "$db" "$proxy"; do
    [[ "$(docker inspect --format '{{.State.Running}} {{.State.Health.Status}}' "$status")" == 'true healthy' ]] || return 1
  done
  for endpoint_path in healthz readyz; do
    [[ "$(curl --noproxy '*' -sS --max-time 2 -o /dev/null -w '%{http_code}' "http://$endpoint/$endpoint_path")" == 200 ]] || return 1
  done
  log "verified ref=$ref image_id=$expected api=$active db=$db proxy=$proxy docker_health=healthy healthz=200 readyz=200"
}

activate() {
  local ref=$1 expected=$2 attempt
  RACEOPS_CI_IMAGE="$ref" "${compose[@]}" up -d --no-build --no-deps --pull never --wait --wait-timeout 20 api || return
  for attempt in 1 2 3 4 5; do
    if verify_release "$ref" "$expected"; then return 0; fi
    sleep 1
  done
  return 1
}

diagnostics() {
  local active
  active=$(service_id api) || return 0
  docker inspect --format 'api={{.Id}} ref={{.Config.Image}} image={{.Image}} state={{.State.Status}} health={{.State.Health.Status}}{{range .State.Health.Log}}{{printf "\n"}}probe_end={{.End}} probe_exit={{.ExitCode}}{{end}}' "$active" || true
  docker exec "$active" python -c '
from urllib.request import urlopen
from urllib.error import HTTPError
for path in ("healthz", "readyz"):
    try:
        with urlopen(f"http://127.0.0.1:8000/{path}", timeout=2) as response:
            print(f"direct {path} HTTP {response.status}")
    except HTTPError as error:
        print(f"direct {path} HTTP {error.code}")
' || true
}

verify_release "$previous" "$previous_id" || die 64 'Baseline has not passed readiness; nothing deployed.'
printf 'started_utc=%s\nproject=%s\nprevious_ref=%s\nprevious_id=%s\ncandidate_ref=%s\ncandidate_id=%s\n' \
  "$(date -u +%FT%TZ)" "$project" "$previous" "$previous_id" "$candidate" "$target_id" > "$pending"
log 'phase=candidate_start'
candidate_status=0
activate "$candidate" "$target_id" || candidate_status=$?
log "candidate_exit=$candidate_status"
if (( candidate_status == 0 )); then
  rm -- "$pending"
  log 'result=deployed exit=0'
  exit 0
fi

diagnostics
log 'phase=rollback_start'
rollback_status=0
activate "$previous" "$previous_id" || rollback_status=$?
log "rollback_exit=$rollback_status"
if (( rollback_status == 0 )); then
  rm -- "$pending"
  die 20 'result=rollback_verified exit=20'
fi
diagnostics
printf 'recovery_failed_utc=%s\ncandidate_exit=%s\nrollback_exit=%s\n' \
  "$(date -u +%FT%TZ)" "$candidate_status" "$rollback_status" >> "$pending"
die 21 'result=rollback_unverified exit=21 pending_record_retained=true'
