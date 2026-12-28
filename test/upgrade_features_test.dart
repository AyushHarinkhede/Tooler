import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/home_screen.dart';
import 'package:tooler/screens/welcome_screen.dart';
import 'package:tooler/screens/widget_settings_screen.dart';
import 'package:tooler/services/backup_service.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/services/weather_telemetry_service.dart';
import 'package:tooler/services/widget_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/utils/color_palette_utils.dart';
import 'package:tooler/utils/exif_metadata_utils.dart';
import 'package:tooler/utils/music_audio_utils.dart';
import 'package:tooler/utils/network_cidr_utils.dart';
import 'package:tooler/utils/screen_display_utils.dart';
import 'package:tooler/utils/text_diff_utils.dart';

String _hex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WidgetService().resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      (call) async => {'countryCode': 'IN', 'countryName': 'India'},
    );
  });

  tearDown(() {
    SosService().resetCacheForTest();
    WeatherTelemetryService().cancelSyncTimerForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      null,
    );
  });

  group('Pure-Dart integrated tool engines', () {
    test('ExifMetadataUtils inspects & strips JPEG APP1/COM segments losslessly', () {
      // Minimal JPEG with APP1 EXIF marker (no real GPS), COM comment, and SOS payload
      final jpeg = BytesBuilder()
        ..add([0xFF, 0xD8])
        // APP1 with ASCII "Exif\0\0" + tiny little-endian TIFF header
        ..add([0xFF, 0xE1, 0x00, 0x10])
        ..add(utf8.encode('Exif\x00\x00'))
        ..add([0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00])
        // COM comment "hello"
        ..add([0xFF, 0xFE, 0x00, 0x07])
        ..add(utf8.encode('hello'))
        // SOS marker + image bytes + EOI
        ..add([0xFF, 0xDA, 0x00, 0x02, 0xAA, 0xBB, 0xFF, 0xD9]);

      final raw = jpeg.toBytes();
      final report = ExifMetadataUtils.inspect(raw);
      expect(report.format, 'JPEG');
      expect(report.hasExif, isTrue);
      expect(report.hasCommentsOrText, isTrue);
      expect(report.hasRemovableMetadata, isTrue);

      final stripped = ExifMetadataUtils.stripMetadata(raw);
      expect(stripped.removedBytes, greaterThan(0));
      final cleanReport = ExifMetadataUtils.inspect(stripped.cleanedBytes);
      expect(cleanReport.hasExif, isFalse);
      expect(cleanReport.hasCommentsOrText, isFalse);
      expect(ExifMetadataUtils.isJpeg(stripped.cleanedBytes), isTrue);
    });

    test('TextDiffUtils diffs and deduplicates lines cleanly', () {
      final diff = TextDiffUtils.diffLines('a\nb\nc', 'a\nx\nc');
      expect(diff.unchangedCount, 2);
      expect(diff.removedCount, 1);
      expect(diff.addedCount, 1);

      final dedupe = TextDiffUtils.deduplicateLines(
        'apple\nApple \n\nbanana\napple',
        trimWhitespace: true,
        ignoreCase: true,
        removeEmpty: true,
      );
      expect(dedupe.duplicatesRemoved, 2);
      expect(dedupe.blanksRemoved, 1);
      expect(dedupe.output, 'apple\nbanana');
    });

    test('NetworkCidrUtils computes IPv4 and IPv6 subnets accurately', () {
      final v4 = NetworkCidrUtils.calculateIpv4('192.168.10.42/24')!;
      expect(v4.networkAddress, '192.168.10.0');
      expect(v4.broadcastAddress, '192.168.10.255');
      expect(v4.subnetMask, '255.255.255.0');
      expect(v4.usableHosts, 254);
      expect(v4.isPrivate, isTrue);
      expect(v4.ipClass, 'C');

      final v6 = NetworkCidrUtils.calculateIpv6('2001:0db8::1/64')!;
      expect(v6.compressedAddress, '2001:db8::1');
      expect(v6.expandedAddress, '2001:0db8:0000:0000:0000:0000:0000:0001');
      expect(v6.scope, contains('Global Unicast'));
    });

    test('MusicAudioUtils synthesizes valid WAV headers and detects 440Hz pitch', () {
      final click = MusicAudioUtils.generateClickWav(accent: true);
      expect(String.fromCharCodes(click.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(click.sublist(8, 12)), 'WAVE');

      final samples = List<double>.generate(
        2048,
        (i) => math.sin(2 * math.pi * 440.0 * i / 16000.0),
      );
      final hz = MusicAudioUtils.detectPitchHz(samples, sampleRate: 16000)!;
      expect((hz - 440.0).abs(), lessThan(6.0));
      final note = MusicAudioUtils.frequencyToNote(hz);
      expect(note.fullNote, 'A4');
    });

    test('ScreenDisplayUtils and ColorPaletteUtils produce accurate metrics', () {
      final screen = ScreenDisplayUtils.compute(
        logicalWidth: 392.7,
        logicalHeight: 872.7,
        devicePixelRatio: 2.75,
      );
      expect(screen.widthPx, 1080);
      expect(screen.heightPx, 2400);
      expect(screen.nearestPresetRatio, '20:9');

      final parsed = ColorPaletteUtils.parseHex('#7c3aed')!;
      final info = ColorPaletteUtils.describe(parsed);
      expect(info.hex, '#7C3AED');
      expect(info.rgb, 'rgb(124, 58, 237)');
      expect(ColorPaletteUtils.buildHarmony(parsed, mode: 'triadic').length, 3);
      final rgba = Uint8List.fromList([
        for (int i = 0; i < 64; i++) ...[124, 58, 237, 255],
        for (int i = 0; i < 32; i++) ...[16, 185, 129, 255],
      ]);
      final palette = ColorPaletteUtils.extractPaletteFromRgba(rgba, maxColors: 2, sampleStride: 1);
      expect(palette.length, 2);
    });
  });

  group('AES-256-GCM (.tooler) backup encryption', () {
    test('matches NIST SP 800-38D AES-256-GCM test vector (Test Case 14)', () {
      final key = Uint8List.fromList(List.generate(32, (_) => 0));
      final nonce = Uint8List.fromList(List.generate(12, (_) => 0));
      final pt = Uint8List(16);
      final res = BackupService.aes256GcmEncrypt(
        key: key,
        nonce: nonce,
        plaintext: pt,
      );
      expect(_hex(res.ciphertext), 'cea7403d4d606b6e074ec5d3baf39d18');
      expect(_hex(res.tag), 'd0d1c8a799996bf0265b98b5d48ab919');
      expect(
        BackupService.aes256GcmDecrypt(
          key: key,
          nonce: nonce,
          ciphertext: res.ciphertext,
          tag: res.tag,
        ),
        pt,
      );
    });

    test('V2 .tooler encrypt/decrypt rejects wrong passphrase and tampered tag', () {
      final plain = Uint8List.fromList(utf8.encode('{"tooler":"ok"}'));
      final env = BackupService.encryptBytes(plain, 'vault-pass', iterations: 50);
      final map = Map<String, dynamic>.from(jsonDecode(env) as Map);
      expect(map['format'], BackupService.formatTagV2);
      expect(map['cipher'], 'AES-256-GCM');
      expect(utf8.decode(BackupService.decryptBytes(env, 'vault-pass')), '{"tooler":"ok"}');
      expect(() => BackupService.decryptBytes(env, 'bad-pass'), throwsA(isA<BackupException>()));

      final tag = base64Decode(map['tag'] as String);
      tag[0] ^= 0xFF;
      map['tag'] = base64Encode(tag);
      expect(
        () => BackupService.decryptBytes(jsonEncode(map), 'vault-pass'),
        throwsA(isA<BackupException>()),
      );
    });
  });

  group('UI upgrade flows', () {
    testWidgets('WelcomeScreen uses single top progress bar, removes clutter banners, adds Sounds & Alerts and scroll progress ring',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      bool completed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeScreen(
            isRestarted: true,
            initialTheme: StationeryTheme(StationeryThemeMode.blueprintChalkboard),
            onOnboardingComplete: (_) => completed = true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('onboarding_top_progress')), findsOneWidget);
      expect(find.byKey(const ValueKey('onboarding_restarted_banner')), findsNothing);
      expect(find.textContaining('Setup restarted'), findsNothing);

      // Step 2: Permissions (subtitle & NFC bottom caption removed)
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Optional access for the tools that need it'), findsNothing);
      expect(find.textContaining('NFC and infrared tools'), findsNothing);

      // Step 3: Customize (animated palette slider & Sounds & Alerts card)
      await tester.tap(find.text('Skip for Now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('color_palette_slider')), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome_sounds_alerts_card')), findsOneWidget);
      expect(find.text('Sounds & Alerts'), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome_sound_switch')), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome_haptics_switch')), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome_notifications_switch')), findsOneWidget);

      // Step 4: Privacy & Terms (pending bar/review-both removed; scroll progress ring present)
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byKey(const ValueKey('onboarding_restarted_banner')), findsNothing);
      expect(find.text('Privacy: Pending'), findsNothing);
      expect(find.text('Terms: Pending'), findsNothing);
      expect(find.byKey(const ValueKey('onboarding_review_both_btn')), findsNothing);
      expect(find.textContaining('Review both documents'), findsNothing);
      expect(find.byKey(const ValueKey('onboarding_scroll_progress_ring')), findsOneWidget);

      // Tapping Continue before checking consent does not advance
      await tester.tap(find.byKey(const ValueKey('onboarding_accept_continue_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Privacy & Terms'), findsOneWidget);

      // Tap scroll progress ring to jump to bottom
      await tester.tap(find.byKey(const ValueKey('onboarding_scroll_progress_ring')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Unified consent row and checkbox box are >= 48dp and enable Accept & Continue
      final rowBox = tester.getSize(find.byKey(const ValueKey('onboarding_consent_row')));
      expect(rowBox.height, greaterThanOrEqualTo(48.0));
      final checkboxBox = tester.getSize(find.byKey(const ValueKey('onboarding_consent_checkbox')));
      expect(checkboxBox.width, greaterThanOrEqualTo(48.0));
      expect(checkboxBox.height, greaterThanOrEqualTo(48.0));
      await tester.tap(find.byKey(const ValueKey('onboarding_consent_row')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('onboarding_accept_continue_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text("You're All Set!"), findsOneWidget);
      expect(completed, isFalse);
    });

    testWidgets('HomeScreen finds OCR, Color Picker, Security, and merged tools via search',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            theme: StationeryTheme(StationeryThemeMode.blueprintChalkboard),
            onThemeChanged: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byKey(const ValueKey('tool_card_ocr_scanner')), findsOneWidget);
      expect(find.byKey(const ValueKey('tool_card_color_picker')), findsOneWidget);
      expect(find.byKey(const ValueKey('tool_card_secure_folder')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_tool_pack_chips')), findsNothing);

      await tester.enterText(find.byType(TextField), 'cidr');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('tool_card_speed_test')), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'exif');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('tool_card_secure_folder')), findsOneWidget);

      WeatherTelemetryService().cancelSyncTimerForTest();
    });

    testWidgets('WidgetSettingsScreen omits placement banner and shows short Add button', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: WidgetSettingsScreen(
            theme: StationeryTheme(StationeryThemeMode.blueprintChalkboard),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey('widget_placement_status_banner')), findsNothing);
      expect(find.textContaining('Not placed on Home Screen yet'), findsNothing);
      expect(find.textContaining('Placed on Home Screen'), findsNothing);
      expect(find.byKey(const ValueKey('widget_add_cta_btn')), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
    });
  });
}
