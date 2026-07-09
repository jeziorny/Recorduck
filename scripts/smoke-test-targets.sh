#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-tests-smoke.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
project_listing="$work_dir/project-list.json"
project_listing_log="$work_dir/project-list.log"

fail() {
  echo "Test target smoke test failed: $1" >&2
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

for target in NagrywaczTests NagrywaczIntegrationTests; do
  rg --fixed-strings "\"$target\"" "$project_listing" >/dev/null \
    || fail "target $target is missing"
done

rg --fixed-strings '"Tests"' "$project_listing" >/dev/null \
  || fail "shared Tests scheme is missing"

total_test_count=0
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
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    test >"$build_log" 2>&1; then
    tail -200 "$build_log" >&2
    exit 1
  fi

  summary="$(
    xcrun xcresulttool get test-results summary \
      --path "$result_bundle" \
      --compact
  )"
  plan_test_count="$(plutil -extract totalTestCount raw - <<<"$summary")"
  failed_test_count="$(plutil -extract failedTests raw - <<<"$summary")"

  [[ "$plan_test_count" -gt 0 ]] \
    || fail "$plan did not execute any tests"
  [[ "$failed_test_count" -eq 0 ]] \
    || fail "$plan contains $failed_test_count failed tests"

  total_test_count=$((total_test_count + plan_test_count))
done

echo "Test target smoke test passed ($total_test_count tests)."
