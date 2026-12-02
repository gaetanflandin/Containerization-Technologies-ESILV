# Shared by deploy.sh and rollback.sh. Loading this file has no host effects.

valid_release_ref() {
  [[ "$1" =~ ^ghcr\.io/[a-z0-9]+([._-][a-z0-9]+)*(/[a-z0-9]+([._-][a-z0-9]+)*)+@sha256:[a-f0-9]{64}$ ]]
}

release_error() {
  printf 'ERROR: %s\n' "$*" >&2
  return 1
}

write_release_file() {
  local path=$1 scratch
  shift
  scratch=$(mktemp "$state_dir/.write.XXXXXXXX") || return
  if ! printf '%s\n' "$@" > "$scratch" || ! mv -T -- "$scratch" "$path"; then
    rm -f -- "$scratch"
    return 1
  fi
}

mark_release() {
  write_release_file "$pending_file" \
    "operation=$operation" "phase=$1" "current=$current" "previous=$previous" \
    "target=$target" "updated_at_utc=$(date -u +%FT%TZ)"
}

archive_failed_release() {
  local archive
  archive=$(mktemp "$state_dir/failed.XXXXXXXX") || return
  mv -T -- "$pending_file" "$archive" || return
  printf 'Failure marker retained at %s\n' "$archive" >&2
}

current_api_ref() {
  local id
  id=$("${compose[@]}" ps --all -q api) || return
  [[ "$id" =~ ^[a-f0-9]{64}$ ]] || { release_error 'Expected exactly one Compose API container.'; return 1; }
  docker inspect "$id" --format '{{.Config.Image}}'
}

validate_release_model() {
  DELIVERY_API_IMAGE="$1" "${compose[@]}" config --format json |
    python3 -c '
import json, os, sys
from pathlib import Path

def require(condition, message):
    if not condition:
        raise SystemExit("Unsafe Compose model: " + message)

m = json.load(sys.stdin)
s = m["services"]
require(m["name"] == os.environ["COURSE_COMPOSE_PROJECT"] and set(s) == {"api", "proxy", "db"}, "project or services")
require(s["api"]["image"] == sys.argv[1] and "build" not in s["api"], "API image or build definition")
require(s["db"]["image"] == os.environ["POSTGRES_IMAGE"] and s["proxy"]["image"] == os.environ["NGINX_IMAGE"], "infrastructure image pins")
require(not s["api"].get("ports") and not s["db"].get("ports"), "API or database host ports")
ports = s["proxy"].get("ports", [])
require(len(ports) == 1 and (ports[0].get("host_ip"), str(ports[0]["published"]), ports[0]["target"], ports[0]["protocol"]) == ("127.0.0.1", "8080", 8080, "tcp"), "proxy host port")
require(m["networks"]["data"]["internal"] and set(s["db"]["networks"]) == {"data"} and set(s["api"]["networks"]) == {"data", "edge"} and set(s["proxy"]["networks"]) == {"edge"}, "network isolation")
require({k:(v["name"],v["external"]) for k,v in m["volumes"].items()} == {"db-data":("td03-pgdata",True),"db-secret":("td03-pgsecret",True)}, "external TD03 volumes")
for name, uid, sizes, limits in (
    ("api", "10001", {"/tmp": "16m"}, (268435456, 1, 128)),
    ("proxy", "101", {"/tmp": "1m", "/var/cache/nginx": "16m"}, (134217728, 0.5, 64)),
):
    c = s[name]
    require(c.get("user") == f"{uid}:{uid}" and c.get("read_only") and c.get("cap_drop") == ["ALL"] and not c.get("cap_add")
            and "no-new-privileges:true" in c.get("security_opt", []) and not c.get("privileged")
            and not c.get("devices") and not c.get("volumes_from")
            and all(c.get(key) != "host" for key in ("pid", "ipc", "uts", "userns_mode", "network_mode", "cgroup")),
            f"{name} runtime controls")
    tmpfs = dict(entry.split(":", 1) for entry in c.get("tmpfs", []))
    require(tmpfs.keys() == sizes.keys(), f"{name} tmpfs paths")
    for path, size in sizes.items():
        require(set(tmpfs[path].split(",")) == {"rw", "noexec", "nosuid", "nodev", "mode=0700", f"size={size}", f"uid={uid}", f"gid={uid}"}, f"{name} tmpfs options")
    require((int(c["mem_limit"]), float(c["cpus"]), c["pids_limit"]) == limits, f"{name} resource limits")
for name in ("api", "db"):
    c = s[name]
    secret = [v for v in c["volumes"] if v["target"] == "/run/secrets"]
    require(len(secret) == 1 and secret[0]["source"] == "db-secret" and secret[0]["read_only"], f"{name} secret mount")
    require(c["environment"].get("POSTGRES_PASSWORD_FILE") == "/run/secrets/postgres_password.txt"
            and "POSTGRES_PASSWORD" not in c["environment"]
            and c["environment"].get("POSTGRES_DB") == c["environment"].get("POSTGRES_USER") == "delivery", f"{name} database settings")
data = [v for v in s["db"]["volumes"] if v["target"] == "/var/lib/postgresql/data"]
require(len(data) == 1 and data[0]["source"] == "db-data" and not data[0].get("read_only"), "writable database volume")
api_mounts = s["api"]["volumes"]
require(len(api_mounts) == 1 and api_mounts[0]["type"] == "volume", "unexpected API mount")
require(s["api"]["environment"].get("DATABASE_HOST") == "db" and s["api"]["environment"].get("DATABASE_PORT") == "5432", "API database endpoint")
print("Compose verified: pinned images, hardening, private networks and external volumes.")
' "$1"
}

release_oci() {
  local ref=$1 labels
  labels=$(docker image inspect "$ref" --format '{{index .Config.Labels "org.opencontainers.image.revision"}} {{index .Config.Labels "org.opencontainers.image.version"}}') || return
  [[ "$labels" =~ ^[a-f0-9]{40}\ [[:alnum:]][[:alnum:].+_-]*$ ]] ||
    { release_error 'The image must provide a full OCI revision and a version.'; return 1; }
  printf '%s\n' "$labels"
}

verify_release() {
  local ref=$1 labels revision version
  labels=$(release_oci "$ref") || return
  read -r revision version <<< "$labels"
  bash "$script_dir/verify_runtime_contract.sh" --release "$ref" "$revision" "$version" || return
  DELIVERY_API_IMAGE="$ref" EXPECTED_GIT_SHA="$revision" BASE_URL="$release_base_url" \
    bash "$script_dir/regression.sh" --read-only
}

activate_release() {
  local ref=$1
  validate_release_model "$ref" || return
  DELIVERY_API_IMAGE="$ref" "${compose[@]}" up --detach --no-build --no-deps --pull never --wait --wait-timeout 120 api || return
  verify_release "$ref"
}

release_run() {
  local operation=$1
  shift
  if [[ "$#" != 1 ]] || ! valid_release_ref "$1"; then
    printf 'ERROR: supply exactly one lowercase immutable ghcr.io/...@sha256:<64 hex> reference.\n' >&2
    return 64
  fi
  local target=$1 current previous active p owner state_dir pending_file path volume
  local release_base_url result expected_sha="" approval run_id run_metadata
  local current_file previous_file lock_fd
  local -a compose

  source "$script_dir/course-env.sh"
  source "$APP_ROOT/release.env"
  export DELIVERY_API_IMAGE
  cd -- "$APP_ROOT"
  release_base_url="http://$COURSE_PROXY_BIND:$COURSE_PROXY_PORT"
  compose=(docker compose -p "$COURSE_COMPOSE_PROJECT" -f "$APP_ROOT/compose.yaml")
  p=$(sed -n 's/^image=//p' evidence/TD06/previous-release.txt) || return
  valid_release_ref "$p" || { release_error 'Invalid recorded P.'; return 1; }

  if [[ "$operation" == deploy ]]; then
    approval=$(python3 "$script_dir/verify-release-approval.py" evidence/TD06 "$target" "$p" \
      "${TD06_DEPLOYER:-}" "${TD06_AUTHORIZED_REVIEWER:-}") || return
    read -r expected_sha run_id <<< "$approval"
    run_metadata=$(GH_PROMPT_DISABLED=1 gh run view "$run_id" \
      --repo gaetanflandin/Containerization-Technologies-ESILV --json headSha,headBranch,conclusion \
      --jq '[.headSha,.headBranch,.conclusion] | join(" ")') || return
    [[ "$run_metadata" == "$expected_sha coursework success" ]] ||
      { release_error 'CI run does not confirm the approved source.'; return 1; }
  fi

  state_dir="$APP_ROOT/deploy/state"
  current_file="$state_dir/current-image"
  previous_file="$state_dir/previous-image"
  pending_file="$state_dir/pending-operation"
  umask 077
  [[ ! -L "$APP_ROOT/deploy" && ! -L "$state_dir" ]] || { release_error 'Unsafe state path.'; return 1; }
  if [[ "$operation" == initialize ]]; then mkdir -p -- "$state_dir"; fi
  [[ "$(stat -c '%a %u' "$state_dir" 2>/dev/null)" == "700 $(id -u)" ]] ||
    { release_error 'Initialize a private state directory first.'; return 1; }
  for path in lock current-image previous-image pending-operation releases pending; do
    [[ ! -L "$state_dir/$path" && ( ! -e "$state_dir/$path" || -f "$state_dir/$path" ) ]] ||
      { release_error 'Unsafe state file.'; return 1; }
  done
  exec {lock_fd}>"$state_dir/lock"
  flock -n "$lock_fd" || { release_error 'A release operation already holds the lock.'; return 1; }
  [[ ! -e "$pending_file" && ! -e "$state_dir/releases" && ! -e "$state_dir/pending" ]] ||
    { release_error 'Pending or legacy state requires reconciliation.'; return 1; }

  active=$(current_api_ref) || return
  valid_release_ref "$active" || { release_error 'Running API has no valid immutable GHCR reference.'; return 1; }
  validate_release_model "$target" || return
  for volume in td03-pgdata td03-pgsecret; do
    owner=$(docker volume inspect "$volume" --format '{{index .Labels "course.lab"}} {{index .Labels "course.environment"}}') || return
    [[ "$owner" == 'TD03 course-lab' ]] || { release_error "Unexpected owner for $volume."; return 1; }
  done
  current=
  previous=
  if [[ -f "$current_file" ]]; then current=$(cat "$current_file"); fi
  if [[ -f "$previous_file" ]]; then
    previous=$(cat "$previous_file")
    valid_release_ref "$previous" && [[ "$previous" != "$current" ]] ||
      { release_error 'Invalid previous image.'; return 1; }
  fi

  if [[ "$operation" == initialize ]]; then
    [[ "$target" == "$p" && "$target" == "$active" && "$target" == "$DELIVERY_API_IMAGE" &&
       ( ! -e "$current_file" || "$current" == "$target" ) && ! -e "$previous_file" ]] ||
      { release_error 'P is unverified or existing state is contradictory.'; return 1; }
    sha256sum --check --strict evidence/TD05/scanner-artifacts.sha256
    bash "$script_dir/verify_runtime_contract.sh"
    verify_release "$p" || return
    if [[ ! -e "$current_file" ]]; then write_release_file "$current_file" "$p"; fi
    printf 'Verified initial current image: %s\n' "$p"
    return 0
  fi

  valid_release_ref "$current" && [[ "$active" == "$current" ]] ||
    { release_error 'State is missing or differs from the running image.'; return 1; }
  if [[ "$operation" == rollback ]]; then
    [[ "$target" == "$previous" && "$target" == "$p" ]] ||
      { release_error 'Rollback target must match recorded known-good P.'; return 1; }
  else
    [[ "$current" == "$p" ]] || { release_error 'Deploy requires P to still be active.'; return 1; }
    verify_release "$p" || return
  fi

  mark_release pulling
  local labels
  if ! docker pull "$target" || ! labels=$(release_oci "$target") ||
     [[ -n "$expected_sha" && "${labels%% *}" != "$expected_sha" ]]; then
    mark_release pull_or_metadata_failed
    archive_failed_release
    release_error 'Pull or OCI source verification failed.'
    return 1
  fi

  mark_release activating
  result=0
  activate_release "$target" || result=$?
  if ((result == 0)); then
    mark_release recording_verified_state
    write_release_file "$previous_file" "$current"
    write_release_file "$current_file" "$target"
    rm -- "$pending_file"
    printf 'Verified current release: %s\n' "$target"
    return 0
  fi

  mark_release recovery_required
  printf 'Activation failed (exit %s). Attempting recovery with %s\n' "$result" "$current" >&2
  # The previously active artifact was already present on this host.
  if activate_release "$current"; then
    mark_release recovery_verified
    archive_failed_release
  else
    mark_release recovery_failed
    printf 'Recovery failed. Pending marker preserved.\n' >&2
  fi
  return "$result"
}
