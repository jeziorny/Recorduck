#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
model="${1:-openai_whisper-small_216MB}"
repository="argmaxinc/whisperkit-coreml"
destination="$project_root/.models/whisperkit-coreml"
manifest="$(mktemp "${TMPDIR:-/tmp}/nagrywacz-model.XXXXXX")"

cleanup() {
  rm -f "$manifest"
}
trap cleanup EXIT

mkdir -p "$destination"
curl \
  --fail \
  --silent \
  --show-error \
  "https://huggingface.co/api/models/$repository/tree/main/$model?recursive=true&expand=false" \
  | jq -r \
    '
      .[]
      | select(.type == "file")
      | [.size, (.lfs.oid // "-"), .path]
      | @tsv
    ' \
  > "$manifest"

while IFS=$'\t' read -r expected_size expected_hash remote_path; do
  target="$destination/$remote_path"
  partial="$target.partial"
  mkdir -p "$(dirname "$target")"

  if [[ -f "$target" ]]; then
    actual_size="$(stat -f '%z' "$target")"
    if [[ "$actual_size" == "$expected_size" ]]; then
      if [[ "$expected_hash" == "-" ]]; then
        continue
      fi
      actual_hash="$(shasum -a 256 "$target" | awk '{print $1}')"
      if [[ "$actual_hash" == "$expected_hash" ]]; then
        continue
      fi
    fi
    rm -f "$target"
  fi
  if [[ -f "$partial" ]]; then
    partial_size="$(stat -f '%z' "$partial")"
    if (( partial_size > expected_size )); then
      rm -f "$partial"
    fi
  fi

  echo "Downloading $remote_path"
  curl \
    --fail \
    --location \
    --retry 3 \
    --continue-at - \
    --output "$partial" \
    "https://huggingface.co/$repository/resolve/main/$remote_path?download=true"

  actual_size="$(stat -f '%z' "$partial")"
  if [[ "$actual_size" != "$expected_size" ]]; then
    echo \
      "Invalid size for $remote_path: expected $expected_size, got $actual_size" \
      >&2
    exit 1
  fi
  if [[ "$expected_hash" != "-" ]]; then
    actual_hash="$(shasum -a 256 "$partial" | awk '{print $1}')"
    if [[ "$actual_hash" != "$expected_hash" ]]; then
      echo "Invalid SHA-256 for $remote_path" >&2
      exit 1
    fi
  fi
  mv "$partial" "$target"
done < "$manifest"

touch "$destination/$model/.complete"
echo "Model ready: $destination/$model"
du -sh "$destination/$model"
