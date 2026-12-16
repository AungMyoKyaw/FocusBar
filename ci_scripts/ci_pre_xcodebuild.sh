#!/bin/bash
set -euo pipefail

echo "=== Xcode Cloud: ci_pre_xcodebuild ==="
echo "Action: ${CI_XCODEBUILD_ACTION:-n/a} | Build Number: ${CI_BUILD_NUMBER:-n/a}"

REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$REPO_ROOT"

if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  python3 - "$CI_BUILD_NUMBER" <<'PY'
import re, sys
from pathlib import Path

build_num = sys.argv[1]
pbx = Path("FocusBar.xcodeproj/project.pbxproj")
text = pbx.read_text(encoding="utf-8")
updated, _ = re.subn(
    r"(CURRENT_PROJECT_VERSION\s*=\s*)[^;]+(;)",
    rf"\g<1>{build_num}\2",
    text,
)
pbx.write_text(updated, encoding="utf-8")
PY
fi

# For Xcode Cloud archive builds (App Store Connect / TestFlight), enforce App Store
# entitlements (no network.client) and -DMAC_APP_STORE (strips GitHub UpdateCheckService).
if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ]; then
  echo "Configuring project.pbxproj for Mac App Store archive..."
  python3 - <<'PY'
import re
from pathlib import Path

pbx = Path("FocusBar.xcodeproj/project.pbxproj")
text = pbx.read_text(encoding="utf-8")

# 1. Switch entitlements to App Store entitlements
text, ent_count = re.subn(
    r"CODE_SIGN_ENTITLEMENTS\s*=\s*FocusBar/FocusBar\.entitlements;",
    "CODE_SIGN_ENTITLEMENTS = FocusBar/FocusBar-AppStore.entitlements;",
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
    text = text[:match.start(2)] + settings_body + text[match.end(2):]

pbx.write_text(text, encoding="utf-8")
print(f"Configured App Store archive: entitlements_updated={ent_count}, -DMAC_APP_STORE=enabled")
PY
fi
