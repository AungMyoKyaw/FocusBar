# FocusBar Agent Documentation

Native macOS menu bar Pomodoro timer with SwiftData persistence, XP/streak tracking, and Apple Reminders integration.

## Overview

- **Type**: Menu bar app (`LSUIElement = YES`, no Dock icon)
- **Framework**: SwiftUI (`MenuBarExtra`, `Swift Charts`), SwiftData, EventKit, ServiceManagement
- **Platform**: macOS 14.0+ (Sonoma), Swift 5.9+ (`MainActor` default isolation)
- **Architecture**: MVVM with a Service layer and `DESIGN.md` visual system

## Commands

```bash
# Debug build
make build
# or: xcodebuild -project FocusBar.xcodeproj -scheme FocusBar -configuration Debug build

# Release build (signed with Apple Developer certificate and hardened runtime)
make release

# Verify code signature and entitlements (ensures get-task-allow is absent)
make verify-signature

# Check local notarization & App Store Connect readiness
make notarize-check

# Archive for App Store
make archive

# Export for App Store Connect upload
make export-appstore

# Unit tests + headless offscreen UI tests (completely background, zero focus stealing)
make test
# or: xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS' -only-testing:FocusBarTests

# Background / non-focus-stealing UI & offscreen rendering verification
make ui-test-headless

# Foreground UI tests (XCTest — WARNING: hijacks active desktop cursor, keyboard, and window focus)
make ui-test
# or: xcodebuild test -project FocusBar.xcodeproj -scheme FocusBar -destination 'platform=macOS' -only-testing:FocusBarUITests
```

## Project Structure

- `DESIGN.md`: Visual system tokens, typography, and accessibility rules (Surface Mode: `Operate`).
- `FocusBar/App/FocusBarApp.swift`: `@main`, `FocusBarAppDelegate` first-launch onboarding window, `MenuBarExtra`, `ModelContainer`, and window scenes.
- `FocusBar/Models/`: SwiftData `@Model` types (`Session`, `DailyStats`, `Achievement`), `SessionType`, and `AppError`.
- `FocusBar/ViewModels/`: `@Observable` view models (`TimerViewModel`, `GamificationViewModel`, `StatsViewModel`, `SettingsViewModel`, `RemindersViewModel`, `OnboardingViewModel`).
- `FocusBar/Services/`: `TimerService`, `GamificationService`, `StreakService`, `NotificationService`, `ReminderService`, `ExportService`, `LoggingService`.
- `FocusBar/Utilities/`: `Constants`, `UserDefaultsKeys`, `FocusBarTheme`.
- `FocusBar/Views/`: `MenuBar/`, `Settings/`, `Stats/`, `Achievements/`, `Onboarding/`, `Components/`.
- `FocusBarTests/`: Swift Testing & XCTest unit tests plus `HeadlessUITests.swift` (offscreen `NSHostingView` rendering & UI state verification with zero focus stealing).
- `FocusBarUITests/`: XCTest UI tests.
- `ci_scripts/`: Xcode Cloud lifecycle scripts (`ci_post_clone.sh`, `ci_pre_xcodebuild.sh`, `ci_post_xcodebuild.sh`).
- `FocusBar.xcodeproj/xcshareddata/xcschemes/FocusBar.xcscheme`: Shared Xcode scheme used by Xcode Cloud and `xcodebuild`.

## Xcode Cloud

App Store Connect and TestFlight CI/CD are configured for **Xcode Cloud** (see `docs/XCODE_CLOUD.md`):
- `ci_post_clone.sh` and `ci_pre_xcodebuild.sh` set `CURRENT_PROJECT_VERSION` to `$CI_BUILD_NUMBER`.
- When `CI_XCODEBUILD_ACTION=archive`, `ci_pre_xcodebuild.sh` switches `CODE_SIGN_ENTITLEMENTS` to `FocusBar/FocusBar-AppStore.entitlements` and adds `-DMAC_APP_STORE`.
- `ci_post_xcodebuild.sh` verifies the archive signature, `app-sandbox` entitlement, and absence of `network.client` / `get-task-allow`.

## Gotchas

1. **Menu Bar Label**: `MenuBarExtra` uses `TimerDisplayView` reading `TimerViewModel` (`menuBarSystemImage`, `menuBarTitle`, `sessionProgress`).
2. **SwiftData + `@AppStorage` Split**: Structured records live in SwiftData; scalar progress and preferences live in `UserDefaults`.
3. **EventKit Lazy Auth**: Reminders permission is requested only when the user taps Connect Apple Reminders or during onboarding; use `#available(macOS 14, *)` for `.fullAccess`.
4. **Timer Accuracy**: Uses `Date`-based elapsed time with `NSWorkspace` sleep/wake observers (removed in `deinit` from `NSWorkspace.shared.notificationCenter`) and a 300ms debounce guard.
5. **Xcode File Sync**: Project uses `PBXFileSystemSynchronizedRootGroup` on `FocusBar/`; files added inside `FocusBar/` are auto-included in the app target.
6. **Onboarding Window**: `FocusBarAppDelegate` opens an `NSWindow` on `applicationDidFinishLaunching` when `hasCompletedOnboarding` is false, so first-launch users see it without clicking the menu bar icon first.
