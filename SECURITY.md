# Security policy

## Supported versions

Security fixes target the current main branch and latest release. Earlier releases are not actively maintained. This project is independent of the keyboard vendor.

## Reporting

Please use GitHub's private vulnerability reporting feature if available, or contact the maintainer privately through the contact information on the GitHub profile. If no private channel is available, open a public issue requesting a private contact channel without including vulnerability details, credentials or sensitive diagnostic data.

Include the affected revision, macOS version, keyboard VID/PID and firmware if known, expected and actual behavior, and sanitized reproduction steps. Do not share personal paths, profile contents, secrets or device identifiers unnecessarily. There is no guaranteed response time.

## Safety and scope

Keyrox communicates directly with hardware and can change persistent keyboard settings. Test unfamiliar firmware and protocol changes on hardware you own; use non-mutating checks first. Do not run installation commands with sudo unless explicitly required and reviewed. Hardware recovery is not guaranteed when the device disappears from the USB bus.

Automated tests do not establish hardware compatibility or absence of vulnerabilities.
