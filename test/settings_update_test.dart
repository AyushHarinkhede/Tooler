import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/home_screen.dart';
import 'package:tooler/screens/settings_screen.dart';
import 'package:tooler/services/app_update_service.dart';
import 'package:tooler/services/pedometer_sensor_service.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/services/weather_telemetry_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/app_update_hover_sheet.dart';
import 'package:tooler/widgets_3d/smooth_radial_gauge.dart';
import 'package:tooler/widgets_3d/tooler_hover_sheet.dart';
import 'package:tooler/widgets_3d/tooler_svg_icons.dart';
import 'package:tooler/widgets_3d/whats_new_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  const methodChannel = MethodChannel('com.tooler.tooler/app_updater');
  const eventsChannel = EventChannel('com.tooler.tooler/app_updater_events');
  const eventsMethodChannel =
      MethodChannel('com.tooler.tooler/app_updater_events');

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppUpdateService().resetForTest();
    AppUpdateHoverModal.resetForTest();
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
      (_) async => null,
    );
  });

  tearDown(() {
    AppUpdateHoverModal.resetForTest();
    SosService().resetCacheForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/widget_sync'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/pedometer'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      null,
    );
  });

  Future<void> emitUpdaterEvent(
      WidgetTester tester, Map<String, dynamic> event) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      eventsChannel.name,
      const StandardMethodCodec().encodeSuccessEnvelope(event),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
  }

  testWidgets(
      'SettingsScreen opens compact half-screen Update App hover sheet with independent SmoothRadialGauge, zero GitHub mentions, and no Downloads card',
      (WidgetTester tester) async {
    bool startUpdateCalled = false;
    bool cancelCalled = false;
    bool installCalled = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'getCurrentVersionInfo':
          return {
            'versionName': '1.0.53',
            'versionCode': 40006,
            'localApkBytes': 46210000,
            'localApkSource': 'Device Cache',
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.53',
            'currentVersionCode': 40006,
            'remoteVersionName': '1.0.54',
            'remoteVersionCode': 40007,
            'releaseNotes': 'Improved battery readings.',
            'totalBytes': 46123456,
            'localApkBytes': 46210000,
            'localApkSource': 'Device Cache',
            'commitSha': 'abc1234',
            'sourceLabel': 'Official Build',
            'updateAvailable': true,
          };
        case 'startUpdate':
          startUpdateCalled = true;
          return true;
        case 'cancelUpdate':
          cancelCalled = true;
          return true;
        case 'launchPendingInstall':
          installCalled = true;
          return true;
        case 'canInstallUnknownPackages':
          return true;
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onRestartToWelcome: () async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 220));

    final mainScrollable = find.byType(Scrollable).first;
    final updateTitleFinder = find.text('Update App');
    await tester.scrollUntilVisible(
      updateTitleFinder,
      250,
      scrollable: mainScrollable,
    );
    await tester.pump(const Duration(milliseconds: 120));

    final legalTitleFinder = find.text('Legal & Privacy');
    await tester.scrollUntilVisible(
      legalTitleFinder,
      180,
      scrollable: mainScrollable,
    );
    await tester.pump(const Duration(milliseconds: 120));

    expect(updateTitleFinder, findsOneWidget);
    expect(find.text('v1.0.54 available'), findsOneWidget);
    expect(legalTitleFinder, findsOneWidget);
    expect(find.text('v1.0.53 → v1.0.54'), findsNothing);
    expect(find.textContaining('APK Size:'), findsNothing);

    // Tapping Update opens compact half-screen ToolerHoverSheet Update Page
    final updateBtnFinder = find.text('Update');
    await tester.ensureVisible(updateBtnFinder);
    await tester.tap(updateBtnFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 480));

    final hoverSheetFinder =
        find.byKey(const ValueKey<String>('app_update_hover_page'));
    expect(find.byType(ToolerHoverSheet), findsOneWidget);
    expect(hoverSheetFinder, findsOneWidget);
    expect(AppUpdateHoverModal.isShowing, isTrue);

    // Half-screen layout check: dock handle stays comfortably below top ~38% of screen
    final dockTopDy =
        tester.getTopLeft(find.byKey(const ValueKey('hover_sheet_dock'))).dy;
    expect(dockTopDy, greaterThan(300.0));

    // Top "Tooler is Up to Date" bar, commit badge, App File in Downloads card,
    // and any GitHub label are completely absent
    expect(find.text('Tooler is Up to Date'), findsNothing);
    expect(find.text('#abc1234'), findsNothing);
    expect(find.text('App File in Downloads'), findsNothing);
    expect(find.text('Save APK to Files'), findsNothing);
    expect(find.textContaining('GitHub'), findsNothing);
    expect(find.textContaining('github'), findsNothing);

    // Larger independent SmoothRadialGauge with app damping & peak-hold closing animation
    final gaugeFinder =
        find.byKey(const ValueKey<String>('update_half_circle_progress'));
    expect(gaugeFinder, findsOneWidget);
    final gaugeWidget = tester.widget<SmoothRadialGauge>(gaugeFinder);
    expect(gaugeWidget.size, greaterThanOrEqualTo(230.0));
    expect(gaugeWidget.smoothDamping, isTrue);
    expect(gaugeWidget.enableAutoPeakHold, isTrue);

    expect(
      find.descendant(
        of: hoverSheetFinder,
        matching: find.byType(ToolerSvgIcon),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: hoverSheetFinder,
        matching: find.byType(SvgPicture),
      ),
      findsWidgets,
    );
    expect(find.text('v1.0.53 → v1.0.54'), findsOneWidget);
    expect(find.text("What's new in v1.0.54"), findsOneWidget);
    expect(find.text('Improved battery readings.'), findsOneWidget);
    expect(find.text('APK Size'), findsOneWidget);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('46.12 MB'), findsOneWidget);
    expect(find.text('Sync'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Verify'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('update_export_files_btn')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('update_saved_files_pill')),
      findsNothing,
    );

    final downloadBtnFinder =
        find.byKey(const ValueKey<String>('update_download_now_btn'));
    expect(
      tester.getTopLeft(find.text("What's new in v1.0.54")).dy,
      greaterThan(tester.getBottomLeft(downloadBtnFinder).dy),
    );

    // Tap Download & Update directly inside the Hover Page
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('update_download_now_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_download_now_btn')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(startUpdateCalled, isTrue);
    expect(AppUpdateService().isBusy, isTrue);
    expect(find.textContaining('GitHub'), findsNothing);

    // Live download progress -> center percentage + size + speed update inside gauge
    await emitUpdaterEvent(tester, {
      'status': 'downloading',
      'progress': 0.64,
      'receivedBytes': 29519012,
      'totalBytes': 46123456,
      'speedBytesPerSec': 4000000,
      'etaSeconds': 4,
      'message': 'Downloading update package...',
    });
    expect(find.text('64%'), findsOneWidget);
    expect(find.text('29.52 / 46.12 MB'), findsOneWidget);
    expect(find.text('4.0 MB/s'), findsOneWidget);

    // Cancel download button works inside Hover Page
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('update_cancel_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_cancel_btn')));
    await tester.pump();
    expect(cancelCalled, isTrue);

    // Verifying & Ready states transition smoothly to Install Update
    await emitUpdaterEvent(tester, {
      'status': 'verifying',
      'progress': 1.0,
      'receivedBytes': 46123456,
      'totalBytes': 46123456,
      'message': 'Verifying APK integrity...',
    });
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('SHA-256'), findsOneWidget);

    await emitUpdaterEvent(tester, {
      'status': 'ready',
      'progress': 1.0,
      'receivedBytes': 46123456,
      'totalBytes': 46123456,
      'remoteVersionName': '1.0.54',
      'message': 'Verified APK Ready',
    });
    expect(
      find.descendant(
        of: hoverSheetFinder,
        matching: find.text('Install Update'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('update_install_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_install_btn')));
    await tester.pump();
    expect(installCalled, isTrue);

    // Dismiss hover via ToolerHoverSheet back button
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(hoverSheetFinder, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'AppUpdateService syncs at most once per calendar day when already up to date, and HomeScreen opens compact Update Hover Page when newer APK exists',
      (WidgetTester tester) async {
    int checkCount = 0;
    bool remoteIsNewer = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.53',
          'versionCode': 40006,
          'localApkBytes': 46210000,
          'localApkSource': 'Device Cache',
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        checkCount++;
        return {
          'ok': true,
          'currentVersionName': '1.0.53',
          'currentVersionCode': 40006,
          'remoteVersionName': remoteIsNewer ? '1.0.54' : '1.0.53',
          'remoteVersionCode': remoteIsNewer ? 40007 : 40006,
          'totalBytes': 46123456,
          'localApkBytes': 46210000,
          'localApkSource': 'Device Cache',
          'commitSha': 'b86381c',
          'sourceLabel': 'Official Build',
          'updateAvailable': remoteIsNewer,
        };
      }
      return null;
    });

    final service = AppUpdateService();
    final day1Morning = DateTime(2026, 12, 4, 8, 30);
    final day1Evening = DateTime(2026, 12, 4, 21, 0);
    final day2Morning = DateTime(2026, 12, 5, 9, 0);

    // 1. First sync on Day 1 (already up to date) -> checks once, returns false
    expect(await service.syncOncePerDayIfNeeded(now: day1Morning), isFalse);
    expect(checkCount, 1);

    // 2. Re-opening later on the SAME Day 1 -> skips network check completely
    expect(await service.syncOncePerDayIfNeeded(now: day1Evening), isFalse);
    expect(checkCount, 1);

    // 3. Next calendar Day 2 with a newer update pushed -> queries once and reports true
    remoteIsNewer = true;
    expect(await service.syncOncePerDayIfNeeded(now: day2Morning), isTrue);
    expect(checkCount, 2);

    // 4. Verify HomeScreen automatically opens the Update Hover Page on app launch
    SharedPreferences.setMockInitialValues({});
    service.resetForTest();
    checkCount = 0;

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
          onRestartToWelcome: () async {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 350));

    expect(checkCount, 1);
    expect(
      find.byKey(const ValueKey<String>('app_update_hover_page')),
      findsOneWidget,
    );
    expect(find.text('Tooler is Up to Date'), findsNothing);
    expect(find.text('App File in Downloads'), findsNothing);
    expect(find.text('v1.0.53 → v1.0.54'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('update_hover_close_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_hover_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets('Missing version can retry today; equal builds show notes only',
      (tester) async {
    var attempts = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(eventsMethodChannel, (_) async => null);
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      if (call.method != 'checkForUpdate') return null;
      if (++attempts == 1) return {'ok': true};
      return {
        'ok': true,
        'currentVersionCode': 43005,
        'currentVersionName': '1.0.66',
        'remoteVersionCode': 43005,
        'remoteVersionName': '1.0.66',
        'releaseNotes': 'New update badge',
        'updateAvailable': true,
      };
    });
    final service = AppUpdateService();
    expect(await service.syncOncePerDayIfNeeded(), isFalse);
    expect(service.hasCheckedRemote, isFalse);
    expect(await service.syncOncePerDayIfNeeded(), isFalse);
    expect(attempts, 2);
    expect(service.updateAvailable, isFalse);
    expect(service.releaseNotes, 'New update badge');
    await emitUpdaterEvent(tester, {
      'status': 'checking',
      'remoteVersionCode': 43006,
      'remoteVersionName': '1.0.67',
    });
    expect(service.updateAvailable, isTrue);
    expect(service.releaseNotes, isEmpty);
  });

  testWidgets(
      'AppUpdateService never advertises an older remote versionCode and sanitizes any GitHub error string',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.53',
          'versionCode': 40006,
          'localApkBytes': 46210000,
          'localApkSource': 'Device Cache',
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        return {
          'ok': true,
          'currentVersionName': '1.0.53',
          'versionCode': 40006,
          'currentVersionCode': 40006,
          'remoteVersionName': '1.0.54',
          'remoteVersionCode': 36003,
          'totalBytes': 46123456,
          'commitSha': 'e3ee19e',
          'sourceLabel': 'Official Build',
          'updateAvailable': false,
        };
      }
      return null;
    });

    final service = AppUpdateService();
    await service.checkForUpdate();
    expect(service.updateAvailable, isFalse);

    await emitUpdaterEvent(tester, {
      'status': 'error',
      'progress': 0.0,
      'message':
          'Unable to resolve host "api.github.com": No address associated with hostname',
    });
    expect(service.message.toLowerCase().contains('github'), isFalse);
    expect(service.message.isNotEmpty, isTrue);

    await emitUpdaterEvent(tester, {
      'status': 'ready',
      'progress': 1.0,
      'receivedBytes': 46123456,
      'totalBytes': 46123456,
      'currentVersionName': '1.0.53',
      'currentVersionCode': 40006,
      'remoteVersionName': '1.0.54',
      'remoteVersionCode': 36003,
      'message': 'Checked remote',
    });
    expect(service.updateAvailable, isFalse);
  });

  testWidgets(
      'Update hover sheet shows only Later and Download & Update actions above What\'s new without saved path clutter',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'getCurrentVersionInfo':
          return {
            'versionName': '1.0.68',
            'versionCode': 43007,
            'localApkBytes': 50787692,
            'localApkSource': 'Downloads/Tooler_v1.0.68.apk',
            'savedFilesLocation': 'Downloads/Tooler_v1.0.68.apk',
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.68',
            'currentVersionCode': 43007,
            'remoteVersionName': '1.0.69',
            'remoteVersionCode': 43008,
            'releaseNotes':
                'Smoother UI animations, refreshed onboarding & Home design, and Clone, IR Remote, Power, Security & Secure Folder upgrades.',
            'totalBytes': 50787692,
            'localApkBytes': 50787692,
            'localApkSource': 'Downloads/Tooler_v1.0.68.apk',
            'savedFilesLocation': 'Downloads/Tooler_v1.0.68.apk',
            'commitSha': 'c7d7b15',
            'sourceLabel': 'Official Build',
            'updateAvailable': true,
          };
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    AppUpdateHoverModal.show(ctx, theme: darkTheme),
                child: const Text('OpenUpdater'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OpenUpdater'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));

    expect(
      find.byKey(const ValueKey<String>('update_export_files_btn')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('update_saved_files_pill')),
      findsNothing,
    );
    expect(find.textContaining('Saved:'), findsNothing);

    final laterBtn =
        find.byKey(const ValueKey<String>('update_hover_close_btn'));
    final downloadBtn =
        find.byKey(const ValueKey<String>('update_download_now_btn'));
    final whatsNewHeading = find.text("What's new in v1.0.69");
    expect(laterBtn, findsOneWidget);
    expect(downloadBtn, findsOneWidget);
    expect(whatsNewHeading, findsOneWidget);
    expect(
      tester.getTopLeft(whatsNewHeading).dy,
      greaterThan(tester.getBottomLeft(downloadBtn).dy),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'AppUpdateHoverModal renders half-circle gauge cleanly under Material You (sat=1.0) and manual Blush Rose palettes',
      (WidgetTester tester) async {
    const materialYouTeal = Color(0xFF00AC9D);
    final materialYouTheme = StationeryTheme.custom(
      isDark: true,
      useMaterialYou: true,
      materialYouPalette: const MaterialYouPalette(
        bg: Color(0xFF0A1110),
        cardBg: Color(0xFF131D1C),
        border: Color(0xFF23302F),
        text: Color(0xFFEAF2F1),
        textSecondary: Color(0xFF8FA3A1),
        primary: materialYouTeal,
        primaryDark: Color(0xFF5EEAD4),
        secondary: Color(0xFF80CBC4),
        accent: Color(0xFFA7F3D0),
        swatch: materialYouTeal,
        lavenderCard: Color(0xFF112120),
        lavenderBubble: Color(0x3300AC9D),
        characterBg: Color(0xFF112120),
        isNativeSupported: true,
      ),
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.68',
          'versionCode': 43007,
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        return {
          'ok': true,
          'currentVersionName': '1.0.68',
          'currentVersionCode': 43007,
          'remoteVersionName': '1.0.69',
          'remoteVersionCode': 43008,
          'totalBytes': 53950000,
          'updateAvailable': true,
        };
      }
      return null;
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final List<FlutterErrorDetails> errors = [];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = prevOnError);

    for (final testTheme in [materialYouTheme, darkTheme]) {
      errors.clear();
      AppUpdateService().resetForTest();
      AppUpdateHoverModal.resetForTest();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () =>
                      AppUpdateHoverModal.show(ctx, theme: testTheme),
                  child: const Text('OpenGauge'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenGauge'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 460));

      await emitUpdaterEvent(tester, {
        'status': 'downloading',
        'progress': 0.12,
        'receivedBytes': 6690000,
        'totalBytes': 53950000,
        'speedBytesPerSec': 486000,
        'etaSeconds': 90,
        'message': 'Downloading update package...',
      });

      final gaugeFinder =
          find.byKey(const ValueKey<String>('update_half_circle_progress'));
      expect(gaugeFinder, findsOneWidget);
      final gauge = tester.widget<SmoothRadialGauge>(gaugeFinder);
      expect(gauge.gaugeColor, testTheme.primary);
      expect(find.text('12%'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('Sync'), findsOneWidget);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Verify'), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
      expect(errors, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets(
      'Post-update What\'s New notice triggers once after version upgrade and stays dismissed',
      (WidgetTester tester) async {
    WhatsNewSheet.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.69',
          'versionCode': 43008,
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        return {
          'ok': true,
          'currentVersionName': '1.0.69',
          'currentVersionCode': 43008,
          'remoteVersionName': '1.0.69',
          'remoteVersionCode': 43008,
          'updateAvailable': false,
        };
      }
      return null;
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Simulate user previously having version 1.0.68+43007 acknowledged
    SharedPreferences.setMockInitialValues({
      'tooler_last_seen_version_name_v1': '1.0.68',
      'tooler_last_seen_version_code_v1': 43007,
      'tooler_pending_release_notes_code_v1': 43008,
      'tooler_pending_release_notes_text_v1':
          'Pull-to-refresh on Home; Material You update gauge fix; Safer top settling.',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey<String>('whats_new_sheet')), findsOneWidget);
    expect(find.text("What's New"), findsOneWidget);
    expect(find.text('v1.0.68 → v1.0.69'), findsOneWidget);
    expect(find.text('Pull-to-refresh on Home'), findsOneWidget);
    expect(find.text('Material You update gauge fix'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('whats_new_dismiss_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey<String>('whats_new_sheet')), findsNothing);

    // Re-mounting HomeScreen on the same version must NOT re-trigger What's New
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    AppUpdateService().resetForTest();
    WhatsNewSheet.resetForTest();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          theme: darkTheme,
          onThemeChanged: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey<String>('whats_new_sheet')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'Update App sheet shows Published timestamp first under What\'s new and persists Auto-download over Wi-Fi toggle at the bottom',
      (WidgetTester tester) async {
    bool startUpdateCalled = false;
    bool onWifi = true;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'getCurrentVersionInfo':
          return {
            'versionName': '1.0.69',
            'versionCode': 43008,
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.69',
            'currentVersionCode': 43008,
            'remoteVersionName': '1.0.70',
            'remoteVersionCode': 43009,
            'publishedAt': '25 Dec 2026, 04:22 AM IST',
            'releaseNotes':
                'Home pull-to-refresh, Material You gauge fix, and Wi-Fi toggle.',
            'totalBytes': 54120000,
            'updateAvailable': true,
          };
        case 'isOnUnmeteredWifi':
          return onWifi;
        case 'startUpdate':
          startUpdateCalled = true;
          return true;
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    AppUpdateHoverModal.show(ctx, theme: darkTheme),
                child: const Text('OpenUpdateSheet'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OpenUpdateSheet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 460));

    final headingFinder = find.text("What's new in v1.0.70");
    final publishedFinder =
        find.byKey(const ValueKey<String>('update_published_line'));
    final notesFinder = find.text(
      'Home pull-to-refresh, Material You gauge fix, and Wi-Fi toggle.',
    );
    final wifiCardFinder =
        find.byKey(const ValueKey<String>('update_wifi_auto_toggle_card'));
    final wifiSwitchFinder =
        find.byKey(const ValueKey<String>('update_wifi_auto_toggle'));

    final expectedRelative =
        AppUpdateService.formatPublishedRelative('25 Dec 2026, 04:22 AM IST');
    expect(headingFinder, findsOneWidget);
    expect(publishedFinder, findsOneWidget);
    expect(expectedRelative, isNotEmpty);
    expect(find.text('Published $expectedRelative'), findsOneWidget);
    expect(find.textContaining('2026'), findsNothing);
    expect(find.textContaining('IST'), findsNothing);
    expect(find.textContaining('GMT'), findsNothing);
    expect(notesFinder, findsOneWidget);
    expect(wifiCardFinder, findsOneWidget);
    expect(find.text('Auto-download over Wi-Fi'), findsOneWidget);
    expect(find.text('Saves mobile data'), findsOneWidget);

    // Order check: Heading -> Published line -> Release notes -> Wi-Fi toggle card
    expect(
      tester.getTopLeft(publishedFinder).dy,
      greaterThan(tester.getTopLeft(headingFinder).dy),
    );
    expect(
      tester.getTopLeft(notesFinder).dy,
      greaterThan(tester.getTopLeft(publishedFinder).dy),
    );
    expect(
      tester.getTopLeft(wifiCardFinder).dy,
      greaterThan(tester.getBottomLeft(notesFinder).dy),
    );

    // Toggle defaults ON, turning it OFF persists across service resets
    expect(tester.widget<Switch>(wifiSwitchFinder).value, isTrue);
    await tester.ensureVisible(wifiSwitchFinder);
    await tester.tap(wifiSwitchFinder);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.widget<Switch>(wifiSwitchFinder).value, isFalse);
    expect(AppUpdateService().autoDownloadWifiOnly, isFalse);

    // Re-open HomeScreen with Wi-Fi ON but toggle OFF -> must NOT auto-start
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    AppUpdateService().resetForTest();
    AppUpdateHoverModal.resetForTest();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(theme: darkTheme, onThemeChanged: (_) {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(startUpdateCalled, isFalse);

    // Reset prefs with toggle ON and unmetered Wi-Fi ON -> auto-starts update
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    SharedPreferences.setMockInitialValues({
      'tooler_auto_download_wifi_only_v1': true,
    });
    AppUpdateService().resetForTest();
    AppUpdateHoverModal.resetForTest();
    onWifi = true;
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(theme: darkTheme, onThemeChanged: (_) {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(startUpdateCalled, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  test('AppUpdateService.formatPublishedRelative formats all ranges cleanly', () {
    final now = DateTime.utc(2026, 12, 27, 10, 0, 0);

    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-27T09:59:50Z',
        now: now,
      ),
      'just now',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-27T10:02:00Z',
        now: now,
      ),
      'just now',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-27T09:59:00Z',
        now: now,
      ),
      '1 min ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-27T09:58:00Z',
        now: now,
      ),
      '2 min ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-27T09:00:00Z',
        now: now,
      ),
      '1 hour ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-27T08:00:00Z',
        now: now,
      ),
      '2 hours ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-26T10:00:00Z',
        now: now,
      ),
      '1 day ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-25T10:00:00Z',
        now: now,
      ),
      '2 days ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-20T10:00:00Z',
        now: now,
      ),
      '1 week ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-12-13T10:00:00Z',
        now: now,
      ),
      '2 weeks ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-11-27T10:00:00Z',
        now: now,
      ),
      '1 month ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2026-10-25T10:00:00Z',
        now: now,
      ),
      '2 months ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2025-12-27T10:00:00Z',
        now: now,
      ),
      '1 year ago',
    );
    expect(
      AppUpdateService.formatPublishedRelative(
        '2024-12-20T10:00:00Z',
        now: now,
      ),
      '2 years ago',
    );
    // IST formatted string (02:18 PM IST == 08:48:00 UTC -> 1 hour ago from 10:00 UTC)
    expect(
      AppUpdateService.formatPublishedRelative(
        '27 Dec 2026, 02:18 PM IST',
        now: now,
      ),
      '1 hour ago',
    );
    // GMT offset string (03:30 PM GMT+05:30 == 10:00 UTC -> just now)
    expect(
      AppUpdateService.formatPublishedRelative(
        '27 Dec 2026, 03:30 PM GMT+05:30',
        now: now,
      ),
      'just now',
    );
    // epochMs takes precedence over raw string
    expect(
      AppUpdateService.formatPublishedRelative(
        'invalid raw text',
        epochMs: now.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch,
        now: now,
      ),
      '2 min ago',
    );
    // Unparseable text never leaks raw date/time/GMT
    expect(
      AppUpdateService.formatPublishedRelative('GMT unknown date', now: now),
      '',
    );
  });

  testWidgets(
      'HomeScreen auto-pops Update hover modal when an update is discovered while already on Home (e.g. v1.0.70 -> v1.0.77) and suppresses repeat popup after Later',
      (WidgetTester tester) async {
    bool remoteHasUpdate = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'getCurrentVersionInfo':
          return {
            'versionName': '1.0.70',
            'versionCode': 43009,
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.70',
            'currentVersionCode': 43009,
            'remoteVersionName': remoteHasUpdate ? '1.0.77' : '1.0.70',
            'remoteVersionCode': remoteHasUpdate ? 43016 : 43009,
            'totalBytes': 31234567,
            'updateAvailable': remoteHasUpdate,
          };
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(theme: darkTheme, onThemeChanged: (_) {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Initially up to date -> no update modal shown
    expect(
      find.byKey(const ValueKey<String>('app_update_hover_page')),
      findsNothing,
    );

    // Later while user is already sitting on Home screen, v1.0.77 becomes available
    remoteHasUpdate = true;
    await AppUpdateService().checkForUpdate(fetchRemote: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 460));

    expect(
      find.byKey(const ValueKey<String>('app_update_hover_page')),
      findsOneWidget,
    );
    expect(find.text('v1.0.70 → v1.0.77'), findsOneWidget);

    // Dismissing with Later keeps modal closed for the same version in this session
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('update_hover_close_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_hover_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const ValueKey<String>('app_update_hover_page')),
      findsNothing,
    );

    await AppUpdateService().checkForUpdate(fetchRemote: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const ValueKey<String>('app_update_hover_page')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'Signature mismatch error displays full reinstall guidance and Downloads path without truncation',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'getCurrentVersionInfo':
          return {
            'versionName': '1.0.71',
            'versionCode': 43010,
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.71',
            'currentVersionCode': 43010,
            'remoteVersionName': '1.0.77',
            'remoteVersionCode': 43016,
            'totalBytes': 31234567,
            'updateAvailable': true,
          };
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    AppUpdateHoverModal.show(ctx, theme: darkTheme),
                child: const Text('OpenMismatch'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OpenMismatch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));

    await emitUpdaterEvent(tester, {
      'status': 'error',
      'errorCode': 'signature_mismatch',
      'progress': 0.0,
      'message':
          'This older build uses a different signing key. Back up your data, uninstall Tooler, then install the new Tooler.apk from Downloads.',
      'savedFilesLocation': 'Downloads/Tooler_v1.0.77.apk',
    });

    expect(AppUpdateService().isSignatureMismatch, isTrue);
    expect(
      find.text(
        'This older build uses a different signing key. Back up your data, uninstall Tooler, then install the new Tooler.apk from Downloads.',
      ),
      findsOneWidget,
    );
    expect(find.text('Saved: Downloads/Tooler_v1.0.77.apk'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
