#!/bin/bash
set -euo pipefail

echo "=== Xcode Cloud: ci_post_clone ==="
echo "Workflow: ${CI_WORKFLOW:-local}"
echo "Branch: ${CI_BRANCH:-n/a} | Tag: ${CI_TAG:-n/a}"
echo "Build Number: ${CI_BUILD_NUMBER:-n/a}"
echo "Action: ${CI_XCODEBUILD_ACTION:-n/a}"
sw_vers
xcodebuild -version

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

if [ "${CI_XCODEBUILD_ACTION:-}" = "test-without-building" ]; then
  echo "Skipping project.pbxproj updates for action '${CI_XCODEBUILD_ACTION}'."
  exit 0
fi

PBX_PATH="${REPO_ROOT}/FocusBar.xcodeproj/project.pbxproj"
if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  if [ ! -f "$PBX_PATH" ]; then
    echo "ERROR: project.pbxproj not found at $PBX_PATH (REPO_ROOT=$REPO_ROOT, CI_PRIMARY_REPOSITORY_PATH=${CI_PRIMARY_REPOSITORY_PATH:-unset})" >&2
    exit 1
  fi
  echo "Setting CURRENT_PROJECT_VERSION to ${CI_BUILD_NUMBER}..."
  python3 - "$PBX_PATH" "$CI_BUILD_NUMBER" <<'PY'
import re, sys
from pathlib import Path

pbx = Path(sys.argv[1])
build_num = sys.argv[2]
text = pbx.read_text(encoding="utf-8")
updated, count = re.subn(
    r"(CURRENT_PROJECT_VERSION\s*=\s*)[^;]+(;)",
    rf"\g<1>{build_num}\2",
    text,
)
if count == 0:
    raise SystemExit("ERROR: CURRENT_PROJECT_VERSION not found in project.pbxproj")
pbx.write_text(updated, encoding="utf-8")
print(f"Updated CURRENT_PROJECT_VERSION to {build_num} ({count} occurrences)")
PY
fi
