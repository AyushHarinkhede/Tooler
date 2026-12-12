import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/home_screen.dart';
import 'package:tooler/screens/secure_folder_screen.dart';
import 'package:tooler/services/pedometer_sensor_service.dart';
import 'package:tooler/services/secure_vault_service.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/services/weather_telemetry_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const vaultChannel = MethodChannel('com.tooler.tooler/secure_vault');
  final theme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.lilac,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SecureVaultService().clearMemoryCaches();
  });

  tearDown(() {
    SecureVaultService().clearMemoryCaches();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(vaultChannel, null);
  });

  test('generateKeypadDigits returns [1..9, 0] unscrambled and full unique 0-9 permutation when scrambled', () {
    final service = SecureVaultService();
    final standard = service.generateKeypadDigits(scramble: false);
    expect(standard, [1, 2, 3, 4, 5, 6, 7, 8, 9, 0]);

    bool sawDifferent = false;
    for (int i = 0; i < 6; i++) {
      final scrambled = service.generateKeypadDigits(scramble: true);
      expect(scrambled.length, 10);
      expect(scrambled.toSet(), {0, 1, 2, 3, 4, 5, 6, 7, 8, 9});
      if (scrambled.toString() != standard.toString()) {
        sawDifferent = true;
      }
    }
    expect(sawDifferent, isTrue);
  });

  testWidgets(
      'SecureFolderScreen full lifecycle: setup PIN, lock, scramble keypad, wrong PIN, biometric unlock, 5 categories, secret note & instant lock',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    bool isSetup = false;
    bool isUnlocked = false;
    int pinLength = 4;
    bool scrambleEnabled = true;
    bool scrambleEveryTap = false;
    bool biometricEnabled = true;
    bool autoPromptBio = false;
    String savedPin = '';
    int failedAttempts = 0;
    final List<Map<String, dynamic>> intruderEvents = [];
    final List<String> recordedMethods = [];

    final List<Map<String, dynamic>> items = [
      {
        'id': 'ph_1',
        'displayName': 'vacation_sunset.jpg',
        'category': 'photos',
        'mimeType': 'image/jpeg',
        'extension': 'jpg',
        'sizeBytes': 245000,
        'width': 1920,
        'height': 1080,
        'hasThumbnail': false,
        'isStarred': true,
        'createdAtMs': 1760000001000,
      },
      {
        'id': 'vd_1',
        'displayName': 'private_clip.mp4',
        'category': 'videos',
        'mimeType': 'video/mp4',
        'extension': 'mp4',
        'sizeBytes': 12500000,
        'durationMs': 64000,
        'width': 1080,
        'height': 1920,
        'hasThumbnail': false,
        'isStarred': false,
        'createdAtMs': 1760000002000,
      },
      {
        'id': 'au_1',
        'displayName': 'secret_voice.m4a',
        'category': 'audio',
        'mimeType': 'audio/mp4',
        'extension': 'm4a',
        'sizeBytes': 890000,
        'durationMs': 31000,
        'hasThumbnail': false,
        'isStarred': false,
        'createdAtMs': 1760000003000,
      },
      {
        'id': 'dc_1',
        'displayName': 'passport_scan.pdf',
        'category': 'documents',
        'mimeType': 'application/pdf',
        'extension': 'pdf',
        'sizeBytes': 620000,
        'hasThumbnail': false,
        'isStarred': false,
        'createdAtMs': 1760000004000,
      },
      {
        'id': 'ap_1',
        'displayName': 'PrivateChat',
        'category': 'apps',
        'mimeType': 'application/vnd.android.package-archive',
        'extension': 'apk',
        'sizeBytes': 24000000,
        'packageName': 'com.example.privatechat',
        'appVersion': '3.4.1',
        'isInstalledOnDevice': true,
        'hasThumbnail': false,
        'isStarred': false,
        'createdAtMs': 1760000005000,
      },
    ];

    Map<String, dynamic> buildStatusMap() => {
          'isSetup': isSetup,
          'isUnlocked': isUnlocked,
          'pinLength': pinLength,
          'scrambleEnabled': scrambleEnabled,
          'scrambleEveryTap': scrambleEveryTap,
          'biometricEnabled': biometricEnabled,
          'autoPromptBiometric': autoPromptBio,
          'autoLockSeconds': 0,
          'windowSecureEnabled': true,
          'shakeToLockEnabled': false,
          'failedAttempts': failedAttempts,
          'lockoutRemainingSec': 0,
          'intruderCount': intruderEvents.length,
          'intruderEvents': intruderEvents,
          'biometricAvailable': true,
          'biometricEnrolled': true,
          'biometricLabel': 'Fingerprint',
        };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(vaultChannel, (MethodCall call) async {
      recordedMethods.add(call.method);
      switch (call.method) {
        case 'setScreenOpen':
        case 'setWindowSecure':
        case 'stopMediaPlayback':
          return true;
        case 'getStatus':
          return buildStatusMap();
        case 'setupVault':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          savedPin = args['pin'] as String;
          pinLength = args['pinLength'] as int;
          scrambleEnabled = args['scrambleEnabled'] as bool;
          scrambleEveryTap = args['scrambleEveryTap'] as bool;
          biometricEnabled = args['biometricEnabled'] as bool;
          autoPromptBio = args['autoPromptBiometric'] as bool;
          isSetup = true;
          isUnlocked = true;
          return {'ok': true, 'status': buildStatusMap()};
        case 'unlockWithPin':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          if (args['pin'] == savedPin) {
            isUnlocked = true;
            failedAttempts = 0;
            return {'ok': true, 'status': buildStatusMap()};
          }
          failedAttempts++;
          intruderEvents.add({
            'timestampMs': 1760000100000,
            'method': 'PIN',
            'attemptNumber': failedAttempts,
          });
          return {
            'ok': false,
            'failedAttempts': failedAttempts,
            'lockoutRemainingSec': 0,
            'error': 'Incorrect PIN ($failedAttempts)',
          };
        case 'authenticateBiometric':
          isUnlocked = true;
          return {'ok': true, 'status': buildStatusMap()};
        case 'lockNow':
          isUnlocked = false;
          return true;
        case 'listItems':
          if (!isUnlocked) return {'ok': false, 'locked': true};
          final counts = <String, int>{
            'photos': items.where((e) => e['category'] == 'photos').length,
            'videos': items.where((e) => e['category'] == 'videos').length,
            'audio': items.where((e) => e['category'] == 'audio').length,
            'documents':
                items.where((e) => e['category'] == 'documents').length,
            'apps': items.where((e) => e['category'] == 'apps').length,
          };
          final bytesByCat = <String, int>{
            for (final k in counts.keys)
              k: items
                  .where((e) => e['category'] == k)
                  .fold<int>(0, (s, e) => s + (e['sizeBytes'] as int)),
          };
          final totalBytes =
              bytesByCat.values.fold<int>(0, (s, v) => s + v);
          return {
            'ok': true,
            'items': items,
            'counts': counts,
            'bytesByCategory': bytesByCat,
            'totalBytes': totalBytes,
            'totalCount': items.length,
          };
        case 'createEncryptedNote':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          items.add({
            'id': 'note_${items.length + 1}',
            'displayName': '${args['title']}.txt',
            'category': 'documents',
            'mimeType': 'text/plain',
            'extension': 'txt',
            'sizeBytes': (args['body'] as String).length,
            'hasThumbnail': false,
            'isStarred': false,
            'createdAtMs': 1760000009000,
            'notePreview': args['body'],
          });
          return {'ok': true, 'id': 'note_${items.length}'};
        default:
          return {'ok': true};
      }
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SecureFolderScreen(theme: theme),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // 1. Setup screen renders
    expect(find.text('Create Your Master Vault PIN'), findsOneWidget);
    expect(find.text('Scramble PIN Keypad'), findsOneWidget);

    // Enter 4-digit PIN: 2 5 8 0
    for (final d in [2, 5, 8, 0]) {
      final keyFinder = find.byKey(ValueKey('sf_setup_digit_$d'));
      await tester.ensureVisible(keyFinder);
      await tester.tap(keyFinder);
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Confirm Your 4-Digit Vault PIN'), findsOneWidget);

    // Confirm 4-digit PIN: 2 5 8 0
    for (final d in [2, 5, 8, 0]) {
      final keyFinder = find.byKey(ValueKey('sf_setup_digit_$d'));
      await tester.ensureVisible(keyFinder);
      await tester.tap(keyFinder);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 300));

    // 2. Unlocked vault showcase shows all 5 encrypted items & categories
    expect(recordedMethods.contains('setupVault'), isTrue);
    expect(find.text('5 Encrypted Items'), findsOneWidget);
    expect(find.text('vacation_sunset.jpg'), findsOneWidget);
    expect(find.text('private_clip.mp4'), findsOneWidget);
    expect(find.text('secret_voice.m4a'), findsOneWidget);
    expect(find.text('passport_scan.pdf'), findsOneWidget);
    expect(find.text('PrivateChat'), findsOneWidget);

    // Filter by Photos category
    await tester.tap(find.byKey(const ValueKey('sf_cat_photos')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('secret_voice.m4a'), findsNothing);

    // Filter by Apps category (scroll horizontal category rail to bring Apps in view)
    await tester.drag(find.byKey(const ValueKey('sf_cat_photos')),
        const Offset(-280, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('sf_cat_apps')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('PrivateChat'), findsOneWidget);
    expect(find.text('INSTALLED'), findsOneWidget);

    // Switch back to All and open Add to Vault sheet
    await tester.drag(find.byKey(const ValueKey('sf_cat_apps')),
        const Offset(280, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('sf_cat_all')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byKey(const ValueKey('sf_add_to_vault_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Add Files to Secure Folder'), findsOneWidget);
    expect(find.text('Hide Original (Move to Vault)'), findsOneWidget);
    expect(find.byKey(const ValueKey('sf_add_photos')), findsOneWidget);
    expect(find.byKey(const ValueKey('sf_add_videos')), findsOneWidget);
    expect(find.byKey(const ValueKey('sf_add_audio')), findsOneWidget);
    expect(find.byKey(const ValueKey('sf_add_documents')), findsOneWidget);
    expect(find.byKey(const ValueKey('sf_add_installed_apps')), findsOneWidget);

    // Create an encrypted secret note
    await tester.tap(find.byKey(const ValueKey('sf_add_secret_note')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('New Encrypted Note'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'RecoveryCodes');
    await tester.enterText(fields.at(1), 'Alpha-9942-Vault');
    await tester.tap(find.text('Encrypt & Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('6 Encrypted Items'), findsOneWidget);
    expect(find.text('RecoveryCodes.txt'), findsOneWidget);

    // 3. Instant Lock button returns to Lock Gate & clears items from view
    await tester.tap(find.byKey(const ValueKey('sf_lock_now_btn')));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Enter 4-Digit Vault PIN'), findsOneWidget);
    expect(find.text('SECURE'), findsOneWidget);
    expect(find.text('RecoveryCodes.txt'), findsNothing);

    // Verify all 10 scrambled digits exist on Lock Keypad
    for (int d = 0; d <= 9; d++) {
      expect(find.byKey(ValueKey('sf_keypad_digit_$d')), findsOneWidget);
    }

    // 4. Wrong PIN attempt (1 1 1 1) triggers error & logs failed attempt
    for (final d in [1, 1, 1, 1]) {
      final k = find.byKey(ValueKey('sf_keypad_digit_$d'));
      await tester.ensureVisible(k);
      await tester.tap(k);
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Incorrect PIN'), findsOneWidget);

    // 5. Correct PIN (2 5 8 0) on scrambled keypad unlocks again & shows intruder banner
    for (final d in [2, 5, 8, 0]) {
      final k = find.byKey(ValueKey('sf_keypad_digit_$d'));
      await tester.ensureVisible(k);
      await tester.tap(k);
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('6 Encrypted Items'), findsOneWidget);
    expect(find.textContaining('failed attempt'), findsOneWidget);

    // 6. Lock again and verify Fingerprint button unlocks cleanly
    await tester.tap(find.byKey(const ValueKey('sf_lock_now_btn')));
    await tester.pump(const Duration(milliseconds: 200));
    final bioBtn = find.byKey(const ValueKey('sf_keypad_biometric'));
    await tester.ensureVisible(bioBtn);
    await tester.tap(bioBtn);
    await tester.pump(const Duration(milliseconds: 450));

    expect(recordedMethods.contains('authenticateBiometric'), isTrue);
    expect(find.text('6 Encrypted Items'), findsOneWidget);
  });

  testWidgets('HomeScreen includes Secure Folder tile and search finds it by scramble/vault keywords',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/widget_sync'),
      (_) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/pedometer'),
      (_) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      (_) async => {'countryCode': 'IN', 'countryName': 'India'},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: theme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('tool_card_secure_folder')), findsOneWidget);
    expect(find.text('Secure Folder'), findsOneWidget);

    // Search by "scramble pin"
    await tester.enterText(find.byType(TextField), 'scramble pin');
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('tool_card_secure_folder')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    SosService().resetCacheForTest();
    await WeatherTelemetryService().resetFromCacheForTest();
  });
}
