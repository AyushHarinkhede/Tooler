<div align="center">

  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/tooler_logo_dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/tooler_logo_light.svg" />
    <img src="docs/assets/tooler_logo_light.svg" alt="Tooler Logo" width="280" />
  </picture>

  <br />

  **34 everyday tools &amp; 14 arcade/board games in one ad-free, offline-first Android utility suite.**<br />
  Precision calculators, screen calipers &amp; rulers, unit &amp; currency converters, timers, compass, AES-256 Secure Folder, OCR Scanner, Camera2 Color Picker, IR Remote, NFC, QR Studio, hardware diagnostics, weather, 24/7 Step Counter, FM radio, and 8 home screen widgets — crafted with a tactile stationery aesthetic.

  <br />

  [![Download APK](https://img.shields.io/badge/Download-Tooler.apk-10B981?style=for-the-badge&logo=android&logoColor=white)](https://github.com/AyushHarinkhede/Tooler/releases/latest/download/Tooler.apk)
  [![Version](https://img.shields.io/badge/version-v1.0.79-8B5CF6?style=for-the-badge)](pubspec.yaml)
  [![Build & Release](https://github.com/AyushHarinkhede/Tooler/actions/workflows/release-apk.yml/badge.svg)](https://github.com/AyushHarinkhede/Tooler/actions/workflows/release-apk.yml)
  [![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
  [![Kotlin](https://img.shields.io/badge/Kotlin-Native%20Engines-7F52FF?style=for-the-badge&logo=kotlin&logoColor=white)](android/app/src/main/kotlin/com/tooler/tooler)

  [![License: MIT](https://img.shields.io/badge/License-MIT-F59E0B.svg)](LICENSE)
  [![Platform](https://img.shields.io/badge/Android-API%2024%E2%80%9334%20(7.0%2B)-3DDC84?logo=android&logoColor=white)](#quick-start)
  [![Releases](https://img.shields.io/github/v/release/AyushHarinkhede/Tooler?include_prereleases&label=release)](https://github.com/AyushHarinkhede/Tooler/releases)
  [![Stars](https://img.shields.io/github/stars/AyushHarinkhede/Tooler?style=social)](https://github.com/AyushHarinkhede/Tooler/stargazers)
  [![Last commit](https://img.shields.io/github/last-commit/AyushHarinkhede/Tooler)](https://github.com/AyushHarinkhede/Tooler/commits/main)
  [![Issues](https://img.shields.io/github/issues/AyushHarinkhede/Tooler)](https://github.com/AyushHarinkhede/Tooler/issues)
  [![PRs Welcome](https://img.shields.io/badge/PRs-welcome-10B981.svg)](CONTRIBUTING.md)
  [![Sponsor](https://img.shields.io/badge/Sponsor-%40AyushHarinkhede-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/AyushHarinkhede)

  [Download](#quick-start) •
  [Features](#complete-feature-suite-34-tools--14-games) •
  [Usage](#usage-examples) •
  [Architecture](docs/ARCHITECTURE.md) •
  [FAQ](docs/FAQ.md) •
  [Build](#build-from-source) •
  [Privacy](#privacy--permissions) •
  [Contributing](#contributing)

</div>

---

## Why Tooler?

Most phones end up cluttered with a dozen single-purpose utility apps filled with banner ads, trackers, or forced sign-ins. **Tooler** combines **34 modular tools** and **14 offline-ready games** into a single cohesive Flutter + native Kotlin workspace:

- **Zero Ads &amp; Zero Trackers:** Ships without advertising SDKs or behavioral analytics.
- **Local-First &amp; Private:** Notes, counters, calculation history, tasks, and encrypted vault items stay strictly on-device, with local AES-256-GCM `.tooler` encrypted backup &amp; restore and per-install HMAC-SHA256 tamper protection.
- **48 Native Kotlin Hardware Engines:** Power ConsumerIR &amp; USB OTG IR blasters, Wi-Fi/Bluetooth appliance control, NFC memory inspection, on-device OCR, Camera2 color sampling, PowerProfile/sysfs battery telemetry, 5G radio metrics, 24/7 anti-shake Step Counter fusion, guided Android 13+ overlay permission setup, MediaStore Downloads export, Quick Settings tiles, and 8 Android home screen widgets.
- **Resilient Background Engine:** Timers, stopwatches, alarms, reminders, and continuous Step Counter tracking stay synchronized across app kills via wall-clock epochs, foreground health services, and local notifications.
- **Tactile Stationery Experience:** Unified 5-step welcome onboarding, spring tap bounce, subtle click audio &amp; haptics, 260° radial gauges (`SmoothRadialGauge`), UI-matched hardware mouse pointers, and an auto-popup in-app updater backed by GitHub Releases.

---

## <img src="docs/assets/icons/sparkles.svg" width="20" height="20" align="absmiddle" alt="" /> Complete Feature Suite (34 Tools + 14 Games)

| Category | Tools &amp; Capabilities |
|:---|:---|
| **Math, Numbers &amp; Reference** | **Calculator** (Basic, Scientific, Programmer `BIN`/`OCT`/`DEC`/`HEX` + bitwise ops, interactive floating PiP window w/ guided Android 13+ Restricted Settings setup screen in English &amp; Hindi, hold `C` for live digital clock, physical keyboard shortcuts) • **Finance Kit** (offline GST w/ CGST/SGST/IGST, Loan EMI + yearly amortization schedule, SIP/Step-Up SIP/FD/RD w/ donut charts, stacked Discount &amp; Split Bill w/ tip &amp; round-up, `₹`/`$`/`€`/`£` formatting) • **Age Calculator** (exact breakdown, direct age stepper, generation &amp; legal milestones) • **Number** (Indian &amp; International words, Roman w/ vinculum, Binary/Oct/Hex/Base36, prime factors, Hindi Devanagari, Morse, tally marks) • **Table** (Multiplication 1–1,00,000, Interactive 118-element Periodic Table w/ s/p/d/f blocks &amp; Bohr shells, Roman, Binary, Greek, Logic Gates &amp; Science constants) |
| **Measure &amp; Convert** | **Sizer &amp; Caliper** (1:1 Ring Sizer, Bangle Sizer, Watch Strap Caliper, fullscreen scrollable Edge Ruler w/ pin markers, Screen DPI &amp; Aspect Ratio checker) • **Unit Converters** (Length, Mass, Temperature, Area, Volume, Speed, Digital Storage &amp; more) • **Currency Converter** (30+ currencies w/ live forex sync, remembered pair synced to Home &amp; Clock widget, SVG symbols) • **Compass** (magnetic azimuth dial + dual-axis pitch/roll Spirit Level) |
| **Time &amp; Productivity** | **Clock** (World Clock carousel, adaptive horology sweep/quartz hand, Alarms w/ Math/Shake/Memory/Slide wake missions, Sleep Cycle &amp; Power Naps) • **Stopwatch** (millisecond precision &amp; split lap analytics) • **Timer** (presets, custom duration &amp; continuous repeating ring across restarts) • **Calendar** (month swipe, red Sundays, international days, synced reminders) • **Tasks &amp; Notes** (w/ Text Diff &amp; Line Deduplicator) • **Tally Counters** • **Password Generator** (CSPRNG entropy meter) |
| **8 Home Screen Widgets** | **Quick Bar** (4×1) • **Tool Shortcut** (1×1) • **Tally Counter** (2×2) • **Step Counter** (3×2) • **Weather** (3×2) • **Clock** (edge-to-edge resizable Circular Dial w/ Ticks/Dots/123/Roman I–XII, Day/Date windows &amp; Sun/Moon phase, plus Number Clock w/ toggleable Currency Converter bar) • **Tasks &amp; Notes** • **Battery** (2×2, 260° tick-marked dual-arc gauge: Battery % outer arc + UI-themed Temperature inner arc, unshared `BATTERY` header, optional Charging badge) — rendered as sharp high-res lossless PNGs with per-widget App/Device theme toggles and locked ratios or Free Size |
| **Hardware &amp; Connectivity** | **IR Remote** (onboard `ConsumerIrManager`, USB OTG IR dongles, Wi-Fi LAN SSDP/mDNS/HTTP &amp; Bluetooth HID/SPP/BLE control, 55+ brands w/ SVG brand logos, Cloud IRDB &amp; Flipper-IRDB sync, `.ir`/Pronto/Hex importer) • **NFC Reader** (ISO 14443-A/B, NDEF write/clone, raw memory HEX, APDU, automations) • **QR Scan &amp; Studio** (Camera2 + ZXing scanner, API lookup, generator &amp; custom 4K PNG studio) • **Speed Test** (180° gauge, multi-CDN Ping/Jitter/DL/UL, Wi-Fi band/channel, 5G NR SA/NSA telemetry, Force 5G shortcut, Subnet/CIDR &amp; IPv4/IPv6 Calculator) • **Power** (hardware-arbitrated battery capacity across PowerProfile/sysfs/ChargeCounter/2S packs, live wattage/amperes/voltage, VBUS cable segments, thermal ring) • **Device Test** (Speaker/Earpiece, Screen/Dead-pixel/Touch/Refresh Hz, Flash/Camera/Biometrics, DPI/Aspect, Wi-Fi/BT Signal Meter &amp; Full Sensor Audit) |
| **Privacy, Safety &amp; Utility** | **Secure Folder** (Hardware Keystore AES-256-GCM vault for photos, videos, audio, docs, secret notes &amp; APKs; Scramble/Ultra-Scramble PIN + BiometricPrompt; `FLAG_SECURE` shield; Exif stripper; shake/auto-lock) • **Security &amp; Data Shield** (kernel/SELinux/root/permission audit, phantom zero-byte &amp; cache purge, active RAM optimizer, per-install HMAC-SHA256 tamper protection across 10 stores, encrypted `.tooler` backup/restore w/ background isolate crypto, passphrase strength meter &amp; Replace/Merge mode) • **Browser** (AdBlock filter lists, Incognito purge, WebView `ProxyController` relay, DOM/HLS media downloader) • **SOS** (260° hold-to-siren gauge, Morse/torch flash, local emergency &amp; Cyber Cell directory, auto `.txt` location export) • **Clone** (scheduled Fake Call &amp; Fake Message notifications) |
| **Lifestyle, Text &amp; Media** | **OCR Scanner** (on-device ML Kit text extraction w/ per-word chips, entity detection &amp; Formatted/Words/Edit tabs) • **Color Picker** (live Camera2 color sampling + image eyedropper, dominant palette extractor, HEX/RGB/HSL/WCAG contrast) • **Weather** (14-day history &amp; forecast, hover sheet, AQI reactive mascot, 8-phase moon cycle) • **Step Counter** (24/7 background foreground-health tracking, multi-sensor accelerometer + gyroscope anti-shake fusion, autocorrelation periodicity check, 8-step confirmation buffer &amp; GPS trail map) • **Noise Capture** (live dB radial meter, safety zones, waveform recorder, Metronome &amp; Pitch Tuner) • **FM Radio** (retro 2D FM tuner deck, area scan, Bluetooth/wired antenna routing, 3D Global Earth radio &amp; live stream recorder) |
| **Games Arcade (14 Games)** | Turbo Racing, Flappy Bird, Space Shooter, Brick Breaker, Brain Games, 2048, Minesweeper, Connect Four, Tic-Tac-Toe, Retro Snake, Ludo, Snakes &amp; Ladders, UNO Cards, and Tetris |
| **Look, Support &amp; Updates** | **Unified 5-Step Welcome Onboarding** (animated palette slider, Sounds &amp; Alerts toggles, scroll progress ring) • **3 Theme Modes** (`Classic Doodle`, `Blueprint Chalkboard`, `Neon Highlighter`) • **19 Accent Palettes + Material You** • **Home Layout Editor** (drag-and-drop tools, Digital/Analog clock, Weather/Steps/Currency toggles) • **Universal Smart Search** (inline math + unit conversions) • **Hover Sheets** (Restart 260° 5s hold gauge, About Developer, Donate w/ UI-themed QR card &amp; direct GitHub Sponsors app checkout) • **Auto-Popup In-App Updater** (pops up on Home when a newer build is ready, relative publish timestamps, Wi-Fi auto-download toggle &amp; clear signing-key reinstall guidance) |

---

## <img src="docs/assets/icons/overview.svg" width="20" height="20" align="absmiddle" alt="" /> At a Glance

| Property | Value |
|:---|:---|
| **Current version** | `v1.0.79` (`build 43018`) |
| **Architecture** | Flutter UI (`41` screens, `40` 3D/custom widgets) + `27` Dart services + `48` native Kotlin modules |
| **Automated tests** | `32` Flutter test suites + `4` Kotlin JVM unit test suites (`30` tests) |
| **Distribution** | Ready-to-install arm64 APK via GitHub Releases or build from source |
| **Privacy** | No ads, analytics SDKs, forced sign-in, or cloud vault sync |
| **License** | MIT licensed with issue/PR templates and contribution guide |

---

## <img src="docs/assets/icons/download.svg" width="20" height="20" align="absmiddle" alt="" /> Quick Start

### Option 1 — Install the Prebuilt APK (Android 7.0+, arm64)

1. Download **`Tooler.apk`** from **[GitHub Releases](https://github.com/AyushHarinkhede/Tooler/releases)** (recommended, includes `Tooler.apk.sha256` &amp; `update.json`) or directly from [`Tooler.apk`](https://github.com/AyushHarinkhede/Tooler/raw/main/Tooler.apk) on `main`.
2. *(Optional)* Verify the download checksum:
   ```bash
   sha256sum -c Tooler.apk.sha256
   ```
3. Open the downloaded `.apk`, allow **Install unknown apps** for your browser or file manager when prompted, tap **Install**, and launch **Tooler**.

> **Upgrading from older builds (`v1.0.70` / `v1.0.71` / `v1.0.72`):** Releases prior to `v1.0.73+43012` were built before permanent CI release-keystore signing was enforced (fixed in `9e1f6c8`). Android strictly blocks in-place upgrades across different signing certificates, so deleting old `.apk` files will not resolve it. To move from those older builds to `v1.0.73+` / `v1.0.79+`, export an encrypted `.tooler` backup under **Security &amp; Data Shield**, uninstall the old app once, and install the latest `Tooler.apk` from **[GitHub Releases](https://github.com/AyushHarinkhede/Tooler/releases)** (or from `Downloads/`). Every build from `v1.0.73+` onward updates cleanly in-place!

Once installed, Tooler automatically pops up the **Update App** hover sheet on the Home screen whenever a newer release is available, and also lets you check or export updates anytime via **Settings → Update App**.

### Option 2 — Build &amp; Run from Source

```bash
# 1. Clone into an ASCII directory path (recommended on Windows for Gradle/Dart LSP)
git clone https://github.com/AyushHarinkhede/Tooler.git tooler-app
cd tooler-app

# 2. Install Flutter packages
flutter pub get

# 3. Verify static analysis & automated tests
dart analyze lib test
flutter test

# 4. Run on a connected Android device or emulator
flutter run
```

---

## <img src="docs/assets/icons/book.svg" width="20" height="20" align="absmiddle" alt="" /> Usage Examples

| I want to... | Do this |
|:---|:---|
| Calculate something instantly | Type an expression like `12*8+4` or `sqrt(144)` in the **home search bar** to see a live inline answer and open **Calculator** with one tap. |
| Float a calculator over other apps | Open **Calculator**, tap the floating window icon, and follow the simplified 3-step setup guide (`Open` → `App Info` → `Enable`) if Android 15+ restricts sideloaded overlay access. |
| Track real walking steps 24/7 | Open **Step Counter** once and grant Physical Activity permission — the native foreground health engine filters pocket/desk shakes using accelerometer + gyroscope fusion and tracks steps even when the app is closed. |
| Hide private media or back up data | Open **Secure Folder** for the AES-256 vault, or **Security &amp; Data Shield → Data Protection &amp; Backup** to create an encrypted `.tooler` archive. |
| Control a TV, AC, or fan | Open **IR Remote** → use onboard ConsumerIR, plug in a USB OTG IR dongle, or switch to **Wi-Fi** / **Bluetooth** control. |
| Add a dual-arc Battery or Clock widget | Open **Widget Studio** → customize per-widget App/Device theme, Dial style, or Currency Converter toggle → tap **Add** to place on your Android home screen. |

---

## <img src="docs/assets/icons/wrench.svg" width="20" height="20" align="absmiddle" alt="" /> Build from Source

### Prerequisites

| Tool | Version |
|:---|:---|
| Flutter SDK | `3.x` stable (`Dart >=3.0.0 <4.0.0`) |
| Android SDK | Compile SDK 34+ (`targetSdk 34`, `minSdk 24`), NDK `28.2.13676358` |
| Java | JDK 17 |

### Release APK Command

```bash
# Build arm64-only release APK (stays well under GitHub's 100 MB file limit)
flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons
cp build/app/outputs/flutter-apk/app-release.apk Tooler.apk
```

> **Windows Note:** If your workspace path contains spaces or emoji characters (such as `Tooler✂️📏📎`), map an ASCII drive letter before running `flutter analyze` or `flutter build`:
> ```powershell
> subst T: "C:\path\to\Tooler✂️📏📎"
> cd T:\
> flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons
> ```

### Repository Structure

```text
lib/
├── main.dart                # Edge-to-edge startup, onboarding gate & /widget_popup/ router
├── data/                    # 6 static datasets (periodic table, IR catalog, legal docs, reference tables)
├── games/                   # 8 arcade & puzzle mini-game modules embedded in GamesScreen
├── models/                  # 7 data models for Secure Vault, IR/wireless transports & tools
├── screens/                 # 41 tool, viewer, onboarding & widget popup screens
├── services/                # 27 platform channel bridges, storage, sensors, notifications, updater
├── theme/                   # 2 theme modules (3 modes, 19 accents, Material You)
├── utils/                   # 9 pure-Dart math, finance, layout & keyboard helpers
└── widgets_3d/              # 40 custom widgets: ToolerHoverSheet, SmoothRadialGauge, QR, vault art & SVGs
android/
└── app/src/main/kotlin/com/tooler/tooler/   # 48 native Kotlin modules
    ├── MainActivity.kt               # Channel wiring, sponsor app routing, overlay guide & permissions
    ├── OverlayPermissionGuideActivity.kt # Native guided Display over other apps setup (EN & HI XML)
    ├── ToolerAppUpdater.kt           # GitHub self-updater, stale-APK guard, cert check & MediaStore export
    ├── ToolerStepFilterEngine.kt     # Multi-sensor accelerometer + gyroscope anti-shake step fusion
    ├── ToolerStepService.kt          # 24/7 foreground health step tracker & power-adaptive sensor loop
    ├── ToolerSecureVaultEngine.kt    # Hardware Keystore AES-256-GCM vault & biometrics
    ├── ToolerPowerTelemetryEngine.kt # PowerProfile/sysfs/ChargeCounter battery arbitration
    ├── ToolerWidgetRenderer.kt       # High-res PNG renderer for all 8 Android home screen widgets
    └── ...                           # IR, Wireless, Security, SOS, Network, NFC & Widget providers
docs/
├── ARCHITECTURE.md
├── FAQ.md
└── assets/                  # Transparent vector Tooler logos & README icons (excluded from APK bundle)
test/                        # 32 Flutter test suites (+ 4 Kotlin JVM unit test suites in android/)
```

---

## <img src="docs/assets/icons/shield.svg" width="20" height="20" align="absmiddle" alt="" /> Privacy &amp; Permissions

Tooler stores user data locally (`shared_preferences` and app-private encrypted storage for Secure Folder) and contains no advertising or telemetry SDKs. Network-connected tools only make outbound requests when used:

| Permission | Used by |
|:---|:---|
| `POST_NOTIFICATIONS` | Timers, alarms, calendar reminders, and 24/7 Step Counter / service alerts |
| `RECORD_AUDIO` | Noise Capture decibel meter &amp; audio recorder (processed on-device) |
| `CAMERA` | QR Scan, OCR Scanner, Color Picker live sampling, and Device Test camera check |
| `ACCESS_FINE/COARSE_LOCATION` | Compass calibration, Weather, Speed Test cellular/Wi-Fi info, Step route map, SOS location `.txt` |
| `ACTIVITY_RECOGNITION` / `FOREGROUND_SERVICE_HEALTH` | Continuous 24/7 hardware Step Counter &amp; anti-shake motion tracking |
| `NFC` / `TRANSMIT_IR` | NFC Reader/Writer and IR Remote |
| `INTERNET` | Weather, Currency forex rates, FM Radio streams, Speed Test, QR API, Cloud IRDB, Browser, and In-App Updater |
| `REQUEST_INSTALL_PACKAGES` | Installing downloaded updates via **Update App** |

> **Transparency note:** Some diagnostic, vault-backup, and cleanup features declare elevated Android permissions (`QUERY_ALL_PACKAGES`, `MANAGE_EXTERNAL_STORAGE`, `PACKAGE_USAGE_STATS`, `SYSTEM_ALERT_WINDOW`, `KILL_BACKGROUND_PROCESSES`) in [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml). In **Browser**, proxy mode routes WebView traffic via Android `ProxyController` rather than a system-wide VPN tunnel.

---

## <img src="docs/assets/icons/git-pr.svg" width="20" height="20" align="absmiddle" alt="" /> Contributing

Contributions of any size are welcome — from bug fixes and tests to new tools and UI polish.

1. **Fork** the repository and create a branch from `main`:
   ```bash
   git checkout -b feat/my-new-tool
   ```
2. Run static checks and tests before pushing:
   ```bash
   dart format lib test
   dart analyze lib test
   flutter test
   ```
3. Commit using [Conventional Commits](https://www.conventionalcommits.org/) (e.g., `feat(timer): add lap export`).
4. **Open a Pull Request** using the [PR template](.github/PULL_REQUEST_TEMPLATE.md).

Explore **[CONTRIBUTING.md](CONTRIBUTING.md)**, **[Architecture](docs/ARCHITECTURE.md)**, and **[FAQ](docs/FAQ.md)** for deep dives, or [open an issue](https://github.com/AyushHarinkhede/Tooler/issues/new/choose) using our bug/feature templates.

---

## <img src="docs/assets/icons/users.svg" width="20" height="20" align="absmiddle" alt="" /> Author &amp; Credits

- **Primary Author &amp; Maintainer:** **Ayush Harinkhede** ([@AyushHarinkhede](https://github.com/AyushHarinkhede))
- **Co-Author / Collaborator:** [@aakanksha-hr](https://github.com/aakanksha-hr) (attributed via `Co-authored-by: aakanksha-hr <284811274+aakanksha-hr@users.noreply.github.com>`)
- **Support &amp; Sponsorship:** [Sponsor on GitHub](https://github.com/sponsors/AyushHarinkhede/sponsorships?preview=false&frequency=one-time&amount=1) or donate directly inside **Settings → Donate**.
- **In-App Feedback:** Available under **Settings → Developer &amp; Support → Send Feedback**.

---

## <img src="docs/assets/icons/scale.svg" width="20" height="20" align="absmiddle" alt="" /> License

Released under the [MIT License](LICENSE). &copy; 2026 [Ayush Harinkhede](https://github.com/AyushHarinkhede).
