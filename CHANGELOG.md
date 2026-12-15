# Changelog

This summary is based on the published GitHub releases. Release notes are historical descriptions, not an independent certification of every claim.

## [Unreleased]
- Coordinate GUI shutdown with HID and service work: reject new operations, skip queued work, wait asynchronously for admitted work, and close HID on its owning queue. Remove wake observers and WebKit message handler; cancel pending update request.
- Enforce consistent unsigned decimal syntax for numeric lighting mode arguments; add portable sanitizer, static-analysis, fuzzing and coverage checks.
- Replace unverified bundled font and keyboard background with system font and CSS; use an explicit bundle resource allowlist.
- Build and verify a candidate universal DMG in CI without publishing it, including ad-hoc signature integrity, both architectures, resource inventory and content hashes.
- Exercise the packaged UI in real WebKit with a mock native bridge, including startup, structured callbacks and navigation rejection.
- Compare actual installed version against validated stable release tags and report network or parsing errors honestly; only open the fixed project release page.
- Add redacted baseline secret-pattern checking of reachable Git history to CI.
- Restrict privileged WebKit messages and navigation to bundled main document; remove web-triggered snapshots, restrict external URLs, and pass native events as structured data.
- Pin checkout action and remove unrelated automatic installation into Antigravity directories.
- Separate local snapshots P1–P4 from hardware effects; reject unverified hardware profile switching, make lighting application and Flash save explicit, and validate imported snapshots.
- Report unknown firmware rather than inventing a firmware value.
- Share a user-session LaunchAgent manager between CLI and GUI, use argument-based launchctl calls and structured plist serialization, verify registration and roll back failed replacements.
- Distinguish registered, running and unknown service states; refuse automatic legacy removal during installation.
- Serialize USB reset/re-enumeration with HID transactions; automatic recovery rechecks health under the lock before resetting, and busy transport does not trigger a reset.
- Move Watchdog USB checks and brightness synchronization to a serial work queue, coalesce pending checks, and handle termination on dispatch signal sources.
- Hold the system idle-sleep assertion only while the last health check confirms a responding keyboard.
- Retry dimming after a failed write or readback; preserve the saved brightness for wake restoration. Add failure-injection tests.
- Validate CLI and native bridge numeric inputs before narrowing, reject malformed RGB values, and propagate reset/remap failures.
- Defer reset/remap UI changes until native transport acceptance; distinguish command submission from verified persistent state.
- Serialize compound HID operations across their full read/modify/write/verify sequence; add mock transport tests.
- Reject unsupported per-key writes and out-of-range remap indices; track build dependencies.
- Render imported remapping labels as text and add a regression test.
- Clarify hardware compatibility, recovery limitations and contributor safety guidance.
- Document private security reporting and release history.
- Provide an English quick start.

## [v1.0.7](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.7) — 2026-11-22
- Use display sleep/wake notifications with a settling delay for brightness changes.
- Run USB presence probes in a separate process with a timeout.
- Add a USB re-enumeration fallback after an unsuccessful reset.
- Add Watchdog regression checks for timeouts, missing devices, recovery and rapid screen transitions.

## [v1.0.5](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.5) — 2026-11-17
- Add display sleep dimming and brightness restoration.
- Coordinate GUI, CLI and Watchdog HID operations.
- Add bounded worker checks and health-based automatic recovery.

## [v1.0.3](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.3) — 2026-11-17
- Correct effect selection and matrix packet encoding.
- Improve profile index synchronization and flash save sequencing.
- Expand protocol regression tests.

## [v1.0.1](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.1) — 2026-11-14
- Introduce the optional background Watchdog, GUI setup and CLI service commands.
- Add automatic recovery on wake (subsequently refined in later versions).

## [v1.0.0](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.0) — 2026-11-14
- Initial public release: macOS GUI, CLI, lighting controls, remapping and USB recovery.
