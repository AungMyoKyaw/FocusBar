# Xcode Cloud CI/CD Guide — FocusBar

FocusBar uses **Xcode Cloud** for automated macOS testing, TestFlight builds, and Mac App Store Connect archive/upload.

## Repository Configuration

- **Shared Scheme**: `FocusBar.xcodeproj/xcshareddata/xcschemes/FocusBar.xcscheme`
  - **Build / Profile / Analyze / Archive**: Targets `FocusBar` (`Release` for Archive/Profile, `Debug` for Run/Test/Analyze).
  - **Test**: Runs `FocusBarTests` (unit tests + `HeadlessUITests` offscreen UI verification). `FocusBarUITests` is marked skipped in the shared scheme because macOS UI automation requires interactive Accessibility permissions; run `make ui-test` locally when needed.
- **Xcode Cloud Manifest**: `FocusBar.xcodeproj/xcshareddata/xcodecloud/manifest.json`
- **CI Scripts (`ci_scripts/`)**:
  - `ci_scripts/ci_post_clone.sh`: Logs runner/Xcode versions and sets `CURRENT_PROJECT_VERSION` to `$CI_BUILD_NUMBER`.
  - `ci_scripts/ci_pre_xcodebuild.sh`: Ensures `CURRENT_PROJECT_VERSION=$CI_BUILD_NUMBER`, and when `CI_XCODEBUILD_ACTION=archive`, switches `CODE_SIGN_ENTITLEMENTS` to `FocusBar/FocusBar-AppStore.entitlements` (excluding `com.apple.security.network.client`) and adds `-DMAC_APP_STORE` to `OTHER_SWIFT_FLAGS` (compiling out `UpdateCheckService` and the in-app update UI per App Review Guideline 2.4.5(vii)).
  - `ci_scripts/ci_post_xcodebuild.sh`: For `archive` builds, verifies `codesign --verify --deep --strict`, confirms `com.apple.security.app-sandbox` is present, confirms `com.apple.security.network.client` and `com.apple.security.get-task-allow` are absent, and logs `CFBundleShortVersionString` / `CFBundleVersion`.

## Recommended Xcode Cloud Workflows

1. **CI — Build & Test** (Trigger: Push to `master` & Pull Requests)
   - **Action**: Test (macOS)
   - **Scheme**: `FocusBar`
   - Runs `FocusBarTests` (including `HeadlessUITests`).
2. **Release — Mac App Store & TestFlight** (Trigger: Tags matching `v*` or manual start)
   - **Action**: Archive (macOS)
   - **Scheme**: `FocusBar`
   - **Post-Actions**: TestFlight Internal/External Testing and/or App Store Connect release preparation.
   - Automatic build numbering is handled via `$CI_BUILD_NUMBER`.

## Local vs. Xcode Cloud Differences

- **Local `make release`**: Builds a universal Developer ID app with `FocusBar/FocusBar.entitlements` (retaining `UpdateCheckService`) for GitHub Releases / Homebrew Cask.
- **Local `make archive` / Xcode Cloud Archive**: Builds with `FocusBar/FocusBar-AppStore.entitlements` and `-DMAC_APP_STORE` for Mac App Store Connect.
