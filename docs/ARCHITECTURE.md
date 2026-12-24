# Tooler Architecture & Updater Guide

This document gives contributors and reviewers a quick mental model of how Tooler is structured across Flutter, Dart services, native Kotlin engines, and the automated release pipeline.

## High-Level Architecture

```mermaid
flowchart TD
    UI["Flutter UI Layer (lib/screens/, lib/widgets_3d/, lib/games/)"]
    Theme["StationeryTheme (lib/theme/)"]
    Services["Dart Services (lib/services/)"]
    Bridge["MethodChannel / EventChannel"]
    Kotlin["Native Kotlin Engines (android/app/src/main/kotlin/com/tooler/tooler/)"]
    Hardware["Android Hardware & OS APIs (IR, NFC, Keystore, Sensors, MediaStore)"]
    GitHub["GitHub main + Releases (.github/workflows/release-apk.yml)"]

    UI --> Theme
    UI --> Services
    Services --> Bridge
    Bridge --> Kotlin
    Kotlin --> Hardware
    Services --> GitHub
```

## Directory Map

| Path | Responsibility | Count |
|:---|:---|:---|
| `lib/screens/` | One screen per tool, onboarding flow, viewers, and widget popups | 41 files |
| `lib/services/` | Platform channel bridges, persistence, sensors, notifications, updater | 25 files |
| `lib/widgets_3d/` | Custom stationery widgets, gauges, SVG icons, hover sheets | 38 files |
| `lib/games/` | Offline arcade & puzzle mini-games embedded in `GamesScreen` | 8 files |
| `lib/models/` | Typed models for Secure Vault, IR remotes, tasks, counters, clones | 7 files |
| `lib/utils/` | Pure-Dart math parser, unit conversion, CIDR, EXIF, text diff | 8 files |
| `android/app/src/main/kotlin/com/tooler/tooler/` | Hardware engines, widgets, downloader, updater, privacy | 42 files |
| `test/` | Flutter unit and widget test suites | 29 suites |

## In-App Self-Updater & Release Flow

`ToolerAppUpdater.kt` and `lib/services/app_update_service.dart` manage self-updates:

1. **Commit-SHA Pinning:** Looks up the latest commit SHA on `main` via the GitHub Commits API so Fastly CDN branch caching does not serve a stale `pubspec.yaml` or `Tooler.apk`.
2. **Cache Invalidation:** Sends `Cache-Control: no-cache` and appends cache-buster query parameters on metadata and tree-size checks. An in-memory source cache expires after 35 seconds.
3. **Version & Release Notes Parsing:** Reads `version: <name>+<code>`, `tooler_published_<code>:`, and `tooler_release_notes_<code>:` directly from `pubspec.yaml`.
4. **Integrity & Signing Verification:** Verifies byte completeness, ZIP magic header, package name (`com.tooler.tooler`), and SHA-256 signing-certificate match against the installed APK before prompting installation.
5. **Fallback Chain:** Checks `main/Tooler.apk` (raw GitHub CDN) first for backward compatibility, with fallback to `releases/latest/download/Tooler.apk`.
6. **Install Path:** Installs via Android `PackageInstaller.Session` with `FileProvider` fallback and supports exporting `Tooler_v*.apk` to **Files / Downloads** via MediaStore.

## CI & GitHub Releases

[`.github/workflows/release-apk.yml`](../.github/workflows/release-apk.yml) runs on every push/PR to `main` (and manual `workflow_dispatch`):

1. **`analyze-and-test`:** Runs `flutter pub get`, `dart analyze lib test`, and `flutter test`.
2. **`build-apk`:** On pushes to `main` or manual dispatch, builds the `android-arm64` release APK, computes `Tooler.apk.sha256`, uploads a 30-day workflow artifact, and publishes a GitHub Release tagged `v<version_name>`.
3. **Optional Release Signing:** If repository secrets (`TOOLER_KEYSTORE_BASE64`, `TOOLER_KEY_PASSWORD`, `TOOLER_STORE_PASSWORD`, `TOOLER_KEY_ALIAS`) are configured, the workflow signs with the release keystore; otherwise it uses the fallback debug signing config matching `android/app/build.gradle.kts`.

## Design Conventions

- **Offline-first & tracker-free:** Never add analytics, ad networks, or forced sign-in flows.
- **Tactile UI:** Keep spring tap feedback, `StationeryTheme` tokens, and `ToolerHoverSheet` consistent across screens.
- **Modular platform channels:** Put Android-specific APIs behind a dedicated `Tooler*.kt` engine and mirror it in `lib/services/`.
- **Conventional Commits:** Prefix commits with `feat`, `fix`, `docs`, `ci`, `refactor`, `test`, or `chore`.
