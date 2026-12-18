#!/bin/bash
set -euo pipefail

echo "=== Xcode Cloud: ci_post_xcodebuild ==="
echo "Action: ${CI_XCODEBUILD_ACTION:-n/a}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FALLBACK_REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
if [ -n "${CI_PRIMARY_REPOSITORY_PATH:-}" ] && [ -d "${CI_PRIMARY_REPOSITORY_PATH}" ]; then
  if [ -f "${CI_PRIMARY_REPOSITORY_PATH}/FocusBar.xcodeproj/project.pbxproj" ] || [ ! -f "${FALLBACK_REPO_ROOT}/FocusBar.xcodeproj/project.pbxproj" ]; then
    REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH}"
  else
    REPO_ROOT="${FALLBACK_REPO_ROOT}"
  fi
else
  REPO_ROOT="${FALLBACK_REPO_ROOT}"
fi
cd "$REPO_ROOT"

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

  if echo "$ENTITLEMENTS" | grep -q "com.apple.security.temporary-exception.apple-events"; then
    echo "ERROR: com.apple.security.temporary-exception.apple-events must not be present in App Store archive!"
    exit 1
  fi

  if echo "$ENTITLEMENTS" | grep -q "com.apple.security.get-task-allow"; then
    echo "ERROR: com.apple.security.get-task-allow must not be present in Release archive!"
    exit 1
  fi

  PLIST="$APP_PATH/Contents/Info.plist"
  if /usr/libexec/PlistBuddy -c "Print :NSAppleEventsUsageDescription" "$PLIST" >/dev/null 2>&1; then
    echo "ERROR: NSAppleEventsUsageDescription must not be present in App Store archive Info.plist!"
    exit 1
  fi
  SHORT_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST" 2>/dev/null || echo "unknown")
  BUILD_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST" 2>/dev/null || echo "unknown")
  echo "Verified App Store archive: v${SHORT_VER} (${BUILD_VER})"
fi
