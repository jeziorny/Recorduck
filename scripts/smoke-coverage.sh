#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
coverage_checker="$project_root/scripts/check-coverage.sh"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-coverage.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"

fail() {
  echo "Coverage smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

[[ -f "$coverage_checker" ]] || fail "coverage checker is missing"

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestingSupport Tests TestPlans; do
  ln -s "$project_root/$source_dir" "$generated_project_dir/$source_dir"
done

xcodegen \
  --spec "$project_root/project.yml" \
  --project "$generated_project_dir" \
  --project-root "$project_root" \
  --quiet

for plan in Fast Integration; do
  result_bundle="$work_dir/$plan.xcresult"
  build_log="$work_dir/$plan.log"
  if ! xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -scheme Tests \
    -testPlan "$plan" \
    -configuration Debug \
    -destination "platform=macOS" \
    -derivedDataPath "$derived_data_dir" \
    -resultBundlePath "$result_bundle" \
    -enableCodeCoverage YES \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    test >"$build_log" 2>&1; then
    tail -200 "$build_log" >&2
    exit 1
  fi
done

bash "$coverage_checker" \
  "$work_dir/Fast.xcresult" \
  "libShared.a=90" \
  "libNagrywaczCore.a=90" \
  "libNagrywaczAudio.a=90"

if bash "$coverage_checker" \
  "$work_dir/Fast.xcresult" \
  "libNagrywaczCore.a=101" >/dev/null 2>&1; then
  fail "controlled negative threshold unexpectedly passed"
fi

echo "Coverage smoke test passed, including controlled negative gate."
