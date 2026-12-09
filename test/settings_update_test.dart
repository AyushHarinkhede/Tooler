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
import 'package:tooler/widgets_3d/tooler_svg_icons.dart';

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
      'SettingsScreen places Update App before Legal & Privacy and opens compact (<50% height) half-circle Hover Page with SVG icons, Speed, Size & center percentage',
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
            'versionName': '1.0.52',
            'versionCode': 40005,
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.52',
            'currentVersionCode': 40005,
            'remoteVersionName': '1.0.53',
            'remoteVersionCode': 40006,
            'totalBytes': 52335614, // 52.34 MB decimal
            'commitSha': 'abc1234',
            'sourceLabel': 'main/Tooler.apk',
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
    expect(legalTitleFinder, findsOneWidget);
    expect(
      tester.getTopLeft(updateTitleFinder).dy,
      lessThan(tester.getTopLeft(legalTitleFinder).dy),
    );
    expect(find.text('v1.0.52 → v1.0.53'), findsOneWidget);
    expect(find.text('APK Size: 52.34 MB • #abc1234'), findsOneWidget);

    // Tapping Update directly opens the compact unified Update Hover Page
    final updateBtnFinder = find.text('Update');
    await tester.ensureVisible(updateBtnFinder);
    await tester.tap(updateBtnFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final hoverSheetFinder =
        find.byKey(const ValueKey<String>('app_update_hover_page'));
    expect(hoverSheetFinder, findsOneWidget);
    expect(AppUpdateHoverModal.isShowing, isTrue);

    // Must be compact: strictly less than half of the 844dp screen height (< 422dp)
    final hoverRect = tester.getRect(hoverSheetFinder);
    expect(hoverRect.height, lessThan(844 * 0.50));

    // Half-circle gauge + centered % + Speed + Size + proper SVGs
    expect(
      find.byKey(const ValueKey<String>('update_half_circle_progress')),
      findsOneWidget,
    );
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
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('52.34 MB'), findsOneWidget);

    // Tap Download & Update directly inside the Hover Page
    await tester.tap(find.byKey(const ValueKey<String>('update_download_now_btn')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(startUpdateCalled, isTrue);
    expect(AppUpdateService().isBusy, isTrue);

    // Live download progress -> center percentage + size + speed update inside half-circle Hover Page
    await emitUpdaterEvent(tester, {
      'status': 'downloading',
      'progress': 0.64,
      'receivedBytes': 33494793,
      'totalBytes': 52335614,
      'speedBytesPerSec': 4000000,
      'etaSeconds': 4,
      'message': 'Downloading Tooler.apk...',
    });
    expect(find.text('64%'), findsOneWidget);
    expect(find.text('33.49 / 52.34 MB'), findsOneWidget);
    expect(find.text('4.0 MB/s'), findsOneWidget);

    // Cancel download button works inside Hover Page
    await tester.tap(find.byKey(const ValueKey<String>('update_cancel_btn')));
    await tester.pump();
    expect(cancelCalled, isTrue);

    // Verifying & Ready states transition smoothly to Install Update
    await emitUpdaterEvent(tester, {
      'status': 'verifying',
      'progress': 1.0,
      'receivedBytes': 52335614,
      'totalBytes': 52335614,
      'message': 'Verifying APK...',
    });
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('SHA-256'), findsOneWidget);

    await emitUpdaterEvent(tester, {
      'status': 'ready',
      'progress': 1.0,
      'receivedBytes': 52335614,
      'totalBytes': 52335614,
      'remoteVersionName': '1.0.52',
      'message': 'Verified',
    });
    expect(
      find.descendant(
        of: hoverSheetFinder,
        matching: find.text('Install Update'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_install_btn')));
    await tester.pump();
    expect(installCalled, isTrue);

    // Dismiss hover cleanly
    await tester.tap(find.byKey(const ValueKey<String>('update_hover_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(hoverSheetFinder, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'AppUpdateService syncs at most once per calendar day when already up to date, and HomeScreen opens Update Hover Page when GitHub has a newer APK',
      (WidgetTester tester) async {
    int checkCount = 0;
    bool remoteIsNewer = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.52',
          'versionCode': 40005,
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        checkCount++;
        return {
          'ok': true,
          'currentVersionName': '1.0.52',
          'currentVersionCode': 40005,
          'remoteVersionName': remoteIsNewer ? '1.0.53' : '1.0.52',
          'remoteVersionCode': remoteIsNewer ? 40006 : 40005,
          'totalBytes': 52371778,
          'commitSha': 'b86381c',
          'sourceLabel': 'main/Tooler.apk',
          'updateAvailable': remoteIsNewer,
        };
      }
      return null;
    });

    final service = AppUpdateService();
    final day1Morning = DateTime(2026, 12, 4, 8, 30);
    final day1Evening = DateTime(2026, 12, 4, 21, 0);
    final day2Morning = DateTime(2026, 12, 5, 9, 0);

    // 1. First sync on Day 1 (already up to date) -> queries GitHub once, returns false
    expect(await service.syncOncePerDayIfNeeded(now: day1Morning), isFalse);
    expect(checkCount, 1);

    // 2. Re-opening later on the SAME Day 1 -> skips network check completely
    expect(await service.syncOncePerDayIfNeeded(now: day1Evening), isFalse);
    expect(checkCount, 1);

    // 3. Next calendar Day 2 with a newer update pushed -> queries once and reports true
    remoteIsNewer = true;
    expect(await service.syncOncePerDayIfNeeded(now: day2Morning), isTrue);
    expect(checkCount, 2);

    // 4. Verify HomeScreen automatically opens the Update Hover Page on app launch when a fresh daily update is found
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
    expect(find.text('New Update Available'), findsOneWidget);
    expect(find.text('v1.0.52 → v1.0.53'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('update_hover_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'AppUpdateService never advertises an older remote versionCode as an installable update',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.52',
          'versionCode': 40005,
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        return {
          'ok': true,
          'currentVersionName': '1.0.52',
          'currentVersionCode': 40005,
          'remoteVersionName': '1.0.53',
          'remoteVersionCode': 36003,
          'totalBytes': 52342750,
          'commitSha': 'e3ee19e',
          'sourceLabel': 'main/Tooler.apk',
          'updateAvailable': false,
        };
      }
      return null;
    });

    final service = AppUpdateService();
    await service.checkForUpdate();
    expect(service.updateAvailable, isFalse);

    await emitUpdaterEvent(tester, {
      'status': 'ready',
      'progress': 1.0,
      'receivedBytes': 52342750,
      'totalBytes': 52342750,
      'currentVersionName': '1.0.52',
      'currentVersionCode': 40005,
      'remoteVersionName': '1.0.53',
      'remoteVersionCode': 36003,
      'message': 'Checked remote',
    });
    expect(service.updateAvailable, isFalse);
  });
}
