#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-modules-smoke.XXXXXX")"
generated_project_dir="$work_dir/project"
project_listing="$work_dir/project-list.json"
project_listing_log="$work_dir/project-list.log"

fail() {
  echo "Module boundary smoke test failed: $1" >&2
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

for target in Shared NagrywaczCore NagrywaczAudioAtomics NagrywaczAudio NagrywaczAudioHAL; do
  rg --fixed-strings "\"$target\"" "$project_listing" >/dev/null \
    || fail "target $target is missing"

  xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -target "$target" \
    -configuration Debug \
    SYMROOT="$work_dir/Build" \
    OBJROOT="$work_dir/Intermediates" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    build >"$work_dir/$target-build.log" 2>&1 \
    || fail "target $target does not build"
done

for module in Shared NagrywaczCore; do
  source_path="$project_root/$module/Sources"
  [[ -d "$source_path" ]] || fail "$module source directory is missing"

  if rg -n '^[[:space:]]*import[[:space:]]+(AppKit|AVFAudio|AVFoundation|AudioToolbox|CoreAudio|WhisperKit|SpeakerKit|ArgmaxOSS)([[:space:]]|$)' "$source_path"; then
    fail "$module imports a forbidden UI, audio, or ML framework"
  fi
done

echo "Module boundary smoke test passed."
