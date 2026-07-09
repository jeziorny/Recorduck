#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-app-smoke.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
ready_file="$work_dir/status-item-ready"
build_log="$work_dir/xcodebuild.log"
app_pid=""

fail() {
  echo "App smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  if [[ -n "$app_pid" ]] && kill -0 "$app_pid" 2>/dev/null; then
    kill "$app_pid"
    wait "$app_pid" 2>/dev/null || true
  fi
  rm -rf "$work_dir"
}
trap cleanup EXIT

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestPlans; do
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
  -scheme Debug \
  -configuration Debug \
  -destination "generic/platform=macOS" \
  -derivedDataPath "$derived_data_dir" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build >"$build_log" 2>&1; then
  cat "$build_log" >&2
  exit 1
fi

app_path="$derived_data_dir/Build/Products/Debug/Recorduck.app"
info_plist="$app_path/Contents/Info.plist"
executable="$app_path/Contents/MacOS/Recorduck"

[[ -d "$app_path" ]] || fail "application bundle is missing"
[[ -f "$info_plist" ]] || fail "Info.plist is missing"
[[ -x "$executable" ]] || fail "application executable is missing"
[[ "$(plutil -extract CFBundleIdentifier raw "$info_plist")" == "pl.jakubjeziorny.Recorduck" ]] \
  || fail "unexpected bundle identifier"
[[ "$(plutil -extract LSUIElement raw "$info_plist")" == "true" ]] \
  || fail "LSUIElement is not enabled"
[[ "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$info_plist")" == "recorduck" ]] \
  || fail "recorduck URL scheme is not registered"

NAGRYWACZ_SMOKE_READY_FILE="$ready_file" "$executable" >/dev/null 2>&1 &
app_pid=$!

deadline=$((SECONDS + 5))
while [[ ! -f "$ready_file" ]] && (( SECONDS < deadline )); do
  if ! kill -0 "$app_pid" 2>/dev/null; then
    wait "$app_pid"
    exit 1
  fi
done

[[ -f "$ready_file" ]] || fail "status item readiness marker was not created"
[[ "$(<"$ready_file")" == "status-item-created" ]] || fail "unexpected readiness marker"
kill -0 "$app_pid" || fail "application exited before verification"

echo "Recorduck app smoke test passed."
