#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-sanitizers.XXXXXX")"
generated_project_dir="$work_dir/project"

fail() {
  echo "Sanitizer smoke test failed: $1" >&2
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

schemes="$(
  xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -list \
    -json 2>/dev/null
)"
for scheme in Tests-TSAN Tests-ASAN; do
  rg --fixed-strings "\"$scheme\"" <<<"$schemes" >/dev/null \
    || fail "$scheme scheme is missing"
done

run_sanitizer() {
  local scheme="$1"
  local plan="$2"
  local sanitizer_flag="$3"
  local sanitizer_pattern="$4"
  local result_bundle="$work_dir/$scheme.xcresult"
  local build_log="$work_dir/$scheme.log"

  if ! xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -scheme "$scheme" \
    -testPlan "$plan" \
    -configuration Debug \
    -destination "platform=macOS" \
    -derivedDataPath "$work_dir/DerivedData-$scheme" \
    -resultBundlePath "$result_bundle" \
    "$sanitizer_flag" YES \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    test >"$build_log" 2>&1; then
    tail -200 "$build_log" >&2
    exit 1
  fi

  rg --fixed-strings -- "$sanitizer_pattern" "$build_log" >/dev/null \
    || fail "$scheme build did not enable $sanitizer_pattern"

  summary="$(
    xcrun xcresulttool get test-results summary \
      --path "$result_bundle" \
      --compact
  )"
  test_count="$(plutil -extract totalTestCount raw - <<<"$summary")"
  failed_count="$(plutil -extract failedTests raw - <<<"$summary")"
  [[ "$test_count" -gt 0 ]] || fail "$scheme executed zero tests"
  [[ "$failed_count" -eq 0 ]] || fail "$scheme has failed tests"

  echo "$scheme passed ($test_count tests)."
}

run_sanitizer \
  "Tests-TSAN" \
  "Fast" \
  "-enableThreadSanitizer" \
  "-sanitize\\=thread"

run_sanitizer \
  "Tests-ASAN" \
  "Integration" \
  "-enableAddressSanitizer" \
  "-sanitize\\=address"

echo "Sanitizer smoke test passed."
