class LegalDocumentSection {
  final String heading;
  final String body;

  const LegalDocumentSection(this.heading, this.body);
}

class LegalDocument {
  final String title;
  final String lastUpdated;
  final List<LegalDocumentSection> sections;

  const LegalDocument({
    required this.title,
    required this.lastUpdated,
    required this.sections,
  });
}

abstract final class LegalDocuments {
  static const _lastUpdated = '2 January 2027';

  static const privacy = LegalDocument(
    title: 'Privacy Policy',
    lastUpdated: _lastUpdated,
    sections: [
      LegalDocumentSection(
        '1. Zero-Trust Promise & Privacy at a Glance',
        'Tooler is built to earn your trust through strict, verifiable local-first design:\n'
        '• No account, login, email sign-up, or phone number required.\n'
        '• Zero advertising SDKs, zero analytics/telemetry trackers, and zero device fingerprinting.\n'
        '• Zero sale, rental, brokering, or sharing of your personal data with third parties.\n'
        '• No developer-operated cloud servers storing your notes, tasks, vault items, calculations, recordings, or files.\n'
        '• Open-source MIT codebase at github.com/AyushHarinkhede/Tooler so anyone can audit how Tooler works.',
      ),
      LegalDocumentSection(
        '2. Data Stored Strictly on Your Device',
        'Your workspace stays inside Tooler’s private Android app sandbox on your device. This includes Calculator & Programmer history, Finance Kit inputs, Notes, Tasks, Text Diff drafts, Tally Counters, Alarms, Timers, Stopwatch laps, Calendar events & reminders, Step Counter logs/trails, Weather & Currency caches, saved IR remotes, custom QR drafts, Home layout, and theme preferences. Clearing app storage or uninstalling Tooler permanently removes local app data unless you exported a backup beforehand.',
      ),
      LegalDocumentSection(
        '3. App Data Tamper Protection Toggle — What It Protects & How It Works',
        'Available under Settings → Security & Data Shield (enabled ON by default), this native privacy & integrity shield enforces strict protection across Tooler:\n'
        '• Blocks Screenshots & Screen Recording (FLAG_SECURE): Stops OS screenshots, screen recording, casting/screen-sharing (MediaProjection), and pixel-based software-lens/OCR captures (such as Google Lens or Circle to Search) across Tooler’s main app, widget popups, alert screens, overlay setup guide, Clone call/message screens, and the Floating Calculator overlay.\n'
        '• Blocks Recents Thumbnail Leaks (Android 13+): Disables app-switcher preview snapshots (setRecentsScreenshotEnabled(false)) so sensitive screens are never visible in Recents.\n'
        '• Blocks Software-Lens Content Capture & Autofill Scraping: Excludes Tooler’s window hierarchy from OS Content Capture / Live Text (Android 10+) and third-party Autofill harvesting (Android 8+).\n'
        '• HMAC-SHA256 Local Integrity Shield: Seals 10 local data stores using a per-install 256-bit cryptographically random key and constant-time verification to detect unauthorized local data tampering.\n'
        '• Tapjacking Guard (Secure Folder): Drops obscured touch events while Secure Folder is active to prevent malicious overlays from hijacking taps.\n'
        '• Intentional In-App Copy/Paste Still Works: Tooler does NOT break explicit Copy/Paste buttons or editable text fields inside tools. Protected copy helpers also mark clipboard entries sensitive on Android 13+ (EXTRA_IS_SENSITIVE) to hide clipboard preview popups and keyboard suggestions.\n'
        '• If You Turn the Toggle OFF: Screenshots, screen recording, Recents previews, and OS Content Capture become allowed again for general tools, and HMAC-SHA256 tamper verification pauses until turned back ON. Secure Folder independently keeps its own FLAG_SECURE shield active while open if its vault setting remains enabled.\n'
        '• Honest Platform Limit: No Android app can physically block a separate camera photographing the screen or defend against a rooted/modified operating system with privileged OS hooks.',
      ),
      LegalDocumentSection(
        '4. Secure Folder & Encrypted Backups (.tooler)',
        'Secure Folder encrypts photos, videos, audio, documents, secret notes, and APKs using AES-256-GCM inside app-private storage, protecting encryption keys via the Android Hardware Keystore where supported, with Scramble/Ultra-Scramble PIN, OS BiometricPrompt unlock, EXIF metadata stripping, and shake/auto-lock. Encrypted .tooler backup archives are generated strictly offline using your chosen passphrase and background isolate cryptography; they are never uploaded to Tooler servers. Tooler cannot recover or decrypt locked vaults or backups if you lose your PIN, key, or passphrase.',
      ),
      LegalDocumentSection(
        '5. Android Cloud Backup, Transfer & HTTPS-Only Hardening',
        'To prevent silent data leaks off your phone, Tooler strictly sets android:allowBackup="false", android:fullBackupContent="false", and Android 12+ data_extraction_rules.xml exclusions for root, file, sharedpref, database, and external domains across both cloud backup and device-to-device transfer. Network security config enforces HTTPS-only connections (usesCleartextTraffic="false") trusting system certificate authorities.',
      ),
      LegalDocumentSection(
        '6. Optional Permissions — Feature-by-Feature Transparency',
        'Every permission is requested only for the specific tool that needs it and can be denied or revoked anytime in Android Settings → Apps → Tooler → Permissions:\n'
        '• Camera: QR Scan, on-device OCR Scanner, live Color Picker sampling, and Device Test camera check.\n'
        '• Microphone: Noise Capture decibel meter & audio recorder (processed on-device).\n'
        '• Location: Weather, Compass calibration, Speed Test cellular/Wi-Fi details, Step Counter GPS walk trail, and user-triggered SOS .txt export.\n'
        '• Physical Activity / Health Foreground Service: 24/7 anti-shake Step Counter fusion.\n'
        '• Bluetooth, NFC & Infrared: IR Remote control (ConsumerIR / USB OTG / Wi-Fi / BT), NFC tag read/write/clone, and audio routing.\n'
        '• Phone State: Network/5G radio telemetry and diagnostics.\n'
        '• Notifications & Exact Alarms: Alarms, countdown timers, calendar reminders, and active service notifications.\n'
        '• Display Over Other Apps (Optional): Floating PiP Calculator only; enabled manually by you with zero Accessibility automation.\n'
        '• Diagnostics / Maintenance (Optional): Storage cleanup, RAM optimization, app inspection, and in-app APK update installation (REQUEST_INSTALL_PACKAGES).\n'
        'Tooler never collects sensor readings in the background for advertising, profiling, or resale.',
      ),
      LegalDocumentSection(
        '7. On-Device Processing Guarantees',
        'OCR text recognition (Google ML Kit on-device model), live Camera2 color sampling, decibel metering, audio recording, accelerometer + gyroscope step filtering, Calculator & Finance Kit math (GST, EMI, SIP/FD/RD, Discount, Split Bill), CSPRNG password generation, Text Diff/Deduplication, and QR generation execute strictly on your device without sending your content to developer servers.',
      ),
      LegalDocumentSection(
        '8. Internet-Connected Features & Third-Party Services',
        'Tooler makes outbound network requests ONLY when you use online features:\n'
        '• Weather & AQI telemetry, live Currency exchange rates, Speed Test CDN servers, QR API lookups, FM Radio & 3D Globe audio streams, Cloud IRDB / Flipper-IRDB remotes, and GitHub Releases / update.json for the in-app updater.\n'
        '• In-App Browser: Fetches websites you visit and optional AdBlock filter lists (Peter Lowe, AdAway, HaGeZi Light). Proxy mode routes ONLY Browser WebView traffic via Android ProxyController — it is NOT a system-wide encrypted VPN tunnel.\n'
        '• Donations & Links: External links (GitHub, GitHub Sponsors, payment/UPI apps, social/email links) open directly outside Tooler.\n'
        'When connected, those third-party services and your network provider may receive your IP address, standard connection metadata, and the request parameters needed (such as coordinates for weather). Tooler does not control third-party servers or their retention practices; review their policies before use.',
      ),
      LegalDocumentSection(
        '9. Files, Exports, Sharing & Downloads',
        'Tooler writes exported files (such as .tooler backups, 4K QR PNGs, SOS location .txt files, browser downloads, or exported APK updates) only after you explicitly trigger a save/export action, using Android file pickers and MediaStore wherever supported. Tooler never silently uploads your files anywhere. If you choose to share a file with another app, that receiving app governs it under its own privacy policy.',
      ),
      LegalDocumentSection(
        '10. Data We Strictly Do NOT Collect',
        'Tooler does not harvest or transmit your contacts, SMS messages, call history, advertising IDs, browsing history outside your local device session, or raw biometric data. Fingerprint/face unlock is handled exclusively by the Android OS BiometricPrompt — Tooler only receives a yes/no authentication signal.',
      ),
      LegalDocumentSection(
        '11. Your Data Control, Export & Permanent Deletion Rights',
        'You own 100% of your local data. At any time you can:\n'
        '• Delete individual notes, tasks, counters, alarms, history items, or vault files inside Tooler.\n'
        '• Export an encrypted .tooler backup before changing phones or reinstalling.\n'
        '• Wipe all Tooler data via Android Settings → Apps → Tooler → Storage → Clear data, or uninstall the app.\n'
        '• Revoke any optional permission without affecting unrelated offline tools. (Note: files exported outside Tooler’s private sandbox must be deleted separately.)',
      ),
      LegalDocumentSection(
        '12. Children’s Privacy & Safe Usage',
        'Tooler is a general-purpose utility toolkit and does not knowingly collect personal information from children or any user on external servers. Parents or guardians should supervise younger users when accessing the in-app Browser, online radio streams, hardware tools, or external links.',
      ),
      LegalDocumentSection(
        '13. Policy Changes, Integrity & Open-Source Verification',
        'Because privacy and security expectations evolve, Tooler may revise this Privacy Policy with app updates; the date at the top marks the latest version. Official APK releases are published via GitHub Releases with SHA-256 checksums (Tooler.apk.sha256) and consistent release-keystore signing so you can verify authenticity before installing.',
      ),
      LegalDocumentSection(
        '14. Contact & Privacy Inquiries',
        'If you have privacy questions, security vulnerability reports, or data-transparency requests, contact the maintainer Ayush Harinkhede via Settings → Developer & Support → Send Feedback, email ayushharinkhere2005@gmail.com, or open an issue at github.com/AyushHarinkhede/Tooler/issues.',
      ),
    ],
  );

  static const terms = LegalDocument(
    title: 'Terms & Conditions',
    lastUpdated: _lastUpdated,
    sections: [
      LegalDocumentSection(
        '1. Acceptance of Terms & Eligibility',
        'By downloading, installing, accessing, or continuing to use Tooler, you agree to be bound by these Terms & Conditions and the Privacy Policy. If you do not agree with any provision, stop using the app immediately and uninstall it. You must be legally eligible to accept these terms under the laws of your jurisdiction, or use Tooler under the supervision of a parent or legal guardian.',
      ),
      LegalDocumentSection(
        '2. License, Open Source & Official Identity',
        'Tooler is released under the MIT License (© 2026 Ayush Harinkhede). You may inspect, study, build from source, and contribute under the MIT License terms while preserving copyright and license notices. You may NOT impersonate the official Tooler app, redistribute tampered or malware-infected binaries using Tooler’s official branding or name, or misrepresent modified builds as official GitHub Releases.',
      ),
      LegalDocumentSection(
        '3. Strict Acceptable Use & Prohibited Conduct',
        'You agree NOT to use Tooler for any unlawful, abusive, or harmful purpose, including:\n'
        '• Fraud, phishing, harassment, stalking, extortion, threats, impersonation, or deceptive conduct.\n'
        '• Unauthorized control, probing, cloning, or interference with another person’s appliances, networks, Wi-Fi/Bluetooth devices, IR receivers, or NFC tags without explicit permission.\n'
        '• Bypassing security controls, DRM, paywalls, copyright protections, or device/OS restrictions.\n'
        '• Violating applicable privacy, recording-consent, surveillance, cybercrime, or telecommunications laws.',
      ),
      LegalDocumentSection(
        '4. App Data Tamper Protection & User Security Duty',
        'Tooler enables App Data Tamper Protection ON by default (Settings → Security & Data Shield) to enforce FLAG_SECURE (blocking screenshots, screen recording, casting, and software-lens pixel capture), Android 13+ Recents thumbnail hiding, OS Content Capture / Autofill scraping exclusion, HMAC-SHA256 local store integrity verification, and Secure Folder tapjacking protection. Turning this toggle OFF is solely at your own risk and re-enables captures outside Secure Folder. You remain responsible for keeping your device locked, OS patched, and vault PIN/passphrases private.',
      ),
      LegalDocumentSection(
        '5. Encrypted Vault, Backups & Irreversible Data Loss',
        'Because Tooler stores zero user data or recovery keys on remote servers, forgotten Secure Folder PINs, lost Android Keystore keys (e.g. after factory reset), or forgotten .tooler backup passphrases CANNOT be reset or recovered by the developer. You are solely responsible for exporting and safely storing offline backups before clearing app storage, uninstalling, switching devices, or upgrading from older builds signed with a different certificate.',
      ),
      LegalDocumentSection(
        '6. Accuracy, Informational Scope & No Professional Advice',
        'All outputs from Calculator, Finance Kit (GST, EMI, SIP/FD/RD, Discount, Split Bill), Unit & Currency Converters, Sizer & Caliper, Compass & Spirit Level, Age Calculator, Step Counter, Weather/AQI, Periodic Table & Reference Tables, Speed Test, Power telemetry, and Device Test diagnostics are provided strictly for general convenience and reference. Screen calibration, hardware sensors, and third-party feeds can vary or contain errors. Verify critical results independently. Tooler is NOT medical, legal, tax, financial-advisory, engineering, or navigation/aviation-grade software.',
      ),
      LegalDocumentSection(
        '7. Emergency (SOS) & Simulated Features (Clone)',
        '• SOS Tools: Siren alarms, Morse flashlights, emergency directories, and .txt location exports are supplementary aids only. They do NOT guarantee delivery, GPS accuracy, carrier connectivity, or emergency-service dispatch. In any life-threatening emergency, immediately call your official local emergency number directly.\n'
        '• Clone (Fake Call & Message): Simulated call and notification screens are strictly mockups — they never place real phone calls or send real SMS messages. Using Clone to deceive, intimidate, defraud, harass, impersonate authorities, or evade lawful obligations is strictly prohibited.',
      ),
      LegalDocumentSection(
        '8. Hardware, Recording, NFC, IR & Overlay Rules',
        'You must own or hold explicit authorization before transmitting IR/Wi-Fi/Bluetooth signals, reading/writing/cloning NFC cards or tags, scanning third-party documents/QR codes, or recording audio (strictly comply with local recording-consent laws). Permissions such as Display over other apps are controlled exclusively by Android OS and must be enabled manually by you; Tooler does not use Accessibility automation, root exploits, or hidden APIs to override OS security prompts.',
      ),
      LegalDocumentSection(
        '9. Browser, AdBlock, Proxy Relay & Third-Party Services',
        'Tooler Browser routes proxy mode solely through Android WebView ProxyController inside the Browser screen — it is NOT a system-wide encrypted VPN tunnel and does not guarantee anonymity. Third-party websites, AdBlock lists, radio streams, APIs, weather/forex feeds, and external links operate independently outside Tooler’s control. You are solely responsible for content you access or download and must respect applicable copyright and website terms.',
      ),
      LegalDocumentSection(
        '10. Official Updates, Signing Verification & Availability',
        'Official Tooler releases are distributed through GitHub Releases (github.com/AyushHarinkhede/Tooler/releases) with SHA-256 verification and permanent CI release-keystore signing (from v1.0.73+ onward). Tooler is NOT responsible for issues caused by unofficial, pirated, or re-signed APKs. Features may be updated, changed, restricted by Android OS policies, or discontinued at any time to maintain security, compatibility, and quality.',
      ),
      LegalDocumentSection(
        '11. Voluntary Support & Donations',
        'Support links under Donate and GitHub Sponsors are entirely voluntary contributions. Donations do not grant exclusive warranties, SLAs, or guaranteed feature requests. Payments are processed solely by external banking/UPI apps or GitHub under their own terms; Tooler never sees or stores your card numbers, bank account details, or payment PINs.',
      ),
      LegalDocumentSection(
        '12. Disclaimer of Warranties & Limitation of Liability',
        'To the maximum extent permitted by applicable law, Tooler is provided strictly "AS IS" and "AS AVAILABLE", without express or implied warranties of uninterrupted operation, absolute security, accuracy, merchantability, non-infringement, or fitness for a particular purpose. To the fullest extent permitted by law, Ayush Harinkhede and contributors shall not be liable for any direct, indirect, incidental, special, punitive, or consequential loss — including data loss, device incompatibility, unauthorized third-party actions, hardware damage, reliance on calculations/readings, or disabled security toggles. Nothing in these terms limits statutory consumer rights that cannot legally be excluded.',
      ),
      LegalDocumentSection(
        '13. Enforcement, Revisions, Severability & Contact',
        'Your permission to use Tooler under these terms terminates automatically if you breach applicable law or the prohibited-conduct rules above; upon termination you must stop using and uninstall Tooler. These terms may be updated in future releases, and the date above marks the active revision; continued use after an update constitutes acceptance of the revised terms. If any provision is held invalid or unenforceable, the remaining provisions continue in full force. For support, policy notices, or legal inquiries, contact ayushharinkhere2005@gmail.com or open an issue at github.com/AyushHarinkhede/Tooler/issues.',
      ),
    ],
  );
}
