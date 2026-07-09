#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-microphone-app.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
result_file="${NAGRYWACZ_MICROPHONE_SMOKE_RESULT_FILE:-$work_dir/microphone-result.json}"
duration_seconds="${NAGRYWACZ_MICROPHONE_SMOKE_DURATION_SECONDS:-3}"
device_id="${NAGRYWACZ_MICROPHONE_SMOKE_DEVICE_ID:-}"
signing_mode="${NAGRYWACZ_MICROPHONE_SMOKE_SIGNING:-ad-hoc}"
app_pid=""
code_sign_identity="${NAGRYWACZ_CODE_SIGN_IDENTITY:-}"
development_team="${NAGRYWACZ_DEVELOPMENT_TEAM:-}"

fail() {
  echo "Microphone app smoke test failed: $1" >&2
  exit 1
}

cleanup() {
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
  mkdir -p "$(dirname "$result_file")"

  NAGRYWACZ_MICROPHONE_SMOKE_RESULT="$result_file" \
  NAGRYWACZ_MICROPHONE_SMOKE_DURATION_SECONDS="$duration_seconds" \
  NAGRYWACZ_MICROPHONE_SMOKE_DEVICE_ID="$device_id" \
    "$app_binary" &
  app_pid="$!"

  for _ in {1..1200}; do
    [[ -f "$result_file" ]] && break
    kill -0 "$app_pid" >/dev/null 2>&1 \
      || fail "app exited without a result"
    sleep 0.1
  done

  [[ -f "$result_file" ]] \
    || fail "timed out; grant Recorduck microphone permission if macOS prompted"

  jq -e '
    .success == true
    and .source == "microphone"
    and (.sampleRate > 0)
    and (.channelCount > 0)
    and (.frameCount > 0)
    and (.hostTime > 0)
    and (.byteCount > 0)
    and (.writtenBufferCount > 0)
  ' "$result_file" >/dev/null \
    || {
      cat "$result_file" >&2
      fail "app did not capture microphone buffers"
    }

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

  echo "Microphone app smoke test passed."
}

if [[ -n "${NAGRYWACZ_APP_PATH:-}" ]]; then
  run_smoke_app "$NAGRYWACZ_APP_PATH"
  exit 0
fi

[[ "$signing_mode" == "ad-hoc" || "$signing_mode" == "development" ]] \
  || fail "NAGRYWACZ_MICROPHONE_SMOKE_SIGNING must be ad-hoc or development"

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
  echo "Using ad-hoc signing for microphone smoke."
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
  build >"$work_dir/build.log" 2>&1 \
  || {
    tail -200 "$work_dir/build.log" >&2
    fail "signed app build failed"
  }

run_smoke_app "$derived_data_dir/Build/Products/Debug/Recorduck.app"
