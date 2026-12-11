<div align="center">

  <img src="assets/images/app_logo.png" alt="Tooler Logo" width="116" />

  # Tooler

  **Privacy-first, ad-free Android multi-utility suite combining 31 everyday tools, live hardware telemetry, wireless device control, and native Kotlin performance.**

  [![Release](https://img.shields.io/badge/Release-v1.0.62-10B981?style=for-the-badge&logo=android&logoColor=white)](Tooler.apk)
  [![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
  [![Dart](https://img.shields.io/badge/Dart-%3E%3D3.0%20%3C4.0-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)
  [![Android](https://img.shields.io/badge/Android-API%2024%E2%80%9334-3DDC84?style=for-the-badge&logo=android&logoColor=white)](android/app/build.gradle.kts)
  [![License: MIT](https://img.shields.io/badge/License-MIT-8B5CF6?style=for-the-badge)](LICENSE)
  [![PRs Welcome](https://img.shields.io/badge/PRs-Welcome-F59E0B?style=for-the-badge)](.github/PULL_REQUEST_TEMPLATE.md)

</div>

---

## Why Tooler?

Most utility apps solve one small task, bury it under banner ads, or request background tracking. **Tooler** brings 31 modular tools together behind a responsive hover-sheet workspace, powered by Flutter for cross-screen polish and native Android Kotlin engines for hardware access, media downloading, sensors, and system diagnostics—with zero ads and local-first storage.

### Highlights

- **31 Built-in Tools in One Workspace:** Hardware remotes, diagnostics, calibrated screen rulers, precision calculators, privacy browsing, alarms, games, and more.
- **Universal Smart Search & Inline Calc:** Instant deep search across all sections plus live inline math calculation answers right below **Search tools** with one-tap handoff into **Calculator**.
- **Native Android Kotlin Hardware Engines:** Direct `MethodChannel` / `EventChannel` bridges for IR blasters, USB OTG IR dongles, Wi-Fi LAN & Bluetooth HID/SPP/BLE device control, NFC tag memory inspection, step counters, power telemetry, and cellular/5G speed testing.
- **Persistent Epoch Clocks & Notifications:** Active timers, stopwatches, alarms, and task reminders remain accurate across process kills using wall-clock timestamps and scheduled local notifications.
- **Tactile UI & Theme Customization:** Obsidian dark and crisp light palettes, Material You dynamic accents, subtle click sound & haptic feedback, UI-themed hardware mouse pointers, hardware keyboard input, and Home Screen app widget popups.
- **Strict Local Privacy:** Calculation history, notes, counters, and preferences stay on-device via `shared_preferences`.

---

## Feature Suite

<details open>
<summary><strong>1. Hardware Control & Wireless Utilities</strong></summary>

- **IR Remote:** Multi-brand appliance control supporting onboard Consumer IR, USB OTG IR adapters, Wi-Fi LAN discovery/dispatch (SSDP/mDNS, Samsung, LG webOS, Roku, Sony Bravia, Tasmota, custom HTTP bridges), Bluetooth (HID, SPP, BLE UART, AVRCP media), and REST API relays.
- **NFC Reader:** Read, write, clone, inspect raw tag memory (HEX), and automate tag tasks.
- **QR Scan & QR Studio:** Camera & API QR scanning, quick browser push, and customizable QR code generation.
- **Device Test:** Interactive hardware checks for speakers, display colors, touch, flashlight, cameras, biometrics, and sensors.

</details>

<details open>
<summary><strong>2. Telemetry, Sensors & Safety</strong></summary>

- **Speed Test:** Live throughput benchmark gauge, Wi-Fi diagnostics, 5G radio / nearest tower info, and Force 5G shortcut.
- **Power:** Hardware-first battery capacity telemetry (`PowerProfile`, kernel `sysfs`, and `ChargeCounter` verification across single-cell, Si/C, and 2S packs), live voltage/current/wattage gauges, VBUS conversion efficiency, temperature, and cycle health.
- **Security:** Device hardware/software audit, cache & tracker inspection, and RAM cleanup controls.
- **Compass & Level:** Magnetic azimuth compass and dual-axis pitch/roll spirit level.
- **Noise Capture:** Real-time dB radial meter, sound safety levels, and audio memo recording.
- **Step Counter:** Hardware sensor-synced pedometer with distance, pace, and walk route map.
- **SOS Emergency:** Hold-to-trigger radial siren gauge, Morse flashlight SOS, local emergency numbers, and Cyber Cell directory.
- **Weather:** Current conditions, 14-day outlook, air quality readout, and lunar trajectory view.

</details>

<details>
<summary><strong>3. Math, Physical Measurement & Reference</strong></summary>

- **Calculator:** Standard, Scientific, and Programmer modes (`BIN`, `OCT`, `DEC`, `HEX`) with bitwise ops and hardware keyboard support.
- **Unit Converters:** Two-way conversion across length, mass, temperature, area, volume, speed, time, data, pressure, energy, power, and more.
- **Currency Converter:** Multi-currency forex calculations with vector currency symbols.
- **Age Calculator:** Exact chronological breakdown, generational status, and milestone/eligibility badges.
- **Number Inspector:** Number-to-words conversion, Roman numerals, binary representation, and mathematical properties.
- **Table & Periodic Reference:** Multiplication tables (`1–1L`), interactive 118-element Periodic Table, Roman numerals, binary, Greek symbols, and science constants.
- **Sizer & Caliper:** Ring, bangle, and watch-strap visual calipers plus a scrollable edge millimeter/inch ruler.

</details>

<details>
<summary><strong>4. Productivity, Media & Built-in Games</strong></summary>

- **Clock & Alarms:** World clock, alarm wheel picker, custom ringtones, and wake-up missions.
- **Stopwatch & Timer:** Split-lap analog/digital stopwatch and multi-preset countdown timer with alarm sound.
- **Tasks & Notes:** Fast daily checklists and persistent scratch notes.
- **Calendar:** Date browser with international observances and reminder support.
- **Tally Counters:** Multi-slot counters with quick step increments.
- **Password Generator:** Cryptographic entropy generation with customizable character rules.
- **Browser:** Privacy-focused WebView browser with ad/tracker blocking and native MediaStore Downloads / APK handling.
- **FM Radio:** Tuner interface with area station presets, recording, and 3D globe explorer.
- **Character Studio:** 2D flat vector character previewer and SVG code viewer.
- **Clone Simulator:** Mock incoming call and notification assignment utility for focus breaks or exit cues.
- **Games:** Built-in offline Ludo, UNO, Snake & Ladder, Tic-Tac-Toe, Tetris, and Snake.

</details>

---

## Quick Start

### Option A: Install Prebuilt Android APK

1. Download [`Tooler.apk`](Tooler.apk) (`v1.0.62`, `arm64-v8a`, `minSdk 24`).
2. Open the APK from your device **Files / Downloads** app and allow **Install unknown apps** if prompted.

### Option B: Run or Build from Source

#### Prerequisites

- **Flutter SDK** (`Dart >=3.0.0 <4.0.0`)
- **Android SDK** (`minSdk 24`, `targetSdk 34`, NDK `28.2.13676358` configured in [`android/app/build.gradle.kts`](android/app/build.gradle.kts))
- **Java 17**

#### Steps

```bash
# 1. Clone the repository (use an ASCII local folder path on Windows for Gradle)
git clone https://github.com/AyushHarinkhede/Tooler.git tooler-app
cd tooler-app

# 2. Fetch Flutter packages
flutter pub get

# 3. Run static analysis & automated tests
dart analyze lib test
flutter test

# 4. Run on a connected Android device / emulator
flutter run

# 5. Build an arm64 release APK (keeps versionCode aligned with pubspec.yaml)
flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons
```

> **Windows Note:** If you clone into a folder containing spaces or emoji characters (such as `Tooler✂️📏📎`), map an ASCII drive letter before invoking Gradle or `flutter build`:
> ```powershell
> subst T: "C:\path\to\Tooler✂️📏📎"
> cd T:\
> flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons
> ```

---

## Usage Examples

- **Instant Search & Calculate:** Type arithmetic or math functions like `12*8` or `sqrt(144)` directly into **Search tools** to view a live answer preview card below the bar and jump straight into **Calculator** with one tap.
- **Quick Hardware Remote Setup:** Open **IR Remote** from the home grid. If your phone lacks an onboard IR blaster, tap **Scan OTG** to attach a USB-C IR dongle, or switch directly to **Wi-Fi** (for smart TVs & LAN bridges) or **Bluetooth** (HID / SPP / BLE / media) from the control mode bar.
- **Measure Rings or Edges Without a Physical Tape:** Open **Sizer & Caliper**, switch between **Ring**, **Bangle**, **Watch Strap**, and **Edge Ruler**, align your object on screen, and read the millimeter/diameter readout directly.
- **Keep Timers Running After App Close:** Start any countdown in **Timer** or alarm in **Clock**—elapsed deadlines are computed against wall-clock epoch time on restart alongside local notifications.
- **Inspect True Battery Hardware & Health:** Open **Power** to view live mA discharge/charge rate, estimated runtime, VBUS cable efficiency, cycle count, and kernel-arbitrated capacity (`mAh`).
- **Customize Themes, Updates & APK Export:** Open **Settings** (gear button on the home screen) to switch Dark/Light mode, accent palettes, Material You colors, sound/haptics, or launch in-app updates and export `Tooler_v*.apk` directly into Android **Files / Downloads** via **Update App**.

---

## Project Structure

```text
lib/
├── main.dart                # Edge-to-edge startup, theme load & /widget_popup/ router
├── data/                    # Static datasets (IR catalogs, elements, currency metadata)
├── models/                  # Strongly typed data models for tools & transports
├── screens/                 # 35+ feature screens & interactive hover views
├── services/                # MethodChannel bridges, storage, audio, adblock, updater
├── theme/                   # StationeryTheme modes & Material You palette helpers
├── utils/                   # Shared pure-Dart helpers (CalculatorMath parser/search)
└── widgets_3d/              # ToolerHoverSheet, SmoothRadialGauge, SVG icons & badges
android/
└── app/src/main/kotlin/com/tooler/tooler/
    ├── MainActivity.kt               # Channel registration & permission dispatch
    ├── ToolerIrEngine.kt             # Consumer IR & USB OTG transmitter
    ├── ToolerWirelessRemoteEngine.kt # Wi-Fi SSDP/mDNS/WebSocket & BT HID/SPP/BLE
    ├── ToolerPowerTelemetryEngine.kt # PowerProfile/sysfs battery & VBUS telemetry
    ├── ToolerBrowserDownloader.kt    # MediaStore Downloads/Gallery/APK saver
    ├── ToolerAppUpdater.kt           # Self-updater, cert verifier & Files APK export
    ├── ToolerMousePointerManager.kt  # Theme-matched hardware mouse pointer engine
    └── ...                           # Security, SOS, Network, NFC, Step engines
test/                                 # Flutter widget & unit tests across tool modules
```

---

## Contributing

Contributions, bug reports, and feature ideas are welcome!

1. **Fork** this repository and create your branch from `main`:
   ```bash
   git checkout -b feat/your-feature-name
   ```
2. Make focused changes with clean formatting and matching tests in [`test/`](test/).
3. Verify locally before pushing:
   ```bash
   dart analyze lib test
   flutter test
   ```
4. Commit using [Conventional Commits](https://www.conventionalcommits.org/) (for example, `feat(timer): add preset labels` or `fix(updater): handle offline retry`).
5. Push your branch and open a Pull Request using the [PR template](.github/PULL_REQUEST_TEMPLATE.md).

Bug reports and feature requests can be filed using the templates under [`.github/ISSUE_TEMPLATE/`](.github/ISSUE_TEMPLATE/).

---

## License

Released under the [MIT License](LICENSE). © 2026 Ayush Harinkhede.
