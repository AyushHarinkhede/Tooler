import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/sos_screen.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/smooth_radial_gauge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sosChannel = MethodChannel('com.tooler.tooler/sos');
  const soundChannel = MethodChannel('com.tooler.tooler/native_sound');

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SosService().resetCacheForTest();
    SosService().uriLauncherOverride = null;
    SosService().ipGeoLookupOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(soundChannel, (_) async => null);
  });

  tearDown(() {
    SosService().resetCacheForTest();
    SosService().uriLauncherOverride = null;
    SosService().ipGeoLookupOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sosChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(soundChannel, null);
  });

  test(
      'SosService syncs country only once on first open, places US 911 last globally, and encodes Morse patterns with Continuous first',
      () async {
    int resolveCallCount = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sosChannel, (call) async {
      if (call.method == 'resolveCountryAndLocation') {
        resolveCallCount++;
        return <String, dynamic>{
          'countryCode': 'IN',
          'countryName': 'India',
          'city': 'Pune',
          'address': 'Shivajinagar, Pune, Maharashtra, India',
          'latitude': 18.5204,
          'longitude': 73.8567,
          'accuracyMeters': 12.5,
          'source': 'gps_geocoder',
        };
      }
      return null;
    });

    final first = await SosService().syncOnceIfNeeded();
    expect(first.countryCode, 'IN');
    expect(first.city, 'Pune');
    expect(resolveCallCount, 1);

    // Clear in-memory cache (simulating cold app reopen) — must use SharedPreferences cache without re-syncing
    SosService().resetCacheForTest();
    final second = await SosService().syncOnceIfNeeded();
    expect(second.countryCode, 'IN');
    expect(second.city, 'Pune');
    expect(resolveCallCount, 1);

    // Directory builds country numbers + Cyber Cell (phone/web/mail) + US 911 always last
    for (final cc in ['IN', 'GB', 'JP', 'AU']) {
      final profile = SosService.buildDirectoryForCountry(cc);
      expect(profile.contacts.isNotEmpty, isTrue);
      expect(profile.contacts.last.id, 'us_global_911');
      expect(profile.contacts.last.value, '911');
    }

    final inProfile = SosService.buildDirectoryForCountry('IN');
    expect(
      inProfile.contacts.any(
        (c) =>
            c.actionType == SosContactActionType.website &&
            c.value.contains('cybercrime.gov.in'),
      ),
      isTrue,
    );
    expect(
      inProfile.contacts.any(
        (c) =>
            c.actionType == SosContactActionType.email &&
            c.value.contains('cert-in.org.in'),
      ),
      isTrue,
    );

    // Morse sequence order has Continuous first, followed by SOS / HELP / DANGER
    expect(SosFlashPattern.values.first, SosFlashPattern.continuous);
    final sosSegs = SosService.buildBlinkSegments(SosFlashPattern.sos);
    // SOS has 9 ON segments (3 dots + 3 dashes + 3 dots)
    expect(sosSegs.where((s) => s.on).length, 9);
    final helpSegs = SosService.buildBlinkSegments(SosFlashPattern.help);
    // H(4) + E(1) + L(4) + P(4) = 13 ON segments
    expect(helpSegs.where((s) => s.on).length, 13);
    final dangerSegs = SosService.buildBlinkSegments(SosFlashPattern.danger);
    // D(3) + A(2) + N(2) + G(3) + E(1) + R(3) = 14 ON segments
    expect(dangerSegs.where((s) => s.on).length, 14);
  });

  testWidgets(
      'SosScreen shows local contacts + Cyber Cell icons + US 911 last, configures hold duration, triggers hold Siren + auto TXT + Slide-to-Stop, and runs Flash Morse toggle',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final launchedUris = <Uri>[];
    SosService().uriLauncherOverride = (uri) async {
      launchedUris.add(uri);
      return true;
    };

    final methodLog = <(String, dynamic)>[];
    String savedReportContent = '';

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sosChannel, (call) async {
      methodLog.add((call.method, call.arguments));
      switch (call.method) {
        case 'resolveCountryAndLocation':
          return <String, dynamic>{
            'countryCode': 'IN',
            'countryName': 'India',
            'city': 'Nagpur',
            'address': 'Dharampeth, Nagpur, India',
            'latitude': 21.1458,
            'longitude': 79.0882,
            'accuracyMeters': 9.0,
            'source': 'gps_geocoder',
          };
        case 'startSiren':
          return <String, dynamic>{
            'ok': true,
            'flashActive': true,
            'sirenSource': 'alarm_siren.wav',
          };
        case 'stopAllSosOutputs':
          return true;
        case 'startFlashPattern':
          return <String, dynamic>{'ok': true};
        case 'stopFlashPattern':
          return true;
        case 'saveLocationReportTxt':
          final args = call.arguments as Map<dynamic, dynamic>;
          savedReportContent = args['content']?.toString() ?? '';
          return <String, dynamic>{
            'ok': true,
            'savedPath': 'Download/Tooler_SOS/${args['fileName']}',
            'fileName': args['fileName'],
          };
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: SosScreen(theme: darkTheme),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Verify synced India emergency contacts + Cyber Cell Web & Email + US 911 pinned last
    expect(find.textContaining('India (IN)'), findsOneWidget);
    expect(find.byKey(const ValueKey('sos_contact_bar_in_112')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sos_contact_bar_in_cyber_web')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('sos_contact_bar_in_cert_email')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('sos_contact_bar_us_global_911')),
      findsOneWidget,
    );

    // US 911 MUST appear below India Cyber Cell email bar (at the very bottom)
    final emailRect = tester
        .getRect(find.byKey(const ValueKey('sos_contact_bar_in_cert_email')));
    final us911Rect = tester
        .getRect(find.byKey(const ValueKey('sos_contact_bar_us_global_911')));
    expect(us911Rect.top, greaterThan(emailRect.top));

    // Web & Email & Phone icons shown appropriately + tap launches direct URIs
    expect(find.byIcon(Icons.language_rounded), findsAtLeastNWidgets(1));
    expect(find.byIcon(Icons.mail_rounded), findsAtLeastNWidgets(1));
    expect(find.byIcon(Icons.call_rounded), findsAtLeastNWidgets(2));

    await tester.ensureVisible(
      find.byKey(const ValueKey('sos_contact_bar_in_cyber_web')),
    );
    await tester.tap(find.byKey(const ValueKey('sos_contact_bar_in_cyber_web')));
    await tester.pump();

    await tester.ensureVisible(
      find.byKey(const ValueKey('sos_contact_bar_in_cert_email')),
    );
    await tester
        .tap(find.byKey(const ValueKey('sos_contact_bar_in_cert_email')));
    await tester.pump();

    await tester.ensureVisible(
      find.byKey(const ValueKey('sos_contact_bar_us_global_911')),
    );
    await tester
        .tap(find.byKey(const ValueKey('sos_contact_bar_us_global_911')));
    await tester.pump();

    expect(
      launchedUris.map((u) => u.scheme).toList(),
      ['https', 'mailto', 'tel'],
    );
    expect(launchedUris[2].path, '911');

    // Scroll back up to Hero SOS controls
    final menuBtn = find.byKey(const ValueKey('sos_settings_menu_btn'));
    final mainSosBtn = find.byKey(const ValueKey('sos_main_red_button'));
    final flashToggleBtn = find.byKey(const ValueKey('sos_flash_mode_toggle'));
    final holdStatusPill = find.byKey(const ValueKey('sos_hold_status_pill'));

    await tester.ensureVisible(menuBtn);
    await tester.pump();

    // Verify Main SOS button contains ONLY 'SOS' (no duplicate icon or HOLD text),
    // Menu button contains only 'Menu' + icon (no seconds), Hero stage has no card BG,
    // and only the outer half-circle SmoothRadialGauge has smooth damping & peak-hold close animation.
    expect(find.byKey(const ValueKey('sos_hero_transparent_stage')), findsOneWidget);
    final sosGauge = tester.widget<SmoothRadialGauge>(find.byType(SmoothRadialGauge));
    expect(sosGauge.smoothDamping, isTrue);
    expect(sosGauge.enableAutoPeakHold, isTrue);
    expect(find.byKey(const ValueKey('sos_hold_progress_ring')), findsOneWidget);
    expect(
      find.descendant(of: mainSosBtn, matching: find.text('SOS')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mainSosBtn, matching: find.text('HOLD')),
      findsNothing,
    );
    expect(
      find.descendant(of: mainSosBtn, matching: find.byIcon(Icons.sos_rounded)),
      findsNothing,
    );
    expect(
      find.descendant(of: menuBtn, matching: find.text('Menu')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: menuBtn, matching: find.textContaining('2s')),
      findsNothing,
    );
    // Layout placement: Flash Mode left, big SOS center, Menu right, hold seconds below
    expect(
      tester.getCenter(flashToggleBtn).dx,
      lessThan(tester.getCenter(mainSosBtn).dx),
    );
    expect(
      tester.getCenter(mainSosBtn).dx,
      lessThan(tester.getCenter(menuBtn).dx),
    );
    expect(
      tester.getTopLeft(holdStatusPill).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(mainSosBtn).dy - 4),
    );

    // Open side Settings Menu & configure 1s Hold Delay + inspect switches
    await tester.tap(menuBtn);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('sos_opt_screen_glow')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sos_opt_siren_screen_flash')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('sos_opt_siren_torch_sos')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('sos_opt_hold_1')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('sos_opt_hold_1')));
    await tester.pump(const Duration(milliseconds: 100));

    // Close bottom sheet -> hold seconds appear below SOS, still no '1s' on Menu button
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hold 1s for Siren'), findsOneWidget);
    expect(
      find.descendant(of: menuBtn, matching: find.textContaining('1s')),
      findsNothing,
    );

    // Hold Big RED SOS button for > 1s -> live countdown while holding + beat + Siren + Auto TXT + Slide-to-Stop
    await tester.ensureVisible(mainSosBtn);
    await tester.pump();
    final sosCenter = tester.getCenter(mainSosBtn);
    final holdGesture = await tester.startGesture(sosCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(
      find.descendant(
        of: holdStatusPill,
        matching: find.textContaining('/ 1s for Siren'),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 550));
    await holdGesture.up();
    await tester.pump(const Duration(milliseconds: 100));

    expect(methodLog.any((e) => e.$1 == 'startSiren'), isTrue);
    expect(methodLog.any((e) => e.$1 == 'saveLocationReportTxt'), isTrue);
    expect(savedReportContent, contains('21.145800, 79.088200'));
    expect(savedReportContent, contains('Nagpur'));
    expect(find.byKey(const ValueKey('sos_saved_txt_banner')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sos_screen_glow_overlay')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sos_slide_to_stop')), findsOneWidget);

    // Slide to stop siren across the track
    await tester.drag(
      find.byKey(const ValueKey('sos_slide_thumb')),
      const Offset(320, 0),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(methodLog.any((e) => e.$1 == 'stopAllSosOutputs'), isTrue);
    expect(find.byKey(const ValueKey('sos_slide_to_stop')), findsNothing);

    // Switch ON Flash Toggle beside big RED SOS button
    await tester.tap(find.byKey(const ValueKey('sos_flash_mode_toggle')));
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.byKey(const ValueKey('sos_pattern_chip_continuous')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sos_pattern_chip_sos')), findsOneWidget);
    expect(find.byKey(const ValueKey('sos_pattern_chip_help')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sos_pattern_chip_danger')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('sos_flash_screen_blink_toggle')),
      findsOneWidget,
    );

    // Continuous MUST be to the left of SOS
    final contRect = tester
        .getRect(find.byKey(const ValueKey('sos_pattern_chip_continuous')));
    final sosPatRect =
        tester.getRect(find.byKey(const ValueKey('sos_pattern_chip_sos')));
    expect(contRect.left, lessThan(sosPatRect.left));

    // Pick HELP Morse pattern and activate Flash Signal (without Siren)
    await tester.tap(find.byKey(const ValueKey('sos_pattern_chip_help')));
    await tester.pump(const Duration(milliseconds: 80));

    methodLog.clear();
    final flashGesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('sos_main_red_button'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    await flashGesture.up();
    await tester.pump(const Duration(milliseconds: 100));

    final flashCall = methodLog.firstWhere((e) => e.$1 == 'startFlashPattern');
    expect((flashCall.$2 as Map)['pattern'], 'help');
    expect(methodLog.any((e) => e.$1 == 'startSiren'), isFalse);
    expect(find.text('HELP FLASH ACTIVE'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sos_screen_blink_overlay')),
      findsOneWidget,
    );

    // Slide to stop Flash Signal cleanly
    await tester.drag(
      find.byKey(const ValueKey('sos_slide_thumb')),
      const Offset(320, 0),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('sos_slide_to_stop')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
