#!/bin/bash
set -euo pipefail

echo "=== Xcode Cloud: ci_post_xcodebuild ==="
echo "Action: ${CI_XCODEBUILD_ACTION:-n/a}"

if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ] && [ -n "${CI_ARCHIVE_PATH:-}" ]; then
  APP_PATH="${CI_ARCHIVE_PATH}/Products/Applications/FocusBar.app"
  if [ ! -d "$APP_PATH" ]; then
    echo "ERROR: Expected archived app not found at $APP_PATH"
    exit 1
  fi

  echo "Verifying archived app signature and entitlements at $APP_PATH..."
  codesign --verify --deep --strict "$APP_PATH"

  ENTITLEMENTS=$(codesign -d --entitlements :- "$APP_PATH" 2>&1 || true)
  echo "$ENTITLEMENTS"

  if ! echo "$ENTITLEMENTS" | grep -q "com.apple.security.app-sandbox"; then
    echo "ERROR: com.apple.security.app-sandbox is missing from App Store archive!"
    exit 1
  fi

  if echo "$ENTITLEMENTS" | grep -q "com.apple.security.network.client"; then
    echo "ERROR: com.apple.security.network.client must not be present in App Store archive!"
    exit 1
  fi

  if echo "$ENTITLEMENTS" | grep -q "com.apple.security.get-task-allow"; then
    echo "ERROR: com.apple.security.get-task-allow must not be present in Release archive!"
    exit 1
  fi

  PLIST="$APP_PATH/Contents/Info.plist"
  SHORT_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST" 2>/dev/null || echo "unknown")
  BUILD_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST" 2>/dev/null || echo "unknown")
  echo "Verified App Store archive: v${SHORT_VER} (${BUILD_VER})"
fi
