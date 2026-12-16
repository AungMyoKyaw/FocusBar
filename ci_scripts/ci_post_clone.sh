#!/bin/bash
set -euo pipefail

echo "=== Xcode Cloud: ci_post_clone ==="
echo "Workflow: ${CI_WORKFLOW:-local}"
echo "Branch: ${CI_BRANCH:-n/a} | Tag: ${CI_TAG:-n/a}"
echo "Build Number: ${CI_BUILD_NUMBER:-n/a}"
echo "Action: ${CI_XCODEBUILD_ACTION:-n/a}"
sw_vers
xcodebuild -version

REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$REPO_ROOT"

if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  echo "Setting CURRENT_PROJECT_VERSION to ${CI_BUILD_NUMBER}..."
  python3 - "$CI_BUILD_NUMBER" <<'PY'
import re, sys
from pathlib import Path

build_num = sys.argv[1]
pbx = Path("FocusBar.xcodeproj/project.pbxproj")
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
