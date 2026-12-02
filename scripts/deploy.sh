#!/usr/bin/env bash
set -Eeuo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
source "$script_dir/release-runbook.sh"
if [[ "${1:-}" == --initialize ]]; then
  shift
  release_run initialize "$@"
else
  release_run deploy "$@"
fi
