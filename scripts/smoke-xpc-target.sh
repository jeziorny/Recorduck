#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-xpc-smoke.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
ready_file="$work_dir/xpc-ready"
model_result_file="$work_dir/xpc-model-result.json"
build_log="$work_dir/xcodebuild.log"
app_pid=""

fail() {
  echo "XPC smoke test failed: $1" >&2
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
xpc_path="$app_path/Contents/XPCServices/TranscriptionWorker.xpc"
xpc_info_plist="$xpc_path/Contents/Info.plist"
executable="$app_path/Contents/MacOS/Recorduck"

[[ -d "$xpc_path" ]] || fail "embedded XPC service is missing"
[[ -f "$xpc_info_plist" ]] || fail "XPC Info.plist is missing"
[[ "$(plutil -extract CFBundleIdentifier raw "$xpc_info_plist")" == "pl.jakubjeziorny.Recorduck.TranscriptionWorker" ]] \
  || fail "unexpected XPC bundle identifier"

if [[ -n "${NAGRYWACZ_XPC_MODEL_PATH:-}" ]]; then
  [[ -n "${NAGRYWACZ_XPC_AUDIO_PATH:-}" ]] \
    || fail "NAGRYWACZ_XPC_AUDIO_PATH is required"
  [[ -n "${NAGRYWACZ_XPC_TOKENIZER_PATH:-}" ]] \
    || fail "NAGRYWACZ_XPC_TOKENIZER_PATH is required"
  NAGRYWACZ_XPC_MODEL_SMOKE_RESULT="$model_result_file" \
  NAGRYWACZ_XPC_MODEL_SMOKE_MODEL="$NAGRYWACZ_XPC_MODEL_PATH" \
  NAGRYWACZ_XPC_MODEL_SMOKE_TOKENIZER="$NAGRYWACZ_XPC_TOKENIZER_PATH" \
  NAGRYWACZ_XPC_MODEL_SMOKE_AUDIO="$NAGRYWACZ_XPC_AUDIO_PATH" \
  NAGRYWACZ_XPC_MODEL_SMOKE_LANGUAGE="${NAGRYWACZ_XPC_LANGUAGE:-en}" \
    "$executable" >/dev/null 2>&1 &
else
  NAGRYWACZ_XPC_SMOKE_READY_FILE="$ready_file" \
    "$executable" >/dev/null 2>&1 &
fi
app_pid=$!

if [[ -n "${NAGRYWACZ_XPC_MODEL_PATH:-}" ]]; then
  expected_file="$model_result_file"
  timeout_seconds=300
else
  expected_file="$ready_file"
  timeout_seconds=10
fi

deadline=$((SECONDS + timeout_seconds))
while [[ ! -f "$expected_file" ]] && (( SECONDS < deadline )); do
  if ! kill -0 "$app_pid" 2>/dev/null; then
    wait "$app_pid"
    exit 1
  fi
  sleep 0.05
done

[[ -f "$expected_file" ]] || fail "XPC result was not created"
if [[ -n "${NAGRYWACZ_XPC_MODEL_PATH:-}" ]]; then
  jq -e \
    '.outcome.success._0.text | length > 0' \
    "$model_result_file" >/dev/null \
    || {
      cat "$model_result_file" >&2
      fail "model response is not a successful transcription"
    }
  jq -e \
    '.outcome.success._0.peakResidentBytes > 0' \
    "$model_result_file" >/dev/null \
    || fail "worker did not report peak RSS"
  jq -e \
    '
      .outcome.success._0.residentBytesBeforeLoad > 0
      and .outcome.success._0.residentBytesAfterUnload > 0
    ' \
    "$model_result_file" >/dev/null \
    || fail "worker did not report lifecycle RSS"
  sleep 3
  worker_snapshot="$(
    ps -axo pid=,rss=,state=,command= \
      | awk -v executable="$xpc_path/Contents/MacOS/TranscriptionWorker" '
          !found && index($0, executable) > 0 {
            print $1, $2, $3
            found = 1
          }
        '
  )"
  if [[ -n "$worker_snapshot" ]]; then
    read -r worker_pid worker_rss_kib worker_process_state \
      <<< "$worker_snapshot"
    worker_alive_after_disconnect=true
    worker_rss_after_disconnect_bytes=$((worker_rss_kib * 1024))
  else
    worker_pid=0
    worker_process_state="terminated"
    worker_alive_after_disconnect=false
    worker_rss_after_disconnect_bytes=0
  fi
  if [[ -n "${NAGRYWACZ_XPC_RESULT_OUTPUT:-}" ]]; then
    mkdir -p "$(dirname "$NAGRYWACZ_XPC_RESULT_OUTPUT")"
    cp "$model_result_file" "$NAGRYWACZ_XPC_RESULT_OUTPUT"
    jq -n \
      --argjson alive "$worker_alive_after_disconnect" \
      --argjson pid "$worker_pid" \
      --argjson rss "$worker_rss_after_disconnect_bytes" \
      --arg state "$worker_process_state" \
      '{
        workerAliveThreeSecondsAfterDisconnect: $alive,
        workerPIDThreeSecondsAfterDisconnect: $pid,
        workerStateThreeSecondsAfterDisconnect: $state,
        workerResidentBytesThreeSecondsAfterDisconnect: $rss
      }' \
      > "${NAGRYWACZ_XPC_RESULT_OUTPUT%.json}-lifecycle.json"
  fi
  echo "TranscriptionWorker model smoke test passed."
else
  [[ "$(<"$ready_file")" == "xpc-pong-and-process" ]] \
    || fail "unexpected XPC response marker"
fi
kill -0 "$app_pid" || fail "application exited before XPC verification"

if [[ -z "${NAGRYWACZ_XPC_MODEL_PATH:-}" ]]; then
  echo "TranscriptionWorker XPC smoke test passed."
fi
