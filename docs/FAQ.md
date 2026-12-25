# Tooler FAQ & Troubleshooting

Quick answers for first-time users, contributors, and code reviewers.

## Users & Installing Updates

### Why does Android say "App not installed" or refuse to update?
Android enforces signing-certificate continuity. If your installed copy was signed with a local debug keystore and the downloaded APK was signed with a different release keystore (or vice versa), Android blocks the in-place upgrade. Back up any needed data, uninstall the older build, and install the new `Tooler.apk` once.

### Why is `pubspec.yaml` newer than `Tooler.apk` on `main`?
`pubspec.yaml` (`v1.0.71+43010`) is published automatically via the [Build & Release APK](../.github/workflows/release-apk.yml) workflow to **[GitHub Releases](https://github.com/AyushHarinkhede/Tooler/releases)** (where `Tooler.apk` and `Tooler.apk.sha256` match the latest build), while the root `Tooler.apk` tracked in Git (`v1.0.69+43008` in commit `a238866`) is only updated when rebuilt and committed locally.

### How does Tooler stay private and ad-free?
All notes, counters, calculation history, tasks, and Secure Folder vault items stay on-device (`shared_preferences` and Android Hardware Keystore AES-256-GCM storage). Tooler includes no advertising or behavioral analytics SDKs. Network calls only happen when you explicitly use online tools (Weather, Currency forex, FM Radio streams, Speed Test, QR API, Cloud IRDB, Browser, or Update App).

### Why is `Tooler.apk` still tracked in Git?
Existing installations of Tooler download updates directly from `raw.githubusercontent.com/AyushHarinkhede/Tooler/main/Tooler.apk` (with a fallback to GitHub Releases). Keeping the root `Tooler.apk` tracked preserves backward compatibility for those users while new releases also publish APKs and SHA-256 checksums to GitHub Releases.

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
```
See **[CONTRIBUTING.md](../CONTRIBUTING.md)** and **[ARCHITECTURE.md](ARCHITECTURE.md)** for full details.
