# Compatibility and validation

This matrix separates build evidence from physical device evidence. It is not a promise of compatibility with every firmware revision.

| Target | Status | Evidence |
| --- | --- | --- |
| Red Square Keyrox TKL V2, USB 1a2c:2511 | Maintainer-reported physical testing | [v1.0.5 release](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.5) |
| Intel iMac, macOS Sonoma via OCLP | Maintainer-reported display sleep/wake and recovery testing | [v1.0.7 release](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.7) |
| Apple Silicon and Intel | Automated universal build; not equivalent to physical testing on both architectures | [CI run](https://github.com/sl1mus/keyrox-mac/actions/runs/44999224969) |
| Keyrox TKL V1, USB 1a2c:1511 | Recognized in code; separate hardware validation not established here | [Protocol header](https://github.com/sl1mus/keyrox-mac/blob/7f59f900e5eba640bf552a7c7c1492a5f9e9a031/keyrox_proto.h) |
| Other keyboards or firmware variants | Unverified | Do not assume compatibility based only on controller family |

## Known limitations

- USB recovery cannot address a device absent from the USB bus. The underlying cause of complete USB disappearance remains unresolved.
- Effect brightness does not necessarily reflect the hardware Fn + Esc LED toggle.
- Custom Matrix dimming relies on the most recent frame applied by the current application version.
- Watchdog background protection prevents automatic idle system sleep while the last health check confirms a responding keyboard; the assertion is released on a failed or absent-device check.
- Successful compilation and mocked unit tests do not establish physical-device reliability.

## Safe validation checklist

1. Record OS version, architecture, USB VID/PID and firmware if available; remove serial numbers and personal data from shared logs.
2. Run `make test` and `make universal` on macOS. Record the commit and return codes.
3. On a supported device, check read-only status first, with a second input device available.
4. Test supported lighting modes, local snapshot selection (no USB changes), explicit lighting application, then check restoration across screen sleep/wake.
5. Check Watchdog installation, operation and removal, including failure reporting and sleep behavior.
6. Only test recovery on authorized, non-critical equipment; do not intentionally send undocumented HID commands.
7. Report pass, fail or not run separately for each case. Avoid claiming support for untested hardware.

- Recovery arbitration covers updated GUI, CLI and Watchdog processes under the same user account. Older binaries, other users and external tools do not participate in this lock; multiple matching keyboards are still unverified.

- Hardware profile switching is unverified. P1-P4 are local snapshots; effect selectors are not profile indices. Existing JSON snapshots remain readable if structurally valid. Remaps/matrix backups are not automatically replayed. Explicit lighting application uses existing supported operations, can partially apply on failure, and does not send an explicit Flash save command. Firmware information may be unknown.

- Candidate single-device policy: USB enumeration must identify exactly one supported device, HID must belong to its USB registry entry, and each outgoing report rechecks the pinned USB identity. Recovery pins a registry entry under the lock and refuses fallback to a different entry, even after re-enumeration. A changed registry ID may therefore require reconnect/retry rather than a claimed successful recovery. Multiple-device operation is intentionally unsupported. Physical validation of IOKit ancestry, hotplug timing and recovery is still required; enumeration is not an atomic hardware topology lock. Older binaries do not enforce this policy. Saved brightness and matrix records are scoped to the current boot-session UUID and USB registry ID. Legacy unscoped records are ignored. Reconnect, reset with changed registry ID, or reboot can intentionally prevent restoration of the previous dimmed brightness or matrix; set lighting manually again. The UUID lookup and identity ancestry must be validated on actual supported macOS hardware. No claim is made that the registry identity is a persistent hardware serial number.
