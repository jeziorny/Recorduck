#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-testing-support.XXXXXX")"
generated_project_dir="$work_dir/project"
project_listing="$work_dir/project-list.json"
project_listing_log="$work_dir/project-list.log"
release_build_log="$work_dir/release-build.log"

fail() {
  echo "TestingSupport smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestingSupport Tests TestPlans; do
  if [[ -d "$project_root/$source_dir" ]]; then
    ln -s "$project_root/$source_dir" "$generated_project_dir/$source_dir"
  fi
done

xcodegen \
  --spec "$project_root/project.yml" \
  --project "$generated_project_dir" \
  --project-root "$project_root" \
  --quiet

if ! xcodebuild \
  -project "$generated_project_dir/Nagrywacz.xcodeproj" \
  -list \
  -json >"$project_listing" 2>"$project_listing_log"; then
  cat "$project_listing_log" >&2
  exit 1
fi

rg --fixed-strings '"TestingSupport"' "$project_listing" >/dev/null \
  || fail "TestingSupport target is missing"

if ! xcodebuild \
  -project "$generated_project_dir/Nagrywacz.xcodeproj" \
  -target TestingSupport \
  -configuration Debug \
  SYMROOT="$work_dir/Build" \
  OBJROOT="$work_dir/Intermediates" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build >"$work_dir/testing-support-build.log" 2>&1; then
  cat "$work_dir/testing-support-build.log" >&2
  exit 1
fi

if ! xcodebuild \
  -project "$generated_project_dir/Nagrywacz.xcodeproj" \
  -scheme Release \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -derivedDataPath "$work_dir/ReleaseDerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build >"$release_build_log" 2>&1; then
  cat "$release_build_log" >&2
  exit 1
fi

if rg -n 'TestingSupport' "$release_build_log"; then
  fail "TestingSupport is linked into the Release application graph"
fi

echo "TestingSupport smoke test passed."
