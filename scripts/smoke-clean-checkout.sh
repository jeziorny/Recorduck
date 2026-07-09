#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-clean-checkout.XXXXXX")"
source_repo="$work_dir/source"
checkout="$work_dir/checkout"

fail() {
  echo "Clean checkout smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

mkdir -p "$source_repo"
rsync -a \
  --exclude '.git' \
  --exclude 'Nagrywacz.xcodeproj' \
  --exclude 'DerivedData' \
  --exclude 'TestResults' \
  "$project_root/" \
  "$source_repo/"

git -C "$source_repo" init --quiet
git -C "$source_repo" config user.name "Nagrywacz Smoke Test"
git -C "$source_repo" config user.email "smoke@example.invalid"
git -C "$source_repo" add .
git -C "$source_repo" commit --quiet -m "Clean checkout fixture"

git clone --quiet "$source_repo" "$checkout"
xcodegen generate --spec "$checkout/project.yml" --project "$checkout" --quiet

[[ -d "$checkout/Nagrywacz.xcodeproj" ]] \
  || fail "xcodegen did not create Nagrywacz.xcodeproj"

status="$(git -C "$checkout" status --short)"
[[ -z "$status" ]] \
  || fail "generation dirtied the checkout: $status"

echo "Clean checkout smoke test passed."
