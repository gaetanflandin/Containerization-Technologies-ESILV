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
  REGRESSION_IMAGE_REF="$ref" EXPECTED_GIT_SHA="$revision" BASE_URL="$release_base_url" \
    bash "$script_dir/regression.sh"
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
  local target=$1 current previous active p owner state_dir state_file pending_file
  local release_base_url result
  local -a compose state

  source "$script_dir/course-env.sh"
  source "$APP_ROOT/release.env"
  export DELIVERY_API_IMAGE
  cd -- "$APP_ROOT"
  release_base_url="http://$COURSE_PROXY_BIND:$COURSE_PROXY_PORT"
  compose=(docker compose -p "$COURSE_COMPOSE_PROJECT" -f "$APP_ROOT/compose.yaml")

  state_dir="$APP_ROOT/deploy/state"
  state_file="$state_dir/releases"
  pending_file="$state_dir/pending"
  umask 077
  [[ ! -L "$APP_ROOT/deploy" && ! -L "$state_dir" ]] || { release_error 'Unsafe state path.'; return 1; }
  mkdir -p -- "$state_dir"
  [[ "$(stat -c '%a %u' "$state_dir")" == "700 $(id -u)" ]] ||
    { release_error 'State directory must belong to the operator and have mode 0700.'; return 1; }
  [[ ! -L "$state_dir/lock" && ! -L "$state_file" && ! -L "$pending_file" ]] ||
    { release_error 'Unsafe state file.'; return 1; }
  local lock_fd
  exec {lock_fd}>"$state_dir/lock"
  flock -n "$lock_fd" || { release_error 'A release operation already holds the lock.'; return 1; }
  [[ ! -e "$pending_file" ]] ||
    { release_error 'A pending operation exists. Inspect it and the running digest before any further deployment.'; return 1; }

  active=$(current_api_ref) || return
  valid_release_ref "$active" || { release_error 'Running API has no valid immutable GHCR reference.'; return 1; }
  validate_release_model "$target" || return
  for volume in td03-pgdata td03-pgsecret; do
    owner=$(docker volume inspect "$volume" --format '{{index .Labels "course.lab"}} {{index .Labels "course.environment"}}') || return
    [[ "$owner" == 'TD03 course-lab' ]] || { release_error "Unexpected owner for $volume."; return 1; }
  done

  if [[ -f "$state_file" ]]; then
    mapfile -t state < "$state_file"
    [[ "${#state[@]}" == 2 && "${state[0]}" == current=* && "${state[1]}" == previous=* ]] ||
      { release_error 'Malformed release state.'; return 1; }
    current=${state[0]#current=}
    previous=${state[1]#previous=}
    valid_release_ref "$current" && [[ -z "$previous" || "$previous" != "$current" ]] &&
      { [[ -z "$previous" ]] || valid_release_ref "$previous"; } ||
      { release_error 'Invalid current or previous state.'; return 1; }
    [[ "$active" == "$current" ]] || { release_error 'Running API differs from current release state.'; return 1; }
  else
    [[ ! -e "$state_file" && "$operation" == deploy ]] ||
      { release_error 'No unambiguous previous release has been recorded.'; return 1; }
    p=$(sed -n 's/^image=//p' evidence/TD06/previous-release.txt) || return
    valid_release_ref "$p" && [[ "$p" == "$active" && "$p" == "$DELIVERY_API_IMAGE" ]] ||
      { release_error 'Cannot initialize state from the unverified running release.'; return 1; }
    bash "$script_dir/verify_runtime_contract.sh"
    current=$p
    previous=
    write_release_file "$state_file" "current=$current" "previous=$previous"
  fi

  if [[ "$operation" == rollback ]]; then
    [[ -n "$previous" && "$target" == "$previous" ]] ||
      { release_error 'Rollback target must exactly match the recorded previous digest.'; return 1; }
  else
    verify_release "$current" || return
    if [[ "$target" == "$current" ]]; then
      printf 'Requested digest is already running and verified.\n'
      return 0
    fi
  fi

  mark_release pulling
  if ! docker pull "$target" || ! release_oci "$target"; then
    mark_release pull_or_metadata_failed
    archive_failed_release
    return 1
  fi

  mark_release activating
  result=0
  activate_release "$target" || result=$?
  if ((result == 0)); then
    write_release_file "$state_file" "current=$target" "previous=$current"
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
