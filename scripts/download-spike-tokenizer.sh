#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repository="${1:-openai/whisper-small}"
directory_name="${repository//\//-}"
destination="$project_root/.models/tokenizers/$directory_name"
manifest="$(mktemp "${TMPDIR:-/tmp}/nagrywacz-tokenizer.XXXXXX")"

cleanup() {
  rm -f "$manifest"
}
trap cleanup EXIT

mkdir -p "$destination"
curl \
  --fail \
  --silent \
  --show-error \
  "https://huggingface.co/api/models/$repository/tree/main?recursive=false&expand=false" \
  | jq -r '
      .[]
      | select(
          .type == "file"
          and (
              .path == "added_tokens.json"
              or .path == "config.json"
              or .path == "generation_config.json"
              or .path == "merges.txt"
              or .path == "normalizer.json"
              or .path == "preprocessor_config.json"
              or .path == "special_tokens_map.json"
              or .path == "tokenizer.json"
              or .path == "tokenizer_config.json"
              or .path == "vocab.json"
          )
      )
      | [.size, .path]
      | @tsv
    ' \
  > "$manifest"

while IFS=$'\t' read -r expected_size filename; do
  target="$destination/$filename"
  partial="$target.partial"

  if [[ -f "$target" ]]; then
    actual_size="$(stat -f '%z' "$target")"
    if [[ "$actual_size" == "$expected_size" ]]; then
      continue
    fi
    rm -f "$target"
  fi

  echo "Downloading $repository/$filename"
  curl \
    --fail \
    --location \
    --retry 3 \
    --continue-at - \
    --output "$partial" \
    "https://huggingface.co/$repository/resolve/main/$filename?download=true"

  actual_size="$(stat -f '%z' "$partial")"
  if [[ "$actual_size" != "$expected_size" ]]; then
    echo \
      "Invalid size for $filename: expected $expected_size, got $actual_size" \
      >&2
    exit 1
  fi
  mv "$partial" "$target"
done < "$manifest"

touch "$destination/.complete"
echo "Tokenizer ready: $destination"
du -sh "$destination"
