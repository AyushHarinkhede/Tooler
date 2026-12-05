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
import 'package:tooler/widgets_3d/tooler_hover_sheet.dart';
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
      'SettingsScreen hides APK metadata on home page and opens unified glow-free ToolerHoverSheet Update page with Files sync & half-circle progress',
      (WidgetTester tester) async {
    bool startUpdateCalled = false;
    bool cancelCalled = false;
    bool installCalled = false;
    bool saveToFilesCalled = false;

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
            'localApkSource': 'Files (Tooler.apk)',
            'canInstallPackages': true,
          };
        case 'checkForUpdate':
          return {
            'ok': true,
            'currentVersionName': '1.0.53',
            'currentVersionCode': 40006,
            'remoteVersionName': '1.0.54',
            'remoteVersionCode': 40007,
            'totalBytes': 46123456,
            'localApkBytes': 46210000,
            'localApkSource': 'Files (Tooler.apk)',
            'commitSha': 'abc1234',
            'sourceLabel': 'main/Tooler.apk',
            'updateAvailable': true,
          };
        case 'saveApkToFiles':
          saveToFilesCalled = true;
          return {
            'ok': true,
            'savedLocation': 'Downloads/Tooler_v1.0.54.apk',
            'localApkBytes': 46210000,
            'localApkSource': 'Downloads/Tooler_v1.0.54.apk',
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
    // Settings home page stays clean: APK size, version comparison & commit stay ONLY inside the hover page
    expect(find.text('v1.0.53 → v1.0.54'), findsNothing);
    expect(find.textContaining('APK Size:'), findsNothing);
    expect(find.textContaining('#abc1234'), findsNothing);

    // Tapping Update opens Tooler's unified ToolerHoverSheet Update Page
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

    // APK size, commit & version details live inside the hover page
    expect(find.text('v1.0.53 → v1.0.54'), findsOneWidget);
    expect(find.text('#abc1234'), findsOneWidget);

    // Half-circle gauge + centered % + Speed + APK Size + Save APK to Files + proper SVGs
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
    expect(find.text('APK Size'), findsOneWidget);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('46.12 MB'), findsOneWidget);
    expect(find.text('Sync'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Verify'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);
    expect(find.text('Save APK to Files'), findsOneWidget);

    // Save APK to Files exports directly to Downloads
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('save_apk_to_files_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('save_apk_to_files_btn')));
    await tester.pump();
    expect(saveToFilesCalled, isTrue);
    expect(
      find.text('Saved to Downloads/Tooler_v1.0.54.apk — visible in Android Files'),
      findsOneWidget,
    );

    // Tap Download & Update directly inside the Hover Page
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('update_download_now_btn')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('update_download_now_btn')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(startUpdateCalled, isTrue);
    expect(AppUpdateService().isBusy, isTrue);

    // Live download progress -> center percentage + size + speed update inside half-circle Hover Page
    await emitUpdaterEvent(tester, {
      'status': 'downloading',
      'progress': 0.64,
      'receivedBytes': 29519012,
      'totalBytes': 46123456,
      'speedBytesPerSec': 4000000,
      'etaSeconds': 4,
      'message': 'Downloading Tooler.apk...',
    });
    expect(find.text('64%'), findsOneWidget);
    expect(find.text('29.52 / 46.12 MB'), findsOneWidget);
    expect(find.text('4.0 MB/s'), findsOneWidget);

    // Process UI must NOT appear inline inside SettingsScreen itself
    final settingsFinder = find.byType(SettingsScreen);
    expect(
      find.descendant(
        of: settingsFinder,
        matching: find.textContaining('Updating ('),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: settingsFinder,
        matching: find.text('Downloading Tooler.apk...'),
      ),
      findsNothing,
    );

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
      'message': 'Verifying APK...',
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
    expect(
      find.descendant(
        of: settingsFinder,
        matching: find.text('Install Update'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: settingsFinder,
        matching: find.text('Verified APK Ready'),
      ),
      findsNothing,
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
          'versionName': '1.0.53',
          'versionCode': 40006,
          'localApkBytes': 46210000,
          'localApkSource': 'Files (Tooler.apk)',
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
          'localApkSource': 'Files (Tooler.apk)',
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

  testWidgets(
      'AppUpdateService never advertises an older remote versionCode as an installable update',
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
          'localApkSource': 'Files (Tooler.apk)',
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
      'AppUpdateService shows real Files APK size & Install-from-Files action only inside Update Hover Page',
      (WidgetTester tester) async {
    bool installFromFilesCalled = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventsMethodChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getCurrentVersionInfo') {
        return {
          'versionName': '1.0.53',
          'versionCode': 40006,
          'localApkBytes': 45800000,
          'localApkSource': 'Files (Tooler_v1.0.54.apk)',
          'localUpgradeReady': true,
          'remoteVersionName': '1.0.54',
          'remoteVersionCode': 40007,
          'canInstallPackages': true,
        };
      }
      if (call.method == 'checkForUpdate') {
        return {
          'ok': false,
          'currentVersionName': '1.0.53',
          'currentVersionCode': 40006,
          'localApkBytes': 45800000,
          'localApkSource': 'Files (Tooler_v1.0.54.apk)',
          'totalBytes': -1,
          'updateAvailable': false,
        };
      }
      if (call.method == 'syncAndInstallFromFiles') {
        installFromFilesCalled = true;
        return true;
      }
      return null;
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
    await tester.scrollUntilVisible(
      find.text('Update App'),
      250,
      scrollable: mainScrollable,
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Settings home page does not show APK size
    expect(find.textContaining('45.80 MB'), findsNothing);

    // Open Update Hover Page -> shows Files APK size + Install from Files button
    final updateBtn = find.text('Update');
    await tester.ensureVisible(updateBtn);
    await tester.tap(updateBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 480));

    expect(find.text('45.80 MB'), findsOneWidget);
    expect(find.text('Files (Tooler_v1.0.54.apk)'), findsWidgets);
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('install_from_files_btn')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('install_from_files_btn')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(installFromFilesCalled, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
