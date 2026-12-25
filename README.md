<div align="center">

  <img src="assets/images/app_logo.png" alt="Tooler Logo" width="120" style="border-radius: 24px;" />

  # Tooler ✂️📏📎

  **34 everyday tools & 14 arcade/board games in one ad-free, offline-first Android utility suite.**
  Precision calculators, screen calipers & rulers, unit & currency converters, timers, compass, AES-256 Secure Folder, OCR Scanner, Color Picker, IR Remote, NFC, QR Studio, hardware diagnostics, weather, FM radio, and more — crafted with a tactile stationery aesthetic.

  [![Download APK](https://img.shields.io/badge/Download-Tooler.apk-10B981?style=for-the-badge&logo=android&logoColor=white)](https://github.com/AyushHarinkhede/Tooler/releases/latest/download/Tooler.apk)
  [![Version](https://img.shields.io/badge/version-v1.0.71-8B5CF6?style=for-the-badge)](pubspec.yaml)
  [![Build & Release](https://github.com/AyushHarinkhede/Tooler/actions/workflows/release-apk.yml/badge.svg)](https://github.com/AyushHarinkhede/Tooler/actions/workflows/release-apk.yml)
  [![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
  [![Dart](https://img.shields.io/badge/Dart-%3E%3D3.0%20%3C4.0-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)

  [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
  [![Platform](https://img.shields.io/badge/Android-API%2024%E2%80%9334%20(7.0%2B)-3DDC84?logo=android&logoColor=white)](#-quick-start)
  [![Releases](https://img.shields.io/github/v/release/AyushHarinkhede/Tooler?include_prereleases&label=release)](https://github.com/AyushHarinkhede/Tooler/releases)
  [![Stars](https://img.shields.io/github/stars/AyushHarinkhede/Tooler?style=social)](https://github.com/AyushHarinkhede/Tooler/stargazers)
  [![Last commit](https://img.shields.io/github/last-commit/AyushHarinkhede/Tooler)](https://github.com/AyushHarinkhede/Tooler/commits/main)
  [![Issues](https://img.shields.io/github/issues/AyushHarinkhede/Tooler)](https://github.com/AyushHarinkhede/Tooler/issues)
  [![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)
  [![Maintainer](https://img.shields.io/badge/Maintainer-%40AyushHarinkhede-F59E0B)](https://github.com/AyushHarinkhede)

  [Download](#-quick-start) •
  [Features](#-complete-feature-suite-34-tools--14-games) •
  [Usage](#-usage-examples) •
  [Architecture](docs/ARCHITECTURE.md) •
  [FAQ](docs/FAQ.md) •
  [Build from source](#-build-from-source) •
  [Privacy](#-privacy--permissions) •
  [Contributing](#-contributing)

</div>

---

## Why Tooler?

Most phones end up cluttered with a dozen single-purpose utility apps filled with banner ads, trackers, or forced sign-ins. **Tooler** combines **34 modular tools** and **14 offline-ready games** into a single cohesive Flutter + native Kotlin workspace:

- **Zero Ads & Zero Trackers:** Ships without advertising SDKs or behavioral analytics.
- **Local-First & Private:** Notes, counters, calculation history, tasks, and encrypted vault items stay strictly on-device, with local AES-256-GCM `.tooler` encrypted backup & restore.
- **Native Kotlin Hardware Engines:** 42 Kotlin platform modules power ConsumerIR & USB OTG IR blasters, Wi-Fi/Bluetooth appliance control, NFC memory inspection, on-device OCR, PowerProfile/sysfs battery telemetry, 5G radio metrics, hardware pedometer, MediaStore Downloads export, Quick Settings tiles, and Android home-screen widgets.
- **Resilient Background Engine:** Timers, stopwatches, alarms, and reminders stay synchronized across app kills via wall-clock epochs and local notifications.
- **Tactile Stationery Experience:** 5-step welcome onboarding, spring tap bounce, subtle click audio & haptics, UI-matched hardware mouse pointers, and in-app self-updates via GitHub Releases and [`Tooler.apk`](Tooler.apk).

---

## ✨ Complete Feature Suite (34 Tools + 14 Games)

| Category | Tools & Capabilities |
|:---|:---|
| **Math, Numbers & Reference** | **Calculator** (Basic, Scientific, Programmer `BIN`/`OCT`/`DEC`/`HEX` + bitwise ops, hold `C` for live digital clock, physical keyboard shortcuts, easter eggs) • **Age Calculator** (exact breakdown, direct age stepper, generation & legal eligibility milestones) • **Number** (Indian & International words, Roman w/ vinculum, Binary/Oct/Hex/Base36, prime factors, Hindi Devanagari, Morse, tally marks) • **Table** (Multiplication 1–1,00,000, Interactive 118-element Periodic Table w/ s/p/d/f blocks & Bohr shells, Roman, Binary, Greek, Logic Gates & Science constants) |
| **Measure & Convert** | **Sizer & Caliper** (1:1 Ring Sizer, Bangle Sizer, Watch Strap Caliper, fullscreen scrollable Edge Ruler w/ pin markers, Screen DPI & Aspect Ratio checker) • **Unit Converters** (Length, Mass, Temperature, Area, Volume, Speed, Digital Storage & more) • **Currency Converter** (30+ currencies with live forex sync & SVG symbols) • **Compass** (magnetic azimuth dial + dual-axis pitch/roll Spirit Level) |
| **Time & Productivity** | **Clock** (World Clock carousel, Adaptive horology sweep/quartz hand, Alarms w/ Math/Shake/Memory/Slide wake missions, Sleep Cycle & Power Naps) • **Stopwatch** (millisecond precision & split lap analytics) • **Timer** (presets, custom duration & continuous repeating ring across restarts) • **Calendar** (month swipe, red Sundays, international days, synced reminders) • **Tasks & Notes** (with Text Diff & Line Deduplicator) • **Tally Counters** • **Password Generator** (CSPRNG entropy meter) • **Character Studio** (2D stationery vector mascots + copyable SVG) • **7 Home Screen Widgets** (4×1 Quick Bar, 1×1 Shortcut, 2×2 Counter, 3×2 Step Counter, 3×2 Weather, Clock, Tasks & Notes + transparent hover popup overlay & placement status) |
| **Hardware & Connectivity** | **IR Remote** (onboard `ConsumerIrManager`, USB OTG IR dongles, Wi-Fi LAN SSDP/mDNS/HTTP & Bluetooth HID/SPP/BLE control, 55+ brands w/ custom SVG brand logos, Cloud IRDB & Flipper-IRDB sync, `.ir`/Pronto/Hex importer) • **NFC Reader** (ISO 14443-A/B, NDEF write/clone, raw memory HEX, APDU, task automations) • **QR Scan & Studio** (Camera2 + ZXing scanner, API lookup, browser push, generator & free custom style/logo 4K PNG studio) • **Speed Test** (180° gauge, multi-CDN Ping/Jitter/DL/UL, Wi-Fi band/channel, 5G NR SA/NSA telemetry, nearest tower distance estimate, Force 5G shortcut, Subnet/CIDR & IPv4/IPv6 Calculator) • **Power** (hardware-arbitrated battery capacity across PowerProfile/sysfs/ChargeCounter/2S packs, live wattage/amperes/voltage, VBUS cable segments, thermal ring) • **Device Test** (Speaker/Earpiece, Screen/Dead-pixel/Touch/Refresh Hz, Flash/Camera/Biometrics, DPI/Aspect & Wi-Fi/BT Signal Meter, Full Sensor Audit) |
| **Privacy, Safety & Utility** | **Secure Folder** (Hardware Keystore AES-256-GCM vault for photos, videos, audio, docs, secret notes & APKs; Scramble/Ultra-Scramble PIN + BiometricPrompt; `FLAG_SECURE` screenshot shield; Exif/Metadata viewer & stripper; shake/auto-lock) • **Security** (kernel/SELinux/root/permission audit, phantom zero-byte & cache purge, active RAM optimizer) • **Browser** (AdBlock filter lists, Incognito cookie/storage purge, WebView `ProxyController` proxy relay, DOM/HLS media downloader) • **SOS** (hold-to-siren gauge, Morse/torch flash, local emergency & Cyber Cell directory, auto location `.txt` export to `Downloads/Tooler_SOS`) • **Clone** (scheduled Fake Call w/ Google/Apple/Samsung/Tooler call UIs & Fake Message direct notifications) |
| **Lifestyle, Text & Media** | **OCR Scanner** (on-device ML Kit text extraction from camera/gallery with copy & save to Tasks & Notes) • **Color Picker** (image eyedropper, dominant palette extractor, HEX/RGB/HSL/WCAG contrast, harmonies & Character Studio link) • **Weather** (14-day history & forecast, AQI reactive mascot, 8-phase moon cycle) • **Step Counter** (hardware pedometer + walk route GPS trail map) • **Noise Capture** (live dB radial meter, safety zones, waveform audio recorder, Metronome & Pitch Tuner) • **FM Radio** (retro 2D FM tuner deck, area scan, Bluetooth/wired antenna routing, 3D Global Earth radio & live stream recorder) |
| **Games Arcade (14 Games)** | Turbo Racing, Flappy Bird, Space Shooter, Brick Breaker, Brain Games, 2048, Minesweeper, Connect Four, Tic-Tac-Toe, Retro Snake, Ludo, Snakes & Ladders, UNO Cards, and Tetris |
| **Look, Search & Updates** | **5-Step Welcome Onboarding** (sticky consent bar + review tracking) • **3 Theme Modes** (`Classic Doodle`, `Blueprint Chalkboard`, `Neon Highlighter`) • **19 Accent Palettes + Material You** • **Customizable Home Layout** (`Pinned & Recent` strip + Tool Packs filter chips + hide/reorder) • **Universal Smart Search** (inline math + unit conversions) • **Encrypted Backup (`.tooler`)** (offline AES-256-GCM + PBKDF2-HMAC-SHA256) • **Quick Settings Tiles & App Shortcuts** • **Built-in GitHub Self-Updater** (`Settings → Update App` w/ What's New notice & Wi-Fi auto-download toggle) |

---

## 📌 At a Glance

| | |
|:---|:---|
| **Best for** | Android users who want multiple offline utilities in one app |
| **Architecture** | Flutter UI + Dart services + native Kotlin platform engines |
| **Distribution** | Ready-to-install arm64 APK or build from source |
| **Privacy** | No ads, analytics SDKs, forced sign-in, or cloud vault sync |
| **Community** | MIT licensed, issue templates, PR template, and contribution guide |

---

## 🚀 Quick Start

### Option 1 — Install the Prebuilt APK (Android 7.0+, arm64)

1. Download **`Tooler.apk`** from **[GitHub Releases](https://github.com/AyushHarinkhede/Tooler/releases)** (recommended, includes `Tooler.apk.sha256`) or directly from [`Tooler.apk`](https://github.com/AyushHarinkhede/Tooler/raw/main/Tooler.apk) on `main`.
2. *(Optional)* Verify the download checksum:
   ```bash
   sha256sum -c Tooler.apk.sha256
   ```
3. Open the downloaded `.apk`, allow **Install unknown apps** for your browser or file manager when prompted, tap **Install**, and launch **Tooler**.

> **Note on signing certificates & version sync:** If you previously installed an APK built with a different signing certificate (e.g. a local debug build vs. a CI-signed release APK), Android requires uninstalling the existing app before installing the new package. **[GitHub Releases](https://github.com/AyushHarinkhede/Tooler/releases)** serves the latest CI-built `v1.0.71+43010` arm64 APK (`30.5 MB` + SHA-256), while the root `Tooler.apk` tracked in Git (`v1.0.69+43008`) is updated only when rebuilt and committed locally.

Once installed, future updates can be pulled and exported to Android **Files / Downloads** right inside **Settings → Update App**. The in-app updater pins lookups to the latest commit SHA on `main`, sends `Cache-Control: no-cache`, and validates ZIP magic, package name, and signing certificate before installing.

### Option 2 — Build & Run from Source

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

## 📖 Usage Examples

| I want to... | Do this |
|:---|:---|
| Calculate something instantly | Type an expression like `12*8+4` or `sqrt(144)` in the **home search bar** to see a live inline answer and open **Calculator** with one tap. |
| Convert number bases | Open **Calculator → Programmer** and switch across **BIN**, **OCT**, **DEC**, and **HEX** with bitwise operations (`AND`, `OR`, `XOR`, `NOT`, `LSH`, `RSH`). |
| Size a ring, bangle, or edge | Open **Sizer & Caliper**, select **Ring**, **Bangle**, **Watch Strap**, or **Edge Ruler**, and align directly on screen. |
| Hide private media or APKs | Open **Secure Folder** → configure PIN/fingerprint → import files into the hardware-keystore-backed AES-256 vault. |
| Control a TV, AC, or fan | Open **IR Remote** → use onboard ConsumerIR, plug in a USB OTG IR dongle, or switch to **Wi-Fi** / **Bluetooth** control. |
| Check real battery capacity | Open **Power** to inspect live wattage, current, VBUS cable segments, thermal ring, and kernel-arbitrated battery design capacity. |
| Update or save APK to Files | Open **Settings → Update App** to pull the latest [`Tooler.apk`](Tooler.apk) or tap the **Export** button to mirror `Tooler_v*.apk` directly into Android **Files / Downloads** via MediaStore. |

---

## 🛠️ Build from Source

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
├── data/                    # Static datasets (periodic table, IR catalog, legal docs, reference tables)
├── games/                   # Arcade & puzzle mini-games embedded in GamesScreen
├── models/                  # Data models for Secure Vault, IR/wireless transports & tools
├── screens/                 # 41 tool, viewer, onboarding & widget popup screens
├── services/                # 25 platform channel bridges, storage, sensors, notifications, updater
├── theme/                   # StationeryTheme modes (3 modes, 19 accents, Material You)
├── utils/                   # Pure-Dart math parser & keyboard helpers
└── widgets_3d/              # 38 custom widgets: ToolerHoverSheet, SmoothRadialGauge, vault art & SVGs
android/
└── app/src/main/kotlin/com/tooler/tooler/   # 42 native Kotlin modules
    ├── MainActivity.kt               # Channel wiring & Android permission dispatch
    ├── ToolerAppUpdater.kt           # GitHub self-updater, cert check & Downloads MediaStore export
    ├── ToolerSecureVaultEngine.kt    # Hardware Keystore AES-256-GCM vault & biometrics
    ├── ToolerPowerTelemetryEngine.kt # PowerProfile/sysfs/ChargeCounter battery arbitration
    ├── ToolerIrEngine.kt             # ConsumerIR & USB OTG IR transmitter
    ├── ToolerWirelessRemoteEngine.kt # Wi-Fi SSDP/mDNS/WebSocket & Bluetooth HID/SPP/BLE
    ├── ToolerBrowserDownloader.kt    # MediaStore Downloads/Gallery/APK saver
    ├── ToolerBrowserPrivacyEngine.kt # WebView ProxyController relay & Incognito purge
    └── ...                           # Security, SOS, Network, NFC, Step, Widget providers
test/                                 # 29 Flutter test suites (+ Kotlin JVM tests in android/)
```

---

## 🔒 Privacy & Permissions

Tooler stores user data locally (`shared_preferences` and app-private encrypted storage for Secure Folder) and contains no advertising or telemetry SDKs. Network-connected tools only make outbound requests when used:

| Permission | Used by |
|:---|:---|
| `POST_NOTIFICATIONS` | Timers, alarms, calendar reminders, and foreground service alerts |
| `RECORD_AUDIO` | Noise Capture decibel meter & audio recorder (processed on-device) |
| `CAMERA` | QR Scan and Device Test camera check |
| `ACCESS_FINE/COARSE_LOCATION` | Compass calibration, Weather, Speed Test cellular/Wi-Fi info, Step route map, SOS location `.txt` |
| `ACTIVITY_RECOGNITION` | Hardware Step Counter pedometer |
| `NFC` / `TRANSMIT_IR` | NFC Reader/Writer and IR Remote |
| `INTERNET` | Weather, Currency forex rates, FM Radio streams, Speed Test, QR API, Cloud IRDB, Browser, and In-App Updater |
| `REQUEST_INSTALL_PACKAGES` | Installing downloaded updates via **Update App** |

> **Transparency note:** Some diagnostic, vault-backup, and cleanup features declare elevated Android permissions (`QUERY_ALL_PACKAGES`, `MANAGE_EXTERNAL_STORAGE`, `PACKAGE_USAGE_STATS`, `SYSTEM_ALERT_WINDOW`, `KILL_BACKGROUND_PROCESSES`) in [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml). In **Browser**, the proxy mode routes WebView traffic via Android `ProxyController` through public proxy nodes rather than a system-wide VPN tunnel.

---

## 🤝 Contributing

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

## 👨‍💻 Author & Credits

- **Primary Author & Maintainer:** **Aayush Harinkhede** ([@AyushHarinkhede](https://github.com/AyushHarinkhede))
- **Co-Author / Collaborator:** [@aakanksha-hr](https://github.com/aakanksha-hr) (attributed via `Co-authored-by: aakanksha-hr <aakanksha-hr@users.noreply.github.com>`)
- **In-App Feedback:** Available under **Settings → Developer & Support → Send Feedback**.
- **Support the Project:** If Tooler saves you from installing ten separate apps, consider starring the repository!

---

## 📄 License

Released under the [MIT License](LICENSE). © 2026 [Ayush Harinkhede](https://github.com/AyushHarinkhede).
