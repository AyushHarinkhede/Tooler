# Tooler FAQ & Troubleshooting

Quick answers for first-time users, contributors, and code reviewers.

## Users & Installing Updates

### Why does Android say "App not installed" or refuse to update?
Android enforces signing-certificate continuity. If your installed copy was signed with a local debug keystore and the downloaded APK was signed with a different release keystore (or vice versa), Android blocks the in-place upgrade. Back up any needed data, uninstall the older build, and install the new `Tooler.apk` once.

### Why is `pubspec.yaml` newer than `Tooler.apk` on `main`?
`pubspec.yaml` is bumped before CI builds the signed arm64 release APK via [`.github/workflows/release-apk.yml`](../.github/workflows/release-apk.yml). For example, `v1.0.79+43018` merges to `main` first, CI builds and signs `Tooler.apk` with the GitHub Release keystore, and only then is root `Tooler.apk` synced from the published GitHub Release. In `v1.0.79+43018`, `ToolerAppUpdater.kt` checks the GitHub Release manifest first and enforces `isDownloadedBuildStaleForTarget(...)` so a stale `Tooler.apk` (`43017`) is rejected instead of repeatedly reinstalling under a newer version label (`43018`).

### Why shouldn't I replace root `Tooler.apk` with a locally signed release build?
GitHub Actions signs published releases with the permanent CI release keystore stored in repository secrets (`CN=Tooler, O=AyushHarinkhede, C=IN`). A different local keystore will have a different SHA-256 fingerprint, causing Android to block in-place upgrades (`signature_mismatch`). Always sync root `Tooler.apk` from the verified **GitHub Release** artifact.

### How does the Android 13+ "Allow restricted settings" guide work?
Sideloaded APKs on Android 13+ often have **Display over other apps** disabled until the user unlocks **Restricted settings** manually in App info. Open **Settings → Floating Window → Setup floating window** to follow the step-by-step guide (English & Hindi). Tooler never uses AccessibilityService automation, root, reflection, or hidden APIs — it only opens standard Android Settings screens when you tap a button. To bundle phone screenshots, drop ~1080px-wide WebP/PNG images named `guide_1_app_info`, `guide_2_restricted_menu`, and `guide_3_overlay_toggle` into `android/app/src/main/res/drawable-nodpi/`.

### How does Tooler stay private and ad-free?
All notes, counters, calculation history, tasks, and Secure Folder vault items stay on-device (`shared_preferences` and Android Hardware Keystore AES-256-GCM storage). Tooler includes no advertising or behavioral analytics SDKs. Network calls only happen when you explicitly use online tools (Weather, Currency forex, FM Radio streams, Speed Test, QR API, Cloud IRDB, Browser, or Update App).

### Why is `Tooler.apk` still tracked in Git?
Older installations of Tooler download updates directly from `raw.githubusercontent.com/AyushHarinkhede/Tooler/main/Tooler.apk`. All other `*.apk` artifacts are ignored in `.gitignore` (`!Tooler.apk` keeps only the single release fallback tracked) to prevent bloating Git history while keeping older installs working. **GitHub Releases** remains the primary download channel with `Tooler.apk.sha256` and `update.json`.

## Contributors & Reviewers

### Why aren't my commits showing on my GitHub contribution heatmap?
GitHub only attributes commits to your heatmap when:
1. The commit email matches a verified email (or GitHub noreply address) on your GitHub account.
2. The commit is on the repository's default branch (`main`).

Verify your local repo config:
```bash
git config user.name
git config user.email
```
For pair-programming attribution, add a `Co-authored-by:` trailer:
```text
Co-authored-by: <login> <<login>@users.noreply.github.com>
```

### Why does Windows fail on `flutter analyze` or Gradle builds?
If your checkout path contains spaces or emoji characters (e.g., `Tooler✂️📏📎`), map an ASCII drive letter first:
```powershell
subst T: "C:\path\to\Tooler✂️📏📎"
cd T:\
flutter pub get
flutter test
```

### What checks should pass before opening a PR?
```bash
dart format lib test
dart analyze lib test
flutter test
./android/gradlew -p android :app:testDebugUnitTest
```
See **[CONTRIBUTING.md](../CONTRIBUTING.md)** and **[ARCHITECTURE.md](ARCHITECTURE.md)** for full details.
