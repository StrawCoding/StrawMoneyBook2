#!/bin/bash
# Runs the app in an iOS 26 simulator and photographs every screen into ./shots (macOS only).
set -euo pipefail
cd "$(dirname "$0")/.."
ID="$(sed -nE 's/^SMB_BUNDLE_ID *= *([^ ]+).*/\1/p' ios/Flutter/AppIdentity.xcconfig)"
OUT="$PWD/shots"
mkdir -p "$OUT"

flutter build ios --simulator --debug -t tool/shots_main.dart

DEVICE="$(xcrun simctl create shots "iPhone 17")"
xcrun simctl boot "$DEVICE"
xcrun simctl bootstatus "$DEVICE"
# Traditional Chinese, as the reference pictures of the SwiftUI app.
xcrun simctl spawn "$DEVICE" defaults write -g AppleLanguages -array zh-Hant-TW
xcrun simctl spawn "$DEVICE" defaults write -g AppleLocale zh_TW
xcrun simctl status_bar "$DEVICE" override --time 9:41
xcrun simctl install "$DEVICE" build/ios/iphonesimulator/Runner.app
# The sample book, written by the SwiftUI app.
DATA="$(xcrun simctl get_app_container "$DEVICE" "$ID" data)"
SUPPORT="$DATA/Library/Application Support"
mkdir -p "$SUPPORT/StrawMoneyBook2"
cp test/fixtures/swift/swift-book.json "$SUPPORT/StrawMoneyBook2/ledger.json"
xcrun simctl launch --stdout="$OUT/app.log" --stderr="$OUT/app.log" "$DEVICE" "$ID" -AppleLanguages "(zh-Hant-TW)"

DEADLINE=$((SECONDS + 1200))
while true; do
  if [ -f "$SUPPORT/shot" ]; then
    NAME="$(cat "$SUPPORT/shot")"
    if [ "$NAME" = done ]; then break; fi
    if [ -n "$NAME" ]; then
      xcrun simctl io "$DEVICE" screenshot "$OUT/$NAME.png" >/dev/null 2>&1
      rm "$SUPPORT/shot"
      echo "$NAME"
    fi
  fi
  if [ $SECONDS -gt $DEADLINE ]; then
    xcrun simctl io "$DEVICE" screenshot "$OUT/zz-timeout.png"
    echo "timed out" >&2
    exit 1
  fi
  sleep 0.2
done
[ ! -f "$OUT/zz-failed.png" ]
