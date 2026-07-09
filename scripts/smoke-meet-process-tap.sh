#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-meet-process-tap.XXXXXX")"
chrome_profile="$work_dir/chrome-profile-primary"
secondary_chrome_profile="$work_dir/chrome-profile-secondary"
meet_page="$work_dir/meet-smoke.html"
chrome_log="$work_dir/chrome.log"
harness_log="$work_dir/harness.log"
result_file="${NAGRYWACZ_MEET_PROCESS_TAP_RESULT_FILE:-$work_dir/meet-process-tap-result.json}"
require_dynamic_update="${NAGRYWACZ_MEET_REQUIRE_DYNAMIC_UPDATE:-0}"
minimum_duration_seconds="${NAGRYWACZ_MEET_MINIMUM_DURATION_SECONDS:-}"
chrome_pid=""
secondary_chrome_pid=""
harness_pid=""

fail() {
  echo "Meet Process Tap smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  if [[ -n "$chrome_pid" ]]; then
    kill "$chrome_pid" >/dev/null 2>&1 || true
    wait "$chrome_pid" 2>/dev/null || true
  fi
  if [[ -n "$secondary_chrome_pid" ]]; then
    kill "$secondary_chrome_pid" >/dev/null 2>&1 || true
    wait "$secondary_chrome_pid" 2>/dev/null || true
  fi
  pkill -TERM -f "$chrome_profile" >/dev/null 2>&1 || true
  pkill -TERM -f "$secondary_chrome_profile" >/dev/null 2>&1 || true
  rm -rf "$work_dir"
}
trap cleanup EXIT

find_latest_app() {
  find "$HOME/Library/Developer/Xcode/DerivedData" \
    -path '*/Build/Products/Debug/Recorduck.app/Contents/MacOS/Recorduck' \
    -type f \
    -print 2>/dev/null \
    | while IFS= read -r executable; do
      stat -f '%m %N' "$executable"
    done \
    | sort -nr \
    | head -1 \
    | cut -d' ' -f2- \
    | sed 's#/Contents/MacOS/Recorduck$##'
}

find_chrome_app() {
  if [[ -n "${NAGRYWACZ_CHROME_APP:-}" ]]; then
    printf '%s\n' "$NAGRYWACZ_CHROME_APP"
    return
  fi

  for candidate in \
    "/Applications/Google Chrome.app" \
    "$HOME/Applications/Google Chrome.app"
  do
    if [[ -x "$candidate/Contents/MacOS/Google Chrome" ]]; then
      printf '%s\n' "$candidate"
      return
    fi
  done
}

app_path="${NAGRYWACZ_APP_PATH:-}"
if [[ -z "$app_path" ]]; then
  app_path="$(find_latest_app)"
fi
[[ -n "$app_path" ]] || fail "build NagrywaczApp in Xcode first or set NAGRYWACZ_APP_PATH"
[[ -x "$app_path/Contents/MacOS/Recorduck" ]] || fail "Recorduck executable is missing: $app_path"
codesign --verify --deep --strict "$app_path" \
  || fail "Recorduck.app is not validly signed: $app_path"

[[ "$require_dynamic_update" == "0" || "$require_dynamic_update" == "1" ]] \
  || fail "NAGRYWACZ_MEET_REQUIRE_DYNAMIC_UPDATE must be 0 or 1"
if [[ -z "$minimum_duration_seconds" ]]; then
  if [[ "$require_dynamic_update" == "1" ]]; then
    minimum_duration_seconds=8
  else
    minimum_duration_seconds=2
  fi
fi
mkdir -p "$(dirname "$result_file")"

chrome_app="$(find_chrome_app)"
[[ -n "$chrome_app" ]] || fail "Google Chrome.app not found; set NAGRYWACZ_CHROME_APP"
chrome_binary="$chrome_app/Contents/MacOS/Google Chrome"
[[ -x "$chrome_binary" ]] || fail "Chrome binary is not executable: $chrome_binary"

mkdir -p "$chrome_profile" "$secondary_chrome_profile"
cat >"$meet_page" <<'HTML'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Google Meet Smoke Audio</title>
  <style>
    body {
      background: #101418;
      color: #f8fafc;
      font: 16px -apple-system, BlinkMacSystemFont, sans-serif;
      margin: 48px;
    }
    .card {
      max-width: 640px;
      padding: 24px;
      border: 1px solid #334155;
      border-radius: 16px;
      background: #17202a;
    }
  </style>
</head>
<body>
  <main class="card">
    <h1>Google Meet smoke audio</h1>
    <p>This deterministic local page generates low-volume WebAudio for the Recorduck Process Tap harness.</p>
    <p id="status">starting audio…</p>
  </main>
  <script>
    const status = document.getElementById("status");
    const context = new AudioContext();
    const gain = context.createGain();
    gain.gain.value = 0.025;
    gain.connect(context.destination);

    function oscillator(frequency, type, detune) {
      const osc = new OscillatorNode(context, { frequency, type, detune });
      const localGain = context.createGain();
      localGain.gain.value = 0.5;
      osc.connect(localGain).connect(gain);
      osc.start();
    }

    async function startAudio() {
      await context.resume();
      oscillator(location.hash === "#secondary" ? 587.33 : 440, "sine", 0);
      oscillator(location.hash === "#secondary" ? 739.99 : 554.37, "triangle", 2);
      status.textContent = `audio running: ${location.hash || "#primary"}`;
    }

    startAudio().catch(error => {
      status.textContent = `audio failed: ${error}`;
    });
  </script>
</body>
</html>
HTML

meet_url="$(
  /usr/bin/python3 - "$meet_page" <<'PY'
import pathlib
import sys

print(pathlib.Path(sys.argv[1]).resolve().as_uri())
PY
)"

"$chrome_binary" \
  --user-data-dir="$chrome_profile" \
  --no-first-run \
  --no-default-browser-check \
  --disable-default-apps \
  --autoplay-policy=no-user-gesture-required \
  --disable-background-timer-throttling \
  --disable-renderer-backgrounding \
  --disable-backgrounding-occluded-windows \
  --new-window "$meet_url#primary" \
  >"$chrome_log" 2>&1 &
chrome_pid="$!"

sleep 4

if [[ "$require_dynamic_update" == "1" ]]; then
  NAGRYWACZ_APP_PATH="$app_path" \
  NAGRYWACZ_PROCESS_TAP_SMOKE_MODE="meet-chrome" \
  NAGRYWACZ_PROCESS_TAP_SMOKE_MINIMUM_DURATION_SECONDS="$minimum_duration_seconds" \
  NAGRYWACZ_PROCESS_TAP_SMOKE_REQUIRE_UPDATE=1 \
  NAGRYWACZ_PROCESS_TAP_SMOKE_RESULT_FILE="$result_file" \
    bash "$project_root/scripts/smoke-process-tap-app.sh" \
    >"$harness_log" 2>&1 &
  harness_pid="$!"

  sleep 3
  "$chrome_binary" \
    --user-data-dir="$secondary_chrome_profile" \
    --no-first-run \
    --no-default-browser-check \
    --disable-default-apps \
    --autoplay-policy=no-user-gesture-required \
    --disable-background-timer-throttling \
    --disable-renderer-backgrounding \
    --disable-backgrounding-occluded-windows \
    --new-window "$meet_url#secondary" \
    >>"$chrome_log" 2>&1 &
  secondary_chrome_pid="$!"

  if ! wait "$harness_pid"; then
    tail -200 "$harness_log" >&2
    fail "Process Tap app smoke failed"
  fi
else
  if ! NAGRYWACZ_APP_PATH="$app_path" \
    NAGRYWACZ_PROCESS_TAP_SMOKE_MODE="meet-chrome" \
    NAGRYWACZ_PROCESS_TAP_SMOKE_MINIMUM_DURATION_SECONDS="$minimum_duration_seconds" \
    NAGRYWACZ_PROCESS_TAP_SMOKE_REQUIRE_UPDATE=0 \
    NAGRYWACZ_PROCESS_TAP_SMOKE_RESULT_FILE="$result_file" \
      bash "$project_root/scripts/smoke-process-tap-app.sh" \
      >"$harness_log" 2>&1
  then
    tail -200 "$harness_log" >&2
    fail "Process Tap app smoke failed"
  fi
fi
cat "$harness_log"

if [[ "$require_dynamic_update" == "1" ]]; then
  jq -e '
    .success == true
    and .mode == "meet-chrome"
    and .application == "chrome"
    and .privateTap == true
    and .muteBehavior == "unmuted"
    and .nonZeroAudio == true
    and .requireUpdate == true
    and (.updateCount >= 1)
    and (.sourceProcessCount >= 2)
    and ((.sourceObjectIDs | length) >= 2)
  ' "$result_file" >/dev/null \
    || {
      cat "$result_file" >&2
      fail "Chrome/Meet dynamic-update result did not satisfy smoke criteria"
    }
else
  jq -e '
    .success == true
    and .mode == "meet-chrome"
    and .application == "chrome"
    and .privateTap == true
    and .muteBehavior == "unmuted"
    and .nonZeroAudio == true
    and .requireUpdate == false
    and (.sourceProcessCount >= 1)
    and ((.sourceObjectIDs | length) >= 1)
  ' "$result_file" >/dev/null \
    || {
      cat "$result_file" >&2
      fail "Chrome/Meet capture result did not satisfy smoke criteria"
    }
fi

echo "Meet Process Tap smoke test passed."
