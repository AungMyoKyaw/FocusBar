# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `3.0.x` | Yes |
| `< 3.0.0` | No |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Report security issues privately via GitHub Security Advisories:

- **Private Disclosure**: [Create a GitHub Security Advisory](https://github.com/AungMyoKyaw/FocusBar/security/advisories/new)

Include:
1. Affected version (`CFBundleShortVersionString` / build number) and distribution channel (Direct/Homebrew or Mac App Store).
2. Steps to reproduce or proof-of-concept (`focusbar://` URL, malformed JSON import, or AppleScript/EventKit interaction).
3. Impact assessment and any suggested remediation.

We aim to acknowledge reports within 72 hours and release a patched build as soon as the fix is verified.

## Security Model

- **App Sandbox & Hardened Runtime**: FocusBar runs inside the macOS App Sandbox with Hardened Runtime enabled on release builds.
- **Local-First Storage**: All session logs, projects, XP, and preferences live locally on your Mac in SwiftData and `UserDefaults` with zero telemetry or accounts.
- **Least-Privilege Permissions**:
  - Apple Calendar & Reminders (EventKit) are requested only when explicitly enabled.
  - Direct/Homebrew builds use `com.apple.security.network.client` solely for manual GitHub Releases update checks and scoped AppleEvents (`com.apple.Music`, `com.spotify.client`) when optional break media auto-pause is enabled.
  - Mac App Store builds compile out update checking and AppleEvents exceptions (`-DMAC_APP_STORE`) and omit `com.apple.security.network.client`.
