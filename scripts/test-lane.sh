#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
results_dir="${NAGRYWACZ_TEST_RESULTS_DIR:-$project_root/TestResults}"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-test-lane.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
run_id="$(date '+%Y%m%d-%H%M%S')-$$"

fail() {
  echo "Test lane failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

[[ "$#" -gt 0 ]] || fail "provide at least one lane: fast, integration, ml, hardware"

if [[ "$results_dir" != /* ]]; then
  results_dir="$project_root/$results_dir"
fi
mkdir -p "$results_dir"

plans=()
for lane in "$@"; do
  case "$lane" in
    fast)
      plans+=("Fast")
      ;;
    integration)
      plans+=("Integration")
      ;;
    ml)
      plans+=("ML")
      ;;
    hardware)
      plans+=("Hardware")
      ;;
    *)
      fail "unknown lane: $lane"
      ;;
  esac
done

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestingSupport Tests TestPlans; do
  ln -s "$project_root/$source_dir" "$generated_project_dir/$source_dir"
done

xcodegen \
  --spec "$project_root/project.yml" \
  --project "$generated_project_dir" \
  --project-root "$project_root" \
  --quiet

for plan in "${plans[@]}"; do
  result_bundle="$results_dir/$run_id-$plan.xcresult"
  build_log="$results_dir/$run_id-$plan.log"
  scheme="Tests"

  if [[ "$plan" == "Fast" ]]; then
    scheme="Fast"
  fi

  if ! xcodebuild \
    -project "$generated_project_dir/Nagrywacz.xcodeproj" \
    -scheme "$scheme" \
    -testPlan "$plan" \
    -configuration Debug \
    -destination "platform=macOS" \
    -derivedDataPath "$derived_data_dir" \
    -resultBundlePath "$result_bundle" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    test >"$build_log" 2>&1; then
    tail -200 "$build_log" >&2
    fail "$plan failed; full log: $build_log"
  fi

  summary="$(
    xcrun xcresulttool get test-results summary \
      --path "$result_bundle" \
      --compact
  )"
  test_count="$(plutil -extract totalTestCount raw - <<<"$summary")"
  failed_count="$(plutil -extract failedTests raw - <<<"$summary")"

  [[ "$test_count" -gt 0 ]] || fail "$plan executed zero tests"
  [[ "$failed_count" -eq 0 ]] || fail "$plan contains $failed_count failures"

  case "$plan" in
    Fast)
      bash "$project_root/scripts/check-coverage.sh" \
        "$result_bundle" \
        "libShared.a=90" \
        "libNagrywaczCore.a=90" \
        "libNagrywaczAudio.a=90"
      ;;
  esac

  echo "$plan passed ($test_count tests): $result_bundle"
done
