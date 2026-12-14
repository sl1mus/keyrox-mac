# Contributing to Keyrox Control for macOS ⌨️

Thank you for your interest in contributing to **keyrox-mac**! We welcome community contributions, hardware test reports, bug fixes, and feature additions.

---

## 🛠️ Development Environment

### Prerequisites
- macOS 12 Monterey or newer
- Xcode Command Line Tools (`xcode-select --install`)
- `clang`, `make`, `codesign`, `hdiutil`

### Building from Source

```bash
# Build CLI utility (Universal Binary: x86_64 + arm64)
make universal

# Build macOS GUI App (.app bundle)
make -C gui universal

# Build release DMG package
make -C gui package
```

---

## 🧪 Testing Other Keyboard Models

While this project was developed and verified on the **Red Square Keyrox TKL** (GK8911M microcontroller, USB VID `0x1A2C`, PID `0x2511`), many related keyboards from Red Square and other OEM brands use similar EVision / Juchen microcontrollers:
- Red Square Keyrox Classic
- Red Square Keyrox 60%
- Red Square Redeemer / Redeemer v2

### How to Collect Diagnostic Info:
1. Connect your keyboard.
2. Run USB device inspection:
   ```bash
   system_profiler SPUSBDataType | grep -A 10 "1a2c"
   ```
3. Test communication with the CLI:
   ```bash
   ./keyrox-ctl status
   ```
4. If your keyboard has a different Product ID (PID) or report layout, open an Issue or submit a Pull Request with your device's descriptors.

---

## 📐 Architecture Guidelines

1. **Lightweight & Native:** 
   - Core protocol code is written in clean **C99** (`keyrox_proto.c`, `keyrox_hid.c`).
   - The GUI uses **native Cocoa / AppKit and WebKit** (~2.8 MB bundle, zero Electron / Node.js runtime).
   - Keep binary dependencies to zero.
2. **Safety First:**
   - Validate report sizes, supported selectors, buffer lengths and the documented wire layout before sending HID reports. Do not send unverified opcodes to physical hardware.
   - Hardware bus resets (`keyrox_reset.m`) should be bounded and targeted; verify device health first for automatic recovery. Keep an alternate input device available.

---

## 📬 Submitting a Pull Request

1. Fork the repository and create your branch from `main`:
   ```bash
   git checkout -b feature/my-cool-feature
   ```
2. Test your changes locally (`make test`, `make universal`, and `node --test tests/test_remap_render.js` with Node.js 20+ for GUI rendering changes).
3. Document the tested hardware PID, macOS version, architecture and any untested paths. Do not include private data or credentials in logs or dumps.
4. Commit with descriptive messages (e.g. `feat: add support for PID 0x2512`).
5. Push to your fork and submit a Pull Request.

---

## 👥 Contributors

* **[sl1mus](https://github.com/sl1mus)** — Project author & maintainer.
* **[Antigravity Agent](https://github.com/apps/antigravity-sl1mus)** (`antigravity-sl1mus[bot]`) — Autonomous AI coding assistant.

