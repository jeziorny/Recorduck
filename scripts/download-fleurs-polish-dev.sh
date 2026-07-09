#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
revision="70bb2e84b976b7e960aa89f1c648e09c59f894dd"
repository="google/fleurs"
destination="$project_root/.models/fleurs-pl-dev"
archive="$destination/dev.tar.gz"
metadata="$destination/dev.tsv"
expected_archive_size=145951886
expected_archive_sha256="f14102f21a1be72af158f5cd1165ebf5fc750e0bbb0e01844e35b21b2571832b"
expected_metadata_size=190088

mkdir -p "$destination"

download() {
  local remote_path="$1"
  local target="$2"
  local expected_size="$3"
  local partial="$target.partial"

  if [[ -f "$target" ]] \
    && [[ "$(stat -f '%z' "$target")" == "$expected_size" ]]; then
    return
  fi
  rm -f "$target"
  curl \
    --fail \
    --location \
    --retry 3 \
    --continue-at - \
    --output "$partial" \
    "https://huggingface.co/datasets/$repository/resolve/$revision/$remote_path?download=true"
  [[ "$(stat -f '%z' "$partial")" == "$expected_size" ]] \
    || {
      echo "Invalid size for $remote_path" >&2
      exit 1
    }
  mv "$partial" "$target"
}

download "data/pl_pl/audio/dev.tar.gz" \
  "$archive" \
  "$expected_archive_size"
download "data/pl_pl/dev.tsv" \
  "$metadata" \
  "$expected_metadata_size"

actual_sha256="$(shasum -a 256 "$archive" | awk '{print $1}')"
[[ "$actual_sha256" == "$expected_archive_sha256" ]] \
  || {
    echo "Invalid SHA-256 for FLEURS Polish dev archive" >&2
    exit 1
  }

touch "$destination/.complete"
echo "FLEURS Polish dev ready: $destination"
