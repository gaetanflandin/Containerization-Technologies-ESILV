#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

project=${1:?Usage: bash raceops/scripts/restore.sh PROJECT BACKUP_NAME}
name=${2:?Specify a backup name}
source "$(dirname "${BASH_SOURCE[0]}")/recovery-target.sh"
recovery_target "$project" "$name"
backup_workspace "$name"

if [[ -L "$bundle" || ! -f "$bundle/database.dump" || -L "$bundle/database.dump" ||
      ! -f "$bundle/SHA256SUMS" || -L "$bundle/SHA256SUMS" ]]; then
  printf 'Backup archive or checksum is missing or is a symbolic link.\n' >&2
  exit 1
fi

# Verify and restore the same private copy of the archive.
restore_input=$(mktemp /tmp/raceops-restore.XXXXXXXX)
trap 'rm -f -- "$restore_input"' EXIT
cat "$bundle/database.dump" > "$restore_input"
checksum="$(sha256sum < "$restore_input")"
checksum="${checksum%% *}  database.dump"
if [[ "$checksum" != "$(cat "$bundle/SHA256SUMS")" ]]; then
  printf 'SHA-256 verification failed. PostgreSQL was not modified.\n' >&2
  exit 1
fi
printf 'checksum_result=verified\n'

docker exec -i --user 70:70 "$container" pg_restore --no-password --username raceops \
  --dbname raceops --clean --if-exists --single-transaction --exit-on-error \
  --no-owner --no-acl < "$restore_input"
record_operation restore
