#!/usr/bin/env bash
# Vérifie le checksum d'une sauvegarde, puis la restaure dans une cible JETABLE et séparée.
#
# Usage : bash scripts/restore.sh backups/delivery-<horodatage>.dump [--expect-item ID] [--keep]
#
#   --expect-item ID  échoue si l'item ID n'est pas présent dans la base restaurée
#                     (sert à prouver qu'un item supprimé APRÈS la sauvegarde est récupérable).
#   --keep            garde le conteneur et le volume jetables pour les inspecter.
#
# Garanties :
# - La base de travail (volume td03-pgdata) n'est jamais touchée ni écrasée.
# - La cible jetable n'a ni réseau (--network none) ni port publié.
# - Si le checksum ne correspond pas, rien n'est restauré.
# - En cas d'échec, la sauvegarde et la cible jetable sont conservées pour le diagnostic.
set +x
set -Eeuo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$script_dir/course-env.sh"

secret_volume=${RESTORE_SECRET_VOLUME:-td03-pgsecret}
database=delivery
database_user=delivery
ready_timeout=${RESTORE_READY_TIMEOUT_SECONDS:-60}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}
usage() { fail "Usage : bash scripts/restore.sh <fichier.dump> [--expect-item ID] [--keep]"; }
utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# --- Arguments ---------------------------------------------------------------
[[ $# -ge 1 ]] || usage
dump=$1
shift
expect_item=""
keep=false
while [[ $# -gt 0 ]]; do
  case $1 in
    --expect-item) [[ ${2:-} =~ ^[0-9]+$ ]] || usage; expect_item=$2; shift 2 ;;
    --keep) keep=true; shift ;;
    *) usage ;;
  esac
done

# --- 1. Vérifier l'archive et son checksum AVANT toute action -----------------
[[ -s "$dump" ]] || fail "Archive absente ou vide : $dump"
[[ -s "$dump.sha256" ]] || fail "Checksum absent : $dump.sha256"
[[ "$POSTGRES_IMAGE" =~ @sha256:[0-9a-f]{64}$ ]] || fail "L'image PostgreSQL n'est pas épinglée par digest."
expected=$(cut -d' ' -f1 < "$dump.sha256")
actual=$(sha256_of "$dump")
printf 'Début (UTC)      : %s\n' "$(utc_now)"
printf 'Docker Engine    : %s\n' "$(docker version --format '{{.Server.Version}}')"
printf 'Archive          : %s\n' "$dump"
printf 'SHA-256 attendu  : %s\n' "$expected"
printf 'SHA-256 calculé  : %s\n' "$actual"
[[ "$expected" == "$actual" ]] || fail "Le checksum ne correspond pas : restauration refusée."
printf 'Checksum         : OK\n'
docker volume inspect "$secret_volume" >/dev/null 2>&1 || fail "Volume secret introuvable : $secret_volume"

# --- 2. Créer une cible jetable, nommée et étiquetée -----------------------------
stamp=$(date -u +%Y%m%dt%H%M%Sz)
target="delivery-restore-$stamp"
labels=(--label course.lab=PROJECT --label "course.environment=$COURSE_ENVIRONMENT_LABEL"
  --label course.role=disposable-restore)
! docker container inspect "$target" >/dev/null 2>&1 || fail "Le conteneur $target existe déjà."
! docker volume inspect "$target" >/dev/null 2>&1 || fail "Le volume $target existe déjà."

created=false
cleanup_ok=false
on_exit() {
  [[ "$created" == true ]] || return 0
  if [[ "$cleanup_ok" == true && "$keep" == false ]]; then
    # Suppression ciblée par nom exact, uniquement de ce que ce script a créé.
    docker container rm -f "$target" >/dev/null
    docker volume rm "$target" >/dev/null
    printf 'Nettoyage        : conteneur et volume jetables %s supprimés\n' "$target"
  else
    printf 'Conservé pour inspection : conteneur et volume %s (à supprimer par leur nom exact)\n' "$target" >&2
  fi
}
trap on_exit EXIT

created=true
docker volume create "${labels[@]}" "$target" >/dev/null
docker container run -d --name "$target" "${labels[@]}" \
  --network none \
  --memory 256m --cpus 1 --pids-limit 128 \
  --env "POSTGRES_DB=$database" --env "POSTGRES_USER=$database_user" \
  --env POSTGRES_PASSWORD_FILE=/run/secrets/postgres_password.txt \
  --mount "type=volume,source=$secret_volume,target=/run/secrets,readonly,volume-nocopy" \
  --mount "type=volume,source=$target,target=/var/lib/postgresql/data" \
  "$POSTGRES_IMAGE" >/dev/null
printf 'Cible jetable    : %s (réseau none, aucun port)\n' "$target"
printf 'Liaisons de port : %s\n' "$(docker container inspect "$target" --format '{{json .HostConfig.PortBindings}}')"

# --- 3. Attendre le serveur définitif (TCP local : pas le serveur temporaire d'initialisation)
deadline=$(( $(date +%s) + ready_timeout ))
until docker exec "$target" pg_isready -q -h 127.0.0.1 -U "$database_user" -d "$database"; do
  [[ $(date +%s) -lt $deadline ]] || fail "La cible jetable n'est pas prête après ${ready_timeout}s."
  sleep 1
done
psql_target() { docker exec --user postgres "$target" psql -w -X -qtA -U "$database_user" -d "$database" -c "$1"; }
[[ "$(psql_target "SELECT to_regclass('public.items') IS NULL")" == t ]] ||
  fail "La cible n'est pas vide : public.items existe déjà."
printf 'Cible avant      : vide (public.items absente)\n'

# --- 4. Restaurer : transaction unique, arrêt à la première erreur ----------------
start=$(date +%s)
docker exec -i --user postgres "$target" \
  pg_restore -w -U "$database_user" -d "$database" --exit-on-error --single-transaction < "$dump" ||
  fail "pg_restore a échoué : rien n'a été validé dans la cible (transaction unique)."
elapsed=$(( $(date +%s) - start ))
printf 'Durée restauration : %ss\n' "$elapsed"

# --- 5. Vérifier ce qui a été restauré -------------------------------------------
rows=$(psql_target "SELECT count(*) FROM public.items")
printf 'Items restaurés  : %s\n' "$rows"
printf 'Derniers items (id|name|created_at) :\n'
psql_target "SELECT id, name, created_at FROM public.items ORDER BY id DESC LIMIT 5" | sed 's/^/  /'
if [[ -n "$expect_item" ]]; then
  found=$(psql_target "SELECT id || '|' || name || '|' || created_at FROM public.items WHERE id = $expect_item")
  [[ -n "$found" ]] || fail "L'item $expect_item n'est pas dans la sauvegarde restaurée."
  printf 'Item attendu     : %s -> présent\n' "$found"
fi

cleanup_ok=true
printf 'Fin (UTC)        : %s\n' "$(utc_now)"
printf 'RESULT: PASS\n'
