#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-dual-track-app.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
result_file="${NAGRYWACZ_DUAL_TRACK_SMOKE_RESULT_FILE:-$work_dir/dual-track-result.json}"
output_dir="${NAGRYWACZ_DUAL_TRACK_SMOKE_OUTPUT_DIR:-$(dirname "$result_file")/dual-track-smoke-files}"
duration_seconds="${NAGRYWACZ_DUAL_TRACK_SMOKE_DURATION_SECONDS:-3}"
microphone_device_id="${NAGRYWACZ_DUAL_TRACK_SMOKE_MICROPHONE_DEVICE_ID:-}"
signing_mode="${NAGRYWACZ_DUAL_TRACK_SMOKE_SIGNING:-ad-hoc}"
build_timeout_seconds="${NAGRYWACZ_DUAL_TRACK_SMOKE_BUILD_TIMEOUT_SECONDS:-180}"
app_pid=""
build_pid=""
code_sign_identity="${NAGRYWACZ_CODE_SIGN_IDENTITY:-}"
development_team="${NAGRYWACZ_DEVELOPMENT_TEAM:-}"

fail() {
  echo "Dual-track app smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  if [[ -n "$build_pid" ]]; then
    kill "$build_pid" >/dev/null 2>&1 || true
    wait "$build_pid" 2>/dev/null || true
  fi
  if [[ -n "$app_pid" ]]; then
    kill "$app_pid" >/dev/null 2>&1 || true
    wait "$app_pid" 2>/dev/null || true
  fi
  rm -rf "$work_dir"
}
trap cleanup EXIT

run_smoke_app() {
  local app_path="$1"
  local app_binary="$app_path/Contents/MacOS/Recorduck"

  [[ -x "$app_binary" ]] || fail "app binary is missing"
  codesign --verify --deep --strict "$app_path" \
    || fail "app is not validly signed"
  mkdir -p "$(dirname "$result_file")" "$output_dir"

  NAGRYWACZ_DUAL_TRACK_SMOKE_RESULT="$result_file" \
  NAGRYWACZ_DUAL_TRACK_SMOKE_OUTPUT_DIR="$output_dir" \
  NAGRYWACZ_DUAL_TRACK_SMOKE_DURATION_SECONDS="$duration_seconds" \
  NAGRYWACZ_DUAL_TRACK_SMOKE_MICROPHONE_DEVICE_ID="$microphone_device_id" \
    "$app_binary" &
  app_pid="$!"

  for _ in {1..1800}; do
    [[ -f "$result_file" ]] && break
    kill -0 "$app_pid" >/dev/null 2>&1 \
      || fail "app exited without a result"
    sleep 0.1
  done

  [[ -f "$result_file" ]] \
    || fail "timed out; grant microphone and system-audio permissions if macOS prompted"

  jq -e '
    .success == true
    and .source == "dual-track"
    and (.microphonePackets > 0)
    and (.remotePackets > 0)
    and (.microphoneSegmentCount > 0)
    and (.remoteSegmentCount > 0)
    and (.microphoneDroppedBufferCount == 0)
    and (.remoteDroppedBufferCount == 0)
    and ((.microphoneSegments | length) > 0)
    and ((.remoteSegments | length) > 0)
  ' "$result_file" >/dev/null \
    || {
      cat "$result_file" >&2
      fail "dual-track result did not satisfy smoke criteria"
    }

  while IFS= read -r segment; do
    [[ -f "$segment" ]] || fail "segment file is missing: $segment"
  done < <(
    jq -r '.microphoneSegments[], .remoteSegments[]' "$result_file"
  )

  if [[ -n "$app_pid" ]]; then
    for _ in {1..50}; do
      if ! kill -0 "$app_pid" >/dev/null 2>&1; then
        break
      fi
      sleep 0.05
    done
    if kill -0 "$app_pid" >/dev/null 2>&1; then
      kill "$app_pid" >/dev/null 2>&1 || true
    fi
    wait "$app_pid" 2>/dev/null || true
    app_pid=""
  fi

  echo "Dual-track app smoke test passed."
}

if [[ -n "${NAGRYWACZ_APP_PATH:-}" ]]; then
  run_smoke_app "$NAGRYWACZ_APP_PATH"
  exit 0
fi

[[ "$signing_mode" == "ad-hoc" || "$signing_mode" == "development" ]] \
  || fail "NAGRYWACZ_DUAL_TRACK_SMOKE_SIGNING must be ad-hoc or development"

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestingSupport Tests TestPlans; do
  ln -s "$project_root/$source_dir" "$generated_project_dir/$source_dir"
done

detected_code_sign_identity=""
if [[ "$signing_mode" == "development" && -z "$development_team" ]]; then
  identity_line="$(
    security find-identity -p codesigning -v 2>/dev/null \
      | awk -F '"' '/"Apple Development:/{ print $2; exit }'
  )"
  if [[ -n "$identity_line" ]]; then
    detected_code_sign_identity="$identity_line"
  fi
fi

if [[ -z "$development_team" && "$detected_code_sign_identity" =~ \(([A-Z0-9]{10})\)$ ]]; then
  development_team="${BASH_REMATCH[1]}"
fi

if [[ -z "$code_sign_identity" && -n "$development_team" ]]; then
  code_sign_identity="Apple Development"
fi

signing_args=(
  CODE_SIGNING_ALLOWED=YES
  CODE_SIGNING_REQUIRED=YES
)
if [[ "$signing_mode" == "ad-hoc" ]]; then
  echo "Using ad-hoc signing for dual-track smoke."
  signing_args+=(
    CODE_SIGN_STYLE=Manual
    CODE_SIGN_IDENTITY=-
  )
elif [[ -n "$code_sign_identity" && -n "$development_team" ]]; then
  echo "Using code signing identity: $code_sign_identity"
  echo "Using development team: $development_team"
  if [[ "$code_sign_identity" =~ ^[A-Fa-f0-9]{40}$ ]]; then
    code_sign_style="Manual"
  else
    code_sign_style="Automatic"
  fi
  signing_args+=(
    "CODE_SIGN_STYLE=$code_sign_style"
    "CODE_SIGN_IDENTITY=$code_sign_identity"
    "DEVELOPMENT_TEAM=$development_team"
  )
else
  echo "Apple Development signing identity not found; falling back to ad-hoc signing." >&2
  signing_args+=(
    CODE_SIGN_STYLE=Manual
    CODE_SIGN_IDENTITY=-
  )
fi

xcodegen \
  --spec "$project_root/project.yml" \
  --project "$generated_project_dir" \
  --project-root "$project_root" \
  --quiet

xcodebuild \
  -project "$generated_project_dir/Nagrywacz.xcodeproj" \
  -scheme Debug \
  -configuration Debug \
  -destination "platform=macOS" \
  -derivedDataPath "$derived_data_dir" \
  "${signing_args[@]}" \
  build >"$work_dir/build.log" 2>&1 &
build_pid="$!"

build_deadline=$((SECONDS + build_timeout_seconds))
while kill -0 "$build_pid" >/dev/null 2>&1; do
  if (( SECONDS >= build_deadline )); then
    kill "$build_pid" >/dev/null 2>&1 || true
    sleep 2
    kill -KILL "$build_pid" >/dev/null 2>&1 || true
    wait "$build_pid" 2>/dev/null || true
    build_pid=""
    tail -200 "$work_dir/build.log" >&2
    fail "signed app build timed out; build once in Xcode and rerun with NAGRYWACZ_APP_PATH, or use NAGRYWACZ_DUAL_TRACK_SMOKE_SIGNING=ad-hoc"
  fi
  sleep 1
done

build_status=0
wait "$build_pid" || build_status="$?"
build_pid=""
if [[ "$build_status" -ne 0 ]]; then
  tail -200 "$work_dir/build.log" >&2
  fail "signed app build failed"
fi

run_smoke_app "$derived_data_dir/Build/Products/Debug/Recorduck.app"
