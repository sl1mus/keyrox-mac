# Security policy

## Scope and supported versions

Please report issues in the current released version and current main branch of Keyrox Control. Earlier versions may contain already corrected defects. This is a volunteer-maintained project; no response or patch deadline is guaranteed.

Relevant areas include HID input validation, USB recovery, the local WebKit-to-native bridge, Watchdog installation and removal, local files and release integrity.

## Reporting a vulnerability

Use GitHub's [private vulnerability reporting](https://github.com/sl1mus/keyrox-mac/security/advisories/new) if enabled. If it is unavailable, contact the maintainer through an existing private communication channel. A public issue may request a private reporting channel, but must not contain exploit details, credentials, personal information or sensitive diagnostic dumps.

Include the version or commit, operating system, architecture, keyboard VID/PID where relevant, expected and actual behavior, potential impact and a minimal safe reproduction. Use only equipment and accounts you are authorized to test. Prefer mocked HID input for malformed reports.

Do not publish sensitive technical details before the maintainer has had an opportunity to assess and address them.

## Operational precautions

- Use the published repository and release artifacts; verify hashes when supplied.
- Do not use experimental USB commands on production or unattended systems.
- Keep an alternate input device available while testing recovery or remapping.
- Review the [compatibility notes](docs/COMPATIBILITY.md) and Watchdog sleep behavior before enabling background protection.
- Report installation or recovery failures rather than repeatedly resetting an unresponsive device.
