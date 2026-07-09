#!/usr/bin/env bash

set -euo pipefail

resources="${1:-}"

fail() {
  echo "Permission configuration check failed: $1" >&2
  exit 1
}

[[ -n "$resources" ]] \
  || fail "usage: check-permission-config.sh APP_RESOURCES"
[[ -d "$resources" ]] || fail "resources directory does not exist"

info_plist="$resources/Info.plist"
[[ -f "$info_plist" ]] || fail "Info.plist is missing"
plutil -lint "$info_plist" >/dev/null || fail "Info.plist is invalid"

for key in NSMicrophoneUsageDescription NSAudioCaptureUsageDescription; do
  value="$(plutil -extract "$key" raw "$info_plist" 2>/dev/null)" \
    || fail "$key is missing from Info.plist"
  [[ -n "$value" ]] || fail "$key is empty in Info.plist"

  for locale in pl en; do
    localized_plist="$resources/$locale.lproj/InfoPlist.strings"
    [[ -f "$localized_plist" ]] \
      || fail "$locale localization is missing"
    plutil -lint "$localized_plist" >/dev/null \
      || fail "$locale localization is invalid"
    localized_value="$(
      plutil -extract "$key" raw "$localized_plist" 2>/dev/null
    )" || fail "$key is missing from $locale localization"
    [[ -n "$localized_value" ]] \
      || fail "$key is empty in $locale localization"
  done
done

echo "Permission configuration check passed."
