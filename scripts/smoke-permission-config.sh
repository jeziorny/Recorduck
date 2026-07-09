#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$project_root/scripts/check-permission-config.sh"
resources="$project_root/NagrywaczApp/Resources"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-permissions.XXXXXX")"

fail() {
  echo "Permission configuration smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

[[ -f "$checker" ]] || fail "permission configuration checker is missing"

bash "$checker" "$resources"

cp -R "$resources" "$work_dir/BrokenResources"
plutil -remove NSMicrophoneUsageDescription \
  "$work_dir/BrokenResources/Info.plist"

if bash "$checker" "$work_dir/BrokenResources" >/dev/null 2>&1; then
  fail "controlled missing-key fixture unexpectedly passed"
fi

echo "Permission configuration smoke test passed."
