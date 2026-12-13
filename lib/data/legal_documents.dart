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
  static const _lastUpdated = '13 December 2026';

  static const privacy = LegalDocument(
    title: 'Privacy Policy',
    lastUpdated: _lastUpdated,
    sections: [
      LegalDocumentSection(
        '1. Privacy at a glance',
        'Tooler does not require an account and does not include advertising or analytics SDKs. The developer does not operate a user-profile or telemetry service. Features that connect to the internet are described below; those requests are not the same as the app being fully offline.',
      ),
      LegalDocumentSection(
        '2. Data stored on your device',
        'Preferences and information you enter, such as notes, tasks, counters, alarms, calculations and appearance settings, are stored in the app on your device. Secure Folder encrypts its vault content with AES-256-GCM and protects its key with the Android Keystore where supported. Tooler disables Android app backup. Clearing app storage or uninstalling can permanently remove local content; encrypted vault data may not be recoverable without its key.',
      ),
      LegalDocumentSection(
        '3. Permissions and sensors',
        'Permissions are optional and are used by the feature that needs them: camera for QR scanning and device checks; microphone for sound measurement and recording; location for weather, compass, SOS location export and route-related tools; activity recognition for step counting; Bluetooth, NFC and infrared for compatible hardware; phone state for network diagnostics; and notifications, exact alarms or background access for alerts and scheduled work. Sensor readings are used to provide the requested feature. You can deny or revoke permissions in Android Settings; related features may then be unavailable.',
      ),
      LegalDocumentSection(
        '4. Internet-connected features',
        'When you choose to use weather, currency rates, speed tests, QR lookups, the browser, radio streams, app updates or online IR database features, Tooler makes requests to the configured third-party or public service. The service and network operator may receive the request data needed for that feature, your IP address and ordinary connection metadata. Location may be included in a request when a location-based feature needs it. Tooler does not control third-party services or their retention practices; review their policies before using them.',
      ),
      LegalDocumentSection(
        '5. Files, exports and sharing',
        'Files you create or export are saved only after you choose an export or save action. Android file pickers and MediaStore are used where available. Optional all-files access enables specific file-management and cleanup tools; it is not required for ordinary in-app notes or calculations. Tooler does not upload your selected files to its own server. If you share a file with another app, that app handles it under its own policy.',
      ),
      LegalDocumentSection(
        '6. Retention and control',
        'You control locally stored content. Use the relevant in-app delete controls, Android Settings > Apps > Tooler > Storage to clear app data, or uninstall the app. Exported files saved outside Tooler must be removed separately. Revoking a permission does not itself delete files or information already stored on your device.',
      ),
      LegalDocumentSection(
        '7. Security and contact',
        'Tooler uses Android app sandboxing and platform security features, but no software or device can guarantee absolute security. Keep your device protected and do not share vault credentials. For privacy questions, contact Ayush Harinkhede at ayushharinkhere2005@gmail.com.',
      ),
    ],
  );

  static const terms = LegalDocument(
    title: 'Terms & Conditions',
    lastUpdated: _lastUpdated,
    sections: [
      LegalDocumentSection(
        '1. Using Tooler',
        'Tooler is a collection of general-purpose utilities, reference tools and games. By using it, you agree to these terms. You remain responsible for your device, the permissions you grant and the choices you make when using each feature.',
      ),
      LegalDocumentSection(
        '2. Permissions and device support',
        'Permissions are requested for specific features and may be denied. Some tools require compatible Android versions, sensors, NFC, infrared, Bluetooth or other hardware. Availability and behavior can vary by device manufacturer and operating-system version.',
      ),
      LegalDocumentSection(
        '3. Accuracy and safety',
        'Calculations, conversions, screen measurements, compass and sensor readings, weather information and diagnostics are provided for general information. Screen calibration and hardware readings can be inaccurate. Verify important results independently and do not use Tooler as the sole basis for medical, legal, financial, engineering or other safety-critical decisions.',
      ),
      LegalDocumentSection(
        '4. Emergency and simulated features',
        'SOS and location tools do not contact emergency services unless your device separately provides that action, and delivery is not guaranteed. Clone call and message screens are simulations only; they do not place telephone calls or send SMS messages. Do not use simulated screens to mislead, threaten or defraud another person.',
      ),
      LegalDocumentSection(
        '5. Network services and your content',
        'Some features connect to third-party services. Their availability, content and terms are outside Tooler’s control. You are responsible for content you create, import, record, export or share, and for complying with applicable laws and third-party rights when using the app or connected hardware.',
      ),
      LegalDocumentSection(
        '6. Changes and availability',
        'Features may change, be unavailable on some devices or be updated to address bugs, compatibility or security. These terms may be revised with an app update. The date above identifies the current revision.',
      ),
      LegalDocumentSection(
        '7. Disclaimer and liability',
        'Tooler is provided “as is” and “as available”, to the extent permitted by law, without warranties of uninterrupted operation, accuracy or fitness for a particular purpose. To the extent permitted by law, the developer is not liable for indirect loss or damage arising from use of the app, reliance on its results, device incompatibility or third-party services. Nothing in these terms limits rights that cannot legally be excluded.',
      ),
      LegalDocumentSection(
        '8. Contact',
        'For questions or support, use Settings > Developer & Support > Send Feedback or email ayushharinkhere2005@gmail.com.',
      ),
    ],
  );
}
