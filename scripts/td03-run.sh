#!/usr/bin/env bash
set +x
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$script_dir/course-env.sh"
source "${RELEASE_ENV_FILE:-$APP_ROOT/release.env}"

network=td03-private
data_volume=td03-pgdata
secret_volume=td03-pgsecret
schema="$APP_ROOT/db/init/001-schema.sql"
secret_file=/run/secrets/postgres_password.txt
# Public defaults from .env.example and the application configuration.
database=delivery
database_user=delivery

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ "$POSTGRES_IMAGE" =~ @sha256:[0-9a-f]{64}$ ]] || fail "PostgreSQL image is not digest-pinned."
[[ "$DELIVERY_API_IMAGE" =~ ^ghcr\.io/.+@sha256:[0-9a-f]{64}$ ]] || fail "Invalid immutable API release."
[[ -s "$schema" ]] || fail "Missing SQL initialization file."
docker image inspect "$POSTGRES_IMAGE" "$DELIVERY_API_IMAGE" --format '{{json .RepoDigests}}'

owner='{{index .Labels "course.lab"}} {{index .Labels "course.environment"}}'
[[ "$(docker network inspect "$network" --format "$owner {{.Driver}} {{.Internal}}")" == "TD03 $COURSE_ENVIRONMENT_LABEL bridge true" ]] ||
  fail "Conflicting or missing network: $network"
for volume in "$data_volume" "$secret_volume"; do
  [[ "$(docker volume inspect "$volume" --format "$owner {{.Driver}}")" == "TD03 $COURSE_ENVIRONMENT_LABEL local" ]] ||
    fail "Conflicting or missing volume: $volume"
done

labels=(--label course.lab=TD03 --label "course.environment=$COURSE_ENVIRONMENT_LABEL")
secret_mount="type=volume,source=$secret_volume,target=/run/secrets,readonly,volume-nocopy"
common=(--network "$network" "${labels[@]}" --mount "$secret_mount"
  --env "POSTGRES_DB=$database" --env "POSTGRES_USER=$database_user"
  --env "POSTGRES_PASSWORD_FILE=$secret_file")

pg_options=(--memory 256m --cpus 1 --pids-limit 128
  --mount "type=volume,source=$data_volume,target=/var/lib/postgresql/data"
  --mount "type=bind,source=$schema,target=/docker-entrypoint-initdb.d/001-schema.sql,readonly")
api_options=(--memory 256m --cpus 1 --pids-limit 128
  --env "APP_ENVIRONMENT=$COURSE_ENVIRONMENT_LABEL" --env DATABASE_HOST=postgres
  --env "DATABASE_PORT=$COURSE_DATABASE_PRIVATE_PORT")

# Reuse containers created with the same launch arguments. Leave owned
# containers with different settings in place for explicit review.
config_label=course.td03.launch-sha256
pg_config=$(printf '%s\0' "${common[@]}" "${pg_options[@]}" "$POSTGRES_IMAGE" | sha256sum)
api_config=$(printf '%s\0' "${common[@]}" "${api_options[@]}" "$DELIVERY_API_IMAGE" | sha256sum)
pg_config=${pg_config%% *}
api_config=${api_config%% *}
existing=$(docker container ls -a --format '{{.Names}}')
check_container() {
  local name=$1 config=$2
  if grep -Fxq "$name" <<< "$existing"; then
    local ownership
    ownership=$(docker container inspect "$name" --format '{{index .Config.Labels "course.lab"}} {{index .Config.Labels "course.environment"}}')
    [[ "$ownership" == "TD03 $COURSE_ENVIRONMENT_LABEL" ]] || fail "Unrelated container: $name"
    [[ "$(docker container inspect "$name" --format '{{index .Config.Labels "course.td03.launch-sha256"}}')" == "$config" ]] ||
      fail "Existing TD03 container needs configuration review: $name"
  fi
}
check_container postgres "$pg_config"
check_container delivery-api "$api_config"

start_service() {
  local name=$1 config=$2
  shift 2
  if grep -Fxq "$name" <<< "$existing"; then
    if [[ "$(docker container inspect "$name" --format '{{.State.Status}}')" != running ]]; then
      docker start "$name"
    fi
  else
    docker run -d --pull=never --name "$name" --label "$config_label=$config" "${common[@]}" "$@"
  fi
}

start_service postgres "$pg_config" "${pg_options[@]}" "$POSTGRES_IMAGE"
for ((attempt=1; attempt<=60; attempt++)); do
  [[ "$(docker container inspect postgres --format '{{.State.Status}}')" == running ]] ||
    fail "PostgreSQL stopped before readiness."
  # The image's temporary initialization server listens on a Unix socket only.
  if docker exec postgres pg_isready -q -h 127.0.0.1 -p "$COURSE_DATABASE_PRIVATE_PORT" -U "$database_user" -d "$database"; then
    docker exec postgres pg_isready -h 127.0.0.1 -p "$COURSE_DATABASE_PRIVATE_PORT" -U "$database_user" -d "$database"
    relation=$(docker exec --user postgres postgres psql -X -w -v ON_ERROR_STOP=1 \
      -U "$database_user" -d "$database" -Atc "SELECT to_regclass('public.items')")
    [[ "$relation" == items ]] || fail "PostgreSQL schema check failed: public.items is missing."
    printf 'PostgreSQL SQL check: public.items exists in %s\n' "$database"
    start_service delivery-api "$api_config" "${api_options[@]}" "$DELIVERY_API_IMAGE"
    exit 0
  fi
  sleep 1
done
fail "PostgreSQL readiness timed out."
