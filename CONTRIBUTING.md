# Contributing to Tooler

Thanks for helping improve Tooler! This guide explains how to set up the project, make a change and open a pull request.

## Ground rules

- Be respectful and constructive in issues, reviews and discussions.
- Keep each pull request focused on one change.
- Tooler is **offline-first and tracker-free**. Do not add analytics, advertising or tracking SDKs.

## Development setup

1. Install **Flutter 3.x (stable)**, **JDK 17** and the **Android SDK** (API 34+, NDK `28.2.13676358`).
2. Fork and clone the repository:
   ```bash
   git clone https://github.com/<your-username>/Tooler.git
   cd Tooler
   flutter pub get
   ```
3. Run the app on a device or emulator:
   ```bash
   flutter run
   ```

## Making a change

1. Create a branch from `main`:
   ```bash
   git checkout -b feat/short-description   # or fix/..., docs/..., refactor/...
   ```
2. Follow the existing structure:
   - One screen per tool in `lib/screens/`
   - Reusable widgets and painters in `lib/widgets_3d/`
   - Platform channels and business logic in `lib/services/`
   - Kotlin platform code in `android/app/src/main/kotlin/com/tooler/tooler/`
3. Check your work before you commit:
   ```bash
   dart format lib test
   dart analyze lib test
   flutter test
   # And on Android (use an ASCII path / subst T: on Windows if needed):
   ./android/gradlew -p android :app:testDebugUnitTest
   ```
4. Add or update tests in `test/` when you change behaviour.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <short summary>
```

Common types are `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci` and `chore`. Examples:

```
feat(timer): add custom preset durations
fix(calculator): handle division by zero in programmer mode
docs(readme): add usage examples
```

For pair-programming credit, include a `Co-authored-by:` trailer at the end of the commit message:

```text
Co-authored-by: aakanksha-hr <284811274+aakanksha-hr@users.noreply.github.com>
```

## Pull requests

1. Push your branch and open a PR against `main`.
2. Fill in the pull request template: what changed, why, and how you tested it. Add screenshots for UI changes.
3. Make sure `flutter analyze` and `flutter test` pass (CI runs these automatically via [`.github/workflows/release-apk.yml`](.github/workflows/release-apk.yml)).
4. A maintainer will review your PR. Please respond to feedback with follow-up commits.

## Releasing the APK (maintainers)

The in-app updater prefers **GitHub Releases** (`releases/latest` API + `update.json` manifest with live `publishedAt` timestamp) and falls back to `main/Tooler.apk` only when verified newer than the latest release:

1. Bump `version:` in `pubspec.yaml` (both the name and the build number), and add `tooler_published_<code>:` / `tooler_release_notes_<code>:` lines.
2. Push to `main` — the [Build & Release APK](.github/workflows/release-apk.yml) workflow runs analysis, tests, builds the arm64 APK with `Tooler.apk.sha256` and `update.json`, and publishes a GitHub Release automatically.
3. Only sync the root `Tooler.apk` on `main` from the **GitHub Release** artifact (so its signing certificate matches existing installs — never commit an APK signed with a different local keystore!):
   ```bash
   gh release download v1.0.79 --pattern "Tooler.apk*" --dir .
   sha256sum -c Tooler.apk.sha256
   ```
   Commit with a Conventional Commit message, e.g. `chore(release): sync root Tooler.apk with v1.0.79+43018 GitHub Release`.

> **Windows tip:** If your local folder path contains spaces or emoji characters (such as `Tooler✂️📏📎`), map an ASCII drive letter before running `flutter analyze` or `flutter build`:
> ```powershell
> subst T: "C:\path\to\Tooler✂️📏📎"
> cd T:\
> ```

## Documentation & troubleshooting

- **[Architecture & Updater Guide](docs/ARCHITECTURE.md)** — module map, Flutter ↔ Kotlin bridge, updater & CI flow.
- **[FAQ & Troubleshooting](docs/FAQ.md)** — signing certificates, heatmap attribution, and common build questions.

## Reporting bugs and requesting features

Use the [issue templates](https://github.com/AyushHarinkhede/Tooler/issues/new/choose). For bugs, include your device model, Android version, Tooler version and steps to reproduce.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
