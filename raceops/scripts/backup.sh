#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

project=${1:?Usage: bash raceops/scripts/backup.sh PROJECT BACKUP_NAME}
name=${2:?Specify a backup name}
source "$(dirname "${BASH_SOURCE[0]}")/recovery-target.sh"
recovery_target "$project" "$name"
backup_workspace "$name"

mkdir -p -m 700 -- "$backup_root"
mkdir -m 700 -- "$bundle"
complete=false
cleanup_partial() {
  if [[ "$complete" == false ]]; then
    rm -f -- "$bundle/database.dump" "$bundle/SHA256SUMS" "$bundle/backup.txt"
    rmdir -- "$bundle"
  fi
}
trap cleanup_partial EXIT

docker exec --user 70:70 "$container" pg_dump --no-password --format=custom \
  --username raceops --dbname raceops > "$bundle/database.dump"
docker exec -i --user 70:70 "$container" pg_restore --list \
  < "$bundle/database.dump" >/dev/null
checksum=$(cd "$bundle" && sha256sum -- database.dump)
printf '%s\n' "$checksum" > "$bundle/SHA256SUMS"
record_operation backup > "$bundle/backup.txt"
complete=true
cat "$bundle/backup.txt"
