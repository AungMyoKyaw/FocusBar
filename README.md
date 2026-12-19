# FocusBar

<p align="center">
  <img src="design/AppIcon.svg" alt="FocusBar Icon" width="96" height="96" />
</p>

<h3 align="center">FocusBar</h3>

<p align="center">
  A Swiss chronograph-inspired native macOS menu bar Pomodoro timer.<br />
  100% Free &amp; Open Source — built with SwiftUI, SwiftData, Swift Charts, EventKit, and AppIntents.
</p>

<p align="center">
  <a href="https://aungmyokyaw.github.io/FocusBar/"><strong>Website</strong></a> ·
  <a href="https://github.com/AungMyoKyaw/FocusBar/releases/latest"><strong>Download v3.0.1</strong></a> ·
  <a href="#installation"><strong>Homebrew</strong></a>
</p>

<p align="center">
  <a href="https://github.com/AungMyoKyaw/FocusBar/actions/workflows/build.yml"><img src="https://github.com/AungMyoKyaw/FocusBar/actions/workflows/build.yml/badge.svg" alt="Build Status" /></a>
  <a href="https://github.com/AungMyoKyaw/FocusBar/actions/workflows/release.yml"><img src="https://github.com/AungMyoKyaw/FocusBar/actions/workflows/release.yml/badge.svg" alt="Release Status" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014.0%2B-blue" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/code%20signing-Apple%20Developer%20(Hardened%20Runtime)-success" alt="Apple Developer Signed" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License" />
</p>

---

<p align="center">
  <img src="docs/screenshots/menubar-active.png" alt="FocusBar Active Chronograph Timer Popover" width="340" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/menubar-timer.png" alt="FocusBar Ready Chronograph Timer Popover" width="340" />
</p>

## Highlights

- **Precision Chronograph Dial**: Radial dial with 60 perimeter ticks, tabular non-jitter countdown typography, quick `-5m` / `+5m` idle adjustments, `+5m` active extension, and optional **Overtime Mode** (`+MM:SS` count-up).
- **Draggable Multi-Size Floating Widget**: Pop out an always-on-top widget anywhere on screen with persistent placement and position lock. Right-click to switch between **Micro (Ring Only, 56×56)**, **Compact (Pill)**, and **Expanded (Dial)**.
- **Quick Tasks, Tags, Projects & Apple Reminders**: Log what you're working on inline with custom **Projects** (weekly goals & color badges), `#Coding`, `#Design`, `#Writing`, `#Study`, `#Planning` tags, or link active Apple Reminders tasks via EventKit with post-session completion prompts.
- **Apple Calendar, Shortcuts & Focus Filters (`AppIntents`)**: Optional automatic time-block logging to Apple Calendar, upcoming meeting warnings with auto-fit focus durations, native Siri/Shortcuts & macOS Focus Filters, `focusbar://` URL scheme (`start`, `pause`, `toggle`, `skip`, `reset`), and customizable global hotkeys (`⌃⌥⌘S`, `⌃⌥⌘R`, `⌃⌥⌘N`).
- **Offline 8-Layer Soundscape Mixer & Custom Chimes**: Synthesized **Brown Noise**, **Pink Noise**, **White Noise**, **Soft Rain**, **Gentle Wind**, **Fireplace Crackle**, **Binaural 40Hz Focus**, and **Swiss Tick** via `AVAudioEngine` (zero audio files or network calls), plus custom audio chimes.
- **Focus Protection**: Multi-monitor full-screen Liquid Glass break overlay with Soft / Friction / Hardcore strictness, active-call & screen-share suppression, 4-4-4-4 breathing cue, away/idle detection trim prompt (`CGEventSource`), and distracting-app Focus Shield / auto-hide nudges.
- **Analytics, Focus Score, Heatmap & Data Portability**: Today / Week / Month / Year / All-Time stats, Focus Score, project/task breakdowns, 26-week contribution heatmap, manual session logging & history management, CSV / Markdown / JSON export, deduplicated JSON restore, and in-app GitHub Releases update checker (Direct download).
- **100% Free & Private**: Zero subscriptions, zero telemetry, sandboxed SwiftData storage.

---

## Screenshots

### Main Window (Chronograph Console & Workspace)
Full two-column desktop workspace that opens on launch and reopen, keeping FocusBar active in the menu bar when closed.

| Light Mode | Dark Mode |
| :--------: | :-------: |
| <img src="docs/screenshots/main-window-statistics.png" alt="FocusBar Main Window Light Mode" width="440" /> | <img src="docs/screenshots/main-window-statistics-dark.png" alt="FocusBar Main Window Dark Mode" width="440" /> |

### Menu Bar Chronograph (Active & Ready)
| Active Focus Session (4K Desktop) | Ready State (4K Desktop) |
| :-------------------------------: | :----------------------: |
| <img src="docs/screenshots/menubar-active-4k.png" alt="FocusBar Active Dial 4K" width="440" /> | <img src="docs/screenshots/menubar-timer-4k.png" alt="FocusBar Ready Dial 4K" width="440" /> |

### Analytics Dashboard
Comprehensive focus hours, completed session counts, average session lengths, best day tracking, 26-week weekday-aligned heatmap, and hourly focus distribution charts.

| Today | This Week | This Month |
| :---: | :-------: | :--------: |
| <img src="docs/screenshots/stats-today.png" alt="Statistics Today" width="280" /> | <img src="docs/screenshots/stats-week.png" alt="Statistics This Week" width="280" /> | <img src="docs/screenshots/stats-month.png" alt="Statistics This Month" width="280" /> |

### Gamification & Achievements
Track your focus journey with 30-level progression (from *Seedling* to *Focus Master*), XP rewards, streak freezes, and 20 milestone badges.

| All Achievements | Locked Badges | Milestone Unlocks |
| :--------------: | :-----------: | :---------------: |
| <img src="docs/screenshots/achievements-all.png" alt="All Achievements" width="280" /> | <img src="docs/screenshots/achievements-locked.png" alt="Locked Badges" width="280" /> | <img src="docs/screenshots/achievements-unlocked.png" alt="Unlocked Badges" width="280" /> |

---

## Security & Code Signing

FocusBar is built with strict privacy and security guarantees:

- **Apple Developer Certificate**: Codesigned using an official Apple Developer ID certificate (`TeamIdentifier: ZSQUH7GKC5`).
- **Hardened Runtime**: Enabled with Apple runtime security mitigations (`flags=0x10000(runtime)`).
- **App Sandbox**: Fully sandboxed (`com.apple.security.app-sandbox = true`) with explicit user permissions for Apple Calendar and Reminders via EventKit.
- **Zero Telemetry**: No analytics, no trackers, no remote network calls. All Pomodoro history, achievements, and stats remain strictly on your device in SwiftData.

---

## Installation

### Homebrew Cask

```bash
brew install --cask aungmyokyaw/tap/focusbar
```

### Direct Download

1. Download the latest `FocusBar.app.zip` from [GitHub Releases](https://github.com/AungMyoKyaw/FocusBar/releases).
2. Unzip the archive.
3. Drag `FocusBar.app` into your `/Applications` folder.

---

## Usage & Shortcuts

| Action | Control / Shortcut |
| :--- | :--- |
| **Start / Pause / Resume** | Primary button, `Space` in popover, or global `⌃⌥⌘S` |
| **Reset Session** | `⌘R` in popover or global `⌃⌥⌘R` |
| **Skip Session** | `⌘→` in popover or global `⌃⌥⌘N` |
| **Floating Widget** | Click the PiP icon in the popover header; drag anywhere; right-click for Micro / Compact / Expanded sizes or Lock Position |
| **Ambient Soundscape** | Click the waveform icon in the popover header to cycle Off / Brown Noise / Soft Rain / Swiss Tick |
| **URL Scheme** | `focusbar://start?minutes=50&task=Ship+v2`, `focusbar://pause`, `focusbar://toggle`, `focusbar://skip`, `focusbar://reset` |

---

## Development

### Requirements

- macOS 14.0 (Sonoma) or later
- Xcode 15.0 or later
- Command Line Tools (`xcode-select --install`)

### Commands

```bash
# Build debug binary
make build

# Build universal release binary (arm64 + x86_64) signed with Apple Developer certificate
make release

# Verify code signature, team ID, and entitlements
make verify-signature

# Create release xcarchive
make archive

# Export for App Store Connect distribution
make export-appstore

# Run unit tests + headless offscreen UI tests
make test

# Run strict SwiftLint check
make lint

# Run headless offscreen UI verification
make ui-test-headless

# Run foreground XCUITest UI tests (hijacks focus)
make ui-test

# Build and launch locally
make dev

# Stop running FocusBar instance
make stop

# Clean build artifacts
make clean
```

---

## Release Process

Push a semver version tag (`v3.0.1`) to trigger the GitHub Actions release workflow:
1. Runs full test suite (`FocusBarTests`).
2. Builds universal binary (`arm64` + `x86_64`).
3. Signs binary with Apple Developer certificate and Hardened Runtime.
4. Publishes GitHub Release with automated changelog and attaches `FocusBar.app.zip`.

---

## License

FocusBar is open-source software licensed under the [MIT License](LICENSE).
