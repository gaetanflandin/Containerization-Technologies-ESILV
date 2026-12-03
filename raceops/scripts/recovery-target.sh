#!/usr/bin/env bash
# Sourced by the backup and restore scripts.
recovery_target() {
  local project=$1 name=$2 identity
  if [[ ! "$project" =~ ^raceops-recovery-[a-f0-9]{16}$ || ! "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,80}$ ]]; then
    printf 'Expected a raceops-recovery-<16 hex digits> project and a simple backup name.\n' >&2
    return 1
  fi

  container=$(docker container inspect --format '{{.Id}}' "${project}-db-1")
  identity=$(docker container inspect --format '{{.Name}} {{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.service"}} {{.State.Running}} {{len .HostConfig.PortBindings}}' "$container")
  if [[ "$identity" != "/${project}-db-1 $project db true 0" ]]; then
    printf 'Unexpected PostgreSQL container identity or host port binding.\n' >&2
    return 1
  fi
  if ! docker exec "$container" awk '
    $2 == "/var/lib/postgresql/data" && $3 == "tmpfs" { found = 1 }
    END { exit !found }
  ' /proc/mounts; then
    printf 'Refusing to operate without isolated PostgreSQL tmpfs storage.\n' >&2
    return 1
  fi
  database_details=$(docker exec --user 70:70 "$container" psql --no-password -XAt \
    --set ON_ERROR_STOP=1 --username raceops --dbname raceops \
    --command "SELECT current_database() || '|' || current_user || '|' || current_setting('server_version')")
  if [[ "$database_details" != raceops\|raceops\|16.* ]]; then
    printf 'Unexpected PostgreSQL database, role or major version.\n' >&2
    return 1
  fi
}

backup_workspace() {
  backup_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/backups"
  if [[ -L "$backup_root" ]]; then
    printf 'Refusing a symbolic link for the backup directory.\n' >&2
    return 1
  fi
  bundle="$backup_root/$1"
}

record_operation() {
  printf 'operation=%s\nutc=%s\nproject=%s\ncontainer_id=%s\ndatabase=%s\nrole=%s\npostgresql=%s\nbackup=%s\nsha256=%s\n' \
    "$1" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$project" "$container" \
    "${database_details%%|*}" raceops "${database_details##*|}" "$name/database.dump" "${checksum%% *}"
}
