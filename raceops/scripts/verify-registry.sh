#!/usr/bin/env bash
set -Eeuo pipefail

ref=${1:?Usage: bash raceops/scripts/verify-registry.sh IMAGE_AT_DIGEST FULL_SOURCE_SHA}
source_sha=${2:?Specify the independently confirmed full release source SHA}
mode=${3:-}
if [[ "$#" -gt 3 || ( -n "$mode" && "$mode" != --identity-only ) ]]; then
  printf 'Usage: %s IMAGE_AT_DIGEST FULL_SOURCE_SHA [--identity-only]\n' "$0" >&2
  exit 64
fi
repo='ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api'
source_url='https://github.com/gaetanflandin/Containerization-Technologies-ESILV'
digest=${ref#"$repo@"}

if [[ "$ref" != "$repo@$digest" || ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ||
      ! "$source_sha" =~ ^[a-f0-9]{40}$ ]]; then
  printf 'Expected the RaceOps GHCR package by digest and a full lowercase Git SHA.\n' >&2
  exit 64
fi

server_platform=$(docker version --format '{{.Server.Os}}/{{.Server.Arch}}')
if [[ "$server_platform" != linux/amd64 ]]; then
  printf 'This isolated verification requires a linux/amd64 Docker server.\n' >&2
  exit 64
fi

manifest=$(docker buildx imagetools inspect "$ref")
resolved=$(awk '/^Digest:/ {print $2}' <<< "$manifest")
test "$resolved" = "$digest"
printf '%s\n' "$manifest"
docker pull --platform linux/amd64 "$ref"
test "$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$ref")" = "$source_sha"
test "$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.source"}}' "$ref")" = "$source_url"
repo_digests=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$ref")
grep -Fxq -- "$ref" <<< "$repo_digests"
image_id=$(docker image inspect --format '{{.Id}}' "$ref")
printf 'verified_utc=%s\nregistry_reference=%s\nsource_sha=%s\nlocal_image_id=%s\n' \
  "$(date -u +%FT%TZ)" "$ref" "$source_sha" "$image_id"

if [[ "$mode" == --identity-only ]]; then exit 0; fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
RACEOPS_VERIFY_API_RECREATE=1 bash "$root/ci/smoke.sh" "$ref"
