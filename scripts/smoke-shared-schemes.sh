#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-schemes.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"

fail() {
  echo "Shared scheme smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestingSupport Tests TestPlans; do
  ln -s "$project_root/$source_dir" "$generated_project_dir/$source_dir"
done

xcodegen \
  --spec "$project_root/project.yml" \
  --project "$generated_project_dir" \
  --project-root "$project_root" \
  --quiet

listing="$(
  xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -list \
    -json 2>/dev/null
)"
for scheme in Debug Release Tests; do
  rg --fixed-strings "\"$scheme\"" <<<"$listing" >/dev/null \
    || fail "$scheme scheme is missing"
  [[ -f "$generated_project_dir/Nagrywacz.xcodeproj/xcshareddata/xcschemes/$scheme.xcscheme" ]] \
    || fail "$scheme scheme is not shared"
done

for scheme in Debug Release; do
  if ! xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -scheme "$scheme" \
    -configuration "$scheme" \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$derived_data_dir" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    build >"$work_dir/$scheme.log" 2>&1; then
    tail -200 "$work_dir/$scheme.log" >&2
    exit 1
  fi
  echo "$scheme scheme build passed."
done

echo "Shared scheme smoke test passed."
