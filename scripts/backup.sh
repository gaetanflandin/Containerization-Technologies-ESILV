#!/usr/bin/env bash
# Sauvegarde PostgreSQL bornée, au format custom, validée et accompagnée de son checksum.
#
# Usage : bash scripts/backup.sh
#
# - Cible uniquement le conteneur `db` du projet Compose (docker-delivery par défaut).
# - N'écrit que dans backups/ (ignoré par Git), en mode 0600.
# - Ne modifie jamais la base de travail : pg_dump est une lecture.
# - Écrit d'abord un fichier .partial, puis le renomme seulement si tous les contrôles passent.
set +x
set -Eeuo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$script_dir/course-env.sh"

project=${COMPOSE_PROJECT_NAME:-$COURSE_COMPOSE_PROJECT}
backup_dir="$APP_ROOT/backups"
dump_timeout=${BACKUP_TIMEOUT_SECONDS:-120}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# Borne la durée si `timeout` existe (Linux/WSL) ; sur macOS sans coreutils, on s'en passe.
bounded() {
  if command -v timeout >/dev/null 2>&1; then
    timeout "$dump_timeout" "$@"
  else
    "$@"
  fi
}

# 1. Trouver exactement UN conteneur db du projet, et vérifier qu'il est sain.
db=$(docker container ls -q \
  --filter "label=com.docker.compose.project=$project" \
  --filter "label=com.docker.compose.service=db")
count=$(grep -c . <<< "$db" || true)
[[ "$count" -eq 1 ]] ||
  fail "Il faut exactement 1 conteneur db en marche pour le projet '$project' (trouvé : $count)."
health=$(docker container inspect "$db" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}')
[[ "$health" == healthy ]] || fail "Le conteneur db n'est pas healthy (état : $health)."

# 2. Préparer un dossier privé et un nom de fichier horodaté unique.
umask 077
mkdir -p "$backup_dir"
chmod 700 "$backup_dir"
stamp=$(date -u +%Y%m%dT%H%M%SZ)
dump="$backup_dir/delivery-$stamp.dump"
partial="$dump.partial"
[[ ! -e "$dump" && ! -e "$partial" ]] || fail "Le fichier $dump existe déjà, rien n'est écrasé."
trap 'rm -f -- "$partial"' EXIT

printf 'Début (UTC)      : %s\n' "$(utc_now)"
printf 'Docker Engine    : %s\n' "$(docker version --format '{{.Server.Version}}')"
printf 'Conteneur db     : %s (%s)\n' "$(docker container inspect "$db" --format '{{.Name}}')" "${db:0:12}"
printf 'Image db         : %s\n' "$(docker container inspect "$db" --format '{{.Config.Image}}')"
printf 'pg_dump          : %s\n' "$(docker exec "$db" pg_dump --version)"

# 3. Dump au format custom (-Fc), via le socket local du conteneur : aucun mot de passe transmis.
start=$(date +%s)
# shellcheck disable=SC2016  # les variables sont développées DANS le conteneur, volontairement
bounded docker exec --user postgres "$db" \
  sh -c 'exec pg_dump -w -Fc -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > "$partial" ||
  fail "pg_dump a échoué ou dépassé ${dump_timeout}s. Aucun fichier final n'a été créé."
elapsed=$(( $(date +%s) - start ))

# 4. Valider l'archive AVANT de la considérer comme une sauvegarde.
[[ -s "$partial" ]] || fail "L'archive est vide."
catalog=$(docker exec -i "$db" pg_restore --list < "$partial") ||
  fail "pg_restore --list ne sait pas lire l'archive."
grep -q 'Format: CUSTOM' <<< "$catalog" || fail "L'archive n'est pas au format custom."
grep -Eq 'TABLE DATA public items ' <<< "$catalog" ||
  fail "L'archive ne contient pas les données de public.items."

# 5. Rendre la sauvegarde définitive, puis enregistrer son empreinte.
mv -- "$partial" "$dump"
trap - EXIT
chmod 600 "$dump"
checksum=$(sha256_of "$dump")
printf '%s  %s\n' "$checksum" "$(basename -- "$dump")" > "$dump.sha256"
chmod 600 "$dump.sha256"

printf 'Archive          : %s\n' "${dump#"$APP_ROOT"/}"
printf 'Taille           : %s octets\n' "$(wc -c < "$dump" | tr -d ' ')"
printf 'SHA-256          : %s\n' "$checksum"
printf 'Durée du dump    : %ss\n' "$elapsed"
printf 'Catalogue        :\n'
grep -E ' (TABLE|TABLE DATA|SEQUENCE) public ' <<< "$catalog" | sed 's/^/  /'
printf 'Fin (UTC)        : %s\n' "$(utc_now)"
printf 'RESULT: PASS\n'
