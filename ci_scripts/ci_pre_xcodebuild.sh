#!/bin/bash
set -euo pipefail

echo "=== Xcode Cloud: ci_pre_xcodebuild ==="
echo "Action: ${CI_XCODEBUILD_ACTION:-n/a} | Build Number: ${CI_BUILD_NUMBER:-n/a}"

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

if [ ! -f "FocusBar.xcodeproj/project.pbxproj" ]; then
  echo "Skipping project.pbxproj update (not present during ${CI_XCODEBUILD_ACTION:-unknown})."
  exit 0
fi

# test-without-building runs against pre-built test products and may not have a
# mutable source checkout or need project.pbxproj edits.
case "${CI_XCODEBUILD_ACTION:-}" in
  test-without-building)
    echo "Skipping project.pbxproj updates for action '${CI_XCODEBUILD_ACTION}'."
    exit 0
    ;;
esac

PBX_PATH="${REPO_ROOT}/FocusBar.xcodeproj/project.pbxproj"
if [ ! -f "$PBX_PATH" ]; then
  echo "ERROR: project.pbxproj not found at $PBX_PATH (REPO_ROOT=$REPO_ROOT, CI_PRIMARY_REPOSITORY_PATH=${CI_PRIMARY_REPOSITORY_PATH:-unset})" >&2
  exit 1
fi

if [ -n "${CI_BUILD_NUMBER:-}" ]; then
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

# For Xcode Cloud archive builds (App Store Connect / TestFlight), enforce App Store
# entitlements (no network.client) and -DMAC_APP_STORE (strips GitHub UpdateCheckService).
if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ]; then
  echo "Configuring project.pbxproj for Mac App Store archive..."
  python3 - "$PBX_PATH" <<'PY'
import re, sys
from pathlib import Path

pbx = Path(sys.argv[1])
text = pbx.read_text(encoding="utf-8")

# 1. Switch entitlements and Info.plist to App Store variants
text, ent_count = re.subn(
    r"CODE_SIGN_ENTITLEMENTS\s*=\s*FocusBar/FocusBar\.entitlements;",
    "CODE_SIGN_ENTITLEMENTS = FocusBar/FocusBar-AppStore.entitlements;",
    text,
)
text, plist_count = re.subn(
    r"INFOPLIST_FILE\s*=\s*Info\.plist;",
    "INFOPLIST_FILE = Info-AppStore.plist;",
    text,
)

# 2. Add -DMAC_APP_STORE to FocusBar Release configuration (D69848C32F3F9CDF007AC65D)
release_pattern = re.compile(
    r"(D69848C32F3F9CDF007AC65D\s*/\*\s*Release\s*\*/\s*=\s*\{\s*isa\s*=\s*XCBuildConfiguration;\s*buildSettings\s*=\s*\{)(.*?)(\n\t\t\t\};)",
    re.DOTALL,
)
match = release_pattern.search(text)
if not match:
    raise SystemExit("ERROR: Could not locate FocusBar Release configuration D69848C32F3F9CDF007AC65D")

settings_body = match.group(2)
if "-DMAC_APP_STORE" not in settings_body:
    if "OTHER_SWIFT_FLAGS" in settings_body:
        settings_body = re.sub(
            r"(OTHER_SWIFT_FLAGS\s*=\s*\()",
            r'\1\n\t\t\t\t\t"-DMAC_APP_STORE",',
            settings_body,
            count=1,
        )
    else:
        settings_body += '\n\t\t\t\tOTHER_SWIFT_FLAGS = (\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"-DMAC_APP_STORE",\n\t\t\t\t);'
    settings_body = re.sub(
        r'\n?\s*INFOPLIST_KEY_NSAppleEventsUsageDescription\s*=\s*"[^"]*";',
        "",
        settings_body,
    )
    text = text[:match.start(2)] + settings_body + text[match.end(2):]

pbx.write_text(text, encoding="utf-8")
print(
    f"Configured App Store archive: entitlements_updated={ent_count}, "
    f"infoplist_updated={plist_count}, -DMAC_APP_STORE=enabled"
)
PY
fi
